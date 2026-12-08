# SPDX-License-Identifier: GPL-3.0-or-later
# Based on GIMZZY's nvidia-profile.ps1 (GPL-3.0-or-later).
# Sets NVIDIA driver setting 0x001abc0f (shader compiler heap; driver default 512 MiB) to 2 GB on cards
# with 12 GB of VRAM or more, 1 GB below that, for every exe name Luna runs under (luna.exe,
# victory.exe, luna*.exe here and in Scarlet\, plus -Exe names), directly via nvapi64.dll DRS.
#   -Status  checks every name (exit 0 = all ok, 1 = some not set)
#   -Remove  restores the previous values from nvidia-profile-backup.txt
#   -Exe a.exe,b.exe  more exe names
param([switch]$Status, [switch]$Remove, [string[]]$Exe = @())
$ErrorActionPreference = 'Stop'
if (-not (Test-Path (Join-Path $env:SystemRoot 'System32\nvapi64.dll'))) {
    if (-not $Status) { Write-Host 'No NVIDIA driver detected: nothing to do.' }
    exit 0
}

Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class LunaDrs {
    [DllImport("nvapi64.dll", CallingConvention = CallingConvention.Cdecl)]
    static extern IntPtr nvapi_QueryInterface(uint id);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int F0();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FOut(out IntPtr a);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int F1(IntPtr a);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int F2(IntPtr a, IntPtr b);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FFind(IntPtr s, IntPtr name, out IntPtr profile);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FNew(IntPtr s, IntPtr info, out IntPtr profile);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int F3(IntPtr s, IntPtr p, IntPtr data);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FGet(IntPtr s, IntPtr p, uint id, IntPtr data);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FApp(IntPtr s, IntPtr name, out IntPtr profile, IntPtr app);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FDrop(IntPtr s, IntPtr p, uint id);

    static T Get<T>(uint id) {
        IntPtr p = nvapi_QueryInterface(id);
        if (p == IntPtr.Zero) throw new Exception("driver lacks NVAPI function 0x" + id.ToString("X8"));
        return (T)(object)Marshal.GetDelegateForFunctionPointer(p, typeof(T));
    }
    static void Check(int r, string what) {
        if (r != 0) throw new Exception(what + " failed (NVAPI " + r + (r == -137 ? " - run as administrator" : "") + ")");
    }
    static IntPtr Block(int size) { IntPtr p = Marshal.AllocHGlobal(size); Marshal.Copy(new byte[size], 0, p, size); return p; }
    static void Text(IntPtr p, int at, string s) { byte[] b = Encoding.Unicode.GetBytes(s); Marshal.Copy(b, 0, IntPtr.Add(p, at), b.Length); }
    static IntPtr Name(string s) { IntPtr p = Block(4096); Text(p, 0, s); return p; }

    const int ProfileSize = 4116, AppSize = 12296, SettingSize = 12320;
    static IntPtr session;

    public static void Open() {
        Check(Get<F0>(0x0150E828)(), "NvAPI_Initialize");
        Check(Get<FOut>(0x0694D52E)(out session), "NvAPI_DRS_CreateSession");
        Check(Get<F1>(0x375DBD6B)(session), "NvAPI_DRS_LoadSettings");
    }
    public static IntPtr Find(string profile) {
        IntPtr h; int r = Get<FFind>(0x7E4A9A0B)(session, Name(profile), out h);
        return r == 0 ? h : IntPtr.Zero;
    }
    public static IntPtr Create(string profile) {
        IntPtr info = Block(ProfileSize); Marshal.WriteInt32(info, ProfileSize | 0x10000); Text(info, 4, profile);
        IntPtr h; Check(Get<FNew>(0xCC176068)(session, info, out h), "NvAPI_DRS_CreateProfile"); return h;
    }
    public static IntPtr Owner(string exe) {
        IntPtr app = Block(AppSize); Marshal.WriteInt32(app, AppSize | 0x10000);
        IntPtr h; int r = Get<FApp>(0xEEE566B2)(session, Name(exe), out h, app);
        return r == 0 ? h : IntPtr.Zero;
    }
    public static string NameOf(IntPtr profile) {
        IntPtr info = Block(ProfileSize); Marshal.WriteInt32(info, ProfileSize | 0x10000);
        Check(Get<F3>(0x61CD6FD6)(session, profile, info), "NvAPI_DRS_GetProfileInfo");
        return Marshal.PtrToStringUni(IntPtr.Add(info, 4));
    }
    public static void AddApp(IntPtr profile, string exe) {
        IntPtr app = Block(AppSize); Marshal.WriteInt32(app, AppSize | 0x10000); Text(app, 8, exe); Text(app, 4104, exe);
        Check(Get<F3>(0x4347A9DE)(session, profile, app), "adding " + exe);
    }
    public static void Set(IntPtr profile, uint id, uint value) {
        IntPtr s = Block(SettingSize); Marshal.WriteInt32(s, SettingSize | 0x10000);
        Marshal.WriteInt32(s, 4100, (int)id); Marshal.WriteInt32(s, 8220, (int)value);
        Check(Get<F3>(0x577DD202)(session, profile, s), "writing setting");
    }
    public static uint? Own(IntPtr profile, uint id) {
        IntPtr s = Block(SettingSize); Marshal.WriteInt32(s, SettingSize | 0x10000);
        int r = Get<FGet>(0x73BF8338)(session, profile, id, s);
        if (r == -160) return null;
        Check(r, "reading setting");
        if (Marshal.ReadInt32(s, 4108) != 0) return null;
        return (uint)Marshal.ReadInt32(s, 8220);
    }
    public static void Drop(IntPtr profile, uint id) { Check(Get<FDrop>(0xE4A26362)(session, profile, id), "removing setting"); }
    public static void Delete(IntPtr profile) { Check(Get<F2>(0x17093206)(session, profile), "deleting profile"); }
    public static void Save() { Check(Get<F1>(0xFCBC7E14)(session), "saving"); }
    public static void Close() { if (session != IntPtr.Zero) Get<F1>(0xDAD9CFF8)(session); }
}
'@

