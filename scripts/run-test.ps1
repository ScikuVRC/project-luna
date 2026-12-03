# One unattended, comparable test run (no administrator rights needed).
#
#   1. puts back the save snapshot (so every run starts at the same place),
#   2. starts the given build beside the game with VICTORY_KEYS_FILE,
#   3. presses A (Enter) through the title screen and the load, while the log
#      shows under 100 draws a frame,
#   4. waits for steady gameplay in the game's log, walks the fixed route,
#   5. closes the game and scores the route from the game's own log:
#      frames, fps, frame-time median and p95, and the submitting thread's
#      per-frame split, into <capture>\summary.json and a line in results.csv.
#
# "30 fps stable" here: the route's frames average 30 fps or more AND at least
# 95% of its one-second windows have a median frame of 33.4 ms or less.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File scripts\run-test.ps1 -Label baseline
#   ... -Label thin6 -Sets 'VICTORY_THIN_THREADS=6'
param(
    [Parameter(Mandatory)] [string]$Label,
    [string[]]$Sets = @(),
    [string]$Exe,
    [int]$RouteSeconds = 150,
    [int]$MinDraws = 800,
    [string]$SaveSnapshot,
    [switch]$KeepSave,
    # Seconds into the route at which the game window is captured (JPEG,
    # into <capture>\shots; the window's area only), to look at the picture.
    # (Taken as text and split here: through -File, "20,100" would
    # otherwise become the one number 20100, a thousands separator.)
    [string[]]$ShotsAt = @(),
    # 'walk' (on foot: W, camera J/L) or 'boat' (RT held = C, steering A/D).
    # 'look': no movement, the camera swept around (right stick: J/L), the
    # same view every run.
    [ValidateSet('walk', 'boat', 'look')] [string]$RouteKind = 'walk',
    # Seconds to let the game run once in steady scenes before the route and
    # its measurement start (the save's opening cutscene ends ~260 s in).
    [int]$DelaySeconds = 0,
    [int]$MaxMinutes = 20,
    # For builds without `play` (FoxHound): the title's executable. The game is
    # then started as `<Exe> run <RunGame> --console <Console> --execute`, the
    # -Sets given as environment variables, and its output read as the log.
    [string]$RunGame,
    [ValidateSet('series-x', 'series-s')] [string]$Console = 'series-x'
)
$ErrorActionPreference = 'Stop'
[int[]]$ShotsAt = @($ShotsAt -split '[,\s]+' | Where-Object { $_ } | ForEach-Object { [int]$_ })
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

if (-not $Exe) { $Exe = Join-Path $PSScriptRoot '..\Scarlet\luna.exe' }
$Exe = [System.IO.Path]::GetFullPath($Exe)
$processName = [System.IO.Path]::GetFileNameWithoutExtension($Exe)
if (Get-Process -Name $processName -ErrorAction SilentlyContinue) { throw "$processName is already running." }
$home_ = if ($env:VICTORY_HOME) { $env:VICTORY_HOME } else { Join-Path $env:LOCALAPPDATA 'victory' }
$out = Join-Path $home_ ("captures\{0}-{1}" -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $Label)
New-Item -ItemType Directory -Force $out | Out-Null
$keys = Join-Path $out 'keys.txt'
New-Item -ItemType File -Force $keys | Out-Null
function Note([string]$t) { $line = "$(Get-Date -Format 'HH:mm:ss') $t"; Write-Host $line; Add-Content -Path (Join-Path $out 'run.log') -Value $line }
$result = [ordered]@{ label = $Label; sets = $Sets; exe = $Exe; exe_sha256 = (Get-FileHash $Exe -Algorithm SHA256).Hash.Substring(0, 16) }

