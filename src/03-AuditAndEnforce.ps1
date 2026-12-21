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