$profileName = 'Project Luna'
$id = [uint32]0x001abc0f
$backup = Join-Path $env:LOCALAPPDATA 'victory\nvidia-profile-backup.txt'
$code = 0

# The driver keys its profiles by exe name: every name Luna runs under needs the setting, not only
# luna.exe (test builds such as luna-new.exe ran with the driver's 512 MiB default). The names: luna.exe,
# victory.exe, every luna*.exe beside this script's folder and in Scarlet\, and any given with -Exe.
$root = Split-Path -Parent $PSScriptRoot
$exeNames = @('luna.exe', 'victory.exe') + $Exe
foreach ($dir in @($root, (Join-Path $root 'Scarlet'))) {
    if (Test-Path $dir) { $exeNames += Get-ChildItem -LiteralPath $dir -Filter 'luna*.exe' -File | ForEach-Object Name }
}
$exeNames = $exeNames | Where-Object { $_ } | ForEach-Object { $_.ToLowerInvariant() } | Sort-Object -Unique

# The heap's size from the card's own memory, as the driver reports it (largest NVIDIA adapter):
# 2 GB from 12 GB of VRAM up, 1 GB below (8-10 GB cards). Not from the card's model name.
$vram = 0
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0*' -ErrorAction SilentlyContinue |
    Where-Object { $_.ProviderName -like '*NVIDIA*' } |
    ForEach-Object { $m = [uint64]$_.'HardwareInformation.qwMemorySize'; if ($m -gt $vram) { $vram = $m } }
$value = if ($vram -ge 12GB -or $vram -eq 0) { [uint32]2147483648 } else { [uint32]0x40000000 }
$valueText = if ($value -eq [uint32]2147483648) { '2 GB' } else { '1 GB' }