# --- 1. The same starting point every run.
$saves = Join-Path $home_ 'data\7952987A\saves'
if (-not $SaveSnapshot) {
    $SaveSnapshot = Get-ChildItem (Join-Path $home_ 'save-backups') -Directory -Filter 'before-tests-*' | Sort-Object Name | Select-Object -Last 1 -ExpandProperty FullName
}
if (-not $KeepSave) {
    if (-not (Test-Path $SaveSnapshot)) { throw "No save snapshot at $SaveSnapshot" }
    # Nothing in the saves folder is ever deleted. Saves equal to the snapshot are left as they
    # are; anything else (the player's own) is moved to save-backups\player-save-<time>, and the
    # snapshot copied in its place.
    $digest = { param($dir) Get-ChildItem $dir -Recurse -File | Sort-Object FullName | ForEach-Object { $_.FullName.Substring($dir.Length) + ':' + (Get-FileHash $_.FullName -Algorithm SHA256).Hash } }
    $now = (& $digest $saves) -join "`n"
    if ($now -ne ((& $digest $SaveSnapshot) -join "`n")) {
        if ($now) {
            $kept = Join-Path $home_ ('save-backups\player-save-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
            New-Item -ItemType Directory -Force $kept | Out-Null
            Get-ChildItem $saves | Move-Item -Destination $kept -ErrorAction Stop
            Note "the player's saves moved to $kept"
        }
        Copy-Item (Join-Path $SaveSnapshot '*') $saves -Recurse
        Note "save restored from $SaveSnapshot"
    } else {
        Note "saves already equal $SaveSnapshot"
    }
}
$result.save = $SaveSnapshot

# --- 2. The game.
$all = @('VICTORY_WARMUP_RESTART=0', "VICTORY_KEYS_FILE=$keys") + $Sets
$launch = Get-Date
if ($RunGame) {
    # The switches as the process's environment (set around the start only).
    $set = foreach ($s in $all) { $k, $v = $s -split '=', 2; Set-Item "Env:$k" $v; $k }
    $argList = @('run', "`"$RunGame`"", '--console', $Console, '--execute')
    try {
        $game = Start-Process -FilePath $Exe -ArgumentList $argList -WorkingDirectory (Split-Path $Exe) -PassThru `
            -RedirectStandardOutput (Join-Path $out 'stdout.txt') -RedirectStandardError (Join-Path $out 'stderr.txt')
    } finally { foreach ($k in $set) { Remove-Item "Env:$k" -ErrorAction SilentlyContinue } }
} else {
    $argList = @('play') + ($all | ForEach-Object { '--set'; "`"$_`"" })
    $game = Start-Process -FilePath $Exe -ArgumentList $argList -WorkingDirectory (Split-Path $Exe) -PassThru `
        -RedirectStandardOutput (Join-Path $out 'stdout.txt') -RedirectStandardError (Join-Path $out 'stderr.txt')
}
Note "started $processName pid $($game.Id) with $($all -join ' ')"

# --- Reading the game's log as it grows.
$logs = Join-Path $home_ 'logs'
$script:log = $null; $script:pos = 0L; $script:rest = ''
function Read-NewLines {
    if (-not $script:log) {
        $script:log = if ($RunGame) {
            # `run` writes its log to its output, which goes to stdout.txt.
            Get-Item (Join-Path $out 'stdout.txt') -ErrorAction SilentlyContinue
        } else {
            # victory-nvidia-play-* (VIctory-NVIDIA) or victory-sandbar-play-* (SandBar).
            Get-ChildItem $logs -Filter 'victory-*-play-*.log' -ErrorAction SilentlyContinue |
                Where-Object { $_.CreationTime -ge $launch.AddSeconds(-2) } | Sort-Object CreationTime -Descending | Select-Object -First 1
        }
        if (-not $script:log) { return @() }
    }
    $fs = [System.IO.File]::Open($script:log.FullName, 'Open', 'Read', 'ReadWrite')
    try {
        if ($fs.Length -gt $script:pos) {
            [void]$fs.Seek($script:pos, 'Begin')
            $buf = New-Object byte[] ($fs.Length - $script:pos)
            $n = $fs.Read($buf, 0, $buf.Length)
            $script:pos += $n
            $script:rest += [System.Text.Encoding]::UTF8.GetString($buf, 0, $n)
        }
    } finally { $fs.Dispose() }
    $cut = $script:rest.LastIndexOf("`n")
    if ($cut -lt 0) { return @() }
    $lines = $script:rest.Substring(0, $cut).Split("`n")
    $script:rest = $script:rest.Substring($cut + 1)
    return $lines
}
$fpsPattern = 'victory_gpu::host: ([0-9.]+) fps, ([0-9.]+) ms/frame .*?, ([0-9]+) draws/frame.*?\(([0-9]+) being made'

# Per-thread CPU (kernel and user apart), with each thread's name and the module
# it started in: a snapshot at the route's start and end (no rights needed).
if (-not ('VictoryTest.Threads' -as [type])) {
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
namespace VictoryTest {
public static class Threads {
    [DllImport("kernel32.dll")] static extern IntPtr OpenThread(uint access, bool inherit, uint id);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern int GetThreadDescription(IntPtr h, out IntPtr text);
    [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr p);
    [DllImport("kernel32.dll")] static extern bool GetThreadTimes(IntPtr h, out long c, out long e, out long k, out long u);
    public static string Name(int id) {
        IntPtr h = OpenThread(0x0800, false, (uint)id);
        if (h == IntPtr.Zero) return "";
        try { IntPtr t; if (GetThreadDescription(h, out t) < 0 || t == IntPtr.Zero) return ""; string s = Marshal.PtrToStringUni(t); LocalFree(t); return s ?? ""; }
        finally { CloseHandle(h); }
    }
    public static long[] Times(int id) {
        IntPtr h = OpenThread(0x0800, false, (uint)id);
        if (h == IntPtr.Zero) return new long[] { -1, -1 };
        try { long c, e, k, u; return GetThreadTimes(h, out c, out e, out k, out u) ? new long[] { k, u } : new long[] { -1, -1 }; }
        finally { CloseHandle(h); }
    }
}}
'@
}
if ($ShotsAt.Count -and -not ('VictoryTest.Shot' -as [type])) {
    Add-Type -AssemblyName System.Drawing
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
namespace VictoryTest {
public static class Shot {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr v);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h, ref POINT p);
    public static void Aware() { SetProcessDpiAwarenessContext(new IntPtr(-4)); }
    // The window's client area on screen: x, y, width, height.
    public static int[] Client(IntPtr h) {
        RECT r; if (!GetClientRect(h, out r)) return null;
        POINT p = new POINT(); if (!ClientToScreen(h, ref p)) return null;
        return new int[] { p.X, p.Y, r.R - r.L, r.B - r.T };
    }
}}
'@
    [VictoryTest.Shot]::Aware()
}
# The game window's picture as it is on screen, scaled to 1280 wide, as JPEG.
function Save-GameShot([string]$path) {
    $p = Get-Process -Name $processName -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
    if (-not $p) { return $false }
    $r = [VictoryTest.Shot]::Client($p.MainWindowHandle)
    if (-not $r -or $r[2] -le 0 -or $r[3] -le 0) { return $false }
    $full = New-Object System.Drawing.Bitmap $r[2], $r[3]
    $g = [System.Drawing.Graphics]::FromImage($full)
    try { $g.CopyFromScreen($r[0], $r[1], 0, 0, $full.Size) } finally { $g.Dispose() }
    $w = [math]::Min(1280, $r[2]); $h = [int]($r[3] * $w / $r[2])
    $small = New-Object System.Drawing.Bitmap $full, $w, $h
    $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
    $q = New-Object System.Drawing.Imaging.EncoderParameters 1
    $q.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), 70L
    $small.Save($path, $codec, $q)
    $small.Dispose(); $full.Dispose()
    return $true
}

