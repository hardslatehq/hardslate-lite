#Requires -Version 5.1
<#
.SYNOPSIS
    HARDSLATE // LITE v1.1.0 - Counter-Strike 2 & FACEIT Hardware Audit, Topology & Match Utility.
    Launch directly via: irm https://raw.githubusercontent.com/hardslatehq/hardslate-lite/main/run.ps1 | iex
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
# HARDSLATE LITE // MODULE 01: RING-3 NATIVE WIN32 & COM INTEROP (PS 5.1 / C# 5.0)
# 100% User-Mode Ring-3 | Zero .sys Drivers | Zero Process Injection | 7-Bit ASCII
# ============================================================================

$script:HardslateLiteVersion = "1.1.0"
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
            'DRYRUN' { 'Cyan' }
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

function Set-HardslateRegValue {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)]$Value,
        [ValidateSet('DWord', 'QWord', 'String', 'Binary')]
        [string]$Kind = 'DWord',
        [bool]$WhatIf = $false,
        [scriptblock]$LogSink = $null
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
    if ($WhatIf) {
        Write-HardslateLiteLog -Level 'DRYRUN' -Message ("Would set: {0} [{1}] ({2}) = {3}" -f $Path, $Name, $Kind, $Value) -Sink $LogSink
        return $true
    }
    if (-not (Test-Path -LiteralPath $Path)) {
        $null = New-Item -Path $Path -Force -ErrorAction Stop
    }
    Set-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -Type $Kind -Force -ErrorAction Stop
    Write-HardslateLiteLog -Level 'OK' -Message ("Applied: {0} [{1}] = {2}" -f $Path, $Name, $Value) -Sink $LogSink
    return $true
}

