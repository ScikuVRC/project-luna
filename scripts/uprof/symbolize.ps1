# Resolves "<exe>!0x..." rows of a uProf report.csv to function names with dbghelp and the build's PDB.
# Usage: symbolize.ps1 -Report <report.csv> -Exe <exe> -PdbDir <dir with victory.pdb>
param([string]$Report, [string]$Exe, [string]$PdbDir, [int]$Top = 60)
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class Dh {
  [DllImport("dbghelp.dll", CharSet=CharSet.Unicode, SetLastError=true)] public static extern bool SymInitializeW(IntPtr h, string path, bool invade);
  [DllImport("dbghelp.dll", SetLastError=true)] public static extern uint SymSetOptions(uint o);
  [DllImport("dbghelp.dll", CharSet=CharSet.Unicode, SetLastError=true)] public static extern ulong SymLoadModuleExW(IntPtr h, IntPtr f, string img, string mod, ulong b, uint sz, IntPtr d, uint fl);
  [DllImport("dbghelp.dll", CharSet=CharSet.Unicode, SetLastError=true)] public static extern bool SymFromAddrW(IntPtr h, ulong a, out ulong disp, IntPtr info);
  public static string Name(IntPtr h, ulong a) {
    IntPtr buf = Marshal.AllocHGlobal(88 + 2048*2);
    try {
      for (int i = 0; i < 88; i++) Marshal.WriteByte(buf, i, 0);
      Marshal.WriteInt32(buf, 0, 88); Marshal.WriteInt32(buf, 80, 2000);
      ulong d; if (!SymFromAddrW(h, a, out d, buf)) return null;
      int len = Marshal.ReadInt32(buf, 76);
      return Marshal.PtrToStringUni(new IntPtr(buf.ToInt64() + 84), len) + "+0x" + d.ToString("x");
    } finally { Marshal.FreeHGlobal(buf); }
  }
}
'@
$h = [IntPtr]42
[Dh]::SymSetOptions(0x2) | Out-Null   # UNDNAME; a PDB that does not match the exe is refused
if (-not [Dh]::SymInitializeW($h, $PdbDir, $false)) { throw "SymInitialize failed" }
$base = [Dh]::SymLoadModuleExW($h, [IntPtr]::Zero, $Exe, $null, 0x140000000, 0, [IntPtr]::Zero, 0)
if ($base -eq 0) { throw "SymLoadModuleEx failed $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
$exeName = [IO.Path]::GetFileName($Exe).ToLower()
$rows = Get-Content $Report | Where-Object { $_ -match '^"([^"!]+)!0x([0-9a-f]+)",([0-9.]+)' } | ForEach-Object {
    if ($_ -match '^"([^"!]+)!0x([0-9a-f]+)",([0-9.]+)') { [pscustomobject]@{ Mod = $Matches[1]; Addr = $Matches[2]; Sec = [double]$Matches[3] } } }
$seen = @{}
$byFn = @{}
foreach ($r in $rows) {
    $k = "$($r.Mod)!$($r.Addr)"; if ($seen[$k]) { continue }; $seen[$k] = 1
    $n = if ($r.Mod.ToLower() -eq $exeName) { [Dh]::Name($h, [Convert]::ToUInt64($r.Addr, 16)) } else { $null }
    $fn = if ($n) { ($n -replace '\+0x[0-9a-f]+$', '') } else { "$($r.Mod)!0x$($r.Addr)" }
    $byFn[$fn] = [double]$byFn[$fn] + $r.Sec
}
$byFn.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First $Top | ForEach-Object { '{0,7:N2}  {1}' -f $_.Value, $_.Key }
