# The part of capture-session.ps1 that needs administrator rights: a kernel
# trace of CPU samples with call stacks (xperf, 1 ms sampling, uncompressed
# stacks so `xperf -a stack` can read them back), plus process, thread and
# image events so the stacks get names. Started once, elevated, before the
# game; it waits for capture-session.ps1 to say when the route begins and ends
# (flag files in the capture folder) and writes nothing outside that folder.
#
# (The first version used `wpr -start CPU -start GPU`: 21.8 GB for 2.5 minutes,
# the game ~40% slower while it recorded, and stacks in the compressed form
# that xperf's stack report does not read. NVIDIA FrameView's PresentMon
# exits with code 1 when started on its own, so it is not used.)
param(
    [Parameter(Mandatory)] [string]$Out,
    [string]$Process = 'luna.exe',
    [int]$MaxWaitMinutes = 30,
    [int]$MaxRecordMinutes = 10
)
$ErrorActionPreference = 'Continue'
$log = Join-Path $Out 'elevated.log'
function Write-Note([string]$text) { "$(Get-Date -Format 'HH:mm:ss.fff') $text" | Out-File -Append -Encoding utf8 $log }

$go = Join-Path $Out 'go.flag'
$stop = Join-Path $Out 'stop.flag'
$xperf = 'C:\Program Files (x86)\Windows Kits\10\Windows Performance Toolkit\xperf.exe'
$raw = Join-Path $Out 'kernel-raw.etl'

Write-Note 'elevated helper ready'
Set-Content -Path (Join-Path $Out 'elevated.ready') -Value 'ok'
try {
    $deadline = (Get-Date).AddMinutes($MaxWaitMinutes)
    while (-not (Test-Path $go)) {
        if ((Get-Date) -gt $deadline -or (Test-Path $stop)) {
            Write-Note 'no go signal; nothing recorded'
            exit 0
        }
        Start-Sleep -Milliseconds 200
    }

    # A kernel session left over from an interrupted capture would block this one.
    & $xperf -stop 2>&1 | Out-Null
    Write-Note 'xperf starting: PROC_THREAD+LOADER+PROFILE, stacks on samples, 1 ms'
    $start = & $xperf -on PROC_THREAD+LOADER+PROFILE -stackwalk Profile -SetProfInt 10000 `
        -BufferSize 1024 -MinBuffers 256 -MaxBuffers 1024 -FileMode Sequential -f $raw 2>&1
    Write-Note "xperf -on: $($start -join ' ')"
    Set-Content -Path (Join-Path $Out 'elevated.started') -Value (Get-Date -Format o)

    $deadline = (Get-Date).AddMinutes($MaxRecordMinutes)
    while (-not (Test-Path $stop) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 200 }
    Write-Note 'stop signal (or time limit)'

    # -d merges the kernel session with the image and symbol rundown the
    # stack report needs.
    $stopOut = & $xperf -d (Join-Path $Out 'cpu-stacks.etl') 2>&1
    Write-Note "xperf -d: $($stopOut -join ' ')"
    Remove-Item $raw -ErrorAction SilentlyContinue
} finally {
    Set-Content -Path (Join-Path $Out 'elevated.done') -Value (Get-Date -Format o)
    Write-Note 'done'
}