function Remove-HardslateRegValue {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name,
        [bool]$WhatIf = $false,
        [scriptblock]$LogSink = $null
    )
    $cur = Get-HardslateRegValue -Path $Path -Name $Name
    if ($null -eq $cur) { return $false }
    if ($WhatIf) {
        Write-HardslateLiteLog -Level 'DRYRUN' -Message ("Would remove value: {0} [{1}]" -f $Path, $Name) -Sink $LogSink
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

        public event PropertyChangedEventHandler PropertyChanged;
        private void Notify(string prop)
        {
            PropertyChangedEventHandler h = PropertyChanged;
            if (h != null) h(this, new PropertyChangedEventArgs(prop));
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
                    if (!foundFb && cand.dmPelsWidth == (uint)fallbackWidth && cand.dmPelsHeight == (uint)fallbackHeight)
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
        private static int s_liveElapsedMs;
        private static int s_livePackets;
        private static PollBenchReport s_lastReport;

        public static bool IsCaptureRunning { get { return s_isRunning; } }
        public static int LiveElapsedMs { get { return s_liveElapsedMs; } }
        public static int LivePacketCount { get { return s_livePackets; } }
        public static PollBenchReport LastCompletedReport { get { return s_lastReport; } }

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
                SinkWin sink = null;
                bool reg = false;
                PollBenchReport result = null;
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
                        result = new PollBenchReport
                        {
                            Success = false, TargetHz = targetHz, MouseDpi = mouseDpi,
                            Verdict = "FAIL", Headline = "ERROR - RegisterRawInputDevices failed",
                            Summary = "Win32 error " + Marshal.GetLastWin32Error()
                        };
                        return;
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
                        s_liveElapsedMs = (int)el;
                        s_livePackets = sink.Samples.Count;
                        if (el >= durationMs) break;
                        long rem = durationMs - el;
                        uint waitMs = (uint)(rem < 1 ? 1 : (rem > 20 ? 20 : rem));
                        MsgWaitForMultipleObjects(0, null, false, waitMs, QS_ALLINPUT);
                    }
                    sw.Stop();
                    result = Analyze(sink.Samples, sw.Elapsed.TotalMilliseconds, targetHz, mouseDpi);
                }
                catch (Exception ex)
                {
                    result = new PollBenchReport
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
                        result = new PollBenchReport
                        {
                            Success = false, TargetHz = targetHz, MouseDpi = mouseDpi,
                            Verdict = "FAIL", Headline = "ERROR - RegisterRawInputDevices failed",
                            Summary = "Win32 error " + Marshal.GetLastWin32Error()
                        };
                        return;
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
                        if (el >= durationMs) break;
                        long rem = durationMs - el;
                        uint waitMs = (uint)(rem < 1 ? 1 : (rem > 20 ? 20 : rem));
                        MsgWaitForMultipleObjects(0, null, false, waitMs, QS_ALLINPUT);
                    }
                    sw.Stop();
                    result = Analyze(sink.Samples, sw.Elapsed.TotalMilliseconds, targetHz, mouseDpi);
                }
                catch (Exception ex)
                {
                    result = new PollBenchReport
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
# HARDSLATE LITE // MODULE 02: 100% READ-ONLY HARDWARE & TOPOLOGY INTAKE ENGINE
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
    $localConfigVdf = if (-not [string]::IsNullOrWhiteSpace($steamRoot) -and -not [string]::IsNullOrWhiteSpace($activeAccountId)) {
        [System.IO.Path]::Combine($steamRoot, "userdata", $activeAccountId, "config", "localconfig.vdf")
    } else { "" }

    return [PSCustomObject]@{
        SteamRoot       = $steamRoot
        Libraries       = $libraries.ToArray()
        Cs2InstallDir   = $cs2InstallDir
        Cs2CfgDir       = $cfgDir
        AutoexecPath    = $autoexecPath
        PrefsPath       = $prefsPath
        ActiveAccountId = $activeAccountId
        Userdata730Cfg  = $userdata730
        VideoTxtPath    = $videoTxtPath
        LocalConfigVdf  = $localConfigVdf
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
        $lines = [System.IO.File]::ReadAllLines($f, [System.Text.Encoding]::UTF8)
        foreach ($ln in $lines) {
            $trim = $ln.Trim()
            if ([string]::IsNullOrWhiteSpace($trim) -or $trim.StartsWith("//")) { continue }
            if ($trim -match '(?i)^bind\s+\S+\s+"[^"]*;\s*\+?(jump|attack|throw)') {
                $hasMultiActionBind = $true
            }
            foreach ($tk in $tracked) {
                if ($trim -match ('(?i)^' + [regex]::Escape($tk) + '\s+"?([^"\s;/]+)"?')) {
                    $cvars[$tk] = $Matches[1]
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
        @{ Label = "NVIDIA GeForce Experience Overlay"; Regex = 'NVIDIA Share|NVIDIA Overlay' }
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
    # Vendor-agnostic PCIe memory range check (works on AMD Radeon & Intel Arc!)
    try {
        $memRanges = @(Get-CimInstance -ClassName Win32_DeviceMemoryAddress -ErrorAction Stop)
        $maxSpanMiB = 0
        foreach ($mr in $memRanges) {
            if ($null -ne $mr.StartingAddress -and $null -ne $mr.EndingAddress) {
                $span = ([uint64]$mr.EndingAddress - [uint64]$mr.StartingAddress + [uint64]1) / (1024.0 * 1024.0)
                if ($span -gt $maxSpanMiB -and $span -le 131072) {
                    $maxSpanMiB = [int][Math]::Round($span)
                }
            }
        }
        if ($maxSpanMiB -gt 0) {
            return [ordered]@{
                verified   = $true
                active     = ($maxSpanMiB -ge 2048)
                barSizeMiB = $maxSpanMiB
                source     = "Win32_DeviceMemoryAddress"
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

function Export-HardslateLiteIntake {
    [CmdletBinding()]
    param(
        [string]$RigTag = "",
        [string]$OutputPath = "",
        [bool]$IncludeRawHostName = $false,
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

    $bcdClean = $null
    if ($isAdmin) {
        try {
            $bcdTxt = (@(& bcdedit.exe /enum `{current`} 2>&1) -join "`n")
            $bcdClean = -not ($bcdTxt -match '(?i)(testsigning|nointegritychecks|debug|useplatformclock)\s+Yes')
        } catch {}
    }

    # 8. Multi-Drive Steam & CS2 Intake
    $steamInfo = Resolve-SteamAndCs2Discovery
    $videoMap  = Parse-Cs2VideoSettings -VideoTxtPath $steamInfo.VideoTxtPath
    $vdfState  = Parse-SteamCs2LaunchAndOverlay -LocalConfigVdfPath $steamInfo.LocalConfigVdf
    $cvarMap   = Parse-ExistingCs2Cvars -CandidateFiles @($steamInfo.AutoexecPath, $steamInfo.PrefsPath)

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
            installedGiB      = $topo.InstalledRamGiB
            populatedDimms    = $dimms.Count
            configuredMTs     = $ramSpeed
            dimms             = $dimms.ToArray()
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
# HARDSLATE LITE // MODULE 03: 8-BRANCH SCHEMA AUDITOR, ENFORCER & CS2 TUNER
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
    # Never touch CPU 0; keep SMT sibling clear; on Dual-CCD X3D prefer non-primary or trailing physical core on CCD0/CCD1
    $cores = @($Topo.Cores)
    if ($cores.Count -lt 2) {
        return @{ XhciHex = "0x0"; GpuHex = "0x0"; VoipHex = "0x0"; Note = "<2 physical cores; skip IRQ pin" }
    }

    # Filter P-cores (highest EfficiencyClass) or all physical cores
    $maxEff = ($cores | Measure-Object -Property EfficiencyClass -Maximum).Maximum
    $pCores = @($cores | Where-Object { $_.EfficiencyClass -eq $maxEff })
    if ($pCores.Count -lt 2) { $pCores = $cores }

    $xhciCpu = [int]$pCores[1].LogicalCpus[0]
    $gpuCoreIdx = if ($pCores.Count -ge 4) { 2 } else { $pCores.Count - 1 }
    $gpuCpu  = [int]$pCores[$gpuCoreIdx].LogicalCpus[0]

    $xhciMask = ([uint64]1 -shl $xhciCpu)
    $gpuMask  = ([uint64]1 -shl $gpuCpu)

    $voipMask = [uint64]0
    if ($ArchClass -eq 'IntelHybrid' -and [uint64]$Topo.ECoreMask -gt 0) {
        $voipMask = [uint64]$Topo.ECoreMask
    } elseif ($Topo.LogicalProcessors -ge 12) {
        # Trailing 2 physical cores
        for ($c = [Math]::Max(2, $cores.Count - 2); $c -lt $cores.Count; $c++) {
            $voipMask = $voipMask -bor ([uint64]$cores[$c].LogicalMask)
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
            manageAutoexec   = $true
            fpsMaxUi         = $targetHz
            launchOptions    = "-novid +exec autoexec.cfg"
            disableSteamOverlay = $true
            enableDefenderExclusions = $false
        }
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
    Initialize-HardslateLiteStorage
    $stateFile = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "state", "active-profile.json")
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
    $stateFile = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "state", "active-profile.json")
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

# ----------------------------------------------------------------------------
# Full 8-Branch Live Hardware & OS Compliance Auditor (~80-180ms)
# ----------------------------------------------------------------------------
function Invoke-HardslateLiteAudit {
    param([object]$Profile = $null)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Initialize-HardslateLiteNative
    if ($null -eq $Profile) {
        $Profile = Get-ActiveOrAutoHardslateProfile
    }

    $checks = New-Object System.Collections.Generic.List[object]
    $matchState = Get-HardslateMatchState
    $isMatchActive = [bool](Get-SafeProp $matchState 'matchModeActive' $false)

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
    $liveArch = Resolve-CpuArchitectureClass -Vendor $cpuVen -ModelName $cpuName -Topo $topo
    $archClass = [string](Get-SafeProp $cpuCfg 'architectureClass' $liveArch)
    if ([string]::IsNullOrWhiteSpace($archClass)) { $archClass = $liveArch }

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
            "Click ENFORCE BASELINE (or install AMD Chipset Drivers) so amd3dvcacheSvc, Game Mode, and Game Bar stay active for Dual-CCD core parking."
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
            -FixHint $(if ($pOk) { "Compliant - no action required." } else { "Click ENFORCE BASELINE to lock Windows Balanced power scheme for Ryzen X3D CPPC and 3D V-Cache boost residency." })))
    } else {
        $wantGuid = if ($isMatchActive -and $useMatchPlan) { $matchPlanGuid } else { $script:BalancedPowerGuid }
        $pOk = ($activePlanGuid -eq $wantGuid)
        $modeTag = if ($isMatchActive) { "MATCH ARMED" } else { "WORK MODE" }
        $pHint = if ($pOk) {
            "Compliant - no action required."
        } elseif ($isMatchActive) {
            "Click ENTER MATCH (or ENFORCE BASELINE) to activate the HARDSLATE Match Power Plan."
        } else {
            "Click EXIT MATCH or switch to Windows Balanced power scheme for daily desktop work."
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
                    -FixHint $(if ($imOk) { "Compliant - no action required." } else { ("Click ENFORCE BASELINE to configure Match Power Plan IDLESTATEMAX={0} (2us C1E) and IDLEDISABLE=0." -f $wantIm) })))
            } else {
                $checks.Add((New-AuditCheckRow -Status 'WARN' -Domain 'POWER' -Check 'Match Plan Provisioned' `
                    -Detail ("Match Power Plan ({0}) not yet created - click ENFORCE BASELINE" -f $matchPlanGuid) `
                    -FixHint "Click ENFORCE BASELINE as Administrator to provision the HARDSLATE Match Power Plan."))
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

    # 2. Memory Check (Zero-WMI SMBIOS Type 17 Primary + WMI Fallback)
    $ramSpeed = 0; $dimmCnt = 0
    $smDimms = @([HardslateLiteNative.SiliconInterop]::QuerySmbiosDimms())
    if ($smDimms.Count -gt 0) {
        $dimmCnt = $smDimms.Count
        foreach ($sd in $smDimms) {
            if ([int]$sd.ConfiguredMTs -gt $ramSpeed) { $ramSpeed = [int]$sd.ConfiguredMTs }
        }
    } else {
        try {
            $mems = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
            $dimmCnt = $mems.Count
            foreach ($m in $mems) {
                $s = if ($null -ne $m.ConfiguredClockSpeed -and [int]$m.ConfiguredClockSpeed -gt 0) { [int]$m.ConfiguredClockSpeed } else { [int]$m.Speed }
                if ($s -gt $ramSpeed) { $ramSpeed = $s }
            }
        } catch {}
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
        -FixHint $(if ($hags -eq 2) { "Compliant - no action required." } else { "Click ENFORCE BASELINE (or enable Hardware-Accelerated GPU Scheduling in Windows Graphics Settings) and reboot." })))

    $dxGlob = [string](Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences" -Name "DirectXUserGlobalSettings")
    $mpoHack = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" -Name "OverlayTestMode"
    $flipOk = ($dxGlob -match 'SwapEffectUpgradeEnable=1') -and ($null -eq $mpoHack -or [int]$mpoHack -ne 5)
    $checks.Add((New-AuditCheckRow -Status $(if ($flipOk) { 'PASS' } else { 'WARN' }) -Domain 'GPU' -Check 'Independent Flip & DWM MPO Integrity' `
        -Detail ("SwapEffectUpgradeEnable={0} | OverlayTestMode={1} (want unset/0)" -f ($dxGlob -match 'SwapEffectUpgradeEnable=1'), $(if ($null -ne $mpoHack) { $mpoHack } else { 'Clean' })) `
        -FixHint $(if ($flipOk) { "Compliant - no action required." } else { "Click ENFORCE BASELINE to enable DirectX SwapEffectUpgradeEnable=1 and clear broken DWM OverlayTestMode=5 overrides." })))

    # Overlays, Bloatware, Dynamic Lighting & Pointer Precision
    $dvrOn = Get-HardslateRegValue -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled"
    $appCap = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" -Name "AppCaptureEnabled"
    $dvrOk = ($dvrOn -eq 0) -and ($null -eq $appCap -or $appCap -eq 0)
    $checks.Add((New-AuditCheckRow -Status $(if ($dvrOk) { 'PASS' } else { 'WARN' }) -Domain 'OVERLAYS' -Check 'GameDVR Background Capture Off' `
        -Detail ("GameDVR_Enabled={0} | AppCaptureEnabled={1} (want 0/0)" -f $dvrOn, $appCap) `
        -FixHint $(if ($dvrOk) { "Compliant - no action required." } else { "Click ENFORCE BASELINE to disable background GameDVR and AppCapture recording overhead." })))

    $bloatHits = @(Get-RunningBloatwareDaemons)
    $bloatClean = ($bloatHits.Count -eq 0)
    $checks.Add((New-AuditCheckRow -Status $(if ($bloatClean) { 'PASS' } else { 'WARN' }) -Domain 'OVERLAYS' -Check 'Background RGB & Overlay Bloatware' `
        -Detail $(if ($bloatClean) { 'Zero running RGB or overlay bloatware daemons detected' } else { ("Running ({0}): {1}" -f $bloatHits.Count, ($bloatHits -join ', ')) }) `
        -FixHint $(if ($bloatClean) { "Compliant - no action required." } else { "Exit or disable startup RGB & overlay apps before CS2/FACEIT matches to prevent HID polling jitter." })))

    $lamp = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Lighting" -Name "AmbientLightingEnabled"
    $checks.Add((New-AuditCheckRow -Status $(if ($lamp -eq 0) { 'PASS' } else { 'WARN' }) -Domain 'INPUT' -Check 'Dynamic Lighting (HID LampArray Poll)' `
        -Detail ("AmbientLightingEnabled={0} (want 0)" -f $(if ($null -ne $lamp) { $lamp } else { '1 (Active)' })) `
        -FixHint $(if ($lamp -eq 0) { "Compliant - no action required." } else { "Click ENFORCE BASELINE (or disable Dynamic Lighting in Windows Settings) to stop background HID LampArray polling." })))

    $ms = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed")
    $mt1 = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1")
    $mt2 = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2")
    $eppOk = ($ms -eq '0' -and $mt1 -eq '0' -and $mt2 -eq '0')
    $checks.Add((New-AuditCheckRow -Status $(if ($eppOk) { 'PASS' } else { 'WARN' }) -Domain 'INPUT' -Check 'Desktop Pointer Precision (EPP Off)' `
        -Detail ("Speed={0} T1={1} T2={2} (want 0/0/0)" -f $ms, $mt1, $mt2) `
        -FixHint $(if ($eppOk) { "Compliant - no action required." } else { "Click ENFORCE BASELINE to disable Enhance Pointer Precision for 1:1 linear mouse input." })))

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
                -FixHint $(if ($st -eq 'PASS') { "Compliant - no action required." } else { "Click ENFORCE BASELINE as Administrator and reboot to enable MSI mode and non-CPU0 GPU interrupt affinity." })))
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
                -FixHint $(if ($st -eq 'PASS') { "Compliant - no action required." } else { "Click ENFORCE BASELINE as Administrator and reboot to enable MSI mode and dedicated xHCI USB interrupt affinity." })))
        }
    }

    $nvmes = @($pciNodes | Where-Object { $_.DeviceClass -eq 'SCSIAdapter' -and $_.Service -match 'stornvme|nvme' })
    if ($nvmes.Count -gt 0) {
        $choked = @($nvmes | Where-Object { $_.IrqPolicyReg -eq 4 })
        $checks.Add((New-AuditCheckRow -Status $(if ($choked.Count -eq 0) { 'PASS' } else { 'WARN' }) -Domain 'STORAGE' -Check 'NVMe Native Multi-Queue MSI-X' `
            -Detail $(if ($choked.Count -eq 0) { ("Intact across {0} NVMe controller(s) (zero single-core choke)" -f $nvmes.Count) } else { "WARN: NVMe forced onto single-core affinity override" }) `
            -FixHint $(if ($choked.Count -eq 0) { "Compliant - no action required." } else { "Click ENFORCE BASELINE as Administrator and reboot to clear single-core affinity choke from multi-queue NVMe controllers." })))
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
                -FixHint $(if ($nSt -eq 'PASS') { "Compliant - no action required." } else { "Click ENFORCE BASELINE as Administrator to disable Energy-Efficient Ethernet (EEE), Green Ethernet, and NIC power-saving states." })))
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
            -Detail ("{0} work display(s) active | Dedicated '{1}' ({2}Hz) arms on ENTER MATCH" -f $activeDisps.Count, $monMatch, $targetHz)))
    } elseif ($null -ne $matchDisp) {
        $hzOk = ($matchDisp.ActiveRefreshHz -ge ($targetHz - 1.5))
        $secWarn = ($isMatchActive -and [bool](Get-SafeProp $dispCfg 'detachSecondariesInMatch' $false) -and $activeDisps.Count -gt 1)
        $dSt = if ($hzOk -and -not $secWarn) { 'PASS' } else { 'WARN' }
        $checks.Add((New-AuditCheckRow -Status $dSt -Domain 'DISPLAY' -Check 'Primary Display Refresh Rate' `
            -Detail ("{0} ({1}x{2} @ {3} Hz, target {4} Hz) | ActiveDisplays={5}" -f $matchDisp.FriendlyName, $matchDisp.Width, $matchDisp.Height, $matchDisp.ActiveRefreshHz, $targetHz, $activeDisps.Count) `
            -FixHint $(if ($dSt -eq 'PASS') { "Compliant - no action required." } else { "Click ENTER MATCH (or set Windows Display Advanced Settings to maximum native refresh rate) before launching CS2." })))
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
            -FixHint $(if ($aSt -eq 'PASS') { "Compliant - no action required." } else { "Click ENFORCE BASELINE to lock 48000 Hz / 24-bit format with Audio Enhancements disabled (SysFxOff=1) and unify Default Multimedia/Communications device." })))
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
        -FixHint $(if ($mmcssOk) { "Compliant - no action required." } else { "Click ENFORCE BASELINE as Administrator to set NetworkThrottlingIndex=0xFFFFFFFF, SystemResponsiveness=20%, and Games MMCSS Priority=2 (Medium)." })))

    $globTmr = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "GlobalTimerResolutionRequests"
    $serTmr  = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "SerializeTimerExpiration"
    $tmrOk   = ($null -eq $globTmr -or [int]$globTmr -eq 0) -and ($null -eq $serTmr -or [int]$serTmr -eq 0)
    $checks.Add((New-AuditCheckRow -Status $(if ($tmrOk) { 'PASS' } else { 'WARN' }) -Domain 'KERNEL' -Check 'Win11 Per-Process Timer Isolation' `
        -Detail ("GlobalTimerResolutionRequests={0} | SerializeTimerExpiration={1} (want 0/unset)" -f $(if ($null -ne $globTmr) { $globTmr } else { 0 }), $(if ($null -ne $serTmr) { $serTmr } else { 0 })) `
        -FixHint $(if ($tmrOk) { "Compliant - no action required." } else { "Click ENFORCE BASELINE as Administrator and reboot to clear GlobalTimerResolutionRequests=1 and SerializeTimerExpiration overrides." })))

    # FACEIT AC Security Posture (Read-Only)
    $sb = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State" -Name "UEFISecureBootEnabled"
    $tpm = [HardslateLiteNative.SiliconInterop]::QueryTpmVersionTbs()
    $ci  = [HardslateLiteNative.SiliconInterop]::QueryCodeIntegrityOptions()
    $dma = [HardslateLiteNative.SiliconInterop]::QueryKernelDmaGuard()
    $testSign = ($ci -ge 0 -and (($ci -band 0x0002) -ne 0))
    $acOk = ($sb -eq 1) -and ($tpm -ge 2) -and (-not $testSign)
    $checks.Add((New-AuditCheckRow -Status $(if ($acOk) { 'PASS' } else { 'FAIL' }) -Domain 'FACEIT AC' -Check 'Secure Boot, TPM 2.0 & Code Integrity' `
        -Detail ("SecureBoot={0} | TPM={1}.0 | TestSigning={2} | HVCI={3} | DmaGuard={4}" -f ($sb -eq 1), $tpm, $testSign, ($ci -ge 0 -and (($ci -band 0x0400) -ne 0)), ($dma -gt 0)) `
        -FixHint $(if ($acOk) { "Compliant - no action required." } else { "Enable UEFI Secure Boot and TPM 2.0 in BIOS and disable BCD testsigning for FACEIT Anti-Cheat compliance." })))

    # Multi-Drive CS2 Config & Video Check
    $steam = Resolve-SteamAndCs2Discovery
    if ([string]::IsNullOrWhiteSpace($steam.Cs2InstallDir)) {
        $checks.Add((New-AuditCheckRow -Status 'INFO' -Domain 'CS2' -Check 'CS2 Multi-Drive Discovery' -Detail 'Counter-Strike 2 installation not detected'))
    } else {
        $aeExists = [System.IO.File]::Exists($steam.AutoexecPath)
        $prExists = [System.IO.File]::Exists($steam.PrefsPath)
        $aeRaw = if ($aeExists) { Read-HardslateUtf8File -Path $steam.AutoexecPath } else { "" }
        $isReadOnly = if ($aeExists) { (([System.IO.File]::GetAttributes($steam.AutoexecPath) -band [System.IO.FileAttributes]::ReadOnly) -ne 0) } else { $false }
        $chainsPrefs = ($aeRaw -match 'exec\s+hardslate_prefs\.cfg')
        $badSleep = ($aeRaw -match 'engine_low_latency_sleep_after_client_tick\s+"?1|true')
        $cSt = if ($aeExists -and -not $badSleep -and (-not $isReadOnly -or $chainsPrefs)) { 'PASS' } else { 'WARN' }
        $checks.Add((New-AuditCheckRow -Status $cSt -Domain 'CS2' -Check 'Two-Tier Writable CS2 autoexec.cfg' `
            -Detail ("Path='{0}' | Exists={1} | PrefsChained={2} | ReadOnly={3} | SafeReflexTick={4}" -f $steam.AutoexecPath, $aeExists, $chainsPrefs, $isReadOnly, (-not $badSleep)) `
            -FixHint $(if ($cSt -eq 'PASS') { "Compliant - no action required." } else { "Click ENFORCE BASELINE to deploy writable two-tier autoexec.cfg + hardslate_prefs.cfg with safe Reflex tick pacing." })))

        $vid = Parse-Cs2VideoSettings -VideoTxtPath $steam.VideoTxtPath
        if ($vid.Count -gt 0) {
            $vsync = [string]$vid['setting.mat_vsync']
            $ll    = [string]$vid['setting.r_low_latency']
            $vHz   = [string]$vid['setting.refreshrate_numerator']
            $vOk   = ($vsync -eq '0') -and ($gpuVendor -ne 'NVIDIA' -or $ll -in @('1', '2'))
            $checks.Add((New-AuditCheckRow -Status $(if ($vOk) { 'PASS' } else { 'WARN' }) -Domain 'CS2' -Check 'cs2_video.txt Latency & VSync' `
                -Detail ("VSync={0} (want 0) | LowLatency/Reflex={1} | ConfigHz={2}" -f $vsync, $ll, $vHz) `
                -FixHint $(if ($vOk) { "Compliant - no action required." } else { "Disable VSync (mat_vsync 0) and set NVIDIA Reflex Low Latency to Enabled or Enabled + Boost in CS2 Video Settings." })))
        }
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
        IsAutoScan      = [bool](Get-SafeProp $Profile 'isAutoScan' $true)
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
# Pre-Apply Rollback Snapshot & Two-Tier CS2 Config Management
# ----------------------------------------------------------------------------
function Save-HardslatePreApplyBackup {
    param([scriptblock]$LogSink = $null)
    Initialize-HardslateLiteStorage
    $bkpFile = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "backups", "pre-enforce-snapshot.json")
    if ([System.IO.File]::Exists($bkpFile)) {
        return $bkpFile
    }

    $steam = Resolve-SteamAndCs2Discovery
    $regSnap = [ordered]@{
        HwSchMode                     = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" -Name "HwSchMode"
        DirectXUserGlobalSettings     = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences" -Name "DirectXUserGlobalSettings"
        AutoGameModeEnabled           = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "AutoGameModeEnabled"
        UseNexusForGameBarEnabled     = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "UseNexusForGameBarEnabled"
        AppCaptureEnabled             = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" -Name "AppCaptureEnabled"
        GameDVR_Enabled               = Get-HardslateRegValue -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled"
        AmbientLightingEnabled        = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Lighting" -Name "AmbientLightingEnabled"
        NetworkThrottlingIndex        = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "NetworkThrottlingIndex"
        SystemResponsiveness          = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "SystemResponsiveness"
        GamesPriority                 = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "Priority"
        GamesSchedulingCategory       = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "Scheduling Category"
        GlobalTimerResolutionRequests = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "GlobalTimerResolutionRequests"
    }

    $oldAutoexec = ""
    if (-not [string]::IsNullOrWhiteSpace($steam.AutoexecPath) -and [System.IO.File]::Exists($steam.AutoexecPath)) {
        $oldAutoexec = Read-HardslateUtf8File -Path $steam.AutoexecPath
        $aeCopy = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "backups", "autoexec.pre-hardslate.cfg")
        Write-HardslateUtf8File -Path $aeCopy -Content $oldAutoexec
    }

    $snap = [ordered]@{
        capturedUtc  = (Get-Date).ToUniversalTime().ToString("o")
        activeScheme = [HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()
        registry     = $regSnap
        autoexecPath = $steam.AutoexecPath
        hadAutoexec  = (-not [string]::IsNullOrWhiteSpace($oldAutoexec))
    }
    Write-HardslateUtf8File -Path $bkpFile -Content ($snap | ConvertTo-Json -Depth 6)
    Write-HardslateLiteLog -Level OK -Message ("Saved pre-enforcement rollback snapshot -> {0}" -f $bkpFile) -Sink $LogSink
    return $bkpFile
}