function Get-ThreadSnapshot {
    $p = Get-Process -Name $processName -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p) { return @() }
    $mods = @($p.Modules | ForEach-Object { [pscustomobject]@{ Name = $_.ModuleName; Lo = [int64]$_.BaseAddress; Hi = [int64]$_.BaseAddress + $_.ModuleMemorySize } })
    foreach ($t in $p.Threads) {
        $start = try { [int64]$t.StartAddress } catch { 0 }
        $mod = ($mods | Where-Object { $start -ge $_.Lo -and $start -lt $_.Hi } | Select-Object -First 1).Name
        $times = [VictoryTest.Threads]::Times($t.Id)
        [pscustomobject]@{ Id = $t.Id; Name = [VictoryTest.Threads]::Name($t.Id); Module = $mod; KernelMs = $times[0] / 10000; UserMs = $times[1] / 10000 }
    }
}
$deadline = $launch.AddMinutes($MaxMinutes)
function Alive { [bool](Get-Process -Name $processName -ErrorAction SilentlyContinue) }

# --- 3. Through the title screen and the "press A" after loading: A (Enter)
# every 6 s while the log says menus or loading (under 100 draws a frame), and
# none once the world draws, so the character is never touched by it.
$good = 0; $ready = $false; $lastDraws = -1; $lastPress = [DateTime]::MinValue; $presses = 0; $world = $false
while ((Alive) -and (Get-Date) -lt $deadline) {
    foreach ($line in Read-NewLines) {
        $m = [regex]::Match($line, $fpsPattern)
        if (-not $m.Success) { continue }
        $draws = [int]$m.Groups[3].Value; $making = [int]$m.Groups[4].Value
        $lastDraws = $draws
        if ($draws -ge 100) { $world = $true }
        if ($draws -ge $MinDraws -and $making -le 80) { $good++ } else { $good = 0 }
    }
    if ($good -ge 4) { $ready = $true; break }
    if (-not $world -and $lastDraws -ge 0 -and $lastDraws -lt 100 -and ((Get-Date) - $lastPress).TotalSeconds -ge 6) {
        Add-Content -Path $keys -Value 'Enter 0.3 0' -Encoding ascii
        $lastPress = Get-Date; $presses++
        Note "menu/loading ($lastDraws draws): A pressed ($presses)"
    }
    Start-Sleep -Seconds 1
}
$result.menu_presses = $presses
$result.reached_gameplay = $ready
$result.gameplay_after_s = [math]::Round(((Get-Date) - $launch).TotalSeconds)
if (-not $ready) { Note 'no steady gameplay (or the game closed)' }

