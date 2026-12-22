#Requires -Version 5.1
<#
.SYNOPSIS
    HARDSLATE v1.4.0 - Counter-Strike 2 & FACEIT Hardware Audit, Topology & Match Utility.
    Launch directly via: irm https://hardslate.com/hardslate.ps1 | iex
    100% Ring-3 User-Mode | Zero .sys Drivers | 7-Bit ASCII Clean
#>
[CmdletBinding()]
param(
    [Parameter()][string]$ProfilePath = "",
    [Parameter()][switch]$ExportIntake,
    [Parameter()][string]$RigTag = "",
    [Parameter()][string]$IntakeOutputPath = "",
    [Parameter()][switch]$AuditOnly,
    [Parameter()][switch]$ApplyBaseline,
    [Parameter()][switch]$EnterMatch,
    [Parameter()][switch]$ExitMatch,
    [Parameter()][switch]$ToggleMatchMode,
    [Parameter()][switch]$InstallShortcuts,
    [Parameter()][switch]$ValidateUi,
    [Parameter()][switch]$WhatIfSwitch
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:HardslateEntryScriptPath = $PSCommandPath
$script:HardslateLiteRepoRoot    = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { "" }
$script:HardslateSelfScriptText  = if ([string]::IsNullOrWhiteSpace($PSCommandPath) -and $null -ne $MyInvocation.MyCommand.ScriptBlock) {
    $MyInvocation.MyCommand.ScriptBlock.ToString()
} else { "" }

# ============================================================================
# HARDSLATE // MODULE 01: RING-3 NATIVE WIN32 & COM INTEROP (PS 5.1 / C# 5.0)
# 100% User-Mode Ring-3 | Zero .sys Drivers | Zero Process Injection | 7-Bit ASCII
# ============================================================================

$script:HardslateLiteVersion = "1.4.0"
if (-not (Get-Variable -Name HardslateEntryScriptPath -Scope Script -ErrorAction SilentlyContinue)) {
    $script:HardslateEntryScriptPath = ""
}
if (-not (Get-Variable -Name HardslateLiteRepoRoot -Scope Script -ErrorAction SilentlyContinue)) {
    $script:HardslateLiteRepoRoot = ""
}
$script:HardslateLiteAppDir  = if (-not [string]::IsNullOrWhiteSpace($env:HARDSLATE_LITE_HOME)) {
    $env:HARDSLATE_LITE_HOME
} else {
    [System.IO.Path]::Combine($env:LOCALAPPDATA, "HardslateLite")
}
$script:HardslateLiteLogPath = $null
$script:HardslateUtf8NoBom   = New-Object System.Text.UTF8Encoding($false)

function Format-HardslateSafeText {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return "" }
    $out = $Text
    if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        $patLocal = [regex]::Escape($env:LOCALAPPDATA.TrimEnd('\'))
        $out = [regex]::Replace($out, ('(?i)' + $patLocal), '%LOCALAPPDATA%')
    }
    if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
        $patUser = [regex]::Escape($env:USERPROFILE.TrimEnd('\'))
        $out = [regex]::Replace($out, ('(?i)' + $patUser), '~')
    }
    if (-not [string]::IsNullOrWhiteSpace($env:USERNAME) -and $env:USERNAME.Length -ge 2) {
        $patName = '\\Users\\' + [regex]::Escape($env:USERNAME) + '(?=\\|$)'
        $out = [regex]::Replace($out, ('(?i)' + $patName), '\Users\~')
    }
    return $out
}

function Initialize-HardslateLiteStorage {
    try {
        if (-not [System.IO.Directory]::Exists($script:HardslateLiteAppDir)) {
            $null = [System.IO.Directory]::CreateDirectory($script:HardslateLiteAppDir)
        }
    } catch {
        $script:HardslateLiteAppDir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "HardslateLite")
    }
    foreach ($sub in @("", "cache", "backups", "state", "logs", "profiles", "intakes")) {
        $dir = if ([string]::IsNullOrEmpty($sub)) { $script:HardslateLiteAppDir } else { [System.IO.Path]::Combine($script:HardslateLiteAppDir, $sub) }
        if (-not [System.IO.Directory]::Exists($dir)) {
            $null = [System.IO.Directory]::CreateDirectory($dir)
        }
    }
}

function Get-HardslateLiteRoot {
    if (-not [string]::IsNullOrWhiteSpace($script:HardslateLiteRepoRoot) -and [System.IO.Directory]::Exists($script:HardslateLiteRepoRoot)) {
        return $script:HardslateLiteRepoRoot
    }
    Initialize-HardslateLiteStorage
    return $script:HardslateLiteAppDir
}

function Initialize-HardslateLiteLog {
    param([string]$Component = "HardslateLite")
    Initialize-HardslateLiteStorage
    $logDir = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "logs")
    try {
        $old = @(Get-ChildItem -LiteralPath $logDir -Filter ("{0}_*.log" -f $Component) -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTimeUtc -Descending | Select-Object -Skip 19)
        foreach ($f in $old) {
            try { [System.IO.File]::Delete($f.FullName) } catch {}
        }
    } catch {}
    $stamp = (Get-Date).ToString("yyyyMMdd-HHmmss")
    $script:HardslateLiteLogPath = [System.IO.Path]::Combine($logDir, ("{0}_{1}.log" -f $Component, $stamp))
    $hdr = "[{0}] [INIT] Component={1} Version={2} PS={3} Admin={4}" -f `
        (Get-Date).ToString("o"), $Component, $script:HardslateLiteVersion, $PSVersionTable.PSVersion, (Test-HardslateLiteAdmin)
    [System.IO.File]::WriteAllText($script:HardslateLiteLogPath, ($hdr + [Environment]::NewLine), $script:HardslateUtf8NoBom)
    return $script:HardslateLiteLogPath
}

function Write-HardslateLiteLog {
    param(
        [ValidateSet('INFO', 'OK', 'WARN', 'ERROR', 'DRYRUN', 'NO-OP')]
        [string]$Level = 'INFO',
        [Parameter(Mandatory = $true)]
        [string]$Message,
        [scriptblock]$Sink = $null
    )
    $ts = (Get-Date).ToString("HH:mm:ss")
    $safeMsg = Format-HardslateSafeText -Text $Message
    $line = "[{0}] [{1,-6}] {2}" -f $ts, $Level, $safeMsg
    if (-not [string]::IsNullOrWhiteSpace($script:HardslateLiteLogPath)) {
        try {
            [System.IO.File]::AppendAllText($script:HardslateLiteLogPath, ($line + [Environment]::NewLine), $script:HardslateUtf8NoBom)
        } catch {}
    }
    if ($null -ne $Sink) {
        try { & $Sink $ts $Level $safeMsg } catch {}
    } else {
        $fg = switch ($Level) {
            'OK'     { 'Green' }
            'WARN'   { 'Yellow' }
            'ERROR'  { 'Red' }
            'DRYRUN' { 'DarkYellow' }
            'NO-OP'  { 'DarkGray' }
            default  { 'Gray' }
        }
        Write-Host $line -ForegroundColor $fg
    }
}

function Write-HardslateUtf8File {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $parent = [System.IO.Path]::GetDirectoryName($Path)
    if (-not [string]::IsNullOrWhiteSpace($parent) -and -not [System.IO.Directory]::Exists($parent)) {
        $null = [System.IO.Directory]::CreateDirectory($parent)
    }
    [System.IO.File]::WriteAllText($Path, $Content, $script:HardslateUtf8NoBom)
}

function Read-HardslateUtf8File {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not [System.IO.File]::Exists($Path)) { return "" }
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Test-HardslateLiteAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-HardslateCs2Running {
    return [bool]([System.Diagnostics.Process]::GetProcessesByName("cs2").Length -gt 0)
}

function ConvertTo-SignedAffinityIntPtr {
    param([uint64]$Mask)
    return [IntPtr]([System.BitConverter]::ToInt64([System.BitConverter]::GetBytes($Mask), 0))
}

function Get-HardslateRegValue {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name
    )
    try {
        $hive = $null
        $sub  = ""
        if ($Path.StartsWith("HKLM:\", [System.StringComparison]::OrdinalIgnoreCase)) {
            $hive = [Microsoft.Win32.Registry]::LocalMachine
            $sub  = $Path.Substring(6)
        } elseif ($Path.StartsWith("HKCU:\", [System.StringComparison]::OrdinalIgnoreCase)) {
            $hive = [Microsoft.Win32.Registry]::CurrentUser
            $sub  = $Path.Substring(6)
        }
        if ($null -ne $hive) {
            $k = $hive.OpenSubKey($sub, $false)
            if ($null -eq $k) { return $null }
            try {
                return $k.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            } finally {
                $k.Dispose()
            }
        }
    } catch {}
    return $null
}

function Format-HardslateRegValueForLedger {
    param(
        $Value,
        [string]$Kind = 'String'
    )
    if ($null -eq $Value) { return "(unset)" }
    if ($Value -is [byte[]] -or $Kind -eq 'Binary') {
        try {
            $bytes = [byte[]]$Value
            if ($bytes.Length -eq 8) {
                $u64 = [BitConverter]::ToUInt64($bytes, 0)
                return ("0x{0:X}" -f $u64)
            }
            return ("0x" + ([BitConverter]::ToString($bytes) -replace '-', ''))
        } catch {
            return "(binary)"
        }
    }
    if ($Kind -eq 'DWord') {
        try {
            $u32 = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int64]$Value), 0)
            if ($u32 -eq [uint32]0xFFFFFFFF) { return "0xFFFFFFFF" }
            return ([string]$u32)
        } catch {
            return [string]$Value
        }
    }
    return [string]$Value
}

function Set-HardslateRegValue {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)]$Value,
        [ValidateSet('DWord', 'QWord', 'String', 'Binary')]
        [string]$Kind = 'DWord',
        [bool]$WhatIf = $false,
        [scriptblock]$LogSink = $null,
        [string]$Domain = 'REGISTRY',
        [object]$ChangeList = $null
    )
    $cur = Get-HardslateRegValue -Path $Path -Name $Name
    $same = $false
    if ($null -ne $cur) {
        if ($Kind -eq 'DWord') {
            try {
                $u1 = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int64]$cur), 0)
                $u2 = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int64]$Value), 0)
                $same = ($u1 -eq $u2)
            } catch { $same = ([string]$cur -eq [string]$Value) }
        } elseif ($Kind -eq 'QWord') {
            try { $same = ([uint64]$cur -eq [uint64]$Value) } catch { $same = ([string]$cur -eq [string]$Value) }
        } elseif ($Kind -eq 'Binary') {
            $b1 = [byte[]]$cur
            $b2 = [byte[]]$Value
            if ($b1.Length -eq $b2.Length) {
                $same = $true
                for ($i = 0; $i -lt $b1.Length; $i++) { if ($b1[$i] -ne $b2[$i]) { $same = $false; break } }
            }
        } else {
            $same = ([string]$cur -eq [string]$Value)
        }
    }
    if ($same) {
        Write-HardslateLiteLog -Level 'NO-OP' -Message ("Already locked: {0} [{1}] = {2}" -f $Path, $Name, $Value) -Sink $LogSink
        return $false
    }
    $beforeStr = Format-HardslateRegValueForLedger -Value $cur -Kind $Kind
    $afterStr  = Format-HardslateRegValueForLedger -Value $Value -Kind $Kind
    if ($null -ne $ChangeList) {
        $null = $ChangeList.Add([PSCustomObject]@{
            Domain       = $Domain
            Target       = ("{0} [{1}]" -f $Path, $Name)
            Before       = $beforeStr
            After        = $afterStr
            AutoRollback = $true
        })
    }
    if ($WhatIf) {
        Write-HardslateLiteLog -Level 'DRYRUN' -Message ("Would set: {0} [{1}] ({2}) = {3} (was {4})" -f $Path, $Name, $Kind, $afterStr, $beforeStr) -Sink $LogSink
        return $true
    }
    if (-not (Test-Path -LiteralPath $Path)) {
        $null = New-Item -Path $Path -Force -ErrorAction Stop
    }
    Set-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -Type $Kind -Force -ErrorAction Stop
    Write-HardslateLiteLog -Level 'OK' -Message ("Applied: {0} [{1}] = {2}" -f $Path, $Name, $afterStr) -Sink $LogSink
    return $true
}

function Remove-HardslateRegValue {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name,
        [bool]$WhatIf = $false,
        [scriptblock]$LogSink = $null,
        [string]$Domain = 'REGISTRY',
        [object]$ChangeList = $null
    )
    $cur = Get-HardslateRegValue -Path $Path -Name $Name
    if ($null -eq $cur) { return $false }
    $beforeStr = Format-HardslateRegValueForLedger -Value $cur -Kind $(if ($cur -is [byte[]]) { 'Binary' } else { 'String' })
    if ($null -ne $ChangeList) {
        $null = $ChangeList.Add([PSCustomObject]@{
            Domain       = $Domain
            Target       = ("{0} [{1}]" -f $Path, $Name)
            Before       = $beforeStr
            After        = "(removed)"
            AutoRollback = $true
        })
    }
    if ($WhatIf) {
        Write-HardslateLiteLog -Level 'DRYRUN' -Message ("Would remove value: {0} [{1}] (was {2})" -f $Path, $Name, $beforeStr) -Sink $LogSink
        return $true
    }
    Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -ErrorAction SilentlyContinue
    Write-HardslateLiteLog -Level 'OK' -Message ("Removed override: {0} [{1}]" -f $Path, $Name) -Sink $LogSink
    return $true
}

# ----------------------------------------------------------------------------
# Byte-Cached Precompiled C# 5.0 Interop Assembly (Windows PowerShell 5.1 Safe)
# ----------------------------------------------------------------------------
function Initialize-HardslateLiteNative {
    if (([System.Management.Automation.PSTypeName]'HardslateLiteNative.SiliconInterop').Type) {
        return
    }
    Initialize-HardslateLiteStorage

    $csharpSource = @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace HardslateLiteNative
{
    public class AuditRowItem : INotifyPropertyChanged
    {
        private string _status;
        private string _domain;
        private string _check;
        private string _detail;
        private string _fixHint;

        public string Status
        {
            get { return _status; }
            set { if (_status != value) { _status = value; Notify("Status"); } }
        }
        public string Domain
        {
            get { return _domain; }
            set { if (_domain != value) { _domain = value; Notify("Domain"); } }
        }
        public string Check
        {
            get { return _check; }
            set { if (_check != value) { _check = value; Notify("Check"); } }
        }
        public string Detail
        {
            get { return _detail; }
            set { if (_detail != value) { _detail = value; Notify("Detail"); } }
        }
        public string FixHint
        {
            get { return _fixHint; }
            set { if (_fixHint != value) { _fixHint = value; Notify("FixHint"); } }
        }

        public event PropertyChangedEventHandler PropertyChanged;
        private void Notify(string prop)
        {
            PropertyChangedEventHandler h = PropertyChanged;
            if (h != null) h(this, new PropertyChangedEventArgs(prop));
        }
    }

    public static class DwmWindowInterop
    {
        private const int DWMWA_USE_IMMERSIVE_DARK_MODE_OLD = 19;
        private const int DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
        private const int DWMWA_BORDER_COLOR = 34;
        private const int DWMWA_CAPTION_COLOR = 35;
        private const int DWMWA_TEXT_COLOR = 36;

        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        public static void ApplyDarkObsidianFrame(IntPtr hwnd)
        {
            if (hwnd == IntPtr.Zero) return;
            try
            {
                int dark = 1;
                if (DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, ref dark, 4) != 0)
                {
                    DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE_OLD, ref dark, 4);
                }
                // Win32 COLORREF (0x00BBGGRR) matching hardslate.com tokens:
                // Caption #0A0B0E -> 0x000E0B0A | Border #262D3B -> 0x003B2D26 | Text #EDEFF4 -> 0x00F4EFED
                int caption = 0x000E0B0A;
                int border = 0x003B2D26;
                int text = 0x00F4EFED;
                DwmSetWindowAttribute(hwnd, DWMWA_CAPTION_COLOR, ref caption, 4);
                DwmSetWindowAttribute(hwnd, DWMWA_BORDER_COLOR, ref border, 4);
                DwmSetWindowAttribute(hwnd, DWMWA_TEXT_COLOR, ref text, 4);
            }
            catch { }
        }
    }

    public class CoreGroupInfo
    {
        public int CoreIndex { get; set; }
        public ulong LogicalMask { get; set; }
        public string MaskHex { get; set; }
        public int[] LogicalCpus { get; set; }
        public int ThreadCount { get; set; }
        public int EfficiencyClass { get; set; }
        public bool IsSmt { get; set; }
    }

    public class L3CacheGroupInfo
    {
        public int GroupIndex { get; set; }
        public int SizeMiB { get; set; }
        public ulong LogicalMask { get; set; }
        public string MaskHex { get; set; }
        public int[] LogicalCpus { get; set; }
    }

    public class SmbiosDimmInfo
    {
        public string DeviceLocator { get; set; }
        public string BankLabel { get; set; }
        public double CapacityGiB { get; set; }
        public int ConfiguredMTs { get; set; }
        public int JedecMTs { get; set; }
        public string Manufacturer { get; set; }
        public string PartNumber { get; set; }
    }

    public class SiliconTopologyReport
    {
        public int PhysicalCores { get; set; }
        public int LogicalProcessors { get; set; }
        public int PCoreCount { get; set; }
        public int ECoreCount { get; set; }
        public ulong PCoreMask { get; set; }
        public ulong ECoreMask { get; set; }
        public bool SmtActive { get; set; }
        public bool IsHybrid { get; set; }
        public int L3GroupCount { get; set; }
        public int MaxL3GroupMiB { get; set; }
        public int MinL3GroupMiB { get; set; }
        public int InstalledRamGiB { get; set; }
        public CoreGroupInfo[] Cores { get; set; }
        public L3CacheGroupInfo[] L3Groups { get; set; }
    }

    public static class SiliconInterop
    {
        private const uint SPI_GETMOUSE = 0x0003;
        private const uint SPI_SETMOUSE = 0x0004;
        private const uint SPIF_UPDATEINIFILE = 0x01;
        private const uint SPIF_SENDCHANGE = 0x02;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        private struct MEMORYSTATUSEX
        {
            public uint dwLength;
            public uint dwMemoryLoad;
            public ulong ullTotalPhys;
            public ulong ullAvailPhys;
            public ulong ullTotalPageFile;
            public ulong ullAvailPageFile;
            public ulong ullTotalVirtual;
            public ulong ullAvailVirtual;
            public ulong ullAvailExtendedVirtual;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct SYSTEM_CODEINTEGRITY_INFORMATION
        {
            public uint Length;
            public uint CodeIntegrityOptions;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct TPM_DEVICE_INFO
        {
            public uint structVersion;
            public uint tpmVersion;
            public uint tpmInterfaceType;
            public uint tpmImpRevision;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetLogicalProcessorInformationEx(int RelationshipType, IntPtr Buffer, ref uint ReturnedLength);

        [DllImport("kernel32.dll")]
        private static extern bool GetPhysicallyInstalledSystemMemory(out ulong TotalMemoryInKilobytes);

        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        private static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

        [DllImport("ntdll.dll")]
        private static extern int NtQuerySystemInformation(int SystemInformationClass, out byte SystemInformation, int SystemInformationLength, out int ReturnLength);

        [DllImport("ntdll.dll", EntryPoint = "NtQuerySystemInformation")]
        private static extern int NtQueryCodeIntegrity(int SystemInformationClass, ref SYSTEM_CODEINTEGRITY_INFORMATION SystemInformation, int SystemInformationLength, out int ReturnLength);

        [DllImport("tbs.dll")]
        private static extern uint Tbsi_GetDeviceInfo(uint Size, out TPM_DEVICE_INFO Info);

        [DllImport("kernel32.dll")]
        private static extern uint GetSystemFirmwareTable(uint FirmwareTableProviderSignature, uint FirmwareTableID, byte[] pFirmwareTableBuffer, uint BufferSize);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool SystemParametersInfo(uint uiAction, uint uiParam, int[] pvParam, uint fWinIni);

        private static int PopCount(ulong mask)
        {
            int c = 0;
            while (mask != 0)
            {
                c += (int)(mask & 1UL);
                mask >>= 1;
            }
            return c;
        }

        private static int[] ExpandMask(ulong mask)
        {
            List<int> list = new List<int>();
            for (int bit = 0; bit < 64; bit++)
            {
                if ((mask & (1UL << bit)) != 0) list.Add(bit);
            }
            return list.ToArray();
        }

        public static SiliconTopologyReport QueryTopology()
        {
            SiliconTopologyReport rep = new SiliconTopologyReport();
            rep.LogicalProcessors = Environment.ProcessorCount;
            rep.Cores = new CoreGroupInfo[0];
            rep.L3Groups = new L3CacheGroupInfo[0];

            ulong memKb = 0;
            if (GetPhysicallyInstalledSystemMemory(out memKb) && memKb > 0)
            {
                rep.InstalledRamGiB = (int)Math.Round(memKb / (1024.0 * 1024.0));
            }
            else
            {
                MEMORYSTATUSEX ms = new MEMORYSTATUSEX();
                ms.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
                if (GlobalMemoryStatusEx(ref ms) && ms.ullTotalPhys > 0)
                {
                    rep.InstalledRamGiB = (int)Math.Round(ms.ullTotalPhys / (1024.0 * 1024.0 * 1024.0));
                }
            }

            // 1. RelationProcessorCore (0)
            uint lenCore = 0;
            GetLogicalProcessorInformationEx(0, IntPtr.Zero, ref lenCore);
            if (lenCore > 0)
            {
                IntPtr buf = Marshal.AllocHGlobal((int)lenCore);
                try
                {
                    if (GetLogicalProcessorInformationEx(0, buf, ref lenCore))
                    {
                        List<CoreGroupInfo> cores = new List<CoreGroupInfo>();
                        byte maxEff = 0;
                        byte minEff = 255;
                        int totalLogical = 0;
                        bool anySmt = false;
                        int offset = 0;
                        int idx = 0;
                        while (offset + 8 <= (int)lenCore)
                        {
                            int rel = Marshal.ReadInt32(buf, offset);
                            int sz = Marshal.ReadInt32(buf, offset + 4);
                            if (sz <= 0 || offset + sz > (int)lenCore) break;
                            if (rel == 0 && sz >= 48)
                            {
                                byte flags = Marshal.ReadByte(buf, offset + 8);
                                byte eff = Marshal.ReadByte(buf, offset + 9);
                                ulong mask = (ulong)Marshal.ReadInt64(buf, offset + 32);
                                int threads = PopCount(mask);
                                bool smt = (threads > 1 || (flags & 0x1) != 0);
                                if (smt) anySmt = true;
                                if (eff > maxEff) maxEff = eff;
                                if (eff < minEff) minEff = eff;
                                totalLogical += threads;

                                CoreGroupInfo ci = new CoreGroupInfo();
                                ci.CoreIndex = idx++;
                                ci.LogicalMask = mask;
                                ci.MaskHex = string.Format("0x{0:X}", mask);
                                ci.LogicalCpus = ExpandMask(mask);
                                ci.ThreadCount = threads;
                                ci.EfficiencyClass = eff;
                                ci.IsSmt = smt;
                                cores.Add(ci);
                            }
                            offset += sz;
                        }

                        rep.Cores = cores.ToArray();
                        rep.PhysicalCores = cores.Count;
                        if (totalLogical > 0) rep.LogicalProcessors = totalLogical;
                        rep.SmtActive = anySmt;

                        if (cores.Count > 0 && maxEff > minEff)
                        {
                            rep.IsHybrid = true;
                            int pCnt = 0;
                            int eCnt = 0;
                            ulong pMask = 0;
                            ulong eMask = 0;
                            for (int i = 0; i < cores.Count; i++)
                            {
                                if (cores[i].EfficiencyClass == maxEff)
                                {
                                    pCnt++;
                                    pMask |= cores[i].LogicalMask;
                                }
                                else
                                {
                                    eCnt++;
                                    eMask |= cores[i].LogicalMask;
                                }
                            }
                            rep.PCoreCount = pCnt;
                            rep.ECoreCount = eCnt;
                            rep.PCoreMask = pMask;
                            rep.ECoreMask = eMask;
                        }
                        else
                        {
                            rep.IsHybrid = false;
                            rep.PCoreCount = cores.Count;
                            rep.ECoreCount = 0;
                            ulong pMask = 0;
                            for (int i = 0; i < cores.Count; i++) pMask |= cores[i].LogicalMask;
                            rep.PCoreMask = pMask;
                            rep.ECoreMask = 0;
                        }
                    }
                }
                finally
                {
                    Marshal.FreeHGlobal(buf);
                }
            }

            // 2. RelationCache (2) -> L3 Cache / CCD Groups
            uint lenCache = 0;
            GetLogicalProcessorInformationEx(2, IntPtr.Zero, ref lenCache);
            if (lenCache > 0)
            {
                IntPtr buf = Marshal.AllocHGlobal((int)lenCache);
                try
                {
                    if (GetLogicalProcessorInformationEx(2, buf, ref lenCache))
                    {
                        List<L3CacheGroupInfo> l3s = new List<L3CacheGroupInfo>();
                        int offset = 0;
                        int gIdx = 0;
                        while (offset + 8 <= (int)lenCache)
                        {
                            int rel = Marshal.ReadInt32(buf, offset);
                            int sz = Marshal.ReadInt32(buf, offset + 4);
                            if (sz <= 0 || offset + sz > (int)lenCache) break;
                            if (rel == 2 && sz >= 56)
                            {
                                byte level = Marshal.ReadByte(buf, offset + 8);
                                if (level == 3)
                                {
                                    uint cacheBytes = (uint)Marshal.ReadInt32(buf, offset + 12);
                                    // GROUP_AFFINITY starts at offset + 40 on x64 CACHE_RELATIONSHIP
                                    ulong mask = (ulong)Marshal.ReadInt64(buf, offset + 40);
                                    int mib = (int)Math.Round(cacheBytes / (1024.0 * 1024.0));
                                    L3CacheGroupInfo l3 = new L3CacheGroupInfo();
                                    l3.GroupIndex = gIdx++;
                                    l3.SizeMiB = mib;
                                    l3.LogicalMask = mask;
                                    l3.MaskHex = string.Format("0x{0:X}", mask);
                                    l3.LogicalCpus = ExpandMask(mask);
                                    l3s.Add(l3);
                                }
                            }
                            offset += sz;
                        }
                        rep.L3Groups = l3s.ToArray();
                        rep.L3GroupCount = l3s.Count;
                        if (l3s.Count > 0)
                        {
                            int maxL3 = 0;
                            int minL3 = int.MaxValue;
                            for (int i = 0; i < l3s.Count; i++)
                            {
                                if (l3s[i].SizeMiB > maxL3) maxL3 = l3s[i].SizeMiB;
                                if (l3s[i].SizeMiB < minL3) minL3 = l3s[i].SizeMiB;
                            }
                            rep.MaxL3GroupMiB = maxL3;
                            rep.MinL3GroupMiB = minL3;
                        }
                    }
                }
                finally
                {
                    Marshal.FreeHGlobal(buf);
                }
            }

            return rep;
        }

        private static string GetSmbiosString(List<string> strings, int oneBasedIdx)
        {
            if (oneBasedIdx <= 0 || oneBasedIdx > strings.Count) return "";
            return (strings[oneBasedIdx - 1] ?? "").Trim();
        }

        public static SmbiosDimmInfo[] QuerySmbiosDimms()
        {
            List<SmbiosDimmInfo> list = new List<SmbiosDimmInfo>();
            try
            {
                byte[] buf = null;
                const uint RSMB = 0x52534D42u;
                uint sz = GetSystemFirmwareTable(RSMB, 0, null, 0);
                if (sz > 8 && sz <= 262144)
                {
                    byte[] tmp = new byte[sz];
                    if (GetSystemFirmwareTable(RSMB, 0, tmp, sz) == sz) buf = tmp;
                }
                if (buf == null)
                {
                    using (RegistryKey rk = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Services\mssmbios\Data", false))
                    {
                        if (rk != null) buf = rk.GetValue("SMBiosData") as byte[];
                    }
                }
                if (buf == null || buf.Length <= 8) return list.ToArray();

                int pos = 8;
                int end = buf.Length;
                while (pos + 4 <= end)
                {
                    byte type = buf[pos];
                    byte len = buf[pos + 1];
                    if (len < 4 || pos + len > end) break;

                    int strPos = pos + len;
                    List<string> strs = new List<string>();
                    while (strPos < end)
                    {
                        if (buf[strPos] == 0)
                        {
                            strPos++;
                            if (strPos < end && buf[strPos] == 0) { strPos++; break; }
                            break;
                        }
                        int sStart = strPos;
                        while (strPos < end && buf[strPos] != 0) strPos++;
                        strs.Add(Encoding.ASCII.GetString(buf, sStart, strPos - sStart));
                        if (strPos < end && buf[strPos] == 0) strPos++;
                        if (strPos < end && buf[strPos] == 0) { strPos++; break; }
                    }

                    if (type == 17 && len >= 0x16)
                    {
                        ushort rawSize = BitConverter.ToUInt16(buf, pos + 0x0C);
                        if (rawSize != 0 && rawSize != 0xFFFF)
                        {
                            double mib = 0.0;
                            if (rawSize == 0x7FFF && len >= 0x20)
                                mib = (double)(BitConverter.ToUInt32(buf, pos + 0x1C) & 0x7FFFFFFFu);
                            else if ((rawSize & 0x8000) != 0)
                                mib = (rawSize & 0x7FFF) / 1024.0;
                            else
                                mib = rawSize;

                            if (mib > 0)
                            {
                                int jedec = (int)BitConverter.ToUInt16(buf, pos + 0x15);
                                int cfgSpd = (len >= 0x22) ? (int)BitConverter.ToUInt16(buf, pos + 0x20) : jedec;
                                if (cfgSpd <= 0) cfgSpd = jedec;

                                SmbiosDimmInfo d = new SmbiosDimmInfo();
                                d.DeviceLocator = (len > 0x10) ? GetSmbiosString(strs, buf[pos + 0x10]) : "";
                                d.BankLabel = (len > 0x11) ? GetSmbiosString(strs, buf[pos + 0x11]) : "";
                                d.CapacityGiB = Math.Round(mib / 1024.0, 1);
                                d.JedecMTs = jedec;
                                d.ConfiguredMTs = cfgSpd;
                                d.Manufacturer = (len > 0x17) ? GetSmbiosString(strs, buf[pos + 0x17]) : "";
                                d.PartNumber = (len > 0x1A) ? GetSmbiosString(strs, buf[pos + 0x1A]) : "";
                                list.Add(d);
                            }
                        }
                    }
                    else if (type == 127)
                    {
                        break;
                    }

                    pos = strPos;
                }
            }
            catch { }
            return list.ToArray();
        }

        public static bool DisablePointerPrecisionLive()
        {
            int[] mouseParams = new int[] { 0, 0, 0 };
            return SystemParametersInfo(SPI_SETMOUSE, 0, mouseParams, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE);
        }

        public static bool SetMouseParametersLive(int threshold1, int threshold2, int speed)
        {
            int[] mouseParams = new int[] { threshold1, threshold2, speed };
            return SystemParametersInfo(SPI_SETMOUSE, 0, mouseParams, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE);
        }

        public static int QueryKernelDmaGuard()
        {
            try
            {
                byte val = 0;
                int retLen = 0;
                if (NtQuerySystemInformation(202, out val, 1, out retLen) == 0) return (int)val;
            }
            catch { }
            return -1;
        }

        public static int QueryCodeIntegrityOptions()
        {
            try
            {
                SYSTEM_CODEINTEGRITY_INFORMATION info = new SYSTEM_CODEINTEGRITY_INFORMATION();
                info.Length = (uint)Marshal.SizeOf(typeof(SYSTEM_CODEINTEGRITY_INFORMATION));
                int retLen = 0;
                if (NtQueryCodeIntegrity(103, ref info, (int)info.Length, out retLen) == 0)
                    return (int)info.CodeIntegrityOptions;
            }
            catch { }
            return -1;
        }

        public static int QueryTpmVersionTbs()
        {
            try
            {
                TPM_DEVICE_INFO info;
                if (Tbsi_GetDeviceInfo((uint)Marshal.SizeOf(typeof(TPM_DEVICE_INFO)), out info) == 0)
                    return (int)info.tpmVersion;
            }
            catch { }
            return -1;
        }
    }

    // ------------------------------------------------------------------------
    // Full CfgMgr32 USB Hop/Parent/Sibling & PCIe Link/ReBAR/MSI Inspector
    // ------------------------------------------------------------------------
    public class UsbTopologyNode
    {
        public string InstanceId { get; set; }
        public string DisplayName { get; set; }
        public string FriendlyName { get; set; }
        public string BusReportedName { get; set; }
        public string Service { get; set; }
        public string DeviceClass { get; set; }
        public string LocationInfo { get; set; }
        public int PortNumber { get; set; }
        public string ImmediateParentId { get; set; }
        public string ImmediateParentName { get; set; }
        public string RootHubId { get; set; }
        public string RootControllerId { get; set; }
        public string RootControllerName { get; set; }
        public int HopDepth { get; set; }
        public bool IsDirectRootPort { get; set; }
        public bool HasThirdPartyBridge { get; set; }
        public string BridgeWarning { get; set; }
        public bool IsHub { get; set; }
        public bool IsMouse { get; set; }
        public bool IsKeyboard { get; set; }
        public bool IsAudio { get; set; }
        public bool IsWirelessReceiver { get; set; }
        public string[] ParentChain { get; set; }
    }

    public class PciDeviceTopologyNode
    {
        public string InstanceId { get; set; }
        public string FriendlyName { get; set; }
        public string DeviceClass { get; set; }
        public string Service { get; set; }
        public int CurrentLinkWidth { get; set; }
        public int MaxLinkWidth { get; set; }
        public int CurrentLinkSpeedGen { get; set; }
        public int MaxLinkSpeedGen { get; set; }
        public bool HwMsiSupported { get; set; }
        public int MsiEnabledReg { get; set; }
        public int IrqPolicyReg { get; set; }
        public ulong IrqMaskReg { get; set; }
        public string IrqMaskHex { get; set; }
        public bool LargeBarDetected { get; set; }
    }

    public static class UsbPciInterop
    {
        private const uint CM_LOCATE_DEVNODE_NORMAL = 0x00000000;
        private const uint CM_DRP_DEVICEDESC = 0x00000001;
        private const uint CM_DRP_SERVICE = 0x00000005;
        private const uint CM_DRP_CLASS = 0x00000008;
        private const uint CM_DRP_FRIENDLYNAME = 0x0000000D;
        private const uint CM_DRP_LOCATION_INFORMATION = 0x0000000E;
        private const uint CM_DRP_ADDRESS = 0x0000001D;

        [StructLayout(LayoutKind.Sequential)]
        private struct DEVPROPKEY
        {
            public Guid fmtid;
            public uint pid;
        }

        private static readonly Guid PciPropGuid = new Guid("3ab22e31-8264-4b4e-9af5-a8d2d8e33e62");
        private static readonly DEVPROPKEY DEVPKEY_BusReportedDesc = new DEVPROPKEY
        {
            fmtid = new Guid("540b947e-8b40-45bc-a8a2-6a0b894cbda2"),
            pid = 4
        };
        private static readonly DEVPROPKEY DEVPKEY_Children = new DEVPROPKEY
        {
            fmtid = new Guid("4340a6c5-93fa-4706-972c-7b648008a5a7"),
            pid = 9
        };

        [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
        private static extern int CM_Locate_DevNodeW(out uint pdnDevInst, string pDeviceID, uint ulFlags);

        [DllImport("cfgmgr32.dll")]
        private static extern int CM_Get_Parent(out uint pdnDevInst, uint dnDevInst, uint ulFlags);

        [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
        private static extern int CM_Get_Device_IDW(uint dnDevInst, StringBuilder Buffer, int BufferLen, uint ulFlags);

        [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
        private static extern int CM_Get_DevNode_Registry_PropertyW(uint dnDevInst, uint ulProperty, out uint pulRegDataType, byte[] Buffer, ref uint pulLength, uint ulFlags);

        [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
        private static extern int CM_Get_DevNode_PropertyW(uint dnDevInst, ref DEVPROPKEY PropertyKey, out uint PropertyType, byte[] PropertyBuffer, ref uint PropertyBufferSize, uint ulFlags);

        private static string ReadRegString(uint devInst, uint propId)
        {
            uint len = 512;
            uint regType = 0;
            byte[] buf = new byte[len];
            if (CM_Get_DevNode_Registry_PropertyW(devInst, propId, out regType, buf, ref len, 0) == 0 && len > 2)
            {
                return Encoding.Unicode.GetString(buf, 0, (int)len).TrimEnd('\0').Trim();
            }
            return "";
        }

        private static int ReadRegDword(uint devInst, uint propId)
        {
            uint len = 4;
            uint regType = 0;
            byte[] buf = new byte[4];
            if (CM_Get_DevNode_Registry_PropertyW(devInst, propId, out regType, buf, ref len, 0) == 0 && len >= 4)
            {
                return BitConverter.ToInt32(buf, 0);
            }
            return -1;
        }

        private static string ReadDevPropString(uint devInst, DEVPROPKEY pk)
        {
            uint len = 512;
            uint pType = 0;
            byte[] buf = new byte[len];
            if (CM_Get_DevNode_PropertyW(devInst, ref pk, out pType, buf, ref len, 0) == 0 && len > 2)
            {
                return Encoding.Unicode.GetString(buf, 0, (int)len).TrimEnd('\0').Trim();
            }
            return "";
        }

        private static string[] ReadDevPropStringList(uint devInst, DEVPROPKEY pk)
        {
            uint len = 4096;
            uint pType = 0;
            byte[] buf = new byte[len];
            if (CM_Get_DevNode_PropertyW(devInst, ref pk, out pType, buf, ref len, 0) == 0 && len > 2)
            {
                string raw = Encoding.Unicode.GetString(buf, 0, (int)len).TrimEnd('\0');
                if (string.IsNullOrEmpty(raw)) return new string[0];
                return raw.Split(new char[] { '\0' }, StringSplitOptions.RemoveEmptyEntries);
            }
            return new string[0];
        }

        private static int ReadPciIntProp(uint devInst, uint pid)
        {
            DEVPROPKEY pk = new DEVPROPKEY { fmtid = PciPropGuid, pid = pid };
            uint len = 8;
            uint pType = 0;
            byte[] buf = new byte[8];
            if (CM_Get_DevNode_PropertyW(devInst, ref pk, out pType, buf, ref len, 0) == 0 && len > 0)
            {
                if (len >= 4) return BitConverter.ToInt32(buf, 0);
                if (len == 2) return BitConverter.ToUInt16(buf, 0);
                return buf[0];
            }
            return -1;
        }

        private static string GetBestName(uint devInst)
        {
            string bus = ReadDevPropString(devInst, DEVPKEY_BusReportedDesc);
            string fn = ReadRegString(devInst, CM_DRP_FRIENDLYNAME);
            string desc = ReadRegString(devInst, CM_DRP_DEVICEDESC);
            if (!string.IsNullOrEmpty(bus) &&
                !string.Equals(bus, "USB Composite Device", StringComparison.OrdinalIgnoreCase) &&
                !string.Equals(bus, "USB Input Device", StringComparison.OrdinalIgnoreCase))
            {
                return bus;
            }
            if (!string.IsNullOrEmpty(fn)) return fn;
            return desc;
        }

        private static void ClassifySubtreeRoles(string instanceId, int depth, ref bool isMouse, ref bool isKeyboard, ref bool isAudio)
        {
            if (depth > 3) return;
            uint devInst;
            if (CM_Locate_DevNodeW(out devInst, instanceId, CM_LOCATE_DEVNODE_NORMAL) != 0) return;

            string cls = ReadRegString(devInst, CM_DRP_CLASS);
            string svc = ReadRegString(devInst, CM_DRP_SERVICE);
            string desc = ReadRegString(devInst, CM_DRP_DEVICEDESC);
            if (string.Equals(cls, "Mouse", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(svc, "mouhid", StringComparison.OrdinalIgnoreCase))
            {
                isMouse = true;
            }
            if (string.Equals(cls, "Keyboard", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(svc, "kbdhid", StringComparison.OrdinalIgnoreCase))
            {
                isKeyboard = true;
            }
            if (string.Equals(cls, "MEDIA", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(cls, "AudioEndpoint", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(svc, "usbaudio", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(svc, "usbaudio2", StringComparison.OrdinalIgnoreCase) ||
                desc.IndexOf("Audio", StringComparison.OrdinalIgnoreCase) >= 0)
            {
                isAudio = true;
            }

            string[] kids = ReadDevPropStringList(devInst, DEVPKEY_Children);
            for (int i = 0; i < kids.Length; i++)
            {
                ClassifySubtreeRoles(kids[i], depth + 1, ref isMouse, ref isKeyboard, ref isAudio);
            }
        }

        private static string DetectBridgeWarning(string idOrName)
        {
            if (string.IsNullOrEmpty(idOrName)) return "";
            if (idOrName.IndexOf("VEN_1B21", StringComparison.OrdinalIgnoreCase) >= 0 ||
                idOrName.IndexOf("VID_174C", StringComparison.OrdinalIgnoreCase) >= 0 ||
                idOrName.IndexOf("ASMedia", StringComparison.OrdinalIgnoreCase) >= 0 ||
                idOrName.IndexOf("ASM107", StringComparison.OrdinalIgnoreCase) >= 0)
                return "ASMedia USB Bridge/Hub";
            if (idOrName.IndexOf("VID_2109", StringComparison.OrdinalIgnoreCase) >= 0 ||
                idOrName.IndexOf("VIA Labs", StringComparison.OrdinalIgnoreCase) >= 0)
                return "VIA Labs USB Hub";
            if (idOrName.IndexOf("VID_05E3", StringComparison.OrdinalIgnoreCase) >= 0 ||
                idOrName.IndexOf("Genesys", StringComparison.OrdinalIgnoreCase) >= 0)
                return "Genesys Logic USB Hub";
            if (idOrName.IndexOf("VID_0BDA&PID_5411", StringComparison.OrdinalIgnoreCase) >= 0 ||
                idOrName.IndexOf("VID_0BDA&PID_0411", StringComparison.OrdinalIgnoreCase) >= 0)
                return "Realtek External/Monitor USB Hub";
            if (idOrName.IndexOf("VID_0451", StringComparison.OrdinalIgnoreCase) >= 0)
                return "Texas Instruments Monitor/Desk USB Hub";
            return "";
        }

        public static UsbTopologyNode[] ScanPresentUsbTree()
        {
            List<UsbTopologyNode> list = new List<UsbTopologyNode>();
            try
            {
                using (RegistryKey usbRoot = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Enum\USB", false))
                {
                    if (usbRoot == null) return list.ToArray();
                    string[] devKeys = usbRoot.GetSubKeyNames();
                    for (int i = 0; i < devKeys.Length; i++)
                    {
                        string dk = devKeys[i];
                        if (dk.StartsWith("ROOT_HUB", StringComparison.OrdinalIgnoreCase)) continue;
                        if (dk.IndexOf("&MI_", StringComparison.OrdinalIgnoreCase) >= 0) continue;
                        if (dk.IndexOf("&LAMPARRAY", StringComparison.OrdinalIgnoreCase) >= 0) continue;

                        using (RegistryKey sub = usbRoot.OpenSubKey(dk, false))
                        {
                            if (sub == null) continue;
                            string[] insts = sub.GetSubKeyNames();
                            for (int j = 0; j < insts.Length; j++)
                            {
                                string fullId = string.Format(@"USB\{0}\{1}", dk, insts[j]);
                                uint devInst;
                                if (CM_Locate_DevNodeW(out devInst, fullId, CM_LOCATE_DEVNODE_NORMAL) != 0)
                                    continue;

                                string fname = ReadRegString(devInst, CM_DRP_FRIENDLYNAME);
                                if (string.IsNullOrEmpty(fname)) fname = ReadRegString(devInst, CM_DRP_DEVICEDESC);
                                string busName = ReadDevPropString(devInst, DEVPKEY_BusReportedDesc);
                                string svc = ReadRegString(devInst, CM_DRP_SERVICE);
                                string cls = ReadRegString(devInst, CM_DRP_CLASS);
                                string loc = ReadRegString(devInst, CM_DRP_LOCATION_INFORMATION);
                                int port = ReadRegDword(devInst, CM_DRP_ADDRESS);
                                string disp = GetBestName(devInst);

                                bool isHub = (svc.IndexOf("HUB", StringComparison.OrdinalIgnoreCase) >= 0) ||
                                             (fname.IndexOf("Hub", StringComparison.OrdinalIgnoreCase) >= 0);

                                bool isMouse = false;
                                bool isKeyboard = false;
                                bool isAudio = false;
                                if (!isHub)
                                {
                                    ClassifySubtreeRoles(fullId, 0, ref isMouse, ref isKeyboard, ref isAudio);
                                }

                                string combinedLabel = string.Format("{0} {1}", disp, fname);
                                bool isBluetooth = combinedLabel.IndexOf("Bluetooth", StringComparison.OrdinalIgnoreCase) >= 0;
                                bool isReceiver = !isBluetooth && (
                                                  combinedLabel.IndexOf("Receiver", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                                  combinedLabel.IndexOf("Dongle", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                                  combinedLabel.IndexOf("LIGHTSPEED", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                                  combinedLabel.IndexOf("HyperSpeed", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                                  combinedLabel.IndexOf("HyperPolling", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                                  combinedLabel.IndexOf("4K", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                                  combinedLabel.IndexOf("8K", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                                  combinedLabel.IndexOf("Wireless", StringComparison.OrdinalIgnoreCase) >= 0);

                                // Walk parent chain to PCI xHCI controller
                                List<string> chain = new List<string>();
                                string immParentId = "";
                                string immParentName = "";
                                string rootHubId = "";
                                string rootCtrlId = "";
                                string rootCtrlName = "";
                                string bridgeWarn = "";
                                int usbHops = 0;

                                uint cur = devInst;
                                for (int h = 0; h < 12; h++)
                                {
                                    uint par;
                                    if (CM_Get_Parent(out par, cur, 0) != 0) break;
                                    StringBuilder sb = new StringBuilder(512);
                                    if (CM_Get_Device_IDW(par, sb, sb.Capacity, 0) != 0) break;
                                    string pid = sb.ToString();
                                    string pname = GetBestName(par);
                                    chain.Add(pid);

                                    if (h == 0)
                                    {
                                        immParentId = pid;
                                        immParentName = pname;
                                    }

                                    string bw = DetectBridgeWarning(pid + " " + pname);
                                    if (string.IsNullOrEmpty(bridgeWarn) && !string.IsNullOrEmpty(bw))
                                        bridgeWarn = bw;

                                    if (pid.StartsWith(@"USB\ROOT_HUB", StringComparison.OrdinalIgnoreCase))
                                    {
                                        usbHops++;
                                        rootHubId = pid;
                                    }
                                    else if (pid.StartsWith(@"USB\", StringComparison.OrdinalIgnoreCase))
                                    {
                                        usbHops++;
                                    }
                                    else if (pid.StartsWith(@"PCI\", StringComparison.OrdinalIgnoreCase))
                                    {
                                        rootCtrlId = pid;
                                        rootCtrlName = pname;
                                        break;
                                    }
                                    cur = par;
                                }

                                if (usbHops <= 0) usbHops = 1;
                                UsbTopologyNode node = new UsbTopologyNode();
                                node.InstanceId = fullId;
                                node.DisplayName = disp;
                                node.FriendlyName = fname;
                                node.BusReportedName = busName;
                                node.Service = svc;
                                node.DeviceClass = cls;
                                node.LocationInfo = loc;
                                node.PortNumber = port;
                                node.ImmediateParentId = immParentId;
                                node.ImmediateParentName = immParentName;
                                node.RootHubId = rootHubId;
                                node.RootControllerId = rootCtrlId;
                                node.RootControllerName = rootCtrlName;
                                node.HopDepth = usbHops;
                                node.IsDirectRootPort = (usbHops == 1 && immParentId.StartsWith(@"USB\ROOT_HUB", StringComparison.OrdinalIgnoreCase));
                                node.HasThirdPartyBridge = !string.IsNullOrEmpty(bridgeWarn);
                                node.BridgeWarning = bridgeWarn;
                                node.IsHub = isHub;
                                node.IsMouse = isMouse;
                                node.IsKeyboard = isKeyboard;
                                node.IsAudio = isAudio;
                                node.IsWirelessReceiver = isReceiver;
                                node.ParentChain = chain.ToArray();
                                list.Add(node);
                            }
                        }
                    }
                }
            }
            catch { }
            return list.ToArray();
        }

        public static PciDeviceTopologyNode[] ScanPresentPciDevices()
        {
            List<PciDeviceTopologyNode> list = new List<PciDeviceTopologyNode>();
            try
            {
                using (RegistryKey pciRoot = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Enum\PCI", false))
                {
                    if (pciRoot == null) return list.ToArray();
                    string[] devKeys = pciRoot.GetSubKeyNames();
                    for (int i = 0; i < devKeys.Length; i++)
                    {
                        using (RegistryKey sub = pciRoot.OpenSubKey(devKeys[i], false))
                        {
                            if (sub == null) continue;
                            string[] insts = sub.GetSubKeyNames();
                            for (int j = 0; j < insts.Length; j++)
                            {
                                string fullId = string.Format(@"PCI\{0}\{1}", devKeys[i], insts[j]);
                                uint devInst;
                                if (CM_Locate_DevNodeW(out devInst, fullId, CM_LOCATE_DEVNODE_NORMAL) != 0)
                                    continue;

                                string cls = ReadRegString(devInst, CM_DRP_CLASS);
                                if (!string.Equals(cls, "Display", StringComparison.OrdinalIgnoreCase) &&
                                    !string.Equals(cls, "USB", StringComparison.OrdinalIgnoreCase) &&
                                    !string.Equals(cls, "SCSIAdapter", StringComparison.OrdinalIgnoreCase) &&
                                    !string.Equals(cls, "HDC", StringComparison.OrdinalIgnoreCase) &&
                                    !string.Equals(cls, "Net", StringComparison.OrdinalIgnoreCase) &&
                                    !string.Equals(cls, "MEDIA", StringComparison.OrdinalIgnoreCase))
                                {
                                    continue;
                                }

                                string fname = GetBestName(devInst);
                                string svc = ReadRegString(devInst, CM_DRP_SERVICE);
                                int curSpd = ReadPciIntProp(devInst, 9);
                                int curWid = ReadPciIntProp(devInst, 10);
                                int maxSpd = ReadPciIntProp(devInst, 11);
                                int maxWid = ReadPciIntProp(devInst, 12);
                                int irqCap = ReadPciIntProp(devInst, 19);

                                int msiReg = -1;
                                int polReg = -1;
                                ulong maskReg = 0;

                                try
                                {
                                    string msiPath = string.Format(@"SYSTEM\CurrentControlSet\Enum\{0}\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties", fullId);
                                    using (RegistryKey mk = Registry.LocalMachine.OpenSubKey(msiPath, false))
                                    {
                                        if (mk != null)
                                        {
                                            object v = mk.GetValue("MSISupported");
                                            if (v != null) msiReg = Convert.ToInt32(v);
                                        }
                                    }

                                    string affPath = string.Format(@"SYSTEM\CurrentControlSet\Enum\{0}\Device Parameters\Interrupt Management\Affinity Policy", fullId);
                                    using (RegistryKey ak = Registry.LocalMachine.OpenSubKey(affPath, false))
                                    {
                                        if (ak != null)
                                        {
                                            object vp = ak.GetValue("DevicePolicy");
                                            if (vp != null) polReg = Convert.ToInt32(vp);
                                            byte[] vb = ak.GetValue("AssignmentSetOverride") as byte[];
                                            if (vb != null && vb.Length > 0)
                                            {
                                                byte[] pad = new byte[8];
                                                Buffer.BlockCopy(vb, 0, pad, 0, Math.Min(8, vb.Length));
                                                maskReg = BitConverter.ToUInt64(pad, 0);
                                            }
                                        }
                                    }
                                }
                                catch { }

                                PciDeviceTopologyNode p = new PciDeviceTopologyNode();
                                p.InstanceId = fullId;
                                p.FriendlyName = fname;
                                p.DeviceClass = cls;
                                p.Service = svc;
                                p.CurrentLinkWidth = curWid;
                                p.MaxLinkWidth = maxWid;
                                p.CurrentLinkSpeedGen = curSpd;
                                p.MaxLinkSpeedGen = maxSpd;
                                p.HwMsiSupported = (irqCap > 0 && (irqCap & 0x06) != 0);
                                p.MsiEnabledReg = msiReg;
                                p.IrqPolicyReg = polReg;
                                p.IrqMaskReg = maskReg;
                                p.IrqMaskHex = maskReg > 0 ? string.Format("0x{0:X}", maskReg) : "Default (Multi-Queue)";
                                p.LargeBarDetected = false;
                                list.Add(p);
                            }
                        }
                    }
                }
            }
            catch { }
            return list.ToArray();
        }
    }

    // ------------------------------------------------------------------------
    // CoreAudio Read/Enforce Interop (48 kHz / 24-bit + Disable_SysFx + Roles)
    // ------------------------------------------------------------------------
    [StructLayout(LayoutKind.Sequential)]
    public struct AUDIO_PROPERTYKEY
    {
        public Guid fmtid;
        public uint pid;
    }

    [StructLayout(LayoutKind.Explicit, Size = 24)]
    public struct AUDIO_PROPVARIANT
    {
        [FieldOffset(0)] public ushort vt;
        [FieldOffset(2)] public ushort wReserved1;
        [FieldOffset(4)] public ushort wReserved2;
        [FieldOffset(6)] public ushort wReserved3;
        [FieldOffset(8)] public uint uintVal;
        [FieldOffset(8)] public IntPtr ptrVal;
        [FieldOffset(16)] public IntPtr ptrVal2;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    public struct WAVEFORMATEX
    {
        public ushort wFormatTag;
        public ushort nChannels;
        public uint nSamplesPerSec;
        public uint nAvgBytesPerSec;
        public ushort nBlockAlign;
        public ushort wBitsPerSample;
        public ushort cbSize;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    public struct WAVEFORMATEXTENSIBLE
    {
        public WAVEFORMATEX Format;
        public ushort wValidBitsPerSample;
        public uint dwChannelMask;
        public Guid SubFormat;
    }

    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IAudioPropertyStore
    {
        [PreserveSig] int GetCount(out uint cProps);
        [PreserveSig] int GetAt(uint iProp, out AUDIO_PROPERTYKEY pkey);
        [PreserveSig] int GetValue(ref AUDIO_PROPERTYKEY key, out AUDIO_PROPVARIANT pv);
        [PreserveSig] int SetValue(ref AUDIO_PROPERTYKEY key, ref AUDIO_PROPVARIANT propvar);
        [PreserveSig] int Commit();
    }

    [ComImport, Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IAudioClientNative
    {
        [PreserveSig] int Initialize(int ShareMode, uint StreamFlags, long hnsBufferDuration, long hnsPeriodicity, IntPtr pFormat, IntPtr AudioSessionGuid);
        [PreserveSig] int GetBufferSize(out uint pNumBufferFrames);
        [PreserveSig] int GetStreamLatency(out long phnsLatency);
        [PreserveSig] int GetCurrentPadding(out uint pNumPaddingFrames);
        [PreserveSig] int IsFormatSupported(int ShareMode, IntPtr pFormat, out IntPtr ppClosestMatch);
        [PreserveSig] int GetMixFormat(out IntPtr ppDeviceFormat);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDeviceNative
    {
        [PreserveSig] int Activate(ref Guid iid, uint dwClsCtx, IntPtr pActivationParams, [MarshalAs(UnmanagedType.IUnknown)] out object ppInterface);
        [PreserveSig] int OpenPropertyStore(int stgmAccess, out IAudioPropertyStore ppProperties);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string ppstrId);
        [PreserveSig] int GetState(out uint pdwState);
    }

    [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDeviceCollectionNative
    {
        [PreserveSig] int GetCount(out uint pcDevices);
        [PreserveSig] int Item(uint nDevice, out IMMDeviceNative ppDevice);
    }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDeviceEnumeratorNative
    {
        [PreserveSig] int EnumAudioEndpoints(int dataFlow, uint dwStateMask, out IMMDeviceCollectionNative ppDevices);
        [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDeviceNative ppEndpoint);
    }

    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    internal class MMDeviceEnumeratorComObj { }

    [ComImport, Guid("f8679f50-850a-41cf-9c72-430f290290c8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IPolicyConfigNative
    {
        [PreserveSig] int GetMixFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, out IntPtr ppFormat);
        [PreserveSig] int GetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int bDefault, out IntPtr ppFormat);
        [PreserveSig] int ResetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName);
        [PreserveSig] int SetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, IntPtr pEndpointFormat, IntPtr pMixFormat);
        [PreserveSig] int GetProcessingPeriod([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int bDefault, out long pmftDefaultPeriod, out long pmftMinimumPeriod);
        [PreserveSig] int SetProcessingPeriod([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, ref long pmftPeriod);
        [PreserveSig] int GetShareMode([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, IntPtr pMode);
        [PreserveSig] int SetShareMode([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, IntPtr pMode);
        [PreserveSig] int GetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int bFxStore, ref AUDIO_PROPERTYKEY key, out AUDIO_PROPVARIANT pv);
        [PreserveSig] int SetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int bFxStore, ref AUDIO_PROPERTYKEY key, ref AUDIO_PROPVARIANT pv);
        [PreserveSig] int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int role);
        [PreserveSig] int SetEndpointVisibility([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int bVisible);
    }

    [ComImport, Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")]
    internal class PolicyConfigComObj { }

    public class AudioEndpointSnapshot
    {
        public string Id { get; set; }
        public string Flow { get; set; }
        public string FriendlyName { get; set; }
        public int SampleRateHz { get; set; }
        public int Channels { get; set; }
        public int BitsPerSample { get; set; }
        public int ContainerBits { get; set; }
        public int DisableSysFx { get; set; }
        public bool IsDefaultMultimedia { get; set; }
        public bool IsDefaultCommunications { get; set; }
    }

    public class AudioApplyResult
    {
        public bool Success { get; set; }
        public int AppliedRateHz { get; set; }
        public int AppliedValidBits { get; set; }
        public int AppliedContainerBits { get; set; }
        public string Summary { get; set; }
    }

    public static class CoreAudioInterop
    {
        private static readonly Guid PKEY_FriendlyName_Fmt = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0");
        private static readonly Guid PKEY_DisableSysFx_Fmt = new Guid("1da5d803-d492-4edd-8c23-e0c0ffee7f0e");
        private static readonly Guid KSDATAFORMAT_PCM = new Guid("00000001-0000-0010-8000-00aa00389b71");
        private static readonly Guid KSDATAFORMAT_FLOAT = new Guid("00000003-0000-0010-8000-00aa00389b71");
        private static readonly Guid IID_AudioClient = new Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2");

        [DllImport("ole32.dll")]
        private static extern int PropVariantClear(ref AUDIO_PROPVARIANT pvar);

        private static string GetFriendlyName(IMMDeviceNative dev)
        {
            IAudioPropertyStore store;
            if (dev.OpenPropertyStore(0, out store) != 0 || store == null) return "";
            try
            {
                AUDIO_PROPERTYKEY pk = new AUDIO_PROPERTYKEY { fmtid = PKEY_FriendlyName_Fmt, pid = 14 };
                AUDIO_PROPVARIANT pv;
                if (store.GetValue(ref pk, out pv) == 0)
                {
                    try
                    {
                        if (pv.vt == 31 && pv.ptrVal != IntPtr.Zero)
                        {
                            string s = Marshal.PtrToStringUni(pv.ptrVal);
                            return s ?? "";
                        }
                    }
                    finally
                    {
                        PropVariantClear(ref pv);
                    }
                }
            }
            finally
            {
                Marshal.ReleaseComObject(store);
            }
            return "";
        }

        private static string GetDefaultId(IMMDeviceEnumeratorNative enumerator, int flow, int role)
        {
            IMMDeviceNative dev = null;
            try
            {
                if (enumerator.GetDefaultAudioEndpoint(flow, role, out dev) == 0 && dev != null)
                {
                    string id;
                    if (dev.GetId(out id) == 0 && !string.IsNullOrEmpty(id)) return id;
                }
            }
            catch { }
            finally
            {
                if (dev != null) Marshal.ReleaseComObject(dev);
            }
            return "";
        }

        public static AudioEndpointSnapshot[] EnumActiveEndpoints(int dataFlow)
        {
            List<AudioEndpointSnapshot> list = new List<AudioEndpointSnapshot>();
            IMMDeviceEnumeratorNative enumerator = null;
            IPolicyConfigNative policy = null;
            try
            {
                enumerator = (IMMDeviceEnumeratorNative)(new MMDeviceEnumeratorComObj());
                policy = (IPolicyConfigNative)(new PolicyConfigComObj());
                int[] flows = (dataFlow == 2) ? new int[] { 0, 1 } : new int[] { dataFlow };
                for (int f = 0; f < flows.Length; f++)
                {
                    int flow = flows[f];
                    string defMult = GetDefaultId(enumerator, flow, 1);
                    string defComm = GetDefaultId(enumerator, flow, 2);
                    IMMDeviceCollectionNative coll;
                    if (enumerator.EnumAudioEndpoints(flow, 1, out coll) != 0 || coll == null) continue;
                    try
                    {
                        uint cnt = 0;
                        if (coll.GetCount(out cnt) != 0) continue;
                        for (uint i = 0; i < cnt; i++)
                        {
                            IMMDeviceNative dev;
                            if (coll.Item(i, out dev) == 0 && dev != null)
                            {
                                try
                                {
                                    string id;
                                    if (dev.GetId(out id) != 0 || string.IsNullOrEmpty(id)) continue;
                                    AudioEndpointSnapshot snap = new AudioEndpointSnapshot();
                                    snap.Id = id;
                                    snap.Flow = (flow == 0) ? "Render" : "Capture";
                                    snap.FriendlyName = GetFriendlyName(dev);
                                    snap.DisableSysFx = -1;
                                    snap.IsDefaultMultimedia = string.Equals(id, defMult, StringComparison.OrdinalIgnoreCase);
                                    snap.IsDefaultCommunications = string.Equals(id, defComm, StringComparison.OrdinalIgnoreCase);

                                    IntPtr pFmt = IntPtr.Zero;
                                    if (policy.GetDeviceFormat(id, 0, out pFmt) == 0 && pFmt != IntPtr.Zero)
                                    {
                                        try
                                        {
                                            WAVEFORMATEX wfx = (WAVEFORMATEX)Marshal.PtrToStructure(pFmt, typeof(WAVEFORMATEX));
                                            snap.SampleRateHz = (int)wfx.nSamplesPerSec;
                                            snap.Channels = wfx.nChannels;
                                            snap.ContainerBits = wfx.wBitsPerSample;
                                            snap.BitsPerSample = wfx.wBitsPerSample;
                                            if (wfx.wFormatTag == 0xFFFE && wfx.cbSize >= 22)
                                            {
                                                WAVEFORMATEXTENSIBLE wfxe = (WAVEFORMATEXTENSIBLE)Marshal.PtrToStructure(pFmt, typeof(WAVEFORMATEXTENSIBLE));
                                                if (wfxe.wValidBitsPerSample > 0 && wfxe.wValidBitsPerSample <= wfxe.Format.wBitsPerSample)
                                                    snap.BitsPerSample = wfxe.wValidBitsPerSample;
                                            }
                                        }
                                        finally
                                        {
                                            Marshal.FreeCoTaskMem(pFmt);
                                        }
                                    }
                                    else
                                    {
                                        Guid iid = IID_AudioClient;
                                        object obj;
                                        if (dev.Activate(ref iid, 23, IntPtr.Zero, out obj) == 0 && obj != null)
                                        {
                                            IAudioClientNative ac = (IAudioClientNative)obj;
                                            try
                                            {
                                                IntPtr pMix;
                                                if (ac.GetMixFormat(out pMix) == 0 && pMix != IntPtr.Zero)
                                                {
                                                    try
                                                    {
                                                        WAVEFORMATEX wfx = (WAVEFORMATEX)Marshal.PtrToStructure(pMix, typeof(WAVEFORMATEX));
                                                        snap.SampleRateHz = (int)wfx.nSamplesPerSec;
                                                        snap.Channels = wfx.nChannels;
                                                        snap.ContainerBits = wfx.wBitsPerSample;
                                                        snap.BitsPerSample = wfx.wBitsPerSample;
                                                    }
                                                    finally
                                                    {
                                                        Marshal.FreeCoTaskMem(pMix);
                                                    }
                                                }
                                            }
                                            finally
                                            {
                                                Marshal.ReleaseComObject(ac);
                                            }
                                        }
                                    }

                                    AUDIO_PROPERTYKEY pkFx = new AUDIO_PROPERTYKEY { fmtid = PKEY_DisableSysFx_Fmt, pid = 5 };
                                    AUDIO_PROPVARIANT pvFx;
                                    if (policy.GetPropertyValue(id, 1, ref pkFx, out pvFx) == 0)
                                    {
                                        try
                                        {
                                            if (pvFx.vt == 19 || pvFx.vt == 3) snap.DisableSysFx = (int)pvFx.uintVal;
                                        }
                                        finally
                                        {
                                            PropVariantClear(ref pvFx);
                                        }
                                    }

                                    list.Add(snap);
                                }
                                finally
                                {
                                    Marshal.ReleaseComObject(dev);
                                }
                            }
                        }
                    }
                    finally
                    {
                        Marshal.ReleaseComObject(coll);
                    }
                }
            }
            catch { }
            finally
            {
                if (policy != null) Marshal.ReleaseComObject(policy);
                if (enumerator != null) Marshal.ReleaseComObject(enumerator);
            }
            return list.ToArray();
        }

        public static int SetDefaultEndpointForRole(string deviceId, int role)
        {
            if (string.IsNullOrEmpty(deviceId) || role < 0 || role > 2) return -1;
            IPolicyConfigNative policy = (IPolicyConfigNative)(new PolicyConfigComObj());
            try
            {
                return policy.SetDefaultEndpoint(deviceId, role);
            }
            finally
            {
                Marshal.ReleaseComObject(policy);
            }
        }

        public static int SetDefaultEndpointAllRoles(string deviceId)
        {
            if (string.IsNullOrEmpty(deviceId)) return -1;
            IPolicyConfigNative policy = (IPolicyConfigNative)(new PolicyConfigComObj());
            try
            {
                int h0 = policy.SetDefaultEndpoint(deviceId, 0);
                int h1 = policy.SetDefaultEndpoint(deviceId, 1);
                int h2 = policy.SetDefaultEndpoint(deviceId, 2);
                if (h0 != 0) return h0;
                if (h1 != 0) return h1;
                return h2;
            }
            finally
            {
                Marshal.ReleaseComObject(policy);
            }
        }

        private static uint ChannelMaskFor(ushort ch)
        {
            if (ch == 1) return 0x4u;
            if (ch == 2) return 0x3u;
            if (ch == 4) return 0x33u;
            if (ch == 6) return 0x3Fu;
            if (ch == 8) return 0x63Fu;
            return 0x3u;
        }

        public static AudioApplyResult ConfigureEndpoint(string deviceId, int sampleRateHz, int preferredBits, bool disableSysFx)
        {
            AudioApplyResult res = new AudioApplyResult();
            res.Summary = "";
            IPolicyConfigNative policy = (IPolicyConfigNative)(new PolicyConfigComObj());
            try
            {
                List<string> notes = new List<string>();
                bool fxOk = true;
                if (disableSysFx)
                {
                    AUDIO_PROPERTYKEY pkFx = new AUDIO_PROPERTYKEY { fmtid = PKEY_DisableSysFx_Fmt, pid = 5 };
                    AUDIO_PROPVARIANT pvOne = new AUDIO_PROPVARIANT { vt = 19, uintVal = 1 };
                    int hrFx = policy.SetPropertyValue(deviceId, 1, ref pkFx, ref pvOne);
                    fxOk = (hrFx == 0);
                    notes.Add(fxOk ? "SysFxOff=1" : string.Format("SysFxHR=0x{0:X8}", hrFx));
                }

                IntPtr pMix = IntPtr.Zero;
                IntPtr pDev = IntPtr.Zero;
                bool fmtOk = false;
                try
                {
                    int hrMix = policy.GetMixFormat(deviceId, out pMix);
                    policy.GetDeviceFormat(deviceId, 0, out pDev);
                    if (hrMix != 0 || pMix == IntPtr.Zero)
                    {
                        res.Success = false;
                        res.Summary = string.Format("GetMixFormat failed 0x{0:X8}", hrMix);
                        return res;
                    }

                    IntPtr pRef = (pDev != IntPtr.Zero) ? pDev : pMix;
                    WAVEFORMATEX curDev = (WAVEFORMATEX)Marshal.PtrToStructure(pRef, typeof(WAVEFORMATEX));
                    ushort ch = (curDev.nChannels > 0 && curDev.nChannels <= 8) ? curDev.nChannels : (ushort)2;
                    uint chMask = ChannelMaskFor(ch);
                    if (curDev.wFormatTag == 0xFFFE && curDev.cbSize >= 22)
                    {
                        WAVEFORMATEXTENSIBLE curExt = (WAVEFORMATEXTENSIBLE)Marshal.PtrToStructure(pRef, typeof(WAVEFORMATEXTENSIBLE));
                        if (curExt.dwChannelMask != 0) chMask = curExt.dwChannelMask;
                    }

                    int[] containers = preferredBits >= 24 ? new int[] { 32, 24, 16 } : new int[] { 16, 32, 24 };
                    int[] valids = preferredBits >= 24 ? new int[] { 24, 24, 16 } : new int[] { 16, 24, 24 };
                    int sz = Marshal.SizeOf(typeof(WAVEFORMATEXTENSIBLE));
                    int lastHr = -1;

                    for (int k = 0; k < containers.Length; k++)
                    {
                        ushort cBits = (ushort)containers[k];
                        ushort vBits = (ushort)valids[k];
                        ushort blk = (ushort)(ch * (cBits / 8));
                        WAVEFORMATEXTENSIBLE wfxe = new WAVEFORMATEXTENSIBLE();
                        wfxe.Format = new WAVEFORMATEX
                        {
                            wFormatTag = 0xFFFE,
                            nChannels = ch,
                            nSamplesPerSec = (uint)sampleRateHz,
                            wBitsPerSample = cBits,
                            nBlockAlign = blk,
                            nAvgBytesPerSec = (uint)(sampleRateHz * blk),
                            cbSize = 22
                        };
                        wfxe.wValidBitsPerSample = vBits;
                        wfxe.dwChannelMask = chMask;
                        wfxe.SubFormat = KSDATAFORMAT_PCM;

                        ushort mixBlk = (ushort)(ch * 4);
                        WAVEFORMATEXTENSIBLE mixExt = new WAVEFORMATEXTENSIBLE();
                        mixExt.Format = new WAVEFORMATEX
                        {
                            wFormatTag = 0xFFFE,
                            nChannels = ch,
                            nSamplesPerSec = (uint)sampleRateHz,
                            wBitsPerSample = 32,
                            nBlockAlign = mixBlk,
                            nAvgBytesPerSec = (uint)(sampleRateHz * mixBlk),
                            cbSize = 22
                        };
                        mixExt.wValidBitsPerSample = 32;
                        mixExt.dwChannelMask = chMask;
                        mixExt.SubFormat = KSDATAFORMAT_FLOAT;

                        IntPtr pTarget = Marshal.AllocCoTaskMem(sz);
                        IntPtr pNewMix = Marshal.AllocCoTaskMem(sz);
                        try
                        {
                            Marshal.StructureToPtr(wfxe, pTarget, false);
                            Marshal.StructureToPtr(mixExt, pNewMix, false);
                            int hrSet = policy.SetDeviceFormat(deviceId, pTarget, pNewMix);
                            lastHr = hrSet;
                            if (hrSet == 0)
                            {
                                fmtOk = true;
                                res.AppliedRateHz = sampleRateHz;
                                res.AppliedValidBits = vBits;
                                res.AppliedContainerBits = cBits;
                                notes.Add(string.Format("{0}Hz/{1}b(in {2}b)", sampleRateHz, vBits, cBits));
                                break;
                            }
                        }
                        finally
                        {
                            Marshal.FreeCoTaskMem(pTarget);
                            Marshal.FreeCoTaskMem(pNewMix);
                        }
                    }

                    if (!fmtOk) notes.Add(string.Format("FormatHR=0x{0:X8}", lastHr));
                }
                finally
                {
                    if (pMix != IntPtr.Zero) Marshal.FreeCoTaskMem(pMix);
                    if (pDev != IntPtr.Zero) Marshal.FreeCoTaskMem(pDev);
                }

                res.Success = fxOk && fmtOk;
                res.Summary = string.Join(" | ", notes.ToArray());
                return res;
            }
            finally
            {
                Marshal.ReleaseComObject(policy);
            }
        }

        public static bool RestoreEndpointFormatAndSysFx(string deviceId, int sampleRateHz, int bitsPerSample, int restoreDisableSysFx)
        {
            if (string.IsNullOrEmpty(deviceId)) return false;
            bool fmtOk = false;
            if (sampleRateHz > 0 && bitsPerSample > 0)
            {
                try
                {
                    AudioApplyResult ar = ConfigureEndpoint(deviceId, sampleRateHz, bitsPerSample, false);
                    fmtOk = (ar != null && ar.AppliedRateHz == sampleRateHz);
                }
                catch
                {
                    fmtOk = false;
                }
            }

            IPolicyConfigNative policy = null;
            try
            {
                policy = (IPolicyConfigNative)(new PolicyConfigComObj());
                if (!fmtOk)
                {
                    int hrFmt = policy.ResetDeviceFormat(deviceId);
                    fmtOk = (hrFmt >= 0);
                }
                bool fxOk = true;
                if (restoreDisableSysFx >= 0)
                {
                    AUDIO_PROPERTYKEY pkFx = new AUDIO_PROPERTYKEY { fmtid = PKEY_DisableSysFx_Fmt, pid = 5 };
                    AUDIO_PROPVARIANT pvFx = new AUDIO_PROPVARIANT { vt = 19, uintVal = (uint)restoreDisableSysFx };
                    int hrFx = policy.SetPropertyValue(deviceId, 1, ref pkFx, ref pvFx);
                    fxOk = (hrFx >= 0);
                }
                return fmtOk && fxOk;
            }
            catch
            {
                return false;
            }
            finally
            {
                if (policy != null) Marshal.ReleaseComObject(policy);
            }
        }

        public static bool ResetEndpointToDefault(string deviceId, int restoreDisableSysFx)
        {
            if (string.IsNullOrEmpty(deviceId)) return false;
            IPolicyConfigNative policy = null;
            try
            {
                policy = (IPolicyConfigNative)(new PolicyConfigComObj());
                int hrFmt = policy.ResetDeviceFormat(deviceId);
                bool fmtOk = (hrFmt >= 0);
                bool fxOk = true;
                if (restoreDisableSysFx >= 0)
                {
                    AUDIO_PROPERTYKEY pkFx = new AUDIO_PROPERTYKEY { fmtid = PKEY_DisableSysFx_Fmt, pid = 5 };
                    AUDIO_PROPVARIANT pvFx = new AUDIO_PROPVARIANT { vt = 19, uintVal = (uint)restoreDisableSysFx };
                    int hrFx = policy.SetPropertyValue(deviceId, 1, ref pkFx, ref pvFx);
                    fxOk = (hrFx >= 0);
                }
                return fmtOk && fxOk;
            }
            catch
            {
                return false;
            }
            finally
            {
                if (policy != null) Marshal.ReleaseComObject(policy);
            }
        }
    }

    // ------------------------------------------------------------------------
    // Display Interop (EDID + Max Hz + Single-Monitor Switch + Base64 Restore)
    // ------------------------------------------------------------------------
    public class DisplayNodeSnapshot
    {
        public string FriendlyName { get; set; }
        public string DevicePath { get; set; }
        public string GdiName { get; set; }
        public uint TargetId { get; set; }
        public long AdapterLuid { get; set; }
        public bool IsActive { get; set; }
        public bool IsAvailable { get; set; }
        public int Width { get; set; }
        public int Height { get; set; }
        public double ActiveRefreshHz { get; set; }
        public int MaxSupportedHz { get; set; }
    }

    public class DisplayLayoutBlob
    {
        public int PathCount { get; set; }
        public int ModeCount { get; set; }
        public string PathsBase64 { get; set; }
        public string ModesBase64 { get; set; }
    }

    public static class DisplayInterop
    {
        private const uint QDC_ALL_PATHS = 0x00000001;
        private const uint QDC_ONLY_ACTIVE_PATHS = 0x00000002;
        private const uint SDC_TOPOLOGY_SUPPLIED = 0x00000010;
        private const uint SDC_USE_SUPPLIED_DISPLAY_CONFIG = 0x00000020;
        private const uint SDC_APPLY = 0x00000080;
        private const uint SDC_ALLOW_CHANGES = 0x00000400;
        private const uint SDC_ALLOW_PATH_ORDER_CHANGES = 0x00002000;
        private const uint DISPLAYCONFIG_PATH_ACTIVE = 0x00000001;
        private const int DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME = 1;
        private const int DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME = 2;
        private const int ERROR_INSUFFICIENT_BUFFER = 122;
        private const int PATH_SIZE = 72;
        private const int MODE_SIZE = 64;
        private const int ENUM_CURRENT_SETTINGS = -1;
        private const uint DM_PELSWIDTH = 0x00080000;
        private const uint DM_PELSHEIGHT = 0x00100000;
        private const uint DM_DISPLAYFREQUENCY = 0x00400000;

        [StructLayout(LayoutKind.Sequential)]
        private struct LUID { public uint LowPart; public int HighPart; }

        [StructLayout(LayoutKind.Sequential)]
        private struct DISPLAYCONFIG_DEVICE_INFO_HEADER
        {
            public int type;
            public uint size;
            public LUID adapterId;
            public uint id;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct DISPLAYCONFIG_TARGET_DEVICE_NAME
        {
            public DISPLAYCONFIG_DEVICE_INFO_HEADER header;
            public uint flags;
            public uint outputTechnology;
            public ushort edidManufactureId;
            public ushort edidProductCodeId;
            public uint connectorInstance;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)]
            public string monitorFriendlyDeviceName;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
            public string monitorDevicePath;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct DISPLAYCONFIG_SOURCE_DEVICE_NAME
        {
            public DISPLAYCONFIG_DEVICE_INFO_HEADER header;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
            public string viewGdiDeviceName;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct DEVMODE
        {
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
            public string dmDeviceName;
            public ushort dmSpecVersion;
            public ushort dmDriverVersion;
            public ushort dmSize;
            public ushort dmDriverExtra;
            public uint dmFields;
            public int dmPositionX;
            public int dmPositionY;
            public uint dmDisplayOrientation;
            public uint dmDisplayFixedOutput;
            public short dmColor;
            public short dmDuplex;
            public short dmYResolution;
            public short dmTTOption;
            public short dmCollate;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
            public string dmFormName;
            public ushort dmLogPixels;
            public uint dmBitsPerPel;
            public uint dmPelsWidth;
            public uint dmPelsHeight;
            public uint dmDisplayFlags;
            public uint dmDisplayFrequency;
            public uint dmICMMethod;
            public uint dmICMIntent;
            public uint dmMediaType;
            public uint dmDitherType;
            public uint dmReserved1;
            public uint dmReserved2;
            public uint dmPanningWidth;
            public uint dmPanningHeight;
        }

        [DllImport("user32.dll")]
        private static extern int GetDisplayConfigBufferSizes(uint flags, out uint numPathArrayElements, out uint numModeInfoArrayElements);

        [DllImport("user32.dll")]
        private static extern int QueryDisplayConfig(uint flags, ref uint numPathArrayElements, byte[] pathArray, ref uint numModeInfoArrayElements, byte[] modeInfoArray, IntPtr currentTopologyId);

        [DllImport("user32.dll")]
        private static extern int SetDisplayConfig(uint numPathArrayElements, byte[] pathArray, uint numModeInfoArrayElements, byte[] modeInfoArray, uint flags);

        [DllImport("user32.dll")]
        private static extern int DisplayConfigGetDeviceInfo(ref DISPLAYCONFIG_TARGET_DEVICE_NAME requestPacket);

        [DllImport("user32.dll", EntryPoint = "DisplayConfigGetDeviceInfo")]
        private static extern int DisplayConfigGetSourceInfo(ref DISPLAYCONFIG_SOURCE_DEVICE_NAME requestPacket);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern bool EnumDisplaySettingsEx(string lpszDeviceName, int iModeNum, ref DEVMODE lpDevMode, uint dwFlags);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int ChangeDisplaySettingsEx(string lpszDeviceName, ref DEVMODE lpDevMode, IntPtr hwnd, uint dwflags, IntPtr lParam);

        private static void QuerySafe(uint flags, out uint numPaths, out byte[] pathBytes, out uint numModes, out byte[] modeBytes)
        {
            numPaths = 0;
            numModes = 0;
            pathBytes = new byte[0];
            modeBytes = new byte[0];
            for (int attempt = 0; attempt < 5; attempt++)
            {
                int err = GetDisplayConfigBufferSizes(flags, out numPaths, out numModes);
                if (err != 0) throw new InvalidOperationException("GetDisplayConfigBufferSizes failed: " + err);
                pathBytes = new byte[Math.Max(1u, numPaths) * PATH_SIZE];
                modeBytes = new byte[Math.Max(1u, numModes) * MODE_SIZE];
                err = QueryDisplayConfig(flags, ref numPaths, pathBytes, ref numModes, modeBytes, IntPtr.Zero);
                if (err == 0) return;
                if (err != ERROR_INSUFFICIENT_BUFFER) throw new InvalidOperationException("QueryDisplayConfig failed: " + err);
            }
            throw new InvalidOperationException("QueryDisplayConfig retry limit exceeded.");
        }

        private static void GetTargetDetails(LUID adapterId, uint targetId, out string friendlyName, out string devicePath)
        {
            friendlyName = "";
            devicePath = "";
            DISPLAYCONFIG_TARGET_DEVICE_NAME req = new DISPLAYCONFIG_TARGET_DEVICE_NAME();
            req.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME;
            req.header.size = (uint)Marshal.SizeOf(typeof(DISPLAYCONFIG_TARGET_DEVICE_NAME));
            req.header.adapterId = adapterId;
            req.header.id = targetId;
            if (DisplayConfigGetDeviceInfo(ref req) == 0)
            {
                friendlyName = (req.monitorFriendlyDeviceName ?? "").Trim();
                devicePath = (req.monitorDevicePath ?? "").Trim();
            }
        }

        private static string GetSourceGdi(LUID adapterId, uint sourceId)
        {
            DISPLAYCONFIG_SOURCE_DEVICE_NAME req = new DISPLAYCONFIG_SOURCE_DEVICE_NAME();
            req.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
            req.header.size = (uint)Marshal.SizeOf(typeof(DISPLAYCONFIG_SOURCE_DEVICE_NAME));
            req.header.adapterId = adapterId;
            req.header.id = sourceId;
            if (DisplayConfigGetSourceInfo(ref req) == 0 && !string.IsNullOrEmpty(req.viewGdiDeviceName))
                return req.viewGdiDeviceName.Trim();
            return "";
        }

        private static int QueryMaxGdiRefreshHz(string gdiName)
        {
            if (string.IsNullOrEmpty(gdiName)) return 0;
            int maxHz = 0;
            for (int m = 0; ; m++)
            {
                DEVMODE dm = new DEVMODE();
                dm.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
                if (!EnumDisplaySettingsEx(gdiName, m, ref dm, 0)) break;
                if ((int)dm.dmDisplayFrequency > maxHz) maxHz = (int)dm.dmDisplayFrequency;
            }
            return maxHz;
        }

        public static DisplayNodeSnapshot[] GetDisplays(bool activeOnly)
        {
            List<DisplayNodeSnapshot> list = new List<DisplayNodeSnapshot>();
            try
            {
                uint flags = activeOnly ? QDC_ONLY_ACTIVE_PATHS : QDC_ALL_PATHS;
                uint numPaths, numModes;
                byte[] pathBytes, modeBytes;
                QuerySafe(flags, out numPaths, out pathBytes, out numModes, out modeBytes);

                HashSet<string> seen = new HashSet<string>();
                for (int i = 0; i < (int)numPaths; i++)
                {
                    int off = i * PATH_SIZE;
                    uint sLo = BitConverter.ToUInt32(pathBytes, off + 0);
                    int sHi = BitConverter.ToInt32(pathBytes, off + 4);
                    uint sourceId = BitConverter.ToUInt32(pathBytes, off + 8);
                    uint sModeIdx = BitConverter.ToUInt32(pathBytes, off + 12);
                    uint tLo = BitConverter.ToUInt32(pathBytes, off + 20);
                    int tHi = BitConverter.ToInt32(pathBytes, off + 24);
                    uint targetId = BitConverter.ToUInt32(pathBytes, off + 28);
                    uint num = BitConverter.ToUInt32(pathBytes, off + 48);
                    uint den = BitConverter.ToUInt32(pathBytes, off + 52);
                    int avail = BitConverter.ToInt32(pathBytes, off + 60);
                    uint pFlags = BitConverter.ToUInt32(pathBytes, off + 68);
                    bool isActive = ((pFlags & DISPLAYCONFIG_PATH_ACTIVE) != 0);

                    if (!isActive && avail == 0) continue;

                    LUID sLuid = new LUID { LowPart = sLo, HighPart = sHi };
                    LUID tLuid = new LUID { LowPart = tLo, HighPart = tHi };
                    long luid64 = ((long)tHi << 32) | tLo;
                    string key = string.Format("{0}:{1}", luid64, targetId);
                    if (!isActive && seen.Contains(key)) continue;

                    string name, devPath;
                    GetTargetDetails(tLuid, targetId, out name, out devPath);
                    string gdi = isActive ? GetSourceGdi(sLuid, sourceId) : "";
                    double hz = den > 0 ? Math.Round((double)num / den, 2) : 0.0;
                    int maxHz = isActive ? QueryMaxGdiRefreshHz(gdi) : 0;

                    int width = 0;
                    int height = 0;
                    if (isActive && sModeIdx != 0xFFFFFFFF && sModeIdx < numModes)
                    {
                        int mOff = (int)sModeIdx * MODE_SIZE;
                        uint infoType = BitConverter.ToUInt32(modeBytes, mOff);
                        if (infoType == 1)
                        {
                            width = (int)BitConverter.ToUInt32(modeBytes, mOff + 16);
                            height = (int)BitConverter.ToUInt32(modeBytes, mOff + 20);
                        }
                    }

                    if (seen.Contains(key))
                    {
                        for (int k = 0; k < list.Count; k++)
                        {
                            if (list[k].AdapterLuid == luid64 && list[k].TargetId == targetId)
                            {
                                if (isActive)
                                {
                                    list[k].IsActive = true;
                                    list[k].GdiName = gdi;
                                    if (hz > 0) list[k].ActiveRefreshHz = hz;
                                    if (maxHz > list[k].MaxSupportedHz) list[k].MaxSupportedHz = maxHz;
                                    if (width > 0) { list[k].Width = width; list[k].Height = height; }
                                }
                                if (avail != 0) list[k].IsAvailable = true;
                            }
                        }
                        continue;
                    }

                    seen.Add(key);
                    DisplayNodeSnapshot d = new DisplayNodeSnapshot();
                    d.FriendlyName = string.IsNullOrEmpty(name) ? ("Display_" + targetId) : name;
                    d.DevicePath = devPath;
                    d.GdiName = gdi;
                    d.TargetId = targetId;
                    d.AdapterLuid = luid64;
                    d.IsActive = isActive;
                    d.IsAvailable = (avail != 0);
                    d.Width = width;
                    d.Height = height;
                    d.ActiveRefreshHz = hz;
                    d.MaxSupportedHz = maxHz;
                    list.Add(d);
                }
            }
            catch { }
            return list.ToArray();
        }

        public static DisplayLayoutBlob CaptureActiveLayout()
        {
            uint numPaths, numModes;
            byte[] pathBytes, modeBytes;
            QuerySafe(QDC_ONLY_ACTIVE_PATHS, out numPaths, out pathBytes, out numModes, out modeBytes);
            byte[] tp = new byte[numPaths * PATH_SIZE];
            byte[] tm = new byte[numModes * MODE_SIZE];
            Buffer.BlockCopy(pathBytes, 0, tp, 0, tp.Length);
            Buffer.BlockCopy(modeBytes, 0, tm, 0, tm.Length);
            DisplayLayoutBlob b = new DisplayLayoutBlob();
            b.PathCount = (int)numPaths;
            b.ModeCount = (int)numModes;
            b.PathsBase64 = Convert.ToBase64String(tp);
            b.ModesBase64 = Convert.ToBase64String(tm);
            return b;
        }

        private static bool TryGetPrimaryLuid(out uint lo, out int hi)
        {
            lo = 0; hi = 0;
            try
            {
                uint np, nm;
                byte[] pb, mb;
                QuerySafe(QDC_ONLY_ACTIVE_PATHS, out np, out pb, out nm, out mb);
                if (np > 0)
                {
                    lo = BitConverter.ToUInt32(pb, 0);
                    hi = BitConverter.ToInt32(pb, 4);
                    return true;
                }
            }
            catch { }
            return false;
        }

        public static int RestoreLayout(int pathCount, int modeCount, string pathsBase64, string modesBase64)
        {
            byte[] paths = Convert.FromBase64String(pathsBase64);
            byte[] modes = Convert.FromBase64String(modesBase64);
            int rc = SetDisplayConfig((uint)pathCount, paths, (uint)modeCount, modes,
                SDC_APPLY | SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_ALLOW_CHANGES);
            if (rc == 0) return 0;

            uint liveLo;
            int liveHi;
            if (TryGetPrimaryLuid(out liveLo, out liveHi))
            {
                byte[] loB = BitConverter.GetBytes(liveLo);
                byte[] hiB = BitConverter.GetBytes(liveHi);
                for (int i = 0; i < pathCount; i++)
                {
                    int off = i * PATH_SIZE;
                    Buffer.BlockCopy(loB, 0, paths, off + 0, 4);
                    Buffer.BlockCopy(hiB, 0, paths, off + 4, 4);
                    Buffer.BlockCopy(loB, 0, paths, off + 20, 4);
                    Buffer.BlockCopy(hiB, 0, paths, off + 24, 4);
                }
                for (int j = 0; j < modeCount; j++)
                {
                    int mOff = j * MODE_SIZE;
                    Buffer.BlockCopy(loB, 0, modes, mOff + 8, 4);
                    Buffer.BlockCopy(hiB, 0, modes, mOff + 12, 4);
                }
                rc = SetDisplayConfig((uint)pathCount, paths, (uint)modeCount, modes,
                    SDC_APPLY | SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_ALLOW_CHANGES);
            }
            return rc;
        }

        public static int EnforceRefreshRate(string nameSubstring, int targetHz, int fallbackWidth, int fallbackHeight)
        {
            if (targetHz <= 0) return 0;
            uint numPaths, numModes;
            byte[] pathBytes, modeBytes;
            QuerySafe(QDC_ONLY_ACTIVE_PATHS, out numPaths, out pathBytes, out numModes, out modeBytes);
            for (int i = 0; i < (int)numPaths; i++)
            {
                int off = i * PATH_SIZE;
                LUID sLuid = new LUID { LowPart = BitConverter.ToUInt32(pathBytes, off + 0), HighPart = BitConverter.ToInt32(pathBytes, off + 4) };
                uint sourceId = BitConverter.ToUInt32(pathBytes, off + 8);
                LUID tLuid = new LUID { LowPart = BitConverter.ToUInt32(pathBytes, off + 20), HighPart = BitConverter.ToInt32(pathBytes, off + 24) };
                uint targetId = BitConverter.ToUInt32(pathBytes, off + 28);
                string name, devPath;
                GetTargetDetails(tLuid, targetId, out name, out devPath);
                if (!string.IsNullOrEmpty(nameSubstring) &&
                    (string.IsNullOrEmpty(name) || name.IndexOf(nameSubstring, StringComparison.OrdinalIgnoreCase) < 0))
                    continue;

                string gdi = GetSourceGdi(sLuid, sourceId);
                if (string.IsNullOrEmpty(gdi)) return -2;

                DEVMODE cur = new DEVMODE();
                cur.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
                if (!EnumDisplaySettingsEx(gdi, ENUM_CURRENT_SETTINGS, ref cur, 0)) return -3;
                if (cur.dmDisplayFrequency >= (uint)(targetHz - 1)) return 0;

                DEVMODE best = new DEVMODE();
                DEVMODE fb = new DEVMODE();
                bool found = false;
                bool foundFb = false;
                for (int m = 0; ; m++)
                {
                    DEVMODE cand = new DEVMODE();
                    cand.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
                    if (!EnumDisplaySettingsEx(gdi, m, ref cand, 0)) break;
                    bool hzOk = (cand.dmDisplayFrequency >= (uint)(targetHz - 1) && cand.dmDisplayFrequency <= (uint)(targetHz + 2));
                    if (!hzOk) continue;
                    if (cand.dmPelsWidth == cur.dmPelsWidth && cand.dmPelsHeight == cur.dmPelsHeight)
                    {
                        best = cand;
                        found = true;
                        break;
                    }
                    if (!foundFb && fallbackWidth > 0 && fallbackHeight > 0 &&
                        cand.dmPelsWidth == (uint)fallbackWidth && cand.dmPelsHeight == (uint)fallbackHeight)
                    {
                        fb = cand;
                        foundFb = true;
                    }
                }
                if (!found && foundFb) { best = fb; found = true; }
                if (!found) return -4;

                best.dmFields = DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY;
                return ChangeDisplaySettingsEx(gdi, ref best, IntPtr.Zero, 0, IntPtr.Zero);
            }
            return -1;
        }

        public static int SwitchToSingleMonitor(string nameSubstring, int targetHz)
        {
            uint numPaths, numModes;
            byte[] pathBytes, modeBytes;
            QuerySafe(QDC_ALL_PATHS, out numPaths, out pathBytes, out numModes, out modeBytes);
            int matched = -1;
            for (int i = 0; i < (int)numPaths; i++)
            {
                int off = i * PATH_SIZE;
                int avail = BitConverter.ToInt32(pathBytes, off + 60);
                if (avail == 0) continue;
                LUID tLuid = new LUID { LowPart = BitConverter.ToUInt32(pathBytes, off + 20), HighPart = BitConverter.ToInt32(pathBytes, off + 24) };
                uint targetId = BitConverter.ToUInt32(pathBytes, off + 28);
                string name, devPath;
                GetTargetDetails(tLuid, targetId, out name, out devPath);
                if (string.IsNullOrEmpty(nameSubstring) ||
                    (!string.IsNullOrEmpty(name) && name.IndexOf(nameSubstring, StringComparison.OrdinalIgnoreCase) >= 0))
                {
                    matched = i;
                    uint pFlags = BitConverter.ToUInt32(pathBytes, off + 68);
                    if ((pFlags & DISPLAYCONFIG_PATH_ACTIVE) != 0) break;
                }
            }
            if (matched < 0) return -1;

            byte[] singlePath = new byte[PATH_SIZE];
            Buffer.BlockCopy(pathBytes, matched * PATH_SIZE, singlePath, 0, PATH_SIZE);
            Buffer.BlockCopy(BitConverter.GetBytes((uint)0), 0, singlePath, 8, 4);
            Buffer.BlockCopy(BitConverter.GetBytes((uint)0xFFFFFFFF), 0, singlePath, 12, 4);
            Buffer.BlockCopy(BitConverter.GetBytes((uint)0xFFFFFFFF), 0, singlePath, 32, 4);
            Buffer.BlockCopy(BitConverter.GetBytes(DISPLAYCONFIG_PATH_ACTIVE), 0, singlePath, 68, 4);

            int rc = SetDisplayConfig(1, singlePath, 0, null, SDC_APPLY | SDC_TOPOLOGY_SUPPLIED | SDC_ALLOW_PATH_ORDER_CHANGES);
            if (rc == 0 && targetHz > 0)
            {
                EnforceRefreshRate(nameSubstring, targetHz, 1920, 1080);
            }
            return rc;
        }
    }

    // ------------------------------------------------------------------------
    // PowerProf Interop (Active Scheme, IDLESTATEMAX, IDLEDISABLE, Switch)
    // ------------------------------------------------------------------------
    public static class PowerInterop
    {
        [DllImport("powrprof.dll")]
        private static extern uint PowerGetActiveScheme(IntPtr UserRootPowerKey, out IntPtr ActivePolicyGuid);

        [DllImport("powrprof.dll")]
        private static extern uint PowerSetActiveScheme(IntPtr UserRootPowerKey, ref Guid SchemeGuid);

        [DllImport("powrprof.dll")]
        private static extern uint PowerReadACValueIndex(IntPtr RootPowerKey, ref Guid SchemeGuid, ref Guid SubGroupGuid, ref Guid SettingGuid, out uint AcValueIndex);

        [DllImport("powrprof.dll")]
        private static extern uint PowerWriteACValueIndex(IntPtr RootPowerKey, ref Guid SchemeGuid, ref Guid SubGroupGuid, ref Guid SettingGuid, uint AcValueIndex);

        [DllImport("powrprof.dll")]
        private static extern uint PowerReadFriendlyName(IntPtr RootPowerKey, ref Guid SchemeGuid, IntPtr SubGroupGuid, IntPtr SettingGuid, byte[] Buffer, ref uint BufferSize);

        [DllImport("kernel32.dll")]
        private static extern IntPtr LocalFree(IntPtr hMem);

        public static string GetActiveSchemeGuid()
        {
            IntPtr pGuid = IntPtr.Zero;
            try
            {
                if (PowerGetActiveScheme(IntPtr.Zero, out pGuid) == 0 && pGuid != IntPtr.Zero)
                {
                    Guid g = (Guid)Marshal.PtrToStructure(pGuid, typeof(Guid));
                    return g.ToString().ToLowerInvariant();
                }
            }
            catch { }
            finally
            {
                if (pGuid != IntPtr.Zero) LocalFree(pGuid);
            }
            return "";
        }

        public static string GetSchemeFriendlyName(string guidStr)
        {
            Guid g;
            if (!Guid.TryParse(guidStr, out g)) return guidStr;
            uint sz = 0;
            uint rc = PowerReadFriendlyName(IntPtr.Zero, ref g, IntPtr.Zero, IntPtr.Zero, null, ref sz);
            if ((rc == 0 || rc == 234) && sz > 0)
            {
                byte[] buf = new byte[sz];
                if (PowerReadFriendlyName(IntPtr.Zero, ref g, IntPtr.Zero, IntPtr.Zero, buf, ref sz) == 0)
                    return Encoding.Unicode.GetString(buf).TrimEnd('\0');
            }
            return guidStr;
        }

        public static bool SchemeExists(string guidStr)
        {
            Guid g;
            if (!Guid.TryParse(guidStr, out g)) return false;
            uint sz = 0;
            uint rc = PowerReadFriendlyName(IntPtr.Zero, ref g, IntPtr.Zero, IntPtr.Zero, null, ref sz);
            return ((rc == 0 || rc == 234) && sz > 0);
        }

        public static int ReadAcDword(string schemeStr, string subStr, string setStr)
        {
            Guid gs, gsub, gset;
            if (!Guid.TryParse(schemeStr, out gs) || !Guid.TryParse(subStr, out gsub) || !Guid.TryParse(setStr, out gset)) return -1;
            uint val = 0;
            return PowerReadACValueIndex(IntPtr.Zero, ref gs, ref gsub, ref gset, out val) == 0 ? (int)val : -1;
        }

        public static bool WriteAcDword(string schemeStr, string subStr, string setStr, uint val)
        {
            Guid gs, gsub, gset;
            if (!Guid.TryParse(schemeStr, out gs) || !Guid.TryParse(subStr, out gsub) || !Guid.TryParse(setStr, out gset)) return false;
            return PowerWriteACValueIndex(IntPtr.Zero, ref gs, ref gsub, ref gset, val) == 0;
        }

        public static bool SetActiveScheme(string guidStr)
        {
            Guid g;
            if (!Guid.TryParse(guidStr, out g)) return false;
            return PowerSetActiveScheme(IntPtr.Zero, ref g) == 0;
        }
    }

    // ------------------------------------------------------------------------
    // Optional NVIDIA NVML + NVAPI DRS Reader (Cleanly No-Ops on AMD Radeon)
    // ------------------------------------------------------------------------
    public class NvmlInfo
    {
        public bool Available { get; set; }
        public string Name { get; set; }
        public string DriverVersion { get; set; }
        public int PcieLinkWidth { get; set; }
        public int Bar1TotalMiB { get; set; }
        public int TemperatureC { get; set; }
    }

    public static class NvidiaInterop
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct nvmlBAR1Memory_t { public ulong bar1Total; public ulong bar1Free; public ulong bar1Used; }

        [DllImport("nvml.dll", EntryPoint = "nvmlInit_v2")]
        private static extern int nvmlInit();

        [DllImport("nvml.dll")]
        private static extern int nvmlSystemGetDriverVersion(StringBuilder version, uint length);

        [DllImport("nvml.dll", EntryPoint = "nvmlDeviceGetHandleByIndex_v2")]
        private static extern int nvmlDeviceGetHandleByIndex(uint index, out IntPtr device);

        [DllImport("nvml.dll")]
        private static extern int nvmlDeviceGetName(IntPtr device, StringBuilder name, uint length);

        [DllImport("nvml.dll")]
        private static extern int nvmlDeviceGetCurrPcieLinkWidth(IntPtr device, out uint currLinkWidth);

        [DllImport("nvml.dll")]
        private static extern int nvmlDeviceGetBAR1MemoryInfo(IntPtr device, out nvmlBAR1Memory_t bar1Memory);

        [DllImport("nvml.dll")]
        private static extern int nvmlDeviceGetTemperature(IntPtr device, int sensorType, out uint temp);

        [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
        private static extern IntPtr NvApiQueryInterface(uint id);

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int NvApiInitDel();
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int DrsCreateSessionDel(out IntPtr phSession);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int DrsDestroySessionDel(IntPtr hSession);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int DrsLoadSettingsDel(IntPtr hSession);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int DrsFindProfileDel(IntPtr hSession, IntPtr pName2048, out IntPtr phProfile);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int DrsGetBaseDel(IntPtr hSession, out IntPtr phProfile);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int DrsGetSettingDel(IntPtr hSession, IntPtr hProfile, uint settingId, IntPtr pSetting, ref uint x);

        private static bool s_nvmlInit;

        public static NvmlInfo QueryNvml()
        {
            NvmlInfo info = new NvmlInfo();
            info.Name = "";
            info.DriverVersion = "";
            try
            {
                if (!s_nvmlInit)
                {
                    if (nvmlInit() != 0) return info;
                    s_nvmlInit = true;
                }
                IntPtr dev;
                if (nvmlDeviceGetHandleByIndex(0, out dev) != 0 || dev == IntPtr.Zero) return info;
                StringBuilder sbN = new StringBuilder(96);
                StringBuilder sbD = new StringBuilder(64);
                nvmlDeviceGetName(dev, sbN, (uint)sbN.Capacity);
                nvmlSystemGetDriverVersion(sbD, (uint)sbD.Capacity);
                uint w = 0;
                nvmlDeviceGetCurrPcieLinkWidth(dev, out w);
                nvmlBAR1Memory_t b1;
                int barMib = 0;
                if (nvmlDeviceGetBAR1MemoryInfo(dev, out b1) == 0 && b1.bar1Total > 0)
                    barMib = (int)(b1.bar1Total / (1024UL * 1024UL));
                uint tc = 0;
                nvmlDeviceGetTemperature(dev, 0, out tc);

                info.Available = true;
                info.Name = sbN.ToString();
                info.DriverVersion = sbD.ToString();
                info.PcieLinkWidth = (int)w;
                info.Bar1TotalMiB = barMib;
                info.TemperatureC = (int)tc;
            }
            catch { info.Available = false; }
            return info;
        }

        public static Dictionary<uint, uint> QueryCs2DrsSettings(uint[] settingIds, out string errorOut)
        {
            errorOut = "";
            Dictionary<uint, uint> map = new Dictionary<uint, uint>();
            try
            {
                IntPtr pInit = NvApiQueryInterface(0x0150E828u);
                if (pInit == IntPtr.Zero) { errorOut = "nvapi unavailable"; return map; }
                NvApiInitDel fnInit = (NvApiInitDel)Marshal.GetDelegateForFunctionPointer(pInit, typeof(NvApiInitDel));
                int rc = fnInit();
                if (rc != 0) { errorOut = "NvAPI_Initialize=" + rc; return map; }

                DrsCreateSessionDel fnCreate = (DrsCreateSessionDel)Marshal.GetDelegateForFunctionPointer(NvApiQueryInterface(0x0694D52Eu), typeof(DrsCreateSessionDel));
                DrsDestroySessionDel fnDestroy = (DrsDestroySessionDel)Marshal.GetDelegateForFunctionPointer(NvApiQueryInterface(0xDAD9CFF8u), typeof(DrsDestroySessionDel));
                DrsLoadSettingsDel fnLoad = (DrsLoadSettingsDel)Marshal.GetDelegateForFunctionPointer(NvApiQueryInterface(0x375DBD6Bu), typeof(DrsLoadSettingsDel));
                DrsFindProfileDel fnFind = (DrsFindProfileDel)Marshal.GetDelegateForFunctionPointer(NvApiQueryInterface(0x7E4A9A0Bu), typeof(DrsFindProfileDel));
                DrsGetBaseDel fnBase = (DrsGetBaseDel)Marshal.GetDelegateForFunctionPointer(NvApiQueryInterface(0xDA8466A0u), typeof(DrsGetBaseDel));
                DrsGetSettingDel fnGet = (DrsGetSettingDel)Marshal.GetDelegateForFunctionPointer(NvApiQueryInterface(0xEA99498Du), typeof(DrsGetSettingDel));

                IntPtr hSess = IntPtr.Zero;
                if (fnCreate(out hSess) != 0 || hSess == IntPtr.Zero) { errorOut = "DRS_CreateSession failed"; return map; }
                try
                {
                    if (fnLoad(hSess) != 0) { errorOut = "DRS_LoadSettings failed"; return map; }
                    IntPtr hBase = IntPtr.Zero;
                    fnBase(hSess, out hBase);

                    IntPtr pName = Marshal.AllocHGlobal(4096);
                    IntPtr pBuf = Marshal.AllocHGlobal(12320);
                    try
                    {
                        byte[] nameBytes = new byte[4096];
                        byte[] cs2Bytes = Encoding.Unicode.GetBytes("Counter-strike 2");
                        Buffer.BlockCopy(cs2Bytes, 0, nameBytes, 0, cs2Bytes.Length);
                        Marshal.Copy(nameBytes, 0, pName, 4096);

                        IntPtr hProf = IntPtr.Zero;
                        if (fnFind(hSess, pName, out hProf) != 0 || hProf == IntPtr.Zero)
                            hProf = hBase;

                        byte[] blank = new byte[12320];
                        Buffer.BlockCopy(BitConverter.GetBytes(0x00013020u), 0, blank, 0, 4);

                        for (int i = 0; i < settingIds.Length; i++)
                        {
                            uint sid = settingIds[i];
                            Marshal.Copy(blank, 0, pBuf, 12320);
                            uint dummy = 0;
                            int r1 = fnGet(hSess, hProf, sid, pBuf, ref dummy);
                            if (r1 == 0)
                            {
                                map[sid] = (uint)Marshal.ReadInt32(pBuf, 8220);
                            }
                            else if (r1 == -167 && hBase != IntPtr.Zero && hProf != hBase)
                            {
                                Marshal.Copy(blank, 0, pBuf, 12320);
                                dummy = 0;
                                int r2 = fnGet(hSess, hBase, sid, pBuf, ref dummy);
                                map[sid] = (r2 == 0) ? (uint)Marshal.ReadInt32(pBuf, 8220) : 0u;
                            }
                            else
                            {
                                map[sid] = 0u;
                            }
                        }
                    }
                    finally
                    {
                        Marshal.FreeHGlobal(pName);
                        Marshal.FreeHGlobal(pBuf);
                    }
                }
                finally
                {
                    fnDestroy(hSess);
                }
            }
            catch (Exception ex)
            {
                errorOut = ex.Message;
            }
            return map;
        }
    }

    // ------------------------------------------------------------------------
    // Conservation-of-Time WM_INPUT Raw Mouse Polling & Kinematics Verifier
    // (1000 / 2000 / 4000 / 8000 Hz | Safe C# 5.0 Managed Buffer | Zero unsafe)
    // ------------------------------------------------------------------------
    public class PollBenchReport
    {
        public bool Success { get; set; }
        public int TargetHz { get; set; }
        public int MouseDpi { get; set; }
        public double TargetIntervalUs { get; set; }
        public double RequiredIps { get; set; }
        public double PeakHandSpeedIps { get; set; }
        public double SaturatedHz { get; set; }
        public double PeakBurstHz { get; set; }
        public double TrueCadenceUs { get; set; }
        public double JitterStdDevUs { get; set; }
        public int SampleCount { get; set; }
        public string TierLabel { get; set; }
        public string Verdict { get; set; }
        public string Headline { get; set; }
        public string Summary { get; set; }
    }

    public static class RawInputBenchInterop
    {
        private const int WM_INPUT = 0x00FF;
        private const uint RID_INPUT = 0x10000003;
        private const uint RIM_TYPEMOUSE = 0;
        private const uint RIDEV_REMOVE = 0x00000001;
        private const uint RIDEV_INPUTSINK = 0x00000100;
        private const uint PM_REMOVE = 0x0001;
        private const uint QS_ALLINPUT = 0x04FF;

        [StructLayout(LayoutKind.Sequential)]
        private struct RAWINPUTDEVICE
        {
            public ushort usUsagePage;
            public ushort usUsage;
            public uint dwFlags;
            public IntPtr hwndTarget;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct RAWINPUTHEADER
        {
            public uint dwType;
            public uint dwSize;
            public IntPtr hDevice;
            public IntPtr wParam;
        }

        [StructLayout(LayoutKind.Explicit)]
        private struct RAWMOUSE
        {
            [FieldOffset(0)] public ushort usFlags;
            [FieldOffset(4)] public uint ulButtons;
            [FieldOffset(12)] public int lLastX;
            [FieldOffset(16)] public int lLastY;
            [FieldOffset(20)] public uint ulExtraInformation;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MSG
        {
            public IntPtr hwnd;
            public uint message;
            public IntPtr wParam;
            public IntPtr lParam;
            public uint time;
            public int ptX;
            public int ptY;
        }

        private struct SamplePt
        {
            public long Qpc;
            public int Counts;
        }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool RegisterRawInputDevices(RAWINPUTDEVICE[] pRawInputDevices, uint uiNumDevices, uint cbSize);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern uint GetRawInputData(IntPtr hRawInput, uint uiCommand, IntPtr pData, ref uint pcbSize, uint cbSizeHeader);

        [DllImport("user32.dll")]
        private static extern bool PeekMessageW(out MSG lpMsg, IntPtr hWnd, uint wMsgFilterMin, uint wMsgFilterMax, uint wRemoveMsg);

        [DllImport("user32.dll")]
        private static extern IntPtr DispatchMessageW(ref MSG lpMsg);

        [DllImport("user32.dll")]
        private static extern uint MsgWaitForMultipleObjects(uint nCount, IntPtr[] pHandles, bool fWaitAll, uint dwMilliseconds, uint dwWakeMask);

        private sealed class SinkWin : NativeWindow, IDisposable
        {
            public readonly List<SamplePt> Samples = new List<SamplePt>(16384);
            private readonly IntPtr _buf;
            private readonly uint _hdrSize;

            public SinkWin()
            {
                _buf = Marshal.AllocHGlobal(128);
                _hdrSize = (uint)Marshal.SizeOf(typeof(RAWINPUTHEADER));
                CreateParams cp = new CreateParams();
                cp.Caption = "HardslateLiteRawInputSink";
                cp.Parent = new IntPtr(-3); // HWND_MESSAGE
                CreateHandle(cp);
            }

            protected override void WndProc(ref Message m)
            {
                if (m.Msg == WM_INPUT)
                {
                    long qpc = Stopwatch.GetTimestamp();
                    uint dwSize = 128;
                    uint copied = GetRawInputData(m.LParam, RID_INPUT, _buf, ref dwSize, _hdrSize);
                    if (copied > _hdrSize && copied <= 128)
                    {
                        RAWINPUTHEADER hdr = (RAWINPUTHEADER)Marshal.PtrToStructure(_buf, typeof(RAWINPUTHEADER));
                        if (hdr.dwType == RIM_TYPEMOUSE)
                        {
                            IntPtr pMouse = new IntPtr(_buf.ToInt64() + (long)_hdrSize);
                            RAWMOUSE mouse = (RAWMOUSE)Marshal.PtrToStructure(pMouse, typeof(RAWMOUSE));
                            if ((mouse.usFlags & 0x01) == 0 && (mouse.lLastX != 0 || mouse.lLastY != 0))
                            {
                                double dx = (double)mouse.lLastX;
                                double dy = (double)mouse.lLastY;
                                int mag = (int)Math.Max(1, Math.Round(Math.Sqrt(dx * dx + dy * dy)));
                                SamplePt pt = new SamplePt();
                                pt.Qpc = qpc;
                                pt.Counts = mag;
                                Samples.Add(pt);
                            }
                        }
                    }
                    return;
                }
                base.WndProc(ref m);
            }

            public void Dispose()
            {
                if (Handle != IntPtr.Zero) DestroyHandle();
                if (_buf != IntPtr.Zero) Marshal.FreeHGlobal(_buf);
            }
        }

        private static volatile bool s_isRunning;
        private static volatile int s_liveElapsedMs;
        private static volatile int s_livePackets;
        private static volatile PollBenchReport s_lastReport;

        public static bool IsCaptureRunning { get { return s_isRunning; } }
        public static int LiveElapsedMs { get { return s_liveElapsedMs; } }
        public static int LivePacketCount { get { return s_livePackets; } }
        public static PollBenchReport LastCompletedReport { get { return s_lastReport; } }

        private static PollBenchReport ExecuteCaptureWorker(int durationMs, int targetHz, int mouseDpi, bool publishLive)
        {
            SinkWin sink = null;
            bool reg = false;
            try
            {
                Thread.CurrentThread.Priority = ThreadPriority.Highest;
                sink = new SinkWin();
                RAWINPUTDEVICE[] rid = new RAWINPUTDEVICE[1];
                rid[0].usUsagePage = 0x01;
                rid[0].usUsage = 0x02;
                rid[0].dwFlags = RIDEV_INPUTSINK;
                rid[0].hwndTarget = sink.Handle;

                if (!RegisterRawInputDevices(rid, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE))))
                {
                    return new PollBenchReport
                    {
                        Success = false, TargetHz = targetHz, MouseDpi = mouseDpi,
                        Verdict = "FAIL", Headline = "ERROR - RegisterRawInputDevices failed",
                        Summary = "Win32 error " + Marshal.GetLastWin32Error()
                    };
                }
                reg = true;

                Stopwatch sw = Stopwatch.StartNew();
                while (true)
                {
                    MSG msg;
                    while (PeekMessageW(out msg, IntPtr.Zero, 0, 0, PM_REMOVE))
                    {
                        DispatchMessageW(ref msg);
                    }
                    long el = sw.ElapsedMilliseconds;
                    if (publishLive)
                    {
                        s_liveElapsedMs = (int)el;
                        s_livePackets = sink.Samples.Count;
                    }
                    if (el >= durationMs) break;
                    long rem = durationMs - el;
                    uint waitMs = (uint)(rem < 1 ? 1 : (rem > 20 ? 20 : rem));
                    MsgWaitForMultipleObjects(0, null, false, waitMs, QS_ALLINPUT);
                }
                sw.Stop();
                return Analyze(sink.Samples, sw.Elapsed.TotalMilliseconds, targetHz, mouseDpi);
            }
            catch (Exception ex)
            {
                return new PollBenchReport
                {
                    Success = false, TargetHz = targetHz, MouseDpi = mouseDpi,
                    Verdict = "FAIL", Headline = "ERROR - " + ex.Message, Summary = ex.Message
                };
            }
            finally
            {
                if (reg)
                {
                    RAWINPUTDEVICE[] rem = new RAWINPUTDEVICE[1];
                    rem[0].usUsagePage = 0x01;
                    rem[0].usUsage = 0x02;
                    rem[0].dwFlags = RIDEV_REMOVE;
                    rem[0].hwndTarget = IntPtr.Zero;
                    RegisterRawInputDevices(rem, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE)));
                }
                if (sink != null) sink.Dispose();
            }
        }

        public static bool StartAsyncCapture(int durationMs, int targetHz, int mouseDpi)
        {
            if (s_isRunning) return false;
            if (targetHz < 500) targetHz = 1000;
            if (mouseDpi < 200) mouseDpi = 1600;
            if (Process.GetProcessesByName("cs2").Length > 0)
            {
                PollBenchReport blk = new PollBenchReport();
                blk.Success = false;
                blk.TargetHz = targetHz;
                blk.MouseDpi = mouseDpi;
                blk.Verdict = "WARN";
                blk.Headline = "BLOCKED - Close CS2 before running desktop WM_INPUT bench";
                blk.Summary = blk.Headline;
                s_lastReport = blk;
                s_isRunning = false;
                return false;
            }

            s_isRunning = true;
            s_liveElapsedMs = 0;
            s_livePackets = 0;
            s_lastReport = null;

            Thread worker = new Thread(delegate()
            {
                PollBenchReport result = null;
                try
                {
                    result = ExecuteCaptureWorker(durationMs, targetHz, mouseDpi, true);
                }
                finally
                {
                    s_lastReport = result ?? new PollBenchReport { Success = false, Verdict = "FAIL", Headline = "ERROR", Summary = "Capture failed." };
                    s_isRunning = false;
                }
            });
            worker.IsBackground = true;
            worker.SetApartmentState(ApartmentState.STA);
            worker.Start();
            return true;
        }

        public static PollBenchReport RunCapture(int durationMs, int targetHz, int mouseDpi)
        {
            if (targetHz < 500) targetHz = 1000;
            if (mouseDpi < 200) mouseDpi = 1600;
            if (Process.GetProcessesByName("cs2").Length > 0)
            {
                PollBenchReport blk = new PollBenchReport();
                blk.Success = false;
                blk.TargetHz = targetHz;
                blk.MouseDpi = mouseDpi;
                blk.Verdict = "WARN";
                blk.Headline = "BLOCKED - Close CS2 before running desktop WM_INPUT bench";
                blk.Summary = blk.Headline;
                return blk;
            }

            PollBenchReport result = null;
            Thread worker = new Thread(delegate()
            {
                result = ExecuteCaptureWorker(durationMs, targetHz, mouseDpi, false);
            });
            worker.IsBackground = true;
            worker.SetApartmentState(ApartmentState.STA);
            worker.Start();
            worker.Join(durationMs + 2500);
            return result ?? new PollBenchReport { Success = false, Verdict = "FAIL", Headline = "TIMEOUT", Summary = "Benchmark worker timed out." };
        }

        private static PollBenchReport Analyze(List<SamplePt> samples, double elapsedMs, int targetHz, int mouseDpi)
        {
            double targetUs = Math.Round(1000000.0 / targetHz, 1);
            double reqIps = Math.Round((double)targetHz / mouseDpi, 2);

            if (samples.Count < 60)
            {
                return new PollBenchReport
                {
                    Success = false, TargetHz = targetHz, MouseDpi = mouseDpi,
                    TargetIntervalUs = targetUs, RequiredIps = reqIps, SampleCount = samples.Count,
                    TierLabel = "RETRY", Verdict = "WARN",
                    Headline = string.Format("RETRY - Move mouse continuously (> {0:0.0} in/s @ {1} DPI)", reqIps, mouseDpi),
                    Summary = string.Format("Captured only {0} packets in {1:0} ms.", samples.Count, elapsedMs)
                };
            }

            double usPerTick = 1000000.0 / Stopwatch.Frequency;
            long winTicks = (long)(0.025 * Stopwatch.Frequency);
            List<double> winHzList = new List<double>();
            List<double> winIpsList = new List<double>();

            int right = 0;
            long runCounts = 0;
            for (int left = 0; left < samples.Count; left++)
            {
                if (left > 0) runCounts -= samples[left - 1].Counts;
                while (right < samples.Count && (samples[right].Qpc - samples[left].Qpc) < winTicks)
                {
                    runCounts += samples[right].Counts;
                    right++;
                }
                if (right < samples.Count)
                {
                    int intervals = right - left;
                    double spanSec = (samples[right].Qpc - samples[left].Qpc) / (double)Stopwatch.Frequency;
                    if (intervals >= 12 && spanSec >= 0.020 && spanSec <= 0.040)
                    {
                        double hz = intervals / spanSec;
                        double ips = (runCounts / spanSec) / mouseDpi;
                        if (hz <= 9000.0)
                        {
                            winHzList.Add(hz);
                            winIpsList.Add(ips);
                        }
                    }
                }
            }

            double peakIps = winIpsList.Count > 0 ? winIpsList.Max() : 0.0;
            double satHz = 0.0;
            double burstHz = 0.0;
            if (winHzList.Count > 0)
            {
                winHzList.Sort();
                burstHz = winHzList[(int)(winHzList.Count * 0.98)];
                List<double> topQ = winHzList.Skip((int)(winHzList.Count * 0.75)).ToList();
                satHz = topQ.Count > 0 ? topQ.Average() : burstHz;
            }

            List<double> pairUs = new List<double>(samples.Count / 2);
            for (int i = 2; i < samples.Count; i++)
            {
                double dt2 = (samples[i].Qpc - samples[i - 2].Qpc) * usPerTick * 0.5;
                if (dt2 <= 1800.0) pairUs.Add(dt2);
            }

            if (satHz <= 0.0 || pairUs.Count < 20)
            {
                return new PollBenchReport
                {
                    Success = false, TargetHz = targetHz, MouseDpi = mouseDpi,
                    TargetIntervalUs = targetUs, RequiredIps = reqIps, PeakHandSpeedIps = Math.Round(peakIps, 1),
                    SampleCount = samples.Count, TierLabel = "RETRY", Verdict = "WARN",
                    Headline = "RETRY - Keep mouse moving in smooth continuous circles for full 3s",
                    Summary = "Mouse paused too frequently during capture window."
                };
            }

            pairUs.Sort();
            List<double> trim = pairUs.Skip((int)(pairUs.Count * 0.10)).Take((int)(pairUs.Count * 0.80)).ToList();
            double mean = trim.Average();
            double sumSq = 0.0;
            for (int i = 0; i < trim.Count; i++) { double d = trim[i] - mean; sumSq += d * d; }
            double stdUs = Math.Sqrt(sumSq / Math.Max(1, trim.Count));
            double trueUs = 1000000.0 / satHz;

            bool speedOk = (peakIps >= reqIps * 1.10);
            bool rateOk = (satHz >= targetHz * 0.88);
            double maxJit = targetHz >= 4000 ? 65.0 : (targetHz >= 2000 ? 90.0 : 140.0);
            bool jitOk = (stdUs <= maxJit);

            string tier = "< 500 Hz";
            if (satHz >= 6800) tier = "8000 Hz";
            else if (satHz >= 3450) tier = "4000 Hz";
            else if (satHz >= 1760) tier = "2000 Hz";
            else if (satHz >= 880) tier = "1000 Hz";
            else if (satHz >= 440) tier = "500 Hz";

            string verdict;
            string headline;
            if (!rateOk && !speedOk)
            {
                verdict = "WARN";
                headline = string.Format("SWIPE FASTER - Hand {0:0.0} in/s below {1:0.0} in/s saturation floor @ {2} DPI", peakIps, reqIps, mouseDpi);
            }
            else if (rateOk && jitOk)
            {
                verdict = "PASS";
                headline = string.Format("PASS - {0} LOCKED ({1:0.0} us cadence | +/-{2:0.0} us USB jitter)", tier, trueUs, stdUs);
            }
            else if (rateOk && !jitOk)
            {
                verdict = "WARN";
                headline = string.Format("WARN - {0} REACHED, ELEVATED JITTER (+/-{1:0.0} us - check USB root port / RF)", tier, stdUs);
            }
            else
            {
                verdict = "WARN";
                headline = string.Format("DRIFT - Measured {0} ({1:0} Hz vs {2} Hz target - check mouse firmware slot)", tier, satHz, targetHz);
            }

            return new PollBenchReport
            {
                Success = true,
                TargetHz = targetHz,
                MouseDpi = mouseDpi,
                TargetIntervalUs = targetUs,
                RequiredIps = reqIps,
                PeakHandSpeedIps = Math.Round(peakIps, 1),
                SaturatedHz = Math.Round(satHz, 0),
                PeakBurstHz = Math.Round(burstHz, 0),
                TrueCadenceUs = Math.Round(trueUs, 1),
                JitterStdDevUs = Math.Round(stdUs, 1),
                SampleCount = samples.Count,
                TierLabel = tier,
                Verdict = verdict,
                Headline = headline,
                Summary = string.Format("{0} | Sustained {1:0} Hz (pk {2:0} Hz) | Hand {3:0.0} in/s | {4} pkts",
                    headline, satHz, burstHz, peakIps, samples.Count)
            };
        }
    }
}
'@

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hashBytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($csharpSource))
        $hash16 = ([System.BitConverter]::ToString($hashBytes) -replace '-', '').Substring(0, 16)
    } finally {
        $sha.Dispose()
    }

    $cacheDll = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "cache", ("HardslateLiteNative_{0}.dll" -f $hash16))
    if ([System.IO.File]::Exists($cacheDll)) {
        try {
            $null = [System.Reflection.Assembly]::Load([System.IO.File]::ReadAllBytes($cacheDll))
            if (([System.Management.Automation.PSTypeName]'HardslateLiteNative.SiliconInterop').Type) {
                return
            }
        } catch {}
    }

    try {
        $cp = New-Object System.CodeDom.Compiler.CompilerParameters
        $cp.GenerateExecutable = $false
        $cp.GenerateInMemory = $false
        $cp.OutputAssembly = $cacheDll
        $cp.CompilerOptions = "/optimize+"
        foreach ($asm in @("System.dll", "System.Core.dll", "System.Windows.Forms.dll")) {
            $null = $cp.ReferencedAssemblies.Add($asm)
        }
        $provider = New-Object Microsoft.CSharp.CSharpCodeProvider
        try {
            $cr = $provider.CompileAssemblyFromSource($cp, $csharpSource)
            if ($cr.Errors.HasErrors) {
                $errs = ($cr.Errors | ForEach-Object { $_.ToString() }) -join "; "
                throw ("HardslateLiteNative C# compile failed: {0}" -f $errs)
            }
        } finally {
            $provider.Dispose()
        }
        $null = [System.Reflection.Assembly]::Load([System.IO.File]::ReadAllBytes($cacheDll))
    } catch {
        # Fallback to direct in-memory Add-Type if disk cache write was blocked
        Add-Type -TypeDefinition $csharpSource -ReferencedAssemblies @("System.Core", "System.Windows.Forms") -ErrorAction Stop
    }
}


# ============================================================================
# HARDSLATE // MODULE 02: 100% READ-ONLY HARDWARE & TOPOLOGY INTAKE ENGINE
# Zero System Mutations | Anonymized PII by Default | Multi-Drive VDF Discovery
# ============================================================================

function Get-CpuMicrocodeHex {
    $raw = Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "Update Revision"
    if ($null -eq $raw) {
        $raw = Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "Previous Update Revision"
    }
    if ($null -ne $raw) {
        try {
            $bytes = [byte[]]@($raw)
            if ($bytes.Length -ge 8) {
                $hi = [BitConverter]::ToUInt32($bytes, 4)
                $lo = [BitConverter]::ToUInt32($bytes, 0)
                $rev = if ($hi -ne 0) { $hi } else { $lo }
                if ($rev -ne 0) { return ("0x{0:X}" -f $rev) }
            } elseif ($bytes.Length -ge 4) {
                $rev = [BitConverter]::ToUInt32($bytes, 0)
                if ($rev -ne 0) { return ("0x{0:X}" -f $rev) }
            }
        } catch {}
    }
    return "Unknown"
}

function Resolve-CpuArchitectureClass {
    param(
        [string]$Vendor,
        [string]$ModelName,
        [object]$Topo
    )
    $isIntel = ($Vendor -match 'Intel')
    $isAmd   = ($Vendor -match 'AMD')
    $hasX3d  = ($ModelName -match 'X3D') -or ($null -ne $Topo -and [int]$Topo.MaxL3GroupMiB -ge 64 -and $isAmd)

    if ($isIntel) {
        if (($null -ne $Topo -and [bool]$Topo.IsHybrid) -or ($ModelName -match '(1[2-4]\d{3}|Core.*Ultra)')) {
            return "IntelHybrid"
        }
        return "IntelStandard"
    }
    if ($isAmd) {
        if ($hasX3d) {
            $multiCcd = ($null -ne $Topo -and ([int]$Topo.L3GroupCount -ge 2 -or [int]$Topo.PhysicalCores -gt 8)) -or ($ModelName -match '(7900|7950|9900|9950)X3D')
            if ($multiCcd) { return "AmdDualCcdX3d" }
            return "AmdSingleCcdX3d"
        }
        return "AmdStandard"
    }
    return "GenericX64"
}

function Resolve-SteamAndCs2Discovery {
    $steamRoot = [string](Get-HardslateRegValue -Path "HKCU:\Software\Valve\Steam" -Name "SteamPath")
    if ([string]::IsNullOrWhiteSpace($steamRoot)) {
        $steamRoot = [string](Get-HardslateRegValue -Path "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam" -Name "InstallPath")
    }
    if ([string]::IsNullOrWhiteSpace($steamRoot) -and [System.IO.Directory]::Exists("C:\Program Files (x86)\Steam")) {
        $steamRoot = "C:\Program Files (x86)\Steam"
    }
    if (-not [string]::IsNullOrWhiteSpace($steamRoot)) {
        $steamRoot = $steamRoot.Replace('/', '\').TrimEnd('\')
    }

    $libraries = New-Object System.Collections.Generic.List[string]
    $cs2InstallDir = ""
    $activeAccountId = ""

    if (-not [string]::IsNullOrWhiteSpace($steamRoot) -and [System.IO.Directory]::Exists($steamRoot)) {
        $libraries.Add($steamRoot)
        $libVdf = [System.IO.Path]::Combine($steamRoot, "steamapps", "libraryfolders.vdf")
        if ([System.IO.File]::Exists($libVdf)) {
            $rawLib = Read-HardslateUtf8File -Path $libVdf
            $pathMatches = [regex]::Matches($rawLib, '"path"\s+"([^"]+)"')
            foreach ($m in $pathMatches) {
                $p = $m.Groups[1].Value.Replace('\\', '\').TrimEnd('\')
                if (-not [string]::IsNullOrWhiteSpace($p) -and -not $libraries.Contains($p)) {
                    $libraries.Add($p)
                }
            }

            # Prefer library block explicitly containing app "730"
            $blocks = [regex]::Split($rawLib, '(?m)^\s*"\d+"\s*$')
            foreach ($blk in $blocks) {
                if ($blk -match '"730"\s+"\d+"' -and $blk -match '"path"\s+"([^"]+)"') {
                    $candRoot = $Matches[1].Replace('\\', '\').TrimEnd('\')
                    $candCs2 = [System.IO.Path]::Combine($candRoot, "steamapps", "common", "Counter-Strike Global Offensive")
                    if ([System.IO.Directory]::Exists($candCs2)) {
                        $cs2InstallDir = $candCs2
                        break
                    }
                }
            }
        }

        if ([string]::IsNullOrWhiteSpace($cs2InstallDir)) {
            foreach ($lib in $libraries) {
                $cand = [System.IO.Path]::Combine($lib, "steamapps", "common", "Counter-Strike Global Offensive")
                if ([System.IO.Directory]::Exists($cand)) {
                    $cs2InstallDir = $cand
                    break
                }
            }
        }

        # Resolve MostRecent Steam user from loginusers.vdf -> SteamID3 = (SteamID64 - 0x0110000100000000)
        $loginVdf = [System.IO.Path]::Combine($steamRoot, "config", "loginusers.vdf")
        if ([System.IO.File]::Exists($loginVdf)) {
            $rawLogin = Read-HardslateUtf8File -Path $loginVdf
            $userMatches = [regex]::Matches($rawLogin, '"(7656\d{13})"\s*\{([^\}]*)\}')
            foreach ($um in $userMatches) {
                $sid64Str = $um.Groups[1].Value
                $body = $um.Groups[2].Value
                if ($body -match '"MostRecent"\s+"1"' -or $body -match '"mostrecent"\s+"1"') {
                    try {
                        $sid64 = [uint64]::Parse($sid64Str)
                        $sid3  = $sid64 - [uint64]0x0110000100000000
                        $candUd = [System.IO.Path]::Combine($steamRoot, "userdata", $sid3.ToString())
                        if ([System.IO.Directory]::Exists($candUd)) {
                            $activeAccountId = $sid3.ToString()
                            break
                        }
                    } catch {}
                }
            }
        }

        # Fallback: most recently modified userdata/<id>/730 folder
        if ([string]::IsNullOrWhiteSpace($activeAccountId)) {
            $udRoot = [System.IO.Path]::Combine($steamRoot, "userdata")
            if ([System.IO.Directory]::Exists($udRoot)) {
                $dirs = @(Get-ChildItem -LiteralPath $udRoot -Directory -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -match '^\d+$' -and $_.Name -ne '0' })
                $with730 = @($dirs | Where-Object { [System.IO.Directory]::Exists([System.IO.Path]::Combine($_.FullName, "730")) } |
                    Sort-Object LastWriteTimeUtc -Descending)
                if ($with730.Count -gt 0) {
                    $activeAccountId = $with730[0].Name
                } elseif ($dirs.Count -gt 0) {
                    $activeAccountId = ($dirs | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1).Name
                }
            }
        }
    }

    $cfgDir = if (-not [string]::IsNullOrWhiteSpace($cs2InstallDir)) { [System.IO.Path]::Combine($cs2InstallDir, "game", "csgo", "cfg") } else { "" }
    $autoexecPath = if (-not [string]::IsNullOrWhiteSpace($cfgDir)) { [System.IO.Path]::Combine($cfgDir, "autoexec.cfg") } else { "" }
    $prefsPath    = if (-not [string]::IsNullOrWhiteSpace($cfgDir)) { [System.IO.Path]::Combine($cfgDir, "hardslate_prefs.cfg") } else { "" }
    $userdata730  = if (-not [string]::IsNullOrWhiteSpace($steamRoot) -and -not [string]::IsNullOrWhiteSpace($activeAccountId)) {
        [System.IO.Path]::Combine($steamRoot, "userdata", $activeAccountId, "730", "local", "cfg")
    } else { "" }
    $videoTxtPath = if (-not [string]::IsNullOrWhiteSpace($userdata730)) { [System.IO.Path]::Combine($userdata730, "cs2_video.txt") } else { "" }
    $userConvarsVcfg = if (-not [string]::IsNullOrWhiteSpace($userdata730)) { [System.IO.Path]::Combine($userdata730, "cs2_user_convars_0_slot0.vcfg") } else { "" }
    $userKeysVcfg    = if (-not [string]::IsNullOrWhiteSpace($userdata730)) { [System.IO.Path]::Combine($userdata730, "cs2_user_keys_0_slot0.vcfg") } else { "" }
    $localConfigVdf = if (-not [string]::IsNullOrWhiteSpace($steamRoot) -and -not [string]::IsNullOrWhiteSpace($activeAccountId)) {
        [System.IO.Path]::Combine($steamRoot, "userdata", $activeAccountId, "config", "localconfig.vdf")
    } else { "" }

    return [PSCustomObject]@{
        SteamRoot           = $steamRoot
        Libraries           = $libraries.ToArray()
        Cs2InstallDir       = $cs2InstallDir
        Cs2CfgDir           = $cfgDir
        AutoexecPath        = $autoexecPath
        PrefsPath           = $prefsPath
        ActiveAccountId     = $activeAccountId
        Userdata730Cfg      = $userdata730
        VideoTxtPath        = $videoTxtPath
        UserConvarsVcfgPath = $userConvarsVcfg
        UserKeysVcfgPath    = $userKeysVcfg
        LocalConfigVdf      = $localConfigVdf
    }
}

function Parse-Cs2VideoSettings {
    param([string]$VideoTxtPath)
    $map = [ordered]@{}
    if ([string]::IsNullOrWhiteSpace($VideoTxtPath) -or -not [System.IO.File]::Exists($VideoTxtPath)) {
        return $map
    }
    $raw = Read-HardslateUtf8File -Path $VideoTxtPath
    $keysOfInterest = @(
        'setting.fullscreen', 'setting.nowindowborder', 'setting.fullscreen_min_on_focus_loss',
        'setting.defaultres', 'setting.defaultresheight', 'setting.refreshrate_numerator', 'setting.refreshrate_denominator',
        'setting.mat_vsync', 'setting.r_low_latency', 'setting.msaa_samples', 'setting.r_csgo_CMAA_enable',
        'setting.shaderquality', 'setting.r_texturefilteringquality', 'setting.SC_hdr_enabled_override',
        'setting.cpu_level', 'setting.gpu_mem_level', 'setting.prefer_performance_cores'
    )
    foreach ($k in $keysOfInterest) {
        $pat = '"' + [regex]::Escape($k) + '"\s+"([^"]*)"'
        if ($raw -match $pat) {
            $map[$k] = $Matches[1]
        }
    }
    return $map
}

function Parse-SteamCs2LaunchAndOverlay {
    param([string]$LocalConfigVdfPath)
    $out = [ordered]@{
        exists           = $false
        launchOptions    = ""
        overlayAppEnable = ""
        globalOverlay    = ""
    }
    if ([string]::IsNullOrWhiteSpace($LocalConfigVdfPath) -or -not [System.IO.File]::Exists($LocalConfigVdfPath)) {
        return $out
    }
    $out.exists = $true
    $raw = Read-HardslateUtf8File -Path $LocalConfigVdfPath
    # Scan every "730" block in localconfig.vdf using balanced brace extraction
    $hdrMatches = [regex]::Matches($raw, '"730"\s*\{')
    foreach ($hm in $hdrMatches) {
        $openIdx = $hm.Index + $hm.Length - 1
        $depth = 0
        $inQuotes = $false
        $closeIdx = -1
        for ($j = $openIdx; $j -lt $raw.Length; $j++) {
            $ch = $raw[$j]
            if ($ch -eq '"' -and ($j -eq 0 -or $raw[$j - 1] -ne '\')) {
                $inQuotes = -not $inQuotes
            } elseif (-not $inQuotes) {
                if ($ch -eq '{') { $depth++ }
                elseif ($ch -eq '}') {
                    $depth--
                    if ($depth -eq 0) { $closeIdx = $j; break }
                }
            }
        }
        if ($closeIdx -gt $openIdx) {
            $blk = $raw.Substring($openIdx, $closeIdx - $openIdx + 1)
            if ([string]::IsNullOrEmpty($out.launchOptions) -and $blk -match '(?m)^[ \t]*"LaunchOptions"\s+"([^"]*)"') {
                $out.launchOptions = $Matches[1]
            }
            if ([string]::IsNullOrEmpty($out.overlayAppEnable) -and $blk -match '(?m)^[ \t]*"OverlayAppEnable"\s+"([^"]*)"') {
                $out.overlayAppEnable = $Matches[1]
            }
        }
    }
    $mGlob = [regex]::Match($raw, '(?s)"system"\s*\{[^\}]*?"EnableGameOverlay"\s+"([^"]*)"')
    if ($mGlob.Success) { $out.globalOverlay = $mGlob.Groups[1].Value }
    return $out
}

function Parse-ExistingCs2Cvars {
    param([string[]]$CandidateFiles)
    $cvars = [ordered]@{}
    $tracked = @(
        'sensitivity', 'zoom_sensitivity_ratio', 'volume', 'snd_mixahead', 'rate',
        'fps_max', 'fps_max_ui', 'cl_crosshairsize', 'cl_crosshair_length', 'cl_crosshairthickness',
        'cl_crosshairgap', 'cl_crosshaircolor', 'cl_crosshairdot', 'cl_crosshair_drawoutline',
        'cl_crosshairstyle', 'cl_crosshairalpha', 'engine_low_latency_sleep_after_client_tick',
        'r_fullscreen_gamma', 'speaker_config'
    )
    $hasMultiActionBind = $false
    foreach ($f in $CandidateFiles) {
        if ([string]::IsNullOrWhiteSpace($f) -or -not [System.IO.File]::Exists($f)) { continue }
        $isVcfg = $f.EndsWith(".vcfg", [System.StringComparison]::OrdinalIgnoreCase)
        $lines = [System.IO.File]::ReadAllLines($f, [System.Text.Encoding]::UTF8)
        foreach ($ln in $lines) {
            $trim = $ln.Trim()
            if ([string]::IsNullOrWhiteSpace($trim) -or $trim.StartsWith("//")) { continue }
            if (-not $isVcfg -and $trim -match '(?i)^bind\s+\S+\s+"[^"]*;\s*[+-]?(jump|attack|throw)') {
                $hasMultiActionBind = $true
            }
            foreach ($tk in $tracked) {
                if ($trim -match ('(?i)^"?' + [regex]::Escape($tk) + '"?\s+"?([^"\s;/]+)"?')) {
                    $rawVal = $Matches[1].Trim()
                    # Strict non-PII allowlist: only numeric or boolean cvar values are ever captured
                    if ($rawVal -match '^(?i)(-?\d+(\.\d+)?|true|false)$') {
                        $normVal = $rawVal
                        if ($isVcfg -and $rawVal -match '^-?\d+\.\d+$') {
                            $dv = 0.0
                            if ([double]::TryParse($rawVal, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$dv)) {
                                if ([Math]::Abs($dv) -lt 1e-9) { $dv = 0.0 }
                                $normVal = $dv.ToString("0.######", [System.Globalization.CultureInfo]::InvariantCulture)
                            }
                        }
                        $cvars[$tk] = $normVal
                    }
                }
            }
        }
    }
    $cvars['_hasIllegalMultiActionJumpthrow'] = $hasMultiActionBind
    return $cvars
}

function Scan-NicClassRegistry {
    $adapters = New-Object System.Collections.Generic.List[object]
    $trackedKeys = @(
        '*EEE', 'EEELinkAdvertisement', 'AdvancedEEE', 'GreenEthernet', 'PowerSavingMode', 'ULPMode',
        'EnableGreenEthernet', 'GigaLite', 'ReduceSpeedOnPowerDown', '*FlowControl', '*InterruptModeration',
        'ITR', '*IdleRestriction', '*Uro', '*RscIPv4', '*RscIPv6', '*LsoV2IPv4', '*LsoV2IPv6',
        '*PMARPOffload', '*PMNSOffload', '*WakeOnMagicPacket', '*WakeOnPattern', '*RSS', '*NumRssQueues',
        '*TCPChecksumOffloadIPv4', '*UDPChecksumOffloadIPv4', 'PnPCapabilities'
    )

    $netAdapterMap = @{}
    try {
        $liveNics = @(Get-NetAdapter -Physical -ErrorAction Stop)
        foreach ($ln in $liveNics) {
            if (-not [string]::IsNullOrWhiteSpace($ln.PnPDeviceID)) {
                $netAdapterMap[$ln.PnPDeviceID.ToUpperInvariant()] = $ln
            }
        }
    } catch {}

    $classPath = "SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}"
    $baseKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($classPath, $false)
    if ($null -eq $baseKey) { return @() }
    try {
        foreach ($subName in $baseKey.GetSubKeyNames()) {
            if ($subName -notmatch '^\d{4}$') { continue }
            $sk = $baseKey.OpenSubKey($subName, $false)
            if ($null -eq $sk) { continue }
            try {
                $desc = [string]$sk.GetValue("DriverDesc", "")
                $compId = [string]$sk.GetValue("MatchingDeviceId", "")
                if ([string]::IsNullOrWhiteSpace($desc)) { continue }
                if ($desc -match 'WAN Miniport|Virtual|Hyper-V|TAP-Windows|WireGuard|Tailscale|Loopback|Bluetooth') { continue }
                if ($compId -notmatch '^(?i)(pci\\|usb\\)') { continue }

                # Verify device is currently present via MatchingDeviceId prefix or NetAdapter map
                $matchedLive = $null
                foreach ($kv in $netAdapterMap.GetEnumerator()) {
                    if ($kv.Key.StartsWith($compId.ToUpperInvariant())) {
                        $matchedLive = $kv.Value
                        break
                    }
                }

                $props = [ordered]@{}
                $valNames = $sk.GetValueNames()
                foreach ($tk in $trackedKeys) {
                    if ($valNames -contains $tk) {
                        $props[$tk] = [string]$sk.GetValue($tk)
                    }
                }

                $isWifi = ($desc -match 'Wi-Fi|Wireless|802\.11|WLAN')
                $adapters.Add([ordered]@{
                    classIndex           = $subName
                    driverDesc           = $desc
                    matchingDeviceId     = $compId
                    driverVersion        = [string]$sk.GetValue("DriverVersion", "")
                    adapterName          = if ($null -ne $matchedLive) { [string]$matchedLive.Name } else { "" }
                    linkStatus           = if ($null -ne $matchedLive) { [string]$matchedLive.Status } else { "Unknown" }
                    linkSpeed            = if ($null -ne $matchedLive) { [string]$matchedLive.LinkSpeed } else { "" }
                    pnpInstanceId        = if ($null -ne $matchedLive) { [string]$matchedLive.PnPDeviceID } else { "" }
                    isWireless           = $isWifi
                    currentProperties    = $props
                })
            } finally {
                $sk.Dispose()
            }
        }
    } finally {
        $baseKey.Dispose()
    }
    return $adapters.ToArray()
}

function Scan-VirtualAudioSoftware {
    param([object[]]$Endpoints)
    $hits = New-Object System.Collections.Generic.List[string]
    $patterns = @(
        @{ Label = "SteelSeries Sonar Virtual DSP"; Regex = 'Sonar|SteelSeries GG' },
        @{ Label = "Nahimic Companion APO"; Regex = 'Nahimic' },
        @{ Label = "Voicemeeter Virtual Mixer"; Regex = 'Voicemeeter|VB-Audio' },
        @{ Label = "Logitech G HUB Surround APO"; Regex = 'lghub' },
        @{ Label = "HyperX NGENUITY Spatial APO"; Regex = 'NGENUITY' },
        @{ Label = "Razer Synapse / THX Spatial"; Regex = 'Razer.*THX|THX Spatial|RzSynapse' },
        @{ Label = "Corsair iCUE Audio APO"; Regex = 'iCUE' },
        @{ Label = "NVIDIA Broadcast Noise Removal"; Regex = 'NVIDIA Broadcast|RTX Voice' },
        @{ Label = "Dolby / DTS Spatial Sound"; Regex = 'Dolby Atmos|DTS Sound' }
    )

    foreach ($ep in $Endpoints) {
        foreach ($p in $patterns) {
            if ([string]$ep.FriendlyName -match $p.Regex -and -not $hits.Contains($p.Label)) {
                $hits.Add($p.Label)
            }
        }
    }

    try {
        $procs = @(Get-Process -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName)
        $joinedProcs = $procs -join " "
        foreach ($p in $patterns) {
            if ($joinedProcs -match $p.Regex -and -not $hits.Contains($p.Label)) {
                $hits.Add($p.Label)
            }
        }
    } catch {}

    return $hits.ToArray()
}

function Scan-BackgroundBloatSoftware {
    $hits = New-Object System.Collections.Generic.List[string]
    $patterns = @(
        @{ Label = "ASUS Armoury Crate";                Regex = 'ArmouryCrate|AsusCertService' },
        @{ Label = "Corsair iCUE";                      Regex = 'iCUE' },
        @{ Label = "MSI Center / Dragon Center";        Regex = 'MSI\.CentralServer|DragonCenter' },
        @{ Label = "NZXT CAM";                          Regex = 'NZXT CAM' },
        @{ Label = "Razer Synapse";                     Regex = 'RzSynapse|RazerAppEngine' },
        @{ Label = "Lian Li L-Connect";                 Regex = 'L-Connect' },
        @{ Label = "Overwolf";                          Regex = 'Overwolf' },
        @{ Label = "Medal.tv";                          Regex = 'Medal' },
        @{ Label = "RivaTuner / MSI Afterburner";       Regex = 'RTSS|MSIAfterburner' },
        @{ Label = "Wallpaper Engine";                  Regex = 'wallpaper32|wallpaper64' },
        @{ Label = "NVIDIA GeForce Experience Overlay"; Regex = 'NVIDIA Share|NVIDIA Overlay' },
        @{ Label = "SteelSeries Moments / Outplayed";   Regex = 'SteelSeriesMoments|Outplayed' }
    )

    try {
        $procs = @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.ProcessName })
        foreach ($procName in $procs) {
            if ([string]::IsNullOrWhiteSpace($procName)) { continue }
            foreach ($p in $patterns) {
                if ($procName -match $p.Regex -and -not $hits.Contains($p.Label)) {
                    $hits.Add($p.Label)
                }
            }
        }
    } catch {}

    return $hits.ToArray()
}

function Test-GpuResizableBar {
    param([object]$Nvml, [object[]]$PciDevices)
    if ($null -ne $Nvml -and [bool]$Nvml.Available -and [int]$Nvml.Bar1TotalMiB -ge 512) {
        return [ordered]@{
            verified  = $true
            active    = ([int]$Nvml.Bar1TotalMiB -ge 2048)
            barSizeMiB = [int]$Nvml.Bar1TotalMiB
            source    = "NVML BAR1"
        }
    }
    # Vendor-agnostic PCIe power-of-two BAR aperture fallback (AMD Radeon & Intel Arc)
    try {
        $memRanges = @(Get-CimInstance -ClassName Win32_DeviceMemoryAddress -ErrorAction Stop)
        $maxSpanMiB = 0
        foreach ($mr in $memRanges) {
            if ($null -ne $mr.StartingAddress -and $null -ne $mr.EndingAddress) {
                $spanBytes = ([uint64]$mr.EndingAddress - [uint64]$mr.StartingAddress + [uint64]1)
                $spanMiB = $spanBytes / (1024.0 * 1024.0)
                $isPow2 = ($spanBytes -gt 0) -and (($spanBytes -band ($spanBytes - [uint64]1)) -eq 0)
                if ($isPow2 -and $spanMiB -gt $maxSpanMiB -and $spanMiB -le 65536) {
                    $maxSpanMiB = [int][Math]::Round($spanMiB)
                }
            }
        }
        if ($maxSpanMiB -gt 0) {
            return [ordered]@{
                verified   = $true
                active     = ($maxSpanMiB -ge 2048)
                barSizeMiB = $maxSpanMiB
                source     = "Win32_DeviceMemoryAddress (SystemMMIO)"
            }
        }
    } catch {}

    return [ordered]@{
        verified   = $false
        active     = $false
        barSizeMiB = 0
        source     = "Unavailable"
    }
}

function Resolve-DimmChannelEstimate {
    param([AllowNull()][object[]]$Dimms = @())
    if ($null -eq $Dimms) { return 0 }
    $list = @($Dimms | Where-Object { $null -ne $_ })
    if ($list.Count -eq 0) { return 0 }
    if ($list.Count -eq 1) { return 1 }

    $channels = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $controllers = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($d in $list) {
        $loc = ""
        $bank = ""
        if ($d -is [System.Collections.IDictionary]) {
            foreach ($k in $d.Keys) {
                if ([string]$k -ieq 'deviceLocator') { $loc = [string]$d[$k] }
                elseif ([string]$k -ieq 'bankLabel') { $bank = [string]$d[$k] }
            }
        } else {
            foreach ($p in $d.PSObject.Properties) {
                if ($p.Name -ieq 'deviceLocator' -and $null -ne $p.Value) { $loc = [string]$p.Value }
                elseif ($p.Name -ieq 'bankLabel' -and $null -ne $p.Value) { $bank = [string]$p.Value }
            }
        }

        $combined = ("{0} {1}" -f $loc, $bank).Trim()
        if ([string]::IsNullOrWhiteSpace($combined)) { continue }

        if ($combined -match '(?i)(?:^|[^a-z0-9])(?:DIMM[_ -]?A\d*|CHANNEL[_ -]?A\d*|CH[_ -]?A\d*|A[12])(?:$|[^a-z0-9])') {
            $null = $channels.Add("A")
        }
        if ($combined -match '(?i)(?:^|[^a-z0-9])(?:DIMM[_ -]?B\d*|CHANNEL[_ -]?B\d*|CH[_ -]?B\d*|B[12])(?:$|[^a-z0-9])') {
            $null = $channels.Add("B")
        }
        if ($combined -match '(?i)(?:^|[^a-z0-9])Controller[_ -]?(\d+)(?:$|[^a-z0-9])') {
            $null = $controllers.Add($Matches[1])
        }
    }

    if ($channels.Count -ge 2 -or $controllers.Count -ge 2) { return 2 }
    if ($channels.Count -eq 1) { return 1 }
    return 0
}

function Get-HardslateBcdTimerPosture {
    param([string]$RawBcdText = "")

    $evaluated = $false
    $text = ""
    if (-not [string]::IsNullOrWhiteSpace($RawBcdText)) {
        $evaluated = $true
        $text = $RawBcdText
    } elseif (Test-HardslateLiteAdmin) {
        try {
            $bcdOut = (@(& bcdedit.exe /enum `{current`} 2>&1) -join "`n")
            if ($LASTEXITCODE -eq 0 -and $bcdOut -match '\{current\}') {
                $evaluated = $true
                $text = $bcdOut
            }
        } catch {}
    }

    $usePlatformClock  = $false
    $disableDynTick    = "Default"
    $tscSyncPolicy     = "Default"
    $testSigning       = $false
    $noIntegrityChecks = $false
    $debugEnabled      = $false
    $bcdClean          = $false

    if ($evaluated) {
        $usePlatformClock  = ($text -match '(?im)^\s*useplatformclock\s+Yes\b')
        $testSigning       = ($text -match '(?im)^\s*testsigning\s+Yes\b')
        $noIntegrityChecks = ($text -match '(?im)^\s*nointegritychecks\s+Yes\b')
        $debugEnabled      = ($text -match '(?im)^\s*debug\s+Yes\b')

        if ($text -match '(?im)^\s*disabledynamictick\s+(\S+)') {
            $rawTick = $Matches[1].Trim()
            if ($rawTick -ieq 'Yes') { $disableDynTick = 'Yes' }
            elseif ($rawTick -ieq 'No') { $disableDynTick = 'No' }
            else { $disableDynTick = $rawTick }
        }

        if ($text -match '(?im)^\s*tscsyncpolicy\s+(\S+)') {
            $rawTsc = $Matches[1].Trim()
            if ($rawTsc -ieq 'Enhanced') { $tscSyncPolicy = 'Enhanced' }
            elseif ($rawTsc -ieq 'Legacy') { $tscSyncPolicy = 'Legacy' }
            elseif ($rawTsc -ieq 'Default') { $tscSyncPolicy = 'Default' }
            else { $tscSyncPolicy = $rawTsc }
        }

        $bcdClean = (-not ($usePlatformClock -or $testSigning -or $noIntegrityChecks -or $debugEnabled))
    }

    return [PSCustomObject]@{
        Evaluated          = [bool]$evaluated
        UsePlatformClock   = [bool]$usePlatformClock
        DisableDynamicTick = [string]$disableDynTick
        TscSyncPolicy      = [string]$tscSyncPolicy
        TestSigning        = [bool]$testSigning
        NoIntegrityChecks  = [bool]$noIntegrityChecks
        BcdClean           = [bool]$bcdClean
    }
}

function Export-HardslateLiteIntake {
    [CmdletBinding()]
    param(
        [string]$RigTag = "",
        [string]$OutputPath = "",
        [bool]$IncludeRawHostName = $false,
        [int]$SelectedMouseDpi = 0,
        [int]$SelectedPollingTargetHz = 0,
        [scriptblock]$LogSink = $null
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Initialize-HardslateLiteNative

    if ([string]::IsNullOrWhiteSpace($RigTag)) {
        # Build non-PII short rig hash from board + CPU if not explicitly provided
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try {
            $hb = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes([string]$env:COMPUTERNAME))
            $RigTag = "rig-" + (([System.BitConverter]::ToString($hb) -replace '-', '').Substring(0, 6).ToLowerInvariant())
        } finally {
            $sha.Dispose()
        }
    } else {
        $RigTag = ($RigTag -replace '[^a-zA-Z0-9\-_]', '').ToLowerInvariant()
    }

    if ([string]::IsNullOrWhiteSpace($OutputPath)) {
        $desktopDir = [Environment]::GetFolderPath("Desktop")
        $baseDir = if (-not [string]::IsNullOrWhiteSpace($desktopDir) -and [System.IO.Directory]::Exists($desktopDir)) {
            $desktopDir
        } else {
            [System.IO.Path]::Combine($script:HardslateLiteAppDir, "intakes")
        }
        $OutputPath = [System.IO.Path]::Combine($baseDir, ("intake-{0}.json" -f $RigTag))
    }

    Write-HardslateLiteLog -Level INFO -Message ("Running 100% read-only hardware & topology intake ({0})..." -f $RigTag) -Sink $LogSink

    # 1. Silicon, Microcode, Board & RAM
    $topo = [HardslateLiteNative.SiliconInterop]::QueryTopology()
    $cpuName = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "ProcessorNameString")).Trim()
    $cpuVen  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()
    $ucode   = Get-CpuMicrocodeHex
    $archCls = Resolve-CpuArchitectureClass -Vendor $cpuVen -ModelName $cpuName -Topo $topo

    $boardMfg = ""; $boardProd = ""; $biosVer = ""; $biosDate = ""
    try {
        $bb = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction Stop | Select-Object -First 1
        if ($null -ne $bb) { $boardMfg = [string]$bb.Manufacturer; $boardProd = [string]$bb.Product }
    } catch {
        $boardMfg  = [string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" -Name "BaseBoardManufacturer")
        $boardProd = [string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" -Name "BaseBoardProduct")
    }
    try {
        $bi = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop | Select-Object -First 1
        if ($null -ne $bi) { $biosVer = [string]$bi.SMBIOSBIOSVersion; $biosDate = [string]$bi.ReleaseDate }
    } catch {
        $biosVer  = [string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" -Name "BIOSVersion")
        $biosDate = [string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" -Name "BIOSReleaseDate")
    }

    $dimms = New-Object System.Collections.Generic.List[object]
    $ramSpeed = 0
    $smDimms = @([HardslateLiteNative.SiliconInterop]::QuerySmbiosDimms())
    if ($smDimms.Count -gt 0) {
        foreach ($sd in $smDimms) {
            if ([int]$sd.ConfiguredMTs -gt $ramSpeed) { $ramSpeed = [int]$sd.ConfiguredMTs }
            $dimms.Add([ordered]@{
                deviceLocator = $sd.DeviceLocator
                bankLabel     = $sd.BankLabel
                capacityGiB   = $sd.CapacityGiB
                configuredMTs = $sd.ConfiguredMTs
                jedecMTs      = $sd.JedecMTs
                manufacturer  = $sd.Manufacturer
                partNumber    = $sd.PartNumber
            })
        }
    } else {
        try {
            $mems = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
            foreach ($m in $mems) {
                $spd = if ($null -ne $m.ConfiguredClockSpeed -and [int]$m.ConfiguredClockSpeed -gt 0) { [int]$m.ConfiguredClockSpeed } else { [int]$m.Speed }
                if ($spd -gt $ramSpeed) { $ramSpeed = $spd }
                $dimms.Add([ordered]@{
                    deviceLocator = [string]$m.DeviceLocator
                    bankLabel     = [string]$m.BankLabel
                    capacityGiB   = [Math]::Round(([double]$m.Capacity / 1GB), 1)
                    configuredMTs = $spd
                    jedecMTs      = [int]$m.Speed
                    manufacturer  = ([string]$m.Manufacturer).Trim()
                    partNumber    = ([string]$m.PartNumber).Trim()
                })
            }
        } catch {}
    }

    # Deterministic session-scoped anonymizer for 3rd-segment PCIe MAC EUI-64s & USB hardware serials
    $instTokenMap = @{}
    $redactInstanceId = {
        param([string]$RawId)
        if ([string]::IsNullOrWhiteSpace($RawId)) { return "" }
        $parts = $RawId -split '\\'
        if ($parts.Count -lt 3) { return $RawId }
        $key = $RawId.ToUpperInvariant()
        if (-not $instTokenMap.ContainsKey($key)) {
            $instTokenMap[$key] = ("NODE_{0:D2}" -f ($instTokenMap.Count + 1))
        }
        return ("{0}\{1}\{2}" -f $parts[0], $parts[1], $instTokenMap[$key])
    }

    # 2. PCIe Topology, GPU Vendor Branch & ReBAR
    $pciNodes = @([HardslateLiteNative.UsbPciInterop]::ScanPresentPciDevices())
    $nvml = [HardslateLiteNative.NvidiaInterop]::QueryNvml()
    $drsErr = ""
    $drsValues = [ordered]@{}
    if ($nvml.Available) {
        $sids = [uint32[]]@(0x1057EB71, 0x00A879CF, 0x00CE2691, 0x101E61A9, 0x00198FFF)
        $rawDrs = [HardslateLiteNative.NvidiaInterop]::QueryCs2DrsSettings($sids, [ref]$drsErr)
        foreach ($kv in $rawDrs.GetEnumerator()) {
            $drsValues[("0x{0:X8}" -f $kv.Key)] = ("0x{0:X8}" -f $kv.Value)
        }
    }

    $gpuPci = @($pciNodes | Where-Object { $_.DeviceClass -eq 'Display' })
    $primaryGpuPci = $gpuPci | Where-Object { $_.InstanceId -match 'VEN_10DE|VEN_1002' -and $_.FriendlyName -notmatch 'Radeon\(TM\) Graphics$' } | Select-Object -First 1
    if ($null -eq $primaryGpuPci) { $primaryGpuPci = $gpuPci | Select-Object -First 1 }
    $gpuVendor = if ($nvml.Available -or ($null -ne $primaryGpuPci -and $primaryGpuPci.InstanceId -match 'VEN_10DE')) { "NVIDIA" }
                 elseif ($null -ne $primaryGpuPci -and $primaryGpuPci.InstanceId -match 'VEN_1002') { "AMD" }
                 elseif ($null -ne $primaryGpuPci -and $primaryGpuPci.InstanceId -match 'VEN_8086') { "Intel" }
                 else { "Unknown" }
    $rebar = Test-GpuResizableBar -Nvml $nvml -PciDevices $pciNodes

    $pciFormatted = New-Object System.Collections.Generic.List[object]
    foreach ($pn in $pciNodes) {
        $pciFormatted.Add([ordered]@{
            instanceId          = (& $redactInstanceId $pn.InstanceId)
            friendlyName        = $pn.FriendlyName
            deviceClass         = $pn.DeviceClass
            service             = $pn.Service
            currentLinkWidth    = $pn.CurrentLinkWidth
            maxLinkWidth        = $pn.MaxLinkWidth
            currentLinkSpeedGen = $pn.CurrentLinkSpeedGen
            maxLinkSpeedGen     = $pn.MaxLinkSpeedGen
            hwMsiSupported      = $pn.HwMsiSupported
            msiEnabledReg       = $pn.MsiEnabledReg
            irqPolicyReg        = $pn.IrqPolicyReg
            irqMaskReg          = $pn.IrqMaskReg
            irqMaskHex          = $pn.IrqMaskHex
        })
    }

    # 3. Full CfgMgr32 USB Hop & Sibling Graph
    $usbNodes = @([HardslateLiteNative.UsbPciInterop]::ScanPresentUsbTree())
    $usbFormatted = New-Object System.Collections.Generic.List[object]
    foreach ($u in $usbNodes) {
        $sameHubSiblings = @($usbNodes | Where-Object {
            $_.InstanceId -ne $u.InstanceId -and
            -not [string]::IsNullOrWhiteSpace($u.ImmediateParentId) -and
            $_.ImmediateParentId -eq $u.ImmediateParentId -and
            -not $_.IsHub
        } | ForEach-Object { "{0} ({1})" -f $_.DisplayName, $_.LocationInfo })

        $roles = New-Object System.Collections.Generic.List[string]
        if ($u.IsMouse) { $roles.Add("Mouse") }
        if ($u.IsKeyboard) { $roles.Add("Keyboard") }
        if ($u.IsAudio) { $roles.Add("Audio") }
        if ($u.IsWirelessReceiver) { $roles.Add("WirelessReceiver") }
        if ($u.IsHub) { $roles.Add("Hub") }
        if ($roles.Count -eq 0) { $roles.Add("Peripheral") }

        $redactedChain = @($u.ParentChain | ForEach-Object { & $redactInstanceId $_ })

        $usbFormatted.Add([ordered]@{
            displayName         = $u.DisplayName
            friendlyName        = $u.FriendlyName
            busReportedName     = $u.BusReportedName
            instanceId          = (& $redactInstanceId $u.InstanceId)
            roles               = $roles.ToArray()
            hopDepth            = $u.HopDepth
            isDirectRootPort    = $u.IsDirectRootPort
            locationInfo        = $u.LocationInfo
            portNumber          = $u.PortNumber
            immediateParentId   = (& $redactInstanceId $u.ImmediateParentId)
            immediateParent     = $u.ImmediateParentName
            rootControllerId    = (& $redactInstanceId $u.RootControllerId)
            rootControllerName  = $u.RootControllerName
            hasThirdPartyBridge = $u.HasThirdPartyBridge
            bridgeWarning       = $u.BridgeWarning
            coResidentSiblings  = $sameHubSiblings
            parentChain         = $redactedChain
        })
    }

    # 4. Display EDIDs & Refresh Rates (Sanitize raw Windows DevicePath UIDs)
    $rawDisplays = @([HardslateLiteNative.DisplayInterop]::GetDisplays($false))
    $displays = New-Object System.Collections.Generic.List[object]
    foreach ($d in $rawDisplays) {
        $displays.Add([ordered]@{
            friendlyName    = $d.FriendlyName
            gdiName         = $d.GdiName
            isActive        = $d.IsActive
            isAvailable     = $d.IsAvailable
            width           = $d.Width
            height          = $d.Height
            activeRefreshHz = $d.ActiveRefreshHz
            maxSupportedHz  = $d.MaxSupportedHz
        })
    }

    # 5. CoreAudio Endpoints & Virtual DSP Detection (Sanitize raw Endpoint GUIDs)
    $rawAudioEps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $virtualApos = @(Scan-VirtualAudioSoftware -Endpoints $rawAudioEps)
    $audioEps = New-Object System.Collections.Generic.List[object]
    $epIdx = 0
    foreach ($ae in $rawAudioEps) {
        $epIdx++
        $audioEps.Add([ordered]@{
            slotId                  = ("{0}_{1:D2}" -f $ae.Flow.ToUpperInvariant(), $epIdx)
            flow                    = $ae.Flow
            friendlyName            = $ae.FriendlyName
            sampleRateHz            = $ae.SampleRateHz
            channels                = $ae.Channels
            bitsPerSample           = $ae.BitsPerSample
            containerBits           = $ae.ContainerBits
            disableSysFx            = $ae.DisableSysFx
            isDefaultMultimedia     = $ae.IsDefaultMultimedia
            isDefaultCommunications = $ae.IsDefaultCommunications
        })
    }

    # 6. Physical NICs & Registry Keys (Sanitize MAC-derived pnpInstanceId)
    $rawNics = @(Scan-NicClassRegistry)
    $nics = New-Object System.Collections.Generic.List[object]
    foreach ($rn in $rawNics) {
        $nics.Add([ordered]@{
            classIndex        = $rn.classIndex
            driverDesc        = $rn.driverDesc
            matchingDeviceId  = $rn.matchingDeviceId
            driverVersion     = $rn.driverVersion
            adapterName       = $rn.adapterName
            linkStatus        = $rn.linkStatus
            linkSpeed         = $rn.linkSpeed
            pnpInstanceId     = (& $redactInstanceId $rn.pnpInstanceId)
            isWireless        = $rn.isWireless
            currentProperties = $rn.currentProperties
        })
    }

    # 7. OS / Power / Security / Dual-CCD X3D Guard Posture
    $isAdmin = Test-HardslateLiteAdmin
    $activePlanGuid = [HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()
    $activePlanName = [HardslateLiteNative.PowerInterop]::GetSchemeFriendlyName($activePlanGuid)
    $procSubGuid    = "54533251-82be-4824-96c1-47b60b740d00"
    $idleMaxSet     = "9943e905-9a30-4ec1-9b99-44dd3b76f7a2"
    $idleDisSet     = "5d76a2ca-e8c0-402f-a133-2158492d58ad"
    $idleStateMax   = [HardslateLiteNative.PowerInterop]::ReadAcDword($activePlanGuid, $procSubGuid, $idleMaxSet)
    $idleDisable    = [HardslateLiteNative.PowerInterop]::ReadAcDword($activePlanGuid, $procSubGuid, $idleDisSet)

    $secBoot = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State" -Name "UEFISecureBootEnabled"
    $tpmVer  = [HardslateLiteNative.SiliconInterop]::QueryTpmVersionTbs()
    $dmaPol  = [HardslateLiteNative.SiliconInterop]::QueryKernelDmaGuard()
    $ciOpts  = [HardslateLiteNative.SiliconInterop]::QueryCodeIntegrityOptions()
    $hvciOn  = ($ciOpts -ge 0 -and (($ciOpts -band 0x0400) -ne 0 -or ($ciOpts -band 0x0800) -ne 0))
    $testSig = ($ciOpts -ge 0 -and (($ciOpts -band 0x0002) -ne 0))

    $vcacheSvcState = "NotPresent"
    try {
        $svc = Get-Service -Name "amd3dvcacheSvc" -ErrorAction SilentlyContinue
        if ($null -ne $svc) { $vcacheSvcState = [string]$svc.Status }
    } catch {}

    $amdPpmSvcState = "NotPresent"
    try {
        $ppmSvc = Get-Service -Name "amdppm" -ErrorAction SilentlyContinue
        if ($null -ne $ppmSvc) {
            $amdPpmSvcState = if ($ppmSvc.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Running) { "Running" } else { "Stopped" }
        } else {
            $ppmDrv = Get-CimInstance -ClassName Win32_SystemDriver -Filter "Name='amdppm'" -ErrorAction Stop | Select-Object -First 1
            if ($null -ne $ppmDrv) {
                $amdPpmSvcState = if ([string]$ppmDrv.State -eq "Running") { "Running" } else { "Stopped" }
            }
        }
    } catch {
        try {
            $ppmSc = New-Object System.ServiceProcess.ServiceController("amdppm")
            try {
                $amdPpmSvcState = if ($ppmSc.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Running) { "Running" } else { "Stopped" }
            } finally {
                $ppmSc.Dispose()
            }
        } catch {}
    }

    $rawOverlayGuid = [string](Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes" -Name "ActiveOverlayAcPowerScheme")
    $powerOverlayGuid = if (-not [string]::IsNullOrWhiteSpace($rawOverlayGuid)) { $rawOverlayGuid.Trim() } else { "Default" }
    $backgroundBloat = @(Scan-BackgroundBloatSoftware)

    $bcdPosture = Get-HardslateBcdTimerPosture
    $bcdClean = if ($bcdPosture.Evaluated) { [bool]$bcdPosture.BcdClean } else { $null }

    # 8. Multi-Drive Steam & CS2 Intake
    $steamInfo = Resolve-SteamAndCs2Discovery
    $videoMap  = Parse-Cs2VideoSettings -VideoTxtPath $steamInfo.VideoTxtPath
    $vdfState  = Parse-SteamCs2LaunchAndOverlay -LocalConfigVdfPath $steamInfo.LocalConfigVdf
    $cvarMap   = Parse-ExistingCs2Cvars -CandidateFiles @($steamInfo.UserConvarsVcfgPath, $steamInfo.AutoexecPath, $steamInfo.PrefsPath)

    $sw.Stop()

    $payload = [ordered]@{
        schemaVersion = "1.0.0"
        generatedUtc  = (Get-Date).ToUniversalTime().ToString("o")
        scanElapsedMs = [int]$sw.ElapsedMilliseconds
        rigTag        = $RigTag
        hostLabel     = if ($IncludeRawHostName) { [string]$env:COMPUTERNAME } else { $RigTag }
        evaluatedAsAdmin = $isAdmin
        silicon = [ordered]@{
            vendor            = $cpuVen
            model             = $cpuName
            architectureClass = $archCls
            microcodeHex      = $ucode
            motherboard       = ("{0} {1}" -f $boardMfg, $boardProd).Trim()
            biosVersion       = $biosVer
            biosReleaseDate   = $biosDate
            physicalCores     = $topo.PhysicalCores
            logicalProcessors = $topo.LogicalProcessors
            smtActive         = $topo.SmtActive
            isHybrid          = $topo.IsHybrid
            pCoreCount        = $topo.PCoreCount
            eCoreCount        = $topo.ECoreCount
            pCoreMaskHex      = ("0x{0:X}" -f $topo.PCoreMask)
            eCoreMaskHex      = ("0x{0:X}" -f $topo.ECoreMask)
            l3GroupCount      = $topo.L3GroupCount
            maxL3GroupMiB     = $topo.MaxL3GroupMiB
            minL3GroupMiB     = $topo.MinL3GroupMiB
            amd3dVcacheSvc    = $vcacheSvcState
            amdPpmSvc         = $amdPpmSvcState
            cores             = $topo.Cores
            l3Groups          = $topo.L3Groups
        }
        memory = [ordered]@{
            installedGiB         = $topo.InstalledRamGiB
            populatedDimms       = $dimms.Count
            configuredMTs        = $ramSpeed
            channelCountEstimate = (Resolve-DimmChannelEstimate -Dimms $dimms.ToArray())
            dimms                = $dimms.ToArray()
        }
        gpu = [ordered]@{
            vendor            = $gpuVendor
            primaryDeviceName = if ($nvml.Available -and -not [string]::IsNullOrWhiteSpace($nvml.Name)) { $nvml.Name } elseif ($null -ne $primaryGpuPci) { $primaryGpuPci.FriendlyName } else { "Unknown" }
            primaryInstanceId = if ($null -ne $primaryGpuPci) { (& $redactInstanceId $primaryGpuPci.InstanceId) } else { "" }
            driverVersion     = if ($nvml.Available) { $nvml.DriverVersion } else { "" }
            pcieCurrentWidth  = if ($nvml.Available -and $nvml.PcieLinkWidth -gt 0) { $nvml.PcieLinkWidth } elseif ($null -ne $primaryGpuPci) { $primaryGpuPci.CurrentLinkWidth } else { -1 }
            pcieMaxWidth      = if ($null -ne $primaryGpuPci) { $primaryGpuPci.MaxLinkWidth } else { -1 }
            pcieCurrentGen    = if ($null -ne $primaryGpuPci) { $primaryGpuPci.CurrentLinkSpeedGen } else { -1 }
            pcieMaxGen        = if ($null -ne $primaryGpuPci) { $primaryGpuPci.MaxLinkSpeedGen } else { -1 }
            resizableBar      = $rebar
            nvapiCs2Drs       = $drsValues
            nvapiNote         = $drsErr
        }
        pcieBus = $pciFormatted.ToArray()
        usbTopology = [ordered]@{
            xhciControllers = @($pciFormatted | Where-Object { $_.deviceClass -eq 'USB' })
            devices         = $usbFormatted.ToArray()
        }
        displays = $displays.ToArray()
        audio = [ordered]@{
            endpoints          = $audioEps.ToArray()
            virtualDspDetected = $virtualApos
        }
        network = [ordered]@{
            adapters = $nics.ToArray()
        }
        osPosture = [ordered]@{
            osBuild            = [string](Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -Name "CurrentBuild")
            displayVersion     = [string](Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -Name "DisplayVersion")
            activePowerGuid    = $activePlanGuid
            activePowerName    = $activePlanName
            powerOverlayGuid   = $powerOverlayGuid
            idleStateMax       = $idleStateMax
            idleDisable        = $idleDisable
            hagsMode           = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" -Name "HwSchMode"
            mpoOverlayTestMode = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" -Name "OverlayTestMode"
            dxGlobalSettings   = [string](Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences" -Name "DirectXUserGlobalSettings")
            autoGameMode       = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "AutoGameModeEnabled"
            gameBarNexus       = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "UseNexusForGameBarEnabled"
            appCaptureEnabled  = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" -Name "AppCaptureEnabled"
            gameDvrEnabled     = Get-HardslateRegValue -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled"
            dynamicLighting    = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Lighting" -Name "AmbientLightingEnabled"
            mouseSpeed         = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed")
            mouseThresh1       = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1")
            mouseThresh2       = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2")
            networkThrottling  = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "NetworkThrottlingIndex"
            sysResponsiveness  = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "SystemResponsiveness"
            mmcssGamesPriority = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "Priority"
            mmcssGamesCategory = [string](Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "Scheduling Category")
            globalTimerReq     = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "GlobalTimerResolutionRequests"
            serializeTimers    = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "SerializeTimerExpiration"
            backgroundBloatDetected = $backgroundBloat
        }
        faceitSecurity = [ordered]@{
            secureBootEnabled  = ($secBoot -eq 1)
            tpmVersionTbs      = $tpmVer
            kernelDmaGuard     = $dmaPol
            hvciActive         = $hvciOn
            testSigningActive  = $testSig
            bcdClean           = $bcdClean
        }
        cs2 = [ordered]@{
            steamFound         = (-not [string]::IsNullOrWhiteSpace($steamInfo.SteamRoot))
            libraryCount       = $steamInfo.Libraries.Count
            cs2Installed       = (-not [string]::IsNullOrWhiteSpace($steamInfo.Cs2InstallDir))
            cs2DriveRoot       = if (-not [string]::IsNullOrWhiteSpace($steamInfo.Cs2InstallDir)) { [System.IO.Path]::GetPathRoot($steamInfo.Cs2InstallDir) } else { "" }
            activeUserResolved = (-not [string]::IsNullOrWhiteSpace($steamInfo.ActiveAccountId))
            launchAndOverlay   = $vdfState
            videoSettings      = $videoMap
            existingCvars      = $cvarMap
        }
        mouseBench = $(
            $benchRep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $benchRep -and [bool]$benchRep.Success) {
                [ordered]@{
                    captured            = $true
                    selectedDpi         = [int]$benchRep.MouseDpi
                    targetHz            = [int]$benchRep.TargetHz
                    measuredSaturatedHz = [double]$benchRep.SaturatedHz
                    peakBurstHz         = [double]$benchRep.PeakBurstHz
                    measuredTier        = [string]$benchRep.TierLabel
                    trueCadenceUs       = [double]$benchRep.TrueCadenceUs
                    jitterStdDevUs      = [double]$benchRep.JitterStdDevUs
                    peakHandSpeedIps    = [double]$benchRep.PeakHandSpeedIps
                    requiredIps         = [double]$benchRep.RequiredIps
                    sampleCount         = [int]$benchRep.SampleCount
                    verdict             = [string]$benchRep.Verdict
                    summary             = [string]$benchRep.Summary
                }
            } else {
                $effDpi = if ($SelectedMouseDpi -gt 0) { $SelectedMouseDpi } elseif ($null -ne $benchRep -and [int]$benchRep.MouseDpi -gt 0) { [int]$benchRep.MouseDpi } else { 0 }
                $effTargetHz = if ($SelectedPollingTargetHz -gt 0) { $SelectedPollingTargetHz } elseif ($null -ne $benchRep -and [int]$benchRep.TargetHz -gt 0) { [int]$benchRep.TargetHz } else { 0 }
                [ordered]@{
                    captured            = $false
                    selectedDpi         = $effDpi
                    targetHz            = $effTargetHz
                    measuredSaturatedHz = 0
                    peakBurstHz         = 0
                    measuredTier        = "UNMEASURED"
                    trueCadenceUs       = 0
                    jitterStdDevUs      = 0
                    peakHandSpeedIps    = 0
                    requiredIps         = 0
                    sampleCount         = 0
                    verdict             = if ($null -ne $benchRep -and -not [string]::IsNullOrWhiteSpace([string]$benchRep.Verdict)) { [string]$benchRep.Verdict } else { "UNMEASURED" }
                    summary             = if ($null -ne $benchRep -and -not [string]::IsNullOrWhiteSpace([string]$benchRep.Summary)) { [string]$benchRep.Summary } else { "POLL BENCH (3.0s) was not completed before export." }
                }
            }
        )
    }

    $json = $payload | ConvertTo-Json -Depth 10
    Write-HardslateUtf8File -Path $OutputPath -Content $json
    Write-HardslateLiteLog -Level OK -Message ("Intake exported in {0} ms -> {1}" -f $sw.ElapsedMilliseconds, $OutputPath) -Sink $LogSink

    return [PSCustomObject]@{
        OutputPath = $OutputPath
        RigTag     = $RigTag
        ElapsedMs  = [int]$sw.ElapsedMilliseconds
        Payload    = $payload
    }
}


# ============================================================================
# HARDSLATE // MODULE 03: 8-BRANCH SCHEMA AUDITOR, ENFORCER & CS2 TUNER
# Supports IntelHybrid / AmdStandard / AmdSingleCcdX3d / AmdDualCcdX3d +
# NVIDIA / AMD Radeon + Dynamic USB/PCIe/NIC/Display/CoreAudio + Rollback
# ============================================================================

$script:BalancedPowerGuid      = "381b4222-f694-41f0-9685-ff5bb260df2e"
$script:DefaultMatchPowerGuid  = "c4b00002-c520-4360-9360-c4b000000002"

function ConvertFrom-HexUInt64 {
    param([string]$Hex)
    if ([string]::IsNullOrWhiteSpace($Hex)) { return [uint64]0 }
    $clean = $Hex.Trim()
    if ($clean.StartsWith("0x", [System.StringComparison]::OrdinalIgnoreCase)) {
        $clean = $clean.Substring(2)
    }
    $val = [uint64]0
    if ([uint64]::TryParse($clean, [System.Globalization.NumberStyles]::HexNumber, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$val)) {
        return $val
    }
    return [uint64]0
}

function Test-IsIntelRaptorLakeCpu {
    param(
        [string]$Vendor = "",
        [string]$ModelName = ""
    )
    if (-not [string]::IsNullOrWhiteSpace($Vendor)) {
        if ($Vendor -notmatch '(?i)Intel') { return $false }
    } elseif ($ModelName -notmatch '(?i)Intel') {
        return $false
    }
    if ([string]::IsNullOrWhiteSpace($ModelName)) { return $false }
    # Explicitly exclude 12th Gen Alder Lake and Intel Core Ultra families
    if ($ModelName -match '(?i)(\b12th\s+Gen\b|\bi[3579]-12\d{3}[A-Z0-9]*\b|\b12\d{3}[A-Z]{0,3}\b|\bCore(\(TM\))?\s+Ultra\b)') {
        return $false
    }
    return ($ModelName -match '(?i)(\bi[3579]-1[34]\d{3}[A-Z0-9]*\b|\b1[34]th\s+Gen\b)')
}

function Get-RunningBloatwareDaemons {
    param([string[]]$ProcessNames = $null)
    if ($null -eq $ProcessNames -and ($null -ne (Get-Command -Name "Scan-BackgroundBloatSoftware" -ErrorAction SilentlyContinue))) {
        return @(Scan-BackgroundBloatSoftware)
    }
    $hits = New-Object System.Collections.Generic.List[string]
    $patterns = @(
        @{ Label = "ASUS Armoury Crate";                Regex = 'ArmouryCrate|AsusCertService' },
        @{ Label = "Corsair iCUE";                      Regex = 'iCUE' },
        @{ Label = "MSI Center / Dragon Center";        Regex = 'MSI\.CentralServer|DragonCenter' },
        @{ Label = "NZXT CAM";                          Regex = 'NZXT CAM' },
        @{ Label = "Razer Synapse";                     Regex = 'RzSynapse|RazerAppEngine' },
        @{ Label = "Lian Li L-Connect";                 Regex = 'L-Connect' },
        @{ Label = "Overwolf";                          Regex = 'Overwolf' },
        @{ Label = "Medal.tv";                          Regex = 'Medal' },
        @{ Label = "RivaTuner / MSI Afterburner";       Regex = 'RTSS|MSIAfterburner' },
        @{ Label = "Wallpaper Engine";                  Regex = 'wallpaper32|wallpaper64' },
        @{ Label = "NVIDIA GeForce Experience Overlay"; Regex = 'NVIDIA Share|NVIDIA Overlay' }
    )
    try {
        $procs = if ($null -ne $ProcessNames) {
            @($ProcessNames)
        } else {
            @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.ProcessName })
        }
        foreach ($procName in $procs) {
            if ([string]::IsNullOrWhiteSpace($procName)) { continue }
            foreach ($p in $patterns) {
                if ($procName -match $p.Regex -and -not $hits.Contains($p.Label)) {
                    $hits.Add($p.Label)
                }
            }
        }
    } catch {}
    return $hits.ToArray()
}

function Format-CompactCpuLabel {
    param([string]$RawCpuName, [string]$MicrocodeHex)
    $clean = ($RawCpuName -replace '\(R\)|\(TM\)', '')
    $clean = ($clean -replace '^\d+th Gen\s+', '')
    $clean = ($clean -replace '\s+\d+-Core Processor$', '')
    $clean = ($clean -replace '\s+', ' ').Trim()
    if ([string]::IsNullOrWhiteSpace($clean)) { $clean = "Processor" }
    if (-not [string]::IsNullOrWhiteSpace($MicrocodeHex) -and $MicrocodeHex -ne 'Unknown') {
        return ("{0}  |  {1}" -f $clean, $MicrocodeHex)
    }
    return $clean
}

function Get-SafeProp {
    param($Obj, [string]$Name, $Default = $null)
    if ($null -eq $Obj) { return $Default }
    if ($Obj -is [System.Collections.IDictionary]) {
        if ($Obj.Contains($Name)) { return $Obj[$Name] }
        return $Default
    }
    $p = $Obj.PSObject.Properties[$Name]
    if ($null -ne $p -and $null -ne $p.Value) { return $p.Value }
    return $Default
}

function Compute-DefaultSafeIrqMasks {
    param([object]$Topo, [string]$ArchClass)
    # Never touch CPU 0; keep SMT sibling clear; on Dual-CCD X3D isolate onto non-V-Cache frequency CCD
    $cores = @(Get-SafeProp $Topo 'Cores' @())
    if ($cores.Count -lt 2) {
        return @{ XhciHex = "0x0"; GpuHex = "0x0"; VoipHex = "0x0"; Note = "<2 physical cores; skip IRQ pin" }
    }

    $resolveNodeMask = {
        param($Node)
        $hexStr = [string](Get-SafeProp $Node 'MaskHex' '')
        if (-not [string]::IsNullOrWhiteSpace($hexStr)) {
            return (ConvertFrom-HexUInt64 -Hex $hexStr)
        }
        $rawLm = Get-SafeProp $Node 'LogicalMask' $null
        if ($null -ne $rawLm) { return [uint64]$rawLm }
        return [uint64]0
    }

    $resolveFirstCpu = {
        param($CoreNode)
        $lcpus = @(Get-SafeProp $CoreNode 'LogicalCpus' @())
        if ($lcpus.Count -gt 0) { return [int]$lcpus[0] }
        $cm = & $resolveNodeMask $CoreNode
        for ($b = 0; $b -lt 64; $b++) {
            if (($cm -band ([uint64]1 -shl $b)) -ne 0) { return $b }
        }
        return 1
    }

    $l3Groups = @(Get-SafeProp $Topo 'L3Groups' @())
    if ($ArchClass -eq 'AmdDualCcdX3d' -and $l3Groups.Count -ge 2) {
        $freqL3 = $l3Groups |
            Sort-Object @{ Expression = { [int]$_.SizeMiB }; Ascending = $true }, `
                        @{ Expression = { if (((& $resolveNodeMask $_) -band [uint64]1) -eq 0) { 0 } else { 1 } }; Ascending = $true }, `
                        @{ Expression = { [int](Get-SafeProp $_ 'GroupIndex' 0) }; Descending = $true } |
            Select-Object -First 1
        $freqMask = & $resolveNodeMask $freqL3
        if ($freqMask -gt 0) {
            $ccdCores = @($cores | Where-Object {
                $cm = & $resolveNodeMask $_
                $lc = @(Get-SafeProp $_ 'LogicalCpus' @())
                (($cm -band $freqMask) -ne 0) -and (($cm -band [uint64]1) -eq 0) -and ($lc -notcontains 0)
            })
            if ($ccdCores.Count -ge 2) {
                $xhciCpu  = & $resolveFirstCpu $ccdCores[0]
                $gpuCpu   = & $resolveFirstCpu $ccdCores[1]
                $xhciMask = ([uint64]1 -shl $xhciCpu)
                $gpuMask  = ([uint64]1 -shl $gpuCpu)
                $voipMask = [uint64]0
                if ($ccdCores.Count -ge 3) {
                    for ($i = 2; $i -lt $ccdCores.Count; $i++) {
                        $voipMask = $voipMask -bor (& $resolveNodeMask $ccdCores[$i])
                    }
                } else {
                    $voipMask = (& $resolveNodeMask $ccdCores[1])
                }
                return @{
                    XhciHex = ("0x{0:X}" -f $xhciMask)
                    GpuHex  = ("0x{0:X}" -f $gpuMask)
                    VoipHex = if ($voipMask -gt 0) { ("0x{0:X}" -f $voipMask) } else { "" }
                    Note    = ("Dual-CCD frequency-die split ({0}MiB L3): xHCI->CPU {1}, GPU->CPU {2}" -f $freqL3.SizeMiB, $xhciCpu, $gpuCpu)
                }
            }
        }
    }

    # Filter P-cores (highest EfficiencyClass) or all physical cores
    $maxEff = ($cores | Measure-Object -Property EfficiencyClass -Maximum).Maximum
    $pCores = @($cores | Where-Object { $_.EfficiencyClass -eq $maxEff })
    if ($pCores.Count -lt 2) { $pCores = $cores }

    $xhciCpu = & $resolveFirstCpu $pCores[1]
    $gpuCoreIdx = if ($pCores.Count -ge 4) { 2 } else { $pCores.Count - 1 }
    $gpuCpu  = & $resolveFirstCpu $pCores[$gpuCoreIdx]

    $xhciMask = ([uint64]1 -shl $xhciCpu)
    $gpuMask  = ([uint64]1 -shl $gpuCpu)

    $voipMask = [uint64]0
    $eCoreMask = [uint64](Get-SafeProp $Topo 'ECoreMask' 0)
    $logProcs  = [int](Get-SafeProp $Topo 'LogicalProcessors' 0)
    if ($ArchClass -eq 'IntelHybrid' -and $eCoreMask -gt 0) {
        $voipMask = $eCoreMask
    } elseif ($logProcs -ge 12) {
        # Trailing 2 physical cores
        for ($c = [Math]::Max(2, $cores.Count - 2); $c -lt $cores.Count; $c++) {
            $voipMask = $voipMask -bor (& $resolveNodeMask $cores[$c])
        }
    }

    return @{
        XhciHex = ("0x{0:X}" -f $xhciMask)
        GpuHex  = ("0x{0:X}" -f $gpuMask)
        VoipHex = if ($voipMask -gt 0) { ("0x{0:X}" -f $voipMask) } else { "" }
        Note    = ("Auto core-safe split: xHCI->CPU {0}, GPU->CPU {1}" -f $xhciCpu, $gpuCpu)
    }
}

function Build-AutoBaselineProfileFromLiveHost {
    Initialize-HardslateLiteNative
    $topo = [HardslateLiteNative.SiliconInterop]::QueryTopology()
    $cpuName = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "ProcessorNameString")).Trim()
    $cpuVen  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()
    $archCls = Resolve-CpuArchitectureClass -Vendor $cpuVen -ModelName $cpuName -Topo $topo
    $irqs    = Compute-DefaultSafeIrqMasks -Topo $topo -ArchClass $archCls

    $pciNodes = @([HardslateLiteNative.UsbPciInterop]::ScanPresentPciDevices())
    $nvml = [HardslateLiteNative.NvidiaInterop]::QueryNvml()
    $gpuPci = $pciNodes | Where-Object { $_.DeviceClass -eq 'Display' -and $_.InstanceId -match 'VEN_10DE|VEN_1002' -and $_.FriendlyName -notmatch 'Radeon\(TM\) Graphics$' } | Select-Object -First 1
    if ($null -eq $gpuPci) { $gpuPci = $pciNodes | Where-Object { $_.DeviceClass -eq 'Display' } | Select-Object -First 1 }
    $gpuVendor = if ($nvml.Available -or ($null -ne $gpuPci -and $gpuPci.InstanceId -match 'VEN_10DE')) { "NVIDIA" }
                 elseif ($null -ne $gpuPci -and $gpuPci.InstanceId -match 'VEN_1002') { "AMD" }
                 else { "Generic" }

    $xhciPci = $pciNodes | Where-Object { $_.DeviceClass -eq 'USB' -and $_.InstanceId -notmatch 'VEN_1B21' } | Select-Object -First 1
    if ($null -eq $xhciPci) { $xhciPci = $pciNodes | Where-Object { $_.DeviceClass -eq 'USB' } | Select-Object -First 1 }

    $displays = @([HardslateLiteNative.DisplayInterop]::GetDisplays($true))
    $bestDisp = $displays | Sort-Object MaxSupportedHz, ActiveRefreshHz -Descending | Select-Object -First 1
    $targetHz = if ($null -ne $bestDisp) {
        [int][Math]::Max([Math]::Round($bestDisp.ActiveRefreshHz), $bestDisp.MaxSupportedHz)
    } else { 144 }
    if ($targetHz -lt 60) { $targetHz = 144 }

    $audioEps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $defRender  = $audioEps | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultMultimedia } | Select-Object -First 1
    $defCapture = $audioEps | Where-Object { $_.Flow -eq 'Capture' -and ($_.IsDefaultCommunications -or $_.IsDefaultMultimedia) } | Select-Object -First 1

    $nics = @(Scan-NicClassRegistry)
    $ethNic = $nics | Where-Object { -not $_.isWireless -and $_.linkStatus -eq 'Up' } | Select-Object -First 1
    if ($null -eq $ethNic) { $ethNic = $nics | Where-Object { -not $_.isWireless } | Select-Object -First 1 }
    $desiredNic = [ordered]@{}
    if ($null -ne $ethNic -and $null -ne $ethNic.currentProperties) {
        foreach ($zeroCand in @('*EEE', 'EEELinkAdvertisement', 'AdvancedEEE', 'GreenEthernet', 'PowerSavingMode', 'ULPMode', '*FlowControl', '*PMARPOffload', '*PMNSOffload', '*WakeOnMagicPacket', '*WakeOnPattern')) {
            if ($ethNic.currentProperties.Contains($zeroCand)) {
                $desiredNic[$zeroCand] = "0"
            }
        }
    }

    $minUcode = if (Test-IsIntelRaptorLakeCpu -Vendor $cpuVen -ModelName $cpuName) { "0x12F" } else { "" }
    $useDedicatedMatchPlan = ($archCls -notin @('AmdSingleCcdX3d', 'AmdDualCcdX3d'))

    return [PSCustomObject]@{
        schemaVersion = "1.0.0"
        profileId     = "auto-live-scan"
        codename      = "LIVE HOST AUTO-SCAN (NO CUSTOM PROFILE LOADED)"
        isAutoScan    = $true
        cpu = [PSCustomObject]@{
            architectureClass      = $archCls
            expectedModelSubstring = $cpuName
            minMicrocodeHex        = $minUcode
            useMatchPowerPlan      = $useDedicatedMatchPlan
            matchPowerPlanGuid     = $script:DefaultMatchPowerGuid
            matchIdleStateMax      = 1
            voipAffinityMaskHex    = $irqs.VoipHex
        }
        memory = [PSCustomObject]@{
            expectedMinMTs   = 0
            expectedChannels = 2
        }
        gpu = [PSCustomObject]@{
            vendor             = $gpuVendor
            pciMatch           = if ($null -ne $gpuPci) { ($gpuPci.InstanceId -split '\\')[1] } else { "" }
            expectedPcieWidth  = if ($null -ne $gpuPci -and $gpuPci.MaxLinkWidth -gt 0) { [int]$gpuPci.MaxLinkWidth } else { 16 }
            requireResizableBar = $true
        }
        display = [PSCustomObject]@{
            mode                     = "SharedPrimary"
            matchMonitorMatch        = if ($null -ne $bestDisp) { $bestDisp.FriendlyName } else { "" }
            targetRefreshHz          = $targetHz
            detachSecondariesInMatch = $false
        }
        usb = [PSCustomObject]@{
            mousePollingTargetHz = 2000
            mouseDpi             = 1600
            targets              = @()
        }
        pciIrq = [PSCustomObject]@{
            enableGpuAndXhciPinning = $false
            gpuPciMatch             = if ($null -ne $gpuPci) { ($gpuPci.InstanceId -split '\\')[1] } else { "" }
            gpuIrqMaskHex           = $irqs.GpuHex
            xhciPciMatch            = if ($null -ne $xhciPci) { ($xhciPci.InstanceId -split '\\')[1] } else { "" }
            xhciIrqMaskHex          = $irqs.XhciHex
        }
        network = [PSCustomObject]@{
            adapterMatch      = if ($null -ne $ethNic) { $ethNic.driverDesc } else { "" }
            desiredProperties = [PSCustomObject]$desiredNic
        }
        audio = [PSCustomObject]@{
            renderMatch      = if ($null -ne $defRender) { $defRender.FriendlyName } else { "" }
            captureMatch     = if ($null -ne $defCapture) { $defCapture.FriendlyName } else { "" }
            sampleRateHz     = 48000
            preferredBits    = 24
            disableSysFx     = $true
        }
        cs2 = [PSCustomObject]@{
            manageAutoexec   = $false
            fpsMaxUi         = $targetHz
            launchOptions    = "-novid +exec autoexec.cfg"
            disableSteamOverlay = $true
            enableDefenderExclusions = $false
        }
    }
}

function Get-HardslateStateBaseDir {
    if (-not [string]::IsNullOrWhiteSpace($env:HARDSLATE_LITE_HOME)) {
        $script:HardslateLiteAppDir = $env:HARDSLATE_LITE_HOME
    }
    Initialize-HardslateLiteStorage
    return $script:HardslateLiteAppDir
}

function Get-HardslateActiveProfileStatePath {
    return [System.IO.Path]::Combine((Get-HardslateStateBaseDir), "state", "active-profile.json")
}

function Clear-HardslateActiveProfile {
    $stateFile = Get-HardslateActiveProfileStatePath
    if ([System.IO.File]::Exists($stateFile)) {
        try { [System.IO.File]::Delete($stateFile) } catch {}
    }
    return (Build-AutoBaselineProfileFromLiveHost)
}

function Resolve-IsAutoScanProfile {
    param([object]$Profile)
    if ($null -eq $Profile) { return $true }
    $p = $Profile.PSObject.Properties['isAutoScan']
    if ($null -ne $p -and $null -ne $p.Value) {
        return [bool]$p.Value
    }
    return ([string](Get-SafeProp $Profile 'profileId' '') -eq 'auto-live-scan')
}

function Test-HardslateProfileHardwareMatch {
    param(
        [Parameter(Mandatory = $true)][object]$Profile,
        [string]$LiveVendor = "",
        [string]$LiveModelName = "",
        [int]$LiveLogicalProcessors = 0
    )
    $cpuCfg  = Get-SafeProp $Profile 'cpu'
    $irqCfg  = Get-SafeProp $Profile 'pciIrq'
    $archCls = [string](Get-SafeProp $cpuCfg 'architectureClass' '')
    $expSub  = ([string](Get-SafeProp $cpuCfg 'expectedModelSubstring' '')).Trim()

    $wantVendor = if ($archCls -like 'Intel*') { 'Intel' }
                  elseif ($archCls -like 'Amd*') { 'AMD' }
                  elseif ($expSub -match '(?i)\b(Intel|Core|i[3579]-\d)') { 'Intel' }
                  elseif ($expSub -match '(?i)\b(AMD|Ryzen|X3D)\b') { 'AMD' }
                  else { '' }

    $hostVendor = if ($LiveVendor -match '(?i)Intel') { 'Intel' }
                  elseif ($LiveVendor -match '(?i)AMD') { 'AMD' }
                  elseif ($LiveModelName -match '(?i)\bIntel\b') { 'Intel' }
                  elseif ($LiveModelName -match '(?i)\b(AMD|Ryzen)\b') { 'AMD' }
                  else { '' }

    $vendorMismatch = (-not [string]::IsNullOrWhiteSpace($wantVendor)) -and
                      (-not [string]::IsNullOrWhiteSpace($hostVendor)) -and
                      ($wantVendor -ne $hostVendor)

    $gpuMask  = ConvertFrom-HexUInt64 -Hex ([string](Get-SafeProp $irqCfg 'gpuIrqMaskHex' '0x0'))
    $xhciMask = ConvertFrom-HexUInt64 -Hex ([string](Get-SafeProp $irqCfg 'xhciIrqMaskHex' '0x0'))
    $maxValidMask = if ($LiveLogicalProcessors -ge 64 -or $LiveLogicalProcessors -le 0) {
        [uint64]::MaxValue
    } else {
        (([uint64]1 -shl $LiveLogicalProcessors) - [uint64]1)
    }

    $maskOutOfBounds = ($LiveLogicalProcessors -gt 0 -and $LiveLogicalProcessors -lt 64) -and
                       (($gpuMask -gt $maxValidMask) -or ($xhciMask -gt $maxValidMask))

    $modelMismatch = (-not [string]::IsNullOrWhiteSpace($expSub)) -and
                     (-not [string]::IsNullOrWhiteSpace($LiveModelName)) -and
                     ($LiveModelName.IndexOf($expSub, [System.StringComparison]::OrdinalIgnoreCase) -lt 0)

    $status = if ($vendorMismatch -or $maskOutOfBounds) { 'FAIL' }
              elseif ($modelMismatch) { 'WARN' }
              else { 'PASS' }

    $reasons = New-Object System.Collections.Generic.List[string]
    if ($vendorMismatch) {
        $reasons.Add(("CPU vendor mismatch (profile targets {0}, host is {1})" -f $wantVendor, $hostVendor))
    }
    if ($maskOutOfBounds) {
        $reasons.Add(("IRQ mask exceeds {0}-thread bound 0x{1:X} (GPU=0x{2:X}, xHCI=0x{3:X})" -f $LiveLogicalProcessors, $maxValidMask, $gpuMask, $xhciMask))
    }
    if ($modelMismatch -and -not $vendorMismatch) {
        $reasons.Add(("Expected CPU '{0}' differs from '{1}'" -f $expSub, $LiveModelName))
    }

    $detail = if ($reasons.Count -gt 0) {
        $reasons -join ' | '
    } else {
        "Matched '{0}' ({1}, {2}T)" -f $LiveModelName, $(if (-not [string]::IsNullOrWhiteSpace($hostVendor)) { $hostVendor } else { $archCls }), $LiveLogicalProcessors
    }

    $fixHint = if ($status -eq 'PASS') {
        "Compliant - no action required."
    } elseif ($status -eq 'FAIL') {
        "Click AUTO-SCAN to reset the custom profile or compile a profile from this PC's own 1. EXPORT INTAKE JSON. Cross-rig live enforcement is blocked."
    } else {
        ("Verify this profile ('{0}') belongs to '{1}', or click AUTO-SCAN to reset to live host detection." -f $expSub, $LiveModelName)
    }

    return [PSCustomObject]@{
        Status          = $status
        VendorMismatch  = $vendorMismatch
        MaskOutOfBounds = $maskOutOfBounds
        ModelMismatch   = $modelMismatch
        WantVendor      = $wantVendor
        HostVendor      = $hostVendor
        MaxValidMask    = $maxValidMask
        GpuMask         = $gpuMask
        XhciMask        = $xhciMask
        Detail          = $detail
        FixHint         = $fixHint
    }
}

function Import-HardslateLiteProfile {
    param([Parameter(Mandatory = $true)][string]$ProfilePath)
    if (-not [System.IO.File]::Exists($ProfilePath)) {
        throw ("Profile file not found: {0}" -f $ProfilePath)
    }
    $raw = Read-HardslateUtf8File -Path $ProfilePath
    $obj = $raw | ConvertFrom-Json
    if ($null -eq $obj -or $null -eq (Get-SafeProp $obj 'schemaVersion')) {
        throw ("Invalid profile JSON (missing schemaVersion): {0}" -f $ProfilePath)
    }
    $obj | Add-Member -MemberType NoteProperty -Name "isAutoScan" -Value $false -Force
    $obj | Add-Member -MemberType NoteProperty -Name "_loadedPath" -Value $ProfilePath -Force

    # Persist last loaded profile path in local state for 1-click Match Mode shortcuts
    $stateFile = Get-HardslateActiveProfileStatePath
    $meta = [ordered]@{
        activeProfilePath = $ProfilePath
        profileId         = [string](Get-SafeProp $obj 'profileId' 'custom')
        codename          = [string](Get-SafeProp $obj 'codename' 'CUSTOM PROFILE')
        updatedUtc        = (Get-Date).ToUniversalTime().ToString("o")
    }
    Write-HardslateUtf8File -Path $stateFile -Content ($meta | ConvertTo-Json -Depth 4)
    return $obj
}

function Get-ActiveOrAutoHardslateProfile {
    param([string]$ExplicitProfilePath = "")
    if (-not [string]::IsNullOrWhiteSpace($ExplicitProfilePath) -and [System.IO.File]::Exists($ExplicitProfilePath)) {
        return (Import-HardslateLiteProfile -ProfilePath $ExplicitProfilePath)
    }
    $stateFile = Get-HardslateActiveProfileStatePath
    if ([System.IO.File]::Exists($stateFile)) {
        try {
            $st = (Read-HardslateUtf8File -Path $stateFile) | ConvertFrom-Json
            $p = [string](Get-SafeProp $st 'activeProfilePath' '')
            if (-not [string]::IsNullOrWhiteSpace($p) -and [System.IO.File]::Exists($p)) {
                return (Import-HardslateLiteProfile -ProfilePath $p)
            }
        } catch {}
    }
    return (Build-AutoBaselineProfileFromLiveHost)
}

function New-AuditCheckRow {
    param(
        [ValidateSet('PASS', 'WARN', 'FAIL', 'INFO')]
        [string]$Status,
        [string]$Domain,
        [string]$Check,
        [string]$Detail,
        [string]$FixHint = ""
    )
    $resolvedHint = if (-not [string]::IsNullOrWhiteSpace($FixHint)) {
        $FixHint
    } elseif ($Status -eq 'PASS') {
        "Compliant - no action required."
    } elseif ($Status -eq 'INFO') {
        "Informational telemetry - no action required."
    } else {
        ""
    }
    return [PSCustomObject]@{
        Status  = $Status
        Domain  = $Domain
        Check   = $Check
        Detail  = $Detail
        FixHint = $resolvedHint
    }
}

function Test-HardslateMouseKinematics {
    param(
        [double]$MeasuredHz = 0.0,
        [int]$SelectedDpi = 0,
        [double]$JitterStdDevUs = 0.0,
        [double]$DisplayHz = 0.0,
        [int]$PhysicalCores = 0,
        [double]$Cs2Sensitivity = 0.0
    )
    $inv    = [System.Globalization.CultureInfo]::InvariantCulture
    $issues = New-Object System.Collections.Generic.List[string]
    $hints  = New-Object System.Collections.Generic.List[string]

    $tierHz = if ($MeasuredHz -ge 6800.0) { 8000 }
        elseif ($MeasuredHz -ge 3450.0) { 4000 }
        elseif ($MeasuredHz -ge 1760.0) { 2000 }
        elseif ($MeasuredHz -ge 880.0)  { 1000 }
        elseif ($MeasuredHz -ge 440.0)  { 500 }
        else { [int][Math]::Round($MeasuredHz) }

    $satIps = if ($MeasuredHz -gt 0.0 -and $SelectedDpi -gt 0) {
        [Math]::Round($MeasuredHz / [double]$SelectedDpi, 2)
    } else { 0.0 }

    $edpi  = 0.0
    $cm360 = 0.0
    if ($SelectedDpi -gt 0 -and $Cs2Sensitivity -gt 0.0) {
        $edpi = [Math]::Round([double]$SelectedDpi * $Cs2Sensitivity, 0)
        if ($edpi -gt 0.0) {
            $cm360 = [Math]::Round(41563.6363636 / $edpi, 1)
        }
    }

    # 1. Excessive polling rate vs monitor refresh / CPU core budget
    if ($MeasuredHz -ge 6800.0) {
        $issues.Add("8000 Hz polling overkill (heavy USB DPC/CPU load for negligible latency gain)")
        $hints.Add("Lower mouse polling rate in mouse software/firmware from 8000 Hz to 2000 Hz (or 4000 Hz on 360+ Hz monitors with >= 8 cores) to reduce USB interrupt overhead and micro-stutters.")
    } elseif ($MeasuredHz -ge 3450.0) {
        $reasons = New-Object System.Collections.Generic.List[string]
        if ($DisplayHz -gt 0.0 -and $DisplayHz -le 245.0) {
            $reasons.Add([string]::Format($inv, "{0:0} Hz monitor <= 240 Hz", $DisplayHz))
        }
        if ($PhysicalCores -gt 0 -and $PhysicalCores -le 6) {
            $reasons.Add([string]::Format($inv, "{0} physical CPU cores <= 6", $PhysicalCores))
        }
        if ($reasons.Count -gt 0) {
            $issues.Add(("4000 Hz polling overkill for {0}" -f ($reasons -join ' & ')))
            $hints.Add("Drop mouse polling rate from 4000 Hz to 2000 Hz (optimal latency/CPU/USB-jitter knee for <= 240 Hz monitors and <= 6-core CPUs).")
        }
    }

    # 2. Elevated USB polling jitter for measured tier
    $maxJit = if ($MeasuredHz -ge 3450.0) { 65.0 } elseif ($MeasuredHz -ge 1760.0) { 90.0 } elseif ($MeasuredHz -ge 880.0) { 140.0 } else { 200.0 }
    if ($JitterStdDevUs -gt $maxJit) {
        $issues.Add([string]::Format($inv, "elevated USB jitter +/-{0:0.0} us (ceiling {1:0} us @ {2} Hz)", $JitterStdDevUs, $maxJit, $tierHz))
        $hints.Add("Move mouse receiver/cable to a direct rear motherboard USB root port (hop 1), keep wireless dongle near the pad, or step polling rate down one tier (e.g. 4000 -> 2000 Hz).")
    }

    # 3. Under-saturated polling rate at current DPI (satIps >= 3.0 in/s)
    if ($satIps -ge 3.0 -and $SelectedDpi -gt 0) {
        $issues.Add([string]::Format($inv, "under-saturated at {0} DPI (needs {1:0.00} in/s hand speed to fill {2} Hz)", $SelectedDpi, $satIps, $tierHz))
        if ($SelectedDpi -lt 1600) {
            $sensNote = if ($Cs2Sensitivity -gt 0.0) {
                $adjSens = [Math]::Round($Cs2Sensitivity * ([double]$SelectedDpi / 1600.0), 4)
                [string]::Format($inv, " and lower CS2 sensitivity from {0:0.###} to {1:0.###} (same eDPI)", $Cs2Sensitivity, $adjSens)
            } else {
                " and divide your CS2 sensitivity by the same ratio to keep your exact feel"
            }
            $hints.Add(("Either drop polling rate to 2000 Hz, or raise mouse DPI to 1600{0}." -f $sensNote))
        } else {
            $hints.Add("Drop mouse polling rate to 2000 Hz so normal CS2 micro-adjustments saturate the USB interval.")
        }
    }

    # 4. Excessive CS2 eDPI (> 1600 eDPI => < 26 cm/360)
    if ($edpi -gt 1600.0) {
        $targetSens1000 = if ($SelectedDpi -gt 0) { [Math]::Round(1000.0 / [double]$SelectedDpi, 3) } else { 0.0 }
        $issues.Add([string]::Format($inv, "CS2 eDPI too high ({0:0} eDPI / {1:0.0} cm/360 vs 600-1200 competitive norm)", $edpi, $cm360))
        $hints.Add([string]::Format($inv, "Lower CS2 sensitivity or DPI toward 600-1200 eDPI (e.g. {0} DPI x {1:0.###} sens = 1000 eDPI / 41.6 cm/360) for cleaner micro-adjustments and spray control.", $SelectedDpi, $targetSens1000))
    }

    $status  = if ($issues.Count -eq 0) { 'PASS' } else { 'WARN' }
    $metrics = New-Object System.Collections.Generic.List[string]
    $metrics.Add([string]::Format($inv, "Measured {0:0} Hz ({1} Hz tier)", $MeasuredHz, $tierHz))
    if ($SelectedDpi -gt 0) {
        $metrics.Add([string]::Format($inv, "DPI={0} (sat {1:0.00} in/s)", $SelectedDpi, $satIps))
    }
    if ($JitterStdDevUs -gt 0.0) {
        $metrics.Add([string]::Format($inv, "Jitter=+/-{0:0.0} us", $JitterStdDevUs))
    }
    if ($edpi -gt 0.0) {
        $metrics.Add([string]::Format($inv, "CS2 eDPI={0:0} ({1:0.0} cm/360)", $edpi, $cm360))
    }

    $detail = if ($issues.Count -gt 0) {
        ($metrics -join ' | ') + ' | WARN: ' + ($issues -join '; ')
    } else {
        ($metrics -join ' | ') + ' (optimal polling, saturation & CS2 sensitivity)'
    }

    $fixHint = if ($issues.Count -eq 0) {
        "Compliant - no action required."
    } else {
        ($hints -join ' ')
    }

    return [PSCustomObject]@{
        Status        = $status
        Detail        = $detail
        FixHint       = $fixHint
        Issues        = $issues.ToArray()
        SaturationIps = $satIps
        Edpi          = $edpi
        Cm360         = $cm360
    }
}

# ----------------------------------------------------------------------------
# Full 8-Branch Live Hardware & OS Compliance Auditor (~80-180ms)
# ----------------------------------------------------------------------------
function Invoke-HardslateLiteAudit {
    param(
        [object]$Profile = $null,
        [object]$SyntheticIntake = $null
    )
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Initialize-HardslateLiteNative
    if ($null -eq $Profile) {
        $Profile = Get-ActiveOrAutoHardslateProfile
    }

    $checks = New-Object System.Collections.Generic.List[object]
    $matchState = Get-HardslateMatchState
    $isMatchActive = [bool](Get-SafeProp $matchState 'matchModeActive' $false)
    $isAutoScanProfile = Resolve-IsAutoScanProfile -Profile $Profile

    $cpuCfg  = Get-SafeProp $Profile 'cpu'
    $memCfg  = Get-SafeProp $Profile 'memory'
    $gpuCfg  = Get-SafeProp $Profile 'gpu'
    $dispCfg = Get-SafeProp $Profile 'display'
    $usbCfg  = Get-SafeProp $Profile 'usb'
    $irqCfg  = Get-SafeProp $Profile 'pciIrq'
    $netCfg  = Get-SafeProp $Profile 'network'
    $audCfg  = Get-SafeProp $Profile 'audio'
    $cs2Cfg  = Get-SafeProp $Profile 'cs2'

    # 1. CPU, Microcode & Dual-CCD X3D Physics
    $topo    = [HardslateLiteNative.SiliconInterop]::QueryTopology()
    $cpuName = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "ProcessorNameString")).Trim()
    $cpuVen  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()
    $ucode   = Get-CpuMicrocodeHex

    $synSilicon = Get-SafeProp $SyntheticIntake 'silicon'
    $synMemory  = Get-SafeProp $SyntheticIntake 'memory'
    if ($null -ne $synSilicon) {
        $cpuName = ([string](Get-SafeProp $synSilicon 'model' $cpuName)).Trim()
        $cpuVen  = ([string](Get-SafeProp $synSilicon 'vendor' $cpuVen)).Trim()
        $ucode   = [string](Get-SafeProp $synSilicon 'microcodeHex' $ucode)
        $topo = [PSCustomObject]@{
            PhysicalCores     = [int](Get-SafeProp $synSilicon 'physicalCores' $topo.PhysicalCores)
            LogicalProcessors = [int](Get-SafeProp $synSilicon 'logicalProcessors' $topo.LogicalProcessors)
            PCoreCount        = [int](Get-SafeProp $synSilicon 'pCoreCount' $topo.PCoreCount)
            ECoreCount        = [int](Get-SafeProp $synSilicon 'eCoreCount' $topo.ECoreCount)
            SmtActive         = [bool](Get-SafeProp $synSilicon 'smtActive' $topo.SmtActive)
            IsHybrid          = [bool](Get-SafeProp $synSilicon 'isHybrid' $topo.IsHybrid)
            L3GroupCount      = [int](Get-SafeProp $synSilicon 'l3GroupCount' $topo.L3GroupCount)
            MaxL3GroupMiB     = [int](Get-SafeProp $synSilicon 'maxL3GroupMiB' $topo.MaxL3GroupMiB)
            MinL3GroupMiB     = [int](Get-SafeProp $synSilicon 'minL3GroupMiB' $topo.MinL3GroupMiB)
            InstalledRamGiB   = [int][Math]::Round([double](Get-SafeProp $synMemory 'installedGiB' $topo.InstalledRamGiB))
            Cores             = @(Get-SafeProp $synSilicon 'cores' $topo.Cores)
            L3Groups          = @(Get-SafeProp $synSilicon 'l3Groups' $topo.L3Groups)
        }
    }

    $liveArch = Resolve-CpuArchitectureClass -Vendor $cpuVen -ModelName $cpuName -Topo $topo
    $archClass = [string](Get-SafeProp $cpuCfg 'architectureClass' $liveArch)
    if ([string]::IsNullOrWhiteSpace($archClass)) { $archClass = $liveArch }

    if (-not $isAutoScanProfile) {
        $hwMatch = Test-HardslateProfileHardwareMatch -Profile $Profile -LiveVendor $cpuVen -LiveModelName $cpuName -LiveLogicalProcessors ([int]$topo.LogicalProcessors)
        $checks.Add((New-AuditCheckRow -Status $hwMatch.Status -Domain 'SILICON' -Check 'Profile Hardware Match' `
            -Detail $hwMatch.Detail -FixHint $hwMatch.FixHint))
    }

    $isRaptorLake = Test-IsIntelRaptorLakeCpu -Vendor $cpuVen -ModelName $cpuName
    $minUcodeHex = [string](Get-SafeProp $cpuCfg 'minMicrocodeHex' '')
    if (-not $isRaptorLake -and $minUcodeHex -ieq '0x12F') {
        # Guard 12th Gen Alder Lake, Core Ultra, and non-Raptor-Lake CPUs against default 0x12F false warnings
        $minUcodeHex = ""
    } elseif ($isRaptorLake -and [string]::IsNullOrWhiteSpace($minUcodeHex)) {
        $minUcodeHex = "0x12F"
    }

    if (-not [string]::IsNullOrWhiteSpace($minUcodeHex) -and $ucode -ne 'Unknown') {
        $liveRev = ConvertFrom-HexUInt64 -Hex $ucode
        $wantRev = ConvertFrom-HexUInt64 -Hex $minUcodeHex
        $uSt = if ($liveRev -ge $wantRev) { 'PASS' } else { 'WARN' }
        $uHint = if ($uSt -eq 'PASS') {
            "Compliant - no action required."
        } else {
            ("Flash latest motherboard BIOS with microcode {0} or newer to prevent 13th/14th Gen Raptor Lake Vmin shift instability." -f $minUcodeHex)
        }
        $checks.Add((New-AuditCheckRow -Status $uSt -Domain 'SILICON' -Check 'CPU Microcode Floor' `
            -Detail ("{0} | Live Microcode {1} (minimum {2})" -f $cpuName, $ucode, $minUcodeHex) `
            -FixHint $uHint))
    } else {
        $checks.Add((New-AuditCheckRow -Status 'PASS' -Domain 'SILICON' -Check 'CPU & Microcode' `
            -Detail ("{0} | Microcode {1} | Arch={2}" -f $cpuName, $ucode, $archClass)))
    }

    $topoLabel = if ($topo.IsHybrid) {
        "{0}P + {1}E ({2}T, SMT={3})" -f $topo.PCoreCount, $topo.ECoreCount, $topo.LogicalProcessors, $topo.SmtActive
    } else {
        "{0}C / {1}T (SMT={2}, L3Groups={3}, MaxL3={4}MiB)" -f $topo.PhysicalCores, $topo.LogicalProcessors, $topo.SmtActive, $topo.L3GroupCount, $topo.MaxL3GroupMiB
    }
    $checks.Add((New-AuditCheckRow -Status 'PASS' -Domain 'SILICON' -Check 'Core & Cache Topology' -Detail $topoLabel))

    if ($cpuVen -match 'AuthenticAMD|AMD' -or $archClass -like 'Amd*') {
        $ppmStart = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Services\amdppm" -Name "Start"
        $ppmState = "NotPresent"
        try {
            $ppmSvc = Get-Service -Name "amdppm" -ErrorAction SilentlyContinue
            if ($null -ne $ppmSvc) {
                $ppmState = if ($ppmSvc.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Running) { "Running" } else { "Stopped" }
            } else {
                $ppmDrv = Get-CimInstance -ClassName Win32_SystemDriver -Filter "Name='amdppm'" -ErrorAction Stop | Select-Object -First 1
                if ($null -ne $ppmDrv) {
                    $ppmState = if ([string]$ppmDrv.State -eq "Running") { "Running" } else { "Stopped" }
                }
            }
        } catch {
            try {
                $ppmSc = New-Object System.ServiceProcess.ServiceController("amdppm")
                try {
                    $ppmState = if ($ppmSc.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Running) { "Running" } else { "Stopped" }
                } finally {
                    $ppmSc.Dispose()
                }
            } catch {}
        }
        $ppmDisabledReg = ($null -ne $ppmStart -and [int]$ppmStart -eq 4)
        $ppmOk = ($ppmState -eq 'Running') -and (-not $ppmDisabledReg)
        $ppmHint = if ($ppmOk) {
            "Compliant - no action required."
        } else {
            "Enable amdppm (set HKLM:\SYSTEM\CurrentControlSet\Services\amdppm Start=3), install latest AMD Chipset Drivers, and reboot."
        }
        $checks.Add((New-AuditCheckRow -Status $(if ($ppmOk) { 'PASS' } else { 'WARN' }) -Domain 'SILICON' -Check 'AMD Processor Driver (amdppm)' `
            -Detail ("amdppm={0} | Start={1} (required for Ryzen CPPC2 boost & C-state control)" -f $ppmState, $(if ($null -ne $ppmStart) { $ppmStart } else { 'Missing' })) `
            -FixHint $ppmHint))
    }

    if ($archClass -eq 'AmdDualCcdX3d') {
        $vcSvc = Get-Service -Name "amd3dvcacheSvc" -ErrorAction SilentlyContinue
        $gbNexus = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "UseNexusForGameBarEnabled"
        $gmAuto  = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "AutoGameModeEnabled"
        $svcOk = ($null -ne $vcSvc -and $vcSvc.Status -eq 'Running')
        $gbOk  = ($null -eq $gbNexus -or [int]$gbNexus -ne 0) -and ($null -eq $gmAuto -or [int]$gmAuto -eq 1)
        $x3dSt = if ($svcOk -and $gbOk) { 'PASS' } else { 'FAIL' }
        $x3dHint = if ($x3dSt -eq 'PASS') {
            "Compliant - no action required."
        } else {
            "Click 3. APPLY BASELINE (or install AMD Chipset Drivers) so amd3dvcacheSvc, Game Mode, and Game Bar stay active for Dual-CCD core parking."
        }
        $checks.Add((New-AuditCheckRow -Status $x3dSt -Domain 'X3D CCD' -Check 'Dual-CCD 3D V-Cache Parking Guard' `
            -Detail ("amd3dvcacheSvc={0} | GameBarActive={1} | GameMode={2} (REQUIRED for Dual-CCD parking)" -f $(if ($null -ne $vcSvc) { $vcSvc.Status } else { 'Missing' }), ($null -eq $gbNexus -or [int]$gbNexus -ne 0), $(if ($null -ne $gmAuto) { $gmAuto } else { 'Default(1)' })) `
            -FixHint $x3dHint))
    }

    # Power Plan & Win11 Power Slider Overlay Check
    $activePlanGuid = [HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()
    $activePlanName = [HardslateLiteNative.PowerInterop]::GetSchemeFriendlyName($activePlanGuid)
    $useMatchPlan   = [bool](Get-SafeProp $cpuCfg 'useMatchPowerPlan' ($archClass -notin @('AmdSingleCcdX3d', 'AmdDualCcdX3d')))
    $matchPlanGuid  = ([string](Get-SafeProp $cpuCfg 'matchPowerPlanGuid' $script:DefaultMatchPowerGuid)).ToLowerInvariant()
    $procSub        = "54533251-82be-4824-96c1-47b60b740d00"
    $idleMaxGuid    = "9943e905-9a30-4ec1-9b99-44dd3b76f7a2"
    $idleDisGuid    = "5d76a2ca-e8c0-402f-a133-2158492d58ad"

    if ($archClass -in @('AmdSingleCcdX3d', 'AmdDualCcdX3d')) {
        $pOk = ($activePlanGuid -eq $script:BalancedPowerGuid)
        $checks.Add((New-AuditCheckRow -Status $(if ($pOk) { 'PASS' } else { 'WARN' }) -Domain 'POWER' -Check 'Ryzen X3D CPPC Balanced Plan' `
            -Detail ("Active='{0}' ({1}) | Want Windows Balanced for CPPC & V-Cache boost" -f $activePlanName, $activePlanGuid) `
            -FixHint $(if ($pOk) { "Compliant - no action required." } else { "Click 3. APPLY BASELINE to lock Windows Balanced power scheme for Ryzen X3D CPPC and 3D V-Cache boost residency." })))
    } else {
        $wantGuid = if ($isMatchActive -and $useMatchPlan) { $matchPlanGuid } else { $script:BalancedPowerGuid }
        $pOk = ($activePlanGuid -eq $wantGuid)
        $modeTag = if ($isMatchActive) { "MATCH ARMED" } else { "WORK MODE" }
        $pHint = if ($pOk) {
            "Compliant - no action required."
        } elseif ($isMatchActive) {
            "Click MATCH MODE (or 3. APPLY BASELINE) to activate the HARDSLATE Match Power Plan."
        } else {
            "Click WORK DESK or switch to Windows Balanced power scheme for daily desktop work."
        }
        $checks.Add((New-AuditCheckRow -Status $(if ($pOk) { 'PASS' } else { 'WARN' }) -Domain 'POWER' -Check 'Active Power Scheme' `
            -Detail ("{0} | Active='{1}' (want {2})" -f $modeTag, $activePlanName, $wantGuid) `
            -FixHint $pHint))

        if ($useMatchPlan) {
            $planExists = [HardslateLiteNative.PowerInterop]::SchemeExists($matchPlanGuid)
            if ($planExists) {
                $im = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $procSub, $idleMaxGuid)
                $id = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $procSub, $idleDisGuid)
                $wantIm = [int](Get-SafeProp $cpuCfg 'matchIdleStateMax' 1)
                $imOk = ($im -eq $wantIm -and $id -eq 0)
                $checks.Add((New-AuditCheckRow -Status $(if ($imOk) { 'PASS' } else { 'WARN' }) -Domain 'POWER' -Check 'Match Plan C1E Latency Ceiling' `
                    -Detail ("IDLESTATEMAX={0} (want {1} / 2us C1E) | IDLEDISABLE={2} (want 0)" -f $im, $wantIm, $id) `
                    -FixHint $(if ($imOk) { "Compliant - no action required." } else { ("Click 3. APPLY BASELINE to configure Match Power Plan IDLESTATEMAX={0} (2us C1E) and IDLEDISABLE=0." -f $wantIm) })))
            } else {
                $checks.Add((New-AuditCheckRow -Status 'WARN' -Domain 'POWER' -Check 'Match Plan Provisioned' `
                    -Detail ("Match Power Plan ({0}) not yet created - click 3. APPLY BASELINE" -f $matchPlanGuid) `
                    -FixHint "Click 3. APPLY BASELINE as Administrator to provision the HARDSLATE Match Power Plan."))
            }
        }
    }

    $rawOverlayGuid = [string](Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes" -Name "ActiveOverlayAcPowerScheme")
    $overlayGuid = if (-not [string]::IsNullOrWhiteSpace($rawOverlayGuid)) { $rawOverlayGuid.Trim().Trim('{', '}').ToLowerInvariant() } else { "" }
    $bestEffOverlayGuid = "961cc777-2547-4f9d-8174-7d86181b8a7a"
    $isBestEffOverlay = ($overlayGuid -eq $bestEffOverlayGuid)
    $overlayModeLabel = if ($isBestEffOverlay) {
        "Best Power Efficiency - throttles boost clocks"
    } elseif ($overlayGuid -eq "ded574b5-45a0-4f42-8737-46345c09c238") {
        "Best Performance"
    } else {
        "Balanced / Default"
    }
    $checks.Add((New-AuditCheckRow -Status $(if ($isBestEffOverlay) { 'WARN' } else { 'PASS' }) -Domain 'POWER' -Check 'Win11 Power Mode Slider' `
        -Detail ("ActiveOverlayAcPowerScheme={0} ({1})" -f $(if ([string]::IsNullOrWhiteSpace($overlayGuid)) { 'Default' } else { $overlayGuid }), $overlayModeLabel) `
        -FixHint $(if ($isBestEffOverlay) { "Set Windows Settings > System > Power > Power Mode to Balanced or Best Performance." } else { "Compliant - no action required." })))

    # 2. Memory Check (Zero-WMI SMBIOS Type 17 Primary + WMI Fallback + Dual-Channel Seating)
    $ramSpeed = 0; $dimmCnt = 0
    $dimmObjects = New-Object System.Collections.Generic.List[object]
    if ($null -ne $synMemory) {
        $synDimms = @(Get-SafeProp $synMemory 'dimms' @())
        foreach ($sd in $synDimms) {
            $dimmObjects.Add($sd)
            $s = [int](Get-SafeProp $sd 'configuredMTs' (Get-SafeProp $sd 'ConfiguredMTs' 0))
            if ($s -gt $ramSpeed) { $ramSpeed = $s }
        }
        $dimmCnt = [int](Get-SafeProp $synMemory 'populatedDimms' $dimmObjects.Count)
        if ([int](Get-SafeProp $synMemory 'configuredMTs' 0) -gt $ramSpeed) {
            $ramSpeed = [int](Get-SafeProp $synMemory 'configuredMTs' 0)
        }
    } else {
        $smDimms = @([HardslateLiteNative.SiliconInterop]::QuerySmbiosDimms())
        if ($smDimms.Count -gt 0) {
            $dimmCnt = $smDimms.Count
            foreach ($sd in $smDimms) {
                $dimmObjects.Add($sd)
                if ([int]$sd.ConfiguredMTs -gt $ramSpeed) { $ramSpeed = [int]$sd.ConfiguredMTs }
            }
        } else {
            try {
                $mems = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
                $dimmCnt = $mems.Count
                foreach ($m in $mems) {
                    $s = if ($null -ne $m.ConfiguredClockSpeed -and [int]$m.ConfiguredClockSpeed -gt 0) { [int]$m.ConfiguredClockSpeed } else { [int]$m.Speed }
                    if ($s -gt $ramSpeed) { $ramSpeed = $s }
                    $dimmObjects.Add([PSCustomObject]@{
                        DeviceLocator = [string]$m.DeviceLocator
                        BankLabel     = [string]$m.BankLabel
                        ConfiguredMTs = $s
                    })
                }
            } catch {}
        }
    }
    $minMts = [int](Get-SafeProp $memCfg 'expectedMinMTs' 0)
    if ($ramSpeed -gt 0) {
        $jedecWarn = ($minMts -gt 0 -and $ramSpeed -lt $minMts) -or ($minMts -eq 0 -and ($ramSpeed -eq 4800 -or $ramSpeed -eq 2133 -or $ramSpeed -eq 2400))
        $mSt = if ($jedecWarn) { 'WARN' } else { 'PASS' }
        $checks.Add((New-AuditCheckRow -Status $mSt -Domain 'MEMORY' -Check 'DRAM Speed & DIMM Topology' `
            -Detail ("{0} GiB ({1} DIMMs) @ {2} MT/s{3}" -f $topo.InstalledRamGiB, $dimmCnt, $ramSpeed, $(if ($jedecWarn) { ' - Verify XMP / EXPO enabled in BIOS' } else { '' })) `
            -FixHint $(if ($jedecWarn) { "Enter motherboard BIOS and enable XMP / EXPO so DRAM runs at rated transfer speed instead of JEDEC fallback." } else { "Compliant - no action required." })))
    } else {
        $checks.Add((New-AuditCheckRow -Status 'INFO' -Domain 'MEMORY' -Check 'DRAM Capacity' -Detail ("{0} GiB installed" -f $topo.InstalledRamGiB)))
    }

    if ($dimmCnt -gt 0) {
        $wantChannels = [int](Get-SafeProp $memCfg 'expectedChannels' 2)
        if ($wantChannels -le 0) { $wantChannels = 2 }
        $estChannels = if ($dimmObjects.Count -gt 0 -and ($null -ne (Get-Command -Name 'Resolve-DimmChannelEstimate' -ErrorAction SilentlyContinue))) {
            [int](Resolve-DimmChannelEstimate -Dimms $dimmObjects.ToArray())
        } elseif ($dimmCnt -eq 1) {
            1
        } else {
            0
        }
        $slotLabels = @($dimmObjects | ForEach-Object {
            $loc = [string](Get-SafeProp $_ 'DeviceLocator' (Get-SafeProp $_ 'deviceLocator' ''))
            if ([string]::IsNullOrWhiteSpace($loc)) { $loc = [string](Get-SafeProp $_ 'BankLabel' (Get-SafeProp $_ 'bankLabel' '')) }
            $loc.Trim()
        } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $slotSummary = if ($slotLabels.Count -gt 0) { $slotLabels -join ', ' } else { ("{0} slot(s)" -f $dimmCnt) }

        if ($wantChannels -ge 2 -and ($dimmCnt -eq 1 -or ($estChannels -gt 0 -and $estChannels -lt $wantChannels))) {
            $chDetail = if ($dimmCnt -eq 1) {
                "Single-DIMM single-channel DRAM ({0}) - want {1}-channel (halves memory bandwidth & CS2 1% lows)" -f $slotSummary, $wantChannels
            } else {
                "Same-channel DIMM seating ({0} across {1} DIMMs) - want {2}-channel (A2 + B2)" -f $slotSummary, $dimmCnt, $wantChannels
            }
            $chHint = if ($dimmCnt -eq 1) {
                "Install a matched 2-DIMM dual-channel kit in motherboard slots A2 + B2 to unlock full dual-channel DRAM bandwidth."
            } else {
                "Power down PC and reseat DIMMs across Channel A and Channel B (typically motherboard slots A2 + B2) for dual-channel operation."
            }
            $checks.Add((New-AuditCheckRow -Status 'WARN' -Domain 'MEMORY' -Check 'DRAM Channel Topology' -Detail $chDetail -FixHint $chHint))
        } elseif ($estChannels -ge $wantChannels -or $wantChannels -le 1) {
            $checks.Add((New-AuditCheckRow -Status 'PASS' -Domain 'MEMORY' -Check 'DRAM Channel Topology' `
                -Detail ("Dual-channel active ({0} DIMMs: {1})" -f $dimmCnt, $slotSummary)))
        } else {
            $checks.Add((New-AuditCheckRow -Status 'INFO' -Domain 'MEMORY' -Check 'DRAM Channel Topology' `
                -Detail ("{0} DIMMs populated ({1}; SMBIOS channel labels generic)" -f $dimmCnt, $slotSummary)))
        }
    }

    # 3. GPU Vendor Branch (NVIDIA vs AMD Radeon) + FSO / HAGS / MPO
    $nvml = $null
    $pciNodes = @([HardslateLiteNative.UsbPciInterop]::ScanPresentPciDevices())
    $gpuVendor = [string](Get-SafeProp $gpuCfg 'vendor' 'NVIDIA')
    $wantWidth = [int](Get-SafeProp $gpuCfg 'expectedPcieWidth' 16)
    $gpuPci = $pciNodes | Where-Object { $_.DeviceClass -eq 'Display' -and $_.InstanceId -match 'VEN_10DE|VEN_1002' -and $_.FriendlyName -notmatch 'Radeon\(TM\) Graphics$' } | Select-Object -First 1
    if ($null -eq $gpuPci) { $gpuPci = $pciNodes | Where-Object { $_.DeviceClass -eq 'Display' } | Select-Object -First 1 }

    if ($gpuVendor -eq 'NVIDIA') {
        $nvml = [HardslateLiteNative.NvidiaInterop]::QueryNvml()
        if ($nvml.Available) {
            $wOk = ($nvml.PcieLinkWidth -ge $wantWidth -or $wantWidth -le 0)
            $bOk = (-not [bool](Get-SafeProp $gpuCfg 'requireResizableBar' $true)) -or ($nvml.Bar1TotalMiB -ge 2048)
            $gSt = if ($wOk -and $bOk) { 'PASS' } else { 'WARN' }
            $checks.Add((New-AuditCheckRow -Status $gSt -Domain 'GPU' -Check 'NVIDIA PCIe Link & Resizable BAR' `
                -Detail ("{0} (Drv {1}, {2}C) | PCIe x{3} (want x{4}) | BAR1={5} MiB" -f $nvml.Name, $nvml.DriverVersion, $nvml.TemperatureC, $nvml.PcieLinkWidth, $wantWidth, $nvml.Bar1TotalMiB) `
                -FixHint $(if ($gSt -eq 'PASS') { "Compliant - no action required." } else { "Seat GPU in top CPU x16 PCIe slot without lane bifurcation and enable Above 4G Decoding + Resizable BAR in BIOS." })))
        } elseif ($null -ne $gpuPci) {
            $checks.Add((New-AuditCheckRow -Status 'INFO' -Domain 'GPU' -Check 'Graphics Adapter' -Detail $gpuPci.FriendlyName))
        }
        $drsErr = ""
        $drs = [HardslateLiteNative.NvidiaInterop]::QueryCs2DrsSettings([uint32[]]@(0x1057EB71, 0x00CE2691), [ref]$drsErr)
        if ($drs.Count -gt 0) {
            $pwr = $drs[[uint32]0x1057EB71]
            $tex = $drs[[uint32]0x00CE2691]
            $dSt = if ($pwr -eq 1) { 'PASS' } else { 'INFO' }
            $checks.Add((New-AuditCheckRow -Status $dSt -Domain 'GPU' -Check "NVAPI DRS ('Counter-strike 2')" `
                -Detail ("PowerMode=0x{0:X} (1=PreferMaxPerf) | TexQuality=0x{1:X}" -f $pwr, $tex)))
        }
    } else {
        # AMD Radeon / Generic PCIe + ReBAR branch (zero NVAPI calls!)
        $rebar = Test-GpuResizableBar -Nvml $null -PciDevices $pciNodes
        $curW  = if ($null -ne $gpuPci) { [int]$gpuPci.CurrentLinkWidth } else { -1 }
        $gName = if ($null -ne $gpuPci) { $gpuPci.FriendlyName } else { "Radeon / PCIe Display" }
        $wOk   = ($curW -le 0 -or $curW -ge $wantWidth)
        $bOk   = (-not [bool](Get-SafeProp $gpuCfg 'requireResizableBar' $true)) -or (-not $rebar.verified) -or [bool]$rebar.active
        $gSt   = if ($wOk -and $bOk) { 'PASS' } else { 'WARN' }
        $checks.Add((New-AuditCheckRow -Status $gSt -Domain 'GPU' -Check 'Radeon PCIe Link & Smart Access Memory' `
            -Detail ("{0} | PCIe x{1} (want x{2}) | ReBAR/SAM={3} ({4} MiB)" -f $gName, $curW, $wantWidth, $rebar.active, $rebar.barSizeMiB) `
            -FixHint $(if ($gSt -eq 'PASS') { "Compliant - no action required." } else { "Seat GPU in top CPU x16 PCIe slot and enable Above 4G Decoding + Smart Access Memory (Resizable BAR) in BIOS." })))
    }

    $hags = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" -Name "HwSchMode"
    $checks.Add((New-AuditCheckRow -Status $(if ($hags -eq 2) { 'PASS' } else { 'WARN' }) -Domain 'GPU' -Check 'Hardware-Accelerated GPU Scheduling' `
        -Detail ("HwSchMode={0} (want 2)" -f $(if ($null -ne $hags) { $hags } else { 'Default' })) `
        -FixHint $(if ($hags -eq 2) { "Compliant - no action required." } else { "Click 3. APPLY BASELINE (or enable Hardware-Accelerated GPU Scheduling in Windows Graphics Settings) and reboot." })))

    $dxGlob = [string](Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences" -Name "DirectXUserGlobalSettings")
    $mpoHack = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" -Name "OverlayTestMode"
    $flipOk = ($dxGlob -match 'SwapEffectUpgradeEnable=1') -and ($null -eq $mpoHack -or [int]$mpoHack -ne 5)
    $checks.Add((New-AuditCheckRow -Status $(if ($flipOk) { 'PASS' } else { 'WARN' }) -Domain 'GPU' -Check 'Independent Flip & DWM MPO Integrity' `
        -Detail ("SwapEffectUpgradeEnable={0} | OverlayTestMode={1} (want unset/0)" -f ($dxGlob -match 'SwapEffectUpgradeEnable=1'), $(if ($null -ne $mpoHack) { $mpoHack } else { 'Clean' })) `
        -FixHint $(if ($flipOk) { "Compliant - no action required." } else { "Click 3. APPLY BASELINE to enable DirectX SwapEffectUpgradeEnable=1 and clear broken DWM OverlayTestMode=5 overrides." })))

    # Overlays, Bloatware, Dynamic Lighting & Pointer Precision
    $dvrOn = Get-HardslateRegValue -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled"
    $appCap = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" -Name "AppCaptureEnabled"
    $dvrOk = ($dvrOn -eq 0) -and ($null -eq $appCap -or $appCap -eq 0)
    $checks.Add((New-AuditCheckRow -Status $(if ($dvrOk) { 'PASS' } else { 'WARN' }) -Domain 'OVERLAYS' -Check 'GameDVR Background Capture Off' `
        -Detail ("GameDVR_Enabled={0} | AppCaptureEnabled={1} (want 0/0)" -f $dvrOn, $appCap) `
        -FixHint $(if ($dvrOk) { "Compliant - no action required." } else { "Click 3. APPLY BASELINE to disable background GameDVR and AppCapture recording overhead." })))

    $bloatHits = @(Get-RunningBloatwareDaemons)
    $bloatClean = ($bloatHits.Count -eq 0)
    $checks.Add((New-AuditCheckRow -Status $(if ($bloatClean) { 'PASS' } else { 'WARN' }) -Domain 'OVERLAYS' -Check 'Background RGB & Overlay Bloatware' `
        -Detail $(if ($bloatClean) { 'Zero running RGB or overlay bloatware daemons detected' } else { ("Running ({0}): {1}" -f $bloatHits.Count, ($bloatHits -join ', ')) }) `
        -FixHint $(if ($bloatClean) { "Compliant - no action required." } else { "Exit or disable startup RGB & overlay apps before CS2/FACEIT matches to prevent HID polling jitter." })))

    $lamp = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Lighting" -Name "AmbientLightingEnabled"
    $checks.Add((New-AuditCheckRow -Status $(if ($lamp -eq 0) { 'PASS' } else { 'WARN' }) -Domain 'INPUT' -Check 'Dynamic Lighting (HID LampArray Poll)' `
        -Detail ("AmbientLightingEnabled={0} (want 0)" -f $(if ($null -ne $lamp) { $lamp } else { '1 (Active)' })) `
        -FixHint $(if ($lamp -eq 0) { "Compliant - no action required." } else { "Click 3. APPLY BASELINE (or disable Dynamic Lighting in Windows Settings) to stop background HID LampArray polling." })))

    $ms = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed")
    $mt1 = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1")
    $mt2 = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2")
    $eppOk = ($ms -eq '0' -and $mt1 -eq '0' -and $mt2 -eq '0')
    $checks.Add((New-AuditCheckRow -Status $(if ($eppOk) { 'PASS' } else { 'WARN' }) -Domain 'INPUT' -Check 'Desktop Pointer Precision (EPP Off)' `
        -Detail ("Speed={0} T1={1} T2={2} (want 0/0/0)" -f $ms, $mt1, $mt2) `
        -FixHint $(if ($eppOk) { "Compliant - no action required." } else { "Click 3. APPLY BASELINE to disable Enhance Pointer Precision for 1:1 linear mouse input." })))

    # 4. USB Parent-Chain Hop Depth, Third-Party Bridge & Sibling Isolation
    $usbTree = @([HardslateLiteNative.UsbPciInterop]::ScanPresentUsbTree())
    $usbTargets = @(Get-SafeProp $usbCfg 'targets' @())
    if ($usbTargets.Count -gt 0) {
        foreach ($ut in $usbTargets) {
            $role = [string](Get-SafeProp $ut 'role' 'Peripheral')
            $pat  = [string](Get-SafeProp $ut 'vidPidMatch' '')
            $maxH = [int](Get-SafeProp $ut 'maxHopDepth' 1)
            $hit  = $usbTree | Where-Object { $_.InstanceId -match [regex]::Escape($pat) } | Select-Object -First 1
            if ($null -eq $hit) {
                $checks.Add((New-AuditCheckRow -Status 'INFO' -Domain 'USB' -Check ("USB Route ({0})" -f $role) -Detail ("Device '{0}' not currently connected" -f $pat)))
            } else {
                $routeOk = ($hit.HopDepth -le $maxH) -and (-not $hit.HasThirdPartyBridge)
                $sibs = @($usbTree | Where-Object { $_.InstanceId -ne $hit.InstanceId -and $_.ImmediateParentId -eq $hit.ImmediateParentId -and -not $_.IsHub })
                $sibWarn = (-not $hit.IsDirectRootPort -and $sibs.Count -gt 0)
                $uSt = if ($routeOk -and -not $sibWarn) { 'PASS' } else { 'WARN' }
                $checks.Add((New-AuditCheckRow -Status $uSt -Domain 'USB' -Check ("USB Route ({0})" -f $role) `
                    -Detail ("{0} | Hops={1} (max {2}) | {3} | Root='{4}'{5}" -f $hit.DisplayName, $hit.HopDepth, $maxH, $hit.LocationInfo, $hit.RootControllerName, $(if ($hit.HasThirdPartyBridge) { " | WARN: " + $hit.BridgeWarning } else { "" })) `
                    -FixHint $(if ($uSt -eq 'PASS') { "Compliant - no action required." } else { "Move peripheral to a direct rear motherboard xHCI port (avoid monitor hubs, front panel splitters, and third-party USB bridges)." })))
            }
        }
    } else {
        $hidDevs = @($usbTree | Where-Object { ($_.IsMouse -or $_.IsKeyboard -or $_.IsWirelessReceiver) -and -not $_.IsHub })
        foreach ($m in $hidDevs) {
            $mOk = $m.IsDirectRootPort -and (-not $m.HasThirdPartyBridge)
            $roleTitle = if ($m.IsWirelessReceiver) { "Wireless Receiver USB Route" }
                         elseif ($m.IsKeyboard -and -not $m.IsMouse) { "Keyboard USB Route" }
                         elseif ($m.IsKeyboard -and $m.IsMouse) { "Keyboard / HID USB Route" }
                         else { "Mouse USB Route" }
            $checks.Add((New-AuditCheckRow -Status $(if ($mOk) { 'PASS' } else { 'WARN' }) -Domain 'USB' -Check $roleTitle `
                -Detail ("{0} | {1}-hop ({2}) | Controller='{3}'{4}" -f $m.DisplayName, $m.HopDepth, $m.LocationInfo, $m.RootControllerName, $(if (-not $mOk) { ' - Move to direct rear motherboard CPU/chipset port' } else { '' })) `
                -FixHint $(if ($mOk) { "Compliant - no action required." } else { "Plug receiver/mouse/keyboard directly into a rear motherboard xHCI root port instead of a daisy-chained hub." })))
        }
        $usbAud = @($usbTree | Where-Object { $_.IsAudio })
        foreach ($ua in $usbAud) {
            $sharedWithMouse = @($hidDevs | Where-Object { -not $ua.IsDirectRootPort -and $_.ImmediateParentId -eq $ua.ImmediateParentId }).Count -gt 0
            $aSt = if (-not $sharedWithMouse -and -not $ua.HasThirdPartyBridge) { 'PASS' } else { 'WARN' }
            $checks.Add((New-AuditCheckRow -Status $aSt -Domain 'USB' -Check 'USB Audio DAC Isolation' `
                -Detail ("{0} | {1}-hop ({2}) | SharedSecondaryHubWithMouse={3}" -f $ua.DisplayName, $ua.HopDepth, $ua.LocationInfo, $sharedWithMouse) `
                -FixHint $(if ($aSt -eq 'PASS') { "Compliant - no action required." } else { "Separate USB audio DAC from secondary hubs shared with high-polling mice to prevent isochronous USB microframe jitter." })))
        }
    }

    # 5. PCIe MSI-X & Explicit Core-Safe IRQ Pinning + Multi-Queue NVMe Guard
    $pinEnabled = [bool](Get-SafeProp $irqCfg 'enableGpuAndXhciPinning' $false)
    $gpuMatch   = [string](Get-SafeProp $irqCfg 'gpuPciMatch' '')
    $xhciMatch  = [string](Get-SafeProp $irqCfg 'xhciPciMatch' '')
    $wantGpuM   = ConvertFrom-HexUInt64 -Hex ([string](Get-SafeProp $irqCfg 'gpuIrqMaskHex' '0x0'))
    $wantXhciM  = ConvertFrom-HexUInt64 -Hex ([string](Get-SafeProp $irqCfg 'xhciIrqMaskHex' '0x0'))

    if (-not [string]::IsNullOrWhiteSpace($gpuMatch)) {
        $gp = $pciNodes | Where-Object { $_.InstanceId -match [regex]::Escape($gpuMatch) } | Select-Object -First 1
        if ($null -ne $gp) {
            $msiOk = ($gp.MsiEnabledReg -eq 1)
            $pinOk = (-not $pinEnabled) -or ($gp.IrqPolicyReg -eq 4 -and $gp.IrqMaskReg -eq $wantGpuM)
            $st = if ($msiOk -and $pinOk) { 'PASS' } else { 'WARN' }
            $checks.Add((New-AuditCheckRow -Status $st -Domain 'PCIE IRQ' -Check 'GPU MSI & Core Affinity' `
                -Detail ("{0} | MSI={1} | Policy={2} | Mask={3}{4}" -f $gp.FriendlyName, $gp.MsiEnabledReg, $gp.IrqPolicyReg, $gp.IrqMaskHex, $(if ($pinEnabled) { (" (want 0x{0:X})" -f $wantGpuM) } else { "" })) `
                -FixHint $(if ($st -eq 'PASS') { "Compliant - no action required." } else { "Click 3. APPLY BASELINE as Administrator and reboot to enable MSI mode and non-CPU0 GPU interrupt affinity." })))
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($xhciMatch)) {
        $xp = $pciNodes | Where-Object { $_.InstanceId -match [regex]::Escape($xhciMatch) } | Select-Object -First 1
        if ($null -ne $xp) {
            $msiOk = ($xp.MsiEnabledReg -eq 1)
            $pinOk = (-not $pinEnabled) -or ($xp.IrqPolicyReg -eq 4 -and $xp.IrqMaskReg -eq $wantXhciM)
            $st = if ($msiOk -and $pinOk) { 'PASS' } else { 'WARN' }
            $checks.Add((New-AuditCheckRow -Status $st -Domain 'PCIE IRQ' -Check 'Primary xHCI USB MSI & Core Affinity' `
                -Detail ("{0} | MSI={1} | Policy={2} | Mask={3}{4}" -f $xp.FriendlyName, $xp.MsiEnabledReg, $xp.IrqPolicyReg, $xp.IrqMaskHex, $(if ($pinEnabled) { (" (want 0x{0:X})" -f $wantXhciM) } else { "" })) `
                -FixHint $(if ($st -eq 'PASS') { "Compliant - no action required." } else { "Click 3. APPLY BASELINE as Administrator and reboot to enable MSI mode and dedicated xHCI USB interrupt affinity." })))
        }
    }

    $nvmes = @($pciNodes | Where-Object { $_.DeviceClass -eq 'SCSIAdapter' -and $_.Service -match 'stornvme|nvme' })
    if ($nvmes.Count -gt 0) {
        $choked = @($nvmes | Where-Object { $_.IrqPolicyReg -eq 4 })
        $checks.Add((New-AuditCheckRow -Status $(if ($choked.Count -eq 0) { 'PASS' } else { 'WARN' }) -Domain 'STORAGE' -Check 'NVMe Native Multi-Queue MSI-X' `
            -Detail $(if ($choked.Count -eq 0) { ("Intact across {0} NVMe controller(s) (zero single-core choke)" -f $nvmes.Count) } else { "WARN: NVMe forced onto single-core affinity override" }) `
            -FixHint $(if ($choked.Count -eq 0) { "Compliant - no action required." } else { "Click 3. APPLY BASELINE as Administrator and reboot to clear single-core affinity choke from multi-queue NVMe controllers." })))
    }

    # 6. Network Adapter Properties & Wi-Fi Guard
    $nics = @(Scan-NicClassRegistry)
    $upNics = @($nics | Where-Object { $_.linkStatus -eq 'Up' })
    $upWifi = @($upNics | Where-Object { $_.isWireless })
    $upEth  = @($upNics | Where-Object { -not $_.isWireless })

    if ($upEth.Count -eq 0 -and $upWifi.Count -gt 0) {
        $checks.Add((New-AuditCheckRow -Status 'WARN' -Domain 'NETWORK' -Check 'Physical Transport Medium' `
            -Detail ("Active connection is Wi-Fi ('{0}') - switch to wired Ethernet for CS2 subtick determinism" -f $upWifi[0].driverDesc) `
            -FixHint "Connect a wired Ethernet cable to eliminate Wi-Fi airtime contention and CS2 subtick packet jitter."))
    } else {
        $nicMatch = [string](Get-SafeProp $netCfg 'adapterMatch' '')
        $targetNic = if (-not [string]::IsNullOrWhiteSpace($nicMatch)) {
            $nics | Where-Object { $_.driverDesc -match [regex]::Escape($nicMatch) -or $_.matchingDeviceId -match [regex]::Escape($nicMatch) } | Select-Object -First 1
        } else { $upEth | Select-Object -First 1 }

        if ($null -ne $targetNic) {
            $desProps = Get-SafeProp $netCfg 'desiredProperties'
            $drifts = New-Object System.Collections.Generic.List[string]
            $okPairs = New-Object System.Collections.Generic.List[string]
            if ($null -ne $desProps) {
                foreach ($p in $desProps.PSObject.Properties) {
                    if ($targetNic.currentProperties.Contains($p.Name)) {
                        $curVal = [string]$targetNic.currentProperties[$p.Name]
                        $wantVal = [string]$p.Value
                        if ($curVal -ne $wantVal) {
                            $drifts.Add(("{0}={1}(want {2})" -f $p.Name, $curVal, $wantVal))
                        } else {
                            $okPairs.Add(("{0}={1}" -f $p.Name, $curVal))
                        }
                    }
                }
            }
            $nSt = if ($drifts.Count -eq 0) { 'PASS' } else { 'WARN' }
            $nDet = if ($drifts.Count -gt 0) {
                "{0} | Drift: {1}" -f $targetNic.driverDesc, ($drifts -join ', ')
            } else {
                "{0} ({1}) | {2}" -f $targetNic.driverDesc, $targetNic.linkSpeed, (($okPairs | Select-Object -First 6) -join ' ')
            }
            $checks.Add((New-AuditCheckRow -Status $nSt -Domain 'NETWORK' -Check 'Ethernet Subtick & EEE/Coalescing' -Detail $nDet `
                -FixHint $(if ($nSt -eq 'PASS') { "Compliant - no action required." } else { "Click 3. APPLY BASELINE as Administrator to disable Energy-Efficient Ethernet (EEE), Green Ethernet, and NIC power-saving states." })))
        }
    }

    # 7. Display Refresh Rate & Multi-Monitor Mode
    $activeDisps = @([HardslateLiteNative.DisplayInterop]::GetDisplays($true))
    $dispMode    = [string](Get-SafeProp $dispCfg 'mode' 'SharedPrimary')
    $monMatch    = [string](Get-SafeProp $dispCfg 'matchMonitorMatch' '')
    $targetHz    = [int](Get-SafeProp $dispCfg 'targetRefreshHz' 144)
    $matchDisp   = if (-not [string]::IsNullOrWhiteSpace($monMatch)) {
        $activeDisps | Where-Object { $_.FriendlyName -match [regex]::Escape($monMatch) } | Select-Object -First 1
    } else {
        $activeDisps | Sort-Object ActiveRefreshHz -Descending | Select-Object -First 1
    }

    if ($dispMode -eq 'DedicatedSwap' -and -not $isMatchActive -and $null -eq $matchDisp) {
        $checks.Add((New-AuditCheckRow -Status 'INFO' -Domain 'DISPLAY' -Check 'Display Routing (Work Desk)' `
            -Detail ("{0} work display(s) active | Dedicated '{1}' ({2}Hz) arms on MATCH MODE" -f $activeDisps.Count, $monMatch, $targetHz)))
    } elseif ($null -ne $matchDisp) {
        $hzOk = ($matchDisp.ActiveRefreshHz -ge ($targetHz - 1.5))
        $secWarn = ($isMatchActive -and [bool](Get-SafeProp $dispCfg 'detachSecondariesInMatch' $false) -and $activeDisps.Count -gt 1)
        $dSt = if ($hzOk -and -not $secWarn) { 'PASS' } else { 'WARN' }
        $checks.Add((New-AuditCheckRow -Status $dSt -Domain 'DISPLAY' -Check 'Primary Display Refresh Rate' `
            -Detail ("{0} ({1}x{2} @ {3} Hz, target {4} Hz) | ActiveDisplays={5}" -f $matchDisp.FriendlyName, $matchDisp.Width, $matchDisp.Height, $matchDisp.ActiveRefreshHz, $targetHz, $activeDisps.Count) `
            -FixHint $(if ($dSt -eq 'PASS') { "Compliant - no action required." } else { "Click MATCH MODE (or set Windows Display Advanced Settings to maximum native refresh rate) before launching CS2." })))
    }

    # 8. CoreAudio 48 kHz / SysFxOff / Split-Role / Virtual APO
    $eps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $wantRate = [int](Get-SafeProp $audCfg 'sampleRateHz' 48000)
    $renMatch = [string](Get-SafeProp $audCfg 'renderMatch' '')
    $renEp = if (-not [string]::IsNullOrWhiteSpace($renMatch)) {
        $eps | Where-Object { $_.Flow -eq 'Render' -and $_.FriendlyName -match [regex]::Escape($renMatch) } | Select-Object -First 1
    } else {
        $eps | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultMultimedia } | Select-Object -First 1
    }
    if ($null -ne $renEp) {
        $rOk = ($renEp.SampleRateHz -eq $wantRate) -and ($renEp.DisableSysFx -eq 1)
        $splitWarn = ($renEp.IsDefaultMultimedia -ne $renEp.IsDefaultCommunications)
        $aSt = if ($rOk -and -not $splitWarn) { 'PASS' } else { 'WARN' }
        $checks.Add((New-AuditCheckRow -Status $aSt -Domain 'AUDIO' -Check 'CoreAudio Render Endpoint' `
            -Detail ("{0} | {1}Hz/{2}bit | SysFxOff={3}{4}" -f $renEp.FriendlyName, $renEp.SampleRateHz, $renEp.BitsPerSample, ($renEp.DisableSysFx -eq 1), $(if ($splitWarn) { ' | WARN: Multimedia != Comm default' } else { '' })) `
            -FixHint $(if ($aSt -eq 'PASS') { "Compliant - no action required." } else { "Click 3. APPLY BASELINE to lock 48000 Hz / 24-bit format with Audio Enhancements disabled (SysFxOff=1) and unify Default Multimedia/Communications device." })))
    }

    $vApos = @(Scan-VirtualAudioSoftware -Endpoints $eps)
    $checks.Add((New-AuditCheckRow -Status $(if ($vApos.Count -eq 0) { 'PASS' } else { 'WARN' }) -Domain 'AUDIO' -Check 'Zero Virtual Audio DSP / Surround Bloat' `
        -Detail $(if ($vApos.Count -eq 0) { 'Clean direct WASAPI path (zero virtual surround APOs)' } else { ("Detected: " + ($vApos -join ', ')) }) `
        -FixHint $(if ($vApos.Count -eq 0) { "Compliant - no action required." } else { "Bypass virtual surround/DSP mixers (Sonar, Nahimic, Voicemeeter, Spatial APOs) and select your physical DAC/headset directly for CS2 HRTF." })))

    # Kernel MMCSS & Timer Isolation
    $netThrot = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "NetworkThrottlingIndex"
    $sysResp  = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "SystemResponsiveness"
    $gmPrio   = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "Priority"
    $gmCat    = [string](Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "Scheduling Category")
    $throtOk  = ($null -ne $netThrot -and ([BitConverter]::ToUInt32([BitConverter]::GetBytes([int64]$netThrot), 0) -eq [int64]4294967295))
    $mmcssOk  = $throtOk -and ($sysResp -eq 20) -and ($gmPrio -eq 2) -and ($gmCat -eq 'Medium')
    $checks.Add((New-AuditCheckRow -Status $(if ($mmcssOk) { 'PASS' } else { 'WARN' }) -Domain 'KERNEL' -Check 'Safe MMCSS & NDIS Packet Unthrottling' `
        -Detail ("NetThrottle={0} | SysResp={1}% (want 20%) | Games={2}/{3} (want Medium/2)" -f $(if ($throtOk) { '0xFFFFFFFF' } else { $netThrot }), $sysResp, $gmCat, $gmPrio) `
        -FixHint $(if ($mmcssOk) { "Compliant - no action required." } else { "Click 3. APPLY BASELINE as Administrator to set NetworkThrottlingIndex=0xFFFFFFFF, SystemResponsiveness=20%, and Games MMCSS Priority=2 (Medium)." })))

    $globTmr = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "GlobalTimerResolutionRequests"
    $serTmr  = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "SerializeTimerExpiration"
    $tmrOk   = ($null -eq $globTmr -or [int]$globTmr -eq 0) -and ($null -eq $serTmr -or [int]$serTmr -eq 0)
    $checks.Add((New-AuditCheckRow -Status $(if ($tmrOk) { 'PASS' } else { 'WARN' }) -Domain 'KERNEL' -Check 'Win11 Per-Process Timer Isolation' `
        -Detail ("GlobalTimerResolutionRequests={0} | SerializeTimerExpiration={1} (want 0/unset)" -f $(if ($null -ne $globTmr) { $globTmr } else { 0 }), $(if ($null -ne $serTmr) { $serTmr } else { 0 })) `
        -FixHint $(if ($tmrOk) { "Compliant - no action required." } else { "Click 3. APPLY BASELINE as Administrator and reboot to clear GlobalTimerResolutionRequests=1 and SerializeTimerExpiration overrides." })))

    # BCD Hardware Timer Posture (Evaluated when Elevated or via Synthetic Intake)
    $bcdPosture = $null
    $synFaceit  = Get-SafeProp $SyntheticIntake 'faceitSecurity'
    if ($null -ne $SyntheticIntake) {
        $synBcdObj = Get-SafeProp $SyntheticIntake 'bcdTimerPosture'
        $synRawBcd = [string](Get-SafeProp $SyntheticIntake 'rawBcdText' '')
        if ($null -ne $synBcdObj) {
            $bcdPosture = $synBcdObj
        } elseif (-not [string]::IsNullOrWhiteSpace($synRawBcd) -and ($null -ne (Get-Command -Name 'Get-HardslateBcdTimerPosture' -ErrorAction SilentlyContinue))) {
            $bcdPosture = Get-HardslateBcdTimerPosture -RawBcdText $synRawBcd
        }
    } elseif ($null -ne (Get-Command -Name 'Get-HardslateBcdTimerPosture' -ErrorAction SilentlyContinue)) {
        $bcdPosture = Get-HardslateBcdTimerPosture
    }

    if ($null -ne $bcdPosture -and [bool](Get-SafeProp $bcdPosture 'Evaluated' $false)) {
        $usePlatClk = [bool](Get-SafeProp $bcdPosture 'UsePlatformClock' $false)
        $dynTickVal = [string](Get-SafeProp $bcdPosture 'DisableDynamicTick' 'Default')
        $tscSyncVal = [string](Get-SafeProp $bcdPosture 'TscSyncPolicy' 'Default')
        $bcdTmrSt   = if ($usePlatClk) { 'FAIL' } else { 'PASS' }
        $bcdTmrHint = if ($usePlatClk) {
            "Run bcdedit /deletevalue useplatformclock as Admin and reboot to restore invariant TSC."
        } else {
            "Compliant - no action required."
        }
        $checks.Add((New-AuditCheckRow -Status $bcdTmrSt -Domain 'KERNEL' -Check 'BCD Hardware Timer Source (Invariant TSC)' `
            -Detail ("useplatformclock={0} | disabledynamictick={1} | tscsyncpolicy={2}" -f $(if ($usePlatClk) { 'Yes (HPET Forced)' } else { 'Off (Invariant TSC)' }), $dynTickVal, $tscSyncVal) `
            -FixHint $bcdTmrHint))
    }

    # FACEIT AC Security Posture (Read-Only, surfaces WARN when HVCI is off)
    if ($null -ne $synFaceit) {
        $sbOk     = [bool](Get-SafeProp $synFaceit 'secureBootEnabled' $false)
        $tpm      = if ([string](Get-SafeProp $synFaceit 'tpmVersionTbs' '') -match '^2') { 2 } else { 0 }
        $testSign = [bool](Get-SafeProp $synFaceit 'testSigningActive' $false)
        $hvciOn   = [bool](Get-SafeProp $synFaceit 'hvciActive' $false)
        $dmaOn    = ([int](Get-SafeProp $synFaceit 'kernelDmaGuard' 0) -gt 0)
    } else {
        $sb  = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State" -Name "UEFISecureBootEnabled"
        $tpm = [HardslateLiteNative.SiliconInterop]::QueryTpmVersionTbs()
        $ci  = [HardslateLiteNative.SiliconInterop]::QueryCodeIntegrityOptions()
        $dma = [HardslateLiteNative.SiliconInterop]::QueryKernelDmaGuard()
        $sbOk     = ($sb -eq 1)
        $testSign = ($ci -ge 0 -and (($ci -band 0x0002) -ne 0))
        $hvciOn   = ($ci -ge 0 -and (($ci -band 0x0400) -ne 0 -or ($ci -band 0x0800) -ne 0))
        $dmaOn    = ($dma -gt 0)
    }
    if ($null -ne $bcdPosture -and [bool](Get-SafeProp $bcdPosture 'Evaluated' $false)) {
        if ([bool](Get-SafeProp $bcdPosture 'TestSigning' $false) -or [bool](Get-SafeProp $bcdPosture 'NoIntegrityChecks' $false)) {
            $testSign = $true
        }
    }
    $acCoreOk = $sbOk -and ($tpm -ge 2) -and (-not $testSign)
    $acSt = if (-not $acCoreOk) { 'FAIL' } elseif (-not $hvciOn) { 'WARN' } else { 'PASS' }
    $acHint = if (-not $acCoreOk) {
        "Enable UEFI Secure Boot and TPM 2.0 in BIOS and disable BCD testsigning for FACEIT Anti-Cheat compliance."
    } elseif (-not $hvciOn) {
        "Secure Boot and TPM 2.0 are active, but Memory Integrity (HVCI) is off. Enable Core Isolation > Memory Integrity in Windows Security and reboot for full FACEIT Anti-Cheat readiness."
    } else {
        "Compliant - no action required."
    }
    $checks.Add((New-AuditCheckRow -Status $acSt -Domain 'FACEIT AC' -Check 'Secure Boot, TPM 2.0 & Code Integrity' `
        -Detail ("SecureBoot={0} | TPM={1}.0 | TestSigning={2} | HVCI={3} | DmaGuard={4}" -f $sbOk, $tpm, $testSign, $hvciOn, $dmaOn) `
        -FixHint $acHint))

    # Multi-Drive CS2 Config, Launch Options, Multi-Action Bind & Video Sync Check
    $synCs2  = Get-SafeProp $SyntheticIntake 'cs2'
    $steam   = Resolve-SteamAndCs2Discovery
    $hasCs2  = if ($null -ne $synCs2) { [bool](Get-SafeProp $synCs2 'cs2Installed' $false) } else { (-not [string]::IsNullOrWhiteSpace($steam.Cs2InstallDir)) }
    $cvarMap = $null

    $vdfState = if ($null -ne $synCs2 -and $null -ne (Get-SafeProp $synCs2 'launchAndOverlay')) {
        Get-SafeProp $synCs2 'launchAndOverlay'
    } else {
        Parse-SteamCs2LaunchAndOverlay -LocalConfigVdfPath $steam.LocalConfigVdf
    }

    if (-not $hasCs2 -and -not [bool](Get-SafeProp $vdfState 'exists' $false)) {
        $checks.Add((New-AuditCheckRow -Status 'INFO' -Domain 'CS2' -Check 'CS2 Multi-Drive Discovery' -Detail 'Counter-Strike 2 installation not detected'))
    } else {
        $cs2Tracked = Resolve-HardslateCs2TrackedFiles -SteamInfo $steam
        if ($hasCs2 -and -not [string]::IsNullOrWhiteSpace($cs2Tracked.AutoexecPath)) {
            $aeExists = [System.IO.File]::Exists($cs2Tracked.AutoexecPath)
            $aeRaw = if ($aeExists) { Read-HardslateUtf8File -Path $cs2Tracked.AutoexecPath } else { "" }
            $isReadOnly = if ($aeExists) { (([System.IO.File]::GetAttributes($cs2Tracked.AutoexecPath) -band [System.IO.FileAttributes]::ReadOnly) -ne 0) } else { $false }
            $hasEngineBlock = ($aeRaw -match '(?m)^\s*// >>> HARDSLATE-ENGINE-BEGIN\s*$') -and ($aeRaw -match '(?m)^\s*// <<< HARDSLATE-ENGINE-END\s*$')
            $badSleep = ($aeRaw -match '(?mi)^\s*engine_low_latency_sleep_after_client_tick\s+"?(1|true)"?(?:\s|//|$)')
            $manageOptIn = [bool](Get-SafeProp $cs2Cfg 'manageAutoexec' $false)

            $cSt = if ($badSleep -or ($aeExists -and $isReadOnly) -or ($manageOptIn -and (-not $hasEngineBlock))) { 'WARN' } else { 'PASS' }
            $cHint = if ($cSt -eq 'PASS') {
                "Compliant - no action required."
            } elseif ($badSleep) {
                "Remove engine_low_latency_sleep_after_client_tick true/1 from autoexec.cfg (or enable the opt-in HARDSLATE engine block in 3. APPLY BASELINE)."
            } elseif ($aeExists -and $isReadOnly) {
                "Clear the Read-Only file attribute on autoexec.cfg so CS2 and optional engine block updates are not blocked."
            } else {
                "Opt-in CS2 engine block is enabled; click 3. APPLY BASELINE to append the 4-line HARDSLATE-ENGINE block while preserving all existing player lines."
            }
            $checks.Add((New-AuditCheckRow -Status $cSt -Domain 'CS2' -Check 'CS2 Engine autoexec.cfg Posture' `
                -Detail ("Path='{0}' | OptIn={1} | Exists={2} | EngineBlock={3} | ReadOnly={4} | SafeReflexTick={5}" -f $cs2Tracked.AutoexecPath, $manageOptIn, $aeExists, $hasEngineBlock, $isReadOnly, (-not $badSleep)) `
                -FixHint $cHint))
        }

        if ([bool](Get-SafeProp $vdfState 'exists' $false)) {
            $rawLaunch = ([string](Get-SafeProp $vdfState 'launchOptions' '')).Trim()
            $ovApp     = [string](Get-SafeProp $vdfState 'overlayAppEnable' '')
            $ovGlob    = [string](Get-SafeProp $vdfState 'globalOverlay' '')
            $wantNoOv  = [bool](Get-SafeProp $cs2Cfg 'disableSteamOverlay' $true)

            $badLaunchFlags = New-Object System.Collections.Generic.List[string]
            foreach ($fm in [regex]::Matches($rawLaunch, '(?i)(?:^|\s)(-high|-threads|-processheap|-d3d9ex|-force-d3d11|\+mat_queue_mode)(?=\s|=|$)')) {
                $fl = $fm.Groups[1].Value.ToLowerInvariant()
                if (-not $badLaunchFlags.Contains($fl)) { $badLaunchFlags.Add($fl) }
            }
            $overlayOff  = ($ovApp -eq '0' -or $ovGlob -eq '0')
            $overlayWarn = ($wantNoOv -and (-not $overlayOff))
            $loOk        = ($badLaunchFlags.Count -eq 0 -and (-not $overlayWarn))

            $loIssues = New-Object System.Collections.Generic.List[string]
            $loHints  = New-Object System.Collections.Generic.List[string]
            if ($badLaunchFlags.Count -gt 0) {
                $loIssues.Add(("Legacy flags: " + ($badLaunchFlags -join ' ')))
                $loHints.Add(("Remove deprecated CS:GO launch flags ({0}) from Steam > CS2 > Properties > Launch Options (recommended: '{1}')." -f ($badLaunchFlags -join ', '), [string](Get-SafeProp $cs2Cfg 'launchOptions' '-novid +exec autoexec.cfg')))
            }
            if ($overlayWarn) {
                $loIssues.Add("Steam Overlay active")
                $loHints.Add("Disable 'Enable the Steam Overlay while in-game' in Steam > CS2 > Properties to eliminate Present hook latency.")
            }

            $dispLo = if ([string]::IsNullOrWhiteSpace($rawLaunch)) { '(empty)' } else { $rawLaunch }
            $checks.Add((New-AuditCheckRow -Status $(if ($loOk) { 'PASS' } else { 'WARN' }) -Domain 'CS2' -Check 'Steam Launch Options & Overlay' `
                -Detail ("LaunchOptions='{0}' | SteamOverlay={1}{2}" -f $dispLo, $(if ($overlayOff) { 'Disabled' } else { 'Active' }), $(if ($loIssues.Count -gt 0) { ' | WARN: ' + ($loIssues -join '; ') } else { '' })) `
                -FixHint $(if ($loOk) { "Compliant - no action required." } else { ($loHints -join ' ') })))
        }

        $cvarMap = if ($null -ne $synCs2 -and $null -ne (Get-SafeProp $synCs2 'existingCvars')) {
            Get-SafeProp $synCs2 'existingCvars'
        } else {
            Parse-ExistingCs2Cvars -CandidateFiles @($cs2Tracked.UserConvarsVcfgPath, $cs2Tracked.AutoexecPath, $cs2Tracked.PrefsPath)
        }
        $hasIllegalBind = [bool](Get-SafeProp $cvarMap '_hasIllegalMultiActionJumpthrow' $false)
        if (-not $hasIllegalBind -and $null -eq $synCs2) {
            foreach ($cfgCand in @($steam.AutoexecPath, $steam.PrefsPath)) {
                if (-not [string]::IsNullOrWhiteSpace($cfgCand) -and [System.IO.File]::Exists($cfgCand)) {
                    $rawCfg = Read-HardslateUtf8File -Path $cfgCand
                    if ($rawCfg -match '(?mi)^\s*bind\s+\S+\s+"[^"\r\n]*;\s*[+-]?(jump|attack|throw)') {
                        $hasIllegalBind = $true
                        break
                    }
                }
            }
        }
        if ($hasCs2 -or $hasIllegalBind) {
            $checks.Add((New-AuditCheckRow -Status $(if ($hasIllegalBind) { 'WARN' } else { 'PASS' }) -Domain 'CS2' -Check 'CS2 Multi-Action Bind Compliance' `
                -Detail $(if ($hasIllegalBind) { 'WARN: Illegal multi-action semicolon jump/attack/throw bind detected in CS2 cfg' } else { 'Clean single-action CS2 cfg binds (zero multi-action jumpthrow macros)' }) `
                -FixHint $(if ($hasIllegalBind) { 'Remove multi-action semicolon jump/attack/throw binds from autoexec.cfg or hardslate_prefs.cfg to comply with Valve CS2 subtick and FACEIT rules.' } else { 'Compliant - no action required.' })))
        }

        $vid = if ($null -ne $synCs2 -and $null -ne (Get-SafeProp $synCs2 'videoSettings')) {
            Get-SafeProp $synCs2 'videoSettings'
        } else {
            Parse-Cs2VideoSettings -VideoTxtPath $steam.VideoTxtPath
        }
        $vidHasKeys = if ($vid -is [System.Collections.IDictionary]) { ($vid.Count -gt 0) } elseif ($null -ne $vid) { (@($vid.PSObject.Properties).Count -gt 0) } else { $false }
        if ($vidHasKeys) {
            $vsync   = [string](Get-SafeProp $vid 'setting.mat_vsync' '')
            $ll      = [string](Get-SafeProp $vid 'setting.r_low_latency' '')
            $fs      = [string](Get-SafeProp $vid 'setting.fullscreen' '')
            $vHzStr  = [string](Get-SafeProp $vid 'setting.refreshrate_numerator' '')
            $vDenStr = [string](Get-SafeProp $vid 'setting.refreshrate_denominator' '1')

            $vNum = 0.0; $vDen = 1.0
            $hasVidHz = [double]::TryParse($vHzStr, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$vNum)
            if (-not [double]::TryParse($vDenStr, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$vDen) -or $vDen -le 0.0) {
                $vDen = 1.0
            }
            $effVidHz = if ($hasVidHz -and $vNum -gt 0.0) { $vNum / $vDen } else { 0.0 }
            $fsOk     = ($fs -eq '1')
            $hzSyncOk = (-not $hasVidHz) -or ($effVidHz -ge ($targetHz - 2))
            $vsyncOk  = ($vsync -eq '0')
            $reflexOk = ($gpuVendor -ne 'NVIDIA' -or [string]::IsNullOrWhiteSpace($ll) -or $ll -in @('1', '2'))
            $vOk      = ($fsOk -and $hzSyncOk -and $vsyncOk -and $reflexOk)

            $vHints = New-Object System.Collections.Generic.List[string]
            if (-not $fsOk)     { $vHints.Add("Set CS2 Display Mode to Fullscreen (setting.fullscreen 1) for direct Independent Flip.") }
            if (-not $hzSyncOk) { $vHints.Add(("Set CS2 Refresh Rate to {0} Hz (currently {1} Hz in cs2_video.txt)." -f $targetHz, [Math]::Round($effVidHz))) }
            if (-not $vsyncOk -or -not $reflexOk) { $vHints.Add("Disable VSync (mat_vsync 0) and set NVIDIA Reflex Low Latency to Enabled or Enabled + Boost.") }

            $checks.Add((New-AuditCheckRow -Status $(if ($vOk) { 'PASS' } else { 'WARN' }) -Domain 'CS2' -Check 'cs2_video.txt Latency & VSync' `
                -Detail ("Fullscreen={0} (want 1) | VSync={1} (want 0) | LowLatency/Reflex={2} | ConfigHz={3} (target {4}Hz)" -f $(if ([string]::IsNullOrWhiteSpace($fs)) { 'Unset' } else { $fs }), $vsync, $(if ([string]::IsNullOrWhiteSpace($ll)) { 'Auto' } else { $ll }), $(if ($hasVidHz) { [Math]::Round($effVidHz) } else { $vHzStr }), $targetHz) `
                -FixHint $(if ($vOk) { "Compliant - no action required." } else { ($vHints -join ' ') })))
        }
    }

    # 9. Mouse Polling Rate, DPI Saturation & CS2 eDPI Kinematics
    $synMouseBench = Get-SafeProp $SyntheticIntake 'mouseBench'
    $kinCaptured   = $false
    $kinHz         = 0.0
    $kinDpi        = 0
    $kinJitter     = 0.0

    if ($null -ne $synMouseBench) {
        $kinCaptured = [bool](Get-SafeProp $synMouseBench 'captured' $false)
        $kinHz       = [double](Get-SafeProp $synMouseBench 'measuredSaturatedHz' 0.0)
        $kinDpi      = [int](Get-SafeProp $synMouseBench 'selectedDpi' 0)
        $kinJitter   = [double](Get-SafeProp $synMouseBench 'jitterStdDevUs' 0.0)
    } else {
        $liveBench = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
        if ($null -ne $liveBench -and [bool]$liveBench.Success) {
            $kinCaptured = $true
            $kinHz       = [double]$liveBench.SaturatedHz
            $kinDpi      = [int]$liveBench.MouseDpi
            $kinJitter   = [double]$liveBench.JitterStdDevUs
        }
    }

    $kinDispHz = 0.0
    $synDisps  = Get-SafeProp $SyntheticIntake 'displays'
    if ($null -ne $synDisps) {
        foreach ($sd in @($synDisps)) {
            $sdMax  = [double](Get-SafeProp $sd 'maxSupportedHz' 0.0)
            $sdAct  = [double](Get-SafeProp $sd 'activeRefreshHz' 0.0)
            $sdBest = if ($sdMax -gt 0.0) { $sdMax } else { $sdAct }
            if ($sdBest -gt $kinDispHz) { $kinDispHz = $sdBest }
        }
    } elseif ($null -ne $matchDisp) {
        $mdMax     = [double](Get-SafeProp $matchDisp 'MaxSupportedHz' 0.0)
        $mdAct     = [double](Get-SafeProp $matchDisp 'ActiveRefreshHz' 0.0)
        $kinDispHz = if ($mdMax -gt 0.0) { $mdMax } elseif ($mdAct -gt 0.0) { $mdAct } else { [double]$targetHz }
    } else {
        $kinDispHz = [double]$targetHz
    }

    $kinSens    = 0.0
    $kinCvarSrc = if ($null -ne $cvarMap) { $cvarMap } elseif ($null -ne $synCs2) { Get-SafeProp $synCs2 'existingCvars' } else { $null }
    if ($null -ne $kinCvarSrc) {
        $rawSens = ([string](Get-SafeProp $kinCvarSrc 'sensitivity' '')).Trim()
        $tmpSens = 0.0
        if (-not [string]::IsNullOrWhiteSpace($rawSens) -and
            [double]::TryParse($rawSens, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$tmpSens) -and
            $tmpSens -gt 0.0) {
            $kinSens = $tmpSens
        }
    }

    if ($kinCaptured -and $kinHz -gt 0.0) {
        $kinEval = Test-HardslateMouseKinematics `
            -MeasuredHz $kinHz `
            -SelectedDpi $kinDpi `
            -JitterStdDevUs $kinJitter `
            -DisplayHz $kinDispHz `
            -PhysicalCores ([int]$topo.PhysicalCores) `
            -Cs2Sensitivity $kinSens
        $checks.Add((New-AuditCheckRow -Status $kinEval.Status -Domain 'INPUT' -Check 'Mouse Polling & DPI Kinematics' `
            -Detail $kinEval.Detail -FixHint $kinEval.FixHint))
    } else {
        $unmDetail = "Not yet measured in this session - open POLL BENCH (3.0s), pick your mouse DPI, and swipe smoothly to audit true Hz, DPI saturation, USB jitter, and CS2 eDPI"
        if ($kinSens -gt 0.0) {
            $unmDetail = ("{0} (CS2 sensitivity={1})" -f $unmDetail, $kinSens)
        }
        $checks.Add((New-AuditCheckRow -Status 'INFO' -Domain 'INPUT' -Check 'Mouse Polling & DPI Kinematics' `
            -Detail $unmDetail `
            -FixHint "Click POLL BENCH in the top bar, select your actual mouse DPI, and run the 3.0s swirl capture before exporting intake so polling rate, DPI saturation, and CS2 eDPI are audited."))
    }

    $sw.Stop()
    $passCnt = @($checks | Where-Object { $_.Status -eq 'PASS' }).Count
    $warnCnt = @($checks | Where-Object { $_.Status -eq 'WARN' }).Count
    $failCnt = @($checks | Where-Object { $_.Status -eq 'FAIL' }).Count
    $infoCnt = @($checks | Where-Object { $_.Status -eq 'INFO' }).Count

    return [PSCustomObject]@{
        ElapsedMs       = [int]$sw.ElapsedMilliseconds
        ProfileId       = [string](Get-SafeProp $Profile 'profileId' 'auto')
        Codename        = [string](Get-SafeProp $Profile 'codename' 'AUTO')
        IsAutoScan      = $isAutoScanProfile
        MatchModeActive = $isMatchActive
        ArchClass       = $archClass
        CpuSummary      = (Format-CompactCpuLabel -RawCpuName $cpuName -MicrocodeHex $ucode)
        GpuSummary      = if ($gpuVendor -eq 'NVIDIA' -and $null -ne $nvml -and $nvml.Available) { ("{0}  |  PCIe x{1}" -f ($nvml.Name -replace '^NVIDIA GeForce\s+', 'GeForce '), $nvml.PcieLinkWidth) } elseif ($null -ne $gpuPci) { $gpuPci.FriendlyName } else { $gpuVendor }
        DisplaySummary  = if ($null -ne $matchDisp) { ("{0}  |  {1} Hz" -f $matchDisp.FriendlyName, [Math]::Round($matchDisp.ActiveRefreshHz)) } else { ("{0} display(s)" -f $activeDisps.Count) }
        AudioSummary    = if ($null -ne $renEp) { ("{0}  |  {1} kHz" -f ($renEp.FriendlyName -replace '^Headphones\s+\((.+)\)$', '$1'), [Math]::Round($renEp.SampleRateHz / 1000.0, 1)) } else { "No active output" }
        PassCount       = $passCnt
        WarnCount       = $warnCnt
        FailCount       = $failCnt
        InfoCount       = $infoCnt
        Checks          = $checks.ToArray()
    }
}

# ----------------------------------------------------------------------------
# Fail-Closed Pre-Mutation Snapshot Gate, Change Receipt & CS2 Engine Helpers
# ----------------------------------------------------------------------------
function Resolve-HardslateCs2TrackedFiles {
    param([object]$SteamInfo = $null)
    if ($null -eq $SteamInfo) {
        $SteamInfo = Resolve-SteamAndCs2Discovery
    }
    $cs2CfgDir = [string](Get-SafeProp $SteamInfo 'Cs2CfgDir' '')
    $autoexec  = [string](Get-SafeProp $SteamInfo 'AutoexecPath' '')
    if ([string]::IsNullOrWhiteSpace($autoexec) -and -not [string]::IsNullOrWhiteSpace($cs2CfgDir)) {
        $autoexec = [System.IO.Path]::Combine($cs2CfgDir, "autoexec.cfg")
    }
    $prefs = [string](Get-SafeProp $SteamInfo 'PrefsPath' '')
    if ([string]::IsNullOrWhiteSpace($prefs) -and -not [string]::IsNullOrWhiteSpace($cs2CfgDir)) {
        $prefs = [System.IO.Path]::Combine($cs2CfgDir, "hardslate_prefs.cfg")
    }
    $ud730 = [string](Get-SafeProp $SteamInfo 'Userdata730Cfg' '')
    $convarsVcfg = [string](Get-SafeProp $SteamInfo 'UserConvarsVcfgPath' '')
    if ([string]::IsNullOrWhiteSpace($convarsVcfg) -and -not [string]::IsNullOrWhiteSpace($ud730)) {
        $convarsVcfg = [System.IO.Path]::Combine($ud730, "cs2_user_convars_0_slot0.vcfg")
    }
    $keysVcfg = [string](Get-SafeProp $SteamInfo 'UserKeysVcfgPath' '')
    if ([string]::IsNullOrWhiteSpace($keysVcfg) -and -not [string]::IsNullOrWhiteSpace($ud730)) {
        $keysVcfg = [System.IO.Path]::Combine($ud730, "cs2_user_keys_0_slot0.vcfg")
    }
    $videoTxt = [string](Get-SafeProp $SteamInfo 'VideoTxtPath' '')
    if ([string]::IsNullOrWhiteSpace($videoTxt) -and -not [string]::IsNullOrWhiteSpace($ud730)) {
        $videoTxt = [System.IO.Path]::Combine($ud730, "cs2_video.txt")
    }

    return [PSCustomObject]@{
        Cs2CfgDir           = $cs2CfgDir
        Userdata730Cfg      = $ud730
        AutoexecPath        = $autoexec
        PrefsPath           = $prefs
        UserConvarsVcfgPath = $convarsVcfg
        UserKeysVcfgPath    = $keysVcfg
        VideoTxtPath        = $videoTxt
    }
}

function Get-HardslateBackupPaths {
    $appDir = if (-not [string]::IsNullOrWhiteSpace($env:HARDSLATE_LITE_HOME)) {
        $env:HARDSLATE_LITE_HOME
    } else {
        $script:HardslateLiteAppDir
    }
    $backupsDir = [System.IO.Path]::Combine($appDir, "backups")
    return [PSCustomObject]@{
        AppDir             = $appDir
        BackupsDir         = $backupsDir
        HistoryDir         = [System.IO.Path]::Combine($backupsDir, "history")
        GoldenSnapshotPath = [System.IO.Path]::Combine($backupsDir, "golden-original-snapshot.json")
        GoldenFilesDir     = [System.IO.Path]::Combine($backupsDir, "golden-files")
        LatestPointerPath  = [System.IO.Path]::Combine($backupsDir, "latest-snapshot.json")
        LegacySnapshotPath = [System.IO.Path]::Combine($backupsDir, "pre-enforce-snapshot.json")
        LastReceiptPath    = [System.IO.Path]::Combine($backupsDir, "last-changes-receipt.txt")
    }
}

function Get-HardslateFileSha256 {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not [System.IO.File]::Exists($Path)) {
        throw ("Cannot compute SHA-256 for missing file: {0}" -f $Path)
    }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs = $null
    try {
        $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $hashBytes = $sha.ComputeHash($fs)
        return ([System.BitConverter]::ToString($hashBytes) -replace '-', '').ToUpperInvariant()
    } finally {
        if ($null -ne $fs) { $fs.Dispose() }
        $sha.Dispose()
    }
}

function Write-HardslateUtf8FileAtomic {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content,
        [bool]$DisallowOverwrite = $false
    )
    if ($DisallowOverwrite -and [System.IO.File]::Exists($Path)) {
        throw ("Refusing to overwrite immutable file: {0}" -f $Path)
    }
    $parent = [System.IO.Path]::GetDirectoryName($Path)
    if (-not [string]::IsNullOrWhiteSpace($parent) -and -not [System.IO.Directory]::Exists($parent)) {
        $null = [System.IO.Directory]::CreateDirectory($parent)
    }
    $tmp = "{0}.tmp.{1}" -f $Path, [guid]::NewGuid().ToString("N").Substring(0, 8)
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    try {
        $expectedBytes = $utf8.GetBytes($Content)
        [System.IO.File]::WriteAllBytes($tmp, $expectedBytes)
        $writtenInfo = New-Object System.IO.FileInfo($tmp)
        if ($writtenInfo.Length -ne $expectedBytes.LongLength) {
            throw ("Atomic write length mismatch for '{0}' (expected {1}, got {2})." -f $Path, $expectedBytes.LongLength, $writtenInfo.Length)
        }
        if ([System.IO.File]::Exists($Path)) {
            if ($DisallowOverwrite) {
                throw ("Refusing to overwrite immutable file: {0}" -f $Path)
            }
            [System.IO.File]::Delete($Path)
        }
        [System.IO.File]::Move($tmp, $Path)
    } catch {
        if ([System.IO.File]::Exists($tmp)) {
            try { [System.IO.File]::Delete($tmp) } catch {}
        }
        throw
    }
}

function Copy-HardslateFileVerbatimVerified {
    param(
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string]$DestPath,
        [bool]$DisallowOverwrite = $false
    )
    if (-not [System.IO.File]::Exists($SourcePath)) {
        throw ("Verbatim archive source file not found: {0}" -f $SourcePath)
    }
    if ($DisallowOverwrite -and [System.IO.File]::Exists($DestPath)) {
        throw ("Refusing to overwrite immutable archived file: {0}" -f $DestPath)
    }
    $srcSha = Get-HardslateFileSha256 -Path $SourcePath
    $srcBytes = [System.IO.File]::ReadAllBytes($SourcePath)

    $parent = [System.IO.Path]::GetDirectoryName($DestPath)
    if (-not [string]::IsNullOrWhiteSpace($parent) -and -not [System.IO.Directory]::Exists($parent)) {
        $null = [System.IO.Directory]::CreateDirectory($parent)
    }
    $tmp = "{0}.tmp.{1}" -f $DestPath, [guid]::NewGuid().ToString("N").Substring(0, 8)
    try {
        [System.IO.File]::WriteAllBytes($tmp, $srcBytes)
        $tmpSha = Get-HardslateFileSha256 -Path $tmp
        if ($tmpSha -ne $srcSha) {
            throw ("Archive SHA-256 mismatch on staged copy of '{0}' (src={1}, dst={2})." -f $SourcePath, $srcSha, $tmpSha)
        }
        if ([System.IO.File]::Exists($DestPath)) {
            if ($DisallowOverwrite) {
                throw ("Refusing to overwrite immutable archived file: {0}" -f $DestPath)
            }
            $attr = [System.IO.File]::GetAttributes($DestPath)
            if (($attr -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                [System.IO.File]::SetAttributes($DestPath, ($attr -bxor [System.IO.FileAttributes]::ReadOnly))
            }
            [System.IO.File]::Delete($DestPath)
        }
        [System.IO.File]::Move($tmp, $DestPath)
        $dstSha = Get-HardslateFileSha256 -Path $DestPath
        if ($dstSha -ne $srcSha) {
            throw ("Archive SHA-256 verification failed after move for '{0}' (src={1}, dst={2})." -f $DestPath, $srcSha, $dstSha)
        }
        return [PSCustomObject]@{
            Sha256     = $dstSha
            ByteLength = [int64]$srcBytes.LongLength
        }
    } catch {
        if ([System.IO.File]::Exists($tmp)) {
            try { [System.IO.File]::Delete($tmp) } catch {}
        }
        throw
    }
}

function Capture-HardslateCs2FileSet {
    param(
        [Parameter(Mandatory = $true)][object]$Cs2Files,
        [Parameter(Mandatory = $true)][string]$ArchiveDir,
        [bool]$DisallowOverwrite = $false
    )
    if (-not [System.IO.Directory]::Exists($ArchiveDir)) {
        $null = [System.IO.Directory]::CreateDirectory($ArchiveDir)
    }
    $specs = @(
        @{ Key = 'autoexec';         FileName = 'autoexec.cfg';                   SourcePath = $Cs2Files.AutoexecPath },
        @{ Key = 'hardslate_prefs';  FileName = 'hardslate_prefs.cfg';            SourcePath = $Cs2Files.PrefsPath },
        @{ Key = 'cs2_user_convars'; FileName = 'cs2_user_convars_0_slot0.vcfg';  SourcePath = $Cs2Files.UserConvarsVcfgPath },
        @{ Key = 'cs2_user_keys';    FileName = 'cs2_user_keys_0_slot0.vcfg';     SourcePath = $Cs2Files.UserKeysVcfgPath },
        @{ Key = 'cs2_video';        FileName = 'cs2_video.txt';                  SourcePath = $Cs2Files.VideoTxtPath }
    )

    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($sp in $specs) {
        $src = [string]$sp.SourcePath
        $exists = (-not [string]::IsNullOrWhiteSpace($src)) -and ([System.IO.File]::Exists($src))
        if ($exists) {
            $dst = [System.IO.Path]::Combine($ArchiveDir, $sp.FileName)
            $copyRes = Copy-HardslateFileVerbatimVerified -SourcePath $src -DestPath $dst -DisallowOverwrite $DisallowOverwrite
            $wasRo = (([System.IO.File]::GetAttributes($src) -band [System.IO.FileAttributes]::ReadOnly) -ne 0)
            $entries.Add([ordered]@{
                key           = $sp.Key
                sourcePath    = $src
                existedBefore = $true
                archivePath   = $dst
                sha256        = $copyRes.Sha256
                byteLength    = $copyRes.ByteLength
                wasReadOnly   = $wasRo
            })
        } else {
            $entries.Add([ordered]@{
                key           = $sp.Key
                sourcePath    = $src
                existedBefore = $false
                archivePath   = ""
                sha256        = ""
                byteLength    = [int64]0
                wasReadOnly   = $false
            })
        }
    }
    return $entries.ToArray()
}

function Test-HardslateSnapshotIntegrity {
    param(
        [Parameter(Mandatory = $true)][string]$SnapshotPath,
        [bool]$VerifyAgainstLiveSource = $false
    )
    if ([string]::IsNullOrWhiteSpace($SnapshotPath) -or -not [System.IO.File]::Exists($SnapshotPath)) {
        throw ("Snapshot file missing: {0}" -f $SnapshotPath)
    }
    $raw = Read-HardslateUtf8File -Path $SnapshotPath
    if ([string]::IsNullOrWhiteSpace($raw)) {
        throw ("Snapshot file is empty: {0}" -f $SnapshotPath)
    }
    $parsed = $null
    try {
        $parsed = $raw | ConvertFrom-Json
    } catch {
        throw ("Snapshot JSON parse failure in '{0}': {1}" -f $SnapshotPath, $_.Exception.Message)
    }
    if ($null -eq $parsed -or [string]::IsNullOrWhiteSpace([string](Get-SafeProp $parsed 'schemaVersion' '')) -or
        [string]::IsNullOrWhiteSpace([string](Get-SafeProp $parsed 'capturedUtc' '')) -or
        $null -eq (Get-SafeProp $parsed 'registry')) {
        throw ("Snapshot JSON missing required metadata fields: {0}" -f $SnapshotPath)
    }

    $cs2Entries = @(Get-SafeProp $parsed 'cs2Files' @())
    foreach ($entry in $cs2Entries) {
        if (-not [bool](Get-SafeProp $entry 'existedBefore' $false)) { continue }
        $archPath = [string](Get-SafeProp $entry 'archivePath' '')
        $wantSha  = ([string](Get-SafeProp $entry 'sha256' '')).ToUpperInvariant()
        $srcPath  = [string](Get-SafeProp $entry 'sourcePath' '')
        if ([string]::IsNullOrWhiteSpace($archPath) -or -not [System.IO.File]::Exists($archPath)) {
            throw ("Archived CS2 file missing for key '{0}': {1}" -f (Get-SafeProp $entry 'key' '?'), $archPath)
        }
        $archSha = Get-HardslateFileSha256 -Path $archPath
        if ($archSha -ne $wantSha) {
            throw ("Archived CS2 file SHA-256 mismatch for '{0}' (expected {1}, got {2})." -f $archPath, $wantSha, $archSha)
        }
        if ($VerifyAgainstLiveSource -and -not [string]::IsNullOrWhiteSpace($srcPath) -and [System.IO.File]::Exists($srcPath)) {
            $liveSha = Get-HardslateFileSha256 -Path $srcPath
            if ($liveSha -ne $wantSha) {
                throw ("Live CS2 source SHA-256 drifted during snapshot capture for '{0}' (archive={1}, live={2})." -f $srcPath, $wantSha, $liveSha)
            }
        }
    }
    return $true
}

function Resolve-TargetCoreAudioEndpointsForSnapshot {
    param([object]$Profile = $null)
    $list = New-Object System.Collections.Generic.List[object]
    try {
        $eps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
        foreach ($ep in $eps) {
            if ($null -eq $ep -or [string]::IsNullOrWhiteSpace([string]$ep.Id)) { continue }
            $list.Add([ordered]@{
                id                      = [string]$ep.Id
                flow                    = [string]$ep.Flow
                friendlyName            = [string]$ep.FriendlyName
                sampleRateHz            = [int]$ep.SampleRateHz
                bitsPerSample           = [int]$ep.BitsPerSample
                containerBits           = [int]$ep.ContainerBits
                channels                = [int]$ep.Channels
                priorDisableSysFx       = [int]$ep.DisableSysFx
                disableSysFx            = [int]$ep.DisableSysFx
                isDefaultMultimedia     = [bool]$ep.IsDefaultMultimedia
                isDefaultCommunications = [bool]$ep.IsDefaultCommunications
            })
        }
    } catch {}
    return $list.ToArray()
}

function Resolve-CoreAudioDefaultRolesSnapshot {
    param([object[]]$EndpointSnapshots = @())
    $renMult = ""; $renComm = ""; $capMult = ""; $capComm = ""
    foreach ($ep in @($EndpointSnapshots)) {
        $flow = [string](Get-SafeProp $ep 'flow' '')
        $id   = [string](Get-SafeProp $ep 'id' '')
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        if ($flow -eq 'Render') {
            if ([bool](Get-SafeProp $ep 'isDefaultMultimedia' $false)) { $renMult = $id }
            if ([bool](Get-SafeProp $ep 'isDefaultCommunications' $false)) { $renComm = $id }
        } elseif ($flow -eq 'Capture') {
            if ([bool](Get-SafeProp $ep 'isDefaultMultimedia' $false)) { $capMult = $id }
            if ([bool](Get-SafeProp $ep 'isDefaultCommunications' $false)) { $capComm = $id }
        }
    }
    return [ordered]@{
        renderMultimediaId      = $renMult
        renderCommunicationsId  = $renComm
        captureMultimediaId     = $capMult
        captureCommunicationsId = $capComm
    }
}

function Add-HardslateBackupDefenderExclusions {
    param(
        [string]$BackupPath,
        [string[]]$AddedPaths
    )
    if ([string]::IsNullOrWhiteSpace($BackupPath) -or -not [System.IO.File]::Exists($BackupPath)) { return }
    # Never mutate immutable golden-original-snapshot.json after creation
    $paths = Get-HardslateBackupPaths
    if ($BackupPath.Equals($paths.GoldenSnapshotPath, [System.StringComparison]::OrdinalIgnoreCase)) {
        return
    }
    $cleanNew = @($AddedPaths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { ([string]$_).Trim() })
    if ($cleanNew.Count -eq 0) { return }
    try {
        $snapObj = (Read-HardslateUtf8File -Path $BackupPath) | ConvertFrom-Json
        $merged = New-Object System.Collections.Generic.List[string]
        foreach ($oldP in @(Get-SafeProp $snapObj 'defenderExclusionsAdded' @())) {
            $op = ([string]$oldP).Trim()
            if (-not [string]::IsNullOrWhiteSpace($op)) { $merged.Add($op) }
        }
        foreach ($np in $cleanNew) {
            $existsAlready = @($merged | Where-Object { $_.Equals($np, [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
            if (-not $existsAlready) { $merged.Add($np) }
        }
        $snapObj | Add-Member -MemberType NoteProperty -Name 'defenderExclusionsAdded' -Value ($merged.ToArray()) -Force
        Write-HardslateUtf8FileAtomic -Path $BackupPath -Content ($snapObj | ConvertTo-Json -Depth 10)
    } catch {}
}

function Save-HardslatePreApplyBackup {
    param(
        [object]$Profile = $null,
        [string]$Reason = "ApplyBaseline",
        [scriptblock]$LogSink = $null
    )
    Initialize-HardslateLiteNative
    if ($null -eq $Profile) {
        $Profile = Get-ActiveOrAutoHardslateProfile
    }

    $paths = Get-HardslateBackupPaths
    if ([System.IO.File]::Exists($paths.BackupsDir)) {
        throw ("Snapshot backups path is blocked by an existing file: {0}" -f $paths.BackupsDir)
    }
    if (-not [System.IO.Directory]::Exists($paths.BackupsDir)) {
        $null = [System.IO.Directory]::CreateDirectory($paths.BackupsDir)
    }
    if ([System.IO.File]::Exists($paths.HistoryDir)) {
        throw ("Snapshot history path is blocked by an existing file: {0}" -f $paths.HistoryDir)
    }
    if (-not [System.IO.Directory]::Exists($paths.HistoryDir)) {
        $null = [System.IO.Directory]::CreateDirectory($paths.HistoryDir)
    }

    $steam    = Resolve-SteamAndCs2Discovery
    $cs2Files = Resolve-HardslateCs2TrackedFiles -SteamInfo $steam
    $regSnap  = [ordered]@{
        HwSchMode                     = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" -Name "HwSchMode"
        OverlayTestMode               = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" -Name "OverlayTestMode"
        DirectXUserGlobalSettings     = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences" -Name "DirectXUserGlobalSettings"
        AutoGameModeEnabled           = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "AutoGameModeEnabled"
        UseNexusForGameBarEnabled     = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "UseNexusForGameBarEnabled"
        AllowGameDVR                  = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Name "AllowGameDVR"
        AppCaptureEnabled             = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" -Name "AppCaptureEnabled"
        GameDVR_Enabled               = Get-HardslateRegValue -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled"
        AmbientLightingEnabled        = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Lighting" -Name "AmbientLightingEnabled"
        MouseSpeed                    = Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed"
        MouseThreshold1               = Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1"
        MouseThreshold2               = Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2"
        NetworkThrottlingIndex        = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "NetworkThrottlingIndex"
        SystemResponsiveness          = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "SystemResponsiveness"
        GamesGpuPriority              = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "GPU Priority"
        GamesPriority                 = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "Priority"
        GamesSchedulingCategory       = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "Scheduling Category"
        GamesSfioPriority             = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "SFIO Priority"
        GlobalTimerResolutionRequests = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "GlobalTimerResolutionRequests"
        SerializeTimerExpiration      = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "SerializeTimerExpiration"
    }

    $pciIrqSnap = New-Object System.Collections.Generic.List[object]
    try {
        $pciNodes = @([HardslateLiteNative.UsbPciInterop]::ScanPresentPciDevices())
        foreach ($p in $pciNodes) {
            if ($p.DeviceClass -notin @('Display', 'USB', 'SCSIAdapter', 'Net')) { continue }
            $msiKey = "HKLM:\SYSTEM\CurrentControlSet\Enum\{0}\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties" -f $p.InstanceId
            $affKey = "HKLM:\SYSTEM\CurrentControlSet\Enum\{0}\Device Parameters\Interrupt Management\Affinity Policy" -f $p.InstanceId
            $rawMask = Get-HardslateRegValue -Path $affKey -Name "AssignmentSetOverride"
            $maskB64 = if ($null -ne $rawMask) { [Convert]::ToBase64String([byte[]]$rawMask) } else { $null }
            $pciIrqSnap.Add([ordered]@{
                instanceId          = $p.InstanceId
                msiSupported        = Get-HardslateRegValue -Path $msiKey -Name "MSISupported"
                devicePolicy        = Get-HardslateRegValue -Path $affKey -Name "DevicePolicy"
                assignmentSetBase64 = $maskB64
            })
        }
    } catch {}

    $nicSnap = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($rn in @(Scan-NicClassRegistry)) {
            $nicSnap.Add([ordered]@{
                classIndex = $rn.classIndex
                properties = $rn.currentProperties
            })
        }
    } catch {}

    $procSub     = "54533251-82be-4824-96c1-47b60b740d00"
    $idleMaxGuid = "9943e905-9a30-4ec1-9b99-44dd3b76f7a2"
    $idleDisGuid = "5d76a2ca-e8c0-402f-a133-2158492d58ad"
    $minProcGuid = "893dee8e-2bef-41e0-89c6-b55d0929964c"
    $maxProcGuid = "bc5038f7-23e0-4960-96da-33abaf5935ec"
    $usbSub      = "2a737441-1930-4402-8d77-b2bebba308a3"
    $usbSuspGuid = "48e6b7a6-50f5-4782-a5d4-53bb8f07e226"
    $pcieSub     = "501a4d13-42af-4429-9fd1-a8218c268e20"
    $aspmGuid    = "ee12f906-d277-404b-b6da-e5fa1a576df5"

    $balUsbAc    = [HardslateLiteNative.PowerInterop]::ReadAcDword($script:BalancedPowerGuid, $usbSub, $usbSuspGuid)
    $balAspmAc   = [HardslateLiteNative.PowerInterop]::ReadAcDword($script:BalancedPowerGuid, $pcieSub, $aspmGuid)

    $cpuCfg = Get-SafeProp $Profile 'cpu'
    $matchPlanGuid = ([string](Get-SafeProp $cpuCfg 'matchPowerPlanGuid' $script:DefaultMatchPowerGuid)).Trim().Trim('{', '}').ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($matchPlanGuid)) { $matchPlanGuid = $script:DefaultMatchPowerGuid }
    $matchExistedBefore = [HardslateLiteNative.PowerInterop]::SchemeExists($matchPlanGuid)
    $matchPlanSettings = $null
    if ($matchExistedBefore) {
        $matchPlanSettings = [ordered]@{
            idleStateMax          = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $procSub, $idleMaxGuid)
            idleDisable           = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $procSub, $idleDisGuid)
            minProcAc             = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $procSub, $minProcGuid)
            maxProcAc             = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $procSub, $maxProcGuid)
            usbSelectiveSuspendAc = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $usbSub, $usbSuspGuid)
            pcieAspmAc            = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $pcieSub, $aspmGuid)
        }
    }

    $audioSnap     = @(Resolve-TargetCoreAudioEndpointsForSnapshot -Profile $Profile)
    $audioDefaults = Resolve-CoreAudioDefaultRolesSnapshot -EndpointSnapshots $audioSnap

    $defenderBefore = @()
    try {
        $mpPref = Get-MpPreference -ErrorAction Stop
        if ($null -ne $mpPref -and $null -ne $mpPref.ExclusionPath) {
            $defenderBefore = @($mpPref.ExclusionPath | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { ([string]$_).Trim() })
        }
    } catch {}

    $nowUtc    = (Get-Date).ToUniversalTime()
    $utcIso    = $nowUtc.ToString("o")
    $utcStamp  = $nowUtc.ToString("yyyyMMddTHHmmssfffZ") + "-" + [guid]::NewGuid().ToString("N").Substring(0, 4)
    $activeSch = [HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()

    $buildSnapshotPayload = {
        param([string]$Kind, [object[]]$ArchivedCs2Files)
        $aeEntry = @($ArchivedCs2Files | Where-Object { $_.key -eq 'autoexec' }) | Select-Object -First 1
        $hadAe   = ($null -ne $aeEntry -and [bool]$aeEntry.existedBefore)
        return [ordered]@{
            schemaVersion            = "1.4.0"
            snapshotKind             = $Kind
            snapshotId               = $utcStamp
            reason                   = $Reason
            capturedUtc              = $utcIso
            activeScheme             = $activeSch
            balancedPower            = [ordered]@{
                usbSelectiveSuspendAc = $balUsbAc
                pcieAspmAc            = $balAspmAc
            }
            matchPowerPlanGuid       = $matchPlanGuid
            matchPlanExistedBefore   = $matchExistedBefore
            matchPlanSettings        = $matchPlanSettings
            registry                 = $regSnap
            pcieInterrupts           = $pciIrqSnap.ToArray()
            nicAdapters              = $nicSnap.ToArray()
            coreAudioEndpoints       = $audioSnap
            coreAudioDefaults        = $audioDefaults
            defenderExclusionsBefore = $defenderBefore
            defenderExclusionsAdded  = @()
            cs2Files                 = $ArchivedCs2Files
            autoexecPath             = $cs2Files.AutoexecPath
            hadAutoexec              = $hadAe
        }
    }

    # 1. Immutable Original Golden Snapshot (write-once; never overwritten by subsequent runs)
    if (-not [System.IO.File]::Exists($paths.GoldenSnapshotPath)) {
        $goldenCs2 = @(Capture-HardslateCs2FileSet -Cs2Files $cs2Files -ArchiveDir $paths.GoldenFilesDir -DisallowOverwrite $true)
        $goldenObj = & $buildSnapshotPayload "GoldenOriginal" $goldenCs2
        Write-HardslateUtf8FileAtomic -Path $paths.GoldenSnapshotPath -Content ($goldenObj | ConvertTo-Json -Depth 10) -DisallowOverwrite $true
        $null = Test-HardslateSnapshotIntegrity -SnapshotPath $paths.GoldenSnapshotPath -VerifyAgainstLiveSource $true
        Write-HardslateLiteLog -Level OK -Message ("Captured immutable golden original snapshot -> {0}" -f $paths.GoldenSnapshotPath) -Sink $LogSink
    } else {
        $null = Test-HardslateSnapshotIntegrity -SnapshotPath $paths.GoldenSnapshotPath -VerifyAgainstLiveSource $false
    }

    # 2. Timestamped Per-Run Snapshot under backups\history\snapshot-<utc>.json
    $histFilesDir = [System.IO.Path]::Combine($paths.HistoryDir, ("files-{0}" -f $utcStamp))
    $histSnapPath = [System.IO.Path]::Combine($paths.HistoryDir, ("snapshot-{0}.json" -f $utcStamp))
    $histCs2      = @(Capture-HardslateCs2FileSet -Cs2Files $cs2Files -ArchiveDir $histFilesDir -DisallowOverwrite $false)
    $histObj      = & $buildSnapshotPayload "PerRun" $histCs2
    Write-HardslateUtf8FileAtomic -Path $histSnapPath -Content ($histObj | ConvertTo-Json -Depth 10) -DisallowOverwrite $false
    $null = Test-HardslateSnapshotIntegrity -SnapshotPath $histSnapPath -VerifyAgainstLiveSource $true

    # 3. Pointer backups\latest-snapshot.json
    $pointerObj = [ordered]@{
        schemaVersion      = "1.4.0"
        updatedUtc         = $utcIso
        snapshotId         = $utcStamp
        reason             = $Reason
        latestSnapshotPath = $histSnapPath
        goldenSnapshotPath = $paths.GoldenSnapshotPath
    }
    Write-HardslateUtf8FileAtomic -Path $paths.LatestPointerPath -Content ($pointerObj | ConvertTo-Json -Depth 5) -DisallowOverwrite $false
    $ptrCheck = (Read-HardslateUtf8File -Path $paths.LatestPointerPath) | ConvertFrom-Json
    if ([string](Get-SafeProp $ptrCheck 'latestSnapshotPath' '') -ne $histSnapPath) {
        throw "Latest snapshot pointer verification mismatch."
    }

    Write-HardslateLiteLog -Level OK -Message ("Verified pre-mutation snapshot -> {0}" -f $histSnapPath) -Sink $LogSink
    return $histSnapPath
}

function Invoke-HardslatePreMutationSnapshotGate {
    param(
        [object]$Profile = $null,
        [string]$Reason = "Mutation",
        [scriptblock]$LogSink = $null
    )
    try {
        $snapPath = Save-HardslatePreApplyBackup -Profile $Profile -Reason $Reason -LogSink $LogSink
        $paths = Get-HardslateBackupPaths
        $null = Test-HardslateSnapshotIntegrity -SnapshotPath $snapPath -VerifyAgainstLiveSource $true
        $null = Test-HardslateSnapshotIntegrity -SnapshotPath $paths.GoldenSnapshotPath -VerifyAgainstLiveSource $false
        return [PSCustomObject]@{
            SnapshotPath       = $snapPath
            GoldenSnapshotPath = $paths.GoldenSnapshotPath
            LatestPointerPath  = $paths.LatestPointerPath
            Verified           = $true
        }
    } catch {
        throw ("FAIL-CLOSED SNAPSHOT GATE ABORT ({0}): {1}" -f $Reason, $_.Exception.Message)
    }
}

function Format-HardslateChangeReceiptText {
    param(
        [string]$Operation = "APPLY BASELINE",
        [string]$ProfileLabel = "AUTO",
        [object[]]$Changes = @(),
        [string]$SnapshotPath = "",
        [string]$GoldenSnapshotPath = "",
        [string]$TimestampUtc = ""
    )
    if ([string]::IsNullOrWhiteSpace($TimestampUtc)) {
        $TimestampUtc = (Get-Date).ToUniversalTime().ToString("o")
    }
    $cleanChanges = @($Changes | Where-Object { $null -ne $_ })
    $sb = New-Object System.Text.StringBuilder
    $null = $sb.AppendLine("================================================================================")
    $null = $sb.AppendLine("HARDSLATE CHANGE RECEIPT")
    $null = $sb.AppendLine("================================================================================")
    $null = $sb.AppendLine(("Timestamp (UTC)  : {0}" -f $TimestampUtc))
    $null = $sb.AppendLine(("Operation        : {0}" -f $Operation))
    $null = $sb.AppendLine(("Profile          : {0}" -f $ProfileLabel))
    $null = $sb.AppendLine(("Snapshot (Run)   : {0}" -f (Format-HardslateSafeText -Text $SnapshotPath)))
    $null = $sb.AppendLine(("Snapshot (Golden): {0}" -f (Format-HardslateSafeText -Text $GoldenSnapshotPath)))
    $null = $sb.AppendLine(("Total Changes    : {0}" -f $cleanChanges.Count))
    $null = $sb.AppendLine("Rollback How-To  : Close CS2 and click ROLLBACK in HARDSLATE (restores golden snapshot)")
    $null = $sb.AppendLine("--------------------------------------------------------------------------------")
    $null = $sb.AppendLine("Domain | Target | Before Value | After Value | Automatic Rollback Supported")
    $null = $sb.AppendLine("--------------------------------------------------------------------------------")
    if ($cleanChanges.Count -eq 0) {
        $null = $sb.AppendLine("NONE | No settings changed (all checked targets were already compliant) | - | - | N/A")
    } else {
        foreach ($ch in $cleanChanges) {
            $dom = ([string](Get-SafeProp $ch 'Domain' 'SYSTEM')).Replace('|', '/').Trim()
            $tgt = (Format-HardslateSafeText -Text ([string](Get-SafeProp $ch 'Target' ''))).Replace('|', '/').Trim()
            $bef = (Format-HardslateSafeText -Text ([string](Get-SafeProp $ch 'Before' '(unset)'))).Replace('|', '/').Trim()
            $aft = (Format-HardslateSafeText -Text ([string](Get-SafeProp $ch 'After' '(updated)'))).Replace('|', '/').Trim()
            $rbk = if ([bool](Get-SafeProp $ch 'AutoRollback' $true)) { "Yes" } else { "No (manual)" }
            $null = $sb.AppendLine(("{0} | {1} | {2} | {3} | {4}" -f $dom, $tgt, $bef, $aft, $rbk))
        }
    }
    $null = $sb.AppendLine("================================================================================")
    $null = $sb.AppendLine("No-ops (settings already compliant) are omitted from this receipt.")
    $null = $sb.AppendLine("================================================================================")
    return $sb.ToString()
}

function Write-HardslateChangeReceipt {
    param(
        [string]$Operation = "APPLY BASELINE",
        [object]$Profile = $null,
        [object[]]$Changes = @(),
        [string]$SnapshotPath = "",
        [string]$GoldenSnapshotPath = "",
        [scriptblock]$LogSink = $null
    )
    $paths = Get-HardslateBackupPaths
    if (-not [System.IO.Directory]::Exists($paths.HistoryDir)) {
        $null = [System.IO.Directory]::CreateDirectory($paths.HistoryDir)
    }
    $nowUtc = (Get-Date).ToUniversalTime()
    $utcIso = $nowUtc.ToString("o")
    $stamp  = $nowUtc.ToString("yyyyMMddTHHmmssfffZ") + "-" + [guid]::NewGuid().ToString("N").Substring(0, 4)
    $profLabel = if ($null -ne $Profile) { [string](Get-SafeProp $Profile 'codename' 'AUTO') } else { "AUTO" }
    $txt = Format-HardslateChangeReceiptText `
        -Operation $Operation `
        -ProfileLabel $profLabel `
        -Changes $Changes `
        -SnapshotPath $SnapshotPath `
        -GoldenSnapshotPath $GoldenSnapshotPath `
        -TimestampUtc $utcIso

    $histReceipt = [System.IO.Path]::Combine($paths.HistoryDir, ("receipt-{0}.txt" -f $stamp))
    Write-HardslateUtf8FileAtomic -Path $histReceipt -Content $txt -DisallowOverwrite $false
    Write-HardslateUtf8FileAtomic -Path $paths.LastReceiptPath -Content $txt -DisallowOverwrite $false
    Write-HardslateLiteLog -Level OK -Message ("Saved human-readable change receipt ({0} change(s)) -> {1}" -f @($Changes).Count, $paths.LastReceiptPath) -Sink $LogSink
    return $paths.LastReceiptPath
}

function Get-HardslateRollbackStatus {
    $paths = Get-HardslateBackupPaths
    $hasGolden = [System.IO.File]::Exists($paths.GoldenSnapshotPath)
    $goldenUtc = ""
    if ($hasGolden) {
        try {
            $gObj = (Read-HardslateUtf8File -Path $paths.GoldenSnapshotPath) | ConvertFrom-Json
            $goldenUtc = [string](Get-SafeProp $gObj 'capturedUtc' '')
        } catch {}
    }
    $hasLatest = $false
    $latestPath = ""
    $latestUtc = ""
    if ([System.IO.File]::Exists($paths.LatestPointerPath)) {
        try {
            $pObj = (Read-HardslateUtf8File -Path $paths.LatestPointerPath) | ConvertFrom-Json
            $cand = [string](Get-SafeProp $pObj 'latestSnapshotPath' '')
            if (-not [string]::IsNullOrWhiteSpace($cand) -and [System.IO.File]::Exists($cand)) {
                $hasLatest = $true
                $latestPath = $cand
                $latestUtc = [string](Get-SafeProp $pObj 'updatedUtc' '')
            }
        } catch {}
    } elseif ([System.IO.File]::Exists($paths.LegacySnapshotPath)) {
        $hasLatest = $true
        $latestPath = $paths.LegacySnapshotPath
        try {
            $lObj = (Read-HardslateUtf8File -Path $paths.LegacySnapshotPath) | ConvertFrom-Json
            $latestUtc = [string](Get-SafeProp $lObj 'capturedUtc' '')
        } catch {}
    }

    $hasReceipt  = [System.IO.File]::Exists($paths.LastReceiptPath)
    $receiptText = if ($hasReceipt) { Read-HardslateUtf8File -Path $paths.LastReceiptPath } else { "" }
    $histCount   = 0
    if ([System.IO.Directory]::Exists($paths.HistoryDir)) {
        $histCount = @(Get-ChildItem -LiteralPath $paths.HistoryDir -Filter "snapshot-*.json" -File -ErrorAction SilentlyContinue).Count
    }

    return [PSCustomObject]@{
        HasAnyBackup      = ($hasGolden -or $hasLatest)
        HasGolden         = $hasGolden
        GoldenPath        = $paths.GoldenSnapshotPath
        GoldenCapturedUtc = $goldenUtc
        HasLatest         = $hasLatest
        LatestPath        = $latestPath
        LatestCapturedUtc = $latestUtc
        HistoryCount      = $histCount
        HasReceipt        = $hasReceipt
        ReceiptPath       = $paths.LastReceiptPath
        ReceiptText       = $receiptText
    }
}

function Build-HardslateAutoexecEngineBlock {
    param(
        [int]$FpsMaxUi = 240,
        [string]$LineEnding = "`r`n"
    )
    if ($FpsMaxUi -lt 60) { $FpsMaxUi = 240 }
    return (@(
        "// >>> HARDSLATE-ENGINE-BEGIN",
        "rate `"786432`"",
        "fps_max `"0`"",
        ("fps_max_ui `"{0}`"" -f $FpsMaxUi),
        "engine_low_latency_sleep_after_client_tick `"false`"",
        "// <<< HARDSLATE-ENGINE-END"
    ) -join $LineEnding)
}

function Merge-HardslateAutoexecEngineBlock {
    param(
        [AllowEmptyString()][string]$ExistingContent = "",
        [int]$FpsMaxUi = 240
    )
    $eol = if ($ExistingContent.Contains("`r`n")) { "`r`n" } elseif ($ExistingContent.Contains("`n")) { "`n" } else { "`r`n" }
    $block = Build-HardslateAutoexecEngineBlock -FpsMaxUi $FpsMaxUi -LineEnding $eol

    $mBegin = [regex]::Match($ExistingContent, '(?m)^[ \t]*// >>> HARDSLATE-ENGINE-BEGIN[ \t]*(?=\r?$)')
    $mEnd   = [regex]::Match($ExistingContent, '(?m)^[ \t]*// <<< HARDSLATE-ENGINE-END[ \t]*(?=\r?$)')

    if ($mBegin.Success -xor $mEnd.Success) {
        throw "Malformed HARDSLATE engine marker block in autoexec.cfg; refusing to overwrite."
    }
    if ($mBegin.Success -and $mEnd.Success) {
        if ($mEnd.Index -lt $mBegin.Index) {
            throw "Inverted HARDSLATE engine marker block in autoexec.cfg; refusing to overwrite."
        }
        $prefix = $ExistingContent.Substring(0, $mBegin.Index)
        $suffix = $ExistingContent.Substring($mEnd.Index + $mEnd.Length)
        $merged = $prefix + $block + $suffix
        $oldBlk = $ExistingContent.Substring($mBegin.Index, ($mEnd.Index + $mEnd.Length) - $mBegin.Index)
        return [PSCustomObject]@{
            Content        = $merged
            Changed        = (-not [string]::Equals($merged, $ExistingContent, [System.StringComparison]::Ordinal))
            HadBlockBefore = $true
            PreviousBlock  = $oldBlk
            NewBlock       = $block
        }
    }

    if ([string]::IsNullOrEmpty($ExistingContent)) {
        $mergedNew = $block + $eol
    } elseif ($ExistingContent.EndsWith("`n")) {
        $mergedNew = $ExistingContent + $block + $eol
    } else {
        $mergedNew = $ExistingContent + $eol + $block + $eol
    }
    return [PSCustomObject]@{
        Content        = $mergedNew
        Changed        = $true
        HadBlockBefore = $false
        PreviousBlock  = ""
        NewBlock       = $block
    }
}

function Deploy-HardslateTwoTierCs2Config {
    param(
        [int]$FpsMaxUi = 240,
        [bool]$WhatIf = $false,
        [object]$SnapshotContext = $null,
        [object]$ChangeList = $null,
        [scriptblock]$LogSink = $null
    )
    $steam = Resolve-SteamAndCs2Discovery
    $cs2Files = Resolve-HardslateCs2TrackedFiles -SteamInfo $steam
    if ([string]::IsNullOrWhiteSpace($cs2Files.Cs2CfgDir) -or -not [System.IO.Directory]::Exists($cs2Files.Cs2CfgDir)) {
        Write-HardslateLiteLog -Level INFO -Message "CS2 cfg folder not found; skipping opt-in autoexec.cfg engine block." -Sink $LogSink
        return
    }

    $aePath   = $cs2Files.AutoexecPath
    $existed  = [System.IO.File]::Exists($aePath)
    $hasBom   = $false
    $existing = ""
    if ($existed) {
        $rawBytes = [System.IO.File]::ReadAllBytes($aePath)
        $offset = 0
        if ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF) {
            $hasBom = $true
            $offset = 3
        }
        $existing = [System.Text.Encoding]::UTF8.GetString($rawBytes, $offset, $rawBytes.Length - $offset)
    }

    $merge = Merge-HardslateAutoexecEngineBlock -ExistingContent $existing -FpsMaxUi $FpsMaxUi
    if (-not $merge.Changed) {
        Write-HardslateLiteLog -Level 'NO-OP' -Message ("CS2 autoexec.cfg engine block already up to date (fps_max_ui={0})." -f $FpsMaxUi) -Sink $LogSink
        return
    }

    $beforeSummary = if (-not $existed) {
        "File absent (will create delimited 4-cvar engine block only)"
    } elseif ($merge.HadBlockBefore) {
        "Existing HARDSLATE engine block (user lines outside markers preserved byte-for-byte)"
    } else {
        "Existing user autoexec.cfg without engine block (all existing lines preserved byte-for-byte)"
    }
    $afterSummary = "HARDSLATE-ENGINE block: rate 786432, fps_max 0, fps_max_ui {0}, engine_low_latency_sleep_after_client_tick false" -f $FpsMaxUi

    $localChanges = $ChangeList
    if ($null -eq $localChanges) {
        $localChanges = New-Object System.Collections.Generic.List[object]
    }
    $null = $localChanges.Add([PSCustomObject]@{
        Domain       = "CS2"
        Target       = $aePath
        Before       = $beforeSummary
        After        = $afterSummary
        AutoRollback = $true
    })

    if ($WhatIf) {
        Write-HardslateLiteLog -Level DRYRUN -Message ("Would update delimited HARDSLATE engine block in autoexec.cfg (fps_max_ui={0}; existing user lines preserved) -> {1}" -f $FpsMaxUi, $aePath) -Sink $LogSink
        return
    }

    if (($null -ne (Get-Command -Name 'Test-HardslateCs2Running' -ErrorAction SilentlyContinue)) -and (Test-HardslateCs2Running)) {
        throw "Counter-Strike 2 (cs2.exe) is currently running. Close CS2 completely before modifying autoexec.cfg."
    }

    $ownedSnap = $false
    if ($null -eq $SnapshotContext -or (-not [bool](Get-SafeProp $SnapshotContext 'Verified' $false))) {
        $SnapshotContext = Invoke-HardslatePreMutationSnapshotGate -Reason "Cs2AutoexecEngineBlock" -LogSink $LogSink
        $ownedSnap = $true
    }

    if ($existed) {
        $attr = [System.IO.File]::GetAttributes($aePath)
        if (($attr -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
            [System.IO.File]::SetAttributes($aePath, ($attr -bxor [System.IO.FileAttributes]::ReadOnly))
        }
    }

    $enc = New-Object System.Text.UTF8Encoding($hasBom)
    $outBytes = $enc.GetBytes($merge.Content)
    $tmpPath = "{0}.tmp.{1}" -f $aePath, [guid]::NewGuid().ToString("N").Substring(0, 8)
    try {
        [System.IO.File]::WriteAllBytes($tmpPath, $outBytes)
        if ([System.IO.File]::Exists($aePath)) {
            [System.IO.File]::Delete($aePath)
        }
        [System.IO.File]::Move($tmpPath, $aePath)
    } catch {
        if ([System.IO.File]::Exists($tmpPath)) {
            try { [System.IO.File]::Delete($tmpPath) } catch {}
        }
        throw
    }

    Write-HardslateLiteLog -Level OK -Message ("Updated delimited HARDSLATE engine block in autoexec.cfg (fps_max_ui={0}; player lines preserved) -> {1}" -f $FpsMaxUi, $aePath) -Sink $LogSink
    if ($ownedSnap) {
        $null = Write-HardslateChangeReceipt -Operation "CS2 ENGINE BLOCK" -Changes $localChanges.ToArray() -SnapshotPath $SnapshotContext.SnapshotPath -GoldenSnapshotPath $SnapshotContext.GoldenSnapshotPath -LogSink $LogSink
    }
}

function Get-HardslateCs2PrefsSnapshot {
    $steam = Resolve-SteamAndCs2Discovery
    $cs2Files = Resolve-HardslateCs2TrackedFiles -SteamInfo $steam
    $vcfgExists  = (-not [string]::IsNullOrWhiteSpace($cs2Files.UserConvarsVcfgPath)) -and [System.IO.File]::Exists($cs2Files.UserConvarsVcfgPath)
    $aeExists    = (-not [string]::IsNullOrWhiteSpace($cs2Files.AutoexecPath)) -and [System.IO.File]::Exists($cs2Files.AutoexecPath)
    $prefsExists = (-not [string]::IsNullOrWhiteSpace($cs2Files.PrefsPath)) -and [System.IO.File]::Exists($cs2Files.PrefsPath)

    $cvars = Parse-ExistingCs2Cvars -CandidateFiles @($cs2Files.UserConvarsVcfgPath, $cs2Files.AutoexecPath, $cs2Files.PrefsPath)

    $normBool = {
        param([string]$Val)
        if ([string]::IsNullOrWhiteSpace($Val)) { return "" }
        if ($Val -ieq '1' -or $Val -ieq 'true') { return "1" }
        if ($Val -ieq '0' -or $Val -ieq 'false') { return "0" }
        return ""
    }

    $sens  = if ($cvars.Contains('sensitivity')) { [string]$cvars['sensitivity'] } else { "" }
    $size  = if ($cvars.Contains('cl_crosshairsize')) { [string]$cvars['cl_crosshairsize'] } elseif ($cvars.Contains('cl_crosshair_length')) { [string]$cvars['cl_crosshair_length'] } else { "" }
    $gap   = if ($cvars.Contains('cl_crosshairgap')) { [string]$cvars['cl_crosshairgap'] } else { "" }
    $thick = if ($cvars.Contains('cl_crosshairthickness')) { [string]$cvars['cl_crosshairthickness'] } else { "" }
    $color = if ($cvars.Contains('cl_crosshaircolor')) { [string]$cvars['cl_crosshaircolor'] } else { "" }
    $dot   = if ($cvars.Contains('cl_crosshairdot')) { (& $normBool ([string]$cvars['cl_crosshairdot'])) } else { "" }
    $outl  = if ($cvars.Contains('cl_crosshair_drawoutline')) { (& $normBool ([string]$cvars['cl_crosshair_drawoutline'])) } else { "" }

    $sources = New-Object System.Collections.Generic.List[string]
    if ($vcfgExists)  { $sources.Add("cs2_user_convars.vcfg") }
    if ($aeExists)    { $sources.Add("autoexec.cfg") }
    if ($prefsExists) { $sources.Add("hardslate_prefs.cfg") }
    $hasAny = (-not [string]::IsNullOrWhiteSpace($sens)) -or (-not [string]::IsNullOrWhiteSpace($size)) -or
              (-not [string]::IsNullOrWhiteSpace($gap)) -or (-not [string]::IsNullOrWhiteSpace($thick)) -or
              (-not [string]::IsNullOrWhiteSpace($color))

    return [PSCustomObject]@{
        PrefsPath           = $cs2Files.PrefsPath
        UserConvarsVcfgPath = $cs2Files.UserConvarsVcfgPath
        Cs2Found            = (-not [string]::IsNullOrWhiteSpace($cs2Files.Cs2CfgDir))
        HasAnyValue         = $hasAny
        SourceLabel         = if ($hasAny -and $sources.Count -gt 0) { ($sources -join ' + ') } else { "Unreadable (no values detected)" }
        Sensitivity         = $sens
        Size                = $size
        Gap                 = $gap
        Thickness           = $thick
        Color               = $color
        Dot                 = $dot
        Outline             = $outl
    }
}

function Parse-StrictClampedDoubleString {
    param(
        [string]$FieldName,
        [string]$InputText,
        [double]$Min,
        [double]$Max,
        [string]$Format = "0.##"
    )
    if ([string]::IsNullOrWhiteSpace($InputText)) {
        throw ("{0} is empty. Enter an explicit value instead of relying on fabricated defaults." -f $FieldName)
    }
    $v = 0.0
    if (-not [double]::TryParse($InputText.Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) {
        throw ("{0} must be a valid number (got '{1}')." -f $FieldName, $InputText)
    }
    if ($v -lt $Min -or $v -gt $Max) {
        throw ("{0} ({1}) is outside valid range [{2}, {3}]." -f $FieldName, $v, $Min, $Max)
    }
    return $v.ToString($Format, [System.Globalization.CultureInfo]::InvariantCulture)
}

function Get-HardslateCs2PrefsPendingDiff {
    param(
        [string]$Sensitivity,
        [string]$Size,
        [string]$Gap,
        [string]$Thickness,
        [string]$Color,
        [bool]$Dot,
        [bool]$Outline
    )
    $steam = Resolve-SteamAndCs2Discovery
    $cs2Files = Resolve-HardslateCs2TrackedFiles -SteamInfo $steam
    if ([string]::IsNullOrWhiteSpace($cs2Files.PrefsPath) -or -not [System.IO.Directory]::Exists($cs2Files.Cs2CfgDir)) {
        throw "CS2 cfg directory not found on this PC."
    }

    $safeSens  = Parse-StrictClampedDoubleString -FieldName "Sensitivity" -InputText $Sensitivity -Min 0.05 -Max 20.0 -Format "0.###"
    $safeSize  = Parse-StrictClampedDoubleString -FieldName "Crosshair Size" -InputText $Size -Min 0.0 -Max 25.0 -Format "0.##"
    $safeGap   = Parse-StrictClampedDoubleString -FieldName "Crosshair Gap" -InputText $Gap -Min -15.0 -Max 15.0 -Format "0.##"
    $safeThick = Parse-StrictClampedDoubleString -FieldName "Crosshair Thickness" -InputText $Thickness -Min 0.0 -Max 10.0 -Format "0.##"
    if ([string]::IsNullOrWhiteSpace($Color)) {
        throw "Crosshair Color is empty. Enter an explicit integer (0-5)."
    }
    $colInt = -1
    if (-not [int]::TryParse($Color.Trim(), [ref]$colInt) -or $colInt -lt 0 -or $colInt -gt 5) {
        throw ("Crosshair Color must be an integer between 0 and 5 (got '{0}')." -f $Color)
    }
    $safeColor = $colInt.ToString()

    $updates = [ordered]@{
        'sensitivity'              = $safeSens
        'cl_crosshairsize'         = $safeSize
        'cl_crosshair_length'      = $safeSize
        'cl_crosshairgap'          = $safeGap
        'cl_crosshairthickness'    = $safeThick
        'cl_crosshaircolor'        = $safeColor
        'cl_crosshairdot'          = if ($Dot) { "1" } else { "0" }
        'cl_crosshair_drawoutline' = if ($Outline) { "1" } else { "0" }
    }

    $existed  = [System.IO.File]::Exists($cs2Files.PrefsPath)
    $existing = if ($existed) { Read-HardslateUtf8File -Path $cs2Files.PrefsPath } else { "" }
    $oldMap   = if ($existed) { Parse-ExistingCs2Cvars -CandidateFiles @($cs2Files.PrefsPath) } else { [ordered]@{} }
    $changes  = New-Object System.Collections.Generic.List[object]

    $raw = if ($existed -and -not [string]::IsNullOrWhiteSpace($existing)) {
        $existing
    } else {
        "// HARDSLATE - User-Confirmed CS2 Sensitivity & Crosshair Preferences (Never Auto-Overwritten)"
    }

    foreach ($kv in $updates.GetEnumerator()) {
        $oldVal = if ($oldMap.Contains($kv.Key)) { [string]$oldMap[$kv.Key] } else { "(unset)" }
        if ($oldVal -ne $kv.Value) {
            $changes.Add([PSCustomObject]@{
                Domain       = "CS2 PREFS"
                Target       = ("{0} [{1}]" -f $cs2Files.PrefsPath, $kv.Key)
                Before       = $oldVal
                After        = $kv.Value
                AutoRollback = $true
            })
        }
        $pat = '(?mi)^' + [regex]::Escape($kv.Key) + '\s+"?[^"\r\n]*"?'
        $rep = '{0} "{1}"' -f $kv.Key, $kv.Value
        if ($raw -match $pat) {
            $raw = [regex]::Replace($raw, $pat, $rep)
        } else {
            $raw = $raw.TrimEnd() + "`r`n" + $rep + "`r`n"
        }
    }

    return [PSCustomObject]@{
        PrefsPath   = $cs2Files.PrefsPath
        Existed     = $existed
        Changes     = $changes.ToArray()
        NewContent  = ($raw.TrimEnd() + "`r`n")
        SafeValues  = $updates
    }
}

function Update-HardslateCs2CrosshairAndSens {
    param(
        [string]$Sensitivity,
        [string]$Size,
        [string]$Gap,
        [string]$Thickness,
        [string]$Color,
        [bool]$Dot,
        [bool]$Outline,
        [bool]$Confirmed = $true,
        [scriptblock]$LogSink = $null
    )
    if (-not $Confirmed) {
        throw "Explicit user diff confirmation is required before writing hardslate_prefs.cfg."
    }
    if (($null -ne (Get-Command -Name 'Test-HardslateCs2Running' -ErrorAction SilentlyContinue)) -and (Test-HardslateCs2Running)) {
        throw "Counter-Strike 2 (cs2.exe) is currently running. Close CS2 completely before modifying CS2 cfg files."
    }

    $plan = Get-HardslateCs2PrefsPendingDiff `
        -Sensitivity $Sensitivity `
        -Size $Size `
        -Gap $Gap `
        -Thickness $Thickness `
        -Color $Color `
        -Dot $Dot `
        -Outline $Outline

    if ($plan.Changes.Count -eq 0 -and $plan.Existed) {
        Write-HardslateLiteLog -Level 'NO-OP' -Message "hardslate_prefs.cfg already matches entered values; zero changes written." -Sink $LogSink
        return
    }

    # Fail-closed centralized pre-mutation snapshot gate (NEVER calls Deploy-HardslateTwoTierCs2Config or touches autoexec.cfg)
    $snapCtx = Invoke-HardslatePreMutationSnapshotGate -Reason "UpdateCs2Prefs" -LogSink $LogSink
    Write-HardslateUtf8FileAtomic -Path $plan.PrefsPath -Content $plan.NewContent -DisallowOverwrite $false
    $null = Write-HardslateChangeReceipt -Operation "UPDATE CS2 PREFS" -Changes $plan.Changes -SnapshotPath $snapCtx.SnapshotPath -GoldenSnapshotPath $snapCtx.GoldenSnapshotPath -LogSink $LogSink
    Write-HardslateLiteLog -Level OK -Message ("Saved user-confirmed hardslate_prefs.cfg ({0} change(s); autoexec.cfg untouched)." -f $plan.Changes.Count) -Sink $LogSink
}

# ----------------------------------------------------------------------------
# Idempotent 8-Branch Baseline Enforcer (-WhatIf Safe + Live Apply)
# ----------------------------------------------------------------------------
function Invoke-HardslateLiteEnforce {
    param(
        [object]$Profile = $null,
        [bool]$WhatIf = $false,
        [Nullable[bool]]$ManageAutoexecOverride = $null,
        [switch]$PassThru,
        [scriptblock]$LogSink = $null
    )
    Initialize-HardslateLiteNative
    if ($null -eq $Profile) {
        $Profile = Get-ActiveOrAutoHardslateProfile
    }

    $cpuCfg  = Get-SafeProp $Profile 'cpu'
    $gpuCfg  = Get-SafeProp $Profile 'gpu'
    $irqCfg  = Get-SafeProp $Profile 'pciIrq'
    $netCfg  = Get-SafeProp $Profile 'network'
    $audCfg  = Get-SafeProp $Profile 'audio'
    $cs2Cfg  = Get-SafeProp $Profile 'cs2'

    $topo     = [HardslateLiteNative.SiliconInterop]::QueryTopology()
    $cpuName  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "ProcessorNameString")).Trim()
    $cpuVen   = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()
    $liveArch = Resolve-CpuArchitectureClass -Vendor $cpuVen -ModelName $cpuName -Topo $topo
    $archClass = [string](Get-SafeProp $cpuCfg 'architectureClass' $liveArch)

    $snapCtx = $null
    $bkpFile = ""
    if (-not $WhatIf) {
        if (($null -ne (Get-Command -Name 'Test-HardslateCs2Running' -ErrorAction SilentlyContinue)) -and (Test-HardslateCs2Running)) {
            throw "Counter-Strike 2 (cs2.exe) is currently running. Close CS2 completely before applying baseline changes."
        }
        $hwGuard = Test-HardslateProfileHardwareMatch -Profile $Profile -LiveVendor $cpuVen -LiveModelName $cpuName -LiveLogicalProcessors ([int]$topo.LogicalProcessors)
        if ($hwGuard.VendorMismatch -or $hwGuard.MaskOutOfBounds) {
            throw ("Cross-rig hardware safety block: {0}. Click AUTO-SCAN or load a profile compiled for this machine." -f $hwGuard.Detail)
        }
        if (-not (Test-HardslateLiteAdmin)) {
            throw "Administrator privileges are required to enforce hardware/OS baseline settings. Click ELEVATE ADMIN first."
        }
        $snapCtx = Invoke-HardslatePreMutationSnapshotGate -Profile $Profile -Reason "ApplyBaseline" -LogSink $LogSink
        $bkpFile = $snapCtx.SnapshotPath
    }

    Write-HardslateLiteLog -Level INFO -Message ("Starting 8-branch baseline enforcement (Profile='{0}', Arch='{1}', WhatIf={2})" -f (Get-SafeProp $Profile 'codename' 'AUTO'), $archClass, $WhatIf) -Sink $LogSink

    $changeList    = New-Object System.Collections.Generic.List[object]
    $changedHags   = $false
    $changedTimer  = $false
    $changedPciIrq = $false
    $changedNic    = $false

    # 1. Power Plan Branch
    $useMatchPlan  = [bool](Get-SafeProp $cpuCfg 'useMatchPowerPlan' ($archClass -notin @('AmdSingleCcdX3d', 'AmdDualCcdX3d')))
    $matchPlanGuid = ([string](Get-SafeProp $cpuCfg 'matchPowerPlanGuid' $script:DefaultMatchPowerGuid)).Trim().Trim('{', '}').ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($matchPlanGuid)) { $matchPlanGuid = $script:DefaultMatchPowerGuid }
    $procSub       = "54533251-82be-4824-96c1-47b60b740d00"
    $idleMaxGuid   = "9943e905-9a30-4ec1-9b99-44dd3b76f7a2"
    $idleDisGuid   = "5d76a2ca-e8c0-402f-a133-2158492d58ad"
    $minProcGuid   = "893dee8e-2bef-41e0-89c6-b55d0929964c"
    $maxProcGuid   = "bc5038f7-23e0-4960-96da-33abaf5935ec"
    $usbSub        = "2a737441-1930-4402-8d77-b2bebba308a3"
    $usbSuspGuid   = "48e6b7a6-50f5-4782-a5d4-53bb8f07e226"
    $pcieSub       = "501a4d13-42af-4429-9fd1-a8218c268e20"
    $aspmGuid      = "ee12f906-d277-404b-b6da-e5fa1a576df5"

    $curActiveScheme = ([string][HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()).Trim().ToLowerInvariant()
    if ($archClass -in @('AmdSingleCcdX3d', 'AmdDualCcdX3d')) {
        $curBalUsb  = [HardslateLiteNative.PowerInterop]::ReadAcDword($script:BalancedPowerGuid, $usbSub, $usbSuspGuid)
        $curBalAspm = [HardslateLiteNative.PowerInterop]::ReadAcDword($script:BalancedPowerGuid, $pcieSub, $aspmGuid)
        if ($curBalUsb -ne 0) {
            $changeList.Add([PSCustomObject]@{ Domain = "POWER"; Target = "Balanced Plan [USB Selective Suspend AC]"; Before = [string]$curBalUsb; After = "0"; AutoRollback = $true })
        }
        if ($curBalAspm -ne 0) {
            $changeList.Add([PSCustomObject]@{ Domain = "POWER"; Target = "Balanced Plan [PCIe Link State ASPM AC]"; Before = [string]$curBalAspm; After = "0"; AutoRollback = $true })
        }
        if ($curActiveScheme -ne $script:BalancedPowerGuid) {
            $changeList.Add([PSCustomObject]@{ Domain = "POWER"; Target = "Active Power Scheme"; Before = $curActiveScheme; After = ($script:BalancedPowerGuid + " (Balanced)"); AutoRollback = $true })
        }
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message "Would lock Windows Balanced scheme (CPPC + 3D V-Cache safe) with USB Suspend=Off & PCIe ASPM=Off." -Sink $LogSink
        } else {
            if ($curBalUsb -ne 0)  { $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($script:BalancedPowerGuid, $usbSub, $usbSuspGuid, 0) }
            if ($curBalAspm -ne 0) { $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($script:BalancedPowerGuid, $pcieSub, $aspmGuid, 0) }
            if ($curActiveScheme -ne $script:BalancedPowerGuid) { $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($script:BalancedPowerGuid) }
            Write-HardslateLiteLog -Level OK -Message "Locked Ryzen X3D Balanced scheme (USB Selective Suspend=0, PCIe ASPM=0)." -Sink $LogSink
        }
    } elseif ($useMatchPlan) {
        $wantIdleMax = [uint32](Get-SafeProp $cpuCfg 'matchIdleStateMax' 1)
        $planExists  = [HardslateLiteNative.PowerInterop]::SchemeExists($matchPlanGuid)
        if (-not $planExists) {
            $changeList.Add([PSCustomObject]@{
                Domain       = "POWER"
                Target       = ("Match Power Plan ({0})" -f $matchPlanGuid)
                Before       = "(not provisioned)"
                After        = ("Provisioned (IDLESTATEMAX={0}, IDLEDISABLE=0, USB Suspend=0, ASPM=0)" -f $wantIdleMax)
                AutoRollback = $true
            })
        } else {
            $curIm   = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $procSub, $idleMaxGuid)
            $curId   = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $procSub, $idleDisGuid)
            $curMinP = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $procSub, $minProcGuid)
            $curMaxP = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $procSub, $maxProcGuid)
            $curUsb  = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $usbSub, $usbSuspGuid)
            $curAspm = [HardslateLiteNative.PowerInterop]::ReadAcDword($matchPlanGuid, $pcieSub, $aspmGuid)
            if ($curIm -ne [int]$wantIdleMax) { $changeList.Add([PSCustomObject]@{ Domain = "POWER"; Target = "Match Plan [IDLESTATEMAX AC]"; Before = [string]$curIm; After = [string]$wantIdleMax; AutoRollback = $true }) }
            if ($curId -ne 0)                 { $changeList.Add([PSCustomObject]@{ Domain = "POWER"; Target = "Match Plan [IDLEDISABLE AC]"; Before = [string]$curId; After = "0"; AutoRollback = $true }) }
            if ($curMinP -ne 100)             { $changeList.Add([PSCustomObject]@{ Domain = "POWER"; Target = "Match Plan [Min Processor State AC]"; Before = [string]$curMinP; After = "100"; AutoRollback = $true }) }
            if ($curMaxP -ne 100)             { $changeList.Add([PSCustomObject]@{ Domain = "POWER"; Target = "Match Plan [Max Processor State AC]"; Before = [string]$curMaxP; After = "100"; AutoRollback = $true }) }
            if ($curUsb -ne 0)                { $changeList.Add([PSCustomObject]@{ Domain = "POWER"; Target = "Match Plan [USB Selective Suspend AC]"; Before = [string]$curUsb; After = "0"; AutoRollback = $true }) }
            if ($curAspm -ne 0)               { $changeList.Add([PSCustomObject]@{ Domain = "POWER"; Target = "Match Plan [PCIe Link State ASPM AC]"; Before = [string]$curAspm; After = "0"; AutoRollback = $true }) }
        }

        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would provision HARDSLATE Match Power Plan ({0}) with IDLESTATEMAX={1} (2us C1E) & IDLEDISABLE=0." -f $matchPlanGuid, $wantIdleMax) -Sink $LogSink
        } else {
            if (-not $planExists) {
                $null = & powercfg.exe /duplicatescheme $script:BalancedPowerGuid $matchPlanGuid 2>&1
                $null = & powercfg.exe /changename $matchPlanGuid "HARDSLATE Match Plan (CS2)" "Deterministic C1E 2us Match Scheme" 2>&1
            }
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $procSub, $idleMaxGuid, $wantIdleMax)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $procSub, $idleDisGuid, 0)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $procSub, $minProcGuid, 100)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $procSub, $maxProcGuid, 100)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $usbSub, $usbSuspGuid, 0)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $pcieSub, $aspmGuid, 0)
            if ($curActiveScheme -eq $matchPlanGuid) {
                $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($curActiveScheme)
            }
            Write-HardslateLiteLog -Level OK -Message ("Provisioned Match Power Plan ({0}) with IDLESTATEMAX={1}, IDLEDISABLE=0." -f $matchPlanGuid, $wantIdleMax) -Sink $LogSink
        }
    }

    # 2. Dual-CCD X3D GameBar Preservation vs Standard GameBar Nexus Disable
    $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "AutoGameModeEnabled" -Value 1 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "OVERLAYS" -ChangeList $changeList
    $null = Set-HardslateRegValue -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "OVERLAYS" -ChangeList $changeList
    $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" -Name "AppCaptureEnabled" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "OVERLAYS" -ChangeList $changeList

    if ($archClass -eq 'AmdDualCcdX3d') {
        $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "UseNexusForGameBarEnabled" -Value 1 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "X3D CCD" -ChangeList $changeList
        Remove-HardslateRegValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Name "AllowGameDVR" -WhatIf $WhatIf -LogSink $LogSink -Domain "X3D CCD" -ChangeList $changeList | Out-Null
        try {
            $vcSvc = Get-Service -Name "amd3dvcacheSvc" -ErrorAction SilentlyContinue
            if ($null -ne $vcSvc -and $vcSvc.Status -ne 'Running') {
                $changeList.Add([PSCustomObject]@{ Domain = "X3D CCD"; Target = "Service [amd3dvcacheSvc]"; Before = [string]$vcSvc.Status; After = "Running"; AutoRollback = $false })
                if (-not $WhatIf) {
                    Start-Service -Name "amd3dvcacheSvc" -ErrorAction SilentlyContinue
                }
            }
        } catch {}
        Write-HardslateLiteLog -Level OK -Message "Dual-CCD X3D Guard: Kept GameBar presence & amd3dvcacheSvc active while disabling background GameDVR capture." -Sink $LogSink
    } else {
        $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "UseNexusForGameBarEnabled" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "OVERLAYS" -ChangeList $changeList
        $null = Set-HardslateRegValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Name "AllowGameDVR" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "OVERLAYS" -ChangeList $changeList
    }

    # 3. GPU HAGS, Independent Flip, MPO Integrity & Input Precision
    if (Set-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" -Name "HwSchMode" -Value 2 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "GPU" -ChangeList $changeList) {
        $changedHags = $true
    }
    Remove-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" -Name "OverlayTestMode" -WhatIf $WhatIf -LogSink $LogSink -Domain "GPU" -ChangeList $changeList | Out-Null

    $dxCur = [string](Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences" -Name "DirectXUserGlobalSettings")
    if ($dxCur -notmatch 'SwapEffectUpgradeEnable=1') {
        $newDx = if ([string]::IsNullOrWhiteSpace($dxCur)) { "SwapEffectUpgradeEnable=1;" } else { ("SwapEffectUpgradeEnable=1;" + ($dxCur -replace 'SwapEffectUpgradeEnable=\d+;?', '')).TrimEnd(';') + ";" }
        $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences" -Name "DirectXUserGlobalSettings" -Value $newDx -Kind String -WhatIf $WhatIf -LogSink $LogSink -Domain "GPU" -ChangeList $changeList
    }

    $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\Lighting" -Name "AmbientLightingEnabled" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "INPUT" -ChangeList $changeList
    $null = Set-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed" -Value "0" -Kind String -WhatIf $WhatIf -LogSink $LogSink -Domain "INPUT" -ChangeList $changeList
    $null = Set-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1" -Value "0" -Kind String -WhatIf $WhatIf -LogSink $LogSink -Domain "INPUT" -ChangeList $changeList
    $null = Set-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2" -Value "0" -Kind String -WhatIf $WhatIf -LogSink $LogSink -Domain "INPUT" -ChangeList $changeList
    if (-not $WhatIf) {
        $null = [HardslateLiteNative.SiliconInterop]::DisablePointerPrecisionLive()
    }

    # 4. Safe MMCSS (20% Responsiveness + Medium/2 Games Priority) & Win11 Timer Isolation
    $mmcssBase = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
    $mmcssGame = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"
    $null = Set-HardslateRegValue -Path $mmcssBase -Name "NetworkThrottlingIndex" -Value 0xFFFFFFFF -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "KERNEL" -ChangeList $changeList
    $null = Set-HardslateRegValue -Path $mmcssBase -Name "SystemResponsiveness" -Value 20 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "KERNEL" -ChangeList $changeList
    $null = Set-HardslateRegValue -Path $mmcssGame -Name "GPU Priority" -Value 8 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "KERNEL" -ChangeList $changeList
    $null = Set-HardslateRegValue -Path $mmcssGame -Name "Priority" -Value 2 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "KERNEL" -ChangeList $changeList
    $null = Set-HardslateRegValue -Path $mmcssGame -Name "Scheduling Category" -Value "Medium" -Kind String -WhatIf $WhatIf -LogSink $LogSink -Domain "KERNEL" -ChangeList $changeList
    $null = Set-HardslateRegValue -Path $mmcssGame -Name "SFIO Priority" -Value "Normal" -Kind String -WhatIf $WhatIf -LogSink $LogSink -Domain "KERNEL" -ChangeList $changeList

    $kernKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel"
    if (Set-HardslateRegValue -Path $kernKey -Name "GlobalTimerResolutionRequests" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "KERNEL" -ChangeList $changeList) {
        $changedTimer = $true
    }
    if (Remove-HardslateRegValue -Path $kernKey -Name "SerializeTimerExpiration" -WhatIf $WhatIf -LogSink $LogSink -Domain "KERNEL" -ChangeList $changeList) {
        $changedTimer = $true
    }

    # 5. PCIe MSI-X & Explicit Core-Safe IRQ Pinning + Multi-Queue NVMe Unchoke
    $pciNodes = @([HardslateLiteNative.UsbPciInterop]::ScanPresentPciDevices())
    $pinEnabled = [bool](Get-SafeProp $irqCfg 'enableGpuAndXhciPinning' $false)
    $gpuMatch   = [string](Get-SafeProp $irqCfg 'gpuPciMatch' '')
    $xhciMatch  = [string](Get-SafeProp $irqCfg 'xhciPciMatch' '')
    $gpuMask    = ConvertFrom-HexUInt64 -Hex ([string](Get-SafeProp $irqCfg 'gpuIrqMaskHex' '0x0'))
    $xhciMask   = ConvertFrom-HexUInt64 -Hex ([string](Get-SafeProp $irqCfg 'xhciIrqMaskHex' '0x0'))

    foreach ($p in $pciNodes) {
        $msiKey = "HKLM:\SYSTEM\CurrentControlSet\Enum\{0}\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties" -f $p.InstanceId
        $affKey = "HKLM:\SYSTEM\CurrentControlSet\Enum\{0}\Device Parameters\Interrupt Management\Affinity Policy" -f $p.InstanceId

        if ($p.DeviceClass -in @('Display', 'USB') -and $p.HwMsiSupported) {
            if (Set-HardslateRegValue -Path $msiKey -Name "MSISupported" -Value 1 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "PCIE IRQ" -ChangeList $changeList) {
                $changedPciIrq = $true
            }
        }

        if ($pinEnabled -and -not [string]::IsNullOrWhiteSpace($gpuMatch) -and $p.InstanceId -match [regex]::Escape($gpuMatch) -and $gpuMask -gt 1) {
            $maskBytes = [BitConverter]::GetBytes([uint64]$gpuMask)
            if (Set-HardslateRegValue -Path $affKey -Name "DevicePolicy" -Value 4 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "PCIE IRQ" -ChangeList $changeList) { $changedPciIrq = $true }
            if (Set-HardslateRegValue -Path $affKey -Name "AssignmentSetOverride" -Value $maskBytes -Kind Binary -WhatIf $WhatIf -LogSink $LogSink -Domain "PCIE IRQ" -ChangeList $changeList) { $changedPciIrq = $true }
        } elseif ($pinEnabled -and -not [string]::IsNullOrWhiteSpace($xhciMatch) -and $p.InstanceId -match [regex]::Escape($xhciMatch) -and $xhciMask -gt 1) {
            $maskBytes = [BitConverter]::GetBytes([uint64]$xhciMask)
            if (Set-HardslateRegValue -Path $affKey -Name "DevicePolicy" -Value 4 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink -Domain "PCIE IRQ" -ChangeList $changeList) { $changedPciIrq = $true }
            if (Set-HardslateRegValue -Path $affKey -Name "AssignmentSetOverride" -Value $maskBytes -Kind Binary -WhatIf $WhatIf -LogSink $LogSink -Domain "PCIE IRQ" -ChangeList $changeList) { $changedPciIrq = $true }
        } elseif ($p.DeviceClass -in @('SCSIAdapter', 'Net') -and $p.IrqPolicyReg -eq 4) {
            # Remove single-core choke from NVMe & RSS NICs
            if (Remove-HardslateRegValue -Path $affKey -Name "DevicePolicy" -WhatIf $WhatIf -LogSink $LogSink -Domain "PCIE IRQ" -ChangeList $changeList) { $changedPciIrq = $true }
            if (Remove-HardslateRegValue -Path $affKey -Name "AssignmentSetOverride" -WhatIf $WhatIf -LogSink $LogSink -Domain "PCIE IRQ" -ChangeList $changeList) { $changedPciIrq = $true }
        }
    }

    # 6. NIC Desired Property Map
    $nics = @(Scan-NicClassRegistry)
    $nicMatch = [string](Get-SafeProp $netCfg 'adapterMatch' '')
    $targetNic = if (-not [string]::IsNullOrWhiteSpace($nicMatch)) {
        $nics | Where-Object { $_.driverDesc -match [regex]::Escape($nicMatch) -or $_.matchingDeviceId -match [regex]::Escape($nicMatch) } | Select-Object -First 1
    } else {
        $nics | Where-Object { -not $_.isWireless -and $_.linkStatus -eq 'Up' } | Select-Object -First 1
    }
    $desProps = Get-SafeProp $netCfg 'desiredProperties'
    if ($null -ne $targetNic -and $null -ne $desProps) {
        $nicKeyPath = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}\" + $targetNic.classIndex
        foreach ($prop in $desProps.PSObject.Properties) {
            if ($targetNic.currentProperties.Contains($prop.Name)) {
                $kind = if ($prop.Name -eq 'PnPCapabilities') { 'DWord' } else { 'String' }
                $val  = if ($kind -eq 'DWord') { [int]$prop.Value } else { [string]$prop.Value }
                if (Set-HardslateRegValue -Path $nicKeyPath -Name $prop.Name -Value $val -Kind $kind -WhatIf $WhatIf -LogSink $LogSink -Domain "NETWORK" -ChangeList $changeList) {
                    $changedNic = $true
                }
            }
        }
    }

    # 7. CoreAudio 48 kHz / 24-bit + Disable_SysFx=1 (skip if already compliant)
    $eps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $wantRate = [int](Get-SafeProp $audCfg 'sampleRateHz' 48000)
    $wantBits = [int](Get-SafeProp $audCfg 'preferredBits' 24)
    $disFx    = [bool](Get-SafeProp $audCfg 'disableSysFx' $true)

    foreach ($flowSpec in @(
        @{ Flow = 'Render'; Match = [string](Get-SafeProp $audCfg 'renderMatch' '') },
        @{ Flow = 'Capture'; Match = [string](Get-SafeProp $audCfg 'captureMatch' '') }
    )) {
        $ep = if (-not [string]::IsNullOrWhiteSpace($flowSpec.Match)) {
            $eps | Where-Object { $_.Flow -eq $flowSpec.Flow -and $_.FriendlyName -match [regex]::Escape($flowSpec.Match) } | Select-Object -First 1
        } else {
            $eps | Where-Object { $_.Flow -eq $flowSpec.Flow -and ($_.IsDefaultMultimedia -or $_.IsDefaultCommunications) } | Select-Object -First 1
        }
        if ($null -ne $ep) {
            $rateOk = ([int]$ep.SampleRateHz -eq $wantRate)
            $bitsOk = ([int]$ep.BitsPerSample -eq $wantBits) -or ([int]$ep.ContainerBits -eq $wantBits) -or ($wantBits -ge 24 -and [int]$ep.BitsPerSample -ge 24)
            $fxOk   = (-not $disFx) -or ([int]$ep.DisableSysFx -eq 1)
            if ($rateOk -and $bitsOk -and $fxOk) {
                Write-HardslateLiteLog -Level 'NO-OP' -Message ("CoreAudio {0} '{1}' already locked ({2}Hz/{3}bit, SysFxOff={4})." -f $ep.Flow, $ep.FriendlyName, $ep.SampleRateHz, $ep.BitsPerSample, ($ep.DisableSysFx -eq 1)) -Sink $LogSink
                continue
            }
            $beforeAudio = "{0}Hz/{1}bit SysFxOff={2}" -f $ep.SampleRateHz, $ep.BitsPerSample, ($ep.DisableSysFx -eq 1)
            if ($WhatIf) {
                $afterAudio = "{0}Hz/{1}bit SysFxOff={2}" -f $wantRate, $wantBits, $disFx
                $changeList.Add([PSCustomObject]@{ Domain = "AUDIO"; Target = ("{0}: {1}" -f $ep.Flow, $ep.FriendlyName); Before = $beforeAudio; After = $afterAudio; AutoRollback = $true })
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would configure CoreAudio {0} '{1}' -> {2} (was {3})" -f $ep.Flow, $ep.FriendlyName, $afterAudio, $beforeAudio) -Sink $LogSink
            } else {
                $ar = [HardslateLiteNative.CoreAudioInterop]::ConfigureEndpoint($ep.Id, $wantRate, $wantBits, $disFx)
                $lvl = if ($ar.Success) { 'OK' } else { 'WARN' }
                Write-HardslateLiteLog -Level $lvl -Message ("CoreAudio {0} '{1}': {2}" -f $ep.Flow, $ep.FriendlyName, $ar.Summary) -Sink $LogSink
                if ($ar.Success -or $ar.AppliedRateHz -gt 0) {
                    $appliedBits = if ($ar.AppliedValidBits -gt 0) { $ar.AppliedValidBits } else { $wantBits }
                    $appliedRate = if ($ar.AppliedRateHz -gt 0) { $ar.AppliedRateHz } else { $wantRate }
                    $changeList.Add([PSCustomObject]@{ Domain = "AUDIO"; Target = ("{0}: {1}" -f $ep.Flow, $ep.FriendlyName); Before = $beforeAudio; After = ("{0}Hz/{1}bit SysFxOff={2}" -f $appliedRate, $appliedBits, $disFx); AutoRollback = $true })
                }
            }
        }
    }

    # 8. Strictly Opt-In Marker-Scoped CS2 autoexec.cfg + Optional Narrow Defender Exclusions
    $effectiveManageAutoexec = if ($null -ne $ManageAutoexecOverride) {
        [bool]$ManageAutoexecOverride
    } else {
        [bool](Get-SafeProp $cs2Cfg 'manageAutoexec' $false)
    }

    if ($effectiveManageAutoexec) {
        $fpsUi = [int](Get-SafeProp $cs2Cfg 'fpsMaxUi' 240)
        Deploy-HardslateTwoTierCs2Config -FpsMaxUi $fpsUi -WhatIf $WhatIf -SnapshotContext $snapCtx -ChangeList $changeList -LogSink $LogSink
    } else {
        Write-HardslateLiteLog -Level 'NO-OP' -Message "CS2 autoexec.cfg management is opt-in (disabled); player CS2 configs untouched." -Sink $LogSink
    }

    if ([bool](Get-SafeProp $cs2Cfg 'enableDefenderExclusions' $false)) {
        $steam = Resolve-SteamAndCs2Discovery
        $pathsToExclude = @()
        if (-not [string]::IsNullOrWhiteSpace($steam.Cs2InstallDir)) {
            $pathsToExclude += [System.IO.Path]::Combine($steam.Cs2InstallDir, "game")
        }
        if ([System.IO.Directory]::Exists("C:\Program Files\FACEIT AC")) {
            $pathsToExclude += "C:\Program Files\FACEIT AC"
        }

        $existingExcl = @()
        try {
            $mpPref = Get-MpPreference -ErrorAction Stop
            if ($null -ne $mpPref -and $null -ne $mpPref.ExclusionPath) {
                $existingExcl = @($mpPref.ExclusionPath | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { ([string]$_).Trim().TrimEnd('\') })
            }
        } catch {}

        $newlyAddedExcl = New-Object System.Collections.Generic.List[string]
        foreach ($ep in $pathsToExclude) {
            $epNorm = ([string]$ep).Trim().TrimEnd('\')
            $alreadyExcluded = @($existingExcl | Where-Object { $_.Equals($epNorm, [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
            if ($alreadyExcluded) {
                Write-HardslateLiteLog -Level 'NO-OP' -Message ("Defender exclusion already present: {0}" -f $ep) -Sink $LogSink
                continue
            }
            if ($WhatIf) {
                $changeList.Add([PSCustomObject]@{ Domain = "DEFENDER"; Target = ("ExclusionPath: {0}" -f $ep); Before = "(not excluded)"; After = "Excluded"; AutoRollback = $true })
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would add narrow Defender exclusion: {0}" -f $ep) -Sink $LogSink
            } else {
                try {
                    Add-MpPreference -ExclusionPath $ep -ErrorAction Stop
                    $newlyAddedExcl.Add($ep)
                    $changeList.Add([PSCustomObject]@{ Domain = "DEFENDER"; Target = ("ExclusionPath: {0}" -f $ep); Before = "(not excluded)"; After = "Excluded"; AutoRollback = $true })
                    Write-HardslateLiteLog -Level OK -Message ("Added narrow Defender exclusion: {0}" -f $ep) -Sink $LogSink
                } catch {
                    Write-HardslateLiteLog -Level WARN -Message ("Could not add Defender exclusion '{0}': {1}" -f $ep, $_.Exception.Message) -Sink $LogSink
                }
            }
        }
        if (-not $WhatIf -and $newlyAddedExcl.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($bkpFile)) {
            Add-HardslateBackupDefenderExclusions -BackupPath $bkpFile -AddedPaths $newlyAddedExcl.ToArray()
        }
    }

    $rebootRequired = ($changedPciIrq -or $changedHags -or $changedTimer)
    $rebootReasons  = New-Object System.Collections.Generic.List[string]
    if ($changedPciIrq) { $rebootReasons.Add("PCIe MSI/IRQ affinity") }
    if ($changedHags)   { $rebootReasons.Add("GPU HAGS (HwSchMode)") }
    if ($changedTimer)  { $rebootReasons.Add("Kernel timer isolation") }

    $script:LastEnforceRebootState = [PSCustomObject]@{
        RebootRequired   = $rebootRequired
        NicResetRequired = $changedNic
        RebootReasons    = $rebootReasons.ToArray()
    }

    $receiptPath = ""
    if (-not $WhatIf -and $null -ne $snapCtx) {
        $receiptPath = Write-HardslateChangeReceipt `
            -Operation "APPLY BASELINE" `
            -Profile $Profile `
            -Changes $changeList.ToArray() `
            -SnapshotPath $snapCtx.SnapshotPath `
            -GoldenSnapshotPath $snapCtx.GoldenSnapshotPath `
            -LogSink $LogSink
    }

    $resultObj = [PSCustomObject]@{
        WhatIf                = $WhatIf
        ManageAutoexecEnabled = $effectiveManageAutoexec
        Changes               = $changeList.ToArray()
        SnapshotPath          = if ($null -ne $snapCtx) { $snapCtx.SnapshotPath } else { "" }
        GoldenSnapshotPath    = if ($null -ne $snapCtx) { $snapCtx.GoldenSnapshotPath } else { "" }
        ReceiptPath           = $receiptPath
        RebootState           = $script:LastEnforceRebootState
    }
    $script:LastEnforceResult = $resultObj

    if ($WhatIf) {
        if ($rebootRequired -or $changedNic) {
            $pendingItems = New-Object System.Collections.Generic.List[string]
            foreach ($rr in $rebootReasons) { $pendingItems.Add($rr) }
            if ($changedNic) { $pendingItems.Add("NIC class properties") }
            Write-HardslateLiteLog -Level DRYRUN -Message ("Baseline dry-run complete (WhatIf=True, {0} pending change(s)). Applying pending mutations ({1}) will require a reboot or NIC reset." -f $changeList.Count, ($pendingItems -join ', ')) -Sink $LogSink
        } else {
            Write-HardslateLiteLog -Level OK -Message ("Baseline dry-run complete (WhatIf=True, {0} pending change(s)). Zero reboot-requiring mutations pending." -f $changeList.Count) -Sink $LogSink
        }
    } else {
        if ($rebootRequired -and $changedNic) {
            Write-HardslateLiteLog -Level WARN -Message ("Baseline enforcement complete ({0} change(s)). Reboot required to activate: {1} (NIC driver properties also apply on reboot)." -f $changeList.Count, ($rebootReasons -join ', ')) -Sink $LogSink
        } elseif ($rebootRequired) {
            Write-HardslateLiteLog -Level WARN -Message ("Baseline enforcement complete ({0} change(s)). Reboot required to activate: {1}." -f $changeList.Count, ($rebootReasons -join ', ')) -Sink $LogSink
        } elseif ($changedNic) {
            Write-HardslateLiteLog -Level INFO -Message ("Baseline enforcement complete ({0} change(s)). NIC class properties updated (reset Ethernet adapter or reboot to apply driver changes; no kernel reboot required)." -f $changeList.Count) -Sink $LogSink
        } else {
            Write-HardslateLiteLog -Level OK -Message ("Baseline enforcement complete ({0} change(s); no reboot or adapter reset required)." -f $changeList.Count) -Sink $LogSink
        }
    }

    if ($PassThru) {
        return $resultObj
    }
}

function Restore-HardslateCs2FilesFromSnapshot {
    param(
        [Parameter(Mandatory = $true)][object]$Snapshot,
        [object]$ChangeList = $null,
        [scriptblock]$LogSink = $null
    )
    if (($null -ne (Get-Command -Name 'Test-HardslateCs2Running' -ErrorAction SilentlyContinue)) -and (Test-HardslateCs2Running)) {
        throw "Counter-Strike 2 (cs2.exe) is currently running. Close CS2 completely before restoring CS2 files so Steam Cloud cannot race the restore."
    }

    $cs2Entries = @(Get-SafeProp $Snapshot 'cs2Files' @())
    if ($cs2Entries.Count -gt 0) {
        foreach ($entry in $cs2Entries) {
            $key     = [string](Get-SafeProp $entry 'key' '')
            $srcPath = [string](Get-SafeProp $entry 'sourcePath' '')
            $existed = [bool](Get-SafeProp $entry 'existedBefore' $false)
            if ([string]::IsNullOrWhiteSpace($srcPath)) { continue }

            if ($existed) {
                $archPath = [string](Get-SafeProp $entry 'archivePath' '')
                $wantSha  = ([string](Get-SafeProp $entry 'sha256' '')).ToUpperInvariant()
                $wasRo    = [bool](Get-SafeProp $entry 'wasReadOnly' $false)
                if ([string]::IsNullOrWhiteSpace($archPath) -or -not [System.IO.File]::Exists($archPath)) {
                    throw ("Cannot restore CS2 file '{0}': archived backup missing at '{1}'." -f $srcPath, $archPath)
                }
                $archSha = Get-HardslateFileSha256 -Path $archPath
                if (-not [string]::IsNullOrWhiteSpace($wantSha) -and $archSha -ne $wantSha) {
                    throw ("Cannot restore CS2 file '{0}': archive SHA-256 verification failed." -f $srcPath)
                }

                $alreadyMatches = $false
                if ([System.IO.File]::Exists($srcPath)) {
                    $curSha = Get-HardslateFileSha256 -Path $srcPath
                    if ($curSha -eq $archSha) {
                        $alreadyMatches = $true
                    }
                }
                if ($alreadyMatches) {
                    Write-HardslateLiteLog -Level 'NO-OP' -Message ("CS2 file already matches snapshot ({0}): {1}" -f $key, $srcPath) -Sink $LogSink
                    continue
                }

                $parent = [System.IO.Path]::GetDirectoryName($srcPath)
                if (-not [string]::IsNullOrWhiteSpace($parent) -and -not [System.IO.Directory]::Exists($parent)) {
                    $null = [System.IO.Directory]::CreateDirectory($parent)
                }
                if ([System.IO.File]::Exists($srcPath)) {
                    $attr = [System.IO.File]::GetAttributes($srcPath)
                    if (($attr -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                        [System.IO.File]::SetAttributes($srcPath, ($attr -bxor [System.IO.FileAttributes]::ReadOnly))
                    }
                }
                $null = Copy-HardslateFileVerbatimVerified -SourcePath $archPath -DestPath $srcPath -DisallowOverwrite $false
                if ($wasRo) {
                    $attrNew = [System.IO.File]::GetAttributes($srcPath)
                    [System.IO.File]::SetAttributes($srcPath, ($attrNew -bor [System.IO.FileAttributes]::ReadOnly))
                }
                if ($null -ne $ChangeList) {
                    $null = $ChangeList.Add([PSCustomObject]@{ Domain = "CS2 ROLLBACK"; Target = $srcPath; Before = "Modified/Missing"; After = ("Restored verbatim (SHA-256 {0}...)" -f $archSha.Substring(0, 12)); AutoRollback = $true })
                }
                Write-HardslateLiteLog -Level OK -Message ("Restored verbatim CS2 file ({0}) -> {1}" -f $key, $srcPath) -Sink $LogSink
            } else {
                # Only remove newly created HARDSLATE-managed files (never delete Steam-created vcfg/video files)
                if ($key -in @('autoexec', 'hardslate_prefs') -and [System.IO.File]::Exists($srcPath)) {
                    $attr = [System.IO.File]::GetAttributes($srcPath)
                    if (($attr -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                        [System.IO.File]::SetAttributes($srcPath, ($attr -bxor [System.IO.FileAttributes]::ReadOnly))
                    }
                    [System.IO.File]::Delete($srcPath)
                    if ($null -ne $ChangeList) {
                        $null = $ChangeList.Add([PSCustomObject]@{ Domain = "CS2 ROLLBACK"; Target = $srcPath; Before = "Newly created after snapshot"; After = "(deleted)"; AutoRollback = $true })
                    }
                    Write-HardslateLiteLog -Level OK -Message ("Deleted newly created CS2 file ({0}) -> {1}" -f $key, $srcPath) -Sink $LogSink
                }
            }
        }
        return
    }

    # Legacy v1.3.0 snapshot fallback
    $paths  = Get-HardslateBackupPaths
    $hadAe  = [bool](Get-SafeProp $Snapshot 'hadAutoexec' $false)
    $aePath = [string](Get-SafeProp $Snapshot 'autoexecPath' '')
    $aeCopy = [System.IO.Path]::Combine($paths.BackupsDir, "autoexec.pre-hardslate.cfg")
    if ($hadAe -and [System.IO.File]::Exists($aeCopy) -and -not [string]::IsNullOrWhiteSpace($aePath)) {
        Write-HardslateUtf8FileAtomic -Path $aePath -Content (Read-HardslateUtf8File -Path $aeCopy) -DisallowOverwrite $false
        Write-HardslateLiteLog -Level OK -Message ("Restored original autoexec.cfg (legacy backup) -> {0}" -f $aePath) -Sink $LogSink
    } elseif (-not $hadAe -and -not [string]::IsNullOrWhiteSpace($aePath) -and [System.IO.File]::Exists($aePath)) {
        $curAe = Read-HardslateUtf8File -Path $aePath
        if ($curAe.StartsWith("// HARDSLATE") -or $curAe.StartsWith("// >>> HARDSLATE-ENGINE-BEGIN")) {
            [System.IO.File]::Delete($aePath)
            Write-HardslateLiteLog -Level OK -Message ("Removed HARDSLATE-generated autoexec.cfg -> {0}" -f $aePath) -Sink $LogSink
        }
    }
}

function Restore-HardslatePreApplyBackup {
    param(
        [ValidateSet('Golden', 'Latest', 'Explicit')]
        [string]$Target = 'Golden',
        [string]$SnapshotPath = "",
        [switch]$Cs2FilesOnly,
        [scriptblock]$LogSink = $null
    )
    Initialize-HardslateLiteNative
    if (($null -ne (Get-Command -Name 'Test-HardslateCs2Running' -ErrorAction SilentlyContinue)) -and (Test-HardslateCs2Running)) {
        throw "Counter-Strike 2 (cs2.exe) is currently running. Close CS2 completely before restoring system backup."
    }
    if (-not $Cs2FilesOnly -and -not (Test-HardslateLiteAdmin)) {
        throw "Administrator privileges are required to restore system backup."
    }

    $paths = Get-HardslateBackupPaths
    $bkpFile = ""
    if ($Target -eq 'Explicit') {
        $bkpFile = $SnapshotPath
    } elseif ($Target -eq 'Latest') {
        if ([System.IO.File]::Exists($paths.LatestPointerPath)) {
            $ptr = (Read-HardslateUtf8File -Path $paths.LatestPointerPath) | ConvertFrom-Json
            $bkpFile = [string](Get-SafeProp $ptr 'latestSnapshotPath' '')
        }
        if ([string]::IsNullOrWhiteSpace($bkpFile) -or -not [System.IO.File]::Exists($bkpFile)) {
            if ([System.IO.File]::Exists($paths.GoldenSnapshotPath)) { $bkpFile = $paths.GoldenSnapshotPath }
            elseif ([System.IO.File]::Exists($paths.LegacySnapshotPath)) { $bkpFile = $paths.LegacySnapshotPath }
        }
    } else {
        # Default 'Golden': full pre-HARDSLATE restore from immutable original snapshot
        if ([System.IO.File]::Exists($paths.GoldenSnapshotPath)) {
            $bkpFile = $paths.GoldenSnapshotPath
        } elseif ([System.IO.File]::Exists($paths.LatestPointerPath)) {
            $ptr = (Read-HardslateUtf8File -Path $paths.LatestPointerPath) | ConvertFrom-Json
            $bkpFile = [string](Get-SafeProp $ptr 'latestSnapshotPath' '')
        } elseif ([System.IO.File]::Exists($paths.LegacySnapshotPath)) {
            $bkpFile = $paths.LegacySnapshotPath
        }
    }

    if ([string]::IsNullOrWhiteSpace($bkpFile) -or -not [System.IO.File]::Exists($bkpFile)) {
        throw "No pre-enforcement backup snapshot found on this machine."
    }

    $null = Test-HardslateSnapshotIntegrity -SnapshotPath $bkpFile -VerifyAgainstLiveSource $false
    $snap = (Read-HardslateUtf8File -Path $bkpFile) | ConvertFrom-Json
    $restoreChanges = New-Object System.Collections.Generic.List[object]

    if ($Cs2FilesOnly) {
        Restore-HardslateCs2FilesFromSnapshot -Snapshot $snap -ChangeList $restoreChanges -LogSink $LogSink
        $null = Write-HardslateChangeReceipt -Operation ("ROLLBACK CS2 FILES ({0})" -f $Target.ToUpperInvariant()) -Changes $restoreChanges.ToArray() -SnapshotPath $bkpFile -GoldenSnapshotPath $paths.GoldenSnapshotPath -LogSink $LogSink
        Write-HardslateLiteLog -Level OK -Message ("CS2 file rollback complete ({0} change(s))." -f $restoreChanges.Count) -Sink $LogSink
        return
    }

    $reg = Get-SafeProp $snap 'registry'
    $restoreMap = @(
        @{ Key = "HwSchMode";                     Path = "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers"; Name = "HwSchMode"; Kind = "DWord" },
        @{ Key = "OverlayTestMode";               Path = "HKLM:\SOFTWARE\Microsoft\Windows\Dwm"; Name = "OverlayTestMode"; Kind = "DWord" },
        @{ Key = "DirectXUserGlobalSettings";     Path = "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences"; Name = "DirectXUserGlobalSettings"; Kind = "String" },
        @{ Key = "AutoGameModeEnabled";           Path = "HKCU:\Software\Microsoft\GameBar"; Name = "AutoGameModeEnabled"; Kind = "DWord" },
        @{ Key = "UseNexusForGameBarEnabled";     Path = "HKCU:\Software\Microsoft\GameBar"; Name = "UseNexusForGameBarEnabled"; Kind = "DWord" },
        @{ Key = "AllowGameDVR";                  Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR"; Name = "AllowGameDVR"; Kind = "DWord" },
        @{ Key = "AppCaptureEnabled";             Path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR"; Name = "AppCaptureEnabled"; Kind = "DWord" },
        @{ Key = "GameDVR_Enabled";               Path = "HKCU:\System\GameConfigStore"; Name = "GameDVR_Enabled"; Kind = "DWord" },
        @{ Key = "AmbientLightingEnabled";        Path = "HKCU:\Software\Microsoft\Lighting"; Name = "AmbientLightingEnabled"; Kind = "DWord" },
        @{ Key = "MouseSpeed";                    Path = "HKCU:\Control Panel\Mouse"; Name = "MouseSpeed"; Kind = "String" },
        @{ Key = "MouseThreshold1";               Path = "HKCU:\Control Panel\Mouse"; Name = "MouseThreshold1"; Kind = "String" },
        @{ Key = "MouseThreshold2";               Path = "HKCU:\Control Panel\Mouse"; Name = "MouseThreshold2"; Kind = "String" },
        @{ Key = "NetworkThrottlingIndex";        Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"; Name = "NetworkThrottlingIndex"; Kind = "DWord" },
        @{ Key = "SystemResponsiveness";          Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"; Name = "SystemResponsiveness"; Kind = "DWord" },
        @{ Key = "GamesGpuPriority";              Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"; Name = "GPU Priority"; Kind = "DWord" },
        @{ Key = "GamesPriority";                 Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"; Name = "Priority"; Kind = "DWord" },
        @{ Key = "GamesSchedulingCategory";       Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"; Name = "Scheduling Category"; Kind = "String" },
        @{ Key = "GamesSfioPriority";             Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"; Name = "SFIO Priority"; Kind = "String" },
        @{ Key = "GlobalTimerResolutionRequests"; Path = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel"; Name = "GlobalTimerResolutionRequests"; Kind = "DWord" },
        @{ Key = "SerializeTimerExpiration";      Path = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel"; Name = "SerializeTimerExpiration"; Kind = "DWord" }
    )

    foreach ($item in $restoreMap) {
        if ($null -eq $reg -or $null -eq $reg.PSObject.Properties[$item.Key]) { continue }
        $val = $reg.PSObject.Properties[$item.Key].Value
        if ($null -ne $val) {
            $null = Set-HardslateRegValue -Path $item.Path -Name $item.Name -Value $val -Kind $item.Kind -WhatIf $false -LogSink $LogSink -Domain "REGISTRY ROLLBACK" -ChangeList $restoreChanges
        } else {
            $null = Remove-HardslateRegValue -Path $item.Path -Name $item.Name -WhatIf $false -LogSink $LogSink -Domain "REGISTRY ROLLBACK" -ChangeList $restoreChanges
        }
    }

    if ($null -ne $reg -and $null -ne $reg.PSObject.Properties['MouseSpeed']) {
        $mSpd = 0; $mT1 = 0; $mT2 = 0
        $null = [int]::TryParse([string](Get-SafeProp $reg 'MouseSpeed' '0'), [ref]$mSpd)
        $null = [int]::TryParse([string](Get-SafeProp $reg 'MouseThreshold1' '0'), [ref]$mT1)
        $null = [int]::TryParse([string](Get-SafeProp $reg 'MouseThreshold2' '0'), [ref]$mT2)
        $null = [HardslateLiteNative.SiliconInterop]::SetMouseParametersLive($mT1, $mT2, $mSpd)
    }

    $pciIrqs = @(Get-SafeProp $snap 'pcieInterrupts' @())
    foreach ($pi in $pciIrqs) {
        $iid = [string](Get-SafeProp $pi 'instanceId' '')
        if ([string]::IsNullOrWhiteSpace($iid)) { continue }
        $msiKey = "HKLM:\SYSTEM\CurrentControlSet\Enum\{0}\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties" -f $iid
        $affKey = "HKLM:\SYSTEM\CurrentControlSet\Enum\{0}\Device Parameters\Interrupt Management\Affinity Policy" -f $iid
        $msiVal = Get-SafeProp $pi 'msiSupported'
        if ($null -ne $msiVal) {
            $null = Set-HardslateRegValue -Path $msiKey -Name "MSISupported" -Value ([int]$msiVal) -Kind DWord -WhatIf $false -LogSink $LogSink -Domain "PCIE ROLLBACK" -ChangeList $restoreChanges
        } else {
            $null = Remove-HardslateRegValue -Path $msiKey -Name "MSISupported" -WhatIf $false -LogSink $LogSink -Domain "PCIE ROLLBACK" -ChangeList $restoreChanges
        }
        $polVal = Get-SafeProp $pi 'devicePolicy'
        if ($null -ne $polVal) {
            $null = Set-HardslateRegValue -Path $affKey -Name "DevicePolicy" -Value ([int]$polVal) -Kind DWord -WhatIf $false -LogSink $LogSink -Domain "PCIE ROLLBACK" -ChangeList $restoreChanges
        } else {
            $null = Remove-HardslateRegValue -Path $affKey -Name "DevicePolicy" -WhatIf $false -LogSink $LogSink -Domain "PCIE ROLLBACK" -ChangeList $restoreChanges
        }
        $mB64 = [string](Get-SafeProp $pi 'assignmentSetBase64' '')
        if (-not [string]::IsNullOrWhiteSpace($mB64)) {
            $null = Set-HardslateRegValue -Path $affKey -Name "AssignmentSetOverride" -Value ([Convert]::FromBase64String($mB64)) -Kind Binary -WhatIf $false -LogSink $LogSink -Domain "PCIE ROLLBACK" -ChangeList $restoreChanges
        } else {
            $null = Remove-HardslateRegValue -Path $affKey -Name "AssignmentSetOverride" -WhatIf $false -LogSink $LogSink -Domain "PCIE ROLLBACK" -ChangeList $restoreChanges
        }
    }

    $nicAdapters = @(Get-SafeProp $snap 'nicAdapters' @())
    foreach ($na in $nicAdapters) {
        $cIdx = [string](Get-SafeProp $na 'classIndex' '')
        $nProps = Get-SafeProp $na 'properties'
        if ([string]::IsNullOrWhiteSpace($cIdx) -or $null -eq $nProps) { continue }
        $nicKeyPath = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}\" + $cIdx
        if (-not (Test-Path -LiteralPath $nicKeyPath)) { continue }
        foreach ($prop in $nProps.PSObject.Properties) {
            $kind = if ($prop.Name -eq 'PnPCapabilities') { 'DWord' } else { 'String' }
            $val  = if ($kind -eq 'DWord') { [int]$prop.Value } else { [string]$prop.Value }
            $null = Set-HardslateRegValue -Path $nicKeyPath -Name $prop.Name -Value $val -Kind $kind -WhatIf $false -LogSink $LogSink -Domain "NIC ROLLBACK" -ChangeList $restoreChanges
        }
    }

    # Symmetrical CoreAudio Format, DisableSysFx & Default Role Rollback
    $liveAudioEps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $audioEndpoints = @(Get-SafeProp $snap 'coreAudioEndpoints' @())
    foreach ($ae in $audioEndpoints) {
        $epId = [string](Get-SafeProp $ae 'id' '')
        if ([string]::IsNullOrWhiteSpace($epId)) { continue }
        $liveEp = $liveAudioEps | Where-Object { ([string]$_.Id).Equals($epId, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
        if ($null -eq $liveEp) { continue }

        $priorRate = [int](Get-SafeProp $ae 'sampleRateHz' 0)
        $priorBits = [int](Get-SafeProp $ae 'bitsPerSample' 0)
        $priorFx   = [int](Get-SafeProp $ae 'disableSysFx' (Get-SafeProp $ae 'priorDisableSysFx' -1))
        $sameRate  = ($priorRate -le 0 -or [int]$liveEp.SampleRateHz -eq $priorRate)
        $sameBits  = ($priorBits -le 0 -or [int]$liveEp.BitsPerSample -eq $priorBits)
        $sameFx    = ($priorFx -lt 0 -or [int]$liveEp.DisableSysFx -eq $priorFx)
        if ($sameRate -and $sameBits -and $sameFx) { continue }

        try {
            $epLabel = [string](Get-SafeProp $ae 'friendlyName' $epId)
            $restOk = [HardslateLiteNative.CoreAudioInterop]::RestoreEndpointFormatAndSysFx($epId, $priorRate, $priorBits, $priorFx)
            if ($restOk) {
                $restoreChanges.Add([PSCustomObject]@{ Domain = "AUDIO ROLLBACK"; Target = $epLabel; Before = ("{0}Hz/{1}bit SysFxOff={2}" -f $liveEp.SampleRateHz, $liveEp.BitsPerSample, ($liveEp.DisableSysFx -eq 1)); After = ("{0}Hz/{1}bit SysFx={2}" -f $priorRate, $priorBits, $priorFx); AutoRollback = $true })
            }
            Write-HardslateLiteLog -Level $(if ($restOk) { 'OK' } else { 'WARN' }) -Message ("Restored CoreAudio endpoint ({0}Hz/{1}bit, SysFx={2}) -> '{3}'" -f $priorRate, $priorBits, $priorFx, $epLabel) -Sink $LogSink
        } catch {
            Write-HardslateLiteLog -Level WARN -Message ("CoreAudio endpoint rollback skipped for '{0}': {1}" -f $epId, $_.Exception.Message) -Sink $LogSink
        }
    }

    $audDefs = Get-SafeProp $snap 'coreAudioDefaults'
    if ($null -ne $audDefs) {
        $renMult = [string](Get-SafeProp $audDefs 'renderMultimediaId' '')
        $renComm = [string](Get-SafeProp $audDefs 'renderCommunicationsId' '')
        $capMult = [string](Get-SafeProp $audDefs 'captureMultimediaId' '')
        $capComm = [string](Get-SafeProp $audDefs 'captureCommunicationsId' '')
        if (-not [string]::IsNullOrWhiteSpace($renMult)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($renMult, 0)
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($renMult, 1)
        }
        if (-not [string]::IsNullOrWhiteSpace($renComm)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($renComm, 2)
        }
        if (-not [string]::IsNullOrWhiteSpace($capMult)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($capMult, 0)
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($capMult, 1)
        }
        if (-not [string]::IsNullOrWhiteSpace($capComm)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($capComm, 2)
        }
    }

    # Symmetrical Windows Balanced AC Restore & Match Power Plan Cleanup/Restore
    $procSub     = "54533251-82be-4824-96c1-47b60b740d00"
    $idleMaxGuid = "9943e905-9a30-4ec1-9b99-44dd3b76f7a2"
    $idleDisGuid = "5d76a2ca-e8c0-402f-a133-2158492d58ad"
    $minProcGuid = "893dee8e-2bef-41e0-89c6-b55d0929964c"
    $maxProcGuid = "bc5038f7-23e0-4960-96da-33abaf5935ec"
    $usbSub      = "2a737441-1930-4402-8d77-b2bebba308a3"
    $usbSuspGuid = "48e6b7a6-50f5-4782-a5d4-53bb8f07e226"
    $pcieSub     = "501a4d13-42af-4429-9fd1-a8218c268e20"
    $aspmGuid    = "ee12f906-d277-404b-b6da-e5fa1a576df5"

    $balSnap = Get-SafeProp $snap 'balancedPower'
    if ($null -ne $balSnap) {
        $prevUsbAc  = [int](Get-SafeProp $balSnap 'usbSelectiveSuspendAc' -1)
        $prevAspmAc = [int](Get-SafeProp $balSnap 'pcieAspmAc' -1)
        if ($prevUsbAc -ge 0) {
            $curU = [HardslateLiteNative.PowerInterop]::ReadAcDword($script:BalancedPowerGuid, $usbSub, $usbSuspGuid)
            if ($curU -ne $prevUsbAc) {
                $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($script:BalancedPowerGuid, $usbSub, $usbSuspGuid, [uint32]$prevUsbAc)
                $restoreChanges.Add([PSCustomObject]@{ Domain = "POWER ROLLBACK"; Target = "Balanced Plan [USB Selective Suspend AC]"; Before = [string]$curU; After = [string]$prevUsbAc; AutoRollback = $true })
            }
        }
        if ($prevAspmAc -ge 0) {
            $curA = [HardslateLiteNative.PowerInterop]::ReadAcDword($script:BalancedPowerGuid, $pcieSub, $aspmGuid)
            if ($curA -ne $prevAspmAc) {
                $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($script:BalancedPowerGuid, $pcieSub, $aspmGuid, [uint32]$prevAspmAc)
                $restoreChanges.Add([PSCustomObject]@{ Domain = "POWER ROLLBACK"; Target = "Balanced Plan [PCIe ASPM AC]"; Before = [string]$curA; After = [string]$prevAspmAc; AutoRollback = $true })
            }
        }
    }

    $hasMatchExistedProp = ($null -ne $snap.PSObject.Properties['matchPlanExistedBefore'])
    $matchExistedBefore  = [bool](Get-SafeProp $snap 'matchPlanExistedBefore' $true)
    $snapMatchGuid       = ([string](Get-SafeProp $snap 'matchPowerPlanGuid' $script:DefaultMatchPowerGuid)).Trim().Trim('{', '}').ToLowerInvariant()
    $shouldDeleteMatch   = $hasMatchExistedProp -and (-not $matchExistedBefore) -and (-not [string]::IsNullOrWhiteSpace($snapMatchGuid)) -and ($snapMatchGuid -ne $script:BalancedPowerGuid)

    $restoreScheme = ([string](Get-SafeProp $snap 'activeScheme' $script:BalancedPowerGuid)).Trim().Trim('{', '}').ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($restoreScheme) -or ($shouldDeleteMatch -and $restoreScheme -eq $snapMatchGuid)) {
        $restoreScheme = $script:BalancedPowerGuid
    }

    if ($shouldDeleteMatch) {
        $curActive = ([string][HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()).Trim().ToLowerInvariant()
        if ($curActive -eq $snapMatchGuid) {
            $fallbackPreSwitch = if ([HardslateLiteNative.PowerInterop]::SchemeExists($restoreScheme)) { $restoreScheme } else { $script:BalancedPowerGuid }
            $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($fallbackPreSwitch)
        }
        if ([HardslateLiteNative.PowerInterop]::SchemeExists($snapMatchGuid)) {
            $null = & powercfg.exe /delete $snapMatchGuid 2>&1
            $restoreChanges.Add([PSCustomObject]@{ Domain = "POWER ROLLBACK"; Target = ("Match Power Plan ({0})" -f $snapMatchGuid); Before = "Provisioned"; After = "(deleted)"; AutoRollback = $true })
            Write-HardslateLiteLog -Level OK -Message ("Deleted HARDSLATE-provisioned Match Power Plan ({0})." -f $snapMatchGuid) -Sink $LogSink
        }
    } elseif ($matchExistedBefore -and [HardslateLiteNative.PowerInterop]::SchemeExists($snapMatchGuid)) {
        $mpSet = Get-SafeProp $snap 'matchPlanSettings'
        if ($null -ne $mpSet) {
            foreach ($ms in @(
                @{ Prop = 'idleStateMax';          Sub = $procSub; Set = $idleMaxGuid },
                @{ Prop = 'idleDisable';           Sub = $procSub; Set = $idleDisGuid },
                @{ Prop = 'minProcAc';             Sub = $procSub; Set = $minProcGuid },
                @{ Prop = 'maxProcAc';             Sub = $procSub; Set = $maxProcGuid },
                @{ Prop = 'usbSelectiveSuspendAc'; Sub = $usbSub;  Set = $usbSuspGuid },
                @{ Prop = 'pcieAspmAc';            Sub = $pcieSub; Set = $aspmGuid }
            )) {
                $pv = [int](Get-SafeProp $mpSet $ms.Prop -1)
                if ($pv -ge 0) {
                    $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($snapMatchGuid, $ms.Sub, $ms.Set, [uint32]$pv)
                }
            }
        }
    }

    $curActiveFinal = ([string][HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()).Trim().ToLowerInvariant()
    $finalScheme = if ([HardslateLiteNative.PowerInterop]::SchemeExists($restoreScheme)) { $restoreScheme } else { $script:BalancedPowerGuid }
    if ($curActiveFinal -ne $finalScheme) {
        $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($finalScheme)
        $restoreChanges.Add([PSCustomObject]@{ Domain = "POWER ROLLBACK"; Target = "Active Power Scheme"; Before = $curActiveFinal; After = $finalScheme; AutoRollback = $true })
    }

    # Symmetrical Removal of Newly Added Defender Exclusions Only (never remove pre-existing exclusions)
    $beforeDefSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($bp in @(Get-SafeProp $snap 'defenderExclusionsBefore' @())) {
        $bn = ([string]$bp).Trim().TrimEnd('\')
        if (-not [string]::IsNullOrWhiteSpace($bn)) { $null = $beforeDefSet.Add($bn) }
    }
    $addedDefAll = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($dp in @(Get-SafeProp $snap 'defenderExclusionsAdded' @())) {
        $dn = ([string]$dp).Trim()
        if (-not [string]::IsNullOrWhiteSpace($dn)) { $null = $addedDefAll.Add($dn) }
    }
    if ($Target -eq 'Golden' -and [System.IO.Directory]::Exists($paths.HistoryDir)) {
        foreach ($hf in @(Get-ChildItem -LiteralPath $paths.HistoryDir -Filter "snapshot-*.json" -File -ErrorAction SilentlyContinue)) {
            try {
                $hObj = (Read-HardslateUtf8File -Path $hf.FullName) | ConvertFrom-Json
                foreach ($dp in @(Get-SafeProp $hObj 'defenderExclusionsAdded' @())) {
                    $dn = ([string]$dp).Trim()
                    if (-not [string]::IsNullOrWhiteSpace($dn)) { $null = $addedDefAll.Add($dn) }
                }
            } catch {}
        }
    }
    foreach ($defPath in $addedDefAll) {
        $norm = $defPath.TrimEnd('\')
        if ($beforeDefSet.Contains($norm)) { continue }
        try {
            Remove-MpPreference -ExclusionPath $defPath -ErrorAction SilentlyContinue
            $restoreChanges.Add([PSCustomObject]@{ Domain = "DEFENDER ROLLBACK"; Target = ("ExclusionPath: {0}" -f $defPath); Before = "Excluded (added by HARDSLATE)"; After = "(removed)"; AutoRollback = $true })
            Write-HardslateLiteLog -Level OK -Message ("Removed HARDSLATE-added Defender exclusion: {0}" -f $defPath) -Sink $LogSink
        } catch {}
    }

    # Symmetrical CS2 Files Restore (verbatim SHA-256 verified copies + deletion of newly created HARDSLATE files)
    Restore-HardslateCs2FilesFromSnapshot -Snapshot $snap -ChangeList $restoreChanges -LogSink $LogSink

    $null = Write-HardslateChangeReceipt `
        -Operation ("ROLLBACK ({0})" -f $Target.ToUpperInvariant()) `
        -Changes $restoreChanges.ToArray() `
        -SnapshotPath $bkpFile `
        -GoldenSnapshotPath $paths.GoldenSnapshotPath `
        -LogSink $LogSink

    Write-HardslateLiteLog -Level OK -Message ("Rollback snapshot ({0}) restored cleanly ({1} change(s))." -f $Target, $restoreChanges.Count) -Sink $LogSink
}


# ============================================================================
# HARDSLATE // MODULE 04: REVERSIBLE LAYER-2 MATCH MODE & DESKTOP SHORTCUT
# Symmetrical Power / Display / Audio Lock & Rollback | Zero Anti-Cheat Touch
# ============================================================================

function Get-HardslateMatchStatePath {
    return [System.IO.Path]::Combine((Get-HardslateStateBaseDir), "state", "match-state.json")
}

function Get-HardslateMatchState {
    $p = Get-HardslateMatchStatePath
    if (-not [System.IO.File]::Exists($p)) {
        return [PSCustomObject]@{ matchModeActive = $false }
    }
    try {
        return ((Read-HardslateUtf8File -Path $p) | ConvertFrom-Json)
    } catch {
        return [PSCustomObject]@{ matchModeActive = $false }
    }
}

function Enter-HardslateMatchMode {
    param(
        [object]$Profile = $null,
        [bool]$WhatIf = $false,
        [bool]$FenceVoip = $true,
        [bool]$CloseBrowsers = $false,
        [scriptblock]$LogSink = $null
    )
    Initialize-HardslateLiteNative
    if (-not $WhatIf -and (Test-HardslateCs2Running)) {
        Write-HardslateLiteLog -Level WARN -Message "Counter-Strike 2 (cs2.exe) is running - close CS2 before switching Match Mode display/audio state." -Sink $LogSink
        return
    }
    if ($null -eq $Profile) {
        $Profile = Get-ActiveOrAutoHardslateProfile
    }

    # Fail-closed centralized pre-mutation snapshot gate before any live Match Mode mutation
    $snapCtx = $null
    if (-not $WhatIf) {
        $snapCtx = Invoke-HardslatePreMutationSnapshotGate -Profile $Profile -Reason "EnterMatchMode" -LogSink $LogSink
    }

    $cpuCfg  = Get-SafeProp $Profile 'cpu'
    $dispCfg = Get-SafeProp $Profile 'display'
    $audCfg  = Get-SafeProp $Profile 'audio'

    $topo    = [HardslateLiteNative.SiliconInterop]::QueryTopology()
    $cpuName = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "ProcessorNameString")).Trim()
    $cpuVen  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()
    $liveArch = Resolve-CpuArchitectureClass -Vendor $cpuVen -ModelName $cpuName -Topo $topo
    $archClass = [string](Get-SafeProp $cpuCfg 'architectureClass' $liveArch)

    Write-HardslateLiteLog -Level INFO -Message ("Arming Match Mode (Profile='{0}', Arch='{1}', WhatIf={2})..." -f (Get-SafeProp $Profile 'codename' 'AUTO'), $archClass, $WhatIf) -Sink $LogSink

    $matchChanges = New-Object System.Collections.Generic.List[object]
    $existingMatchState = Get-HardslateMatchState
    $alreadyArmed = [bool](Get-SafeProp $existingMatchState 'matchModeActive' $false)
    if ($alreadyArmed -and -not $WhatIf) {
        Write-HardslateLiteLog -Level INFO -Message "Match Mode already armed; preserving original Work Desk rollback snapshot." -Sink $LogSink
    }

    $curSchemeNow = ([string][HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()).Trim().ToLowerInvariant()
    $prevScheme = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousPowerGuid' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousPowerGuid' '')
    } else {
        $curSchemeNow
    }
    $dispSnap = $null
    if (-not $alreadyArmed) {
        try { $dispSnap = [HardslateLiteNative.DisplayInterop]::CaptureActiveLayout() } catch {}
    }

    $eps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $prevRenderMult  = ($eps | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultMultimedia } | Select-Object -First 1)
    $prevRenderComm  = ($eps | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultCommunications } | Select-Object -First 1)
    $prevCaptureMult = ($eps | Where-Object { $_.Flow -eq 'Capture' -and $_.IsDefaultMultimedia } | Select-Object -First 1)
    $prevCaptureComm = ($eps | Where-Object { $_.Flow -eq 'Capture' -and ($_.IsDefaultCommunications -or $_.IsDefaultMultimedia) } | Select-Object -First 1)

    $savedPrevRenderId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousRenderId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousRenderId' '')
    } elseif ($null -ne $prevRenderMult) { $prevRenderMult.Id } else { "" }
    $savedPrevRenderCommId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousRenderCommId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousRenderCommId' '')
    } elseif ($null -ne $prevRenderComm) { $prevRenderComm.Id } else { $savedPrevRenderId }
    $savedPrevCaptureId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousCaptureId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousCaptureId' '')
    } elseif ($null -ne $prevCaptureComm) { $prevCaptureComm.Id } else { "" }
    $savedPrevCaptureMultId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousCaptureMultId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousCaptureMultId' '')
    } elseif ($null -ne $prevCaptureMult) { $prevCaptureMult.Id } else { $savedPrevCaptureId }

    # 1. Power Scheme Switch
    $useMatchPlan  = [bool](Get-SafeProp $cpuCfg 'useMatchPowerPlan' ($archClass -notin @('AmdSingleCcdX3d', 'AmdDualCcdX3d')))
    $matchPlanGuid = ([string](Get-SafeProp $cpuCfg 'matchPowerPlanGuid' $script:DefaultMatchPowerGuid)).ToLowerInvariant()
    if ($archClass -in @('AmdSingleCcdX3d', 'AmdDualCcdX3d')) {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message "Would lock Windows Balanced scheme for Ryzen X3D CPPC & V-Cache scheduler." -Sink $LogSink
        } else {
            if ($curSchemeNow -ne $script:BalancedPowerGuid) {
                $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($script:BalancedPowerGuid)
                $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH POWER"; Target = "Active Power Scheme"; Before = $curSchemeNow; After = ($script:BalancedPowerGuid + " (Balanced)"); AutoRollback = $true })
            }
            Write-HardslateLiteLog -Level OK -Message "Ryzen X3D CPPC Balanced scheme active." -Sink $LogSink
        }
    } elseif ($useMatchPlan) {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would switch active power scheme -> {0} (2us C1E Match Plan)." -f $matchPlanGuid) -Sink $LogSink
        } else {
            if ([HardslateLiteNative.PowerInterop]::SchemeExists($matchPlanGuid)) {
                if ($curSchemeNow -ne $matchPlanGuid) {
                    $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($matchPlanGuid)
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH POWER"; Target = "Active Power Scheme"; Before = $curSchemeNow; After = $matchPlanGuid; AutoRollback = $true })
                }
                Write-HardslateLiteLog -Level OK -Message ("Activated Match Power Scheme ({0})." -f $matchPlanGuid) -Sink $LogSink
            } else {
                Write-HardslateLiteLog -Level WARN -Message "Match Power Plan not provisioned yet; click 3. APPLY BASELINE once as Administrator." -Sink $LogSink
            }
        }
    }

    # 2. Display Routing & Refresh Rate Lock
    $dispMode   = [string](Get-SafeProp $dispCfg 'mode' 'SharedPrimary')
    $monMatch   = [string](Get-SafeProp $dispCfg 'matchMonitorMatch' '')
    $targetHz   = [int](Get-SafeProp $dispCfg 'targetRefreshHz' 144)
    $detachSec  = [bool](Get-SafeProp $dispCfg 'detachSecondariesInMatch' $false)
    $activeDisps = @([HardslateLiteNative.DisplayInterop]::GetDisplays($true))
    $didTopologySwap = $false

    if ($dispMode -eq 'DedicatedSwap' -or ($detachSec -and $activeDisps.Count -gt 1)) {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would switch to single Match monitor '{0}' @ {1} Hz." -f $monMatch, $targetHz) -Sink $LogSink
        } else {
            $rc = [HardslateLiteNative.DisplayInterop]::SwitchToSingleMonitor($monMatch, $targetHz)
            if ($rc -eq 0) {
                $didTopologySwap = $true
                Start-Sleep -Milliseconds 350
                $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH DISPLAY"; Target = ("Display Layout ({0})" -f $monMatch); Before = ("{0} active display(s)" -f $activeDisps.Count); After = ("Single display @ {0} Hz" -f $targetHz); AutoRollback = $true })
                Write-HardslateLiteLog -Level OK -Message ("Switched to single Match display '{0}' @ {1} Hz." -f $monMatch, $targetHz) -Sink $LogSink
            } else {
                Write-HardslateLiteLog -Level WARN -Message ("Single-monitor switch returned {0}; keeping current display topology." -f $rc) -Sink $LogSink
            }
        }
    } else {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would enforce {0} Hz on primary display '{1}'." -f $targetHz, $monMatch) -Sink $LogSink
        } else {
            $rc = [HardslateLiteNative.DisplayInterop]::EnforceRefreshRate($monMatch, $targetHz, 0, 0)
            if ($rc -eq 0) {
                Write-HardslateLiteLog -Level OK -Message ("Verified {0} Hz refresh rate on primary display." -f $targetHz) -Sink $LogSink
            } else {
                Write-HardslateLiteLog -Level WARN -Message ("Could not lock {0} Hz at current resolution on '{1}' (rc={2}); keeping active display mode." -f $targetHz, $monMatch, $rc) -Sink $LogSink
            }
        }
    }

    # 3. Symmetrical CoreAudio Render + Capture Lock
    $epsAfter = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $wantRate = [int](Get-SafeProp $audCfg 'sampleRateHz' 48000)
    $wantBits = [int](Get-SafeProp $audCfg 'preferredBits' 24)
    $renMatch = [string](Get-SafeProp $audCfg 'renderMatch' '')
    $capMatch = [string](Get-SafeProp $audCfg 'captureMatch' '')
    $audioMutatedList = New-Object System.Collections.Generic.List[object]

    if (-not [string]::IsNullOrWhiteSpace($renMatch)) {
        $renEp = $epsAfter | Where-Object { $_.Flow -eq 'Render' -and $_.FriendlyName -match [regex]::Escape($renMatch) } | Select-Object -First 1
        if ($null -ne $renEp) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would set default Render endpoint (all roles) -> '{0}' ({1}Hz)" -f $renEp.FriendlyName, $wantRate) -Sink $LogSink
            } else {
                $audioMutatedList.Add([ordered]@{ id = [string]$renEp.Id; friendlyName = [string]$renEp.FriendlyName; sampleRateHz = [int]$renEp.SampleRateHz; bitsPerSample = [int]$renEp.BitsPerSample; disableSysFx = [int]$renEp.DisableSysFx })
                $needRole = (-not $renEp.IsDefaultMultimedia) -or (-not $renEp.IsDefaultCommunications)
                $needFmt  = ([int]$renEp.SampleRateHz -ne $wantRate) -or ([int]$renEp.DisableSysFx -ne 1)
                if ($needRole) {
                    $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointAllRoles($renEp.Id)
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH AUDIO"; Target = "Default Render Endpoint"; Before = $(if ($null -ne $prevRenderMult) { $prevRenderMult.FriendlyName } else { "(unknown)" }); After = $renEp.FriendlyName; AutoRollback = $true })
                }
                if ($needFmt) {
                    $beforeAud = "{0}Hz/{1}bit SysFxOff={2}" -f $renEp.SampleRateHz, $renEp.BitsPerSample, ($renEp.DisableSysFx -eq 1)
                    $null = [HardslateLiteNative.CoreAudioInterop]::ConfigureEndpoint($renEp.Id, $wantRate, $wantBits, $true)
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH AUDIO"; Target = ("Render Format: {0}" -f $renEp.FriendlyName); Before = $beforeAud; After = ("{0}Hz/{1}bit SysFxOff=True" -f $wantRate, $wantBits); AutoRollback = $true })
                }
                Write-HardslateLiteLog -Level OK -Message ("Locked Match Render audio -> '{0}'" -f $renEp.FriendlyName) -Sink $LogSink
            }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($capMatch)) {
        $capEp = $epsAfter | Where-Object { $_.Flow -eq 'Capture' -and $_.FriendlyName -match [regex]::Escape($capMatch) } | Select-Object -First 1
        if ($null -ne $capEp) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would set default Capture endpoint (all roles) -> '{0}' ({1}Hz)" -f $capEp.FriendlyName, $wantRate) -Sink $LogSink
            } else {
                $audioMutatedList.Add([ordered]@{ id = [string]$capEp.Id; friendlyName = [string]$capEp.FriendlyName; sampleRateHz = [int]$capEp.SampleRateHz; bitsPerSample = [int]$capEp.BitsPerSample; disableSysFx = [int]$capEp.DisableSysFx })
                $needRole = (-not $capEp.IsDefaultMultimedia) -or (-not $capEp.IsDefaultCommunications)
                $needFmt  = ([int]$capEp.SampleRateHz -ne $wantRate) -or ([int]$capEp.DisableSysFx -ne 1)
                if ($needRole) {
                    $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointAllRoles($capEp.Id)
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH AUDIO"; Target = "Default Capture Endpoint"; Before = $(if ($null -ne $prevCaptureComm) { $prevCaptureComm.FriendlyName } else { "(unknown)" }); After = $capEp.FriendlyName; AutoRollback = $true })
                }
                if ($needFmt) {
                    $beforeCap = "{0}Hz/{1}bit SysFxOff={2}" -f $capEp.SampleRateHz, $capEp.BitsPerSample, ($capEp.DisableSysFx -eq 1)
                    $null = [HardslateLiteNative.CoreAudioInterop]::ConfigureEndpoint($capEp.Id, $wantRate, $wantBits, $true)
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH AUDIO"; Target = ("Capture Format: {0}" -f $capEp.FriendlyName); Before = $beforeCap; After = ("{0}Hz/{1}bit SysFxOff=True" -f $wantRate, $wantBits); AutoRollback = $true })
                }
                Write-HardslateLiteLog -Level OK -Message ("Locked Match Capture mic -> '{0}'" -f $capEp.FriendlyName) -Sink $LogSink
            }
        }
    }

    # 4. Optional VOIP / Discord Background Core Fence (NEVER touches cs2.exe / steam.exe / FACEIT)
    if ($FenceVoip) {
        $voipHex = [string](Get-SafeProp $cpuCfg 'voipAffinityMaskHex' '')
        $voipMask = ConvertFrom-HexUInt64 -Hex $voipHex
        $discProcs = @(Get-Process -Name "Discord" -ErrorAction SilentlyContinue)
        if ($discProcs.Count -gt 0) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would fence {0} Discord process(es) to BelowNormal{1}." -f $discProcs.Count, $(if ($voipMask -gt 0) { " + Mask " + $voipHex } else { "" })) -Sink $LogSink
            } else {
                foreach ($dp in $discProcs) {
                    try {
                        $dp.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal
                        if ($voipMask -gt 0) { $dp.ProcessorAffinity = (ConvertTo-SignedAffinityIntPtr -Mask $voipMask) }
                    } catch {}
                }
                $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH VOIP"; Target = ("Discord ({0} process(es))" -f $discProcs.Count); Before = "Normal / All CPUs"; After = ("BelowNormal" + $(if ($voipMask -gt 0) { " + Mask " + $voipHex } else { "" })); AutoRollback = $true })
                Write-HardslateLiteLog -Level OK -Message ("Fenced {0} Discord VOIP process(es) off primary CS2 render threads." -f $discProcs.Count) -Sink $LogSink
            }
        }
    }

    # 5. Optional Browser / Work App Trim
    if ($CloseBrowsers) {
        foreach ($bn in @("chrome", "msedge", "firefox", "brave", "opera", "Teams", "Slack")) {
            $procs = @(Get-Process -Name $bn -ErrorAction SilentlyContinue)
            if ($procs.Count -gt 0) {
                if ($WhatIf) {
                    Write-HardslateLiteLog -Level DRYRUN -Message ("Would close {0} '{1}' background window(s)." -f $procs.Count, $bn) -Sink $LogSink
                } else {
                    foreach ($pr in $procs) {
                        try { $null = $pr.CloseMainWindow() } catch {}
                    }
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH APPS"; Target = ("Process: {0}" -f $bn); Before = ("{0} running" -f $procs.Count); After = "Graceful close sent"; AutoRollback = $false })
                    Write-HardslateLiteLog -Level OK -Message ("Sent graceful close to '{0}'." -f $bn) -Sink $LogSink
                }
            }
        }
    }

    if (-not $WhatIf) {
        $saveDidSwap = if ($alreadyArmed) { [bool](Get-SafeProp $existingMatchState 'didDisplaySwap' $false) -or $didTopologySwap } else { $didTopologySwap }
        $savePathCnt = if ($alreadyArmed) { [int](Get-SafeProp $existingMatchState 'displayPathCount' 0) } elseif ($null -ne $dispSnap) { $dispSnap.PathCount } else { 0 }
        $saveModeCnt = if ($alreadyArmed) { [int](Get-SafeProp $existingMatchState 'displayModeCount' 0) } elseif ($null -ne $dispSnap) { $dispSnap.ModeCount } else { 0 }
        $savePathsB64 = if ($alreadyArmed) { [string](Get-SafeProp $existingMatchState 'displayPathsBase64' '') } elseif ($null -ne $dispSnap) { $dispSnap.PathsBase64 } else { "" }
        $saveModesB64 = if ($alreadyArmed) { [string](Get-SafeProp $existingMatchState 'displayModesBase64' '') } elseif ($null -ne $dispSnap) { $dispSnap.ModesBase64 } else { "" }
        $savePriorAudio = if ($alreadyArmed -and $null -ne (Get-SafeProp $existingMatchState 'previousAudioFormats')) {
            @(Get-SafeProp $existingMatchState 'previousAudioFormats' @())
        } else {
            $audioMutatedList.ToArray()
        }
        $saveObj = [ordered]@{
            matchModeActive        = $true
            armedUtc               = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'armedUtc' ''))) { [string](Get-SafeProp $existingMatchState 'armedUtc' '') } else { (Get-Date).ToUniversalTime().ToString("o") }
            previousPowerGuid      = $prevScheme
            didDisplaySwap         = $saveDidSwap
            displayPathCount       = $savePathCnt
            displayModeCount       = $saveModeCnt
            displayPathsBase64     = $savePathsB64
            displayModesBase64     = $saveModesB64
            previousRenderId       = $savedPrevRenderId
            previousRenderCommId   = $savedPrevRenderCommId
            previousCaptureId      = $savedPrevCaptureId
            previousCaptureMultId  = $savedPrevCaptureMultId
            previousAudioFormats   = $savePriorAudio
        }
        Write-HardslateUtf8FileAtomic -Path (Get-HardslateMatchStatePath) -Content ($saveObj | ConvertTo-Json -Depth 6) -DisallowOverwrite $false
        if ($null -ne $snapCtx) {
            $null = Write-HardslateChangeReceipt -Operation "ARM MATCH MODE" -Profile $Profile -Changes $matchChanges.ToArray() -SnapshotPath $snapCtx.SnapshotPath -GoldenSnapshotPath $snapCtx.GoldenSnapshotPath -LogSink $LogSink
        }
        Write-HardslateLiteLog -Level OK -Message "MATCH MODE ARMED." -Sink $LogSink
    }
}

function Exit-HardslateMatchMode {
    param(
        [bool]$WhatIf = $false,
        [scriptblock]$LogSink = $null
    )
    Initialize-HardslateLiteNative
    if (-not $WhatIf -and (Test-HardslateCs2Running)) {
        Write-HardslateLiteLog -Level WARN -Message "Counter-Strike 2 (cs2.exe) is running - close CS2 before switching Match Mode display/audio state." -Sink $LogSink
        return
    }
    $st = Get-HardslateMatchState

    if (-not $WhatIf -and -not [bool](Get-SafeProp $st 'matchModeActive' $false)) {
        Write-HardslateLiteLog -Level INFO -Message "Daily Work Mode is already active." -Sink $LogSink
        return
    }

    Write-HardslateLiteLog -Level INFO -Message ("Restoring Daily Work Mode (WhatIf={0})..." -f $WhatIf) -Sink $LogSink

    $exitChanges = New-Object System.Collections.Generic.List[object]
    $restoreGuid = [string](Get-SafeProp $st 'previousPowerGuid' $script:BalancedPowerGuid)
    if ([string]::IsNullOrWhiteSpace($restoreGuid)) { $restoreGuid = $script:BalancedPowerGuid }

    if ($WhatIf) {
        Write-HardslateLiteLog -Level DRYRUN -Message ("Would restore power scheme -> {0}" -f $restoreGuid) -Sink $LogSink
    } else {
        $curSch = ([string][HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()).Trim().ToLowerInvariant()
        if ($curSch -ne $restoreGuid.Trim().ToLowerInvariant()) {
            $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($restoreGuid)
            $exitChanges.Add([PSCustomObject]@{ Domain = "WORK POWER"; Target = "Active Power Scheme"; Before = $curSch; After = $restoreGuid; AutoRollback = $true })
        }
        Write-HardslateLiteLog -Level OK -Message ("Restored Daily Work Power Scheme ({0})." -f $restoreGuid) -Sink $LogSink
    }

    if ([bool](Get-SafeProp $st 'didDisplaySwap' $false)) {
        $pc = [int](Get-SafeProp $st 'displayPathCount' 0)
        $mc = [int](Get-SafeProp $st 'displayModeCount' 0)
        $pb = [string](Get-SafeProp $st 'displayPathsBase64' '')
        $mb = [string](Get-SafeProp $st 'displayModesBase64' '')
        if ($pc -gt 0 -and -not [string]::IsNullOrWhiteSpace($pb)) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would restore {0}-path work display layout." -f $pc) -Sink $LogSink
            } else {
                $rc = [HardslateLiteNative.DisplayInterop]::RestoreLayout($pc, $mc, $pb, $mb)
                Start-Sleep -Milliseconds 350
                if ($rc -eq 0) {
                    $exitChanges.Add([PSCustomObject]@{ Domain = "WORK DISPLAY"; Target = "Display Layout"; Before = "Single Match Display"; After = ("Restored {0}-path layout" -f $pc); AutoRollback = $true })
                }
                Write-HardslateLiteLog -Level $(if ($rc -eq 0) { 'OK' } else { 'WARN' }) -Message ("Restored multi-monitor work layout (rc={0})." -f $rc) -Sink $LogSink
            }
        }
    }

    # Symmetrical Render + Capture Audio Roles & Format Rollback
    $prevRen     = [string](Get-SafeProp $st 'previousRenderId' '')
    $prevRenComm = [string](Get-SafeProp $st 'previousRenderCommId' $prevRen)
    $prevCap     = [string](Get-SafeProp $st 'previousCaptureId' '')
    $prevCapMult = [string](Get-SafeProp $st 'previousCaptureMultId' $prevCap)
    if (-not $WhatIf) {
        if (-not [string]::IsNullOrWhiteSpace($prevRen)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevRen, 0)
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevRen, 1)
        }
        if (-not [string]::IsNullOrWhiteSpace($prevRenComm)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevRenComm, 2)
        }
        if (-not [string]::IsNullOrWhiteSpace($prevCapMult)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevCapMult, 0)
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevCapMult, 1)
        }
        if (-not [string]::IsNullOrWhiteSpace($prevCap)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevCap, 2)
        }

        foreach ($af in @(Get-SafeProp $st 'previousAudioFormats' @())) {
            $afId = [string](Get-SafeProp $af 'id' '')
            if ([string]::IsNullOrWhiteSpace($afId)) { continue }
            $afRate = [int](Get-SafeProp $af 'sampleRateHz' 0)
            $afBits = [int](Get-SafeProp $af 'bitsPerSample' 0)
            $afFx   = [int](Get-SafeProp $af 'disableSysFx' -1)
            $null = [HardslateLiteNative.CoreAudioInterop]::RestoreEndpointFormatAndSysFx($afId, $afRate, $afBits, $afFx)
        }

        # Restore normal affinity on any running Discord processes
        $n = [Environment]::ProcessorCount
        $allMask = if ($n -ge 64) { [uint64]::MaxValue } else { (([uint64]1 -shl $n) - [uint64]1) }
        foreach ($dp in @(Get-Process -Name "Discord" -ErrorAction SilentlyContinue)) {
            try {
                $dp.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::Normal
                $dp.ProcessorAffinity = (ConvertTo-SignedAffinityIntPtr -Mask $allMask)
            } catch {}
        }

        $cleanState = [ordered]@{
            matchModeActive = $false
            exitedUtc       = (Get-Date).ToUniversalTime().ToString("o")
        }
        Write-HardslateUtf8FileAtomic -Path (Get-HardslateMatchStatePath) -Content ($cleanState | ConvertTo-Json -Depth 3) -DisallowOverwrite $false
        $paths = Get-HardslateBackupPaths
        $null = Write-HardslateChangeReceipt -Operation "RESTORE WORK DESK" -Changes $exitChanges.ToArray() -SnapshotPath $paths.LatestPointerPath -GoldenSnapshotPath $paths.GoldenSnapshotPath -LogSink $LogSink
        Write-HardslateLiteLog -Level OK -Message "DAILY WORK MODE RESTORED." -Sink $LogSink
    }
}

function Invoke-HardslateToggleMatchMode {
    param(
        [object]$Profile = $null,
        [scriptblock]$LogSink = $null
    )
    $st = Get-HardslateMatchState
    if ([bool](Get-SafeProp $st 'matchModeActive' $false)) {
        Exit-HardslateMatchMode -WhatIf $false -LogSink $LogSink
    } else {
        Enter-HardslateMatchMode -Profile $Profile -WhatIf $false -FenceVoip $true -CloseBrowsers $false -LogSink $LogSink
    }
}

function Install-HardslateDesktopShortcut {
    param(
        [string]$RunnerScriptPath,
        [scriptblock]$LogSink = $null
    )
    if ([string]::IsNullOrWhiteSpace($RunnerScriptPath) -or -not [System.IO.File]::Exists($RunnerScriptPath)) {
        throw "Cached runner script path is missing; cannot create Desktop shortcut."
    }
    $desk = [Environment]::GetFolderPath("Desktop")
    if ([string]::IsNullOrWhiteSpace($desk) -or -not [System.IO.Directory]::Exists($desk)) {
        throw "Desktop folder unavailable in current session."
    }

    $psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $wsh = New-Object -ComObject WScript.Shell

    $lnkToggle = [System.IO.Path]::Combine($desk, "HARDSLATE Match Mode Toggle.lnk")
    $s1 = $wsh.CreateShortcut($lnkToggle)
    $s1.TargetPath = $psExe
    $s1.Arguments = ("-NoProfile -ExecutionPolicy Bypass -File `"{0}`" -ToggleMatchMode" -f $RunnerScriptPath)
    $s1.WorkingDirectory = [System.IO.Path]::GetDirectoryName($RunnerScriptPath)
    $s1.Description = "Toggle HARDSLATE between CS2 Match Mode and Daily Work Mode"
    $s1.IconLocation = "$env:SystemRoot\System32\shell32.dll,137"
    $s1.Save()

    $lnkDeck = [System.IO.Path]::Combine($desk, "HARDSLATE Deck.lnk")
    $s2 = $wsh.CreateShortcut($lnkDeck)
    $s2.TargetPath = $psExe
    $s2.Arguments = ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"" -f $RunnerScriptPath)
    $s2.WorkingDirectory = [System.IO.Path]::GetDirectoryName($RunnerScriptPath)
    $s2.Description = "Open HARDSLATE Match Deck"
    $s2.IconLocation = "$env:SystemRoot\System32\shell32.dll,238"
    $s2.Save()

    Write-HardslateLiteLog -Level OK -Message ("Created Desktop shortcuts: '{0}' & '{1}'" -f $lnkToggle, $lnkDeck) -Sink $LogSink
    return @($lnkToggle, $lnkDeck)
}


# ============================================================================
# HARDSLATE // MODULE 05: MATCH DECK WPF UI & ENTRY DISPATCHER
# Machined Hairline Chassis (Aligned to hardslate.com):
# Obsidian #0A0B0E | Card #101319 | Raised #131720 | Well #0C0E13 | Term #06070A
# Hairline #262D3B | Strong #354054 | Amber #E2A434/#F3BA52 | Sage #84C5A8 | Crimson #E56464
# ============================================================================

function Ensure-HardslateCachedRunner {
    param([string]$SelfScriptText = "")
    Initialize-HardslateLiteStorage
    $cachedPath = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "hardslate.ps1")
    if (-not [string]::IsNullOrWhiteSpace($script:HardslateEntryScriptPath) -and [System.IO.File]::Exists($script:HardslateEntryScriptPath)) {
        try {
            if ($script:HardslateEntryScriptPath -ne $cachedPath) {
                [System.IO.File]::Copy($script:HardslateEntryScriptPath, $cachedPath, $true)
            }
            return $script:HardslateEntryScriptPath
        } catch {
            return $script:HardslateEntryScriptPath
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($SelfScriptText)) {
        Write-HardslateUtf8File -Path $cachedPath -Content $SelfScriptText
    }
    return $cachedPath
}

function Get-HardslateUiStatePath {
    Initialize-HardslateLiteStorage
    return [System.IO.Path]::Combine($script:HardslateLiteAppDir, "state", "ui-state.json")
}

function Get-HardslateUiState {
    $p = Get-HardslateUiStatePath
    if (-not [System.IO.File]::Exists($p)) {
        return [PSCustomObject]@{ trustNoticeDismissed = $false; dismissedUtc = "" }
    }
    try {
        $obj = (Read-HardslateUtf8File -Path $p) | ConvertFrom-Json
        return [PSCustomObject]@{
            trustNoticeDismissed = [bool](Get-SafeProp $obj 'trustNoticeDismissed' $false)
            dismissedUtc         = [string](Get-SafeProp $obj 'dismissedUtc' '')
        }
    } catch {
        return [PSCustomObject]@{ trustNoticeDismissed = $false; dismissedUtc = "" }
    }
}

function Save-HardslateUiState {
    param([bool]$TrustNoticeDismissed)
    $payload = [ordered]@{
        trustNoticeDismissed = $TrustNoticeDismissed
        dismissedUtc         = if ($TrustNoticeDismissed) { (Get-Date).ToUniversalTime().ToString("o") } else { "" }
    }
    Write-HardslateUtf8File -Path (Get-HardslateUiStatePath) -Content ($payload | ConvertTo-Json -Depth 3)
}

function Get-HardslateCheckFixHint {
    param(
        [object]$CheckRow = $null,
        [string]$Status = "",
        [string]$Domain = "",
        [string]$Check = "",
        [string]$Detail = "",
        [string]$FixHint = ""
    )
    $explicitHint = if (-not [string]::IsNullOrWhiteSpace($FixHint)) {
        $FixHint
    } else {
        [string](Get-SafeProp $CheckRow 'FixHint' '')
    }
    if (-not [string]::IsNullOrWhiteSpace($explicitHint)) {
        return $explicitHint.Trim()
    }

    $st  = if (-not [string]::IsNullOrWhiteSpace($Status)) { $Status } else { [string](Get-SafeProp $CheckRow 'Status' 'INFO') }
    $dom = if (-not [string]::IsNullOrWhiteSpace($Domain)) { $Domain } else { [string](Get-SafeProp $CheckRow 'Domain' '') }
    $chk = if (-not [string]::IsNullOrWhiteSpace($Check))  { $Check }  else { [string](Get-SafeProp $CheckRow 'Check' '') }
    $det = if (-not [string]::IsNullOrWhiteSpace($Detail)) { $Detail } else { [string](Get-SafeProp $CheckRow 'Detail' '') }

    $stNorm  = $st.Trim().ToUpperInvariant()
    $domNorm = $dom.Trim().ToUpperInvariant()
    $probe   = ("{0} {1} {2}" -f $dom, $chk, $det)

    if ($stNorm -eq 'PASS') {
        return "Compliant - no action required."
    }
    if ($stNorm -eq 'INFO') {
        return "Informational telemetry - no action required."
    }

    if ($probe -match '(?i)microcode') {
        return "Update motherboard BIOS to the latest microcode release (0x12F or newer on 13th/14th Gen Intel Raptor Lake)."
    }
    if ($probe -match '(?i)amd3dvcache|Dual-CCD') {
        return "Install AMD Chipset Drivers, ensure amd3dvcacheSvc is Running, and keep Windows Game Mode and Xbox Game Bar enabled for CCD parking."
    }
    if ($probe -match '(?i)amdppm') {
        return "Install AMD Chipset Drivers and ensure the amdppm processor power driver service is enabled and running."
    }
    if ($probe -match '(?i)961cc777|Power Slider|Power Efficiency|OverlayAcPower') {
        return "Open Windows Settings > System > Power and set Power Mode to Balanced or Best Performance."
    }
    if ($probe -match '(?i)bloat|RGB') {
        return "Exit background RGB lighting and overlay utilities and disable them from Windows Startup before CS2 or FACEIT matches."
    }
    if ($domNorm -eq 'POWER' -or $probe -match '(?i)Power Scheme|Match Plan|C1E|Balanced Plan') {
        return "Click 3. APPLY BASELINE (as Administrator) or switch to MATCH MODE to lock the target power scheme and idle latency ceiling."
    }
    if ($domNorm -eq 'MEMORY' -or $probe -match '(?i)DRAM|DIMM|XMP|EXPO') {
        return "Enable XMP or EXPO in motherboard BIOS and verify DIMMs populate the primary dual-channel slots."
    }
    if ($probe -match '(?i)Resizable BAR|Smart Access Memory|PCIe Link') {
        return "Seat the GPU in the primary CPU PCIe x16 slot and enable Above 4G Decoding and Resizable BAR (SAM) in BIOS."
    }
    if ($probe -match '(?i)Hardware-Accelerated GPU|HwSchMode') {
        return "Click 3. APPLY BASELINE (as Administrator) or enable Hardware-Accelerated GPU Scheduling in Windows Graphics Settings, then reboot."
    }
    if ($probe -match '(?i)Independent Flip|MPO|OverlayTestMode|GameDVR|Dynamic Lighting|LampArray|Pointer Precision|EPP') {
        return "Click 3. APPLY BASELINE (as Administrator) to enforce deterministic Ring-3 presentation, overlay, and raw mouse settings."
    }
    if ($domNorm -eq 'USB' -or $probe -match '(?i)USB Route|DAC Isolation') {
        return "Move high-polling HID peripherals to direct rear motherboard USB ports and isolate them from USB audio DAC hubs."
    }
    if ($domNorm -in @('PCIE IRQ', 'STORAGE') -or $probe -match '(?i)MSI|Affinity|NVMe') {
        return "Click 3. APPLY BASELINE (as Administrator) to enforce MSI-X mode, core-safe GPU/xHCI affinity, and native multi-queue NVMe interrupts."
    }
    if ($probe -match '(?i)Wi-Fi|Wireless|Transport Medium') {
        return "Switch from Wi-Fi to wired Ethernet to eliminate wireless packet jitter during CS2 subtick ticks."
    }
    if ($domNorm -eq 'NETWORK' -or $probe -match '(?i)Ethernet|EEE|Coalescing') {
        return "Click 3. APPLY BASELINE (as Administrator) to disable Energy Efficient Ethernet (EEE), power-saving offloads, and flow control."
    }
    if ($domNorm -eq 'DISPLAY' -or $probe -match '(?i)Refresh Rate') {
        return "Switch to MATCH MODE or set Windows Advanced Display Settings to your monitor's maximum native refresh rate."
    }
    if ($domNorm -eq 'AUDIO' -or $probe -match '(?i)CoreAudio|WASAPI|Virtual Audio|Surround') {
        return "Click 3. APPLY BASELINE or switch to MATCH MODE to lock 48 kHz direct WASAPI format and disable virtual surround DSPs."
    }
    if ($domNorm -eq 'KERNEL' -or $probe -match '(?i)MMCSS|Timer Isolation') {
        return "Click 3. APPLY BASELINE (as Administrator) to enforce safe MMCSS packet unthrottling and Windows 11 per-process timer isolation."
    }
    if ($domNorm -eq 'FACEIT AC' -or $probe -match '(?i)Secure Boot|TPM|TestSigning|Code Integrity') {
        return "Enable UEFI Secure Boot, TPM 2.0 (fTPM/PTT), and standard Windows Code Integrity (TestSigning Off) for FACEIT AC compliance."
    }
    if ($domNorm -eq 'INPUT' -or $probe -match '(?i)Kinematics|Polling|eDPI') {
        return "Run POLL BENCH (3.0s) with your actual mouse DPI, target 2000 Hz (or 4000 Hz only at >= 1600 DPI on 360+ Hz monitors with low USB jitter), and keep CS2 eDPI within 600-1200."
    }
    if ($domNorm -eq 'CS2' -or $probe -match '(?i)autoexec') {
        return "CS2 player settings are never touched by default. Enable the opt-in CS2 engine block checkbox before 3. APPLY BASELINE to insert only the 4-line HARDSLATE-ENGINE block, and verify Steam launch options."
    }

    if ($stNorm -eq 'FAIL') {
        return ("Critical invariant failure in {0} ({1}) - remediate in BIOS/Windows or run 3. APPLY BASELINE as Administrator." -f $dom, $chk).Trim()
    }
    return ("Configuration drift detected in {0} ({1}) - run 3. APPLY BASELINE as Administrator or review telemetry above." -f $dom, $chk).Trim()
}

function New-HardslateWindowIcon {
    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName WindowsBase

    $conv = New-Object System.Windows.Media.BrushConverter
    $tileBrush   = [System.Windows.Media.SolidColorBrush]$conv.ConvertFromInvariantString("#101319")
    $borderBrush = [System.Windows.Media.SolidColorBrush]$conv.ConvertFromInvariantString("#354054")
    $slabBrush   = [System.Windows.Media.SolidColorBrush]$conv.ConvertFromInvariantString("#EDEFF4")
    $amberBrush  = [System.Windows.Media.SolidColorBrush]$conv.ConvertFromInvariantString("#E2A434")
    $tileBrush.Freeze()
    $borderBrush.Freeze()
    $slabBrush.Freeze()
    $amberBrush.Freeze()

    $borderPen = New-Object System.Windows.Media.Pen($borderBrush, 1.0)
    $borderPen.Freeze()

    $vis = New-Object System.Windows.Media.DrawingVisual
    $dc = $vis.RenderOpen()
    try {
        $tileRect = New-Object System.Windows.Rect(0.5, 0.5, 31.0, 31.0)
        $dc.DrawRoundedRectangle($tileBrush, $borderPen, $tileRect, 2.0, 2.0)

        $tg = New-Object System.Windows.Media.TransformGroup
        $tg.Children.Add((New-Object System.Windows.Media.ScaleTransform(0.1333333, 0.1333333)))
        $tg.Children.Add((New-Object System.Windows.Media.TranslateTransform(5.3333333, 4.0)))
        $dc.PushTransform($tg)

        $dc.DrawGeometry($slabBrush, $null, [System.Windows.Media.Geometry]::Parse("M22,46 L64,25 L64,145 L22,166 Z"))
        $dc.DrawGeometry($slabBrush, $null, [System.Windows.Media.Geometry]::Parse("M96,35 L138,14 L138,134 L96,155 Z"))
        $dc.DrawGeometry($amberBrush, $null, [System.Windows.Media.Geometry]::Parse("M22,106 L138,48 L138,78 L22,136 Z"))

        $dc.Pop()
    } finally {
        $dc.Close()
    }

    $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap(32, 32, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($vis)
    $rtb.Freeze()

    $frame = [System.Windows.Media.Imaging.BitmapFrame]::Create($rtb)
    $frame.Freeze()
    return $frame
}

function Format-HardslatePollBenchCalc {
    param(
        [int]$PollHz = 2000,
        [int]$Dpi = 1600,
        [double]$DisplayHz = 240.0
    )
    if ($PollHz -le 0) { $PollHz = 2000 }
    if ($Dpi -le 0) { $Dpi = 1600 }
    if ($DisplayHz -le 0.0) { $DisplayHz = 240.0 }

    $speedIps = [double]$PollHz / [double]$Dpi
    $speedCms = $speedIps * 2.54
    $frameMs = 1000.0 / $DisplayHz
    $pollsPerFrame = [double]$PollHz / $DisplayHz
    $dispHzRound = [int][Math]::Round($DisplayHz)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture

    $tone = 'PASS'
    $headline = ""
    if ($PollHz -eq 8000 -and $Dpi -lt 3200) {
        $tone = 'WARN'
        $headline = [string]::Format($inv,
            "  /  WARN: 8000 Hz @ {0} DPI needs {1:0.00} in/s ({2:0.00} cm/s) + heavy CPU load  |  {3:0.00} ms frame ({4} Hz, {5:0.00} USB polls/frame)",
            $Dpi, $speedIps, $speedCms, $frameMs, $dispHzRound, $pollsPerFrame)
    } elseif ($speedIps -ge 5.0) {
        $tone = 'WARN'
        $headline = [string]::Format($inv,
            "  /  WARN: Under-saturated - needs {0:0.00} in/s ({1:0.00} cm/s) @ {2} DPI  |  {3:0.00} ms frame ({4} Hz, {5:0.00} USB polls/frame)",
            $speedIps, $speedCms, $Dpi, $frameMs, $dispHzRound, $pollsPerFrame)
    } elseif ($PollHz -eq 8000) {
        $tone = 'CAUTION'
        $headline = [string]::Format($inv,
            "  /  CAUTION: Sat {0:0.00} in/s ({1:0.00} cm/s)  |  {2:0.00} ms frame ({3} Hz, {4:0.00} USB polls/frame) - watch 8000 Hz CPU load",
            $speedIps, $speedCms, $frameMs, $dispHzRound, $pollsPerFrame)
    } else {
        $tone = 'PASS'
        $headline = [string]::Format($inv,
            "  /  Sat {0:0.00} in/s ({1:0.00} cm/s)  |  {2:0.00} ms frame ({3} Hz)  |  {4:0.00} USB polls/frame",
            $speedIps, $speedCms, $frameMs, $dispHzRound, $pollsPerFrame)
    }

    return [PSCustomObject]@{
        Tone          = $tone
        Headline      = $headline
        SpeedIps      = $speedIps
        SpeedCms      = $speedCms
        FrameMs       = $frameMs
        PollsPerFrame = $pollsPerFrame
    }
}

function Get-HardslateMatchDeckXaml {
    return @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="HARDSLATE - CS2 &amp; FACEIT Hardware Audit &amp; Match Mode"
        Width="1220" Height="780" MinWidth="1120" MinHeight="680"
        WindowStartupLocation="CenterScreen"
        Background="#0A0B0E"
        Foreground="#EDEFF4"
        FontFamily="Segoe UI Variable Text, Segoe UI"
        TextOptions.TextFormattingMode="Display"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True">

    <Window.Resources>
        <!-- Exact hardslate.com Surface, Hairline, Ink & Semantic Tokens -->
        <SolidColorBrush x:Key="BgObsidian" Color="#0A0B0E"/>
        <SolidColorBrush x:Key="BgCard" Color="#101319"/>
        <SolidColorBrush x:Key="BgCardRaised" Color="#131720"/>
        <SolidColorBrush x:Key="BgCardHover" Color="#141821"/>
        <SolidColorBrush x:Key="BgWell" Color="#0C0E13"/>
        <SolidColorBrush x:Key="BgTerminal" Color="#06070A"/>

        <SolidColorBrush x:Key="BorderHairline" Color="#262D3B"/>
        <SolidColorBrush x:Key="BorderStrong" Color="#354054"/>

        <SolidColorBrush x:Key="AccentAmber" Color="#E2A434"/>
        <SolidColorBrush x:Key="AccentAmberBright" Color="#F3BA52"/>
        <SolidColorBrush x:Key="AmberWash" Color="#1CE2A434"/>
        <SolidColorBrush x:Key="AmberWashStrong" Color="#2EE2A434"/>
        <SolidColorBrush x:Key="AmberLine" Color="#61E2A434"/>

        <SolidColorBrush x:Key="TextPrimary" Color="#EDEFF4"/>
        <SolidColorBrush x:Key="TextBody" Color="#AEB7C6"/>
        <SolidColorBrush x:Key="TextSecondary" Color="#9AA4B5"/>
        <SolidColorBrush x:Key="TextMuted" Color="#7D8899"/>

        <SolidColorBrush x:Key="PassText" Color="#84C5A8"/>
        <SolidColorBrush x:Key="PassBg" Color="#1C84C5A8"/>
        <SolidColorBrush x:Key="PassBorder" Color="#5C84C5A8"/>

        <SolidColorBrush x:Key="WarnText" Color="#E2A434"/>
        <SolidColorBrush x:Key="WarnBg" Color="#1CE2A434"/>
        <SolidColorBrush x:Key="WarnBorder" Color="#61E2A434"/>

        <SolidColorBrush x:Key="FailText" Color="#E56464"/>
        <SolidColorBrush x:Key="FailBg" Color="#1CE56464"/>
        <SolidColorBrush x:Key="FailBorder" Color="#61E56464"/>

        <SolidColorBrush x:Key="InfoText" Color="#9AA4B5"/>
        <SolidColorBrush x:Key="InfoBg" Color="#0C0E13"/>
        <SolidColorBrush x:Key="InfoBorder" Color="#262D3B"/>

        <!-- Calm 64px Hairline Architectural Grid & Focal Top Washes -->
        <DrawingBrush x:Key="CanvasGridBrush" TileMode="Tile" Viewport="0,0,64,64" ViewportUnits="Absolute">
            <DrawingBrush.Drawing>
                <GeometryDrawing>
                    <GeometryDrawing.Geometry>
                        <GeometryGroup>
                            <LineGeometry StartPoint="0,0" EndPoint="64,0"/>
                            <LineGeometry StartPoint="0,0" EndPoint="0,64"/>
                        </GeometryGroup>
                    </GeometryDrawing.Geometry>
                    <GeometryDrawing.Pen>
                        <Pen Brush="#14262D3B" Thickness="1"/>
                    </GeometryDrawing.Pen>
                </GeometryDrawing>
            </DrawingBrush.Drawing>
        </DrawingBrush>

        <LinearGradientBrush x:Key="CanvasTopGlowBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#08E2A434" Offset="0"/>
            <GradientStop Color="#000A0B0E" Offset="0.42"/>
        </LinearGradientBrush>

        <LinearGradientBrush x:Key="AmberPanelWashBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#14E2A434" Offset="0"/>
            <GradientStop Color="#00131720" Offset="0.65"/>
        </LinearGradientBrush>

        <LinearGradientBrush x:Key="SagePanelWashBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#1084C5A8" Offset="0"/>
            <GradientStop Color="#00101319" Offset="0.65"/>
        </LinearGradientBrush>

        <LinearGradientBrush x:Key="CrimsonPanelWashBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#12E56464" Offset="0"/>
            <GradientStop Color="#00131720" Offset="0.65"/>
        </LinearGradientBrush>

        <!-- Custom Dark ToolTip (Zero Aero White Popups) -->
        <Style TargetType="ToolTip">
            <Setter Property="Background" Value="#131720"/>
            <Setter Property="Foreground" Value="#EDEFF4"/>
            <Setter Property="BorderBrush" Value="#354054"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,6"/>
            <Setter Property="FontFamily" Value="Segoe UI Variable Text, Segoe UI"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="HasDropShadow" Value="True"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ToolTip">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Secondary Button -->
        <Style TargetType="Button" x:Key="TacticalBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="#101319"/>
            <Setter Property="Foreground" Value="#EDEFF4"/>
            <Setter Property="BorderBrush" Value="#354054"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI Semibold, Segoe UI"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="Height" Value="34"/>
            <Setter Property="Padding" Value="14,0"/>
            <Setter Property="Margin" Value="0,0,8,0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter x:Name="Cp" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#141821"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#E2A434"/>
                                <Setter Property="Foreground" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.84"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.55"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Solid Amber Primary CTA -->
        <Style TargetType="Button" x:Key="PrimaryAmberBtn" BasedOn="{StaticResource TacticalBtn}">
            <Setter Property="Background" Value="#E2A434"/>
            <Setter Property="Foreground" Value="#0A0B0E"/>
            <Setter Property="BorderBrush" Value="#F3BA52"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#F3BA52"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                                <Setter Property="Foreground" Value="#0A0B0E"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Amber Outline Action -->
        <Style TargetType="Button" x:Key="AmberOutlineBtn" BasedOn="{StaticResource TacticalBtn}">
            <Setter Property="Background" Value="#1CE2A434"/>
            <Setter Property="Foreground" Value="#F3BA52"/>
            <Setter Property="BorderBrush" Value="#61E2A434"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#2EE2A434"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                                <Setter Property="Foreground" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Ghost Utility Button -->
        <Style TargetType="Button" x:Key="GhostBtn" BasedOn="{StaticResource TacticalBtn}">
            <Setter Property="Background" Value="#0C0E13"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#141821"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#354054"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Quiet Danger Ghost Button (Rollback) -->
        <Style TargetType="Button" x:Key="DangerGhostBtn" BasedOn="{StaticResource GhostBtn}">
            <Setter Property="Foreground" Value="#7D8899"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#1CE56464"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#E56464"/>
                                <Setter Property="Foreground" Value="#E56464"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#E56464"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Calm Sage Ghost Button (First-Run Strip Dismiss) -->
        <Style TargetType="Button" x:Key="SageGhostBtn" BasedOn="{StaticResource GhostBtn}">
            <Setter Property="Background" Value="#1C84C5A8"/>
            <Setter Property="Foreground" Value="#84C5A8"/>
            <Setter Property="BorderBrush" Value="#5C84C5A8"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#2E84C5A8"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#84C5A8"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#84C5A8"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Quiet Inline Link Button -->
        <Style TargetType="Button" x:Key="LinkBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="10.5"/>
            <Setter Property="Padding" Value="4,2"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="1"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter Property="Foreground" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Header Primary Navigation Tab Button -->
        <Style TargetType="Button" x:Key="NavTabBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0,0,0,2"/>
            <Setter Property="Height" Value="55"/>
            <Setter Property="Padding" Value="10,0"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI Semibold, Segoe UI"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#101319"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Clickable Needs Attention Drift Row Button -->
        <Style TargetType="Button" x:Key="IssueRowBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="0,0,0,1"/>
            <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Padding" Value="20,9"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="RowBd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="2"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <Border x:Name="RowRail" Grid.Column="0" Background="Transparent"/>
                                <Border Grid.Column="1" Padding="{TemplateBinding Padding}">
                                    <ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Center"/>
                                </Border>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="RowBd" Property="Background" Value="#141821"/>
                                <Setter TargetName="RowRail" Property="Background" Value="#E2A434"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="RowBd" Property="Background" Value="#141821"/>
                                <Setter TargetName="RowRail" Property="Background" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="RowBd" Property="Opacity" Value="0.88"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Segmented Control Button (Poll Bench HZ / DPI) -->
        <Style TargetType="Button" x:Key="SegmentBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="#0C0E13"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Height" Value="36"/>
            <Setter Property="Padding" Value="8,0"/>
            <Setter Property="Margin" Value="0,0,6,0"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#354054"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Header Mode Switch Button (Work Desk / Match Mode) -->
        <Style TargetType="Button" x:Key="ModeTabBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#7D8899"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0,0,0,2"/>
            <Setter Property="Height" Value="28"/>
            <Setter Property="Padding" Value="11,0"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI Semibold, Segoe UI"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="10.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="1"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Custom Dark CheckBox -->
        <Style TargetType="CheckBox" x:Key="DarkCheck">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Background="Transparent">
                            <Border x:Name="ChkBox" Width="15" Height="15"
                                    Background="#06070A" BorderBrush="#354054" BorderThickness="1"
                                    CornerRadius="2" Margin="0,0,7,0" VerticalAlignment="Center">
                                <Path x:Name="ChkMark"
                                      Data="M 2.5,7.5 L 6,11 L 12.5,3.5"
                                      Stroke="#F3BA52" StrokeThickness="1.8"
                                      Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="ChkBox" Property="BorderBrush" Value="#E2A434"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="ChkBox" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="ChkBox" Property="Background" Value="#2EE2A434"/>
                                <Setter TargetName="ChkBox" Property="BorderBrush" Value="#E2A434"/>
                                <Setter TargetName="ChkMark" Property="Visibility" Value="Visible"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Recessed Terminal Input -->
        <Style TargetType="TextBox" x:Key="DarkInput">
            <Setter Property="Background" Value="#06070A"/>
            <Setter Property="Foreground" Value="#EDEFF4"/>
            <Setter Property="CaretBrush" Value="#F3BA52"/>
            <Setter Property="SelectionBrush" Value="#E2A434"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Height" Value="32"/>
            <Setter Property="Padding" Value="10,4"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Style.Triggers>
                <Trigger Property="IsKeyboardFocused" Value="True">
                    <Setter Property="BorderBrush" Value="#E2A434"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <!-- Matrix Column Header (Custom Dark Template, Zero Aero White Hairlines & Zero Padding Stub) -->
        <Style TargetType="GridViewColumnHeader">
            <Setter Property="Background" Value="#0C0E13"/>
            <Setter Property="Foreground" Value="#7D8899"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="10"/>
            <Setter Property="Padding" Value="12,9"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="0,0,0,1"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="GridViewColumnHeader">
                        <Border x:Name="HdrBd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}"
                                              VerticalAlignment="Center"
                                              RecognizesAccessKey="True"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="Role" Value="Padding">
                                <Setter TargetName="HdrBd" Property="Background" Value="#0C0E13"/>
                                <Setter TargetName="HdrBd" Property="BorderThickness" Value="0,0,0,1"/>
                                <Setter Property="IsHitTestVisible" Value="False"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="HdrBd" Property="Background" Value="#141821"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Geometric Semantic Status Tags -->
        <Style TargetType="Border" x:Key="StatusTagBorder">
            <Setter Property="CornerRadius" Value="2"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="8,3"/>
            <Setter Property="MinWidth" Value="50"/>
            <Setter Property="HorizontalAlignment" Value="Left"/>
            <Setter Property="Background" Value="{StaticResource InfoBg}"/>
            <Setter Property="BorderBrush" Value="{StaticResource InfoBorder}"/>
            <Style.Triggers>
                <DataTrigger Binding="{Binding Status}" Value="PASS">
                    <Setter Property="Background" Value="{StaticResource PassBg}"/>
                    <Setter Property="BorderBrush" Value="{StaticResource PassBorder}"/>
                </DataTrigger>
                <DataTrigger Binding="{Binding Status}" Value="WARN">
                    <Setter Property="Background" Value="{StaticResource WarnBg}"/>
                    <Setter Property="BorderBrush" Value="{StaticResource WarnBorder}"/>
                </DataTrigger>
                <DataTrigger Binding="{Binding Status}" Value="FAIL">
                    <Setter Property="Background" Value="{StaticResource FailBg}"/>
                    <Setter Property="BorderBrush" Value="{StaticResource FailBorder}"/>
                </DataTrigger>
            </Style.Triggers>
        </Style>

        <Style TargetType="TextBlock" x:Key="StatusTagText">
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="10"/>
            <Setter Property="HorizontalAlignment" Value="Center"/>
            <Setter Property="Foreground" Value="{StaticResource InfoText}"/>
            <Style.Triggers>
                <DataTrigger Binding="{Binding Status}" Value="PASS">
                    <Setter Property="Foreground" Value="{StaticResource PassText}"/>
                </DataTrigger>
                <DataTrigger Binding="{Binding Status}" Value="WARN">
                    <Setter Property="Foreground" Value="{StaticResource WarnText}"/>
                </DataTrigger>
                <DataTrigger Binding="{Binding Status}" Value="FAIL">
                    <Setter Property="Foreground" Value="{StaticResource FailText}"/>
                </DataTrigger>
            </Style.Triggers>
        </Style>

        <!-- Machined Obsidian ScrollBar -->
        <Style TargetType="ScrollBar">
            <Setter Property="Width" Value="8"/>
            <Setter Property="MinWidth" Value="8"/>
            <Setter Property="Background" Value="#06070A"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Grid Background="{TemplateBinding Background}">
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.Thumb>
                                    <Thumb>
                                        <Thumb.Template>
                                            <ControlTemplate TargetType="Thumb">
                                                <Border x:Name="ThumbBd" Background="#262D3B" CornerRadius="1" Margin="1,2"/>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="ThumbBd" Property="Background" Value="#354054"/>
                                                    </Trigger>
                                                </ControlTemplate.Triggers>
                                            </ControlTemplate>
                                        </Thumb.Template>
                                    </Thumb>
                                </Track.Thumb>
                            </Track>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="Orientation" Value="Horizontal">
                    <Setter Property="Width" Value="Auto"/>
                    <Setter Property="MinWidth" Value="0"/>
                    <Setter Property="Height" Value="8"/>
                    <Setter Property="MinHeight" Value="8"/>
                    <Setter Property="Template">
                        <Setter.Value>
                            <ControlTemplate TargetType="ScrollBar">
                                <Grid Background="{TemplateBinding Background}">
                                    <Track x:Name="PART_Track" IsDirectionReversed="False">
                                        <Track.Thumb>
                                            <Thumb>
                                                <Thumb.Template>
                                                    <ControlTemplate TargetType="Thumb">
                                                        <Border x:Name="ThumbBdH" Background="#262D3B" CornerRadius="1" Margin="2,1"/>
                                                        <ControlTemplate.Triggers>
                                                            <Trigger Property="IsMouseOver" Value="True">
                                                                <Setter TargetName="ThumbBdH" Property="Background" Value="#354054"/>
                                                            </Trigger>
                                                        </ControlTemplate.Triggers>
                                                    </ControlTemplate>
                                                </Thumb.Template>
                                            </Thumb>
                                        </Track.Thumb>
                                    </Track>
                                </Grid>
                            </ControlTemplate>
                        </Setter.Value>
                    </Setter>
                </Trigger>
            </Style.Triggers>
        </Style>
    </Window.Resources>

    <!-- Root Canvas Backdrop: Obsidian + Soft 64px Hairline Grid + Subtle Top Glow -->
    <Grid Background="#0A0B0E">
        <Rectangle Fill="{StaticResource CanvasGridBrush}" IsHitTestVisible="False"/>
        <Rectangle Fill="{StaticResource CanvasTopGlowBrush}" IsHitTestVisible="False"/>

        <!-- Main Window Layout Shell -->
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="2"/>
                <RowDefinition Height="56"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="34"/>
            </Grid.RowDefinitions>

            <!-- ROW 0: 2px Anodized Top Armed Rail (Steel in Work Desk, Amber in Match Mode) -->
            <Border x:Name="ArmedTopRail" Grid.Row="0" Background="#262D3B"/>

            <!-- ROW 1: Minimal Persistent Header -->
            <Border Grid.Row="1" Background="#EB0A0B0E" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="28,0">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <!-- Left: M12-A Brand Mark, HARDSLATE Wordmark, Profile Chip & Reset Trigger -->
                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Width="28" Height="28" Background="#101319" BorderBrush="#354054" BorderThickness="1" CornerRadius="2" Margin="0,0,10,0" VerticalAlignment="Center">
                            <Viewbox Width="18" Height="20" Stretch="Uniform">
                                <Canvas Width="160" Height="180">
                                    <Path Data="M22,46 L64,25 L64,145 L22,166 Z" Fill="#EDEFF4"/>
                                    <Path Data="M96,35 L138,14 L138,134 L96,155 Z" Fill="#EDEFF4"/>
                                    <Path Data="M22,106 L138,48 L138,78 L22,136 Z" Fill="#E2A434"/>
                                </Canvas>
                            </Viewbox>
                        </Border>
                        <TextBlock x:Name="TxtBrandTitle" Text="HARDSLATE"
                                   FontFamily="Bahnschrift, Segoe UI Semibold, Segoe UI" FontSize="18" FontWeight="Bold"
                                   Foreground="#EDEFF4" VerticalAlignment="Center"/>
                        <Border x:Name="BadgeProfile" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1"
                                CornerRadius="2" Padding="8,3" Margin="12,0,0,0" MaxWidth="168" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtProfileTag" Text="AUTO-SCAN" FontFamily="Cascadia Mono, Consolas"
                                       FontSize="10" FontWeight="SemiBold" Foreground="#9AA4B5"
                                       TextTrimming="CharacterEllipsis"
                                       ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                        </Border>
                        <Button x:Name="BtnResetProfile" Style="{StaticResource GhostBtn}"
                                Height="24" FontSize="10" Padding="8,0" Margin="6,0,0,0"
                                Visibility="Collapsed" Content="AUTO-SCAN"
                                ToolTip="Clear loaded custom profile and return to live hardware auto-scan"/>
                    </StackPanel>

                    <!-- Center-Left: Clean 3-Tab Navigation -->
                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Margin="12,0,0,0">
                        <Border Width="1" Height="20" Background="#262D3B" Margin="0,0,10,0" VerticalAlignment="Center"/>
                        <Button x:Name="BtnNavOverview" Style="{StaticResource NavTabBtn}" Content="OVERVIEW" Margin="0,0,4,0"/>
                        <Button x:Name="BtnNavDiagnostics" Style="{StaticResource NavTabBtn}" Margin="0,0,4,0">
                            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                <TextBlock Text="DIAGNOSTICS" VerticalAlignment="Center"/>
                                <Border x:Name="BadgeNavDiag" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1"
                                        CornerRadius="2" Padding="5,1" Margin="7,0,0,0" VerticalAlignment="Center">
                                    <TextBlock x:Name="TxtNavDiagBadge" Text="0" FontFamily="Cascadia Mono, Consolas"
                                               FontSize="9.5" FontWeight="Bold" Foreground="#7D8899"/>
                                </Border>
                            </StackPanel>
                        </Button>
                        <Button x:Name="BtnNavTuning" Style="{StaticResource NavTabBtn}" Content="TUNING" Margin="0"/>
                    </StackPanel>

                    <!-- Right: Mode Switch Segmented Pill, Admin Status & Safety Trigger -->
                    <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2"
                                Padding="2" Margin="0,0,10,0" VerticalAlignment="Center">
                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnWorkSwitch" Style="{StaticResource ModeTabBtn}" Margin="0,0,2,0" Content="WORK DESK"/>
                                <Button x:Name="BtnMatchSwitch" Style="{StaticResource ModeTabBtn}" Margin="0" Content="MATCH MODE"/>
                            </StackPanel>
                        </Border>
                        <Button x:Name="BtnAdmin" Style="{StaticResource TacticalBtn}" Height="30" Padding="10,0"
                                FontSize="10.5" Margin="0,0,8,0" Content="ELEVATE ADMIN"/>
                        <Button x:Name="BtnPrivacyToggle" Style="{StaticResource GhostBtn}" Height="30" Padding="10,0"
                                FontSize="10.5" Margin="0" Content="SAFETY"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 2: Global Inline Amber Confirmation Banner (Zero Light-Mode Win32 Dialogs) -->
            <Border x:Name="BannerConfirm" Grid.Row="2" Visibility="Collapsed"
                    Background="#131720" BorderBrush="#61E2A434" BorderThickness="1" CornerRadius="2"
                    Margin="28,14,28,0">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="2"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="#E2A434"/>
                    <Grid Grid.Row="1" Background="{StaticResource AmberPanelWashBrush}">
                        <Grid Margin="18,12">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock x:Name="TxtConfirmPrompt" Grid.Column="0" Text="Confirm action?"
                                       FontSize="12" Foreground="#EDEFF4" VerticalAlignment="Center"
                                       TextWrapping="Wrap" Margin="0,0,16,0"/>
                            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                <Button x:Name="BtnConfirmYes" Style="{StaticResource PrimaryAmberBtn}" Height="30" Padding="14,0" Content="CONFIRM"/>
                                <Button x:Name="BtnConfirmNo" Style="{StaticResource GhostBtn}" Height="30" Padding="13,0" Margin="0" Content="CANCEL"/>
                            </StackPanel>
                        </Grid>
                    </Grid>
                </Grid>
            </Border>

            <!-- ROW 3: Primary Tabbed Workspace Host -->
            <Grid Grid.Row="3">
                <!-- VIEW 1: OVERVIEW (Default Calm Launch View) -->
                <ScrollViewer x:Name="ViewOverview" Visibility="Visible"
                              VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <Border Padding="28,16,28,14"
                            MinHeight="{Binding ViewportHeight, RelativeSource={RelativeSource AncestorType=ScrollViewer}}">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>

                        <!-- First-Run Slim Sage Reassurance Strip (Only when trustNoticeDismissed is False) -->
                        <Border x:Name="StripTrustFirstRun" Grid.Row="0" Visibility="Collapsed"
                                Background="#101319" BorderBrush="#5C84C5A8" BorderThickness="1" CornerRadius="2"
                                Margin="0,0,0,12">
                            <Grid Background="{StaticResource SagePanelWashBrush}">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="2"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <Border Grid.Column="0" Background="#84C5A8"/>
                                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Margin="14,6,12,6">
                                    <Border Background="{StaticResource PassBg}" BorderBrush="{StaticResource PassBorder}"
                                            BorderThickness="1" CornerRadius="2" Padding="7,2" Margin="0,0,10,0" VerticalAlignment="Center">
                                        <TextBlock Text="READ-ONLY" FontFamily="Cascadia Mono, Consolas" FontSize="9.5"
                                                   FontWeight="Bold" Foreground="#84C5A8"/>
                                    </Border>
                                    <TextBlock Text="Ring-3 only, zero uploads, VAC &amp; FACEIT AC safe. Nothing changes until you apply."
                                               FontSize="11.5" Foreground="#AEB7C6" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                                </StackPanel>
                                <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,4,12,4">
                                    <Button x:Name="BtnTrustDetails" Style="{StaticResource LinkBtn}" Content="DETAILS" Margin="0,0,10,0"/>
                                    <Button x:Name="BtnStripInspectScript" Style="{StaticResource LinkBtn}" Content="INSPECT SCRIPT" Margin="0,0,12,0"/>
                                    <Button x:Name="BtnStripDismissTrust" Style="{StaticResource SageGhostBtn}"
                                            Height="24" Padding="11,0" FontSize="10" Margin="0" Content="GOT IT"/>
                                </StackPanel>
                            </Grid>
                        </Border>

                        <!-- Top Band: Aligned Swiss 2-Column Grid (1.48* Hero | 18px Gutter | 1* Match Mode) -->
                        <Grid Grid.Row="1">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="1.48*"/>
                                <ColumnDefinition Width="18"/>
                                <ColumnDefinition Width="1*"/>
                            </Grid.ColumnDefinitions>

                            <!-- TOP-LEFT: Focal Readiness Hero Card (#131720 Raised Surface) -->
                            <Border Grid.Column="0" Background="#131720" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="2"/>
                                        <RowDefinition Height="*"/>
                                        <RowDefinition Height="Auto"/>
                                    </Grid.RowDefinitions>

                                    <Border x:Name="HeroTopRail" Grid.Row="0" Background="#E2A434"/>

                                    <Grid x:Name="HeroWashOverlay" Grid.Row="1" Background="{StaticResource AmberPanelWashBrush}">
                                        <Grid Margin="24,14,24,12">
                                            <Grid.RowDefinitions>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                            </Grid.RowDefinitions>

                                            <!-- Kicker & Quiet Rescan -->
                                            <Grid Grid.Row="0">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBlock Grid.Column="0" Text="SYSTEM READINESS"
                                                           FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold"
                                                           Foreground="#7D8899" VerticalAlignment="Center"/>
                                                <Button x:Name="BtnOverviewRescan" Grid.Column="1" Style="{StaticResource GhostBtn}"
                                                        Height="26" Padding="11,0" FontSize="10" Margin="0" Content="RESCAN"
                                                        ToolTip="Re-run live hardware &amp; OS audit (F5)"/>
                                            </Grid>

                                            <!-- Calm Verdict Headline -->
                                            <TextBlock x:Name="TxtHeroVerdict" Grid.Row="1" Text="Scanning Hardware..."
                                                       FontFamily="Bahnschrift, Segoe UI Semibold, Segoe UI" FontSize="25" FontWeight="Bold"
                                                       Foreground="#EDEFF4" Margin="0,5,0,2"/>

                                            <!-- 1-Line Contextual Summary -->
                                            <TextBlock x:Name="TxtHeroSummary" Grid.Row="2"
                                                       Text="Evaluating silicon, power, memory, USB, audio, network, and CS2 posture."
                                                       FontSize="12" Foreground="#AEB7C6" Margin="0,0,0,11" TextTrimming="CharacterEllipsis"/>

                                            <!-- Slim 6px Proportional Segmented Health Bar -->
                                            <Border Grid.Row="3" Height="6" Background="#06070A" BorderBrush="#262D3B"
                                                    BorderThickness="1" CornerRadius="1" Margin="0,0,0,9">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition x:Name="PassBarCol" Width="1*"/>
                                                        <ColumnDefinition x:Name="WarnBarCol" Width="0"/>
                                                        <ColumnDefinition x:Name="FailBarCol" Width="0"/>
                                                    </Grid.ColumnDefinitions>
                                                    <Border Grid.Column="0" Background="#84C5A8"/>
                                                    <Border Grid.Column="1" Background="#E2A434"/>
                                                    <Border Grid.Column="2" Background="#E56464"/>
                                                </Grid>
                                            </Border>

                                            <!-- Inline Semantic Counts Strip -->
                                            <Grid Grid.Row="4">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                                                    <Border Width="6" Height="6" Background="#84C5A8" CornerRadius="1" Margin="0,0,6,0" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="TxtPass" Text="PASS --" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="11" FontWeight="Bold" Foreground="#84C5A8" Margin="0,0,18,0" VerticalAlignment="Center"/>

                                                    <Button x:Name="BtnHeroWarn" Style="{StaticResource LinkBtn}" Padding="2,1" Margin="0,0,14,0"
                                                            ToolTip="Filter warning items in Diagnostics">
                                                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                                            <Border Width="6" Height="6" Background="#E2A434" CornerRadius="1" Margin="0,0,6,0" VerticalAlignment="Center"/>
                                                            <TextBlock x:Name="TxtWarn" Text="WARN --" FontFamily="Cascadia Mono, Consolas"
                                                                       FontSize="11" FontWeight="Bold" Foreground="#E2A434" VerticalAlignment="Center"/>
                                                        </StackPanel>
                                                    </Button>

                                                    <Button x:Name="BtnHeroFail" Style="{StaticResource LinkBtn}" Padding="2,1"
                                                            ToolTip="Filter failed items in Diagnostics">
                                                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                                            <Border Width="6" Height="6" Background="#E56464" CornerRadius="1" Margin="0,0,6,0" VerticalAlignment="Center"/>
                                                            <TextBlock x:Name="TxtFail" Text="FAIL --" FontFamily="Cascadia Mono, Consolas"
                                                                       FontSize="11" FontWeight="Bold" Foreground="#E56464" VerticalAlignment="Center"/>
                                                        </StackPanel>
                                                    </Button>
                                                </StackPanel>
                                                <TextBlock x:Name="TxtTotalChecks" Grid.Column="1" Text="-- total checks"
                                                           FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#7D8899" VerticalAlignment="Center"/>
                                            </Grid>
                                        </Grid>
                                        <!-- Subtle 8x8 Machined Corner L-Ticks -->
                                        <Border Width="8" Height="8" BorderBrush="#59E2A434" BorderThickness="1,0,0,1" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="6,0,0,6" IsHitTestVisible="False"/>
                                        <Border Width="8" Height="8" BorderBrush="#59E2A434" BorderThickness="0,0,1,1" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,6,6" IsHitTestVisible="False"/>
                                    </Grid>

                                    <!-- Integrated Quiet Hardware Spec Footer Strip (Split Model + Right-Aligned Spec Meta) -->
                                    <Border Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="22,9">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>

                                            <StackPanel x:Name="BayCpuBox" Grid.Column="0" Background="Transparent">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="Auto"/>
                                                        <ColumnDefinition Width="*"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="CPU" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="TxtBayCpuMeta" Grid.Column="1" Text="" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#9AA4B5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="6,0,0,0" TextTrimming="CharacterEllipsis"/>
                                                </Grid>
                                                <TextBlock x:Name="TxtBayCpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4"
                                                           Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                            <Border Grid.Column="1" Width="1" Background="#262D3B" Margin="10,2"/>

                                            <StackPanel x:Name="BayGpuBox" Grid.Column="2" Background="Transparent">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="Auto"/>
                                                        <ColumnDefinition Width="*"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="GPU" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="TxtBayGpuMeta" Grid.Column="1" Text="" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#9AA4B5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="6,0,0,0" TextTrimming="CharacterEllipsis"/>
                                                </Grid>
                                                <TextBlock x:Name="TxtBayGpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4"
                                                           Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                            <Border Grid.Column="3" Width="1" Background="#262D3B" Margin="10,2"/>

                                            <StackPanel x:Name="BayDispBox" Grid.Column="4" Background="Transparent">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="Auto"/>
                                                        <ColumnDefinition Width="*"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="DISPLAY" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="TxtBayDispMeta" Grid.Column="1" Text="" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#9AA4B5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="6,0,0,0" TextTrimming="CharacterEllipsis"/>
                                                </Grid>
                                                <TextBlock x:Name="TxtBayDisp" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4"
                                                           Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                            <Border Grid.Column="5" Width="1" Background="#262D3B" Margin="10,2"/>

                                            <StackPanel x:Name="BayAudioBox" Grid.Column="6" Background="Transparent">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="Auto"/>
                                                        <ColumnDefinition Width="*"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="AUDIO" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="TxtBayAudioMeta" Grid.Column="1" Text="" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#9AA4B5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="6,0,0,0" TextTrimming="CharacterEllipsis"/>
                                                </Grid>
                                                <TextBlock x:Name="TxtBayAudio" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4"
                                                           Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                        </Grid>
                                    </Border>
                                </Grid>
                            </Border>

                            <!-- TOP-RIGHT: Session / Match Mode Card (#101319 Quiet Card) -->
                            <Border Grid.Column="2" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="2"/>
                                        <RowDefinition Height="*"/>
                                    </Grid.RowDefinitions>
                                    <Border x:Name="MatchCardTopRail" Grid.Row="0" Background="#262D3B"/>
                                    <Grid Grid.Row="1">
                                        <Rectangle x:Name="MatchCardWash" Fill="{StaticResource AmberPanelWashBrush}" Visibility="Collapsed" IsHitTestVisible="False"/>
                                        <Grid Margin="22,14,22,14">
                                            <Grid.RowDefinitions>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="*"/>
                                                <RowDefinition Height="Auto"/>
                                            </Grid.RowDefinitions>

                                            <Grid Grid.Row="0">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBlock Grid.Column="0" Text="SESSION MODE" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                <Border x:Name="BadgeMatchPosture" Grid.Column="1" Background="#0C0E13" BorderBrush="#262D3B"
                                                        BorderThickness="1" CornerRadius="2" Padding="8,2" VerticalAlignment="Center">
                                                    <TextBlock x:Name="TxtMatchPosture" Text="WORK DESK" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="9.5" FontWeight="Bold" Foreground="#9AA4B5"/>
                                                </Border>
                                            </Grid>

                                            <StackPanel Grid.Row="1" Margin="0,8,0,0">
                                                <TextBlock x:Name="TxtMatchTitle" Text="Daily Work Desk"
                                                           FontSize="16" FontWeight="SemiBold" Foreground="#EDEFF4"/>
                                                <TextBlock x:Name="TxtMatchDesc" Text="Standard desktop posture. Arm Match Mode before CS2."
                                                           FontSize="11.5" Foreground="#9AA4B5" Margin="0,3,0,0" TextWrapping="Wrap"/>
                                            </StackPanel>

                                            <Border Grid.Row="2" Height="1" Background="#262D3B" Margin="0,11,0,10"/>

                                            <StackPanel Grid.Row="3" Orientation="Horizontal" VerticalAlignment="Top">
                                                <CheckBox x:Name="ChkFenceVoip" Style="{StaticResource DarkCheck}" Content="Fence Discord" IsChecked="True" Margin="0,0,18,0"/>
                                                <CheckBox x:Name="ChkCloseBrowsers" Style="{StaticResource DarkCheck}" Content="Trim Browsers" IsChecked="False"/>
                                            </StackPanel>

                                            <Grid Grid.Row="4" Margin="0,12,0,0" VerticalAlignment="Bottom">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <Button x:Name="BtnMatchCardToggle" Grid.Column="0" Style="{StaticResource TacticalBtn}"
                                                        Height="32" Margin="0,0,8,0" Content="ARM MATCH MODE"/>
                                                <Button x:Name="BtnShortcut" Grid.Column="1" Style="{StaticResource GhostBtn}"
                                                        Height="32" Padding="12,0" FontSize="10.5" Margin="0" Content="DESKTOP SHORTCUT"
                                                        ToolTip="Create a Desktop shortcut to toggle Match Mode directly"/>
                                            </Grid>
                                        </Grid>
                                    </Grid>
                                </Grid>
                            </Border>
                        </Grid>

                        <!-- Bottom Band: Same Aligned Swiss 2-Column Grid (1.48* Needs Attention | 18px Gutter | 1* Baseline Workflow) -->
                        <Grid Grid.Row="2" Margin="0,14,0,0">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="1.48*"/>
                                <ColumnDefinition Width="18"/>
                                <ColumnDefinition Width="1*"/>
                            </Grid.ColumnDefinitions>

                            <!-- BOTTOM-LEFT: Needs Attention Card -->
                            <Border Grid.Column="0" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="Auto"/>
                                        <RowDefinition Height="*"/>
                                        <RowDefinition Height="Auto"/>
                                    </Grid.RowDefinitions>

                                    <Border Grid.Row="0" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="22,10">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                                                <TextBlock Text="NEEDS ATTENTION" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                <Border x:Name="BadgeAttention" Background="{StaticResource WarnBg}" BorderBrush="{StaticResource WarnBorder}"
                                                        BorderThickness="1" CornerRadius="2" Padding="7,2" Margin="10,0,0,0" VerticalAlignment="Center">
                                                    <TextBlock x:Name="TxtAttentionCount" Text="0 DRIFT" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="9.5" FontWeight="Bold" Foreground="#E2A434"/>
                                                </Border>
                                            </StackPanel>
                                            <Button x:Name="BtnViewAllChecks" Grid.Column="1" Style="{StaticResource LinkBtn}"
                                                    Content="Inspect all checks ->" VerticalAlignment="Center"/>
                                        </Grid>
                                    </Border>

                                    <Grid Grid.Row="1">
                                        <!-- Calm Sage Empty State (Visible when 0 FAIL & 0 WARN) -->
                                        <Border x:Name="EmptyAttentionState" Visibility="Collapsed" Background="{StaticResource SagePanelWashBrush}" Padding="28,24">
                                            <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
                                                <Border Width="34" Height="34" Background="{StaticResource PassBg}" BorderBrush="{StaticResource PassBorder}"
                                                        BorderThickness="1" CornerRadius="2" HorizontalAlignment="Center" Margin="0,0,0,12">
                                                    <Path Data="M 9,17 L 15,23 L 25,11" Stroke="#84C5A8" StrokeThickness="2.2"
                                                          StrokeStartLineCap="Square" StrokeEndLineCap="Square"/>
                                                </Border>
                                                <TextBlock Text="Zero drift detected across all checks"
                                                           FontSize="14" FontWeight="SemiBold" Foreground="#EDEFF4" HorizontalAlignment="Center"/>
                                                <TextBlock Text="Hardware, Windows baseline, and CS2 posture are compliant."
                                                           FontSize="11.5" Foreground="#9AA4B5" HorizontalAlignment="Center" Margin="0,5,0,0"/>
                                            </StackPanel>
                                        </Border>

                                        <!-- Top Prioritized Drift Rows (Max 4 + overflow link) -->
                                        <ScrollViewer x:Name="ScrollTopIssues" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                                            <StackPanel x:Name="PanelTopIssues"/>
                                        </ScrollViewer>
                                    </Grid>

                                    <!-- Card Footer: Poll Bench Status Prompt + Drift Filter Shortcut -->
                                    <Border Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="22,9">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                                                <TextBlock x:Name="TxtPollPrompt" Text="Mouse Poll Bench not run yet"
                                                           FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                <Button x:Name="BtnJumpPollBench" Style="{StaticResource LinkBtn}"
                                                        Foreground="#E2A434" Margin="8,0,0,0" Content="Open Tuning ->"/>
                                            </StackPanel>
                                            <Button x:Name="BtnViewDriftOnly" Grid.Column="1" Style="{StaticResource LinkBtn}"
                                                    Content="View drift only ->" VerticalAlignment="Center"/>
                                        </Grid>
                                    </Border>
                                </Grid>
                            </Border>

                            <!-- BOTTOM-RIGHT: Guided 1-2-3 Baseline Workflow Card -->
                            <Border Grid.Column="2" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="Auto"/>
                                        <RowDefinition Height="*"/>
                                        <RowDefinition Height="Auto"/>
                                    </Grid.RowDefinitions>

                                    <Border Grid.Row="0" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="22,10">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Grid.Column="0" Text="BASELINE WORKFLOW" FontFamily="Cascadia Mono, Consolas"
                                                       FontSize="10" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                            <TextBlock x:Name="TxtWorkflowMode" Grid.Column="1" Text="AUTO-SCAN" FontFamily="Cascadia Mono, Consolas"
                                                       FontSize="10" FontWeight="SemiBold" Foreground="#9AA4B5" VerticalAlignment="Center"
                                                       MaxWidth="160" TextTrimming="CharacterEllipsis"/>
                                        </Grid>
                                    </Border>

                                    <!-- 3 Guided Workflow Steps (Top-Aligned to Row 1 of Needs Attention) -->
                                    <StackPanel Grid.Row="1" Margin="22,2,22,4" VerticalAlignment="Top">
                                        <!-- Step 01 -->
                                        <Border BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="0,10">
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="24"/>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="144"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBlock x:Name="TxtStep01" Grid.Column="0" Text="01" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10.5" FontWeight="Bold" Foreground="#E2A434" VerticalAlignment="Center"/>
                                                <StackPanel Grid.Column="1" Margin="0,0,10,0" VerticalAlignment="Center">
                                                    <TextBlock Text="Export Intake" FontSize="13" FontWeight="SemiBold" Foreground="#EDEFF4"/>
                                                    <TextBlock Text="Anonymized snapshot to Desktop" FontSize="11" Foreground="#9AA4B5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                                                </StackPanel>
                                                <Button x:Name="BtnExportIntake" Grid.Column="2" Style="{StaticResource PrimaryAmberBtn}"
                                                        Height="32" Margin="0" Padding="8,0" FontSize="10.5" Content="1. EXPORT INTAKE"/>
                                            </Grid>
                                        </Border>

                                        <!-- Step 02 -->
                                        <Border BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="0,10">
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="24"/>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="144"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBlock x:Name="TxtStep02" Grid.Column="0" Text="02" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10.5" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                <StackPanel Grid.Column="1" Margin="0,0,10,0" VerticalAlignment="Center">
                                                    <TextBlock Text="Load Profile" FontSize="13" FontWeight="SemiBold" Foreground="#EDEFF4"/>
                                                    <TextBlock Text="Import compiled hardware JSON" FontSize="11" Foreground="#9AA4B5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                                                </StackPanel>
                                                <Button x:Name="BtnLoadProfile" Grid.Column="2" Style="{StaticResource TacticalBtn}"
                                                        Height="32" Margin="0" Padding="8,0" FontSize="10.5" Content="2. LOAD PROFILE"/>
                                            </Grid>
                                        </Border>

                                        <!-- Step 03 -->
                                        <Border Padding="0,10">
                                            <StackPanel>
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="24"/>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="144"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock x:Name="TxtStep03" Grid.Column="0" Text="03" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="10.5" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                    <StackPanel Grid.Column="1" Margin="0,0,10,0" VerticalAlignment="Center">
                                                        <TextBlock Text="Apply Baseline" FontSize="13" FontWeight="SemiBold" Foreground="#EDEFF4"/>
                                                        <TextBlock Text="Preview diff, snapshot &amp; lock OS/audio" FontSize="11" Foreground="#9AA4B5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                                                    </StackPanel>
                                                    <Button x:Name="BtnEnforce" Grid.Column="2" Style="{StaticResource AmberOutlineBtn}"
                                                            Height="32" Margin="0" Padding="8,0" FontSize="10.5" Content="3. APPLY BASELINE"/>
                                                </Grid>
                                                <CheckBox x:Name="ChkManageCs2Autoexec" Style="{StaticResource DarkCheck}" IsChecked="False"
                                                          FontSize="10.5" Margin="24,8,0,0"
                                                          Content="Opt-in: Manage CS2 engine block in autoexec.cfg"
                                                          ToolTip="Off by default. Inserts only a 4-line delimited engine block while preserving 100% of existing player lines byte-for-byte."/>
                                            </StackPanel>
                                        </Border>
                                    </StackPanel>

                                    <!-- Quiet Utility Footer: Preview Dry-Run, Change Receipt & Safely Separated Rollback -->
                                    <Border Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="22,9">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="8"/>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <Button x:Name="BtnDryRun" Grid.Column="0" Style="{StaticResource GhostBtn}"
                                                    Height="28" Padding="10,0" FontSize="10" Margin="0" Content="PREVIEW (-WHATIF)"
                                                    ToolTip="Simulate baseline changes safely without writing to Windows"/>
                                            <Button x:Name="BtnChangeReceipt" Grid.Column="2" Style="{StaticResource GhostBtn}"
                                                    Height="28" Padding="10,0" FontSize="10" Margin="0" Content="CHANGE RECEIPT"
                                                    ToolTip="Inspect last before/after change ledger and rollback snapshot status"/>
                                            <Button x:Name="BtnRollback" Grid.Column="4" Style="{StaticResource DangerGhostBtn}"
                                                    Height="28" Padding="10,0" FontSize="10" Margin="0" Content="ROLLBACK"
                                                    ToolTip="Restore immutable pre-HARDSLATE golden snapshot (Windows, PCIe/NIC, audio, power, and CS2 files)"/>
                                        </Grid>
                                    </Border>
                                </Grid>
                            </Border>
                        </Grid>
                        </Grid>
                    </Border>
                </ScrollViewer>

                <!-- VIEW 2: DIAGNOSTICS (Full-Width 34-Row Audit Matrix & Selected Check Inspector) -->
                <Grid x:Name="ViewDiagnostics" Visibility="Collapsed" Margin="28,20,28,20">
                    <Border Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>

                            <!-- Clean Top Filter Toolbar -->
                            <Border Grid.Row="0" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="20,12">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>

                                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,18,0">
                                        <TextBlock Text="HARDWARE &amp; OS CHECKS" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="11" FontWeight="Bold" Foreground="#EDEFF4" VerticalAlignment="Center"/>
                                        <TextBlock x:Name="TxtFilterCount" Text="0 of 0" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10.5" Foreground="#7D8899" VerticalAlignment="Center" Margin="12,0,0,0"/>
                                    </StackPanel>

                                    <Grid Grid.Column="1">
                                        <TextBox x:Name="TxtFilter" Style="{StaticResource DarkInput}" Height="32" Padding="10,4"/>
                                        <TextBlock x:Name="TxtFilterHint" Text="Filter area, check, or live reading... (Ctrl+F)"
                                                   FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#7D8899"
                                                   VerticalAlignment="Center" Margin="11,0,0,0" IsHitTestVisible="False"/>
                                    </Grid>

                                    <StackPanel Grid.Column="2" Orientation="Horizontal" Margin="16,0,0,0" VerticalAlignment="Center">
                                        <CheckBox x:Name="ChkIssuesOnly" Style="{StaticResource DarkCheck}" Content="Drift Only" Margin="0,0,16,0"/>
                                        <Button x:Name="BtnRefresh" Style="{StaticResource TacticalBtn}" Height="32" Margin="0" Padding="14,0" Content="RESCAN"/>
                                    </StackPanel>
                                </Grid>
                            </Border>

                            <!-- Full-Width Airy Audit Matrix -->
                            <ListView x:Name="LvChecks" Grid.Row="1" Background="#101319" BorderThickness="0" Foreground="#EDEFF4"
                                      ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                                      VirtualizingPanel.IsVirtualizing="True">
                                <ListView.ItemContainerStyle>
                                    <Style TargetType="ListViewItem">
                                        <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
                                        <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
                                        <Setter Property="Padding" Value="8,10"/>
                                        <Setter Property="Background" Value="Transparent"/>
                                        <Setter Property="BorderBrush" Value="#262D3B"/>
                                        <Setter Property="BorderThickness" Value="0,0,0,1"/>
                                        <Setter Property="Template">
                                            <Setter.Value>
                                                <ControlTemplate TargetType="ListViewItem">
                                                    <Border x:Name="RowBd"
                                                            Background="{TemplateBinding Background}"
                                                            BorderBrush="{TemplateBinding BorderBrush}"
                                                            BorderThickness="{TemplateBinding BorderThickness}">
                                                        <Grid>
                                                            <Grid.ColumnDefinitions>
                                                                <ColumnDefinition Width="2"/>
                                                                <ColumnDefinition Width="*"/>
                                                            </Grid.ColumnDefinitions>
                                                            <Border x:Name="RowRail" Grid.Column="0" Background="Transparent"/>
                                                            <Border Grid.Column="1" Padding="{TemplateBinding Padding}">
                                                                <GridViewRowPresenter VerticalAlignment="Center"/>
                                                            </Border>
                                                        </Grid>
                                                    </Border>
                                                    <ControlTemplate.Triggers>
                                                        <Trigger Property="IsMouseOver" Value="True">
                                                            <Setter TargetName="RowBd" Property="Background" Value="#141821"/>
                                                        </Trigger>
                                                        <Trigger Property="IsSelected" Value="True">
                                                            <Setter TargetName="RowBd" Property="Background" Value="#131720"/>
                                                            <Setter TargetName="RowRail" Property="Background" Value="#E2A434"/>
                                                        </Trigger>
                                                    </ControlTemplate.Triggers>
                                                </ControlTemplate>
                                            </Setter.Value>
                                        </Setter>
                                    </Style>
                                </ListView.ItemContainerStyle>
                                <ListView.View>
                                    <GridView>
                                        <GridViewColumn Header="STATUS" Width="82">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <Border Style="{StaticResource StatusTagBorder}" Margin="6,0,6,0">
                                                        <TextBlock Text="{Binding Status}" Style="{StaticResource StatusTagText}"/>
                                                    </Border>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                        <GridViewColumn Header="AREA" Width="108">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <TextBlock Text="{Binding Domain}" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="10.5" FontWeight="SemiBold" Foreground="#9AA4B5"
                                                               VerticalAlignment="Center" Margin="4,0,8,0"/>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                        <GridViewColumn Header="CHECK" Width="268">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <TextBlock Text="{Binding Check}" FontSize="12.5" FontWeight="SemiBold"
                                                               Foreground="#EDEFF4" VerticalAlignment="Center" Margin="4,0,12,0"
                                                               TextTrimming="CharacterEllipsis" ToolTip="{Binding Check}"/>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                        <GridViewColumn x:Name="ColDetail" Header="LIVE READING" Width="660">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <TextBlock Text="{Binding Detail}" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="11.5" Foreground="#AEB7C6" VerticalAlignment="Center"
                                                               Margin="4,0,12,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Detail}"/>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                    </GridView>
                                </ListView.View>
                            </ListView>

                            <!-- Docked Selected Check Inspector (Dynamic 3px Semantic Left Rail) -->
                            <Border x:Name="BorderInspector" Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="3"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Border x:Name="InspectorAccentRail" Grid.Column="0" Background="#354054"/>

                                    <Grid Grid.Column="1" Margin="20,14">
                                        <Grid.RowDefinitions>
                                            <RowDefinition Height="Auto"/>
                                            <RowDefinition Height="Auto"/>
                                            <RowDefinition Height="Auto"/>
                                        </Grid.RowDefinitions>

                                        <Grid Grid.Row="0" Margin="0,0,0,8">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <WrapPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,12,0">
                                                <TextBlock Text="SELECTED CHECK INSPECTOR" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                                <Border x:Name="BadgeInspectorStatus" CornerRadius="2" BorderThickness="1" Padding="7,2" MinWidth="46"
                                                        Background="{StaticResource InfoBg}" BorderBrush="{StaticResource InfoBorder}"
                                                        VerticalAlignment="Center" Margin="0,0,10,0">
                                                    <TextBlock x:Name="TxtInspectorStatus" Text="INFO" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="10" FontWeight="Bold" Foreground="{StaticResource InfoText}" HorizontalAlignment="Center"/>
                                                </Border>
                                                <TextBlock x:Name="TxtInspectorDomain" Text="AREA" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10.5" FontWeight="Bold" Foreground="#9AA4B5" VerticalAlignment="Center"/>
                                                <TextBlock Text="  /  " FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#354054" VerticalAlignment="Center"/>
                                                <TextBlock x:Name="TxtInspectorCheck" Text="Select a check row" FontSize="13" FontWeight="SemiBold"
                                                           Foreground="#EDEFF4" VerticalAlignment="Center" TextWrapping="Wrap"/>
                                            </WrapPanel>
                                            <Button x:Name="BtnCopyCheck" Grid.Column="1" Style="{StaticResource GhostBtn}"
                                                    Height="28" Padding="12,0" Margin="0" FontSize="10.5" VerticalAlignment="Center" Content="COPY CHECK"/>
                                        </Grid>

                                        <Grid Grid.Row="1" Margin="0,0,0,6">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="76"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Grid.Column="0" Text="READING" FontFamily="Cascadia Mono, Consolas"
                                                       FontSize="10" FontWeight="Bold" Foreground="#7D8899" Margin="0,2,0,0"/>
                                            <TextBlock x:Name="TxtInspectorDetail" Grid.Column="1" Text="--" FontFamily="Cascadia Mono, Consolas"
                                                       FontSize="11.5" Foreground="#EDEFF4" TextWrapping="Wrap"/>
                                        </Grid>

                                        <Grid Grid.Row="2">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="76"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Grid.Column="0" Text="ACTION" FontFamily="Cascadia Mono, Consolas"
                                                       FontSize="10" FontWeight="Bold" Foreground="#E2A434" Margin="0,2,0,0"/>
                                            <TextBlock x:Name="TxtInspectorFixHint" Grid.Column="1" Text="--" FontSize="12"
                                                       Foreground="#AEB7C6" TextWrapping="Wrap"/>
                                        </Grid>
                                    </Grid>
                                </Grid>
                            </Border>
                        </Grid>
                    </Border>
                </Grid>

                <!-- VIEW 3: TUNING (Dedicated Mouse Poll Bench & CS2 Writable Prefs Workspace) -->
                <ScrollViewer x:Name="ViewTuning" Visibility="Collapsed"
                              VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <StackPanel Margin="28,22,28,20">
                        <!-- CARD 1: Fused 2-Column Mouse Poll Bench Calculator Chassis -->
                        <Border Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                            <Grid>
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="2"/>
                                    <RowDefinition Height="Auto"/>
                                </Grid.RowDefinitions>
                                <Border Grid.Row="0" Background="#E2A434"/>

                                <Grid Grid.Row="1">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="1*"/>
                                        <ColumnDefinition Width="1"/>
                                        <ColumnDefinition Width="1.35*"/>
                                    </Grid.ColumnDefinitions>

                                    <!-- Left: Controls -->
                                    <StackPanel Grid.Column="0" Background="#101319" Margin="24,20">
                                        <TextBlock Text="01 / INPUT TELEMETRY" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" FontWeight="Bold" Foreground="#E2A434"/>
                                        <TextBlock Text="Mouse Poll Bench (3.0s)" FontSize="16" FontWeight="SemiBold"
                                                   Foreground="#EDEFF4" Margin="0,4,0,18"/>

                                        <TextBlock Text="POLL RATE (HZ)" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" FontWeight="Bold" Foreground="#7D8899" Margin="0,0,0,8"/>
                                        <Grid Margin="0,0,0,16">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>
                                            <Button x:Name="BtnHz1000" Grid.Column="0" Style="{StaticResource SegmentBtn}" Content="1000" Tag="1000" Margin="0"/>
                                            <Button x:Name="BtnHz2000" Grid.Column="2" Style="{StaticResource SegmentBtn}" Content="2000" Tag="2000" Margin="0"/>
                                            <Button x:Name="BtnHz4000" Grid.Column="4" Style="{StaticResource SegmentBtn}" Content="4000" Tag="4000" Margin="0"/>
                                            <Button x:Name="BtnHz8000" Grid.Column="6" Style="{StaticResource SegmentBtn}" Content="8000" Tag="8000" Margin="0"/>
                                        </Grid>

                                        <TextBlock Text="MOUSE DPI" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" FontWeight="Bold" Foreground="#7D8899" Margin="0,0,0,8"/>
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>
                                            <Button x:Name="BtnDpi400" Grid.Column="0" Style="{StaticResource SegmentBtn}" Content="400" Tag="400" Margin="0"/>
                                            <Button x:Name="BtnDpi800" Grid.Column="2" Style="{StaticResource SegmentBtn}" Content="800" Tag="800" Margin="0"/>
                                            <Button x:Name="BtnDpi1600" Grid.Column="4" Style="{StaticResource SegmentBtn}" Content="1600" Tag="1600" Margin="0"/>
                                            <Button x:Name="BtnDpi3200" Grid.Column="6" Style="{StaticResource SegmentBtn}" Content="3200" Tag="3200" Margin="0"/>
                                        </Grid>

                                        <Button x:Name="BtnRunBench" Style="{StaticResource PrimaryAmberBtn}"
                                                Height="40" Margin="0,18,0,0" FontSize="12" Content="CAPTURE 3.0s"/>
                                        <TextBlock Text="Move mouse in smooth continuous circles during capture."
                                                   FontSize="11.5" Foreground="#7D8899" Margin="0,9,0,0"/>
                                    </StackPanel>

                                    <!-- Internal 1px Vertical Hairline -->
                                    <Border Grid.Column="1" Background="#262D3B"/>

                                    <!-- Right: Focal Raised Telemetry Wells & Verdict Panel -->
                                    <Grid Grid.Column="2" Background="#131720">
                                        <Rectangle Fill="{StaticResource AmberPanelWashBrush}" IsHitTestVisible="False"/>
                                        <Grid Margin="24,20">
                                            <Grid.RowDefinitions>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="*"/>
                                                <RowDefinition Height="Auto"/>
                                            </Grid.RowDefinitions>

                                            <TextBlock Grid.Row="0" Text="LIVE RAW INPUT READOUT" FontFamily="Cascadia Mono, Consolas"
                                                       FontSize="10" FontWeight="Bold" Foreground="#7D8899" Margin="0,0,0,12"/>

                                            <Grid Grid.Row="1">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="10"/>
                                                    <ColumnDefinition Width="*"/>
                                                </Grid.ColumnDefinitions>
                                                <Grid.RowDefinitions>
                                                    <RowDefinition Height="*"/>
                                                    <RowDefinition Height="10"/>
                                                    <RowDefinition Height="*"/>
                                                </Grid.RowDefinitions>

                                                <Border Grid.Row="0" Grid.Column="0" Background="#06070A" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="16,14">
                                                    <StackPanel VerticalAlignment="Center">
                                                        <TextBlock Text="SUSTAINED RATE" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                                        <TextBlock x:Name="TxtBenchHz" Text="-- Hz" FontFamily="Cascadia Mono, Consolas" FontSize="16" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,6,0,0"/>
                                                    </StackPanel>
                                                </Border>
                                                <Border Grid.Row="0" Grid.Column="2" Background="#06070A" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="16,14">
                                                    <StackPanel VerticalAlignment="Center">
                                                        <TextBlock Text="POLL INTERVAL" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                                        <TextBlock x:Name="TxtBenchCadence" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="16" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,6,0,0"/>
                                                    </StackPanel>
                                                </Border>
                                                <Border Grid.Row="2" Grid.Column="0" Background="#06070A" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="16,14">
                                                    <StackPanel VerticalAlignment="Center">
                                                        <TextBlock Text="PEAK HAND SPEED" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                                        <TextBlock x:Name="TxtBenchIps" Text="-- in/s" FontFamily="Cascadia Mono, Consolas" FontSize="16" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,6,0,0"/>
                                                    </StackPanel>
                                                </Border>
                                                <Border Grid.Row="2" Grid.Column="2" Background="#06070A" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="16,14">
                                                    <StackPanel VerticalAlignment="Center">
                                                        <TextBlock Text="USB JITTER (STD DEV)" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                                        <TextBlock x:Name="TxtBenchJitter" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="16" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,6,0,0"/>
                                                    </StackPanel>
                                                </Border>
                                            </Grid>

                                            <!-- Recessed Kinematics Verdict Panel -->
                                            <Border Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Margin="0,14,0,0">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="3"/>
                                                        <ColumnDefinition Width="*"/>
                                                    </Grid.ColumnDefinitions>
                                                    <Border x:Name="BenchVerdictRail" Grid.Column="0" Background="#354054"/>
                                                    <TextBlock x:Name="TxtBenchHeadline" Grid.Column="1"
                                                               Text="Move mouse in smooth continuous circles during 3.0s capture."
                                                               FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#9AA4B5"
                                                               Padding="14,12" TextWrapping="Wrap"/>
                                                </Grid>
                                            </Border>
                                        </Grid>
                                        <!-- Subtle 8x8 Machined Corner L-Ticks -->
                                        <Border Width="8" Height="8" BorderBrush="#59E2A434" BorderThickness="1,0,0,1" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="6,0,0,6" IsHitTestVisible="False"/>
                                        <Border Width="8" Height="8" BorderBrush="#59E2A434" BorderThickness="0,0,1,1" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,6,6" IsHitTestVisible="False"/>
                                    </Grid>
                                </Grid>
                            </Grid>
                        </Border>

                        <!-- CARD 2: CS2 Live Cvar Inspector & Optional Prefs Export -->
                        <Border Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Margin="0,20,0,0" Padding="24,20">
                            <StackPanel>
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <StackPanel Grid.Column="0">
                                        <TextBlock Text="02 / COUNTER-STRIKE 2" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" FontWeight="Bold" Foreground="#7D8899"/>
                                        <TextBlock Text="Live Player Cvars (Read from CS2 VCFG / Optional Prefs Export)" FontSize="15.5" FontWeight="SemiBold"
                                                   Foreground="#EDEFF4" Margin="0,4,0,0"/>
                                        <TextBlock x:Name="TxtCs2Source" Text="Source: Scanning..." FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" Foreground="#7D8899" Margin="0,4,0,0"/>
                                    </StackPanel>
                                    <Border x:Name="BadgeLiveEdpi" Grid.Column="1" Background="#0C0E13" BorderBrush="#262D3B"
                                            BorderThickness="1" CornerRadius="2" Padding="12,6" VerticalAlignment="Center">
                                        <TextBlock x:Name="TxtLiveEdpi" Text="eDPI --" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="11" FontWeight="SemiBold" Foreground="#9AA4B5"/>
                                    </Border>
                                </Grid>

                                <!-- Structured Horizontal Form with Labels Above Inputs (Zero Fabricated Defaults) -->
                                <Grid Margin="0,18,0,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="14"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="14"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="14"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="14"/>
                                        <ColumnDefinition Width="1.35*"/>
                                    </Grid.ColumnDefinitions>

                                    <StackPanel Grid.Column="0">
                                        <TextBlock Text="SENSITIVITY" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="SemiBold" Foreground="#7D8899" Margin="0,0,0,6"/>
                                        <TextBox x:Name="TxtCsSens" Style="{StaticResource DarkInput}" Height="34" Text=""/>
                                    </StackPanel>

                                    <StackPanel Grid.Column="2">
                                        <TextBlock Text="SIZE" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="SemiBold" Foreground="#7D8899" Margin="0,0,0,6"/>
                                        <TextBox x:Name="TxtCsSize" Style="{StaticResource DarkInput}" Height="34" Text=""/>
                                    </StackPanel>

                                    <StackPanel Grid.Column="4">
                                        <TextBlock Text="GAP" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="SemiBold" Foreground="#7D8899" Margin="0,0,0,6"/>
                                        <TextBox x:Name="TxtCsGap" Style="{StaticResource DarkInput}" Height="34" Text=""/>
                                    </StackPanel>

                                    <StackPanel Grid.Column="6">
                                        <TextBlock Text="THICKNESS" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="SemiBold" Foreground="#7D8899" Margin="0,0,0,6"/>
                                        <TextBox x:Name="TxtCsThick" Style="{StaticResource DarkInput}" Height="34" Text=""/>
                                    </StackPanel>

                                    <StackPanel Grid.Column="8">
                                        <TextBlock Text="COLOR (1=Grn 2=Yel 4=Cyn)" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="SemiBold" Foreground="#7D8899" Margin="0,0,0,6"/>
                                        <TextBox x:Name="TxtCsColor" Style="{StaticResource DarkInput}" Height="34" Text=""/>
                                    </StackPanel>
                                </Grid>

                                <!-- Bottom Action Row -->
                                <Border BorderBrush="#262D3B" BorderThickness="0,1,0,0" Margin="0,18,0,0" Padding="0,14,0,0">
                                    <Grid>
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                                            <CheckBox x:Name="ChkCsDot" Style="{StaticResource DarkCheck}" Content="Center Dot" Margin="0,0,22,0"/>
                                            <CheckBox x:Name="ChkCsOutline" Style="{StaticResource DarkCheck}" Content="Outline"/>
                                        </StackPanel>
                                        <Button x:Name="BtnSaveCs2Prefs" Grid.Column="1" Style="{StaticResource AmberOutlineBtn}"
                                                Height="34" Padding="18,0" Margin="0" Content="REVIEW &amp; SAVE PREFS.CFG"
                                                ToolTip="Preview exact diff and create verified snapshot before writing hardslate_prefs.cfg (never touches autoexec.cfg or Steam VCFG)"/>
                                    </Grid>
                                </Border>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </ScrollViewer>
            </Grid>

            <!-- ROW 4: Collapsible Recessed Activity Log Drawer (Collapsed by Default on Launch) -->
            <Border x:Name="DrawerActivityLog" Grid.Row="4" Visibility="Collapsed" Height="192"
                    Background="#06070A" BorderBrush="#354054" BorderThickness="0,1,0,0">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="34"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>

                    <Border Grid.Row="0" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="28,0">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Grid.Column="0" Text="ACTIVITY LOG" FontFamily="Cascadia Mono, Consolas"
                                       FontSize="10" FontWeight="Bold" Foreground="#EDEFF4" VerticalAlignment="Center"/>
                            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                <Button x:Name="BtnCopyLog" Style="{StaticResource GhostBtn}" Height="24" Padding="10,0" FontSize="10" Margin="0,0,6,0" Content="COPY"/>
                                <Button x:Name="BtnClearLog" Style="{StaticResource GhostBtn}" Height="24" Padding="10,0" FontSize="10" Margin="0,0,6,0" Content="CLEAR"/>
                                <Button x:Name="BtnHideLog" Style="{StaticResource GhostBtn}" Height="24" Padding="10,0" FontSize="10" Margin="0" Content="HIDE"/>
                            </StackPanel>
                        </Grid>
                    </Border>

                    <TextBox x:Name="TxtConsole" Grid.Row="1" Background="#06070A" Foreground="#AEB7C6"
                             BorderThickness="0" Padding="28,10" FontFamily="Cascadia Mono, Consolas" FontSize="11"
                             IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
                </Grid>
            </Border>

            <!-- ROW 5: Persistent Thin Bottom Status Bar (34px) -->
            <Border Grid.Row="5" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="28,0">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,16,0">
                        <Border x:Name="DotLogStatus" Width="6" Height="6" Background="#84C5A8" CornerRadius="1" Margin="0,0,8,0" VerticalAlignment="Center"/>
                        <TextBlock x:Name="TxtStatusLatest" Text="Initializing hardware audit..."
                                   FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#9AA4B5"
                                   VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                    </StackPanel>

                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock x:Name="TxtLatency" Text="SCAN -- ms" FontFamily="Cascadia Mono, Consolas"
                                   FontSize="10.5" Foreground="#7D8899" VerticalAlignment="Center"/>
                        <TextBlock Text="  |  " FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#262D3B" VerticalAlignment="Center"/>
                        <TextBlock x:Name="TxtClock" Text="--:--:--" FontFamily="Cascadia Mono, Consolas"
                                   FontSize="10.5" Foreground="#7D8899" VerticalAlignment="Center"/>
                        <Button x:Name="BtnToggleLog" Style="{StaticResource GhostBtn}" Height="24" Padding="10,0"
                                FontSize="10" Margin="14,0,0,0" ToolTip="Toggle execution log drawer (Ctrl+L)">
                            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                <Border x:Name="DotLogUnread" Width="6" Height="6" Background="#E2A434" CornerRadius="1"
                                        Margin="0,0,6,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                                <TextBlock x:Name="TxtToggleLogLabel" Text="ACTIVITY LOG  +" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                    </StackPanel>
                </Grid>
            </Border>
        </Grid>

        <!-- OVERLAY: On-Demand Safety & Privacy Modal Sheet (Never Shoves Workspace Layout) -->
        <Grid x:Name="BannerTrust" Panel.ZIndex="50" Visibility="Collapsed">
            <Border x:Name="BackdropTrust" Background="#CC0A0B0E"/>
            <Border MaxWidth="620" Margin="28" HorizontalAlignment="Center" VerticalAlignment="Center"
                    Background="#131720" BorderBrush="#354054" BorderThickness="1" CornerRadius="2">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="2"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="#84C5A8"/>
                    <Grid Grid.Row="1" Background="{StaticResource SagePanelWashBrush}">
                        <StackPanel Margin="28,22,28,24">
                            <Grid Margin="0,0,0,6">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="SAFETY &amp; PRIVACY  /  READ-ONLY ON LAUNCH"
                                           FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="Bold"
                                           Foreground="#84C5A8" VerticalAlignment="Center"/>
                                <Button x:Name="BtnCloseTrustModal" Grid.Column="1" Style="{StaticResource GhostBtn}"
                                        Height="26" Padding="10,0" FontSize="10" Margin="0" Content="CLOSE"/>
                            </Grid>

                            <TextBlock Text="Safe Around Steam Inventories &amp; FACEIT AC"
                                       FontSize="16" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,0,0,14"/>

                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#AEB7C6" LineHeight="19" Margin="0,0,0,8"
                                       Text="- Zero network uploads or Steam access: 1. EXPORT INTAKE saves locally to your Desktop and strips Windows usernames, PC names, Steam IDs, MACs, and USB serials. Inspect the JSON in Notepad before sharing."/>
                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#AEB7C6" LineHeight="19" Margin="0,0,0,8"
                                       Text="- VAC &amp; FACEIT AC safe (Ring-3 only): Uses standard Windows APIs with zero kernel .sys drivers, zero memory access or hooks on cs2.exe or FACEIT AC, and keeps Secure Boot, TPM 2.0, and HVCI intact."/>
                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#9AA4B5" LineHeight="19"
                                       Text="- Plain-text &amp; reversible: Preview changes with PREVIEW (-WHATIF), undo changes with ROLLBACK, and close HARDSLATE completely before launching CS2."/>

                            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,20,0,0">
                                <Button x:Name="BtnInspectScript" Style="{StaticResource TacticalBtn}"
                                        Height="34" Padding="14,0" Margin="0,0,10,0" Content="INSPECT SCRIPT IN NOTEPAD"/>
                                <Button x:Name="BtnDismissTrust" Style="{StaticResource PrimaryAmberBtn}"
                                        Height="34" Padding="16,0" Margin="0" Content="GOT IT - DON'T SHOW AGAIN"/>
                            </StackPanel>
                        </StackPanel>
                    </Grid>
                </Grid>
            </Border>
        </Grid>

        <!-- OVERLAY: Pre-Apply Diff Preview Modal (Always Shown Before 3. APPLY BASELINE) -->
        <Grid x:Name="ModalPreApplyPreview" Panel.ZIndex="60" Visibility="Collapsed">
            <Border x:Name="BackdropPreApply" Background="#CC0A0B0E"/>
            <Border MaxWidth="780" MaxHeight="560" Margin="28" HorizontalAlignment="Center" VerticalAlignment="Center"
                    Background="#131720" BorderBrush="#61E2A434" BorderThickness="1" CornerRadius="2">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="2"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="#E2A434"/>
                    <Grid Grid.Row="1" Background="{StaticResource AmberPanelWashBrush}" Margin="24,16,24,12">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel Grid.Column="0">
                            <TextBlock x:Name="TxtPreApplyHeader" Text="PRE-APPLY DIFF PREVIEW  /  0 PENDING CHANGES"
                                       FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="Bold" Foreground="#F3BA52"/>
                            <TextBlock Text="Review every OS, audio, and CS2 change before committing"
                                       FontSize="15" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,4,0,0"/>
                        </StackPanel>
                        <Border x:Name="BadgePreApplyCs2" Grid.Column="1" Background="{StaticResource PassBg}" BorderBrush="{StaticResource PassBorder}"
                                BorderThickness="1" CornerRadius="2" Padding="10,4" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtPreApplyCs2State" Text="CS2 AUTOEXEC: UNTOUCHED"
                                       FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="Bold" Foreground="#84C5A8"/>
                        </Border>
                    </Grid>

                    <Border Grid.Row="2" Background="#06070A" BorderBrush="#262D3B" BorderThickness="0,1,0,1" Padding="24,12">
                        <TextBox x:Name="TxtPreApplyDiff" Background="#06070A" Foreground="#EDEFF4" BorderThickness="0"
                                 FontFamily="Cascadia Mono, Consolas" FontSize="11" IsReadOnly="True"
                                 TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" MinHeight="220" MaxHeight="340"/>
                    </Border>

                    <Grid Grid.Row="3" Margin="24,14">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock Grid.Column="0" Text="A SHA-256 verified snapshot (plus immutable golden original) is saved before any change runs."
                                   FontSize="11" Foreground="#9AA4B5" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,16,0"/>
                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                            <Button x:Name="BtnCancelPreApply" Style="{StaticResource GhostBtn}" Height="32" Padding="14,0" Margin="0,0,8,0" Content="CANCEL"/>
                            <Button x:Name="BtnConfirmPreApply" Style="{StaticResource PrimaryAmberBtn}" Height="32" Padding="16,0" Margin="0" Content="CONFIRM &amp; APPLY"/>
                        </StackPanel>
                    </Grid>
                </Grid>
            </Border>
        </Grid>

        <!-- OVERLAY: Human-Readable Change Receipt & Rollback Status Modal -->
        <Grid x:Name="ModalReceipt" Panel.ZIndex="55" Visibility="Collapsed">
            <Border x:Name="BackdropReceipt" Background="#CC0A0B0E"/>
            <Border MaxWidth="820" MaxHeight="580" Margin="28" HorizontalAlignment="Center" VerticalAlignment="Center"
                    Background="#131720" BorderBrush="#354054" BorderThickness="1" CornerRadius="2">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="2"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="#84C5A8"/>
                    <StackPanel Grid.Row="1" Margin="24,16,24,12">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Grid.Column="0" Text="CHANGE RECEIPT  &amp;  ROLLBACK SNAPSHOT STATUS"
                                       FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="Bold" Foreground="#84C5A8" VerticalAlignment="Center"/>
                            <Button x:Name="BtnCloseReceiptModal" Grid.Column="1" Style="{StaticResource GhostBtn}"
                                    Height="26" Padding="10,0" FontSize="10" Margin="0" Content="CLOSE"/>
                        </Grid>
                        <Grid Margin="0,10,0,0">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="12"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <Border Grid.Column="0" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="12,8">
                                <StackPanel>
                                    <TextBlock Text="IMMUTABLE GOLDEN ORIGINAL" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899"/>
                                    <TextBlock x:Name="TxtReceiptGolden" Text="Not captured yet" FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                </StackPanel>
                            </Border>
                            <Border Grid.Column="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="12,8">
                                <StackPanel>
                                    <TextBlock Text="LATEST PRE-MUTATION SNAPSHOT" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899"/>
                                    <TextBlock x:Name="TxtReceiptLatest" Text="Not captured yet" FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                </StackPanel>
                            </Border>
                        </Grid>
                    </StackPanel>

                    <Border Grid.Row="2" Background="#06070A" BorderBrush="#262D3B" BorderThickness="0,1,0,1" Padding="24,12">
                        <TextBox x:Name="TxtReceiptBody" Background="#06070A" Foreground="#AEB7C6" BorderThickness="0"
                                 FontFamily="Cascadia Mono, Consolas" FontSize="11" IsReadOnly="True"
                                 TextWrapping="NoWrap" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Auto"
                                 MinHeight="230" MaxHeight="340"/>
                    </Border>

                    <Grid Grid.Row="3" Margin="24,14">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <Button x:Name="BtnOpenReceiptNotepad" Grid.Column="0" Style="{StaticResource TacticalBtn}" Height="32" Padding="12,0" Margin="0" Content="OPEN RECEIPT IN NOTEPAD"/>
                        <StackPanel Grid.Column="2" Orientation="Horizontal">
                            <Button x:Name="BtnRollbackLatest" Style="{StaticResource GhostBtn}" Height="32" Padding="12,0" Margin="0,0,8,0" Content="ROLLBACK LATEST"/>
                            <Button x:Name="BtnRollbackGolden" Style="{StaticResource DangerGhostBtn}" Height="32" Padding="12,0" Margin="0" Content="ROLLBACK ORIGINAL"/>
                        </StackPanel>
                    </Grid>
                </Grid>
            </Border>
        </Grid>
    </Grid>
</Window>
'@
}

function Start-HardslateLiteWpfDeck {
    param(
        [string]$InitialProfilePath = "",
        [string]$CachedRunnerPath = "",
        [bool]$ValidateUiOnly = $false
    )

    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName WindowsBase
    Initialize-HardslateLiteNative

    [xml]$xamlXml = Get-HardslateMatchDeckXaml
    $reader = New-Object System.Xml.XmlNodeReader($xamlXml)
    $win = [Windows.Markup.XamlReader]::Load($reader)
    $win.Icon = New-HardslateWindowIcon

    $win.Add_SourceInitialized({
        try {
            $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($win)).Handle
            [HardslateLiteNative.DwmWindowInterop]::ApplyDarkObsidianFrame($hwnd)
        } catch {}
    })

    $ctrlNames = @(
        'ArmedTopRail', 'TxtBrandTitle', 'BadgeProfile', 'TxtProfileTag', 'BtnResetProfile',
        'BtnNavOverview', 'BtnNavDiagnostics', 'BadgeNavDiag', 'TxtNavDiagBadge', 'BtnNavTuning',
        'BtnWorkSwitch', 'BtnMatchSwitch', 'BtnAdmin', 'BtnPrivacyToggle',
        'BannerConfirm', 'TxtConfirmPrompt', 'BtnConfirmYes', 'BtnConfirmNo',
        'ViewOverview', 'ViewDiagnostics', 'ViewTuning',
        'StripTrustFirstRun', 'BtnTrustDetails', 'BtnStripInspectScript', 'BtnStripDismissTrust',
        'HeroTopRail', 'HeroWashOverlay', 'BtnOverviewRescan', 'TxtHeroVerdict', 'TxtHeroSummary',
        'PassBarCol', 'WarnBarCol', 'FailBarCol', 'TxtPass', 'BtnHeroWarn', 'TxtWarn', 'BtnHeroFail', 'TxtFail', 'TxtTotalChecks',
        'BayCpuBox', 'TxtBayCpu', 'TxtBayCpuMeta', 'BayGpuBox', 'TxtBayGpu', 'TxtBayGpuMeta',
        'BayDispBox', 'TxtBayDisp', 'TxtBayDispMeta', 'BayAudioBox', 'TxtBayAudio', 'TxtBayAudioMeta',
        'MatchCardTopRail', 'MatchCardWash', 'BadgeMatchPosture', 'TxtMatchPosture', 'TxtMatchTitle', 'TxtMatchDesc',
        'ChkFenceVoip', 'ChkCloseBrowsers', 'BtnMatchCardToggle', 'BtnShortcut',
        'BadgeAttention', 'TxtAttentionCount', 'BtnViewAllChecks', 'EmptyAttentionState', 'ScrollTopIssues', 'PanelTopIssues',
        'TxtPollPrompt', 'BtnJumpPollBench', 'BtnViewDriftOnly',
        'TxtWorkflowMode', 'TxtStep01', 'TxtStep02', 'TxtStep03', 'BtnExportIntake', 'BtnLoadProfile', 'BtnEnforce', 'ChkManageCs2Autoexec', 'BtnDryRun', 'BtnChangeReceipt', 'BtnRollback',
        'TxtFilterCount', 'TxtFilter', 'TxtFilterHint', 'ChkIssuesOnly', 'BtnRefresh', 'LvChecks', 'ColDetail',
        'BorderInspector', 'InspectorAccentRail', 'BadgeInspectorStatus', 'TxtInspectorStatus', 'TxtInspectorDomain',
        'TxtInspectorCheck', 'TxtInspectorDetail', 'TxtInspectorFixHint', 'BtnCopyCheck',
        'BtnHz1000', 'BtnHz2000', 'BtnHz4000', 'BtnHz8000',
        'BtnDpi400', 'BtnDpi800', 'BtnDpi1600', 'BtnDpi3200', 'BtnRunBench',
        'TxtBenchHz', 'TxtBenchCadence', 'TxtBenchIps', 'TxtBenchJitter', 'BenchVerdictRail', 'TxtBenchHeadline',
        'TxtCs2Source', 'BadgeLiveEdpi', 'TxtLiveEdpi', 'TxtCsSens', 'TxtCsSize', 'TxtCsGap', 'TxtCsThick', 'TxtCsColor',
        'ChkCsDot', 'ChkCsOutline', 'BtnSaveCs2Prefs',
        'DrawerActivityLog', 'BtnCopyLog', 'BtnClearLog', 'BtnHideLog', 'TxtConsole',
        'DotLogStatus', 'TxtStatusLatest', 'TxtLatency', 'TxtClock', 'BtnToggleLog', 'DotLogUnread', 'TxtToggleLogLabel',
        'BannerTrust', 'BackdropTrust', 'BtnCloseTrustModal', 'BtnInspectScript', 'BtnDismissTrust',
        'ModalPreApplyPreview', 'BackdropPreApply', 'TxtPreApplyHeader', 'BadgePreApplyCs2', 'TxtPreApplyCs2State',
        'TxtPreApplyDiff', 'BtnCancelPreApply', 'BtnConfirmPreApply',
        'ModalReceipt', 'BackdropReceipt', 'BtnCloseReceiptModal', 'TxtReceiptGolden', 'TxtReceiptLatest',
        'TxtReceiptBody', 'BtnOpenReceiptNotepad', 'BtnRollbackLatest', 'BtnRollbackGolden'
    )
    $ui = @{}
    foreach ($n in $ctrlNames) {
        $found = $win.FindName($n)
        if ($null -eq $found) { throw ("Missing required XAML control: {0}" -f $n) }
        $ui[$n] = $found
    }

    $rows = New-Object 'System.Collections.ObjectModel.ObservableCollection[HardslateLiteNative.AuditRowItem]'
    $ui['LvChecks'].ItemsSource = $rows
    $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)

    $state = @{
        ActiveProfile   = Get-ActiveOrAutoHardslateProfile -ExplicitProfilePath $InitialProfilePath
        RunnerPath      = $CachedRunnerPath
        ActiveTab       = 'Overview'
        SelectedHz      = 2000
        SelectedDpi     = 1600
        ActiveDisplayHz = 240.0
        PendingConfirm  = $null
        PendingCancel   = $null
        LastChecks      = @()
        MatchModeActive = $false
        IsBusy          = $false
    }

    $resizeDetailColumn = {
        try {
            $avail = $ui['LvChecks'].ActualWidth - 486
            if ($avail -gt 320) {
                $ui['ColDetail'].Width = [Math]::Floor($avail)
            }
        } catch {}
    }

    $setActiveTab = {
        param([string]$TabName)
        $state.ActiveTab = $TabName
        $ui['ViewOverview'].Visibility    = if ($TabName -eq 'Overview')    { 'Visible' } else { 'Collapsed' }
        $ui['ViewDiagnostics'].Visibility = if ($TabName -eq 'Diagnostics') { 'Visible' } else { 'Collapsed' }
        $ui['ViewTuning'].Visibility      = if ($TabName -eq 'Tuning')      { 'Visible' } else { 'Collapsed' }

        $tabMap = @(
            @{ Name = 'Overview';    Btn = $ui['BtnNavOverview'] },
            @{ Name = 'Diagnostics'; Btn = $ui['BtnNavDiagnostics'] },
            @{ Name = 'Tuning';      Btn = $ui['BtnNavTuning'] }
        )
        foreach ($entry in $tabMap) {
            $b = $entry.Btn
            if ($entry.Name -eq $TabName) {
                $b.Foreground  = $win.Resources['AccentAmberBright']
                $b.BorderBrush = $win.Resources['AccentAmber']
                $b.Background  = $win.Resources['BgCard']
            } else {
                $b.ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
            }
        }

        if ($TabName -eq 'Diagnostics') {
            try {
                $null = $win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Loaded, [action]{
                    & $resizeDetailColumn
                })
            } catch {}
        }
    }

    $setLogDrawerOpen = {
        param([bool]$Open)
        if ($Open) {
            $ui['DrawerActivityLog'].Visibility = 'Visible'
            $ui['TxtToggleLogLabel'].Text       = 'ACTIVITY LOG  -'
            $ui['DotLogUnread'].Visibility      = 'Collapsed'
            $ui['BtnToggleLog'].Background      = $win.Resources['BgCardRaised']
            $ui['BtnToggleLog'].BorderBrush     = $win.Resources['BorderStrong']
            $ui['BtnToggleLog'].Foreground      = $win.Resources['TextPrimary']
            try { $ui['TxtConsole'].ScrollToEnd() } catch {}
        } else {
            $ui['DrawerActivityLog'].Visibility = 'Collapsed'
            $ui['TxtToggleLogLabel'].Text       = 'ACTIVITY LOG  +'
            $ui['BtnToggleLog'].ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
            $ui['BtnToggleLog'].ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
            $ui['BtnToggleLog'].ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
        }
    }

    $resolveActiveDisplayHz = {
        $hz = 0.0
        try {
            $disps = @([HardslateLiteNative.DisplayInterop]::GetDisplays($true))
            $dispCfg = Get-SafeProp $state.ActiveProfile 'display'
            $monMatch = [string](Get-SafeProp $dispCfg 'primaryMonitorMatch' '')
            if (-not [string]::IsNullOrWhiteSpace($monMatch)) {
                $m = $disps | Where-Object { $_.IsActive -and $_.FriendlyName -match [regex]::Escape($monMatch) } | Select-Object -First 1
                if ($null -ne $m -and [double]$m.ActiveRefreshHz -gt 0.0) {
                    $hz = [double]$m.ActiveRefreshHz
                }
            }
            if ($hz -le 0.0) {
                foreach ($d in $disps) {
                    if ($d.IsActive -and [double]$d.ActiveRefreshHz -gt $hz) {
                        $hz = [double]$d.ActiveRefreshHz
                    }
                }
            }
        } catch {}
        if ($hz -le 0.0) {
            $dispCfg2 = Get-SafeProp $state.ActiveProfile 'display'
            $profHz = [double](Get-SafeProp $dispCfg2 'matchRefreshHz' 0)
            if ($profHz -gt 0.0) { $hz = $profHz } else { $hz = 240.0 }
        }
        return $hz
    }

    $cleanBenchHeadline = {
        param([string]$Text)
        if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
        return ($Text -replace '^\s*/\s*', '').Trim()
    }

    $updateLiveEdpi = {
        $rawSens = ([string]$ui['TxtCsSens'].Text).Trim()
        $sensVal = 0.0
        if ([double]::TryParse($rawSens, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$sensVal) -and $sensVal -gt 0.0) {
            $edpi = [int][Math]::Round($sensVal * [double]$state.SelectedDpi)
            $inv = [System.Globalization.CultureInfo]::InvariantCulture
            $ui['TxtLiveEdpi'].Text = [string]::Format($inv, "eDPI {0}  ({1} DPI x {2:0.##})", $edpi, [int]$state.SelectedDpi, $sensVal)
            if ($edpi -gt 1600 -or $edpi -lt 400) {
                $ui['BadgeLiveEdpi'].Background  = $win.Resources['WarnBg']
                $ui['BadgeLiveEdpi'].BorderBrush = $win.Resources['WarnBorder']
                $ui['TxtLiveEdpi'].Foreground    = $win.Resources['WarnText']
            } elseif ($edpi -ge 600 -and $edpi -le 1200) {
                $ui['BadgeLiveEdpi'].Background  = $win.Resources['PassBg']
                $ui['BadgeLiveEdpi'].BorderBrush = $win.Resources['PassBorder']
                $ui['TxtLiveEdpi'].Foreground    = $win.Resources['PassText']
            } else {
                $ui['BadgeLiveEdpi'].Background  = $win.Resources['BgWell']
                $ui['BadgeLiveEdpi'].BorderBrush = $win.Resources['BorderHairline']
                $ui['TxtLiveEdpi'].Foreground    = $win.Resources['TextSecondary']
            }
        } else {
            $ui['TxtLiveEdpi'].Text          = ("eDPI --  ({0} DPI)" -f [int]$state.SelectedDpi)
            $ui['BadgeLiveEdpi'].Background  = $win.Resources['BgWell']
            $ui['BadgeLiveEdpi'].BorderBrush = $win.Resources['BorderHairline']
            $ui['TxtLiveEdpi'].Foreground    = $win.Resources['TextMuted']
        }
    }

    $updateBenchCalculatorHeadline = {
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) { return }
        $calc = Format-HardslatePollBenchCalc -PollHz ([int]$state.SelectedHz) -Dpi ([int]$state.SelectedDpi) -DisplayHz ([double]$state.ActiveDisplayHz)
        $ui['TxtBenchHeadline'].Text = (& $cleanBenchHeadline $calc.Headline)
        if ($calc.Tone -eq 'WARN') {
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['FailText']
            $ui['BenchVerdictRail'].Background = $win.Resources['FailText']
        } elseif ($calc.Tone -eq 'CAUTION') {
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
            $ui['BenchVerdictRail'].Background = $win.Resources['AccentAmber']
        } else {
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['TextSecondary']
            $ui['BenchVerdictRail'].Background = $win.Resources['PassText']
        }
    }

    $hzButtons  = @($ui['BtnHz1000'], $ui['BtnHz2000'], $ui['BtnHz4000'], $ui['BtnHz8000'])
    $dpiButtons = @($ui['BtnDpi400'], $ui['BtnDpi800'], $ui['BtnDpi1600'], $ui['BtnDpi3200'])

    $updateSegmentVisuals = {
        foreach ($b in $hzButtons) {
            if ([int]$b.Tag -eq [int]$state.SelectedHz) {
                $b.Background      = $win.Resources['AmberWashStrong']
                $b.Foreground      = $win.Resources['AccentAmberBright']
                $b.BorderBrush     = $win.Resources['AccentAmber']
                $b.BorderThickness = (New-Object System.Windows.Thickness(1, 1, 1, 2))
            } else {
                $b.ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
                $b.ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BorderThicknessProperty)
            }
        }
        foreach ($b in $dpiButtons) {
            if ([int]$b.Tag -eq [int]$state.SelectedDpi) {
                $b.Background      = $win.Resources['AmberWashStrong']
                $b.Foreground      = $win.Resources['AccentAmberBright']
                $b.BorderBrush     = $win.Resources['AccentAmber']
                $b.BorderThickness = (New-Object System.Windows.Thickness(1, 1, 1, 2))
            } else {
                $b.ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
                $b.ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BorderThicknessProperty)
            }
        }
        & $updateBenchCalculatorHeadline
        & $updateLiveEdpi
    }

    $updatePollPromptFooter = {
        $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
        if ($null -ne $rep -and [bool]$rep.Success) {
            $ui['TxtPollPrompt'].Text       = ("Poll Bench: {0} Hz @ {1} DPI (+/-{2} us)" -f $rep.SaturatedHz, [int]$state.SelectedDpi, $rep.JitterStdDevUs)
            $ui['TxtPollPrompt'].Foreground = $win.Resources['PassText']
            $ui['BtnJumpPollBench'].Content = "Re-run ->"
        } else {
            $ui['TxtPollPrompt'].Text       = "Mouse Poll Bench not run yet"
            $ui['TxtPollPrompt'].Foreground = $win.Resources['TextMuted']
            $ui['BtnJumpPollBench'].Content = "Open Tuning ->"
        }
    }

    $state.ActiveDisplayHz = & $resolveActiveDisplayHz
    $usbInit = Get-SafeProp $state.ActiveProfile 'usb'
    if ($null -ne $usbInit) {
        $state.SelectedHz  = [int](Get-SafeProp $usbInit 'mousePollingTargetHz' 2000)
        $state.SelectedDpi = [int](Get-SafeProp $usbInit 'mouseDpi' 1600)
    }
    & $updateSegmentVisuals
    & $updatePollPromptFooter

    $appendConsole = {
        param([string]$ts, [string]$lvl, [string]$msg)
        $safe = Format-HardslateSafeText -Text $msg
        $line = "{0} [{1,-6}] {2}`r`n" -f $ts, $lvl, $safe
        $ui['TxtConsole'].AppendText($line)
        $ui['TxtConsole'].ScrollToEnd()

        $oneLine = ($safe -replace '[\r\n]+', ' ').Trim()
        $ui['TxtStatusLatest'].Text = $oneLine
        switch ($lvl) {
            'OK'    { $ui['DotLogStatus'].Background = $win.Resources['PassText'] }
            'WARN'  { $ui['DotLogStatus'].Background = $win.Resources['WarnText'] }
            'ERROR' { $ui['DotLogStatus'].Background = $win.Resources['FailText'] }
            default { $ui['DotLogStatus'].Background = $win.Resources['TextMuted'] }
        }

        if ($lvl -eq 'ERROR') {
            & $setLogDrawerOpen $true
        } elseif ($lvl -eq 'WARN' -and $ui['DrawerActivityLog'].Visibility -ne 'Visible') {
            $ui['DotLogUnread'].Background = $win.Resources['WarnText']
            $ui['DotLogUnread'].Visibility = 'Visible'
        }
    }

    $showConfirmBanner = {
        param(
            [string]$PromptText,
            [string]$ActionLabel,
            [scriptblock]$OnConfirm,
            [string]$CancelLabel = "CANCEL",
            [scriptblock]$OnCancel = $null
        )
        $ui['TxtConfirmPrompt'].Text = $PromptText
        $ui['BtnConfirmYes'].Content = $ActionLabel
        $ui['BtnConfirmNo'].Content  = $CancelLabel
        $state.PendingConfirm = $OnConfirm
        $state.PendingCancel  = $OnCancel
        $ui['BtnConfirmNo'].Visibility = if ($null -eq $OnConfirm -and $null -eq $OnCancel) { 'Collapsed' } else { 'Visible' }
        $ui['BannerConfirm'].Visibility = 'Visible'
    }

    $hideConfirmBanner = {
        $state.PendingConfirm = $null
        $state.PendingCancel  = $null
        $ui['BtnConfirmNo'].Content = "CANCEL"
        $ui['BannerConfirm'].Visibility = 'Collapsed'
        $ui['BtnConfirmNo'].Visibility = 'Visible'
    }

    $invokeBusyAction = {
        param([scriptblock]$Work)
        if ($state.IsBusy) { return }
        $state.IsBusy = $true
        [System.Windows.Input.Mouse]::OverrideCursor = [System.Windows.Input.Cursors]::Wait
        try {
            $win.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{})
            & $Work
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        } finally {
            [System.Windows.Input.Mouse]::OverrideCursor = $null
            $state.IsBusy = $false
            try {
                $win.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{})
            } catch {}
        }
    }

    $guardCs2NotRunning = {
        if (Test-HardslateCs2Running) {
            $cs2Msg = "Close Counter-Strike 2 completely before applying baseline, rollback, or Match Mode changes."
            Write-HardslateLiteLog -Level ERROR -Message $cs2Msg -Sink $appendConsole
            & $showConfirmBanner $cs2Msg "DISMISS" $null
            return $false
        }
        return $true
    }

    $triggerAdminRelaunch = {
        if (Test-HardslateLiteAdmin) { return }
        if ([string]::IsNullOrWhiteSpace($state.RunnerPath) -or -not [System.IO.File]::Exists($state.RunnerPath)) {
            Write-HardslateLiteLog -Level ERROR -Message "Runner cache path unavailable for UAC relaunch." -Sink $appendConsole
            return
        }
        try {
            $psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
            $profArg = ""
            $loadedPath = [string](Get-SafeProp $state.ActiveProfile '_loadedPath' '')
            if (-not [string]::IsNullOrWhiteSpace($loadedPath)) {
                $profArg = " -ProfilePath `"$loadedPath`""
            }
            Start-Process -FilePath $psExe -Verb RunAs -WindowStyle Hidden -ArgumentList ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"{1}" -f $state.RunnerPath, $profArg)
            $win.Close()
        } catch {
            Write-HardslateLiteLog -Level WARN -Message ("UAC elevation cancelled: {0}" -f $_.Exception.Message) -Sink $appendConsole
        }
    }

    $updateInspector = {
        $sel = $ui['LvChecks'].SelectedItem
        if ($null -eq $sel) {
            $ui['InspectorAccentRail'].Background   = $win.Resources['BorderStrong']
            $ui['BadgeInspectorStatus'].Background  = $win.Resources['InfoBg']
            $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['InfoBorder']
            $ui['TxtInspectorStatus'].Foreground    = $win.Resources['InfoText']
            $ui['TxtInspectorStatus'].Text          = "INFO"
            if ($rows.Count -gt 0) {
                $ui['TxtInspectorDomain'].Text  = "FILTER"
                $ui['TxtInspectorCheck'].Text   = "No matching check rows"
                $ui['TxtInspectorDetail'].Text  = "Clear the search filter or uncheck Drift Only to inspect all hardware and OS checks."
                $ui['TxtInspectorFixHint'].Text = "No remediation required."
            } else {
                $ui['TxtInspectorDomain'].Text  = "IDLE"
                $ui['TxtInspectorCheck'].Text   = "Select a check row"
                $ui['TxtInspectorDetail'].Text  = "--"
                $ui['TxtInspectorFixHint'].Text = "--"
            }
            $ui['TxtInspectorFixHint'].Foreground = $win.Resources['TextSecondary']
            $ui['BtnCopyCheck'].IsEnabled = $false
            return
        }

        $ui['BtnCopyCheck'].IsEnabled = $true

        $rowIdx = $rows.IndexOf($sel)
        $rawCheck = if ($rowIdx -ge 0 -and $rowIdx -lt $state.LastChecks.Count) { $state.LastChecks[$rowIdx] } else { $sel }

        $st  = ([string]$sel.Status).Trim().ToUpperInvariant()
        $dom = [string]$sel.Domain
        $chk = [string]$sel.Check
        $det = [string]$sel.Detail

        $rowHint = [string]$sel.FixHint
        if ([string]::IsNullOrWhiteSpace($rowHint) -and $null -ne $rawCheck) {
            $rowHint = [string](Get-SafeProp $rawCheck 'FixHint' '')
        }
        $resolvedHint = Get-HardslateCheckFixHint -CheckRow $rawCheck -Status $st -Domain $dom -Check $chk -Detail $det -FixHint $rowHint

        $ui['TxtInspectorStatus'].Text  = $st
        $ui['TxtInspectorDomain'].Text  = $dom
        $ui['TxtInspectorCheck'].Text   = $chk
        $ui['TxtInspectorDetail'].Text  = $det
        $ui['TxtInspectorFixHint'].Text = $resolvedHint

        switch ($st) {
            'PASS' {
                $ui['InspectorAccentRail'].Background   = $win.Resources['PassText']
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['PassBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['PassBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['PassText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['PassText']
            }
            'WARN' {
                $ui['InspectorAccentRail'].Background   = $win.Resources['AccentAmber']
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['WarnBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['WarnBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['WarnText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['AccentAmberBright']
            }
            'FAIL' {
                $ui['InspectorAccentRail'].Background   = $win.Resources['FailText']
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['FailBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['FailBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['FailText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['FailText']
            }
            default {
                $ui['InspectorAccentRail'].Background   = $win.Resources['BorderStrong']
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['InfoBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['InfoBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['InfoText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['TextSecondary']
            }
        }
    }

    $selectPreferredRow = {
        $visibleItems = @($view)
        if ($visibleItems.Count -eq 0) {
            $ui['LvChecks'].SelectedItem = $null
            & $updateInspector
            return
        }
        $target = $visibleItems | Where-Object { $_.Status -eq 'FAIL' } | Select-Object -First 1
        if ($null -eq $target) {
            $target = $visibleItems | Where-Object { $_.Status -eq 'WARN' } | Select-Object -First 1
        }
        if ($null -eq $target) {
            $target = $visibleItems[0]
        }
        $ui['LvChecks'].SelectedItem = $target
        try { $ui['LvChecks'].ScrollIntoView($target) } catch {}
        & $updateInspector
    }

    $ui['LvChecks'].Add_SelectionChanged({ & $updateInspector })

    $refreshFilter = {
        param([bool]$AutoSelect = $false)
        $rawQ = [string]$ui['TxtFilter'].Text
        $ui['TxtFilterHint'].Visibility = if ([string]::IsNullOrEmpty($rawQ)) { 'Visible' } else { 'Collapsed' }
        $q = $rawQ.Trim()
        $driftOnly = ([bool]$ui['ChkIssuesOnly'].IsChecked)
        $view.Filter = {
            param($item)
            if ($driftOnly -and $item.Status -in @('PASS', 'INFO')) { return $false }
            if ([string]::IsNullOrWhiteSpace($q)) { return $true }
            return ($item.Domain.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or
                    $item.Check.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or
                    $item.Detail.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
        }
        $visNow = @($view)
        $ui['TxtFilterCount'].Text = ("{0} of {1}" -f $visNow.Count, $rows.Count)
        if ($AutoSelect) {
            & $selectPreferredRow
        } else {
            $curSel = $ui['LvChecks'].SelectedItem
            if ($null -ne $curSel -and ($visNow -contains $curSel)) {
                & $updateInspector
            } else {
                & $selectPreferredRow
            }
        }
    }

    $jumpToDiagnostics = {
        param(
            [bool]$DriftOnly = $false,
            [object]$TargetRow = $null
        )
        & $setActiveTab 'Diagnostics'
        $ui['TxtFilter'].Text = ""
        $ui['ChkIssuesOnly'].IsChecked = $DriftOnly
        & $refreshFilter ($null -eq $TargetRow)
        if ($null -ne $TargetRow) {
            $ui['LvChecks'].SelectedItem = $TargetRow
            & $updateInspector
            try {
                $selCapture = $TargetRow
                $null = $win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Loaded, [action]{
                    try { $ui['LvChecks'].ScrollIntoView($selCapture) } catch {}
                }.GetNewClosure())
            } catch {}
        }
    }

    $populateOverviewNeedsAttention = {
        param($Snap)
        $panel = $ui['PanelTopIssues']
        $panel.Children.Clear()

        $failRows = @($rows | Where-Object { $_.Status -eq 'FAIL' })
        $warnRows = @($rows | Where-Object { $_.Status -eq 'WARN' })
        $issueRows = @($failRows + $warnRows)
        $issueCount = $issueRows.Count

        $ui['BtnViewAllChecks'].Content = ("Inspect all {0} checks ->" -f $Snap.Checks.Count)

        if ($issueCount -eq 0) {
            $ui['BadgeAttention'].Background  = $win.Resources['PassBg']
            $ui['BadgeAttention'].BorderBrush = $win.Resources['PassBorder']
            $ui['TxtAttentionCount'].Foreground = $win.Resources['PassText']
            $ui['TxtAttentionCount'].Text       = "ALL CLEAR"
            $ui['EmptyAttentionState'].Visibility = 'Visible'
            $ui['ScrollTopIssues'].Visibility     = 'Collapsed'
            $ui['BtnViewDriftOnly'].Visibility    = 'Collapsed'
            return
        }

        if ($Snap.FailCount -gt 0) {
            $ui['BadgeAttention'].Background    = $win.Resources['FailBg']
            $ui['BadgeAttention'].BorderBrush   = $win.Resources['FailBorder']
            $ui['TxtAttentionCount'].Foreground = $win.Resources['FailText']
            $ui['TxtAttentionCount'].Text       = if ($Snap.WarnCount -gt 0) { ("{0} FAIL / {1} WARN" -f $Snap.FailCount, $Snap.WarnCount) } else { ("{0} FAIL" -f $Snap.FailCount) }
        } else {
            $ui['BadgeAttention'].Background    = $win.Resources['WarnBg']
            $ui['BadgeAttention'].BorderBrush   = $win.Resources['WarnBorder']
            $ui['TxtAttentionCount'].Foreground = $win.Resources['WarnText']
            $ui['TxtAttentionCount'].Text       = ("{0} DRIFT" -f $Snap.WarnCount)
        }

        $ui['EmptyAttentionState'].Visibility = 'Collapsed'
        $ui['ScrollTopIssues'].Visibility     = 'Visible'
        $ui['BtnViewDriftOnly'].Visibility    = 'Visible'

        $maxShown = [Math]::Min(4, $issueCount)
        for ($idx = 0; $idx -lt $maxShown; $idx++) {
            $rowItem = $issueRows[$idx]
            $isFail = ($rowItem.Status -eq 'FAIL')

            $btn = New-Object System.Windows.Controls.Button
            $btn.Style = $win.Resources['IssueRowBtn']

            $grid = New-Object System.Windows.Controls.Grid
            $c0 = New-Object System.Windows.Controls.ColumnDefinition
            $c0.Width = New-Object System.Windows.GridLength(62, [System.Windows.GridUnitType]::Pixel)
            $c1 = New-Object System.Windows.Controls.ColumnDefinition
            $c1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
            $c2 = New-Object System.Windows.Controls.ColumnDefinition
            $c2.Width = [System.Windows.GridLength]::Auto
            $grid.ColumnDefinitions.Add($c0)
            $grid.ColumnDefinitions.Add($c1)
            $grid.ColumnDefinitions.Add($c2)

            $badge = New-Object System.Windows.Controls.Border
            $badge.CornerRadius = New-Object System.Windows.CornerRadius(2)
            $badge.BorderThickness = New-Object System.Windows.Thickness(1)
            $badge.Padding = New-Object System.Windows.Thickness(7, 2, 7, 2)
            $badge.MinWidth = 48
            $badge.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
            $badge.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
            $badge.Background  = if ($isFail) { $win.Resources['FailBg'] } else { $win.Resources['WarnBg'] }
            $badge.BorderBrush = if ($isFail) { $win.Resources['FailBorder'] } else { $win.Resources['WarnBorder'] }

            $badgeTxt = New-Object System.Windows.Controls.TextBlock
            $badgeTxt.Text = $rowItem.Status
            $badgeTxt.FontFamily = New-Object System.Windows.Media.FontFamily("Cascadia Mono, Consolas")
            $badgeTxt.FontSize = 9.5
            $badgeTxt.FontWeight = [System.Windows.FontWeights]::Bold
            $badgeTxt.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
            $badgeTxt.Foreground = if ($isFail) { $win.Resources['FailText'] } else { $win.Resources['WarnText'] }
            $badge.Child = $badgeTxt
            [System.Windows.Controls.Grid]::SetColumn($badge, 0)
            $null = $grid.Children.Add($badge)

            $textStack = New-Object System.Windows.Controls.StackPanel
            $textStack.VerticalAlignment = [System.Windows.VerticalAlignment]::Center

            $titleRow = New-Object System.Windows.Controls.StackPanel
            $titleRow.Orientation = [System.Windows.Controls.Orientation]::Horizontal

            $chkTxt = New-Object System.Windows.Controls.TextBlock
            $chkTxt.Text = $rowItem.Check
            $chkTxt.FontSize = 12.5
            $chkTxt.FontWeight = [System.Windows.FontWeights]::SemiBold
            $chkTxt.Foreground = $win.Resources['TextPrimary']
            $chkTxt.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
            $null = $titleRow.Children.Add($chkTxt)

            $domTxt = New-Object System.Windows.Controls.TextBlock
            $domTxt.Text = $rowItem.Domain
            $domTxt.FontFamily = New-Object System.Windows.Media.FontFamily("Cascadia Mono, Consolas")
            $domTxt.FontSize = 9.5
            $domTxt.FontWeight = [System.Windows.FontWeights]::SemiBold
            $domTxt.Foreground = $win.Resources['TextMuted']
            $domTxt.Margin = New-Object System.Windows.Thickness(8, 2, 0, 0)
            $domTxt.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
            $null = $titleRow.Children.Add($domTxt)
            $null = $textStack.Children.Add($titleRow)

            $hintTxt = New-Object System.Windows.Controls.TextBlock
            $hintTxt.Text = $rowItem.FixHint
            $hintTxt.FontSize = 11.5
            $hintTxt.Foreground = $win.Resources['TextSecondary']
            $hintTxt.Margin = New-Object System.Windows.Thickness(0, 3, 0, 0)
            $hintTxt.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
            $hintTxt.ToolTip = $rowItem.FixHint
            $null = $textStack.Children.Add($hintTxt)

            [System.Windows.Controls.Grid]::SetColumn($textStack, 1)
            $null = $grid.Children.Add($textStack)

            $chev = New-Object System.Windows.Controls.TextBlock
            $chev.Text = ">"
            $chev.FontFamily = New-Object System.Windows.Media.FontFamily("Cascadia Mono, Consolas")
            $chev.FontSize = 12
            $chev.Foreground = $win.Resources['TextMuted']
            $chev.Margin = New-Object System.Windows.Thickness(12, 0, 0, 0)
            $chev.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
            [System.Windows.Controls.Grid]::SetColumn($chev, 2)
            $null = $grid.Children.Add($chev)

            $btn.Content = $grid
            $capturedItem = $rowItem
            $btn.Add_Click({
                & $jumpToDiagnostics $false $capturedItem
            }.GetNewClosure())
            $null = $panel.Children.Add($btn)
        }

        if ($issueCount -gt 4) {
            $rem = $issueCount - 4
            $moreBtn = New-Object System.Windows.Controls.Button
            $moreBtn.Style = $win.Resources['LinkBtn']
            $moreBtn.Content = ("+ {0} more items in Diagnostics ->" -f $rem)
            $moreBtn.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
            $moreBtn.Margin = New-Object System.Windows.Thickness(18, 8, 18, 8)
            $moreBtn.Add_Click({
                & $jumpToDiagnostics $true $null
            })
            $null = $panel.Children.Add($moreBtn)
        }
    }

    $updateAdminBadge = {
        if (Test-HardslateLiteAdmin) {
            $ui['BtnAdmin'].Content     = "ADMIN ACTIVE"
            $ui['BtnAdmin'].IsEnabled   = $false
            $ui['BtnAdmin'].Background  = $win.Resources['PassBg']
            $ui['BtnAdmin'].Foreground  = $win.Resources['PassText']
            $ui['BtnAdmin'].BorderBrush = $win.Resources['PassBorder']
        } else {
            $ui['BtnAdmin'].Content   = "ELEVATE ADMIN"
            $ui['BtnAdmin'].IsEnabled = $true
            $ui['BtnAdmin'].ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
            $ui['BtnAdmin'].ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
            $ui['BtnAdmin'].ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
        }
    }

    $splitHardwareBay = {
        param([string]$Raw)
        if ([string]::IsNullOrWhiteSpace($Raw)) { return @("Unknown", "") }
        $parts = $Raw -split '\|', 2
        $primary = $parts[0].Trim()
        $meta = if ($parts.Count -gt 1) { $parts[1].Trim() } else { "" }
        return @($primary, $meta)
    }

    $runAuditToUi = {
        param([bool]$PreserveBenchHeadline = $false)
        $snap = Invoke-HardslateLiteAudit -Profile $state.ActiveProfile
        $state.MatchModeActive  = [bool]$snap.MatchModeActive

        $cpuParts = & $splitHardwareBay $snap.CpuSummary
        $gpuParts = & $splitHardwareBay $snap.GpuSummary
        $dspParts = & $splitHardwareBay $snap.DisplaySummary
        $audParts = & $splitHardwareBay $snap.AudioSummary

        $ui['TxtBayCpu'].Text       = $cpuParts[0]
        $ui['TxtBayCpuMeta'].Text   = $cpuParts[1]
        $ui['BayCpuBox'].ToolTip    = $snap.CpuSummary
        $ui['TxtBayGpu'].Text       = $gpuParts[0]
        $ui['TxtBayGpuMeta'].Text   = $gpuParts[1]
        $ui['BayGpuBox'].ToolTip    = $snap.GpuSummary
        $ui['TxtBayDisp'].Text      = $dspParts[0]
        $ui['TxtBayDispMeta'].Text  = $dspParts[1]
        $ui['BayDispBox'].ToolTip   = $snap.DisplaySummary
        $ui['TxtBayAudio'].Text     = $audParts[0]
        $ui['TxtBayAudioMeta'].Text = $audParts[1]
        $ui['BayAudioBox'].ToolTip  = $snap.AudioSummary

        $ui['TxtPass'].Text     = ("PASS {0}" -f $snap.PassCount)
        $ui['TxtWarn'].Text     = ("WARN {0}" -f $snap.WarnCount)
        $ui['TxtFail'].Text     = ("FAIL {0}" -f $snap.FailCount)
        $ui['TxtTotalChecks'].Text = if ($snap.InfoCount -gt 0) {
            ("{0} total ({1} info)" -f $snap.Checks.Count, $snap.InfoCount)
        } else {
            ("{0} total checks" -f $snap.Checks.Count)
        }
        $ui['TxtLatency'].Text  = ("SCAN {0} ms" -f $snap.ElapsedMs)
        $ui['TxtClock'].Text    = (Get-Date).ToString("HH:mm:ss")

        # Update Readiness Hero Verdict, Accent Rail, Top Wash & Segmented Health Bar
        $scoredCount = [int]$snap.PassCount + [int]$snap.WarnCount + [int]$snap.FailCount
        $issueCount  = [int]$snap.FailCount + [int]$snap.WarnCount

        if ($snap.FailCount -gt 0) {
            $ui['HeroTopRail'].Background     = $win.Resources['FailText']
            $ui['HeroWashOverlay'].Background = $win.Resources['CrimsonPanelWashBrush']
            $ui['TxtHeroVerdict'].Text        = if ($snap.FailCount -eq 1) { "1 Critical Failure" } else { "{0} Critical Failures" -f $snap.FailCount }
            $ui['TxtHeroSummary'].Text        = ("{0} of {1} checks passed - resolve critical failures before competitive play." -f $snap.PassCount, $scoredCount)
        } elseif ($snap.WarnCount -gt 0) {
            $ui['HeroTopRail'].Background     = $win.Resources['AccentAmber']
            $ui['HeroWashOverlay'].Background = $win.Resources['AmberPanelWashBrush']
            $ui['TxtHeroVerdict'].Text        = ("{0} of {1} Checks Ready" -f $snap.PassCount, $scoredCount)
            $ui['TxtHeroSummary'].Text        = if ($snap.WarnCount -eq 1) { "1 drift item needs attention before your next match." } else { "{0} drift items need attention before your next match." -f $snap.WarnCount }
        } else {
            $ui['HeroTopRail'].Background     = $win.Resources['PassText']
            $ui['HeroWashOverlay'].Background = $win.Resources['SagePanelWashBrush']
            $ui['TxtHeroVerdict'].Text        = "All Systems Ready"
            $ui['TxtHeroSummary'].Text        = ("All {0} checks passed with zero detected drift." -f $scoredCount)
        }

        if ($scoredCount -le 0) {
            $ui['PassBarCol'].Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
            $ui['WarnBarCol'].Width = New-Object System.Windows.GridLength(0, [System.Windows.GridUnitType]::Pixel)
            $ui['FailBarCol'].Width = New-Object System.Windows.GridLength(0, [System.Windows.GridUnitType]::Pixel)
        } else {
            $ui['PassBarCol'].Width = if ($snap.PassCount -gt 0) { New-Object System.Windows.GridLength($snap.PassCount, [System.Windows.GridUnitType]::Star) } else { New-Object System.Windows.GridLength(0, [System.Windows.GridUnitType]::Pixel) }
            $ui['WarnBarCol'].Width = if ($snap.WarnCount -gt 0) { New-Object System.Windows.GridLength($snap.WarnCount, [System.Windows.GridUnitType]::Star) } else { New-Object System.Windows.GridLength(0, [System.Windows.GridUnitType]::Pixel) }
            $ui['FailBarCol'].Width = if ($snap.FailCount -gt 0) { New-Object System.Windows.GridLength($snap.FailCount, [System.Windows.GridUnitType]::Star) } else { New-Object System.Windows.GridLength(0, [System.Windows.GridUnitType]::Pixel) }
        }

        # Update Header Diagnostics Tab Badge
        if ($snap.FailCount -gt 0) {
            $ui['BadgeNavDiag'].Background    = $win.Resources['FailBg']
            $ui['BadgeNavDiag'].BorderBrush   = $win.Resources['FailBorder']
            $ui['TxtNavDiagBadge'].Foreground = $win.Resources['FailText']
            $ui['TxtNavDiagBadge'].Text       = [string]$issueCount
        } elseif ($snap.WarnCount -gt 0) {
            $ui['BadgeNavDiag'].Background    = $win.Resources['WarnBg']
            $ui['BadgeNavDiag'].BorderBrush   = $win.Resources['WarnBorder']
            $ui['TxtNavDiagBadge'].Foreground = $win.Resources['WarnText']
            $ui['TxtNavDiagBadge'].Text       = [string]$issueCount
        } else {
            $ui['BadgeNavDiag'].Background    = $win.Resources['BgWell']
            $ui['BadgeNavDiag'].BorderBrush   = $win.Resources['BorderHairline']
            $ui['TxtNavDiagBadge'].Foreground = $win.Resources['TextMuted']
            $ui['TxtNavDiagBadge'].Text       = [string]$snap.Checks.Count
        }

        # Profile Badge & Single Amber CTA Discipline
        if ($snap.IsAutoScan) {
            $ui['TxtProfileTag'].Text         = ("AUTO-SCAN / {0}" -f $snap.ArchClass)
            $ui['BadgeProfile'].Background    = $win.Resources['BgWell']
            $ui['BadgeProfile'].BorderBrush   = $win.Resources['BorderHairline']
            $ui['TxtProfileTag'].Foreground   = $win.Resources['TextSecondary']
            $ui['BtnResetProfile'].Visibility = 'Collapsed'
            $ui['TxtWorkflowMode'].Text       = "AUTO-SCAN"
            $ui['TxtWorkflowMode'].Foreground = $win.Resources['TextSecondary']
            $ui['TxtStep01'].Foreground       = $win.Resources['AccentAmber']
            $ui['TxtStep03'].Foreground       = $win.Resources['TextMuted']
            $ui['BtnExportIntake'].Style      = $win.Resources['PrimaryAmberBtn']
            $ui['BtnEnforce'].Style           = $win.Resources['AmberOutlineBtn']
        } else {
            $ui['TxtProfileTag'].Text         = ("PROFILE / {0}" -f $snap.Codename)
            $ui['BadgeProfile'].Background    = $win.Resources['AmberWash']
            $ui['BadgeProfile'].BorderBrush   = $win.Resources['AmberLine']
            $ui['TxtProfileTag'].Foreground   = $win.Resources['AccentAmberBright']
            $ui['BtnResetProfile'].Visibility = 'Visible'
            $ui['TxtWorkflowMode'].Text       = ("PROFILE / {0}" -f $snap.Codename)
            $ui['TxtWorkflowMode'].Foreground = $win.Resources['AccentAmberBright']
            $ui['TxtStep01'].Foreground       = $win.Resources['TextMuted']
            $ui['TxtStep03'].Foreground       = $win.Resources['AccentAmber']
            $ui['BtnExportIntake'].Style      = $win.Resources['TacticalBtn']
            $ui['BtnEnforce'].Style           = $win.Resources['PrimaryAmberBtn']
        }

        $state.ActiveDisplayHz = & $resolveActiveDisplayHz
        if (-not $PreserveBenchHeadline) {
            & $updateBenchCalculatorHeadline
        }
        & $updatePollPromptFooter

        # Synchronize Header Mode Switch + Overview Match Mode Card
        if ($snap.MatchModeActive) {
            $ui['ArmedTopRail'].Background       = $win.Resources['AccentAmber']
            $ui['BtnMatchSwitch'].Background     = $win.Resources['AmberWashStrong']
            $ui['BtnMatchSwitch'].Foreground     = $win.Resources['AccentAmberBright']
            $ui['BtnMatchSwitch'].BorderBrush    = $win.Resources['AccentAmberBright']
            $ui['BtnWorkSwitch'].ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
            $ui['BtnWorkSwitch'].ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
            $ui['BtnWorkSwitch'].ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)

            $ui['MatchCardTopRail'].Background   = $win.Resources['AccentAmber']
            $ui['MatchCardWash'].Visibility      = 'Visible'
            $ui['BadgeMatchPosture'].Background  = $win.Resources['WarnBg']
            $ui['BadgeMatchPosture'].BorderBrush = $win.Resources['WarnBorder']
            $ui['TxtMatchPosture'].Foreground    = $win.Resources['AccentAmberBright']
            $ui['TxtMatchPosture'].Text          = "ARMED"
            $ui['TxtMatchTitle'].Text            = "Match Mode Armed"
            $ui['TxtMatchDesc'].Text             = "Low-latency power, audio, and display posture active."
            $ui['BtnMatchCardToggle'].Content    = "RETURN TO WORK DESK"
            $ui['BtnMatchCardToggle'].Style      = $win.Resources['AmberOutlineBtn']
        } else {
            $ui['ArmedTopRail'].Background       = $win.Resources['BorderHairline']
            $ui['BtnWorkSwitch'].Background      = $win.Resources['BgCardRaised']
            $ui['BtnWorkSwitch'].Foreground      = $win.Resources['TextPrimary']
            $ui['BtnWorkSwitch'].BorderBrush     = $win.Resources['BorderStrong']
            $ui['BtnMatchSwitch'].ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
            $ui['BtnMatchSwitch'].ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
            $ui['BtnMatchSwitch'].ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)

            $ui['MatchCardTopRail'].Background   = $win.Resources['BorderHairline']
            $ui['MatchCardWash'].Visibility      = 'Collapsed'
            $ui['BadgeMatchPosture'].Background  = $win.Resources['BgWell']
            $ui['BadgeMatchPosture'].BorderBrush = $win.Resources['BorderHairline']
            $ui['TxtMatchPosture'].Foreground    = $win.Resources['TextSecondary']
            $ui['TxtMatchPosture'].Text          = "WORK DESK"
            $ui['TxtMatchTitle'].Text            = "Daily Work Desk"
            $ui['TxtMatchDesc'].Text             = "Standard desktop posture. Arm Match Mode before CS2."
            $ui['BtnMatchCardToggle'].Content    = "ARM MATCH MODE"
            $ui['BtnMatchCardToggle'].Style      = $win.Resources['TacticalBtn']
        }

        $state.LastChecks = @($snap.Checks)
        for ($i = 0; $i -lt $snap.Checks.Count; $i++) {
            $c = $snap.Checks[$i]
            $hintVal = Get-HardslateCheckFixHint -CheckRow $c
            if ($i -lt $rows.Count) {
                $rows[$i].Status  = $c.Status
                $rows[$i].Domain  = $c.Domain
                $rows[$i].Check   = $c.Check
                $rows[$i].Detail  = $c.Detail
                $rows[$i].FixHint = $hintVal
            } else {
                $item = New-Object HardslateLiteNative.AuditRowItem
                $item.Status  = $c.Status
                $item.Domain  = $c.Domain
                $item.Check   = $c.Check
                $item.Detail  = $c.Detail
                $item.FixHint = $hintVal
                $rows.Add($item)
            }
        }
        while ($rows.Count -gt $snap.Checks.Count) {
            $rows.RemoveAt($rows.Count - 1)
        }
        & $refreshFilter $true
        & $populateOverviewNeedsAttention $snap
        return $snap
    }

    $syncManageAutoexecCheckbox = {
        $cs2P = Get-SafeProp $state.ActiveProfile 'cs2'
        $ui['ChkManageCs2Autoexec'].IsChecked = [bool](Get-SafeProp $cs2P 'manageAutoexec' $false)
    }

    $refreshCs2PrefsUi = {
        $csSnap = Get-HardslateCs2PrefsSnapshot
        $ui['TxtCs2Source'].Text      = ("Source: {0}" -f $csSnap.SourceLabel)
        $ui['TxtCsSens'].Text         = $csSnap.Sensitivity
        $ui['TxtCsSize'].Text         = $csSnap.Size
        $ui['TxtCsGap'].Text          = $csSnap.Gap
        $ui['TxtCsThick'].Text        = $csSnap.Thickness
        $ui['TxtCsColor'].Text        = $csSnap.Color
        $ui['ChkCsDot'].IsChecked     = ($csSnap.Dot -eq '1')
        $ui['ChkCsOutline'].IsChecked = ($csSnap.Outline -eq '1')
        & $updateLiveEdpi
    }

    $refreshRollbackReceiptUi = {
        $rbkSt = Get-HardslateRollbackStatus
        if ($rbkSt.HasGolden) {
            $ui['TxtReceiptGolden'].Text       = ("LOCKED  |  {0}" -f $rbkSt.GoldenCapturedUtc)
            $ui['TxtReceiptGolden'].Foreground = $win.Resources['PassText']
        } else {
            $ui['TxtReceiptGolden'].Text       = "Not captured yet (captured automatically before first live change)"
            $ui['TxtReceiptGolden'].Foreground = $win.Resources['TextMuted']
        }
        if ($rbkSt.HasLatest) {
            $ui['TxtReceiptLatest'].Text       = ("{0}  ({1} snapshot(s))" -f $rbkSt.LatestCapturedUtc, [Math]::Max(1, [int]$rbkSt.HistoryCount))
            $ui['TxtReceiptLatest'].Foreground = $win.Resources['TextPrimary']
        } else {
            $ui['TxtReceiptLatest'].Text       = "No per-run snapshot captured yet"
            $ui['TxtReceiptLatest'].Foreground = $win.Resources['TextMuted']
        }
        if ($rbkSt.HasReceipt -and -not [string]::IsNullOrWhiteSpace($rbkSt.ReceiptText)) {
            $ui['TxtReceiptBody'].Text = $rbkSt.ReceiptText
            $ui['BtnOpenReceiptNotepad'].IsEnabled = $true
        } else {
            $ui['TxtReceiptBody'].Text = "No live mutations have been applied yet on this machine.`r`nOnce you apply a baseline, save CS2 prefs, or arm Match Mode, every actual Before -> After change will appear here."
            $ui['BtnOpenReceiptNotepad'].IsEnabled = $false
        }
        $ui['BtnRollbackLatest'].IsEnabled = [bool]$rbkSt.HasLatest
        $ui['BtnRollbackGolden'].IsEnabled = [bool]$rbkSt.HasAnyBackup
        if ($rbkSt.HasReceipt) {
            $ui['BtnChangeReceipt'].ToolTip = ("Last receipt ready ({0} snapshot(s) saved). Click to inspect changes and rollback status." -f [Math]::Max(1, [int]$rbkSt.HistoryCount))
        } else {
            $ui['BtnChangeReceipt'].ToolTip = "Inspect before/after change receipt and rollback snapshot status"
        }
        return $rbkSt
    }

    & $setActiveTab 'Overview'
    & $updateAdminBadge
    & $syncManageAutoexecCheckbox
    $initialSnap = & $runAuditToUi

    # Show Slim First-Run Sage Reassurance Strip only on first run (persisted in ui-state.json)
    $uiState = Get-HardslateUiState
    if (-not $uiState.trustNoticeDismissed) {
        $ui['StripTrustFirstRun'].Visibility = 'Visible'
    }

    & $refreshCs2PrefsUi
    $null = & $refreshRollbackReceiptUi

    if ($ValidateUiOnly) {
        if ($null -eq $win.Icon) {
            throw "ValidateUi failure: Synthesized M12-A Window Icon was null."
        }
        if ($initialSnap.Checks.Count -gt 0) {
            if ($null -eq $ui['LvChecks'].SelectedItem) {
                throw "ValidateUi failure: Selected Check Inspector did not auto-select a row."
            }
            if ([string]::IsNullOrWhiteSpace($ui['TxtInspectorCheck'].Text) -or
                [string]::IsNullOrWhiteSpace($ui['TxtInspectorDetail'].Text) -or
                [string]::IsNullOrWhiteSpace($ui['TxtInspectorFixHint'].Text) -or
                $ui['TxtInspectorFixHint'].Text -eq '--') {
                throw "ValidateUi failure: Selected Check Inspector fields were not populated."
            }
        }
        Write-Host ("VALIDATE_UI_OK: Checks={0} Pass={1} Warn={2} Fail={3} Info={4} Arch={5} ElapsedMs={6} Inspector={7}/{8}" -f `
            $initialSnap.Checks.Count, $initialSnap.PassCount, $initialSnap.WarnCount, $initialSnap.FailCount, $initialSnap.InfoCount, $initialSnap.ArchClass, $initialSnap.ElapsedMs, $ui['TxtInspectorStatus'].Text, $ui['TxtInspectorDomain'].Text)
        return
    }

    Write-HardslateLiteLog -Level OK -Message ("HARDSLATE v{0} ready ({1} checks in {2} ms)." -f $script:HardslateLiteVersion, $initialSnap.Checks.Count, $initialSnap.ElapsedMs) -Sink $appendConsole

    # Responsive last-column auto-stretch on resize
    $ui['LvChecks'].Add_SizeChanged({ & $resizeDetailColumn })

    # Non-blocking 100ms timer for async WM_INPUT Poll Benchmark
    $benchTimer = New-Object System.Windows.Threading.DispatcherTimer
    $benchTimer.Interval = [TimeSpan]::FromMilliseconds(100)
    $benchTimer.Add_Tick({
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) {
            $el   = [HardslateLiteNative.RawInputBenchInterop]::LiveElapsedMs
            $pkts = [HardslateLiteNative.RawInputBenchInterop]::LivePacketCount
            $remSec = [Math]::Max(0.0, (3000 - $el) / 1000.0)
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
            $ui['BenchVerdictRail'].Background = $win.Resources['AccentAmber']
            $ui['TxtBenchHeadline'].Text = ("CAPTURING... {0:0.0}s remaining  |  {1} packets  |  Keep swirling smoothly" -f $remSec, $pkts)
        } else {
            $benchTimer.Stop()
            $ui['BtnRunBench'].IsEnabled = $true
            $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $rep) {
                $ui['TxtBenchHeadline'].Text = (& $cleanBenchHeadline $rep.Headline)
                if ($rep.Verdict -eq 'PASS') {
                    $ui['TxtBenchHeadline'].Foreground = $win.Resources['PassText']
                    $ui['BenchVerdictRail'].Background = $win.Resources['PassText']
                } elseif ($rep.Verdict -eq 'FAIL') {
                    $ui['TxtBenchHeadline'].Foreground = $win.Resources['FailText']
                    $ui['BenchVerdictRail'].Background = $win.Resources['FailText']
                } else {
                    $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
                    $ui['BenchVerdictRail'].Background = $win.Resources['AccentAmber']
                }
                $ui['TxtBenchHz'].Text       = ("{0} Hz (pk {1})" -f $rep.SaturatedHz, $rep.PeakBurstHz)
                $ui['TxtBenchCadence'].Text  = ("{0} us" -f $rep.TrueCadenceUs)
                $ui['TxtBenchIps'].Text      = ("{0} in/s (req {1})" -f $rep.PeakHandSpeedIps, $rep.RequiredIps)
                $ui['TxtBenchJitter'].Text   = ("+/-{0} us" -f $rep.JitterStdDevUs)
                $lvl = if ($rep.Verdict -eq 'PASS') { 'OK' } else { 'WARN' }
                Write-HardslateLiteLog -Level $lvl -Message ("Poll Bench: " + $rep.Summary) -Sink $appendConsole
                if ([bool]$rep.Success) {
                    try { $null = & $runAuditToUi $true } catch {}
                } else {
                    & $updatePollPromptFooter
                }
            }
        }
    })

    $invokeRescanAction = {
        & $invokeBusyAction {
            $null = & $runAuditToUi
        }
    }

    $invokeEnterMatch = {
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        if ($state.MatchModeActive) {
            Write-HardslateLiteLog -Level INFO -Message "Match Mode is already armed." -Sink $appendConsole
            return
        }
        & $invokeBusyAction {
            Enter-HardslateMatchMode -Profile $state.ActiveProfile -WhatIf $false `
                -FenceVoip ([bool]$ui['ChkFenceVoip'].IsChecked) `
                -CloseBrowsers ([bool]$ui['ChkCloseBrowsers'].IsChecked) `
                -LogSink $appendConsole
            $null = & $runAuditToUi
            $null = & $refreshRollbackReceiptUi
        }
    }

    $invokeExitMatch = {
        if ($state.IsBusy) { return }
        if (-not $state.MatchModeActive) {
            Write-HardslateLiteLog -Level INFO -Message "Daily Work Mode is already active." -Sink $appendConsole
            return
        }
        & $invokeBusyAction {
            Exit-HardslateMatchMode -WhatIf $false -LogSink $appendConsole
            $null = & $runAuditToUi
            $null = & $refreshRollbackReceiptUi
        }
    }

    $inspectScriptAction = {
        if (-not [string]::IsNullOrWhiteSpace($state.RunnerPath) -and [System.IO.File]::Exists($state.RunnerPath)) {
            try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $state.RunnerPath) } catch {}
        }
    }

    $dismissTrustAction = {
        try { Save-HardslateUiState -TrustNoticeDismissed $true } catch {}
        $ui['BannerTrust'].Visibility        = 'Collapsed'
        $ui['StripTrustFirstRun'].Visibility = 'Collapsed'
        Write-HardslateLiteLog -Level INFO -Message "Safety & Privacy notice dismissed (re-open anytime via SAFETY)." -Sink $appendConsole
    }

    # Navigation & Overview Shortcut Handlers
    $ui['BtnNavOverview'].Add_Click({ & $setActiveTab 'Overview' })
    $ui['BtnNavDiagnostics'].Add_Click({ & $setActiveTab 'Diagnostics' })
    $ui['BtnNavTuning'].Add_Click({ & $setActiveTab 'Tuning' })

    $ui['BtnOverviewRescan'].Add_Click({ & $invokeRescanAction })
    $ui['BtnHeroWarn'].Add_Click({ & $jumpToDiagnostics $true $null })
    $ui['BtnHeroFail'].Add_Click({ & $jumpToDiagnostics $true $null })
    $ui['BtnViewAllChecks'].Add_Click({ & $jumpToDiagnostics $false $null })
    $ui['BtnViewDriftOnly'].Add_Click({ & $jumpToDiagnostics $true $null })
    $ui['BtnJumpPollBench'].Add_Click({ & $setActiveTab 'Tuning' })

    # Diagnostics & Log Drawer Handlers
    $ui['TxtFilter'].Add_TextChanged({ & $refreshFilter })
    $ui['ChkIssuesOnly'].Add_Click({ & $refreshFilter })
    $ui['BtnRefresh'].Add_Click({ & $invokeRescanAction })
    $ui['BtnToggleLog'].Add_Click({
        $isOpen = ($ui['DrawerActivityLog'].Visibility -eq 'Visible')
        & $setLogDrawerOpen (-not $isOpen)
    })
    $ui['BtnHideLog'].Add_Click({ & $setLogDrawerOpen $false })
    $ui['BtnClearLog'].Add_Click({ $ui['TxtConsole'].Clear() })
    $ui['BtnCopyLog'].Add_Click({
        try { [System.Windows.Clipboard]::SetText($ui['TxtConsole'].Text) } catch {}
    })
    $ui['BtnCopyCheck'].Add_Click({
        try {
            $selRow = $ui['LvChecks'].SelectedItem
            if ($null -eq $selRow) { return }
            $clipLine = Format-HardslateSafeText -Text ("[{0}] {1} / {2} | {3} | {4}" -f `
                $ui['TxtInspectorStatus'].Text, `
                $ui['TxtInspectorDomain'].Text, `
                $ui['TxtInspectorCheck'].Text, `
                $ui['TxtInspectorDetail'].Text, `
                $ui['TxtInspectorFixHint'].Text)
            [System.Windows.Clipboard]::SetText($clipLine)
            Write-HardslateLiteLog -Level INFO -Message ("Copied check to clipboard: [{0}] {1} / {2}" -f $ui['TxtInspectorStatus'].Text, $ui['TxtInspectorDomain'].Text, $ui['TxtInspectorCheck'].Text) -Sink $appendConsole
        } catch {}
    })

    # Global Keyboard Shortcuts (F5, Ctrl+F, Ctrl+1/2/3, Ctrl+L, Esc)
    $win.Add_PreviewKeyDown({
        param($sender, $e)
        if ($state.IsBusy) { return }
        $mods = [System.Windows.Input.Keyboard]::Modifiers

        if ($e.Key -eq [System.Windows.Input.Key]::F5) {
            $e.Handled = $true
            & $invokeRescanAction
            return
        }
        if ($mods -eq [System.Windows.Input.ModifierKeys]::Control) {
            if ($e.Key -eq [System.Windows.Input.Key]::F) {
                $e.Handled = $true
                & $setActiveTab 'Diagnostics'
                $null = $ui['TxtFilter'].Focus()
                $ui['TxtFilter'].SelectAll()
                return
            }
            if ($e.Key -eq [System.Windows.Input.Key]::D1) {
                $e.Handled = $true
                & $setActiveTab 'Overview'
                return
            }
            if ($e.Key -eq [System.Windows.Input.Key]::D2) {
                $e.Handled = $true
                & $setActiveTab 'Diagnostics'
                return
            }
            if ($e.Key -eq [System.Windows.Input.Key]::D3) {
                $e.Handled = $true
                & $setActiveTab 'Tuning'
                return
            }
            if ($e.Key -eq [System.Windows.Input.Key]::L) {
                $e.Handled = $true
                $isOpen = ($ui['DrawerActivityLog'].Visibility -eq 'Visible')
                & $setLogDrawerOpen (-not $isOpen)
                return
            }
        }
        if ($e.Key -eq [System.Windows.Input.Key]::Escape) {
            if ($ui['ModalPreApplyPreview'].Visibility -eq 'Visible') {
                $e.Handled = $true
                $ui['ModalPreApplyPreview'].Visibility = 'Collapsed'
                return
            }
            if ($ui['ModalReceipt'].Visibility -eq 'Visible') {
                $e.Handled = $true
                $ui['ModalReceipt'].Visibility = 'Collapsed'
                return
            }
            if ($ui['BannerConfirm'].Visibility -eq 'Visible') {
                $e.Handled = $true
                & $hideConfirmBanner
                return
            }
            if ($ui['BannerTrust'].Visibility -eq 'Visible') {
                $e.Handled = $true
                $ui['BannerTrust'].Visibility = 'Collapsed'
                return
            }
            if ($ui['TxtFilter'].IsKeyboardFocused -or $ui['TxtFilter'].IsKeyboardFocusWithin -or $ui['TxtFilter'].IsFocused) {
                $e.Handled = $true
                $ui['TxtFilter'].Clear()
                return
            }
            if ($ui['DrawerActivityLog'].Visibility -eq 'Visible') {
                $e.Handled = $true
                & $setLogDrawerOpen $false
                return
            }
        }
    })

    $ui['BtnConfirmNo'].Add_Click({
        $cancelAct = $state.PendingCancel
        & $hideConfirmBanner
        if ($null -ne $cancelAct) {
            try { & $cancelAct } catch { Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole }
        }
    })
    $ui['BtnConfirmYes'].Add_Click({
        $act = $state.PendingConfirm
        & $hideConfirmBanner
        if ($null -ne $act) {
            try { & $act } catch { Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole }
        }
    })

    foreach ($hb in $hzButtons) {
        $hb.Add_Click({
            $state.SelectedHz = [int]$this.Tag
            & $updateSegmentVisuals
        }.GetNewClosure())
    }
    foreach ($db in $dpiButtons) {
        $db.Add_Click({
            $state.SelectedDpi = [int]$this.Tag
            & $updateSegmentVisuals
        }.GetNewClosure())
    }
    $ui['TxtCsSens'].Add_TextChanged({ & $updateLiveEdpi })

    # Safety & Privacy Strip / Modal Handlers
    $ui['BtnPrivacyToggle'].Add_Click({
        $ui['BannerTrust'].Visibility = if ($ui['BannerTrust'].Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }
    })
    $ui['BtnTrustDetails'].Add_Click({ $ui['BannerTrust'].Visibility = 'Visible' })
    $ui['BtnCloseTrustModal'].Add_Click({ $ui['BannerTrust'].Visibility = 'Collapsed' })
    $ui['BackdropTrust'].Add_MouseLeftButtonDown({ $ui['BannerTrust'].Visibility = 'Collapsed' })
    $ui['BtnStripInspectScript'].Add_Click($inspectScriptAction)
    $ui['BtnInspectScript'].Add_Click($inspectScriptAction)
    $ui['BtnStripDismissTrust'].Add_Click($dismissTrustAction)
    $ui['BtnDismissTrust'].Add_Click($dismissTrustAction)

    $ui['BtnAdmin'].Add_Click({ & $triggerAdminRelaunch })

    $doExportIntakeNow = {
        & $invokeBusyAction {
            $res = Export-HardslateLiteIntake -SelectedMouseDpi ([int]$state.SelectedDpi) -SelectedPollingTargetHz ([int]$state.SelectedHz) -LogSink $appendConsole
            $exportPath = $res.OutputPath
            $safeLabel = Format-HardslateSafeText -Text $exportPath
            Write-HardslateLiteLog -Level INFO -Message ("Share '{0}' to receive your HARDSLATE topology briefing and compiled profile JSON." -f $exportPath) -Sink $appendConsole
            & $showConfirmBanner ("Intake saved to '{0}' (read-only specs only; usernames, MACs & USB serials redacted). Inspect in Notepad before sharing?" -f $safeLabel) "OPEN IN NOTEPAD" {
                try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $exportPath) } catch {}
            }.GetNewClosure()
        }
    }

    $ui['BtnExportIntake'].Add_Click({
        if ($state.IsBusy) { return }
        $curBench = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
        if ($null -eq $curBench -or (-not [bool]$curBench.Success)) {
            & $showConfirmBanner `
                "POLL BENCH (3.0s) has not been run yet. Running it first records your real mouse Hz, DPI saturation, USB jitter, and CS2 eDPI inside the exported intake." `
                "OPEN POLL BENCH" {
                    & $setActiveTab 'Tuning'
                    Write-HardslateLiteLog -Level INFO -Message "Opened TUNING > Mouse Poll Bench: pick your actual mouse DPI, click CAPTURE 3.0s, swirl smoothly, then return to OVERVIEW to click 1. EXPORT INTAKE." -Sink $appendConsole
                } `
                "SKIP & EXPORT" {
                    & $doExportIntakeNow
                }
            return
        }
        & $doExportIntakeNow
    })

    $ui['BtnLoadProfile'].Add_Click({
        if ($state.IsBusy) { return }
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = "Select Compiled HARDSLATE Hardware Profile JSON"
        $dlg.Filter = "HARDSLATE Profile (*.json)|*.json"
        $rootDir = Get-HardslateLiteRoot
        $profDir = [System.IO.Path]::Combine($rootDir, "profiles")
        if ([System.IO.Directory]::Exists($profDir)) { $dlg.InitialDirectory = $profDir }
        if ($dlg.ShowDialog() -eq $true) {
            & $invokeBusyAction {
                $state.ActiveProfile = Import-HardslateLiteProfile -ProfilePath $dlg.FileName
                $usbCfg = Get-SafeProp $state.ActiveProfile 'usb'
                if ($null -ne $usbCfg) {
                    $state.SelectedHz  = [int](Get-SafeProp $usbCfg 'mousePollingTargetHz' 2000)
                    $state.SelectedDpi = [int](Get-SafeProp $usbCfg 'mouseDpi' 1600)
                    & $updateSegmentVisuals
                }
                Write-HardslateLiteLog -Level OK -Message ("Loaded profile '{0}' ({1})" -f (Get-SafeProp $state.ActiveProfile 'codename' 'CUSTOM'), $dlg.FileName) -Sink $appendConsole
                & $syncManageAutoexecCheckbox
                $null = & $runAuditToUi
            }
        }
    })

    $ui['BtnResetProfile'].Add_Click({
        if ($state.IsBusy) { return }
        & $invokeBusyAction {
            $state.ActiveProfile = Clear-HardslateActiveProfile
            $usbCfg = Get-SafeProp $state.ActiveProfile 'usb'
            if ($null -ne $usbCfg) {
                $state.SelectedHz  = [int](Get-SafeProp $usbCfg 'mousePollingTargetHz' 2000)
                $state.SelectedDpi = [int](Get-SafeProp $usbCfg 'mouseDpi' 1600)
                & $updateSegmentVisuals
            }
            Write-HardslateLiteLog -Level OK -Message "Cleared custom profile and returned to live hardware AUTO-SCAN baseline." -Sink $appendConsole
            & $syncManageAutoexecCheckbox
            $null = & $runAuditToUi
        }
    })

    $ui['BtnDryRun'].Add_Click({
        if ($state.IsBusy) { return }
        $optInAutoexec = [bool]$ui['ChkManageCs2Autoexec'].IsChecked
        & $setLogDrawerOpen $true
        & $invokeBusyAction {
            $null = Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $true -ManageAutoexecOverride $optInAutoexec -LogSink $appendConsole
            $null = & $runAuditToUi
        }
    })

    $ui['BtnEnforce'].Add_Click({
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        if (-not (Test-HardslateLiteAdmin)) {
            & $showConfirmBanner "Administrator privileges are required to apply baseline hardware and OS settings." "ELEVATE NOW" $triggerAdminRelaunch
            return
        }
        $optInAutoexec = [bool]$ui['ChkManageCs2Autoexec'].IsChecked
        $previewHolder = @{ Result = $null }
        & $invokeBusyAction {
            $previewHolder.Result = Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $true -ManageAutoexecOverride $optInAutoexec -PassThru -LogSink $appendConsole
        }
        $prevRes = $previewHolder.Result
        if ($null -eq $prevRes) { return }
        $pendingChanges = @($prevRes.Changes)
        $ui['TxtPreApplyHeader'].Text = ("PRE-APPLY DIFF PREVIEW  /  {0} PENDING CHANGE(S)" -f $pendingChanges.Count)
        if ($optInAutoexec) {
            $ui['BadgePreApplyCs2'].Background  = $win.Resources['WarnBg']
            $ui['BadgePreApplyCs2'].BorderBrush = $win.Resources['WarnBorder']
            $ui['TxtPreApplyCs2State'].Foreground = $win.Resources['AccentAmberBright']
            $ui['TxtPreApplyCs2State'].Text       = "CS2 AUTOEXEC: ENGINE BLOCK ONLY (OPT-IN ON)"
        } else {
            $ui['BadgePreApplyCs2'].Background  = $win.Resources['PassBg']
            $ui['BadgePreApplyCs2'].BorderBrush = $win.Resources['PassBorder']
            $ui['TxtPreApplyCs2State'].Foreground = $win.Resources['PassText']
            $ui['TxtPreApplyCs2State'].Text       = "CS2 AUTOEXEC: UNTOUCHED (OPT-IN OFF)"
        }

        if ($pendingChanges.Count -eq 0) {
            $ui['TxtPreApplyDiff'].Text = "Zero pending changes detected.`r`nAll targeted OS, registry, power, audio, and optional CS2 settings already match the active profile."
            $ui['BtnConfirmPreApply'].IsEnabled = $false
        } else {
            $diffSb = New-Object System.Text.StringBuilder
            $idxNum = 0
            foreach ($ch in $pendingChanges) {
                $idxNum++
                $null = $diffSb.AppendLine(("{0:D2}. [{1}] {2}" -f $idxNum, $ch.Domain, (Format-HardslateSafeText -Text ([string]$ch.Target))))
                $null = $diffSb.AppendLine(("    Before : {0}" -f (Format-HardslateSafeText -Text ([string]$ch.Before))))
                $null = $diffSb.AppendLine(("    After  : {0}" -f (Format-HardslateSafeText -Text ([string]$ch.After))))
                $null = $diffSb.AppendLine("")
            }
            $ui['TxtPreApplyDiff'].Text = $diffSb.ToString().TrimEnd()
            $ui['BtnConfirmPreApply'].IsEnabled = $true
        }
        $ui['ModalPreApplyPreview'].Visibility = 'Visible'
    })

    $ui['BtnCancelPreApply'].Add_Click({ $ui['ModalPreApplyPreview'].Visibility = 'Collapsed' })
    $ui['BackdropPreApply'].Add_MouseLeftButtonDown({ $ui['ModalPreApplyPreview'].Visibility = 'Collapsed' })
    $ui['BtnConfirmPreApply'].Add_Click({
        $ui['ModalPreApplyPreview'].Visibility = 'Collapsed'
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        $optInAutoexec = [bool]$ui['ChkManageCs2Autoexec'].IsChecked
        & $setLogDrawerOpen $true
        & $invokeBusyAction {
            Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $false -ManageAutoexecOverride $optInAutoexec -LogSink $appendConsole
            $null = & $runAuditToUi
            $null = & $refreshRollbackReceiptUi
            & $refreshCs2PrefsUi
        }
    })

    $ui['BtnMatchSwitch'].Add_Click($invokeEnterMatch)
    $ui['BtnWorkSwitch'].Add_Click($invokeExitMatch)
    $ui['BtnMatchCardToggle'].Add_Click({
        if ($state.MatchModeActive) {
            & $invokeExitMatch
        } else {
            & $invokeEnterMatch
        }
    })

    $ui['BtnRunBench'].Add_Click({
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) { return }
        $started = [HardslateLiteNative.RawInputBenchInterop]::StartAsyncCapture(3000, [int]$state.SelectedHz, [int]$state.SelectedDpi)
        if (-not $started) {
            $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $rep) {
                $ui['TxtBenchHeadline'].Foreground = $win.Resources['FailText']
                $ui['BenchVerdictRail'].Background = $win.Resources['FailText']
                $ui['TxtBenchHeadline'].Text = (& $cleanBenchHeadline $rep.Headline)
                Write-HardslateLiteLog -Level WARN -Message $rep.Summary -Sink $appendConsole
            }
            return
        }
        $ui['BtnRunBench'].IsEnabled = $false
        $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
        $ui['BenchVerdictRail'].Background = $win.Resources['AccentAmber']
        $ui['TxtBenchHeadline'].Text = ("CAPTURING 3.0s @ {0} Hz ({1} DPI) - Swirl mouse smoothly in circles..." -f $state.SelectedHz, $state.SelectedDpi)
        $benchTimer.Start()
    })

    $ui['BtnSaveCs2Prefs'].Add_Click({
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        $inSens  = $ui['TxtCsSens'].Text.Trim()
        $inSize  = $ui['TxtCsSize'].Text.Trim()
        $inGap   = $ui['TxtCsGap'].Text.Trim()
        $inThick = $ui['TxtCsThick'].Text.Trim()
        $inColor = $ui['TxtCsColor'].Text.Trim()
        $inDot   = [bool]$ui['ChkCsDot'].IsChecked
        $inOut   = [bool]$ui['ChkCsOutline'].IsChecked
        try {
            $plan = Get-HardslateCs2PrefsPendingDiff `
                -Sensitivity $inSens `
                -Size $inSize `
                -Gap $inGap `
                -Thickness $inThick `
                -Color $inColor `
                -Dot $inDot `
                -Outline $inOut
            if ($plan.Changes.Count -eq 0 -and $plan.Existed) {
                Write-HardslateLiteLog -Level 'NO-OP' -Message "hardslate_prefs.cfg already matches entered values; nothing to write." -Sink $appendConsole
                return
            }
            $summaryPairs = @($plan.Changes | ForEach-Object {
                $k = ([string]$_.Target -replace '^.*\[([^\]]+)\]$', '$1')
                ("{0}: {1} -> {2}" -f $k, $_.Before, $_.After)
            })
            $diffPreviewText = ("Write {0} change(s) to hardslate_prefs.cfg ONLY (autoexec.cfg & Steam VCFG untouched; verified snapshot saved first)? [{1}]" -f $plan.Changes.Count, ($summaryPairs -join ', '))
            & $showConfirmBanner $diffPreviewText "CONFIRM & SAVE" {
                if (-not (& $guardCs2NotRunning)) { return }
                & $invokeBusyAction {
                    Update-HardslateCs2CrosshairAndSens `
                        -Sensitivity $inSens `
                        -Size $inSize `
                        -Gap $inGap `
                        -Thickness $inThick `
                        -Color $inColor `
                        -Dot $inDot `
                        -Outline $inOut `
                        -Confirmed $true `
                        -LogSink $appendConsole
                    & $refreshCs2PrefsUi
                    $null = & $refreshRollbackReceiptUi
                    $null = & $runAuditToUi
                }
            }.GetNewClosure()
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnShortcut'].Add_Click({
        try {
            $null = Install-HardslateDesktopShortcut -RunnerScriptPath $state.RunnerPath -LogSink $appendConsole
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $invokeRollbackWithTarget = {
        param([string]$RollbackTarget)
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        if (-not (Test-HardslateLiteAdmin)) {
            & $showConfirmBanner "Administrator privileges are required to restore pre-enforcement system settings." "ELEVATE NOW" $triggerAdminRelaunch
            return
        }
        $rbkLabel = if ($RollbackTarget -eq 'Latest') { "latest pre-mutation snapshot" } else { "immutable pre-HARDSLATE golden original snapshot" }
        & $showConfirmBanner ("Restore {0} (Windows registry, mouse, PCIe/NIC, CoreAudio formats/roles, power plans, Defender exclusions, and verbatim CS2 files)?" -f $rbkLabel) "CONFIRM ROLLBACK" {
            if (-not (& $guardCs2NotRunning)) { return }
            $ui['ModalReceipt'].Visibility = 'Collapsed'
            & $setLogDrawerOpen $true
            & $invokeBusyAction {
                Restore-HardslatePreApplyBackup -Target $RollbackTarget -LogSink $appendConsole
                $null = & $runAuditToUi
                $null = & $refreshRollbackReceiptUi
                & $refreshCs2PrefsUi
            }
        }.GetNewClosure()
    }

    $ui['BtnChangeReceipt'].Add_Click({
        $null = & $refreshRollbackReceiptUi
        $ui['ModalReceipt'].Visibility = 'Visible'
    })
    $ui['BtnCloseReceiptModal'].Add_Click({ $ui['ModalReceipt'].Visibility = 'Collapsed' })
    $ui['BackdropReceipt'].Add_MouseLeftButtonDown({ $ui['ModalReceipt'].Visibility = 'Collapsed' })
    $ui['BtnOpenReceiptNotepad'].Add_Click({
        $stR = Get-HardslateRollbackStatus
        if ($stR.HasReceipt -and [System.IO.File]::Exists($stR.ReceiptPath)) {
            try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $stR.ReceiptPath) } catch {}
        }
    })
    $ui['BtnRollbackLatest'].Add_Click({ & $invokeRollbackWithTarget 'Latest' })
    $ui['BtnRollbackGolden'].Add_Click({ & $invokeRollbackWithTarget 'Golden' })
    $ui['BtnRollback'].Add_Click({ & $invokeRollbackWithTarget 'Golden' })

    $win.Add_Closed({
        try { $benchTimer.Stop() } catch {}
    })

    $null = $win.ShowDialog()
}

function Invoke-HardslateLiteMain {
    param(
        [string]$ProfilePath = "",
        [switch]$ExportIntake,
        [string]$RigTag = "",
        [string]$IntakeOutputPath = "",
        [switch]$AuditOnly,
        [switch]$ApplyBaseline,
        [switch]$EnterMatch,
        [switch]$ExitMatch,
        [switch]$ToggleMatchMode,
        [switch]$InstallShortcuts,
        [switch]$ValidateUi,
        [switch]$WhatIfSwitch,
        [string]$SelfScriptText = ""
    )

    $null = Initialize-HardslateLiteLog -Component "HardslateLite"
    $cachedRunner = Ensure-HardslateCachedRunner -SelfScriptText $SelfScriptText

    if ($ExportIntake) {
        $null = Export-HardslateLiteIntake -RigTag $RigTag -OutputPath $IntakeOutputPath
        return
    }

    $prof = Get-ActiveOrAutoHardslateProfile -ExplicitProfilePath $ProfilePath

    if ($AuditOnly) {
        $snap = Invoke-HardslateLiteAudit -Profile $prof
        Write-Host ""
        Write-Host ("================ HARDSLATE 8-BRANCH AUDIT ({0} ms | {1}) ================" -f $snap.ElapsedMs, $snap.Codename) -ForegroundColor DarkYellow
        foreach ($c in $snap.Checks) {
            $col = switch ($c.Status) { 'PASS' { 'Green' } 'WARN' { 'Yellow' } 'FAIL' { 'Red' } default { 'Gray' } }
            Write-Host ("[{0,-4}] [{1,-9}] {2,-36} | {3}" -f $c.Status, $c.Domain, $c.Check, $c.Detail) -ForegroundColor $col
        }
        Write-Host ("SUMMARY: PASS={0} | WARN={1} | FAIL={2} | INFO={3}" -f $snap.PassCount, $snap.WarnCount, $snap.FailCount, $snap.InfoCount) -ForegroundColor DarkYellow
        return
    }

    if ($ApplyBaseline) {
        Invoke-HardslateLiteEnforce -Profile $prof -WhatIf ([bool]$WhatIfSwitch)
        return
    }

    if ($EnterMatch) {
        Enter-HardslateMatchMode -Profile $prof -WhatIf ([bool]$WhatIfSwitch)
        return
    }

    if ($ExitMatch) {
        Exit-HardslateMatchMode -WhatIf ([bool]$WhatIfSwitch)
        return
    }

    if ($ToggleMatchMode) {
        Invoke-HardslateToggleMatchMode -Profile $prof
        return
    }

    if ($InstallShortcuts) {
        $null = Install-HardslateDesktopShortcut -RunnerScriptPath $cachedRunner
        return
    }

    if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne [System.Threading.ApartmentState]::STA) {
        $psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        if ($ValidateUi) {
            $valArgs = @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $cachedRunner, '-ValidateUi')
            if (-not [string]::IsNullOrWhiteSpace($ProfilePath)) {
                $valArgs += @('-ProfilePath', $ProfilePath)
            }
            $out = & $psExe @valArgs 2>&1
            $out | ForEach-Object { Write-Host $_ }
            if ($LASTEXITCODE -ne 0) { throw ("STA -ValidateUi exited with code {0}" -f $LASTEXITCODE) }
            return
        }
        $extra = ""
        if (-not [string]::IsNullOrWhiteSpace($ProfilePath)) { $extra = (" -ProfilePath `"{0}`"" -f $ProfilePath) }
        Start-Process -FilePath $psExe -WindowStyle Hidden -ArgumentList ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"{1}" -f $cachedRunner, $extra)
        return
    }

    Start-HardslateLiteWpfDeck -InitialProfilePath $ProfilePath -CachedRunnerPath $cachedRunner -ValidateUiOnly ([bool]$ValidateUi)
}


# ============================================================================
# ENTRYPOINT EXECUTION
# ============================================================================
Invoke-HardslateLiteMain `
    -ProfilePath $ProfilePath `
    -ExportIntake:$ExportIntake `
    -RigTag $RigTag `
    -IntakeOutputPath $IntakeOutputPath `
    -AuditOnly:$AuditOnly `
    -ApplyBaseline:$ApplyBaseline `
    -EnterMatch:$EnterMatch `
    -ExitMatch:$ExitMatch `
    -ToggleMatchMode:$ToggleMatchMode `
    -InstallShortcuts:$InstallShortcuts `
    -ValidateUi:$ValidateUi `
    -WhatIfSwitch:$WhatIfSwitch `
    -SelfScriptText $script:HardslateSelfScriptText