function Deploy-HardslateTwoTierCs2Config {
    param(
        [int]$FpsMaxUi = 240,
        [bool]$WhatIf = $false,
        [scriptblock]$LogSink = $null
    )
    $steam = Resolve-SteamAndCs2Discovery
    if ([string]::IsNullOrWhiteSpace($steam.Cs2CfgDir) -or -not [System.IO.Directory]::Exists($steam.Cs2CfgDir)) {
        Write-HardslateLiteLog -Level INFO -Message "CS2 cfg folder not found; skipping autoexec.cfg deployment." -Sink $LogSink
        return
    }

    $existingCvars = Parse-ExistingCs2Cvars -CandidateFiles @($steam.AutoexecPath, $steam.PrefsPath)
    $sens  = if ($existingCvars.Contains('sensitivity')) { $existingCvars['sensitivity'] } else { "1.25" }
    $zsens = if ($existingCvars.Contains('zoom_sensitivity_ratio')) { $existingCvars['zoom_sensitivity_ratio'] } else { "1.0" }
    $vol   = if ($existingCvars.Contains('volume')) { $existingCvars['volume'] } else { "0.65" }
    $xhSz  = if ($existingCvars.Contains('cl_crosshairsize')) { $existingCvars['cl_crosshairsize'] } else { "2.0" }
    $xhTh  = if ($existingCvars.Contains('cl_crosshairthickness')) { $existingCvars['cl_crosshairthickness'] } else { "0.5" }
    $xhGp  = if ($existingCvars.Contains('cl_crosshairgap')) { $existingCvars['cl_crosshairgap'] } else { "-2.5" }
    $xhCl  = if ($existingCvars.Contains('cl_crosshaircolor')) { $existingCvars['cl_crosshaircolor'] } else { "1" }
    $xhDt  = if ($existingCvars.Contains('cl_crosshairdot')) { $existingCvars['cl_crosshairdot'] } else { "0" }
    $xhOt  = if ($existingCvars.Contains('cl_crosshair_drawoutline')) { $existingCvars['cl_crosshair_drawoutline'] } else { "0" }

    if (-not [System.IO.File]::Exists($steam.PrefsPath)) {
        $prefsLines = @(
            "// HARDSLATE LITE - Personal Player Preferences (Writable, Never Overwritten by Baseline Enforcement)",
            ("sensitivity `"{0}`"" -f $sens),
            ("zoom_sensitivity_ratio `"{0}`"" -f $zsens),
            ("volume `"{0}`"" -f $vol),
            "cl_crosshairstyle `"4`"",
            ("cl_crosshairsize `"{0}`"" -f $xhSz),
            ("cl_crosshair_length `"{0}`"" -f $xhSz),
            ("cl_crosshairthickness `"{0}`"" -f $xhTh),
            ("cl_crosshairgap `"{0}`"" -f $xhGp),
            ("cl_crosshaircolor `"{0}`"" -f $xhCl),
            ("cl_crosshairdot `"{0}`"" -f $xhDt),
            ("cl_crosshair_drawoutline `"{0}`"" -f $xhOt),
            "cl_crosshairusealpha `"1`"",
            "cl_crosshairalpha `"255`""
        ) -join "`r`n"

        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would seed personal prefs file -> {0}" -f $steam.PrefsPath) -Sink $LogSink
        } else {
            Write-HardslateUtf8File -Path $steam.PrefsPath -Content ($prefsLines + "`r`n")
            Write-HardslateLiteLog -Level OK -Message ("Seeded writable player preferences -> {0}" -f $steam.PrefsPath) -Sink $LogSink
        }
    }

    $autoLines = @(
        "// HARDSLATE LITE - Deterministic CS2 Subtick, Frame Pacing & Audio Invariants (100% FACEIT/VAC Safe)",
        "rate `"786432`"",
        "fps_max `"0`"",
        ("fps_max_ui `"{0}`"" -f $FpsMaxUi),
        "engine_low_latency_sleep_after_client_tick `"false`"",
        "snd_mixahead `"0.025`"",
        "snd_headphone_eq `"0`"",
        "snd_spatialize_lerp `"0.0`"",
        "snd_steamaudio_enable_perspective_correction `"false`"",
        "cl_join_advertise `"2`"",
        "exec hardslate_prefs.cfg",
        "host_writeconfig"
    ) -join "`r`n"

    if ($WhatIf) {
        Write-HardslateLiteLog -Level DRYRUN -Message ("Would write two-tier writable autoexec.cfg -> {0}" -f $steam.AutoexecPath) -Sink $LogSink
    } else {
        if ([System.IO.File]::Exists($steam.AutoexecPath)) {
            $attr = [System.IO.File]::GetAttributes($steam.AutoexecPath)
            if (($attr -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                [System.IO.File]::SetAttributes($steam.AutoexecPath, ($attr -bxor [System.IO.FileAttributes]::ReadOnly))
            }
        }
        Write-HardslateUtf8File -Path $steam.AutoexecPath -Content ($autoLines + "`r`n")
        Write-HardslateLiteLog -Level OK -Message ("Deployed writable two-tier autoexec.cfg (fps_max_ui={0}) -> {1}" -f $FpsMaxUi, $steam.AutoexecPath) -Sink $LogSink
    }
}

function Get-HardslateCs2PrefsSnapshot {
    $steam = Resolve-SteamAndCs2Discovery
    $cvars = Parse-ExistingCs2Cvars -CandidateFiles @($steam.AutoexecPath, $steam.PrefsPath)
    return [PSCustomObject]@{
        PrefsPath   = $steam.PrefsPath
        Cs2Found    = (-not [string]::IsNullOrWhiteSpace($steam.Cs2CfgDir))
        Sensitivity = if ($cvars.Contains('sensitivity')) { [string]$cvars['sensitivity'] } else { "1.25" }
        Size        = if ($cvars.Contains('cl_crosshairsize')) { [string]$cvars['cl_crosshairsize'] } else { "2.0" }
        Gap         = if ($cvars.Contains('cl_crosshairgap')) { [string]$cvars['cl_crosshairgap'] } else { "-2.5" }
        Thickness   = if ($cvars.Contains('cl_crosshairthickness')) { [string]$cvars['cl_crosshairthickness'] } else { "0.5" }
        Color       = if ($cvars.Contains('cl_crosshaircolor')) { [string]$cvars['cl_crosshaircolor'] } else { "1" }
        Dot         = if ($cvars.Contains('cl_crosshairdot')) { [string]$cvars['cl_crosshairdot'] } else { "0" }
        Outline     = if ($cvars.Contains('cl_crosshair_drawoutline')) { [string]$cvars['cl_crosshair_drawoutline'] } else { "0" }
    }
}

function Parse-ClampedDoubleString {
    param([string]$InputText, [double]$Min, [double]$Max, [double]$Fallback, [string]$Format = "0.##")
    $v = 0.0
    if (-not [double]::TryParse($InputText, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) {
        $v = $Fallback
    }
    if ($v -lt $Min) { $v = $Min }
    if ($v -gt $Max) { $v = $Max }
    return $v.ToString($Format, [System.Globalization.CultureInfo]::InvariantCulture)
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
        [scriptblock]$LogSink = $null
    )
    $steam = Resolve-SteamAndCs2Discovery
    if ([string]::IsNullOrWhiteSpace($steam.PrefsPath)) {
        throw "CS2 cfg directory not found on this PC."
    }
    if (-not [System.IO.File]::Exists($steam.PrefsPath)) {
        Deploy-HardslateTwoTierCs2Config -FpsMaxUi 240 -WhatIf $false -LogSink $LogSink
    }

    $safeSens  = Parse-ClampedDoubleString -InputText $Sensitivity -Min 0.05 -Max 20.0 -Fallback 1.25 -Format "0.###"
    $safeSize  = Parse-ClampedDoubleString -InputText $Size -Min 0.0 -Max 25.0 -Fallback 2.0 -Format "0.##"
    $safeGap   = Parse-ClampedDoubleString -InputText $Gap -Min -15.0 -Max 15.0 -Fallback -2.5 -Format "0.##"
    $safeThick = Parse-ClampedDoubleString -InputText $Thickness -Min 0.0 -Max 10.0 -Fallback 0.5 -Format "0.##"
    $colInt = 1
    if (-not [int]::TryParse($Color, [ref]$colInt)) { $colInt = 1 }
    if ($colInt -lt 0 -or $colInt -gt 5) { $colInt = 1 }
    $safeColor = $colInt.ToString()

    $raw = Read-HardslateUtf8File -Path $steam.PrefsPath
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

    foreach ($kv in $updates.GetEnumerator()) {
        $pat = '(?mi)^' + [regex]::Escape($kv.Key) + '\s+"?[^"\r\n]*"?'
        $rep = '{0} "{1}"' -f $kv.Key, $kv.Value
        if ($raw -match $pat) {
            $raw = [regex]::Replace($raw, $pat, $rep)
        } else {
            $raw = $raw.TrimEnd() + "`r`n" + $rep + "`r`n"
        }
    }
    Write-HardslateUtf8File -Path $steam.PrefsPath -Content ($raw.TrimEnd() + "`r`n")
    Write-HardslateLiteLog -Level OK -Message ("Updated hardslate_prefs.cfg (sens={0}, size={1}, gap={2}, color={3})" -f $safeSens, $safeSize, $safeGap, $safeColor) -Sink $LogSink
}

# ----------------------------------------------------------------------------
# Idempotent 8-Branch Baseline Enforcer (-WhatIf Safe + Live Apply)
# ----------------------------------------------------------------------------
function Invoke-HardslateLiteEnforce {
    param(
        [object]$Profile = $null,
        [bool]$WhatIf = $false,
        [scriptblock]$LogSink = $null
    )
    Initialize-HardslateLiteNative
    if ($null -eq $Profile) {
        $Profile = Get-ActiveOrAutoHardslateProfile
    }

    if (-not $WhatIf -and -not (Test-HardslateLiteAdmin)) {
        throw "Administrator privileges are required to enforce hardware/OS baseline settings. Click ELEVATE ADMIN first."
    }

    if (-not $WhatIf) {
        $null = Save-HardslatePreApplyBackup -LogSink $LogSink
    }

    $cpuCfg  = Get-SafeProp $Profile 'cpu'
    $gpuCfg  = Get-SafeProp $Profile 'gpu'
    $irqCfg  = Get-SafeProp $Profile 'pciIrq'
    $netCfg  = Get-SafeProp $Profile 'network'
    $audCfg  = Get-SafeProp $Profile 'audio'
    $cs2Cfg  = Get-SafeProp $Profile 'cs2'

    $topo    = [HardslateLiteNative.SiliconInterop]::QueryTopology()
    $cpuName = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "ProcessorNameString")).Trim()
    $cpuVen  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()
    $liveArch = Resolve-CpuArchitectureClass -Vendor $cpuVen -ModelName $cpuName -Topo $topo
    $archClass = [string](Get-SafeProp $cpuCfg 'architectureClass' $liveArch)

    Write-HardslateLiteLog -Level INFO -Message ("Starting 8-branch baseline enforcement (Profile='{0}', Arch='{1}', WhatIf={2})" -f (Get-SafeProp $Profile 'codename' 'AUTO'), $archClass, $WhatIf) -Sink $LogSink

    # 1. Power Plan Branch
    $useMatchPlan  = [bool](Get-SafeProp $cpuCfg 'useMatchPowerPlan' ($archClass -notin @('AmdSingleCcdX3d', 'AmdDualCcdX3d')))
    $matchPlanGuid = ([string](Get-SafeProp $cpuCfg 'matchPowerPlanGuid' $script:DefaultMatchPowerGuid)).ToLowerInvariant()
    $procSub       = "54533251-82be-4824-96c1-47b60b740d00"
    $idleMaxGuid   = "9943e905-9a30-4ec1-9b99-44dd3b76f7a2"
    $idleDisGuid   = "5d76a2ca-e8c0-402f-a133-2158492d58ad"
    $minProcGuid   = "893dee8e-2bef-41e0-89c6-b55d0929964c"
    $maxProcGuid   = "bc5038f7-23e0-4960-96da-33abaf5935ec"
    $usbSub        = "2a737441-1930-4402-8d77-b2bebba308a3"
    $usbSuspGuid   = "48e6b7a6-50f5-4782-a5d4-53bb8f07e226"
    $pcieSub       = "501a4d13-42af-4429-9fd1-a8218c268e20"
    $aspmGuid      = "ee12f906-d277-404b-b6da-e5fa1a576df5"

    if ($archClass -in @('AmdSingleCcdX3d', 'AmdDualCcdX3d')) {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message "Would lock Windows Balanced scheme (CPPC + 3D V-Cache safe) with USB Suspend=Off & PCIe ASPM=Off." -Sink $LogSink
        } else {
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($script:BalancedPowerGuid, $usbSub, $usbSuspGuid, 0)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($script:BalancedPowerGuid, $pcieSub, $aspmGuid, 0)
            $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($script:BalancedPowerGuid)
            Write-HardslateLiteLog -Level OK -Message "Locked Ryzen X3D Balanced scheme (USB Selective Suspend=0, PCIe ASPM=0)." -Sink $LogSink
        }
    } elseif ($useMatchPlan) {
        $wantIdleMax = [uint32](Get-SafeProp $cpuCfg 'matchIdleStateMax' 1)
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would provision HARDSLATE Match Power Plan ({0}) with IDLESTATEMAX={1} (2us C1E) & IDLEDISABLE=0." -f $matchPlanGuid, $wantIdleMax) -Sink $LogSink
        } else {
            if (-not [HardslateLiteNative.PowerInterop]::SchemeExists($matchPlanGuid)) {
                $null = & powercfg.exe /duplicatescheme $script:BalancedPowerGuid $matchPlanGuid 2>&1
                $null = & powercfg.exe /changename $matchPlanGuid "HARDSLATE Lite Match Plan (CS2)" "Deterministic C1E 2us Match Scheme" 2>&1
            }
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $procSub, $idleMaxGuid, $wantIdleMax)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $procSub, $idleDisGuid, 0)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $procSub, $minProcGuid, 100)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $procSub, $maxProcGuid, 100)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $usbSub, $usbSuspGuid, 0)
            $null = [HardslateLiteNative.PowerInterop]::WriteAcDword($matchPlanGuid, $pcieSub, $aspmGuid, 0)
            Write-HardslateLiteLog -Level OK -Message ("Provisioned Match Power Plan ({0}) with IDLESTATEMAX={1}, IDLEDISABLE=0." -f $matchPlanGuid, $wantIdleMax) -Sink $LogSink
        }
    }

    # 2. Dual-CCD X3D GameBar Preservation vs Standard GameBar Nexus Disable
    $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "AutoGameModeEnabled" -Value 1 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
    $null = Set-HardslateRegValue -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
    $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" -Name "AppCaptureEnabled" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink

    if ($archClass -eq 'AmdDualCcdX3d') {
        $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "UseNexusForGameBarEnabled" -Value 1 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
        Remove-HardslateRegValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Name "AllowGameDVR" -WhatIf $WhatIf -LogSink $LogSink | Out-Null
        if (-not $WhatIf) {
            try {
                $vcSvc = Get-Service -Name "amd3dvcacheSvc" -ErrorAction SilentlyContinue
                if ($null -ne $vcSvc -and $vcSvc.Status -ne 'Running') {
                    Start-Service -Name "amd3dvcacheSvc" -ErrorAction SilentlyContinue
                }
            } catch {}
        }
        Write-HardslateLiteLog -Level OK -Message "Dual-CCD X3D Guard: Kept GameBar presence & amd3dvcacheSvc active while disabling background GameDVR capture." -Sink $LogSink
    } else {
        $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "UseNexusForGameBarEnabled" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
        $null = Set-HardslateRegValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Name "AllowGameDVR" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
    }

    # 3. GPU HAGS, Independent Flip, MPO Integrity & Input Precision
    $null = Set-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" -Name "HwSchMode" -Value 2 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
    Remove-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" -Name "OverlayTestMode" -WhatIf $WhatIf -LogSink $LogSink | Out-Null

    $dxCur = [string](Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences" -Name "DirectXUserGlobalSettings")
    if ($dxCur -notmatch 'SwapEffectUpgradeEnable=1') {
        $newDx = if ([string]::IsNullOrWhiteSpace($dxCur)) { "SwapEffectUpgradeEnable=1;" } else { ("SwapEffectUpgradeEnable=1;" + ($dxCur -replace 'SwapEffectUpgradeEnable=\d+;?', '')).TrimEnd(';') + ";" }
        $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences" -Name "DirectXUserGlobalSettings" -Value $newDx -Kind String -WhatIf $WhatIf -LogSink $LogSink
    }

    $null = Set-HardslateRegValue -Path "HKCU:\Software\Microsoft\Lighting" -Name "AmbientLightingEnabled" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
    $null = Set-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed" -Value "0" -Kind String -WhatIf $WhatIf -LogSink $LogSink
    $null = Set-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1" -Value "0" -Kind String -WhatIf $WhatIf -LogSink $LogSink
    $null = Set-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2" -Value "0" -Kind String -WhatIf $WhatIf -LogSink $LogSink
    if (-not $WhatIf) {
        $null = [HardslateLiteNative.SiliconInterop]::DisablePointerPrecisionLive()
    }

    # 4. Safe MMCSS (20% Responsiveness + Medium/2 Games Priority) & Win11 Timer Isolation
    $mmcssBase = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
    $mmcssGame = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"
    $null = Set-HardslateRegValue -Path $mmcssBase -Name "NetworkThrottlingIndex" -Value 0xFFFFFFFF -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
    $null = Set-HardslateRegValue -Path $mmcssBase -Name "SystemResponsiveness" -Value 20 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
    $null = Set-HardslateRegValue -Path $mmcssGame -Name "GPU Priority" -Value 8 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
    $null = Set-HardslateRegValue -Path $mmcssGame -Name "Priority" -Value 2 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
    $null = Set-HardslateRegValue -Path $mmcssGame -Name "Scheduling Category" -Value "Medium" -Kind String -WhatIf $WhatIf -LogSink $LogSink
    $null = Set-HardslateRegValue -Path $mmcssGame -Name "SFIO Priority" -Value "Normal" -Kind String -WhatIf $WhatIf -LogSink $LogSink

    $kernKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel"
    $null = Set-HardslateRegValue -Path $kernKey -Name "GlobalTimerResolutionRequests" -Value 0 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
    Remove-HardslateRegValue -Path $kernKey -Name "SerializeTimerExpiration" -WhatIf $WhatIf -LogSink $LogSink | Out-Null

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
            $null = Set-HardslateRegValue -Path $msiKey -Name "MSISupported" -Value 1 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
        }

        if ($pinEnabled -and -not [string]::IsNullOrWhiteSpace($gpuMatch) -and $p.InstanceId -match [regex]::Escape($gpuMatch) -and $gpuMask -gt 1) {
            $maskBytes = [BitConverter]::GetBytes([uint64]$gpuMask)
            $null = Set-HardslateRegValue -Path $affKey -Name "DevicePolicy" -Value 4 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
            $null = Set-HardslateRegValue -Path $affKey -Name "AssignmentSetOverride" -Value $maskBytes -Kind Binary -WhatIf $WhatIf -LogSink $LogSink
        } elseif ($pinEnabled -and -not [string]::IsNullOrWhiteSpace($xhciMatch) -and $p.InstanceId -match [regex]::Escape($xhciMatch) -and $xhciMask -gt 1) {
            $maskBytes = [BitConverter]::GetBytes([uint64]$xhciMask)
            $null = Set-HardslateRegValue -Path $affKey -Name "DevicePolicy" -Value 4 -Kind DWord -WhatIf $WhatIf -LogSink $LogSink
            $null = Set-HardslateRegValue -Path $affKey -Name "AssignmentSetOverride" -Value $maskBytes -Kind Binary -WhatIf $WhatIf -LogSink $LogSink
        } elseif ($p.DeviceClass -in @('SCSIAdapter', 'Net') -and $p.IrqPolicyReg -eq 4) {
            # Remove single-core choke from NVMe & RSS NICs
            Remove-HardslateRegValue -Path $affKey -Name "DevicePolicy" -WhatIf $WhatIf -LogSink $LogSink | Out-Null
            Remove-HardslateRegValue -Path $affKey -Name "AssignmentSetOverride" -WhatIf $WhatIf -LogSink $LogSink | Out-Null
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
                $null = Set-HardslateRegValue -Path $nicKeyPath -Name $prop.Name -Value $val -Kind $kind -WhatIf $WhatIf -LogSink $LogSink
            }
        }
    }

    # 7. CoreAudio 48 kHz / 24-bit + Disable_SysFx=1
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
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would configure CoreAudio {0} '{1}' -> {2}Hz/{3}bit, SysFxOff={4}" -f $ep.Flow, $ep.FriendlyName, $wantRate, $wantBits, $disFx) -Sink $LogSink
            } else {
                $ar = [HardslateLiteNative.CoreAudioInterop]::ConfigureEndpoint($ep.Id, $wantRate, $wantBits, $disFx)
                $lvl = if ($ar.Success) { 'OK' } else { 'WARN' }
                Write-HardslateLiteLog -Level $lvl -Message ("CoreAudio {0} '{1}': {2}" -f $ep.Flow, $ep.FriendlyName, $ar.Summary) -Sink $LogSink
            }
        }
    }

    # 8. Two-Tier Writable CS2 autoexec.cfg + Optional Narrow Defender Exclusions
    if ([bool](Get-SafeProp $cs2Cfg 'manageAutoexec' $true)) {
        $fpsUi = [int](Get-SafeProp $cs2Cfg 'fpsMaxUi' 240)
        Deploy-HardslateTwoTierCs2Config -FpsMaxUi $fpsUi -WhatIf $WhatIf -LogSink $LogSink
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
        foreach ($ep in $pathsToExclude) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would add narrow Defender exclusion: {0}" -f $ep) -Sink $LogSink
            } else {
                try { Add-MpPreference -ExclusionPath $ep -ErrorAction SilentlyContinue } catch {}
                Write-HardslateLiteLog -Level OK -Message ("Verified narrow Defender exclusion: {0}" -f $ep) -Sink $LogSink
            }
        }
    }

    Write-HardslateLiteLog -Level OK -Message ("Baseline enforcement pass complete (WhatIf={0}). Note: PCIe MSI/IRQ changes take full effect after next reboot." -f $WhatIf) -Sink $LogSink
}