# --- 4. The route: the same lines as capture-session.ps1.
if ($ready) {
    if ($DelaySeconds -gt 0) {
        Note "waiting $DelaySeconds s before the route"
        $until = (Get-Date).AddSeconds($DelaySeconds)
        while ((Alive) -and (Get-Date) -lt $until) { [void](Read-NewLines); Start-Sleep -Seconds 1 }
    }
    $route = New-Object System.Collections.Generic.List[string]
    if ($RouteKind -eq 'look') {
        # Slow sweeps: right for 6 s, a pause, right again (a full turn takes
        # about four), then the same to the left; repeated.
        $t = 1.0
        while ($t + 7 -lt $RouteSeconds) {
            foreach ($key in 'L', 'L', 'L', 'L', 'J', 'J', 'J', 'J') {
                if ($t + 7 -ge $RouteSeconds) { break }
                $route.Add(('{0} 6 {1}' -f $key, $t)); $t += 8
            }
        }
    } elseif ($RouteKind -eq 'boat') {
        # Throttle held the whole way (lines of 10 s, overlapping). First a
        # turn to the right, away from the yacht moored on the boat's left
        # (turning left first pinned the boat against it), then long
        # straights with gentle turns, right then left.
        for ($t = 0.5; $t -lt $RouteSeconds; $t += 10) { $route.Add(('C 10.5 {0}' -f $t)) }
        $route.Add('D 3 1')
        $side = 'D'
        for ($t = 20.0; $t + 2 -lt $RouteSeconds; $t += 18) { $route.Add(('{0} 1.2 {1}' -f $side, $t)); $side = if ($side -eq 'A') { 'D' } else { 'A' } }
    } else {
        $t = 2.0
        $route.Add(('L 3 {0}' -f $t)); $t += 3.5
        $route.Add(('J 6 {0}' -f $t)); $t += 6.5
        $route.Add(('L 3 {0}' -f $t)); $t += 3.5
        while ($t + 12 -lt $RouteSeconds) {
            $route.Add(('W 10 {0}' -f $t)); $route.Add(('L 1.2 {0}' -f ($t + 4))); $route.Add(('J 1.2 {0}' -f ($t + 8)))
            $t += 10.5
            $route.Add(('L 2 {0}' -f $t)); $t += 2.5
        }
    }
    $before = @(Get-ThreadSnapshot)
    $routeStart = [DateTime]::UtcNow
    Add-Content -Path $keys -Value $route -Encoding ascii
    Note "route started ($RouteSeconds s)"
    $end = (Get-Date).AddSeconds($RouteSeconds + 3)
    $shots = [System.Collections.Generic.Queue[int]]::new()
    foreach ($at in ($ShotsAt | Sort-Object)) { $shots.Enqueue($at) }
    if ($shots.Count) { New-Item -ItemType Directory -Force (Join-Path $out 'shots') | Out-Null }
    while ((Alive) -and (Get-Date) -lt $end) {
        [void](Read-NewLines)
        $into = ([DateTime]::UtcNow - $routeStart).TotalSeconds
        while ($shots.Count -and $into -ge $shots.Peek()) {
            $at = $shots.Dequeue()
            $ok = Save-GameShot (Join-Path $out ('shots\{0:D3}s.jpg' -f $at))
            if (-not $ok) { Note "screenshot at $at s failed" }
        }
        Start-Sleep -Milliseconds 500
    }
    $routeEnd = [DateTime]::UtcNow
    $after = @(Get-ThreadSnapshot)
    # Per thread over the route: kernel and user ms; grouped by name without
    # its number (victory-list-3 -> victory-list) or, unnamed, by start module.
    $span = ($routeEnd - $routeStart).TotalSeconds
    $was = @{}; foreach ($t in $before) { $was[$t.Id] = $t }
    $rows = foreach ($t in $after) {
        $b = $was[$t.Id]
        $k = $t.KernelMs - $(if ($b) { $b.KernelMs } else { 0 }); $u = $t.UserMs - $(if ($b) { $b.UserMs } else { 0 })
        $group = if ($t.Name) { $t.Name -replace '[- ]?\d+$', '' } else { "(unnamed, starts in $($t.Module))" }
        [pscustomobject]@{ Id = $t.Id; Name = $t.Name; Group = $group; Module = $t.Module; KernelMs = [math]::Round($k); UserMs = [math]::Round($u) }
    }
    $rows | Sort-Object { $_.KernelMs + $_.UserMs } -Descending | Export-Csv -NoTypeInformation (Join-Path $out 'threads.csv')
    $groups = $rows | Group-Object Group | ForEach-Object {
        $k = ($_.Group | Measure-Object KernelMs -Sum).Sum; $u = ($_.Group | Measure-Object UserMs -Sum).Sum
        [pscustomobject]@{ Group = $_.Name; Threads = $_.Count; Cores = [math]::Round(($k + $u) / 1000 / $span, 2); KernelShare = if ($k + $u) { [math]::Round(100 * $k / ($k + $u)) } else { 0 } }
    } | Sort-Object Cores -Descending
    $groups | Export-Csv -NoTypeInformation (Join-Path $out 'thread-groups.csv')
    $result.cores_total = [math]::Round((($rows | Measure-Object KernelMs -Sum).Sum + ($rows | Measure-Object UserMs -Sum).Sum) / 1000 / $span, 2)
    $result.kernel_share_pct = [math]::Round(100 * ($rows | Measure-Object KernelMs -Sum).Sum / [math]::Max(1, (($rows | Measure-Object KernelMs -Sum).Sum + ($rows | Measure-Object UserMs -Sum).Sum)))
    $result.route_start_utc = $routeStart.ToString('HH:mm:ss')
    $result.route_end_utc = $routeEnd.ToString('HH:mm:ss')
}
$result.crashed = -not (Alive)