try {
    [LunaDrs]::Open()

    if ($Status) {
        foreach ($exeName in $exeNames) {
            $owner = [LunaDrs]::Owner($exeName)
            $inName = if ($owner -ne [IntPtr]::Zero) { [LunaDrs]::NameOf($owner) }
            $now = if ($inName) { [LunaDrs]::Own($owner, $id) }
            if ($null -eq $now -or $now -lt $value) {
                Write-Host ("Status: NOT SET for {0} (wants {1})" -f $exeName, $valueText)
                $code = 1
            } else {
                Write-Host ("Status: OK for {0} (0x{1:x8} = 0x{2:x8} in '{3}')" -f $exeName, $id, $now, $inName)
            }
        }
    }
    elseif ($Remove) {
        if (-not (Test-Path $backup)) { Write-Host "No backup at $backup; nothing to restore." }
        else {
            # One line per profile changed, the first change of each kept (`name|old value or none|made`).
            foreach ($line in Get-Content $backup) {
                if (-not $line.Trim()) { continue }
                $pName, $old, $made = $line -split '\|'
                $p = [LunaDrs]::Find($pName)
                if ($p -eq [IntPtr]::Zero) { Write-Host "Profile '$pName' not found; skipped."; continue }
                if ($made -eq 'made') { [LunaDrs]::Delete($p) }
                elseif ($old -ne 'none') { [LunaDrs]::Set($p, $id, [uint32]$old) }
                elseif ($null -ne [LunaDrs]::Own($p, $id)) { [LunaDrs]::Drop($p, $id) }
            }
            [LunaDrs]::Save()
            Remove-Item -LiteralPath $backup -Force
            Write-Host 'Restored previous NVIDIA driver settings. Restart the game.'
        }
    }
    else {
        $noted = @{}
        if (Test-Path $backup) { foreach ($line in Get-Content $backup) { if ($line.Trim()) { $noted[($line -split '\|')[0]] = $true } } }
        $changed = $false
        foreach ($exeName in $exeNames) {
            $owner = [LunaDrs]::Owner($exeName)
            $inName = if ($owner -ne [IntPtr]::Zero) { [LunaDrs]::NameOf($owner) }
            $made = ''
            if ($inName) { $target = $owner; $targetName = $inName }
            else {
                $target = [LunaDrs]::Find($profileName)
                if ($target -eq [IntPtr]::Zero) { $target = [LunaDrs]::Create($profileName); $made = 'made' }
                $targetName = $profileName
            }
            $old = [LunaDrs]::Own($target, $id)
            if ($null -ne $old -and $old -ge $value) {
                if (-not $inName) { [LunaDrs]::AddApp($target, $exeName); $changed = $true }
                Write-Host ("{0}: already 0x{1:x8} in '{2}'" -f $exeName, $old, $targetName)
                continue
            }
            if (-not $noted[$targetName]) {
                $was = if ($null -eq $old) { 'none' } else { '0x{0:x8}' -f $old }
                New-Item -ItemType Directory -Path (Split-Path -Parent $backup) -Force | Out-Null
                Add-Content -LiteralPath $backup -Encoding utf8 -Value "$targetName|$was|$made"
                $noted[$targetName] = $true
            }
            [LunaDrs]::Set($target, $id, $value)
            if (-not $inName) { [LunaDrs]::AddApp($target, $exeName) }
            $changed = $true
            Write-Host ("{0}: 0x{1:x8} = 0x{2:x8} ({3} shader heap) in '{4}'" -f $exeName, $id, $value, $valueText, $targetName)
        }
        if ($changed) { [LunaDrs]::Save(); Write-Host 'Saved. Restart the game.' }
    }
}
catch {
    Write-Host "NVIDIA profile error: $($_.Exception.Message)"
    $code = 2
}
finally {
    [LunaDrs]::Close()
}
exit $code