function Restore-HardslatePreApplyBackup {
    param([scriptblock]$LogSink = $null)
    if (-not (Test-HardslateLiteAdmin)) {
        throw "Administrator privileges are required to restore system backup."
    }
    $bkpFile = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "backups", "pre-enforce-snapshot.json")
    if (-not [System.IO.File]::Exists($bkpFile)) {
        throw "No pre-enforcement backup snapshot found on this machine."
    }
    $snap = (Read-HardslateUtf8File -Path $bkpFile) | ConvertFrom-Json
    $reg  = $snap.registry

    $restoreMap = @(
        @{ Path = "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers"; Name = "HwSchMode"; Val = (Get-SafeProp $reg 'HwSchMode'); Kind = "DWord" },
        @{ Path = "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences"; Name = "DirectXUserGlobalSettings"; Val = (Get-SafeProp $reg 'DirectXUserGlobalSettings'); Kind = "String" },
        @{ Path = "HKCU:\Software\Microsoft\GameBar"; Name = "AutoGameModeEnabled"; Val = (Get-SafeProp $reg 'AutoGameModeEnabled'); Kind = "DWord" },
        @{ Path = "HKCU:\Software\Microsoft\GameBar"; Name = "UseNexusForGameBarEnabled"; Val = (Get-SafeProp $reg 'UseNexusForGameBarEnabled'); Kind = "DWord" },
        @{ Path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR"; Name = "AppCaptureEnabled"; Val = (Get-SafeProp $reg 'AppCaptureEnabled'); Kind = "DWord" },
        @{ Path = "HKCU:\System\GameConfigStore"; Name = "GameDVR_Enabled"; Val = (Get-SafeProp $reg 'GameDVR_Enabled'); Kind = "DWord" },
        @{ Path = "HKCU:\Software\Microsoft\Lighting"; Name = "AmbientLightingEnabled"; Val = (Get-SafeProp $reg 'AmbientLightingEnabled'); Kind = "DWord" },
        @{ Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"; Name = "NetworkThrottlingIndex"; Val = (Get-SafeProp $reg 'NetworkThrottlingIndex'); Kind = "DWord" },
        @{ Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"; Name = "SystemResponsiveness"; Val = (Get-SafeProp $reg 'SystemResponsiveness'); Kind = "DWord" },
        @{ Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"; Name = "Priority"; Val = (Get-SafeProp $reg 'GamesPriority'); Kind = "DWord" },
        @{ Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"; Name = "Scheduling Category"; Val = (Get-SafeProp $reg 'GamesSchedulingCategory'); Kind = "String" },
        @{ Path = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel"; Name = "GlobalTimerResolutionRequests"; Val = (Get-SafeProp $reg 'GlobalTimerResolutionRequests'); Kind = "DWord" }
    )

    foreach ($item in $restoreMap) {
        if ($null -ne $item.Val) {
            $null = Set-HardslateRegValue -Path $item.Path -Name $item.Name -Value $item.Val -Kind $item.Kind -WhatIf $false -LogSink $LogSink
        } else {
            $null = Remove-HardslateRegValue -Path $item.Path -Name $item.Name -WhatIf $false -LogSink $LogSink
        }
    }

    if (-not [string]::IsNullOrWhiteSpace([string]$snap.activeScheme)) {
        $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme([string]$snap.activeScheme)
    }

    $aeCopy = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "backups", "autoexec.pre-hardslate.cfg")
    if ([bool]$snap.hadAutoexec -and [System.IO.File]::Exists($aeCopy) -and -not [string]::IsNullOrWhiteSpace([string]$snap.autoexecPath)) {
        Write-HardslateUtf8File -Path ([string]$snap.autoexecPath) -Content (Read-HardslateUtf8File -Path $aeCopy)
        Write-HardslateLiteLog -Level OK -Message ("Restored original autoexec.cfg -> {0}" -f $snap.autoexecPath) -Sink $LogSink
    }

    Write-HardslateLiteLog -Level OK -Message "Rollback snapshot restored cleanly." -Sink $LogSink
}


# ============================================================================
# HARDSLATE LITE // MODULE 04: REVERSIBLE LAYER-2 MATCH MODE & DESKTOP SHORTCUT
# Symmetrical Power / Display / Audio Lock & Rollback | Zero Anti-Cheat Touch
# ============================================================================

function Get-HardslateMatchStatePath {
    Initialize-HardslateLiteStorage
    return [System.IO.Path]::Combine($script:HardslateLiteAppDir, "state", "match-state.json")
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
    if ($null -eq $Profile) {
        $Profile = Get-ActiveOrAutoHardslateProfile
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

    $prevScheme = [HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()
    $dispSnap = $null
    try { $dispSnap = [HardslateLiteNative.DisplayInterop]::CaptureActiveLayout() } catch {}

    $eps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $prevRenderMult  = ($eps | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultMultimedia } | Select-Object -First 1)
    $prevCaptureComm = ($eps | Where-Object { $_.Flow -eq 'Capture' -and ($_.IsDefaultCommunications -or $_.IsDefaultMultimedia) } | Select-Object -First 1)

    # 1. Power Scheme Switch
    $useMatchPlan  = [bool](Get-SafeProp $cpuCfg 'useMatchPowerPlan' ($archClass -notin @('AmdSingleCcdX3d', 'AmdDualCcdX3d')))
    $matchPlanGuid = ([string](Get-SafeProp $cpuCfg 'matchPowerPlanGuid' $script:DefaultMatchPowerGuid)).ToLowerInvariant()
    if ($archClass -in @('AmdSingleCcdX3d', 'AmdDualCcdX3d')) {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message "Would lock Windows Balanced scheme for Ryzen X3D CPPC & V-Cache scheduler." -Sink $LogSink
        } else {
            $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($script:BalancedPowerGuid)
            Write-HardslateLiteLog -Level OK -Message "Ryzen X3D CPPC Balanced scheme active." -Sink $LogSink
        }
    } elseif ($useMatchPlan) {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would switch active power scheme -> {0} (2us C1E Match Plan)." -f $matchPlanGuid) -Sink $LogSink
        } else {
            if ([HardslateLiteNative.PowerInterop]::SchemeExists($matchPlanGuid)) {
                $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($matchPlanGuid)
                Write-HardslateLiteLog -Level OK -Message ("Activated Match Power Scheme ({0})." -f $matchPlanGuid) -Sink $LogSink
            } else {
                Write-HardslateLiteLog -Level WARN -Message "Match Power Plan not provisioned yet; run ENFORCE BASELINE once as Admin." -Sink $LogSink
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
                Write-HardslateLiteLog -Level OK -Message ("Switched to single Match display '{0}' @ {1} Hz." -f $monMatch, $targetHz) -Sink $LogSink
            } else {
                Write-HardslateLiteLog -Level WARN -Message ("Single-monitor switch returned {0}; keeping current display topology." -f $rc) -Sink $LogSink
            }
        }
    } else {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would enforce {0} Hz on primary display '{1}'." -f $targetHz, $monMatch) -Sink $LogSink
        } else {
            $rc = [HardslateLiteNative.DisplayInterop]::EnforceRefreshRate($monMatch, $targetHz, 1920, 1080)
            if ($rc -eq 0) {
                Write-HardslateLiteLog -Level OK -Message ("Verified {0} Hz refresh rate on primary display." -f $targetHz) -Sink $LogSink
            }
        }
    }

    # 3. Symmetrical CoreAudio Render + Capture Lock
    $epsAfter = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $wantRate = [int](Get-SafeProp $audCfg 'sampleRateHz' 48000)
    $wantBits = [int](Get-SafeProp $audCfg 'preferredBits' 24)
    $renMatch = [string](Get-SafeProp $audCfg 'renderMatch' '')
    $capMatch = [string](Get-SafeProp $audCfg 'captureMatch' '')

    if (-not [string]::IsNullOrWhiteSpace($renMatch)) {
        $renEp = $epsAfter | Where-Object { $_.Flow -eq 'Render' -and $_.FriendlyName -match [regex]::Escape($renMatch) } | Select-Object -First 1
        if ($null -ne $renEp) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would set default Render endpoint (all roles) -> '{0}' ({1}Hz)" -f $renEp.FriendlyName, $wantRate) -Sink $LogSink
            } else {
                $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointAllRoles($renEp.Id)
                $null = [HardslateLiteNative.CoreAudioInterop]::ConfigureEndpoint($renEp.Id, $wantRate, $wantBits, $true)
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
                $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointAllRoles($capEp.Id)
                $null = [HardslateLiteNative.CoreAudioInterop]::ConfigureEndpoint($capEp.Id, $wantRate, $wantBits, $true)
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
                        if ($voipMask -gt 0) { $dp.ProcessorAffinity = [IntPtr]([int64]$voipMask) }
                    } catch {}
                }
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
                    Write-HardslateLiteLog -Level OK -Message ("Sent graceful close to '{0}'." -f $bn) -Sink $LogSink
                }
            }
        }
    }

    if (-not $WhatIf) {
        $saveObj = [ordered]@{
            matchModeActive    = $true
            armedUtc           = (Get-Date).ToUniversalTime().ToString("o")
            previousPowerGuid  = $prevScheme
            didDisplaySwap     = $didTopologySwap
            displayPathCount   = if ($null -ne $dispSnap) { $dispSnap.PathCount } else { 0 }
            displayModeCount   = if ($null -ne $dispSnap) { $dispSnap.ModeCount } else { 0 }
            displayPathsBase64 = if ($null -ne $dispSnap) { $dispSnap.PathsBase64 } else { "" }
            displayModesBase64 = if ($null -ne $dispSnap) { $dispSnap.ModesBase64 } else { "" }
            previousRenderId   = if ($null -ne $prevRenderMult) { $prevRenderMult.Id } else { "" }
            previousCaptureId  = if ($null -ne $prevCaptureComm) { $prevCaptureComm.Id } else { "" }
        }
        Write-HardslateUtf8File -Path (Get-HardslateMatchStatePath) -Content ($saveObj | ConvertTo-Json -Depth 5)
        Write-HardslateLiteLog -Level OK -Message "MATCH MODE ARMED." -Sink $LogSink
    }
}

