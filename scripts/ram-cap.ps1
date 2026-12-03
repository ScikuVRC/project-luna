# Holds the game's physical memory (working set) to a cap, so the rest of the PC keeps headroom.
# Started hidden by Play-Luna.cmd before the runner. Waits for the runner's process, puts it in a
# Windows job object with a working-set limit, then stays until the game exits.
# Only physical memory is capped: committed memory is not (the game commits ~28 GB and a commit
# limit would make it fail), so the page file stays as it is (48-64 GB).
# Measured 2026-12-03, Series X 1440p native, 140 s walk: capped at 16 GB 22.8 fps against
# 21.1-23.3 uncapped; working set held at ~16.3 GB instead of ~19.4 GB.
param(
    [Parameter(Mandatory)][string]$Name,
    [int]$CapGB = 16,
    [int]$WaitSeconds = 120
)
$ErrorActionPreference = 'Stop'
if ($CapGB -le 0) { exit 0 }

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class LunaRamCap {
    [StructLayout(LayoutKind.Sequential)] struct BASIC { public long a, b; public uint Flags; public UIntPtr MinWs, MaxWs; public uint Active; public UIntPtr Affinity; public uint Prio, Sched; }
    [StructLayout(LayoutKind.Sequential)] struct IO { public ulong a, b, c, d, e, f; }
    [StructLayout(LayoutKind.Sequential)] struct EXT { public BASIC Basic; public IO Io; public UIntPtr ProcMem, JobMem, PeakProc, PeakJob; }
    [DllImport("kernel32", SetLastError = true)] static extern IntPtr CreateJobObjectW(IntPtr a, string n);
    [DllImport("kernel32", SetLastError = true)] static extern bool SetInformationJobObject(IntPtr j, int c, ref EXT i, int l);
    [DllImport("kernel32", SetLastError = true)] static extern bool AssignProcessToJobObject(IntPtr j, IntPtr p);
    static IntPtr job;
    public static string Cap(IntPtr process, ulong bytes) {
        job = CreateJobObjectW(IntPtr.Zero, null);
        var e = new EXT();
        e.Basic.Flags = 0x1; // JOB_OBJECT_LIMIT_WORKINGSET
        e.Basic.MinWs = new UIntPtr(64UL << 20);
        e.Basic.MaxWs = new UIntPtr(bytes);
        if (!SetInformationJobObject(job, 9, ref e, Marshal.SizeOf(typeof(EXT)))) return "limit failed " + Marshal.GetLastWin32Error();
        if (!AssignProcessToJobObject(job, process)) return "assign failed " + Marshal.GetLastWin32Error();
        return "ok";
    }
}
'@

$log = Join-Path $env:LOCALAPPDATA 'victory\ram-cap.log'
$started = Get-Date
$p = $null
while (-not $p -and ((Get-Date) - $started).TotalSeconds -lt $WaitSeconds) {
    $p = Get-Process $Name -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $started.AddSeconds(-5) } | Select-Object -First 1
    if (-not $p) { Start-Sleep -Milliseconds 200 }
}
if (-not $p) { "$(Get-Date -Format s) no $Name process within $WaitSeconds s; nothing capped" | Out-File $log -Append; exit 1 }
$result = [LunaRamCap]::Cap($p.Handle, [uint64]$CapGB * 1GB)
"$(Get-Date -Format s) cap $CapGB GB on $Name pid $($p.Id): $result" | Out-File $log -Append
# The job handle lives in this process: stay until the game exits.
$p.WaitForExit()
