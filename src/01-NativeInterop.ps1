# ============================================================================
# HARDSLATE // MODULE 01: RING-3 NATIVE WIN32 & COM INTEROP (PS 5.1 / C# 5.0)
# 100% User-Mode Ring-3 | Zero .sys Drivers | Zero Process Injection | 7-Bit ASCII
# ============================================================================

$script:HardslateLiteVersion = "1.5.0"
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
    if ($WhatIf) {
        if ($null -ne $ChangeList) {
            $null = $ChangeList.Add([PSCustomObject]@{
                Domain       = $Domain
                Target       = ("{0} [{1}]" -f $Path, $Name)
                Before       = $beforeStr
                After        = $afterStr
                AutoRollback = $true
            })
        }
        Write-HardslateLiteLog -Level 'DRYRUN' -Message ("Would set: {0} [{1}] ({2}) = {3} (was {4})" -f $Path, $Name, $Kind, $afterStr, $beforeStr) -Sink $LogSink
        return $true
    }
    $writeVal = $Value
    if ($Kind -eq 'DWord') {
        $writeVal = [BitConverter]::ToInt32([BitConverter]::GetBytes([int64]$Value), 0)
    }
    if (-not (Test-Path -LiteralPath $Path)) {
        $null = New-Item -Path $Path -Force -ErrorAction Stop
    }
    Set-ItemProperty -LiteralPath $Path -Name $Name -Value $writeVal -Type $Kind -Force -ErrorAction Stop
    if ($null -ne $ChangeList) {
        $null = $ChangeList.Add([PSCustomObject]@{
            Domain       = $Domain
            Target       = ("{0} [{1}]" -f $Path, $Name)
            Before       = $beforeStr
            After        = $afterStr
            AutoRollback = $true
        })
    }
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
    $curKind = if ($cur -is [byte[]]) { 'Binary' } elseif ($cur -is [int]) { 'DWord' } else { 'String' }
    $beforeStr = Format-HardslateRegValueForLedger -Value $cur -Kind $curKind
    if ($WhatIf) {
        if ($null -ne $ChangeList) {
            $null = $ChangeList.Add([PSCustomObject]@{
                Domain       = $Domain
                Target       = ("{0} [{1}]" -f $Path, $Name)
                Before       = $beforeStr
                After        = "(removed)"
                AutoRollback = $true
            })
        }
        Write-HardslateLiteLog -Level 'DRYRUN' -Message ("Would remove value: {0} [{1}] (was {2})" -f $Path, $Name, $beforeStr) -Sink $LogSink
        return $true
    }
    try {
        Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -ErrorAction Stop
    } catch {
        Write-HardslateLiteLog -Level 'WARN' -Message ("Failed to remove {0} [{1}]: {2}" -f $Path, $Name, $_.Exception.Message) -Sink $LogSink
        return $false
    }
    if ($null -ne $ChangeList) {
        $null = $ChangeList.Add([PSCustomObject]@{
            Domain       = $Domain
            Target       = ("{0} [{1}]" -f $Path, $Name)
            Before       = $beforeStr
            After        = "(removed)"
            AutoRollback = $true
        })
    }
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
        public int MaxBarMiB { get; set; }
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
        private const uint ALLOC_LOG_CONF = 0x00000002;
        private const uint ResType_Mem = 0x00000001;
        private const uint ResType_MemLarge = 0x00000007;

        private static readonly string[] ReceiverExcludeTokens = new string[] {
            "Webcam", "Camera", "Brio", "Facecam", "Xbox", "Gamepad", "Controller", "Wi-Fi", "Bluetooth"
        };
        private static readonly string[] ExplicitDongleTokens = new string[] {
            "LIGHTSPEED", "HyperSpeed", "HyperPolling", "Receiver", "Dongle"
        };
        private static readonly string[] AudioExcludeTokens = new string[] {
            "Webcam", "Camera", "Brio", "Facecam", "Stream Deck", "Capture"
        };
        private static readonly string[] ImagingCameraTokens = new string[] {
            "Webcam", "Camera", "Brio", "Facecam", "Imaging"
        };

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

        [DllImport("cfgmgr32.dll")]
        private static extern int CM_Get_First_Log_Conf(out IntPtr plcLogConf, uint dnDevInst, uint ulFlags);

        [DllImport("cfgmgr32.dll")]
        private static extern int CM_Free_Log_Conf_Handle(IntPtr lcLogConf);

        [DllImport("cfgmgr32.dll")]
        private static extern int CM_Get_Next_Res_Des(out IntPtr prdResDes, IntPtr rdResDes, uint ForResource, out uint pResourceID, uint ulFlags);

        [DllImport("cfgmgr32.dll")]
        private static extern int CM_Free_Res_Des_Handle(IntPtr rdResDes);

        [DllImport("cfgmgr32.dll")]
        private static extern int CM_Get_Res_Des_Data_Size(out uint pulSize, IntPtr rdResDes, uint ulFlags);

        [DllImport("cfgmgr32.dll")]
        private static extern int CM_Get_Res_Des_Data(IntPtr rdResDes, byte[] Buffer, uint BufferLen, uint ulFlags);

        private static bool ContainsAnyIgnoreCase(string text, string[] tokens)
        {
            if (string.IsNullOrEmpty(text)) return false;
            for (int i = 0; i < tokens.Length; i++)
            {
                if (text.IndexOf(tokens[i], StringComparison.OrdinalIgnoreCase) >= 0)
                    return true;
            }
            return false;
        }

        private static int QueryDisplayMaxBarMiB(uint devInst)
        {
            int maxMiB = 0;
            IntPtr logConf = IntPtr.Zero;
            if (CM_Get_First_Log_Conf(out logConf, devInst, ALLOC_LOG_CONF) != 0 || logConf == IntPtr.Zero)
                return 0;
            try
            {
                uint[] resTypes = new uint[] { ResType_Mem, ResType_MemLarge };
                for (int t = 0; t < resTypes.Length; t++)
                {
                    uint rtWanted = resTypes[t];
                    IntPtr cur = logConf;
                    bool curIsResDes = false;
                    try
                    {
                        while (true)
                        {
                            IntPtr next = IntPtr.Zero;
                            uint outResId = 0;
                            int r = CM_Get_Next_Res_Des(out next, cur, rtWanted, out outResId, 0);
                            if (curIsResDes)
                            {
                                CM_Free_Res_Des_Handle(cur);
                                cur = IntPtr.Zero;
                                curIsResDes = false;
                            }
                            if (r != 0 || next == IntPtr.Zero) break;
                            cur = next;
                            curIsResDes = true;

                            uint sz = 0;
                            if (CM_Get_Res_Des_Data_Size(out sz, cur, 0) == 0 && sz >= 24 && sz <= 65536)
                            {
                                byte[] data = new byte[sz];
                                if (CM_Get_Res_Des_Data(cur, data, sz, 0) == 0)
                                {
                                    ulong allocBase = BitConverter.ToUInt64(data, 8);
                                    ulong allocEnd = BitConverter.ToUInt64(data, 16);
                                    if (allocEnd > allocBase)
                                    {
                                        ulong spanBytes = (allocEnd - allocBase) + 1UL;
                                        if (spanBytes >= 1048576UL && (spanBytes & (spanBytes - 1UL)) == 0UL)
                                        {
                                            ulong mibU64 = spanBytes / 1048576UL;
                                            if (mibU64 <= (ulong)int.MaxValue && (int)mibU64 > maxMiB)
                                            {
                                                maxMiB = (int)mibU64;
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    finally
                    {
                        if (curIsResDes && cur != IntPtr.Zero)
                        {
                            CM_Free_Res_Des_Handle(cur);
                        }
                    }
                }
            }
            catch { }
            finally
            {
                CM_Free_Log_Conf_Handle(logConf);
            }
            return maxMiB;
        }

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
            bool nodeIsAudioClass = string.Equals(cls, "MEDIA", StringComparison.OrdinalIgnoreCase) ||
                                    string.Equals(cls, "AudioEndpoint", StringComparison.OrdinalIgnoreCase);
            bool nodeHasImgCam = string.Equals(cls, "Camera", StringComparison.OrdinalIgnoreCase) ||
                                 string.Equals(cls, "Image", StringComparison.OrdinalIgnoreCase) ||
                                 ContainsAnyIgnoreCase(desc, ImagingCameraTokens);
            bool nodeHasAudioExclude = ContainsAnyIgnoreCase(desc, AudioExcludeTokens);
            if ((nodeIsAudioClass && !nodeHasImgCam) ||
                (!nodeHasAudioExclude && !nodeHasImgCam && (
                    string.Equals(svc, "usbaudio", StringComparison.OrdinalIgnoreCase) ||
                    string.Equals(svc, "usbaudio2", StringComparison.OrdinalIgnoreCase) ||
                    desc.IndexOf("Audio", StringComparison.OrdinalIgnoreCase) >= 0)))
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

                                string combinedLabel = string.Format("{0} {1} {2}", disp, fname, busName);
                                bool topIsAudioClass = string.Equals(cls, "MEDIA", StringComparison.OrdinalIgnoreCase) ||
                                                       string.Equals(cls, "AudioEndpoint", StringComparison.OrdinalIgnoreCase);
                                bool topHasImgCam = string.Equals(cls, "Camera", StringComparison.OrdinalIgnoreCase) ||
                                                    string.Equals(cls, "Image", StringComparison.OrdinalIgnoreCase) ||
                                                    ContainsAnyIgnoreCase(combinedLabel, ImagingCameraTokens);
                                if (isAudio && ContainsAnyIgnoreCase(combinedLabel, AudioExcludeTokens))
                                {
                                    if (!topIsAudioClass || topHasImgCam)
                                    {
                                        isAudio = false;
                                    }
                                }

                                bool isExcludedReceiver = ContainsAnyIgnoreCase(combinedLabel, ReceiverExcludeTokens);
                                bool hasExplicitDongle = ContainsAnyIgnoreCase(combinedLabel, ExplicitDongleTokens);
                                bool hasWirelessHint = hasExplicitDongle ||
                                                       combinedLabel.IndexOf("4K", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                                       combinedLabel.IndexOf("8K", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                                       combinedLabel.IndexOf("Wireless", StringComparison.OrdinalIgnoreCase) >= 0;
                                bool isReceiver = !isHub && !isExcludedReceiver && hasWirelessHint &&
                                                  ((isMouse || isKeyboard) || hasExplicitDongle);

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

                                int maxBarMiB = 0;
                                if (string.Equals(cls, "Display", StringComparison.OrdinalIgnoreCase))
                                {
                                    maxBarMiB = QueryDisplayMaxBarMiB(devInst);
                                }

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
                                p.MaxBarMiB = maxBarMiB;
                                p.LargeBarDetected = (maxBarMiB >= 2048);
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

        private static void AddBitCandidate(List<int> cList, List<int> vList, int cBits, int vBits)
        {
            if (cBits != 16 && cBits != 24 && cBits != 32) return;
            if (vBits != 16 && vBits != 24 && vBits != 32) return;
            if (vBits > cBits) vBits = cBits;
            for (int i = 0; i < cList.Count; i++)
            {
                if (cList[i] == cBits && vList[i] == vBits) return;
            }
            cList.Add(cBits);
            vList.Add(vBits);
        }

        private static bool RestoreSysFxValue(IPolicyConfigNative policy, string deviceId, int restoreDisableSysFx)
        {
            AUDIO_PROPERTYKEY pkFx = new AUDIO_PROPERTYKEY { fmtid = PKEY_DisableSysFx_Fmt, pid = 5 };
            if (restoreDisableSysFx == -1)
            {
                AUDIO_PROPVARIANT pvEmpty = new AUDIO_PROPVARIANT { vt = 0 };
                int hrEmpty = policy.SetPropertyValue(deviceId, 1, ref pkFx, ref pvEmpty);
                if (hrEmpty == 0) return true;
                AUDIO_PROPVARIANT pvZero = new AUDIO_PROPVARIANT { vt = 19, uintVal = 0 };
                int hrZero = policy.SetPropertyValue(deviceId, 1, ref pkFx, ref pvZero);
                return (hrZero >= 0);
            }
            if (restoreDisableSysFx >= 0)
            {
                AUDIO_PROPVARIANT pvFx = new AUDIO_PROPVARIANT { vt = 19, uintVal = (uint)restoreDisableSysFx };
                int hrFx = policy.SetPropertyValue(deviceId, 1, ref pkFx, ref pvFx);
                return (hrFx >= 0);
            }
            return true;
        }

        private static AudioApplyResult ConfigureEndpointInternal(string deviceId, int sampleRateHz, int preferredBits, int preferredContainerBits, bool disableSysFx)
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
                    bool hasExtMask = false;
                    if (curDev.wFormatTag == 0xFFFE && curDev.cbSize >= 22)
                    {
                        WAVEFORMATEXTENSIBLE curExt = (WAVEFORMATEXTENSIBLE)Marshal.PtrToStructure(pRef, typeof(WAVEFORMATEXTENSIBLE));
                        if (ch == 1 || curExt.dwChannelMask != 0)
                        {
                            chMask = curExt.dwChannelMask;
                            hasExtMask = true;
                        }
                    }
                    if (!hasExtMask && pMix != IntPtr.Zero && pMix != pRef)
                    {
                        WAVEFORMATEX curMix = (WAVEFORMATEX)Marshal.PtrToStructure(pMix, typeof(WAVEFORMATEX));
                        if (curMix.wFormatTag == 0xFFFE && curMix.cbSize >= 22)
                        {
                            WAVEFORMATEXTENSIBLE curMixExt = (WAVEFORMATEXTENSIBLE)Marshal.PtrToStructure(pMix, typeof(WAVEFORMATEXTENSIBLE));
                            if (ch == 1 || curMixExt.dwChannelMask != 0)
                            {
                                chMask = curMixExt.dwChannelMask;
                            }
                        }
                    }

                    List<int> cList = new List<int>();
                    List<int> vList = new List<int>();
                    if (preferredContainerBits > 0)
                    {
                        int firstValid = (preferredBits > 0) ? Math.Min(preferredBits, preferredContainerBits) : preferredContainerBits;
                        AddBitCandidate(cList, vList, preferredContainerBits, firstValid);
                    }
                    if (preferredBits >= 32)
                    {
                        AddBitCandidate(cList, vList, 32, 32);
                        AddBitCandidate(cList, vList, 24, 24);
                        AddBitCandidate(cList, vList, 16, 16);
                    }
                    else if (preferredBits >= 24)
                    {
                        AddBitCandidate(cList, vList, 32, 24);
                        AddBitCandidate(cList, vList, 24, 24);
                        AddBitCandidate(cList, vList, 16, 16);
                    }
                    else
                    {
                        AddBitCandidate(cList, vList, 16, 16);
                        AddBitCandidate(cList, vList, 32, 24);
                        AddBitCandidate(cList, vList, 24, 24);
                    }

                    int sz = Marshal.SizeOf(typeof(WAVEFORMATEXTENSIBLE));
                    int lastHr = -1;

                    for (int k = 0; k < cList.Count; k++)
                    {
                        ushort cBits = (ushort)cList[k];
                        ushort vBits = (ushort)vList[k];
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

                    if (!fmtOk && (ch == 1 || ch == 2))
                    {
                        ushort pcmBits = 16;
                        ushort pcmBlk = (ushort)(ch * 2);
                        WAVEFORMATEX pcmFmt = new WAVEFORMATEX
                        {
                            wFormatTag = 1,
                            nChannels = ch,
                            nSamplesPerSec = (uint)sampleRateHz,
                            wBitsPerSample = pcmBits,
                            nBlockAlign = pcmBlk,
                            nAvgBytesPerSec = (uint)(sampleRateHz * pcmBlk),
                            cbSize = 0
                        };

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

                        IntPtr pTarget = Marshal.AllocCoTaskMem(Marshal.SizeOf(typeof(WAVEFORMATEX)));
                        IntPtr pNewMix = Marshal.AllocCoTaskMem(sz);
                        try
                        {
                            Marshal.StructureToPtr(pcmFmt, pTarget, false);
                            Marshal.StructureToPtr(mixExt, pNewMix, false);
                            int hrSet = policy.SetDeviceFormat(deviceId, pTarget, pNewMix);
                            lastHr = hrSet;
                            if (hrSet == 0)
                            {
                                fmtOk = true;
                                res.AppliedRateHz = sampleRateHz;
                                res.AppliedValidBits = 16;
                                res.AppliedContainerBits = 16;
                                notes.Add(string.Format("{0}Hz/16b(PCM)", sampleRateHz));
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

        public static AudioApplyResult ConfigureEndpoint(string deviceId, int sampleRateHz, int preferredBits, bool disableSysFx)
        {
            return ConfigureEndpointInternal(deviceId, sampleRateHz, preferredBits, 0, disableSysFx);
        }

        public static bool RestoreEndpointFormatAndSysFx(string deviceId, int sampleRateHz, int bitsPerSample, int restoreDisableSysFx)
        {
            return RestoreEndpointFormatAndSysFx(deviceId, sampleRateHz, bitsPerSample, 0, restoreDisableSysFx);
        }

        public static bool RestoreEndpointFormatAndSysFx(string deviceId, int sampleRateHz, int bitsPerSample, int containerBits, int restoreDisableSysFx)
        {
            if (string.IsNullOrEmpty(deviceId)) return false;
            bool fmtOk = false;
            if (sampleRateHz > 0 && bitsPerSample > 0)
            {
                try
                {
                    AudioApplyResult ar = ConfigureEndpointInternal(deviceId, sampleRateHz, bitsPerSample, containerBits, false);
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
                bool fxOk = RestoreSysFxValue(policy, deviceId, restoreDisableSysFx);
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
                bool fxOk = RestoreSysFxValue(policy, deviceId, restoreDisableSysFx);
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
        public int MaxSupportedHzAtCurrentRes { get; set; }
        public bool HdrSupported { get; set; }
        public bool HdrEnabled { get; set; }
        public int DpiScalePercent { get; set; }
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
        private const int DISPLAYCONFIG_DEVICE_INFO_GET_ADVANCED_COLOR_INFO = 9;
        private const int DISPLAYCONFIG_DEVICE_INFO_GET_DPI_SCALE = -3;
        private const int ERROR_INSUFFICIENT_BUFFER = 122;
        private const int PATH_SIZE = 72;
        private const int MODE_SIZE = 64;
        private const int ENUM_CURRENT_SETTINGS = -1;
        private const uint DM_PELSWIDTH = 0x00080000;
        private const uint DM_PELSHEIGHT = 0x00100000;
        private const uint DM_DISPLAYFREQUENCY = 0x00400000;
        private static readonly int[] DpiScaleTable = new int[] { 100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500 };

        public static int LastRefreshEnforceRc { get; private set; }

        [StructLayout(LayoutKind.Sequential)]
        private struct LUID { public uint LowPart; public int HighPart; }

        [StructLayout(LayoutKind.Sequential)]
        private struct POINT { public int X; public int Y; }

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

        [StructLayout(LayoutKind.Sequential)]
        private struct DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO
        {
            public DISPLAYCONFIG_DEVICE_INFO_HEADER header;
            public uint value;
            public int colorEncoding;
            public uint bitsPerColorChannel;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct DISPLAYCONFIG_SOURCE_DPI_SCALE_GET
        {
            public DISPLAYCONFIG_DEVICE_INFO_HEADER header;
            public int minScaleRel;
            public int curScaleRel;
            public int maxScaleRel;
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

        [DllImport("user32.dll", EntryPoint = "DisplayConfigGetDeviceInfo")]
        private static extern int DisplayConfigGetAdvancedColorInfo(ref DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO requestPacket);

        [DllImport("user32.dll", EntryPoint = "DisplayConfigGetDeviceInfo")]
        private static extern int DisplayConfigGetDpiScale(ref DISPLAYCONFIG_SOURCE_DPI_SCALE_GET requestPacket);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern bool EnumDisplaySettingsEx(string lpszDeviceName, int iModeNum, ref DEVMODE lpDevMode, uint dwFlags);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int ChangeDisplaySettingsEx(string lpszDeviceName, ref DEVMODE lpDevMode, IntPtr hwnd, uint dwflags, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern IntPtr MonitorFromPoint(POINT pt, uint dwFlags);

        [DllImport("shcore.dll")]
        private static extern int GetDpiForMonitor(IntPtr hmonitor, int dpiType, out uint dpiX, out uint dpiY);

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

        private static void QueryHdrStatus(LUID adapterId, uint targetId, out bool hdrSupported, out bool hdrEnabled)
        {
            hdrSupported = false;
            hdrEnabled = false;
            try
            {
                DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO req = new DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO();
                req.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_ADVANCED_COLOR_INFO;
                req.header.size = 32;
                req.header.adapterId = adapterId;
                req.header.id = targetId;
                if (DisplayConfigGetAdvancedColorInfo(ref req) == 0)
                {
                    hdrSupported = ((req.value & 0x1u) != 0u);
                    hdrEnabled = ((req.value & 0x2u) != 0u);
                }
            }
            catch { }
        }

        private static int QueryDpiScalePercent(LUID sourceAdapterId, uint sourceId, string gdiName, bool isActive)
        {
            if (!isActive) return 100;
            try
            {
                DISPLAYCONFIG_SOURCE_DPI_SCALE_GET req = new DISPLAYCONFIG_SOURCE_DPI_SCALE_GET();
                req.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_DPI_SCALE;
                req.header.size = (uint)Marshal.SizeOf(typeof(DISPLAYCONFIG_SOURCE_DPI_SCALE_GET));
                req.header.adapterId = sourceAdapterId;
                req.header.id = sourceId;
                if (DisplayConfigGetDpiScale(ref req) == 0)
                {
                    int idx = req.curScaleRel - req.minScaleRel;
                    if (idx >= 0 && idx < DpiScaleTable.Length)
                        return DpiScaleTable[idx];
                }
            }
            catch { }

            if (!string.IsNullOrEmpty(gdiName))
            {
                try
                {
                    DEVMODE cur = new DEVMODE();
                    cur.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
                    if (EnumDisplaySettingsEx(gdiName, ENUM_CURRENT_SETTINGS, ref cur, 0))
                    {
                        POINT pt = new POINT { X = cur.dmPositionX + 1, Y = cur.dmPositionY + 1 };
                        IntPtr hMon = MonitorFromPoint(pt, 0);
                        if (hMon != IntPtr.Zero)
                        {
                            uint dx, dy;
                            if (GetDpiForMonitor(hMon, 0, out dx, out dy) == 0 && dx >= 96 && dx <= 480)
                            {
                                return (int)Math.Round(dx * 100.0 / 96.0);
                            }
                        }
                    }
                }
                catch { }
            }
            return 100;
        }

        private static void QueryGdiRefreshCaps(string gdiName, int curWidth, int curHeight, out int maxOverallHz, out int maxAtCurResHz)
        {
            maxOverallHz = 0;
            maxAtCurResHz = 0;
            if (string.IsNullOrEmpty(gdiName)) return;
            if (curWidth <= 0 || curHeight <= 0)
            {
                DEVMODE cur = new DEVMODE();
                cur.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
                if (EnumDisplaySettingsEx(gdiName, ENUM_CURRENT_SETTINGS, ref cur, 0))
                {
                    curWidth = (int)cur.dmPelsWidth;
                    curHeight = (int)cur.dmPelsHeight;
                }
            }
            int maxAny = 0;
            for (int m = 0; ; m++)
            {
                DEVMODE dm = new DEVMODE();
                dm.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
                if (!EnumDisplaySettingsEx(gdiName, m, ref dm, 0)) break;
                int f = (int)dm.dmDisplayFrequency;
                if (f > maxAny) maxAny = f;
                if ((dm.dmDisplayFlags & 0x2u) != 0u) continue;
                if (f > maxOverallHz) maxOverallHz = f;
                if (curWidth > 0 && curHeight > 0 &&
                    (int)dm.dmPelsWidth == curWidth && (int)dm.dmPelsHeight == curHeight &&
                    f > maxAtCurResHz)
                {
                    maxAtCurResHz = f;
                }
            }
            if (maxOverallHz == 0) maxOverallHz = maxAny;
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

                    int maxHz = 0;
                    int maxAtCurResHz = 0;
                    if (isActive)
                    {
                        QueryGdiRefreshCaps(gdi, width, height, out maxHz, out maxAtCurResHz);
                    }
                    bool hdrSupported = false;
                    bool hdrEnabled = false;
                    QueryHdrStatus(tLuid, targetId, out hdrSupported, out hdrEnabled);
                    int dpiPct = QueryDpiScalePercent(sLuid, sourceId, gdi, isActive);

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
                                    if (maxAtCurResHz > list[k].MaxSupportedHzAtCurrentRes) list[k].MaxSupportedHzAtCurrentRes = maxAtCurResHz;
                                    if (width > 0) { list[k].Width = width; list[k].Height = height; }
                                    list[k].HdrSupported = hdrSupported;
                                    list[k].HdrEnabled = hdrEnabled;
                                    list[k].DpiScalePercent = dpiPct;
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
                    d.MaxSupportedHzAtCurrentRes = maxAtCurResHz;
                    d.HdrSupported = hdrSupported;
                    d.HdrEnabled = hdrEnabled;
                    d.DpiScalePercent = dpiPct;
                    list.Add(d);
                }
            }
            catch { }
            return list.ToArray();
        }

        public static double GetCurrentRefreshHz(string nameSubstring)
        {
            try
            {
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

                    uint num = BitConverter.ToUInt32(pathBytes, off + 48);
                    uint den = BitConverter.ToUInt32(pathBytes, off + 52);
                    if (den > 0 && num > 0)
                        return Math.Round((double)num / den, 2);

                    string gdi = GetSourceGdi(sLuid, sourceId);
                    if (!string.IsNullOrEmpty(gdi))
                    {
                        DEVMODE cur = new DEVMODE();
                        cur.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
                        if (EnumDisplaySettingsEx(gdi, ENUM_CURRENT_SETTINGS, ref cur, 0))
                            return (double)cur.dmDisplayFrequency;
                    }
                    return 0.0;
                }
            }
            catch { }
            return 0.0;
        }

        public static string GetCurrentGdiName(string nameSubstring)
        {
            try
            {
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
                    return GetSourceGdi(sLuid, sourceId);
                }
            }
            catch { }
            return "";
        }

        public static int SetDisplayRefreshHz(string gdiName, int targetHz)
        {
            if (targetHz <= 0) return 0;
            if (string.IsNullOrEmpty(gdiName)) return -2;
            DEVMODE cur = new DEVMODE();
            cur.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
            if (!EnumDisplaySettingsEx(gdiName, ENUM_CURRENT_SETTINGS, ref cur, 0)) return -3;
            if (Math.Abs((int)cur.dmDisplayFrequency - targetHz) <= 1) return 0;

            DEVMODE best = new DEVMODE();
            bool found = false;
            int bestDiff = int.MaxValue;
            uint minHz = (uint)Math.Max(1, targetHz - 1);
            uint maxHz = (uint)(targetHz + 2);
            for (int m = 0; ; m++)
            {
                DEVMODE cand = new DEVMODE();
                cand.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
                if (!EnumDisplaySettingsEx(gdiName, m, ref cand, 0)) break;
                if (cand.dmPelsWidth != cur.dmPelsWidth || cand.dmPelsHeight != cur.dmPelsHeight) continue;
                if (cand.dmBitsPerPel != cur.dmBitsPerPel) continue;
                if ((cand.dmDisplayFlags & 0x2u) != 0u) continue;
                if (cand.dmDisplayFrequency < minHz || cand.dmDisplayFrequency > maxHz) continue;
                int diff = Math.Abs((int)cand.dmDisplayFrequency - targetHz);
                if (!found || diff < bestDiff)
                {
                    best = cand;
                    bestDiff = diff;
                    found = true;
                    if (diff == 0) break;
                }
            }
            if (!found) return -4;

            best.dmFields = DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY;
            return ChangeDisplaySettingsEx(gdiName, ref best, IntPtr.Zero, 0, IntPtr.Zero);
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

        private static bool TryGetPrimaryLuid(out long luid64)
        {
            luid64 = 0;
            try
            {
                uint np, nm;
                byte[] pb, mb;
                QuerySafe(QDC_ONLY_ACTIVE_PATHS, out np, out pb, out nm, out mb);
                if (np > 0)
                {
                    uint lo = BitConverter.ToUInt32(pb, 0);
                    int hi = BitConverter.ToInt32(pb, 4);
                    luid64 = ((long)hi << 32) | lo;
                    return true;
                }
            }
            catch { }
            return false;
        }

        private static long ReadLuid64(byte[] buf, int offset)
        {
            uint lo = BitConverter.ToUInt32(buf, offset);
            int hi = BitConverter.ToInt32(buf, offset + 4);
            return ((long)hi << 32) | lo;
        }

        private static void WriteLuid64(byte[] buf, int offset, long luid64)
        {
            uint lo = (uint)(luid64 & 0xFFFFFFFFL);
            int hi = (int)(luid64 >> 32);
            Buffer.BlockCopy(BitConverter.GetBytes(lo), 0, buf, offset, 4);
            Buffer.BlockCopy(BitConverter.GetBytes(hi), 0, buf, offset + 4, 4);
        }

        public static int RestoreLayout(int pathCount, int modeCount, string pathsBase64, string modesBase64)
        {
            if (pathCount <= 0 || modeCount < 0 || string.IsNullOrEmpty(pathsBase64))
                return -87;
            byte[] paths;
            byte[] modes;
            try
            {
                paths = Convert.FromBase64String(pathsBase64);
                modes = string.IsNullOrEmpty(modesBase64) ? new byte[0] : Convert.FromBase64String(modesBase64);
            }
            catch
            {
                return -87;
            }
            long reqPathBytes = (long)pathCount * PATH_SIZE;
            long reqModeBytes = (long)modeCount * MODE_SIZE;
            if (paths.Length < reqPathBytes || modes.Length < reqModeBytes)
                return -87;

            byte[] modeArg = (modeCount > 0) ? modes : null;
            int rc = SetDisplayConfig((uint)pathCount, paths, (uint)modeCount, modeArg,
                SDC_APPLY | SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_ALLOW_CHANGES);
            if (rc == 0) return 0;

            try
            {
                HashSet<long> distinctSavedLuids = new HashSet<long>();
                for (int i = 0; i < pathCount; i++)
                {
                    int off = i * PATH_SIZE;
                    distinctSavedLuids.Add(ReadLuid64(paths, off + 0));
                    distinctSavedLuids.Add(ReadLuid64(paths, off + 20));
                }

                Dictionary<long, long> luidMap = new Dictionary<long, long>();
                Dictionary<int, long> perPathTargetLuid = new Dictionary<int, long>();

                uint liveNp, liveNm;
                byte[] livePb, liveMb;
                QuerySafe(QDC_ALL_PATHS, out liveNp, out livePb, out liveNm, out liveMb);

                Dictionary<uint, HashSet<long>> availTargetToLuids = new Dictionary<uint, HashSet<long>>();
                Dictionary<uint, HashSet<long>> allTargetToLuids = new Dictionary<uint, HashSet<long>>();
                for (int i = 0; i < (int)liveNp; i++)
                {
                    int off = i * PATH_SIZE;
                    long liveTLuid = ReadLuid64(livePb, off + 20);
                    uint liveTargetId = BitConverter.ToUInt32(livePb, off + 28);
                    int avail = BitConverter.ToInt32(livePb, off + 60);
                    uint pFlags = BitConverter.ToUInt32(livePb, off + 68);
                    bool isActive = ((pFlags & DISPLAYCONFIG_PATH_ACTIVE) != 0);

                    HashSet<long> setAll;
                    if (!allTargetToLuids.TryGetValue(liveTargetId, out setAll))
                    {
                        setAll = new HashSet<long>();
                        allTargetToLuids[liveTargetId] = setAll;
                    }
                    setAll.Add(liveTLuid);

                    if (avail != 0 || isActive)
                    {
                        HashSet<long> setAvail;
                        if (!availTargetToLuids.TryGetValue(liveTargetId, out setAvail))
                        {
                            setAvail = new HashSet<long>();
                            availTargetToLuids[liveTargetId] = setAvail;
                        }
                        setAvail.Add(liveTLuid);
                    }
                }

                for (int i = 0; i < pathCount; i++)
                {
                    int off = i * PATH_SIZE;
                    long savedSLuid = ReadLuid64(paths, off + 0);
                    long savedTLuid = ReadLuid64(paths, off + 20);
                    uint savedTargetId = BitConverter.ToUInt32(paths, off + 28);

                    HashSet<long> matches = null;
                    if (!availTargetToLuids.TryGetValue(savedTargetId, out matches) || matches.Count == 0)
                    {
                        allTargetToLuids.TryGetValue(savedTargetId, out matches);
                    }
                    if (matches != null && matches.Count == 1)
                    {
                        long matchedLiveLuid = 0;
                        foreach (long ml in matches) { matchedLiveLuid = ml; break; }
                        perPathTargetLuid[i] = matchedLiveLuid;
                        if (!luidMap.ContainsKey(savedTLuid)) luidMap[savedTLuid] = matchedLiveLuid;
                        if (savedSLuid == savedTLuid && !luidMap.ContainsKey(savedSLuid)) luidMap[savedSLuid] = matchedLiveLuid;
                    }
                }

                if (distinctSavedLuids.Count == 1 && luidMap.Count == 0)
                {
                    long primaryLive;
                    if (TryGetPrimaryLuid(out primaryLive))
                    {
                        foreach (long onlySaved in distinctSavedLuids)
                        {
                            luidMap[onlySaved] = primaryLive;
                            break;
                        }
                    }
                }

                bool patchedAny = false;
                for (int i = 0; i < pathCount; i++)
                {
                    int off = i * PATH_SIZE;
                    long savedSLuid = ReadLuid64(paths, off + 0);
                    long savedTLuid = ReadLuid64(paths, off + 20);

                    long newSLuid;
                    if (luidMap.TryGetValue(savedSLuid, out newSLuid) && newSLuid != savedSLuid)
                    {
                        WriteLuid64(paths, off + 0, newSLuid);
                        patchedAny = true;
                    }

                    long newTLuid;
                    if (perPathTargetLuid.TryGetValue(i, out newTLuid))
                    {
                        if (newTLuid != savedTLuid)
                        {
                            WriteLuid64(paths, off + 20, newTLuid);
                            patchedAny = true;
                        }
                    }
                    else if (luidMap.TryGetValue(savedTLuid, out newTLuid) && newTLuid != savedTLuid)
                    {
                        WriteLuid64(paths, off + 20, newTLuid);
                        patchedAny = true;
                    }
                }
                for (int j = 0; j < modeCount; j++)
                {
                    int mOff = j * MODE_SIZE;
                    long savedMLuid = ReadLuid64(modes, mOff + 8);
                    long newMLuid;
                    if (luidMap.TryGetValue(savedMLuid, out newMLuid) && newMLuid != savedMLuid)
                    {
                        WriteLuid64(modes, mOff + 8, newMLuid);
                        patchedAny = true;
                    }
                }

                if (patchedAny)
                {
                    rc = SetDisplayConfig((uint)pathCount, paths, (uint)modeCount, modeArg,
                        SDC_APPLY | SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_ALLOW_CHANGES);
                }
            }
            catch { }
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
                if (cur.dmDisplayFrequency >= (uint)Math.Max(1, targetHz - 1)) return 0;

                DEVMODE best = new DEVMODE();
                DEVMODE fb = new DEVMODE();
                bool found = false;
                bool foundFb = false;
                uint minHz = (uint)Math.Max(1, targetHz - 1);
                uint maxHz = (uint)(targetHz + 2);
                for (int m = 0; ; m++)
                {
                    DEVMODE cand = new DEVMODE();
                    cand.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
                    if (!EnumDisplaySettingsEx(gdi, m, ref cand, 0)) break;
                    if (cand.dmBitsPerPel != cur.dmBitsPerPel) continue;
                    if ((cand.dmDisplayFlags & 0x2u) != 0u) continue;
                    bool hzOk = (cand.dmDisplayFrequency >= minHz && cand.dmDisplayFrequency <= maxHz);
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
            LastRefreshEnforceRc = 0;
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
                int enfRc = -1;
                for (int attempt = 0; attempt <= 6; attempt++)
                {
                    if (attempt > 0) Thread.Sleep(100);
                    try
                    {
                        enfRc = EnforceRefreshRate(nameSubstring, targetHz, 1920, 1080);
                    }
                    catch
                    {
                        enfRc = -5;
                    }
                    if (enfRc == 0) break;
                }
                LastRefreshEnforceRc = enfRc;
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
            if (settingIds == null || settingIds.Length == 0) return map;
            try
            {
                IntPtr pInit = NvApiQueryInterface(0x0150E828u);
                if (pInit == IntPtr.Zero) { errorOut = "nvapi unavailable"; return map; }
                NvApiInitDel fnInit = (NvApiInitDel)Marshal.GetDelegateForFunctionPointer(pInit, typeof(NvApiInitDel));
                int rc = fnInit();
                if (rc != 0) { errorOut = "NvAPI_Initialize=" + rc; return map; }

                IntPtr pCreate  = NvApiQueryInterface(0x0694D52Eu);
                IntPtr pDestroy = NvApiQueryInterface(0xDAD9CFF8u);
                IntPtr pLoad    = NvApiQueryInterface(0x375DBD6Bu);
                IntPtr pFind    = NvApiQueryInterface(0x7E4A9A0Bu);
                IntPtr pBase    = NvApiQueryInterface(0xDA8466A0u);
                IntPtr pGet     = NvApiQueryInterface(0xEA99498Du);
                if (pCreate == IntPtr.Zero || pDestroy == IntPtr.Zero || pLoad == IntPtr.Zero ||
                    pFind == IntPtr.Zero || pBase == IntPtr.Zero || pGet == IntPtr.Zero)
                {
                    errorOut = "nvapi DRS interface incomplete";
                    return map;
                }

                DrsCreateSessionDel fnCreate = (DrsCreateSessionDel)Marshal.GetDelegateForFunctionPointer(pCreate, typeof(DrsCreateSessionDel));
                DrsDestroySessionDel fnDestroy = (DrsDestroySessionDel)Marshal.GetDelegateForFunctionPointer(pDestroy, typeof(DrsDestroySessionDel));
                DrsLoadSettingsDel fnLoad = (DrsLoadSettingsDel)Marshal.GetDelegateForFunctionPointer(pLoad, typeof(DrsLoadSettingsDel));
                DrsFindProfileDel fnFind = (DrsFindProfileDel)Marshal.GetDelegateForFunctionPointer(pFind, typeof(DrsFindProfileDel));
                DrsGetBaseDel fnBase = (DrsGetBaseDel)Marshal.GetDelegateForFunctionPointer(pBase, typeof(DrsGetBaseDel));
                DrsGetSettingDel fnGet = (DrsGetSettingDel)Marshal.GetDelegateForFunctionPointer(pGet, typeof(DrsGetSettingDel));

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
                        IntPtr hProf = IntPtr.Zero;
                        string[] profileNames = new string[] { "Counter-strike 2", "Counter-Strike 2" };
                        for (int pn = 0; pn < profileNames.Length; pn++)
                        {
                            byte[] nameBytes = new byte[4096];
                            byte[] cs2Bytes = Encoding.Unicode.GetBytes(profileNames[pn]);
                            Buffer.BlockCopy(cs2Bytes, 0, nameBytes, 0, cs2Bytes.Length);
                            Marshal.Copy(nameBytes, 0, pName, 4096);
                            IntPtr foundProf = IntPtr.Zero;
                            if (fnFind(hSess, pName, out foundProf) == 0 && foundProf != IntPtr.Zero)
                            {
                                hProf = foundProf;
                                break;
                            }
                        }
                        if (hProf == IntPtr.Zero) hProf = hBase;
                        if (hProf == IntPtr.Zero) { errorOut = "DRS profile unavailable"; return map; }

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
                            else if (hBase != IntPtr.Zero && hProf != hBase)
                            {
                                Marshal.Copy(blank, 0, pBuf, 12320);
                                dummy = 0;
                                int r2 = fnGet(hSess, hBase, sid, pBuf, ref dummy);
                                if (r2 == 0)
                                {
                                    map[sid] = (uint)Marshal.ReadInt32(pBuf, 8220);
                                }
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
        public double P99IntervalUs { get; set; }
        public double P999IntervalUs { get; set; }
        public double PeakStallUs { get; set; }
        public string DominantDeviceHandle { get; set; }
        public int DeviceCount { get; set; }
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
            public IntPtr HDevice;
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
            private IntPtr _buf;
            private readonly uint _hdrSize;

            public SinkWin()
            {
                _buf = Marshal.AllocHGlobal(128);
                _hdrSize = (uint)Marshal.SizeOf(typeof(RAWINPUTHEADER));
                try
                {
                    CreateParams cp = new CreateParams();
                    cp.Caption = "HardslateLiteRawInputSink";
                    cp.Parent = new IntPtr(-3); // HWND_MESSAGE
                    CreateHandle(cp);
                }
                catch
                {
                    Dispose();
                    throw;
                }
            }

            protected override void WndProc(ref Message m)
            {
                if (m.Msg == WM_INPUT)
                {
                    if (_buf != IntPtr.Zero)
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
                                    pt.HDevice = hdr.hDevice;
                                    Samples.Add(pt);
                                }
                            }
                        }
                    }
                    return;
                }
                base.WndProc(ref m);
            }

            public void Dispose()
            {
                if (Handle != IntPtr.Zero)
                {
                    try { DestroyHandle(); } catch { }
                }
                IntPtr b = Interlocked.Exchange(ref _buf, IntPtr.Zero);
                if (b != IntPtr.Zero)
                {
                    Marshal.FreeHGlobal(b);
                }
            }
        }

        private static int s_isRunning;
        private static volatile int s_liveElapsedMs;
        private static volatile int s_livePackets;
        private static volatile PollBenchReport s_lastReport;

        public static bool IsCaptureRunning { get { return Interlocked.CompareExchange(ref s_isRunning, 0, 0) != 0; } }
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
                if (sink.Handle == IntPtr.Zero)
                {
                    return new PollBenchReport
                    {
                        Success = false, TargetHz = targetHz, MouseDpi = mouseDpi,
                        Verdict = "FAIL", Headline = "ERROR - Failed to create raw input sink window",
                        Summary = "Sink window handle is zero."
                    };
                }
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
            if (targetHz < 500) targetHz = 1000;
            if (mouseDpi < 200) mouseDpi = 1600;
            if (Interlocked.CompareExchange(ref s_isRunning, 1, 0) != 0)
                return false;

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
                Interlocked.Exchange(ref s_isRunning, 0);
                return false;
            }

            s_liveElapsedMs = 0;
            s_livePackets = 0;
            s_lastReport = null;

            try
            {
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
                        Interlocked.Exchange(ref s_isRunning, 0);
                    }
                });
                worker.IsBackground = true;
                worker.SetApartmentState(ApartmentState.STA);
                worker.Start();
                return true;
            }
            catch (Exception ex)
            {
                s_lastReport = new PollBenchReport { Success = false, TargetHz = targetHz, MouseDpi = mouseDpi, Verdict = "FAIL", Headline = "ERROR - " + ex.Message, Summary = ex.Message };
                Interlocked.Exchange(ref s_isRunning, 0);
                return false;
            }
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
            if (Interlocked.CompareExchange(ref s_isRunning, 1, 0) != 0)
            {
                return new PollBenchReport
                {
                    Success = false, TargetHz = targetHz, MouseDpi = mouseDpi,
                    Verdict = "WARN", Headline = "BUSY - Raw input capture already running",
                    Summary = "Wait for active capture to complete."
                };
            }

            PollBenchReport result = null;
            try
            {
                Thread worker = new Thread(delegate()
                {
                    result = ExecuteCaptureWorker(durationMs, targetHz, mouseDpi, false);
                });
                worker.IsBackground = true;
                worker.SetApartmentState(ApartmentState.STA);
                worker.Start();
                worker.Join(durationMs + 2500);
            }
            finally
            {
                Interlocked.Exchange(ref s_isRunning, 0);
            }
            return result ?? new PollBenchReport { Success = false, Verdict = "FAIL", Headline = "TIMEOUT", Summary = "Benchmark worker timed out." };
        }

        private static PollBenchReport Analyze(List<SamplePt> rawSamples, double elapsedMs, int targetHz, int mouseDpi)
        {
            double targetUs = Math.Round(1000000.0 / targetHz, 1);
            double reqIps = Math.Round((double)targetHz / mouseDpi, 2);

            Dictionary<long, int> devCounts = new Dictionary<long, int>();
            for (int i = 0; i < rawSamples.Count; i++)
            {
                long h = rawSamples[i].HDevice.ToInt64();
                int cnt;
                if (devCounts.TryGetValue(h, out cnt)) devCounts[h] = cnt + 1;
                else devCounts[h] = 1;
            }
            int deviceCount = devCounts.Count;
            long domHandle = 0;
            int domMax = -1;
            foreach (KeyValuePair<long, int> kv in devCounts)
            {
                if (kv.Value > domMax)
                {
                    domMax = kv.Value;
                    domHandle = kv.Key;
                }
            }
            string domHandleHex = deviceCount > 0 ? string.Format("0x{0:X}", domHandle) : "";

            List<SamplePt> samples;
            if (deviceCount > 1)
            {
                samples = new List<SamplePt>(domMax > 0 ? domMax : rawSamples.Count);
                for (int i = 0; i < rawSamples.Count; i++)
                {
                    if (rawSamples[i].HDevice.ToInt64() == domHandle)
                        samples.Add(rawSamples[i]);
                }
            }
            else
            {
                samples = rawSamples;
            }

            if (samples.Count < 60)
            {
                return new PollBenchReport
                {
                    Success = false, TargetHz = targetHz, MouseDpi = mouseDpi,
                    TargetIntervalUs = targetUs, RequiredIps = reqIps,
                    DominantDeviceHandle = domHandleHex, DeviceCount = deviceCount,
                    SampleCount = samples.Count,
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

            List<double> dtUs = new List<double>(samples.Count);
            for (int i = 1; i < samples.Count; i++)
            {
                double dt = (samples[i].Qpc - samples[i - 1].Qpc) * usPerTick;
                if (dt >= 0.0 && dt <= 4000.0) dtUs.Add(dt);
            }

            if (satHz <= 0.0 || dtUs.Count < 20)
            {
                return new PollBenchReport
                {
                    Success = false, TargetHz = targetHz, MouseDpi = mouseDpi,
                    TargetIntervalUs = targetUs, RequiredIps = reqIps, PeakHandSpeedIps = Math.Round(peakIps, 1),
                    DominantDeviceHandle = domHandleHex, DeviceCount = deviceCount,
                    SampleCount = samples.Count, TierLabel = "RETRY", Verdict = "WARN",
                    Headline = "RETRY - Keep mouse moving in smooth continuous circles for full 3s",
                    Summary = "Mouse paused too frequently during capture window."
                };
            }

            dtUs.Sort();
            int nDt = dtUs.Count;
            int idx99 = Math.Min(nDt - 1, (int)(nDt * 0.99));
            int idx999 = Math.Min(nDt - 1, (int)(nDt * 0.999));
            double p99Us = dtUs[idx99];
            double p999Us = dtUs[idx999];
            double peakStallUs = dtUs[nDt - 1];

            int trimSkip = (int)(nDt * 0.10);
            int trimTake = Math.Max(1, (int)(nDt * 0.80));
            if (trimSkip + trimTake > nDt) trimTake = Math.Max(1, nDt - trimSkip);
            double sum = 0.0;
            for (int i = trimSkip; i < trimSkip + trimTake; i++) sum += dtUs[i];
            double mean = sum / trimTake;
            double sumSq = 0.0;
            for (int i = trimSkip; i < trimSkip + trimTake; i++)
            {
                double d = dtUs[i] - mean;
                sumSq += d * d;
            }
            double stdUs = Math.Sqrt(sumSq / trimTake);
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
                P99IntervalUs = Math.Round(p99Us, 1),
                P999IntervalUs = Math.Round(p999Us, 1),
                PeakStallUs = Math.Round(peakStallUs, 1),
                DominantDeviceHandle = domHandleHex,
                DeviceCount = deviceCount,
                SampleCount = samples.Count,
                TierLabel = tier,
                Verdict = verdict,
                Headline = headline,
                Summary = string.Format("{0} | Sustained {1:0} Hz (pk {2:0} Hz) | p99 {3:0.0} us / stall {4:0.0} us | Hand {5:0.0} in/s | {6} pkts",
                    headline, satHz, burstHz, p99Us, peakStallUs, peakIps, samples.Count)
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

    $cacheDir = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "cache")
    $cacheDllName = "HardslateLiteNative_{0}.dll" -f $hash16
    $cacheDll = [System.IO.Path]::Combine($cacheDir, $cacheDllName)
    try {
        if ([System.IO.Directory]::Exists($cacheDir)) {
            foreach ($oldDll in [System.IO.Directory]::GetFiles($cacheDir, "HardslateLiteNative_*.dll")) {
                if (-not [string]::Equals([System.IO.Path]::GetFileName($oldDll), $cacheDllName, [System.StringComparison]::OrdinalIgnoreCase)) {
                    try { [System.IO.File]::Delete($oldDll) } catch {}
                }
            }
        }
    } catch {}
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