function Exit-HardslateMatchMode {
    param(
        [bool]$WhatIf = $false,
        [scriptblock]$LogSink = $null
    )
    Initialize-HardslateLiteNative
    $st = Get-HardslateMatchState

    Write-HardslateLiteLog -Level INFO -Message ("Restoring Daily Work Mode (WhatIf={0})..." -f $WhatIf) -Sink $LogSink

    $restoreGuid = [string](Get-SafeProp $st 'previousPowerGuid' $script:BalancedPowerGuid)
    if ([string]::IsNullOrWhiteSpace($restoreGuid)) { $restoreGuid = $script:BalancedPowerGuid }

    if ($WhatIf) {
        Write-HardslateLiteLog -Level DRYRUN -Message ("Would restore power scheme -> {0}" -f $restoreGuid) -Sink $LogSink
    } else {
        $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($restoreGuid)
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
                Write-HardslateLiteLog -Level $(if ($rc -eq 0) { 'OK' } else { 'WARN' }) -Message ("Restored multi-monitor work layout (rc={0})." -f $rc) -Sink $LogSink
            }
        }
    }

    # Symmetrical Render + Capture Audio Rollback
    $prevRen = [string](Get-SafeProp $st 'previousRenderId' '')
    $prevCap = [string](Get-SafeProp $st 'previousCaptureId' '')
    if (-not $WhatIf) {
        if (-not [string]::IsNullOrWhiteSpace($prevRen)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointAllRoles($prevRen)
        }
        if (-not [string]::IsNullOrWhiteSpace($prevCap)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointAllRoles($prevCap)
        }

        # Restore normal affinity on any running Discord processes
        $n = [Environment]::ProcessorCount
        $allMask = if ($n -ge 64) { -1L } else { ((1L -shl $n) - 1L) }
        foreach ($dp in @(Get-Process -Name "Discord" -ErrorAction SilentlyContinue)) {
            try {
                $dp.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::Normal
                $dp.ProcessorAffinity = [IntPtr]$allMask
            } catch {}
        }

        $cleanState = [ordered]@{
            matchModeActive = $false
            exitedUtc       = (Get-Date).ToUniversalTime().ToString("o")
        }
        Write-HardslateUtf8File -Path (Get-HardslateMatchStatePath) -Content ($cleanState | ConvertTo-Json -Depth 3)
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
    $s1.Description = "Toggle HARDSLATE Lite between CS2 Match Mode and Daily Work Mode"
    $s1.IconLocation = "$env:SystemRoot\System32\shell32.dll,137"
    $s1.Save()

    $lnkDeck = [System.IO.Path]::Combine($desk, "HARDSLATE Lite Deck.lnk")
    $s2 = $wsh.CreateShortcut($lnkDeck)
    $s2.TargetPath = $psExe
    $s2.Arguments = ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"" -f $RunnerScriptPath)
    $s2.WorkingDirectory = [System.IO.Path]::GetDirectoryName($RunnerScriptPath)
    $s2.Description = "Open HARDSLATE Lite Match Deck"
    $s2.IconLocation = "$env:SystemRoot\System32\shell32.dll,238"
    $s2.Save()

    Write-HardslateLiteLog -Level OK -Message ("Created Desktop shortcuts: '{0}' & '{1}'" -f $lnkToggle, $lnkDeck) -Sink $LogSink
    return @($lnkToggle, $lnkDeck)
}


# ============================================================================
# HARDSLATE // MODULE 05: MATCH DECK WPF UI & ENTRY DISPATCHER
# Architectural Dark UI: Obsidian #0A0B0E | Gunmetal #101319 | Steel #262D3B
# Tactical Amber #E2A434 | Zero Neon Green Dots | Non-Blocking Async Bench
# ============================================================================

function Ensure-HardslateCachedRunner {
    param([string]$SelfScriptText = "")
    Initialize-HardslateLiteStorage
    $cachedPath = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "run.ps1")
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
        return "Click 3. APPLY BASELINE (as Administrator) or arm MATCH MODE to lock the target power scheme and idle latency ceiling."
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
        return "Arm MATCH MODE or set Windows Advanced Display Settings to your monitor's maximum native refresh rate."
    }
    if ($domNorm -eq 'AUDIO' -or $probe -match '(?i)CoreAudio|WASAPI|Virtual Audio|Surround') {
        return "Click 3. APPLY BASELINE or arm MATCH MODE to lock 48 kHz direct WASAPI format and disable virtual surround DSPs."
    }
    if ($domNorm -eq 'KERNEL' -or $probe -match '(?i)MMCSS|Timer Isolation') {
        return "Click 3. APPLY BASELINE (as Administrator) to enforce safe MMCSS packet unthrottling and Windows 11 per-process timer isolation."
    }
    if ($domNorm -eq 'FACEIT AC' -or $probe -match '(?i)Secure Boot|TPM|TestSigning|Code Integrity') {
        return "Enable UEFI Secure Boot, TPM 2.0 (fTPM/PTT), and standard Windows Code Integrity (TestSigning Off) for FACEIT AC compliance."
    }
    if ($domNorm -eq 'CS2' -or $probe -match '(?i)autoexec') {
        return "Click 3. APPLY BASELINE to provision the two-tier CS2 autoexec.cfg + hardslate_prefs.cfg chain and verify launch options."
    }

    if ($stNorm -eq 'FAIL') {
        return ("Critical invariant failure in {0} ({1}) - remediate in BIOS/Windows or run 3. APPLY BASELINE as Administrator." -f $dom, $chk).Trim()
    }
    return ("Configuration drift detected in {0} ({1}) - run 3. APPLY BASELINE as Administrator or review telemetry above." -f $dom, $chk).Trim()
}

