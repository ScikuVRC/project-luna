# One recorded play session for finding where the frame goes.
#
# Starts a build with symbols beside the game (victory-prof.exe: the plain
# release, so nothing in the process slows it) with VICTORY_KEYS_FILE, a
# scripted walk that is the same every run, and records alongside it:
#   - a kernel trace of CPU samples with call stacks (xperf, every 1 ms):
#     elevated, one UAC prompt (capture-elevated.ps1)
#   - typeperf counters (process memory, commit, page faults, CPU per core, clocks)
# The route starts by itself once the game's log shows steady gameplay (no
# window switching: the title pauses when it loses focus).
# With -Diag it runs victory-diag.exe instead, with VICTORY_TIMELINE (every
# thread's spans and waits for 3 frames, once a minute; slower). Never
# VICTORY_PROFILE: its stack walk crashed the game (2026-11-29, stacks::frames_of).
# Everything goes to %LOCALAPPDATA%\victory\captures\<time> (never inside the
# repository: these files hold data of the game's).
#
# Usage (PowerShell, from anywhere):
#   powershell -ExecutionPolicy Bypass -File scripts\capture-session.ps1
# Options: -RouteSeconds 150  -Diag  -NoWpr  -NoKeys  -MinDraws 800
param(
    [int]$RouteSeconds = 150,
    [switch]$Diag,
    [switch]$NoWpr,
    [switch]$NoKeys,
    [int]$MinDraws = 800,
    [string]$Exe
)
$ErrorActionPreference = 'Stop'
# Times in the keys file are read with a decimal point, whatever the locale.
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

if (-not $Exe) { $Exe = Join-Path $PSScriptRoot $(if ($Diag) { '..\Scarlet\luna-diag.exe' } else { '..\Scarlet\luna.exe' }) }
$Exe = [System.IO.Path]::GetFullPath($Exe)
if (-not (Test-Path $Exe)) { throw "Not found: $Exe (a build copied beside game_scarlett_master.exe)" }
$processName = [System.IO.Path]::GetFileNameWithoutExtension($Exe)
if (Get-Process -Name $processName -ErrorAction SilentlyContinue) { throw "$processName is already running: close it first." }

$home_ = if ($env:VICTORY_HOME) { $env:VICTORY_HOME } else { Join-Path $env:LOCALAPPDATA 'victory' }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$out = Join-Path $home_ "captures\$stamp"
New-Item -ItemType Directory -Force $out | Out-Null
$keys = Join-Path $out 'keys.txt'
New-Item -ItemType File -Force $keys | Out-Null
function Say([string]$text, [string]$color = 'Gray') { Write-Host $text -ForegroundColor $color }
$notes = [ordered]@{ capture = $out; exe = $Exe; exe_sha256 = (Get-FileHash $Exe -Algorithm SHA256).Hash; diag = [bool]$Diag; route_seconds = $RouteSeconds }

# --- 1. The elevated helper (the CPU sampler), asked for before the game starts.
$elevated = $false
if (-not $NoWpr) {
    Say 'Windows will ask for administrator rights once: that is for the CPU sampler (xperf).' 'Yellow'
    try {
        $helper = Join-Path $PSScriptRoot 'capture-elevated.ps1'
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Minimized -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$helper`"", '-Out', "`"$out`"", '-Process', "$processName.exe") | Out-Null
        $until = (Get-Date).AddSeconds(60)
        while (-not (Test-Path (Join-Path $out 'elevated.ready')) -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 250 }
        $elevated = Test-Path (Join-Path $out 'elevated.ready')
    } catch {
        Say "No administrator rights given ($($_.Exception.Message)): going on without the CPU sampler." 'Yellow'
    }
}
$notes.cpu_sampler = $elevated

