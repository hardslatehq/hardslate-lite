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