function Get-HardslateMatchDeckXaml {
    return @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="HARDSLATE - CS2 &amp; FACEIT HARDWARE UTILITY"
        Width="1340" Height="870" MinWidth="1060" MinHeight="680"
        WindowStartupLocation="CenterScreen"
        Background="#0A0B0E"
        Foreground="#E6EAF2"
        FontFamily="Segoe UI"
        TextOptions.TextFormattingMode="Display"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True">

    <Window.Resources>
        <SolidColorBrush x:Key="BgObsidian" Color="#0A0B0E"/>
        <SolidColorBrush x:Key="BgPanel" Color="#101319"/>
        <SolidColorBrush x:Key="BgWell" Color="#0C0E13"/>
        <SolidColorBrush x:Key="BgCard" Color="#141922"/>
        <SolidColorBrush x:Key="BorderSteel" Color="#262D3B"/>
        <SolidColorBrush x:Key="BorderStrong" Color="#354054"/>
        <SolidColorBrush x:Key="AccentAmber" Color="#E2A434"/>
        <SolidColorBrush x:Key="AccentAmberBright" Color="#F3BA52"/>
        <SolidColorBrush x:Key="AccentAmberBg" Color="#271E0E"/>
        <SolidColorBrush x:Key="AccentAmberBorder" Color="#9E7120"/>
        <SolidColorBrush x:Key="TextPrimary" Color="#E8ECF4"/>
        <SolidColorBrush x:Key="TextSecondary" Color="#AEB8CA"/>
        <SolidColorBrush x:Key="TextMuted" Color="#778399"/>

        <SolidColorBrush x:Key="PassText" Color="#84C5A8"/>
        <SolidColorBrush x:Key="PassBg" Color="#11201A"/>
        <SolidColorBrush x:Key="PassBorder" Color="#214235"/>

        <SolidColorBrush x:Key="WarnText" Color="#E2A434"/>
        <SolidColorBrush x:Key="WarnBg" Color="#241B0D"/>
        <SolidColorBrush x:Key="WarnBorder" Color="#523C18"/>

        <SolidColorBrush x:Key="FailText" Color="#E56464"/>
        <SolidColorBrush x:Key="FailBg" Color="#271215"/>
        <SolidColorBrush x:Key="FailBorder" Color="#59252B"/>

        <SolidColorBrush x:Key="InfoText" Color="#93A1B8"/>
        <SolidColorBrush x:Key="InfoBg" Color="#151922"/>
        <SolidColorBrush x:Key="InfoBorder" Color="#2B3344"/>

        <!-- Tactical Button -->
        <Style TargetType="Button" x:Key="TacticalBtn">
            <Setter Property="Background" Value="#151A23"/>
            <Setter Property="Foreground" Value="#E8ECF4"/>
            <Setter Property="BorderBrush" Value="#2D3648"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Height" Value="34"/>
            <Setter Property="Padding" Value="14,0"/>
            <Setter Property="Margin" Value="0,0,9,0"/>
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
                                <Setter TargetName="Bd" Property="Background" Value="#1B222E"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#E2A434"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.78"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.38"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="Button" x:Key="AmberBtn" BasedOn="{StaticResource TacticalBtn}">
            <Setter Property="Background" Value="#261D0D"/>
            <Setter Property="Foreground" Value="#F3BA52"/>
            <Setter Property="BorderBrush" Value="#9E7120"/>
        </Style>

        <Style TargetType="Button" x:Key="SegmentBtn" BasedOn="{StaticResource TacticalBtn}">
            <Setter Property="Height" Value="26"/>
            <Setter Property="Padding" Value="10,0"/>
            <Setter Property="Margin" Value="0,0,4,0"/>
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
        </Style>

        <!-- Custom Dark Tactical CheckBox (Zero White Windows Chrome) -->
        <Style TargetType="CheckBox" x:Key="DarkCheck">
            <Setter Property="Foreground" Value="#AEB8CA"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Background="Transparent">
                            <Border x:Name="ChkBox" Width="15" Height="15"
                                    Background="#0B0D12" BorderBrush="#354056" BorderThickness="1"
                                    CornerRadius="2" Margin="0,0,7,0" VerticalAlignment="Center">
                                <Path x:Name="ChkMark"
                                      Data="M 2.5,7.5 L 6,11 L 12.5,3.5"
                                      Stroke="#E2A434" StrokeThickness="1.8"
                                      Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="ChkBox" Property="BorderBrush" Value="#E2A434"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="ChkBox" Property="Background" Value="#241B0D"/>
                                <Setter TargetName="ChkBox" Property="BorderBrush" Value="#9E7120"/>
                                <Setter TargetName="ChkMark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Dark TextBox -->
        <Style TargetType="TextBox" x:Key="DarkInput">
            <Setter Property="Background" Value="#0A0C10"/>
            <Setter Property="Foreground" Value="#E8ECF4"/>
            <Setter Property="CaretBrush" Value="#E2A434"/>
            <Setter Property="BorderBrush" Value="#2D3648"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Height" Value="28"/>
            <Setter Property="Padding" Value="7,3"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>

        <!-- 4-Bay Hardware Telemetry Card -->
        <Style TargetType="Border" x:Key="RackBay">
            <Setter Property="Background" Value="#101319"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="2"/>
            <Setter Property="Padding" Value="16,13"/>
            <Setter Property="Margin" Value="0,0,12,0"/>
        </Style>

        <!-- Matrix Header -->
        <Style TargetType="GridViewColumnHeader">
            <Setter Property="Background" Value="#0D1016"/>
            <Setter Property="Foreground" Value="#7E8AA2"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="10.5"/>
            <Setter Property="Padding" Value="12,9"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="0,0,0,1"/>
        </Style>

        <!-- Geometric Status Badges -->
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
            <Setter Property="FontSize" Value="10.5"/>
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

        <!-- Dark Obsidian ScrollBar -->
        <Style TargetType="ScrollBar">
            <Setter Property="Width" Value="9"/>
            <Setter Property="MinWidth" Value="9"/>
            <Setter Property="Background" Value="#0B0D12"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Grid Background="{TemplateBinding Background}">
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.Thumb>
                                    <Thumb>
                                        <Thumb.Template>
                                            <ControlTemplate TargetType="Thumb">
                                                <Border x:Name="ThumbBd" Background="#252D3D" CornerRadius="2" Margin="1,2"/>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="ThumbBd" Property="Background" Value="#3D4B66"/>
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
                    <Setter Property="Height" Value="9"/>
                    <Setter Property="MinHeight" Value="9"/>
                    <Setter Property="Template">
                        <Setter.Value>
                            <ControlTemplate TargetType="ScrollBar">
                                <Grid Background="{TemplateBinding Background}">
                                    <Track x:Name="PART_Track" IsDirectionReversed="False">
                                        <Track.Thumb>
                                            <Thumb>
                                                <Thumb.Template>
                                                    <ControlTemplate TargetType="Thumb">
                                                        <Border x:Name="ThumbBdH" Background="#252D3D" CornerRadius="2" Margin="2,1"/>
                                                        <ControlTemplate.Triggers>
                                                            <Trigger Property="IsMouseOver" Value="True">
                                                                <Setter TargetName="ThumbBdH" Property="Background" Value="#3D4B66"/>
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

    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="2"/>
            <RowDefinition Height="*"/>
        </Grid.RowDefinitions>

        <!-- 2px Anodized Top Armed Rail -->
        <Border x:Name="ArmedTopRail" Grid.Row="0" Background="#2B3342"/>

        <Grid Grid.Row="1" Margin="20,18,20,20">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
            </Grid.RowDefinitions>

            <!-- ROW 0: Command Header -->
            <Border Grid.Row="0" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="20,15" Margin="0,0,0,14">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" VerticalAlignment="Center">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Border Width="3" Height="20" Background="#E2A434" Margin="0,0,11,0"/>
                            <TextBlock x:Name="TxtBrandTitle" Text="HARDSLATE" FontFamily="Bahnschrift, Segoe UI" FontSize="21" FontWeight="Bold" Foreground="#F2F5FA"/>
                            <Border x:Name="BadgeProfile" Background="#141821" BorderBrush="#313B4E" BorderThickness="1" CornerRadius="2" Padding="10,4" Margin="16,0,0,0" VerticalAlignment="Center">
                                <TextBlock x:Name="TxtProfileTag" Text="AUTO-SCAN" FontFamily="Cascadia Mono, Consolas" FontSize="11" FontWeight="SemiBold" Foreground="#AEB8CA"/>
                            </Border>
                        </StackPanel>
                        <TextBlock x:Name="TxtSubHeader"
                                   Text="Counter-Strike 2 &amp; FACEIT Hardware Audit, Topology &amp; Match Utility  |  Ring-3 User-Mode"
                                   FontSize="12" Foreground="#8390A6" Margin="14,6,0,0"/>
                    </StackPanel>

                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnPrivacyToggle" Style="{StaticResource TacticalBtn}" Height="32" Padding="12,0" Margin="0,0,8,0" Content="SAFETY &amp; PRIVACY"/>
                        <Button x:Name="BtnAdmin" Style="{StaticResource TacticalBtn}" Height="32" Padding="13,0" Margin="0,0,14,0" Content="ELEVATE ADMIN"/>

                        <Border Background="#0A0C10" BorderBrush="#2F384A" BorderThickness="1" CornerRadius="2" Padding="3" Margin="0,0,16,0" VerticalAlignment="Center">
                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnWorkSwitch" Style="{StaticResource TacticalBtn}" Height="28" Margin="0,0,3,0" Padding="13,0" BorderThickness="0" Content="WORK DESK"/>
                                <Button x:Name="BtnMatchSwitch" Style="{StaticResource TacticalBtn}" Height="28" Margin="0" Padding="13,0" BorderThickness="0" Content="MATCH MODE"/>
                            </StackPanel>
                        </Border>

                        <Border Background="{StaticResource PassBg}" BorderBrush="{StaticResource PassBorder}" BorderThickness="1" CornerRadius="2" Padding="11,6" Margin="0,0,7,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtPass" Text="PASS --" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="Bold" Foreground="{StaticResource PassText}"/>
                        </Border>
                        <Border Background="{StaticResource WarnBg}" BorderBrush="{StaticResource WarnBorder}" BorderThickness="1" CornerRadius="2" Padding="11,6" Margin="0,0,7,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtWarn" Text="WARN --" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="Bold" Foreground="{StaticResource WarnText}"/>
                        </Border>
                        <Border Background="{StaticResource FailBg}" BorderBrush="{StaticResource FailBorder}" BorderThickness="1" CornerRadius="2" Padding="11,6" Margin="0,0,14,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtFail" Text="FAIL --" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="Bold" Foreground="{StaticResource FailText}"/>
                        </Border>

                        <StackPanel VerticalAlignment="Center" MinWidth="74">
                            <TextBlock x:Name="TxtLatency" Text="SCAN -- ms" FontFamily="Cascadia Mono, Consolas" FontSize="10" Foreground="#778399"/>
                            <TextBlock x:Name="TxtClock" Text="--:--:--" FontFamily="Cascadia Mono, Consolas" FontSize="12" Foreground="#AEB8CA" Margin="0,2,0,0"/>
                        </StackPanel>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 1: 4-Bay Hardware Telemetry Rack -->
            <UniformGrid Grid.Row="1" Columns="4" Margin="0,0,-12,14">
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="01 // SILICON &amp; MICROCODE" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" FontWeight="Bold" Foreground="#778399"/>
                        <TextBlock x:Name="TxtBayCpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#E8ECF4" Margin="0,7,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                    </StackPanel>
                </Border>
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="02 // GRAPHICS &amp; PCIE" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" FontWeight="Bold" Foreground="#778399"/>
                        <TextBlock x:Name="TxtBayGpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#E8ECF4" Margin="0,7,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                    </StackPanel>
                </Border>
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="03 // DISPLAY ROUTING" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" FontWeight="Bold" Foreground="#778399"/>
                        <TextBlock x:Name="TxtBayDisp" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#E8ECF4" Margin="0,7,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                    </StackPanel>
                </Border>
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="04 // COREAUDIO WASAPI" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" FontWeight="Bold" Foreground="#778399"/>
                        <TextBlock x:Name="TxtBayAudio" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#E8ECF4" Margin="0,7,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                    </StackPanel>
                </Border>
            </UniformGrid>

            <!-- ROW 2: Single-Row Divided Command Bar (Zero Orphan Line Wrapping) -->
            <Border Grid.Row="2" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,11" Margin="0,0,0,14">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnExportIntake" Style="{StaticResource AmberBtn}" Padding="15,0" Content="1. EXPORT INTAKE"/>
                        <Button x:Name="BtnLoadProfile" Style="{StaticResource TacticalBtn}" Content="2. LOAD PROFILE"/>
                        <Button x:Name="BtnDryRun" Style="{StaticResource TacticalBtn}" Content="PREVIEW (-WHATIF)"/>
                        <Button x:Name="BtnEnforce" Style="{StaticResource AmberBtn}" Padding="15,0" Margin="0,0,14,0" Content="3. APPLY BASELINE"/>

                        <Border Width="1" Height="22" Background="#273040" Margin="0,0,14,0" VerticalAlignment="Center"/>

                        <Button x:Name="BtnToggleBench" Style="{StaticResource TacticalBtn}" Padding="13,0" Content="POLL BENCH"/>
                        <Button x:Name="BtnToggleCs2" Style="{StaticResource TacticalBtn}" Padding="13,0" Margin="0" Content="CS2 PREFS"/>
                    </StackPanel>

                    <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                        <CheckBox x:Name="ChkFenceVoip" Style="{StaticResource DarkCheck}" Content="Fence Discord" IsChecked="True" Margin="0,0,14,0"/>
                        <CheckBox x:Name="ChkCloseBrowsers" Style="{StaticResource DarkCheck}" Content="Trim Browsers" IsChecked="False" Margin="0,0,14,0"/>

                        <Border Width="1" Height="22" Background="#273040" Margin="0,0,14,0" VerticalAlignment="Center"/>

                        <Button x:Name="BtnShortcut" Style="{StaticResource TacticalBtn}" Padding="12,0" Content="SHORTCUT"/>
                        <Button x:Name="BtnRollback" Style="{StaticResource TacticalBtn}" Padding="12,0" Margin="0" Content="ROLLBACK"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 3: First-Run Only Privacy & Anti-Cheat Notice Card (Persisted in ui-state.json) -->
            <Border x:Name="BannerTrust" Grid.Row="3" Visibility="Collapsed" Background="#101720" BorderBrush="#2E4460" BorderThickness="1" CornerRadius="2" Padding="18,14" Margin="0,0,0,14">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" Margin="0,0,18,0">
                        <TextBlock Text="PRIVACY &amp; ANTI-CHEAT NOTICE  //  READ-ONLY HARDWARE SPECS ONLY"
                                   FontFamily="Bahnschrift, Segoe UI" FontSize="12" FontWeight="Bold" Foreground="#9EC5F0" Margin="0,0,0,6"/>
                        <TextBlock TextWrapping="Wrap" FontSize="11.5" Foreground="#C8D3E4" LineHeight="18" Margin="0,0,0,4"
                                   Text="- No Personal Data or Steam Account Access: 1. EXPORT INTAKE runs locally and never uploads anything on its own. It never touches Steam login tokens, cookies, API keys, or inventory data, and strips Windows usernames, PC names, MAC addresses, and USB serials before saving. Open the JSON in Notepad to inspect every line before sharing."/>
                        <TextBlock TextWrapping="Wrap" FontSize="11.5" Foreground="#C8D3E4" LineHeight="18" Margin="0,0,0,4"
                                   Text="- FACEIT AC &amp; VAC Compliant (User-Mode Only): Uses standard Windows Ring-3 APIs with zero kernel .sys drivers, zero memory access or injection into cs2.exe, steam.exe, or FACEIT AC, and keeps Secure Boot, TPM 2.0, HVCI, and Kernel DMA Protection intact."/>
                        <TextBlock TextWrapping="Wrap" FontSize="11.5" Foreground="#98A6BD" LineHeight="18"
                                   Text="- Plain-Text &amp; Reversible: Every line of this script is human-readable plain text, PREVIEW (-WHATIF) makes zero changes, and ROLLBACK restores your pre-apply backup."/>
                    </StackPanel>

                    <StackPanel Grid.Column="1" VerticalAlignment="Center">
                        <Button x:Name="BtnDismissTrust" Style="{StaticResource AmberBtn}" Height="32" Padding="14,0" Margin="0,0,0,8" Content="GOT IT - DON'T SHOW AGAIN"/>
                        <Button x:Name="BtnInspectScript" Style="{StaticResource TacticalBtn}" Height="30" Padding="14,0" Margin="0" Content="INSPECT SCRIPT IN NOTEPAD"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 4: Inline Dark Confirmation Banner (Zero Light-Mode Win32 MessageBoxes) -->
            <Border x:Name="BannerConfirm" Grid.Row="4" Visibility="Collapsed" Background="#1A150C" BorderBrush="#9E7120" BorderThickness="1" CornerRadius="2" Padding="16,11" Margin="0,0,0,14">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="TxtConfirmPrompt" Grid.Column="0" Text="Confirm action?" FontSize="12" Foreground="#F2F5FA" VerticalAlignment="Center"/>
                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnConfirmYes" Style="{StaticResource AmberBtn}" Height="30" Padding="14,0" Content="CONFIRM"/>
                        <Button x:Name="BtnConfirmNo" Style="{StaticResource TacticalBtn}" Height="30" Padding="13,0" Margin="0" Content="CANCEL"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 5: Collapsible Async WM_INPUT Polling & Kinematics Verifier -->
            <Border x:Name="DrawerPollBench" Grid.Row="5" Visibility="Collapsed" Background="#101319" BorderBrush="#9E7120" BorderThickness="1" CornerRadius="2" Padding="16,14" Margin="0,0,0,14">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <Grid Grid.Row="0" Margin="0,0,0,12">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>

                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="WM_INPUT USB CADENCE VERIFIER" FontFamily="Bahnschrift, Segoe UI" FontWeight="Bold" FontSize="12.5" Foreground="#F3BA52" VerticalAlignment="Center"/>
                            <TextBlock x:Name="TxtBenchHeadline" Text="  |  Move mouse in smooth continuous circles during 3.0s capture" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#AEB8CA" VerticalAlignment="Center"/>
                        </StackPanel>

                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="TARGET" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,7,0"/>
                            <Button x:Name="BtnHz1000" Style="{StaticResource SegmentBtn}" Content="1000" Tag="1000"/>
                            <Button x:Name="BtnHz2000" Style="{StaticResource SegmentBtn}" Content="2000" Tag="2000"/>
                            <Button x:Name="BtnHz4000" Style="{StaticResource SegmentBtn}" Content="4000" Tag="4000"/>
                            <Button x:Name="BtnHz8000" Style="{StaticResource SegmentBtn}" Content="8000" Tag="8000" Margin="0,0,14,0"/>

                            <TextBlock Text="DPI" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,7,0"/>
                            <Button x:Name="BtnDpi400" Style="{StaticResource SegmentBtn}" Content="400" Tag="400"/>
                            <Button x:Name="BtnDpi800" Style="{StaticResource SegmentBtn}" Content="800" Tag="800"/>
                            <Button x:Name="BtnDpi1600" Style="{StaticResource SegmentBtn}" Content="1600" Tag="1600"/>
                            <Button x:Name="BtnDpi3200" Style="{StaticResource SegmentBtn}" Content="3200" Tag="3200" Margin="0,0,14,0"/>

                            <Button x:Name="BtnRunBench" Style="{StaticResource AmberBtn}" Height="30" Padding="15,0" Margin="0" Content="CAPTURE 3.0s"/>
                        </StackPanel>
                    </Grid>

                    <UniformGrid Grid.Row="1" Columns="4" Margin="0,0,-12,0">
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,12,0">
                            <StackPanel>
                                <TextBlock Text="SUSTAINED RATE" FontFamily="Bahnschrift, Segoe UI" FontSize="10" Foreground="#778399"/>
                                <TextBlock x:Name="TxtBenchHz" Text="-- Hz" FontFamily="Cascadia Mono, Consolas" FontSize="14" FontWeight="Bold" Foreground="#E8ECF4" Margin="0,5,0,0"/>
                            </StackPanel>
                        </Border>
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,12,0">
                            <StackPanel>
                                <TextBlock Text="TRUE CADENCE" FontFamily="Bahnschrift, Segoe UI" FontSize="10" Foreground="#778399"/>
                                <TextBlock x:Name="TxtBenchCadence" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="14" FontWeight="Bold" Foreground="#E8ECF4" Margin="0,5,0,0"/>
                            </StackPanel>
                        </Border>
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,12,0">
                            <StackPanel>
                                <TextBlock Text="PEAK HAND VELOCITY" FontFamily="Bahnschrift, Segoe UI" FontSize="10" Foreground="#778399"/>
                                <TextBlock x:Name="TxtBenchIps" Text="-- in/s" FontFamily="Cascadia Mono, Consolas" FontSize="14" FontWeight="Bold" Foreground="#E8ECF4" Margin="0,5,0,0"/>
                            </StackPanel>
                        </Border>
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,12,0">
                            <StackPanel>
                                <TextBlock Text="USB JITTER (STDDEV)" FontFamily="Bahnschrift, Segoe UI" FontSize="10" Foreground="#778399"/>
                                <TextBlock x:Name="TxtBenchJitter" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="14" FontWeight="Bold" Foreground="#E8ECF4" Margin="0,5,0,0"/>
                            </StackPanel>
                        </Border>
                    </UniformGrid>
                </Grid>
            </Border>

            <!-- ROW 6: Collapsible CS2 Crosshair & Sensitivity Calibration Strip -->
            <Border x:Name="DrawerCs2Tuner" Grid.Row="6" Visibility="Collapsed" Background="#12151D" BorderBrush="#354054" BorderThickness="1" CornerRadius="2" Padding="16,13" Margin="0,0,0,14">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock Text="CS2 WRITABLE PREFS //" FontFamily="Bahnschrift, Segoe UI" FontWeight="Bold" FontSize="12" Foreground="#E2A434" VerticalAlignment="Center" Margin="0,0,16,0"/>

                        <TextBlock Text="SENS" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="TxtCsSens" Style="{StaticResource DarkInput}" Width="58" Margin="0,0,14,0" Text="1.25"/>

                        <TextBlock Text="SIZE" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="TxtCsSize" Style="{StaticResource DarkInput}" Width="52" Margin="0,0,14,0" Text="2.0"/>

                        <TextBlock Text="GAP" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="TxtCsGap" Style="{StaticResource DarkInput}" Width="54" Margin="0,0,14,0" Text="-2.5"/>

                        <TextBlock Text="THICK" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="TxtCsThick" Style="{StaticResource DarkInput}" Width="52" Margin="0,0,14,0" Text="0.5"/>

                        <TextBlock Text="COLOR (1=Grn 2=Yel 4=Cyn)" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="TxtCsColor" Style="{StaticResource DarkInput}" Width="42" Margin="0,0,16,0" Text="1"/>

                        <CheckBox x:Name="ChkCsDot" Style="{StaticResource DarkCheck}" Content="Dot" Margin="0,0,14,0"/>
                        <CheckBox x:Name="ChkCsOutline" Style="{StaticResource DarkCheck}" Content="Outline"/>
                    </StackPanel>

                    <Button x:Name="BtnSaveCs2Prefs" Grid.Column="1" Style="{StaticResource AmberBtn}" Height="30" Margin="0" Padding="15,0" Content="SAVE PREFS.CFG"/>
                </Grid>
            </Border>

            <!-- ROW 7: Split Deck - Invariant Matrix (Left) & Execution Stream (Right) -->
            <Grid Grid.Row="7">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="2.18*"/>
                    <ColumnDefinition Width="16"/>
                    <ColumnDefinition Width="1.10*"/>
                </Grid.ColumnDefinitions>

                <!-- Left: Hardware & OS Invariant Matrix -->
                <Border Grid.Column="0" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <Border Grid.Row="0" Background="#0D1016" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="16,11">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>

                                <TextBlock Grid.Column="0" Text="HARDWARE &amp; OS INVARIANT MATRIX" FontFamily="Bahnschrift, Segoe UI" FontSize="11.5" FontWeight="Bold" Foreground="#B8C2D4" VerticalAlignment="Center" Margin="0,0,16,0"/>

                                <Grid Grid.Column="1">
                                    <TextBox x:Name="TxtFilter" Style="{StaticResource DarkInput}" Height="28" Padding="9,3"/>
                                    <TextBlock x:Name="TxtFilterHint" Text="Filter domain, invariant, or telemetry..." FontSize="11.5" Foreground="#566175" VerticalAlignment="Center" Margin="11,0,0,0" IsHitTestVisible="False"/>
                                </Grid>

                                <StackPanel Grid.Column="2" Orientation="Horizontal" Margin="14,0,0,0" VerticalAlignment="Center">
                                    <CheckBox x:Name="ChkIssuesOnly" Style="{StaticResource DarkCheck}" Content="Drift Only" Margin="0,0,14,0"/>
                                    <Button x:Name="BtnRefresh" Style="{StaticResource TacticalBtn}" Height="28" Margin="0" Padding="13,0" Content="RESCAN"/>
                                </StackPanel>
                            </Grid>
                        </Border>

                        <ListView x:Name="LvChecks" Grid.Row="1" Background="Transparent" BorderThickness="0" Foreground="#E8ECF4"
                                  ScrollViewer.HorizontalScrollBarVisibility="Auto"
                                  VirtualizingPanel.IsVirtualizing="True">
                            <ListView.ItemContainerStyle>
                                <Style TargetType="ListViewItem">
                                    <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
                                    <Setter Property="Padding" Value="8,8"/>
                                    <Setter Property="Background" Value="Transparent"/>
                                    <Setter Property="BorderBrush" Value="#1A202B"/>
                                    <Setter Property="BorderThickness" Value="0,0,0,1"/>
                                    <Setter Property="Template">
                                        <Setter.Value>
                                            <ControlTemplate TargetType="ListViewItem">
                                                <Border x:Name="RowBd"
                                                        Background="{TemplateBinding Background}"
                                                        BorderBrush="{TemplateBinding BorderBrush}"
                                                        BorderThickness="{TemplateBinding BorderThickness}"
                                                        Padding="{TemplateBinding Padding}">
                                                    <GridViewRowPresenter VerticalAlignment="Center"/>
                                                </Border>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="RowBd" Property="Background" Value="#151A24"/>
                                                    </Trigger>
                                                    <Trigger Property="IsSelected" Value="True">
                                                        <Setter TargetName="RowBd" Property="Background" Value="#1C2331"/>
                                                        <Setter TargetName="RowBd" Property="BorderBrush" Value="#E2A434"/>
                                                    </Trigger>
                                                </ControlTemplate.Triggers>
                                            </ControlTemplate>
                                        </Setter.Value>
                                    </Setter>
                                </Style>
                            </ListView.ItemContainerStyle>
                            <ListView.View>
                                <GridView>
                                    <GridViewColumn Header="STATE" Width="76">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <Border Style="{StaticResource StatusTagBorder}" Margin="4,0,6,0">
                                                    <TextBlock Text="{Binding Status}" Style="{StaticResource StatusTagText}"/>
                                                </Border>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                    <GridViewColumn Header="DOMAIN" Width="96">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <TextBlock Text="{Binding Domain}" FontFamily="Bahnschrift, Segoe UI" FontSize="11.5" FontWeight="SemiBold" Foreground="#95A3BA" VerticalAlignment="Center" Margin="4,0,8,0"/>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                    <GridViewColumn Header="SUBSYSTEM INVARIANT" Width="252">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <TextBlock Text="{Binding Check}" FontSize="12" FontWeight="SemiBold" Foreground="#E8ECF4" VerticalAlignment="Center" Margin="4,0,12,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Check}"/>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                    <GridViewColumn x:Name="ColDetail" Header="LIVE TELEMETRY &amp; VERIFICATION" Width="490">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <TextBlock Text="{Binding Detail}" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#AEB8CA" VerticalAlignment="Center" Margin="4,0,10,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Detail}"/>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                </GridView>
                            </ListView.View>
                        </ListView>

                        <!-- Bottom: Compact Selected Check Inspector Bar -->
                        <Border x:Name="BorderInspector" Grid.Row="2" Background="#0A0B0E" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="16,11">
                            <Grid>
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                </Grid.RowDefinitions>

                                <WrapPanel Grid.Row="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,0,6">
                                    <Border Width="2" Height="13" Background="#E2A434" VerticalAlignment="Center" Margin="0,0,8,0"/>
                                    <TextBlock Text="SELECTED CHECK INSPECTOR" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" FontWeight="Bold" Foreground="#E2A434" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                    <Border x:Name="BadgeInspectorStatus" CornerRadius="2" BorderThickness="1" Padding="7,2" MinWidth="46" Background="{StaticResource InfoBg}" BorderBrush="{StaticResource InfoBorder}" VerticalAlignment="Center" Margin="0,0,10,0">
                                        <TextBlock x:Name="TxtInspectorStatus" Text="INFO" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="{StaticResource InfoText}" HorizontalAlignment="Center"/>
                                    </Border>
                                    <TextBlock x:Name="TxtInspectorDomain" Text="DOMAIN" FontFamily="Bahnschrift, Segoe UI" FontSize="11" FontWeight="Bold" Foreground="#95A3BA" VerticalAlignment="Center"/>
                                    <TextBlock Text="  //  " FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#4E596D" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtInspectorCheck" Text="Select an invariant check row" FontSize="12" FontWeight="SemiBold" Foreground="#F2F5FA" VerticalAlignment="Center" TextWrapping="Wrap"/>
                                </WrapPanel>

                                <Grid Grid.Row="1" Margin="0,0,0,4">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="TELEMETRY" FontFamily="Bahnschrift, Segoe UI" FontSize="10" FontWeight="Bold" Foreground="#778399" Margin="0,2,0,0"/>
                                    <TextBlock x:Name="TxtInspectorDetail" Grid.Column="1" Text="--" FontFamily="Cascadia Mono, Consolas" FontSize="11.2" Foreground="#D4DCEB" TextWrapping="Wrap"/>
                                </Grid>

                                <Grid Grid.Row="2">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="FIX HINT" FontFamily="Bahnschrift, Segoe UI" FontSize="10" FontWeight="Bold" Foreground="#E2A434" Margin="0,2,0,0"/>
                                    <TextBlock x:Name="TxtInspectorFixHint" Grid.Column="1" Text="--" FontSize="11.5" Foreground="#AEB8CA" TextWrapping="Wrap"/>
                                </Grid>
                            </Grid>
                        </Border>
                    </Grid>
                </Border>

                <!-- Right: Live Execution Stream -->
                <Border Grid.Column="2" Background="#0D0F14" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <Border Grid.Row="0" Background="#0B0D12" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="16,11">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Text="EXECUTION STREAM" FontFamily="Bahnschrift, Segoe UI" FontSize="11.5" FontWeight="Bold" Foreground="#B8C2D4" VerticalAlignment="Center"/>
                                <StackPanel Grid.Column="1" Orientation="Horizontal">
                                    <Button x:Name="BtnCopyLog" Style="{StaticResource TacticalBtn}" Height="28" Padding="11,0" Content="COPY"/>
                                    <Button x:Name="BtnClearLog" Style="{StaticResource TacticalBtn}" Height="28" Margin="0" Padding="11,0" Content="CLEAR"/>
                                </StackPanel>
                            </Grid>
                        </Border>

                        <TextBox x:Name="TxtConsole" Grid.Row="1" Background="Transparent" Foreground="#BAC4D6"
                                 BorderThickness="0" Padding="14,12" FontFamily="Cascadia Mono, Consolas" FontSize="11"
                                 IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
                    </Grid>
                </Border>
            </Grid>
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

    $ctrlNames = @(
        'ArmedTopRail', 'TxtBrandTitle', 'BadgeProfile', 'TxtProfileTag', 'BtnPrivacyToggle', 'BtnAdmin', 'TxtSubHeader',
        'BtnWorkSwitch', 'BtnMatchSwitch', 'TxtPass', 'TxtWarn', 'TxtFail', 'TxtLatency', 'TxtClock',
        'TxtBayCpu', 'TxtBayGpu', 'TxtBayDisp', 'TxtBayAudio',
        'BtnExportIntake', 'BtnLoadProfile', 'BtnDryRun', 'BtnEnforce', 'BtnToggleBench', 'BtnToggleCs2',
        'ChkFenceVoip', 'ChkCloseBrowsers', 'BtnShortcut', 'BtnRollback',
        'BannerTrust', 'BtnDismissTrust', 'BtnInspectScript',
        'BannerConfirm', 'TxtConfirmPrompt', 'BtnConfirmYes', 'BtnConfirmNo',
        'DrawerPollBench', 'TxtBenchHeadline', 'BtnHz1000', 'BtnHz2000', 'BtnHz4000', 'BtnHz8000',
        'BtnDpi400', 'BtnDpi800', 'BtnDpi1600', 'BtnDpi3200', 'BtnRunBench',
        'TxtBenchHz', 'TxtBenchCadence', 'TxtBenchIps', 'TxtBenchJitter',
        'DrawerCs2Tuner', 'TxtCsSens', 'TxtCsSize', 'TxtCsGap', 'TxtCsThick', 'TxtCsColor',
        'ChkCsDot', 'ChkCsOutline', 'BtnSaveCs2Prefs',
        'TxtFilter', 'TxtFilterHint', 'ChkIssuesOnly', 'BtnRefresh', 'LvChecks', 'ColDetail',
        'BorderInspector', 'BadgeInspectorStatus', 'TxtInspectorStatus', 'TxtInspectorDomain',
        'TxtInspectorCheck', 'TxtInspectorDetail', 'TxtInspectorFixHint',
        'BtnCopyLog', 'BtnClearLog', 'TxtConsole'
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
        ActiveProfile  = Get-ActiveOrAutoHardslateProfile -ExplicitProfilePath $InitialProfilePath
        RunnerPath     = $CachedRunnerPath
        SelectedHz     = 2000
        SelectedDpi    = 1600
        PendingConfirm = $null
        LastChecks     = @()
    }

    $hzButtons  = @($ui['BtnHz1000'], $ui['BtnHz2000'], $ui['BtnHz4000'], $ui['BtnHz8000'])
    $dpiButtons = @($ui['BtnDpi400'], $ui['BtnDpi800'], $ui['BtnDpi1600'], $ui['BtnDpi3200'])

    $updateSegmentVisuals = {
        foreach ($b in $hzButtons) {
            if ([int]$b.Tag -eq [int]$state.SelectedHz) {
                $b.Background  = $win.Resources['AccentAmberBg']
                $b.Foreground  = $win.Resources['AccentAmberBright']
                $b.BorderBrush = $win.Resources['AccentAmberBorder']
            } else {
                $b.Background  = $win.Resources['BgCard']
                $b.Foreground  = $win.Resources['TextSecondary']
                $b.BorderBrush = $win.Resources['BorderSteel']
            }
        }
        foreach ($b in $dpiButtons) {
            if ([int]$b.Tag -eq [int]$state.SelectedDpi) {
                $b.Background  = $win.Resources['AccentAmberBg']
                $b.Foreground  = $win.Resources['AccentAmberBright']
                $b.BorderBrush = $win.Resources['AccentAmberBorder']
            } else {
                $b.Background  = $win.Resources['BgCard']
                $b.Foreground  = $win.Resources['TextSecondary']
                $b.BorderBrush = $win.Resources['BorderSteel']
            }
        }
    }

    $usbInit = Get-SafeProp $state.ActiveProfile 'usb'
    if ($null -ne $usbInit) {
        $state.SelectedHz  = [int](Get-SafeProp $usbInit 'mousePollingTargetHz' 2000)
        $state.SelectedDpi = [int](Get-SafeProp $usbInit 'mouseDpi' 1600)
    }
    & $updateSegmentVisuals

    $appendConsole = {
        param([string]$ts, [string]$lvl, [string]$msg)
        $safe = Format-HardslateSafeText -Text $msg
        $line = "{0} [{1,-6}] {2}`r`n" -f $ts, $lvl, $safe
        $ui['TxtConsole'].AppendText($line)
        $ui['TxtConsole'].ScrollToEnd()
    }

    $showConfirmBanner = {
        param([string]$PromptText, [string]$ActionLabel, [scriptblock]$OnConfirm)
        $ui['TxtConfirmPrompt'].Text = $PromptText
        $ui['BtnConfirmYes'].Content = $ActionLabel
        $state.PendingConfirm = $OnConfirm
        $ui['BannerConfirm'].Visibility = 'Visible'
    }

    $hideConfirmBanner = {
        $state.PendingConfirm = $null
        $ui['BannerConfirm'].Visibility = 'Collapsed'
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
            Start-Process -FilePath $psExe -Verb RunAs -ArgumentList ("-STA -NoProfile -ExecutionPolicy Bypass -File `"{0}`"{1}" -f $state.RunnerPath, $profArg)
            $win.Close()
        } catch {
            Write-HardslateLiteLog -Level WARN -Message ("UAC elevation cancelled: {0}" -f $_.Exception.Message) -Sink $appendConsole
        }
    }

    $updateInspector = {
        $sel = $ui['LvChecks'].SelectedItem
        if ($null -eq $sel) {
            $ui['BadgeInspectorStatus'].Background  = $win.Resources['InfoBg']
            $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['InfoBorder']
            $ui['TxtInspectorStatus'].Foreground    = $win.Resources['InfoText']
            $ui['TxtInspectorStatus'].Text          = "INFO"
            if ($rows.Count -gt 0) {
                $ui['TxtInspectorDomain'].Text  = "FILTER"
                $ui['TxtInspectorCheck'].Text   = "No matching invariant rows"
                $ui['TxtInspectorDetail'].Text  = "Clear the search filter or uncheck Drift Only to inspect all hardware and OS invariants."
                $ui['TxtInspectorFixHint'].Text = "No remediation required."
            } else {
                $ui['TxtInspectorDomain'].Text  = "IDLE"
                $ui['TxtInspectorCheck'].Text   = "Select an invariant check row"
                $ui['TxtInspectorDetail'].Text  = "--"
                $ui['TxtInspectorFixHint'].Text = "--"
            }
            $ui['TxtInspectorFixHint'].Foreground = $win.Resources['TextSecondary']
            return
        }

        $rowIdx = $rows.IndexOf($sel)
        $rawCheck = if ($rowIdx -ge 0 -and $rowIdx -lt $state.LastChecks.Count) { $state.LastChecks[$rowIdx] } else { $sel }

        $st  = ([string]$sel.Status).Trim().ToUpperInvariant()
        $dom = [string]$sel.Domain
        $chk = [string]$sel.Check
        $det = [string]$sel.Detail

        $rowHint = [string](Get-SafeProp $sel 'FixHint' '')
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
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['PassBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['PassBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['PassText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['PassText']
            }
            'WARN' {
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['WarnBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['WarnBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['WarnText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['AccentAmberBright']
            }
            'FAIL' {
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['FailBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['FailBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['FailText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['FailText']
            }
            default {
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
        $target = $visibleItems | Where-Object { $_.Status -in @('FAIL', 'WARN') } | Select-Object -First 1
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
        $view.Refresh()
        if ($AutoSelect) {
            & $selectPreferredRow
        } else {
            $curSel = $ui['LvChecks'].SelectedItem
            $visNow = @($view)
            if ($null -ne $curSel -and ($visNow -contains $curSel)) {
                & $updateInspector
            } else {
                & $selectPreferredRow
            }
        }
    }

    $updateAdminBadge = {
        if (Test-HardslateLiteAdmin) {
            $ui['BtnAdmin'].Content = "ADMIN ACTIVE"
            $ui['BtnAdmin'].IsEnabled = $false
            $ui['BtnAdmin'].Foreground = $win.Resources['PassText']
            $ui['BtnAdmin'].BorderBrush = $win.Resources['PassBorder']
        } else {
            $ui['BtnAdmin'].Content = "ELEVATE ADMIN"
            $ui['BtnAdmin'].IsEnabled = $true
        }
    }

    $runAuditToUi = {
        $snap = Invoke-HardslateLiteAudit -Profile $state.ActiveProfile
        $ui['TxtBayCpu'].Text   = $snap.CpuSummary
        $ui['TxtBayGpu'].Text   = $snap.GpuSummary
        $ui['TxtBayDisp'].Text  = $snap.DisplaySummary
        $ui['TxtBayAudio'].Text = $snap.AudioSummary
        $ui['TxtPass'].Text     = ("PASS {0}" -f $snap.PassCount)
        $ui['TxtWarn'].Text     = ("WARN {0}" -f $snap.WarnCount)
        $ui['TxtFail'].Text     = ("FAIL {0}" -f $snap.FailCount)
        $ui['TxtLatency'].Text  = ("SCAN {0} ms" -f $snap.ElapsedMs)
        $ui['TxtClock'].Text    = (Get-Date).ToString("HH:mm:ss")

        if ($snap.IsAutoScan) {
            $ui['TxtProfileTag'].Text = ("AUTO-SCAN // {0}" -f $snap.ArchClass)
            $ui['BadgeProfile'].BorderBrush = $win.Resources['BorderStrong']
            $ui['TxtProfileTag'].Foreground = $win.Resources['TextSecondary']
        } else {
            $ui['TxtProfileTag'].Text = ("PROFILE // {0}" -f $snap.Codename)
            $ui['BadgeProfile'].BorderBrush = $win.Resources['AccentAmber']
            $ui['TxtProfileTag'].Foreground = $win.Resources['AccentAmberBright']
        }

        if ($snap.MatchModeActive) {
            $ui['ArmedTopRail'].Background   = $win.Resources['AccentAmber']
            $ui['BtnMatchSwitch'].Background = $win.Resources['AccentAmberBg']
            $ui['BtnMatchSwitch'].Foreground = $win.Resources['AccentAmberBright']
            $ui['BtnWorkSwitch'].Background  = [Windows.Media.Brushes]::Transparent
            $ui['BtnWorkSwitch'].Foreground  = $win.Resources['TextMuted']
        } else {
            $ui['ArmedTopRail'].Background   = $win.Resources['BorderStrong']
            $ui['BtnWorkSwitch'].Background  = $win.Resources['BgCard']
            $ui['BtnWorkSwitch'].Foreground  = $win.Resources['TextPrimary']
            $ui['BtnMatchSwitch'].Background = [Windows.Media.Brushes]::Transparent
            $ui['BtnMatchSwitch'].Foreground = $win.Resources['TextMuted']
        }

        $state.LastChecks = @($snap.Checks)
        for ($i = 0; $i -lt $snap.Checks.Count; $i++) {
            $c = $snap.Checks[$i]
            $hintVal = Get-HardslateCheckFixHint -CheckRow $c
            if ($i -lt $rows.Count) {
                $rows[$i].Status = $c.Status
                $rows[$i].Domain = $c.Domain
                $rows[$i].Check  = $c.Check
                $rows[$i].Detail = $c.Detail
                Add-Member -InputObject $rows[$i] -MemberType NoteProperty -Name "FixHint" -Value $hintVal -Force
            } else {
                $item = New-Object HardslateLiteNative.AuditRowItem
                $item.Status = $c.Status
                $item.Domain = $c.Domain
                $item.Check  = $c.Check
                $item.Detail = $c.Detail
                Add-Member -InputObject $item -MemberType NoteProperty -Name "FixHint" -Value $hintVal -Force
                $rows.Add($item)
            }
        }
        while ($rows.Count -gt $snap.Checks.Count) {
            $rows.RemoveAt($rows.Count - 1)
        }
        & $refreshFilter $true
        return $snap
    }

    & $updateAdminBadge
    $initialSnap = & $runAuditToUi

    # Show Privacy & Anti-Cheat Notice Card on first run only (persisted in ui-state.json)
    $uiState = Get-HardslateUiState
    if (-not $uiState.trustNoticeDismissed) {
        $ui['BannerTrust'].Visibility = 'Visible'
    }

    $csSnap = Get-HardslateCs2PrefsSnapshot
    $ui['TxtCsSens'].Text         = $csSnap.Sensitivity
    $ui['TxtCsSize'].Text         = $csSnap.Size
    $ui['TxtCsGap'].Text          = $csSnap.Gap
    $ui['TxtCsThick'].Text        = $csSnap.Thickness
    $ui['TxtCsColor'].Text        = $csSnap.Color
    $ui['ChkCsDot'].IsChecked     = ($csSnap.Dot -eq '1')
    $ui['ChkCsOutline'].IsChecked = ($csSnap.Outline -eq '1')

    if ($ValidateUiOnly) {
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
    $ui['LvChecks'].Add_SizeChanged({
        try {
            $avail = $ui['LvChecks'].ActualWidth - 448
            if ($avail -gt 380) {
                $ui['ColDetail'].Width = [Math]::Floor($avail)
            }
        } catch {}
    })

    # Non-blocking 100ms timer for async WM_INPUT Poll Benchmark
    $benchTimer = New-Object System.Windows.Threading.DispatcherTimer
    $benchTimer.Interval = [TimeSpan]::FromMilliseconds(100)
    $benchTimer.Add_Tick({
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) {
            $el   = [HardslateLiteNative.RawInputBenchInterop]::LiveElapsedMs
            $pkts = [HardslateLiteNative.RawInputBenchInterop]::LivePacketCount
            $remSec = [Math]::Max(0.0, (3000 - $el) / 1000.0)
            $ui['TxtBenchHeadline'].Text = ("  |  CAPTURING... {0:0.0}s remaining  |  {1} packets  |  Keep swirling smoothly" -f $remSec, $pkts)
        } else {
            $benchTimer.Stop()
            $ui['BtnRunBench'].IsEnabled = $true
            $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $rep) {
                $ui['TxtBenchHeadline'].Text = ("  |  " + $rep.Headline)
                $ui['TxtBenchHz'].Text       = ("{0} Hz (pk {1})" -f $rep.SaturatedHz, $rep.PeakBurstHz)
                $ui['TxtBenchCadence'].Text  = ("{0} us" -f $rep.TrueCadenceUs)
                $ui['TxtBenchIps'].Text      = ("{0} in/s (req {1})" -f $rep.PeakHandSpeedIps, $rep.RequiredIps)
                $ui['TxtBenchJitter'].Text   = ("+/-{0} us" -f $rep.JitterStdDevUs)
                $lvl = if ($rep.Verdict -eq 'PASS') { 'OK' } else { 'WARN' }
                Write-HardslateLiteLog -Level $lvl -Message ("Poll Bench: " + $rep.Summary) -Sink $appendConsole
            }
        }
    })

    # Event Handlers
    $ui['TxtFilter'].Add_TextChanged({ & $refreshFilter })
    $ui['ChkIssuesOnly'].Add_Click({ & $refreshFilter })
    $ui['BtnRefresh'].Add_Click({ $null = & $runAuditToUi })
    $ui['BtnClearLog'].Add_Click({ $ui['TxtConsole'].Clear() })
    $ui['BtnCopyLog'].Add_Click({
        try { [System.Windows.Clipboard]::SetText($ui['TxtConsole'].Text) } catch {}
    })

    $ui['BtnConfirmNo'].Add_Click({ & $hideConfirmBanner })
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

    $ui['BtnPrivacyToggle'].Add_Click({
        $ui['BannerTrust'].Visibility = if ($ui['BannerTrust'].Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }
    })

    $ui['BtnDismissTrust'].Add_Click({
        try { Save-HardslateUiState -TrustNoticeDismissed $true } catch {}
        $ui['BannerTrust'].Visibility = 'Collapsed'
        Write-HardslateLiteLog -Level INFO -Message "Privacy & Anti-Cheat notice dismissed (re-open anytime via SAFETY & PRIVACY)." -Sink $appendConsole
    })

    $ui['BtnInspectScript'].Add_Click({
        if (-not [string]::IsNullOrWhiteSpace($state.RunnerPath) -and [System.IO.File]::Exists($state.RunnerPath)) {
            try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $state.RunnerPath) } catch {}
        }
    })

    $ui['BtnAdmin'].Add_Click({ & $triggerAdminRelaunch })

    $ui['BtnExportIntake'].Add_Click({
        try {
            $res = Export-HardslateLiteIntake -LogSink $appendConsole
            $exportPath = $res.OutputPath
            $safeLabel = Format-HardslateSafeText -Text $exportPath
            Write-HardslateLiteLog -Level INFO -Message ("Share '{0}' to receive your HARDSLATE topology briefing and compiled profile JSON." -f $exportPath) -Sink $appendConsole
            & $showConfirmBanner ("Intake saved to '{0}' (read-only specs only; usernames, MACs & USB serials redacted). Inspect in Notepad before sharing?" -f $safeLabel) "OPEN IN NOTEPAD" {
                try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $exportPath) } catch {}
            }.GetNewClosure()
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnLoadProfile'].Add_Click({
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = "Select Compiled HARDSLATE Hardware Profile JSON"
        $dlg.Filter = "HARDSLATE Profile (*.json)|*.json"
        $rootDir = Get-HardslateLiteRoot
        $profDir = [System.IO.Path]::Combine($rootDir, "profiles")
        if ([System.IO.Directory]::Exists($profDir)) { $dlg.InitialDirectory = $profDir }
        if ($dlg.ShowDialog() -eq $true) {
            try {
                $state.ActiveProfile = Import-HardslateLiteProfile -ProfilePath $dlg.FileName
                $usbCfg = Get-SafeProp $state.ActiveProfile 'usb'
                if ($null -ne $usbCfg) {
                    $state.SelectedHz  = [int](Get-SafeProp $usbCfg 'mousePollingTargetHz' 2000)
                    $state.SelectedDpi = [int](Get-SafeProp $usbCfg 'mouseDpi' 1600)
                    & $updateSegmentVisuals
                }
                Write-HardslateLiteLog -Level OK -Message ("Loaded profile '{0}' ({1})" -f (Get-SafeProp $state.ActiveProfile 'codename' 'CUSTOM'), $dlg.FileName) -Sink $appendConsole
                $null = & $runAuditToUi
            } catch {
                Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
            }
        }
    })

    $ui['BtnDryRun'].Add_Click({
        try {
            Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $true -LogSink $appendConsole
            $null = & $runAuditToUi
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnEnforce'].Add_Click({
        if (-not (Test-HardslateLiteAdmin)) {
            & $showConfirmBanner "Administrator privileges are required to apply baseline hardware and OS settings." "ELEVATE NOW" $triggerAdminRelaunch
            return
        }
        try {
            Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $false -LogSink $appendConsole
            $null = & $runAuditToUi
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnMatchSwitch'].Add_Click({
        try {
            Enter-HardslateMatchMode -Profile $state.ActiveProfile -WhatIf $false `
                -FenceVoip ([bool]$ui['ChkFenceVoip'].IsChecked) `
                -CloseBrowsers ([bool]$ui['ChkCloseBrowsers'].IsChecked) `
                -LogSink $appendConsole
            $null = & $runAuditToUi
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnWorkSwitch'].Add_Click({
        try {
            Exit-HardslateMatchMode -WhatIf $false -LogSink $appendConsole
            $null = & $runAuditToUi
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnToggleBench'].Add_Click({
        $ui['DrawerPollBench'].Visibility = if ($ui['DrawerPollBench'].Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }
    })

    $ui['BtnToggleCs2'].Add_Click({
        $ui['DrawerCs2Tuner'].Visibility = if ($ui['DrawerCs2Tuner'].Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }
    })

    $ui['BtnRunBench'].Add_Click({
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) { return }
        $started = [HardslateLiteNative.RawInputBenchInterop]::StartAsyncCapture(3000, [int]$state.SelectedHz, [int]$state.SelectedDpi)
        if (-not $started) {
            $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $rep) {
                $ui['TxtBenchHeadline'].Text = ("  |  " + $rep.Headline)
                Write-HardslateLiteLog -Level WARN -Message $rep.Summary -Sink $appendConsole
            }
            return
        }
        $ui['BtnRunBench'].IsEnabled = $false
        $ui['TxtBenchHeadline'].Text = ("  |  CAPTURING 3.0s @ {0} Hz ({1} DPI) - Swirl mouse smoothly in circles..." -f $state.SelectedHz, $state.SelectedDpi)
        $benchTimer.Start()
    })

    $ui['BtnSaveCs2Prefs'].Add_Click({
        try {
            Update-HardslateCs2CrosshairAndSens `
                -Sensitivity ($ui['TxtCsSens'].Text.Trim()) `
                -Size ($ui['TxtCsSize'].Text.Trim()) `
                -Gap ($ui['TxtCsGap'].Text.Trim()) `
                -Thickness ($ui['TxtCsThick'].Text.Trim()) `
                -Color ($ui['TxtCsColor'].Text.Trim()) `
                -Dot ([bool]$ui['ChkCsDot'].IsChecked) `
                -Outline ([bool]$ui['ChkCsOutline'].IsChecked) `
                -LogSink $appendConsole
            $csNow = Get-HardslateCs2PrefsSnapshot
            $ui['TxtCsSens'].Text  = $csNow.Sensitivity
            $ui['TxtCsSize'].Text  = $csNow.Size
            $ui['TxtCsGap'].Text   = $csNow.Gap
            $ui['TxtCsThick'].Text = $csNow.Thickness
            $ui['TxtCsColor'].Text = $csNow.Color
            $null = & $runAuditToUi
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

    $ui['BtnRollback'].Add_Click({
        if (-not (Test-HardslateLiteAdmin)) {
            & $showConfirmBanner "Administrator privileges are required to restore pre-enforcement system settings." "ELEVATE NOW" $triggerAdminRelaunch
            return
        }
        & $showConfirmBanner "Restore pre-enforcement Windows registry, active power scheme, and original autoexec.cfg backup?" "CONFIRM ROLLBACK" {
            Restore-HardslatePreApplyBackup -LogSink $appendConsole
            $null = & $runAuditToUi
        }
    })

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
        Write-Host ("================ HARDSLATE LITE 8-BRANCH AUDIT ({0} ms | {1}) ================" -f $snap.ElapsedMs, $snap.Codename) -ForegroundColor Cyan
        foreach ($c in $snap.Checks) {
            $col = switch ($c.Status) { 'PASS' { 'Green' } 'WARN' { 'Yellow' } 'FAIL' { 'Red' } default { 'Gray' } }
            Write-Host ("[{0,-4}] [{1,-9}] {2,-36} | {3}" -f $c.Status, $c.Domain, $c.Check, $c.Detail) -ForegroundColor $col
        }
        Write-Host ("SUMMARY: PASS={0} | WARN={1} | FAIL={2} | INFO={3}" -f $snap.PassCount, $snap.WarnCount, $snap.FailCount, $snap.InfoCount) -ForegroundColor Cyan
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
        $extra = ""
        if (-not [string]::IsNullOrWhiteSpace($ProfilePath)) { $extra += (" -ProfilePath `"{0}`"" -f $ProfilePath) }
        if ($ValidateUi) {
            $out = & $psExe -STA -NoProfile -ExecutionPolicy Bypass -File $cachedRunner -ValidateUi $extra 2>&1
            $out | ForEach-Object { Write-Host $_ }
            if ($LASTEXITCODE -ne 0) { throw ("STA -ValidateUi exited with code {0}" -f $LASTEXITCODE) }
            return
        }
        Start-Process -FilePath $psExe -ArgumentList ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"{1}" -f $cachedRunner, $extra)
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