# --- 5. Close the game the way its window's X does (WM_SYSCOMMAND/SC_CLOSE:
# the title's window answers that one; a bare WM_CLOSE, as CloseMainWindow
# sends, destroyed the window and left the title running without it), then score.
if (Alive) {
    if (-not ('VictoryTest.Win' -as [type])) {
        Add-Type -Namespace VictoryTest -Name Win -MemberDefinition '[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);'
    }
    $hwnd = (Get-Process -Name $processName -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1).MainWindowHandle
    if ($hwnd) { [void][VictoryTest.Win]::PostMessage($hwnd, 0x0112, [IntPtr]0xF060, [IntPtr]::Zero) }
    $until = (Get-Date).AddSeconds(45)
    while ((Alive) -and (Get-Date) -lt $until) { Start-Sleep -Seconds 1 }
    if (Alive) { Get-Process -Name $processName | Stop-Process -Force; Note 'had to stop the process' }
}
Start-Sleep -Seconds 2
if ($script:log -and -not $RunGame) { Copy-Item $script:log.FullName $out }

if ($ready -and $script:log) {
    $lo = $result.route_start_utc; $hi = $result.route_end_utc
    $frames = 0; $secs = 0; $medians = @(); $p95s = @(); $p99s = @(); $longest = 0.0
    $fps = @(); $draws = @(); $prep = @(); $submit = @(); $gpuIdle = @(); $translate = @()
    foreach ($line in [System.IO.File]::ReadLines($script:log.FullName)) {
        if ($line.Length -lt 20) { continue }
        $tt = $line.Substring(11, 8)
        if ($tt -lt $lo -or $tt -gt $hi) { continue }
        if ($line -match 'frame times: (\d+) frames, median ([0-9.]+) ms, p95 ([0-9.]+), p99 ([0-9.]+), longest ([0-9.]+)') {
            $frames += [int]$Matches[1]; $secs++; $medians += [double]$Matches[2]; $p95s += [double]$Matches[3]; $p99s += [double]$Matches[4]
            $longest = [math]::Max($longest, [double]$Matches[5])
        } elseif ($line -match $fpsPattern) {
            $fps += [double]$Matches[1]; $draws += [int]$Matches[3]
            if ($line -match '\(([0-9.]+) preparing') { $prep += [double]$Matches[1] }
        } elseif ($line -match 'preparing per frame, the submitting thread: ([0-9.]+) ms') {
            $submit += [double]$Matches[1]
        } elseif ($line -match "the card's clock per frame: nothing of ours queued ([0-9.]+) ms") {
            $gpuIdle += [double]$Matches[1]
        } elseif ($line -match 'list calls translated by threads of ours per frame \(VICTORY_THIN\): \d+ in ([0-9.]+) ms') {
            $translate += [double]$Matches[1]
        }
    }
    function Avg($a) { if ($a.Count) { [math]::Round(($a | Measure-Object -Average).Average, 1) } else { $null } }
    function Pct($a, [double]$q) { if ($a.Count) { $s = $a | Sort-Object; $s[[int][math]::Floor($q * ($s.Count - 1))] } else { $null } }
    $result.frames = $frames
    $result.seconds = $secs
    $result.fps = if ($secs) { [math]::Round($frames / $secs, 1) } else { $null }
    $result.median_ms = Pct $medians 0.5
    $result.p95_ms_typical = Pct $p95s 0.5
    $result.p95_ms_worst_tenth = Pct $p95s 0.9
    $result.longest_ms = $longest
    $result.seconds_with_median_le_33_4 = if ($secs) { [math]::Round(100 * ($medians | Where-Object { $_ -le 33.4 }).Count / $secs) } else { $null }
    $result.stable_30 = ($result.fps -ge 30) -and ($result.seconds_with_median_le_33_4 -ge 95)
    $result.draws_avg = Avg $draws
    $result.preparing_ms = Avg $prep
    $result.submit_ms = Avg $submit
    $result.gpu_idle_ms = Avg $gpuIdle
    $result.translate_cpu_ms = Avg $translate
}
$result | ConvertTo-Json -Depth 3 | Set-Content -Encoding utf8 (Join-Path $out 'summary.json')
$csv = Join-Path $home_ 'captures\results.csv'
if (-not (Test-Path $csv)) { 'time,label,fps,median_ms,p95_typical,p95_worst_tenth,pct_s_median_le_33,stable_30,draws,submit_ms,translate_cpu_ms,gpu_idle_ms,crashed,sets' | Set-Content -Encoding ascii $csv }
('{0},{1},{2},{3},{4},{5},{6},{7},{8},{9},{10},{11},{12},"{13}"' -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $Label, $result.fps, $result.median_ms,
    $result.p95_ms_typical, $result.p95_ms_worst_tenth, $result.seconds_with_median_le_33_4, $result.stable_30, $result.draws_avg,
    $result.submit_ms, $result.translate_cpu_ms, $result.gpu_idle_ms, $result.crashed, ($Sets -join ' ')) | Add-Content -Encoding ascii $csv
Note "done: $($result | ConvertTo-Json -Compress)"