# --- 2. The game. (victory.exe drops inherited VICTORY_* variables, so the
# switches go in as --set.) No first-start restart: it would cut the capture in
# two, and it only matters with frame generation on.
$sets = @('VICTORY_WARMUP_RESTART=0')
if (-not $NoKeys) { $sets += "VICTORY_KEYS_FILE=$keys" }
# The timeline's times count from the start; the route starts when gameplay is
# seen, so one every minute from 2 to 12 minutes catches some of it.
if ($Diag) { $sets += "VICTORY_TIMELINE=$(((2..12) | ForEach-Object { 60 * $_ }) -join '+'),3,$(Join-Path $out 'timeline.json')" }
$argList = @('play') + ($sets | ForEach-Object { '--set'; "`"$_`"" })
$launch = Get-Date
$notes.launch = $launch.ToString('o')
$game = Start-Process -FilePath $Exe -ArgumentList $argList -WorkingDirectory (Split-Path $Exe) -PassThru

# --- 3. Counters, once a second, from when the process exists (a process
# counter asked for before then stays empty).
$counters = @(
    "\Process($processName)\% Processor Time", "\Process($processName)\Private Bytes", "\Process($processName)\Working Set",
    "\Process($processName)\Virtual Bytes", "\Process($processName)\Page Faults/sec", "\Process($processName)\Thread Count",
    '\Memory\Committed Bytes', '\Memory\Commit Limit', '\Memory\Available MBytes', '\Memory\Pages/sec',
    '\Processor Information(_Total)\% Processor Performance', '\Processor Information(_Total)\Processor Frequency',
    '\Processor(*)\% Processor Time')
$counterFile = Join-Path $out 'counters-list.txt'
$counters | Set-Content -Encoding ascii $counterFile
$until = (Get-Date).AddSeconds(15)
while (-not (Get-Process -Name $processName -ErrorAction SilentlyContinue) -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 200 }
$typeperf = Start-Process -FilePath 'typeperf.exe' -ArgumentList @('-cf', "`"$counterFile`"", '-si', '1', '-f', 'CSV', '-o', "`"$(Join-Path $out 'counters.csv')`"", '-y') -WindowStyle Hidden -PassThru

Say ''
Say "Started $processName (pid $($game.Id)). Capture folder: $out" 'Green'
Say ''
Say 'Now, in the game:' 'Cyan'
Say '  1. Load your save and get into normal gameplay, on foot, somewhere open.'
Say '  2. Stand still and put the controller down. Do NOT Alt+Tab: the game pauses without focus.'
Say "  The route starts by itself once the log shows steady gameplay (draws >= $MinDraws, few shaders left to build)."
Say '  It walks and turns the camera; do not touch anything until this window says the route is done.'
Say ''

# --- 4. Wait for steady gameplay in the game's own log (a line every 5 s).
$logs = Join-Path $home_ 'logs'
$pattern = 'victory_gpu::host: ([0-9.]+) fps, ([0-9.]+) ms/frame .*?, ([0-9]+) draws/frame.*?\(([0-9]+) being made'
$log = $null; $pos = 0L; $rest = ''; $good = 0
$deadline = (Get-Date).AddMinutes(15)
while ($true) {
    if (-not (Get-Process -Name $processName -ErrorAction SilentlyContinue)) { Say 'The game is not running any more.' 'Red'; break }
    if ((Get-Date) -gt $deadline) { Say 'No steady gameplay seen in 15 minutes.' 'Red'; break }
    if (-not $log) {
        $log = Get-ChildItem $logs -Filter 'victory-nvidia-play-*.log' -ErrorAction SilentlyContinue |
            Where-Object { $_.CreationTime -ge $launch.AddSeconds(-2) } | Sort-Object CreationTime -Descending | Select-Object -First 1
    }
    if ($log) {
        # Only what was appended since the last look (the log grows to many MB).
        $fs = [System.IO.File]::Open($log.FullName, 'Open', 'Read', 'ReadWrite')
        try {
            if ($fs.Length -gt $pos) {
                [void]$fs.Seek($pos, 'Begin')
                $buf = New-Object byte[] ($fs.Length - $pos)
                $n = $fs.Read($buf, 0, $buf.Length)
                $pos += $n
                $rest += [System.Text.Encoding]::UTF8.GetString($buf, 0, $n)
            }
        } finally { $fs.Dispose() }
        $cut = $rest.LastIndexOf("`n")
        if ($cut -ge 0) {
            foreach ($line in $rest.Substring(0, $cut).Split("`n")) {
                $m = [regex]::Match($line, $pattern)
                if (-not $m.Success) { continue }
                $fps = [double]$m.Groups[1].Value; $draws = [int]$m.Groups[3].Value; $making = [int]$m.Groups[4].Value
                if ($draws -ge $MinDraws -and $making -le 80) { $good++ } else { $good = 0 }
                Write-Host ("`r  waiting for gameplay: {0,5:N1} fps, {1,5} draws, {2,4} shaders being made, steady {3}/4   " -f $fps, $draws, $making, $good) -NoNewline
            }
            $rest = $rest.Substring($cut + 1)
        }
    }
    if ($good -ge 4) { break }
    Start-Sleep -Seconds 1
}
Write-Host ''
$ready = $good -ge 4
$notes.auto_started = $ready

if ($ready) {
    # --- 5. The route: walk and look around, the same lines every run.
    # A line is "<key> <hold s> <start after s>"; W/S/A/D move, J/L/I/K turn the camera.
    $route = New-Object System.Collections.Generic.List[string]
    $t = 2.0
    $route.Add(('L 3 {0}' -f $t)); $t += 3.5
    $route.Add(('J 6 {0}' -f $t)); $t += 6.5
    $route.Add(('L 3 {0}' -f $t)); $t += 3.5
    while ($t + 12 -lt $RouteSeconds) {
        $route.Add(('W 10 {0}' -f $t))
        $route.Add(('L 1.2 {0}' -f ($t + 4)))
        $route.Add(('J 1.2 {0}' -f ($t + 8)))
        $t += 10.5
        $route.Add(('L 2 {0}' -f $t)); $t += 2.5
    }
    if ($elevated) {
        Set-Content -Path (Join-Path $out 'go.flag') -Value (Get-Date -Format o)
        $until = (Get-Date).AddSeconds(20)
        while (-not (Test-Path (Join-Path $out 'elevated.started')) -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 200 }
    }
    $routeStart = Get-Date
    $notes.route_start = $routeStart.ToString('o')
    $notes.route_start_after_launch_s = [math]::Round(($routeStart - $launch).TotalSeconds, 1)
    $notes.route = $route
    if (-not $NoKeys) { Add-Content -Path $keys -Value $route -Encoding ascii }
    Say "Recording the route for $RouteSeconds s. Hands off..." 'Green'
    $end = $routeStart.AddSeconds($RouteSeconds + 5)
    while ((Get-Date) -lt $end -and (Get-Process -Name $processName -ErrorAction SilentlyContinue)) {
        Write-Host -NoNewline ("`r  {0,4} s left " -f [int]($end - (Get-Date)).TotalSeconds)
        Start-Sleep -Seconds 1
    }
    Write-Host ''
    $notes.route_end = (Get-Date).ToString('o')
}
if ($elevated) { Set-Content -Path (Join-Path $out 'stop.flag') -Value (Get-Date -Format o) }

# --- 6. The game closes; the recording is written.
Say ''
Say 'Route done. Close the game window normally when you are ready.' 'Cyan'
while (Get-Process -Name $processName -ErrorAction SilentlyContinue) { Start-Sleep -Seconds 1 }
$notes.game_exit = (Get-Date).ToString('o')
if ($typeperf -and -not $typeperf.HasExited) { Stop-Process -Id $typeperf.Id -Force -ErrorAction SilentlyContinue }
if ($elevated) {
    Say 'Waiting for the CPU/GPU recording to be written...' 'Yellow'
    $until = (Get-Date).AddMinutes(10)
    while (-not (Test-Path (Join-Path $out 'elevated.done')) -and (Get-Date) -lt $until) { Start-Sleep -Seconds 1 }
}

# --- 7. Logs, crash reports, settings and the machine's facts, beside the rest.
Get-ChildItem $logs -Filter '*.log' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $launch } | Copy-Item -Destination $out
$data = Join-Path $home_ 'data\7952987A'
Get-ChildItem (Join-Path $data 'temp') -Filter '*.crash.log' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $launch } | Copy-Item -Destination $out
if (Test-Path (Join-Path $data 'crashes.log')) { Copy-Item (Join-Path $data 'crashes.log') $out }
Copy-Item (Join-Path $home_ 'victory-settings.txt') $out -ErrorAction SilentlyContinue

