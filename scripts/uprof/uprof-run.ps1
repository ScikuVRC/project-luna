# One test run (run-test.ps1) with an AMD uProf hotspots profile (call stacks) of the game
# taken during the route. The run's own fps is not comparable (the profiler costs a little);
# what matters is where the CPU time goes, by thread and function.
param(
    [Parameter(Mandatory)] [string]$Label,
    [Parameter(Mandatory)] [string]$Exe,
    [string[]]$Sets = @(),
    [int]$ProfileSeconds = 60,
    [int]$StartAfter = 20
)
$ErrorActionPreference = 'Stop'
$repo = '%USERPROFILE%\Desktop\Ai\GTA6 Victory'
$cli = 'C:\Program Files\AMD\AMDuProf\bin\AMDuProfCLI.exe'
$here = $PSScriptRoot
$keys = Join-Path $here 'keys.txt'
if (-not (Test-Path $keys)) { Set-Content $keys ("`r`n" * 50) }
$caps = Join-Path $env:LOCALAPPDATA 'victory\captures'
$before = @(Get-ChildItem $caps -Directory | ForEach-Object Name)

$argList = @('-ExecutionPolicy', 'Bypass', '-File', "`"$repo\scripts\run-test.ps1`"", '-Label', $Label, '-Exe', "`"$Exe`"",
    '-RouteKind', 'walk', '-DelaySeconds', '30', '-RouteSeconds', '140', '-ShotsAt', '5,60,120', '-MaxMinutes', '30')
if ($Sets.Count) { $argList += '-Sets'; $argList += $Sets }
$run = Start-Process powershell -ArgumentList $argList -WorkingDirectory $repo -PassThru -WindowStyle Hidden

# The capture folder this run makes, then its "route started" line.
$cap = $null
for ($i = 0; $i -lt 1800 -and -not $cap; $i++) {
    Start-Sleep 1
    $cap = Get-ChildItem $caps -Directory | Where-Object { $_.Name -notin $before -and $_.Name -like "*-$Label" } | Select-Object -First 1
}
if (-not $cap) { throw "no capture folder for $Label" }
$started = $false
for ($i = 0; $i -lt 1800 -and -not $started -and -not $run.HasExited; $i++) {
    Start-Sleep 1
    $started = Select-String -Path (Join-Path $cap.FullName 'run.log') -Pattern 'route started' -Quiet -ErrorAction SilentlyContinue
}
if (-not $started) { throw "the route never started for $Label" }
Start-Sleep $StartAfter
$name = [IO.Path]::GetFileNameWithoutExtension($Exe)
$game = Get-Process -Name $name -ErrorAction Stop | Select-Object -First 1
$out = Join-Path $cap.FullName 'uprof'
$p = Start-Process $cli -ArgumentList "collect --config hotspots -p $($game.Id) -d $ProfileSeconds -o `"$out`"" `
    -RedirectStandardInput $keys -RedirectStandardOutput "$($cap.FullName)\uprof-collect.txt" -RedirectStandardError "$($cap.FullName)\uprof-collect-err.txt" -NoNewWindow -PassThru
$p.WaitForExit()
$run.WaitForExit()
$r = Start-Process $cli -ArgumentList "report -i `"$out`"" -RedirectStandardInput $keys `
    -RedirectStandardOutput "$($cap.FullName)\uprof-report.txt" -RedirectStandardError "$($cap.FullName)\uprof-report-err.txt" -NoNewWindow -PassThru
$r.WaitForExit()
"$Label done: capture $($cap.FullName), profile exit $($p.ExitCode), report exit $($r.ExitCode)"