$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$cs = Get-CimInstance Win32_ComputerSystem
$notes.machine = [ordered]@{
    cpu = $cpu.Name.Trim(); cores = $cpu.NumberOfCores; threads = $cpu.NumberOfLogicalProcessors; max_mhz = $cpu.MaxClockSpeed
    ram_gb = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
    ram_mhz = (Get-CimInstance Win32_PhysicalMemory | Select-Object -ExpandProperty ConfiguredClockSpeed) -join ','
    gpu = (Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name) -join '; '
    os = (Get-CimInstance Win32_OperatingSystem).Caption + ' ' + [Environment]::OSVersion.Version.ToString()
    pagefile_mb = (Get-CimInstance Win32_PageFileUsage | Select-Object -ExpandProperty AllocatedBaseSize) -join ','
    power_plan = (powercfg /getactivescheme) -join ' '
    hags = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name HwSchMode -ErrorAction SilentlyContinue).HwSchMode
    game_mode = (Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AutoGameModeEnabled -ErrorAction SilentlyContinue).AutoGameModeEnabled
}
$notes | ConvertTo-Json -Depth 4 | Set-Content -Encoding utf8 (Join-Path $out 'manifest.json')

Say ''
Say "All of it is in $out" 'Green'
Get-ChildItem $out | Sort-Object Name | Format-Table Name, @{ n = 'MB'; e = { [math]::Round($_.Length / 1MB, 1) } } -AutoSize | Out-Host
Read-Host 'Press Enter to close this window' | Out-Null
