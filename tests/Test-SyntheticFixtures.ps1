#Requires -Version 5.1
<#
.SYNOPSIS
    Synthetic Torture-Test Fixture & Physics Invariant Suite for HARDSLATE:
    - Validates 5 anonymized v1.1.0 intake JSONs and 5 compiled profile JSONs (10 JSONs)
    - Verifies 100% 7-bit ASCII (0 bytes > 127, no BOM), zero PII leakage, NODE_xx redaction, and zero legacy jargon
    - Verifies schema compliance against profiles/profile.schema.json
    - Verifies architecture-specific bitmask & microcode invariants (7950X3D, 14700K, 9800X3D, 12700K Alder Lake, 7600X Wi-Fi)
    - Executes hardslate.ps1 -ApplyBaseline -WhatIfSwitch and -EnterMatch -WhatIfSwitch
      across all 5 compiled fixture profiles in an isolated temp HARDSLATE_LITE_HOME
#>
[CmdletBinding()]
param(
    [Parameter()]
    [string]$ScratchOutputDir = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot    = Split-Path -Parent $PSScriptRoot
$fixturesDir = [System.IO.Path]::Combine($PSScriptRoot, "fixtures")
$schemaPath  = [System.IO.Path]::Combine($repoRoot, "profiles", "profile.schema.json")
$runPs1      = [System.IO.Path]::Combine($repoRoot, "hardslate.ps1")
$srcAuditPs1 = [System.IO.Path]::Combine($repoRoot, "src", "03-AuditAndEnforce.ps1")
$psExe       = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

$createdScratch = $false
if ([string]::IsNullOrWhiteSpace($ScratchOutputDir)) {
    $ScratchOutputDir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), ("hardslate-fixture-tests-" + [guid]::NewGuid().ToString("N").Substring(0, 8)))
    $createdScratch = $true
}
if (-not [System.IO.Directory]::Exists($ScratchOutputDir)) {
    $null = [System.IO.Directory]::CreateDirectory($ScratchOutputDir)
}

$prevHome = $env:HARDSLATE_LITE_HOME
$isolatedHome = [System.IO.Path]::Combine($ScratchOutputDir, "isolated-home")

$passed = 0
function Assert-Check {
    param([bool]$Condition, [string]$Label)
    if (-not $Condition) {
        throw ("FIXTURE TEST FAILED: {0}" -f $Label)
    }
    $script:passed++
    Write-Host ("[PASS {0:D2}] {1}" -f $script:passed, $Label) -ForegroundColor Green
}

function ConvertFrom-HexMask {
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

function Test-IsSingleBitMask {
    param([uint64]$Mask)
    return ($Mask -gt 0) -and (($Mask -band ($Mask - 1)) -eq 0)
}

function Test-HasProp {
    param($Obj, [string]$Name)
    if ($null -eq $Obj) { return $false }
    return ($null -ne $Obj.PSObject.Properties[$Name])
}

function Resolve-PhysicalCoreForMask {
    param([array]$Cores, [uint64]$SingleBitMask)
    if (-not (Test-IsSingleBitMask $SingleBitMask)) { return $null }
    foreach ($c in @($Cores)) {
        $cMask = [uint64]$c.LogicalMask
        if (($cMask -band $SingleBitMask) -eq $SingleBitMask) {
            return $c
        }
    }
    return $null
}

try {
    # 1. Verify all 10 fixture files exist, are pure 7-bit ASCII (0 bytes > 127, no BOM), parse as JSON, and contain zero PII or legacy jargon
    $intakeNames = @(
        "intake-dual-ccd-7950x3d-broken.json",
        "intake-intel-14700k-broken.json",
        "intake-single-ccd-9800x3d-drift.json",
        "intake-intel-12700k-alderlake.json",
        "intake-amd-7600x-wifi.json"
    )
    $profileNames = @(
        "profile-dual-ccd-7950x3d.json",
        "profile-intel-14700k.json",
        "profile-single-ccd-9800x3d.json",
        "profile-intel-12700k.json",
        "profile-amd-7600x-wifi.json"
    )
    $allFixtureNames = @($intakeNames + $profileNames)
    $parsedMap = @{}

    Assert-Check ([System.IO.Directory]::Exists($fixturesDir)) "Fixtures directory exists (tests/fixtures)"
    Assert-Check ([System.IO.File]::Exists($schemaPath)) "Profile schema exists (profiles/profile.schema.json)"
    Assert-Check ([System.IO.File]::Exists($runPs1)) "Compiled hardslate.ps1 exists"

    $schemaObj = ([System.IO.File]::ReadAllText($schemaPath, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
    $legacyPattern = '(?i)\b(' + ('single-' + 'os') + '|' + ('formula-' + '1') + '|' + ('car' + 'bon') + '|' + ('l' + 'lm') + '|' + ('palpa' + 'tine') + '|' + ('empe' + 'ror') + ')\b'

    foreach ($fname in $allFixtureNames) {
        $fpath = [System.IO.Path]::Combine($fixturesDir, $fname)
        Assert-Check ([System.IO.File]::Exists($fpath)) ("Fixture file exists: {0}" -f $fname)

        $bytes = [System.IO.File]::ReadAllBytes($fpath)
        for ($i = 0; $i -lt $bytes.Length; $i++) {
            if ($bytes[$i] -gt 127) {
                throw ("Non-ASCII byte 0x{0:X2} in {1} at byte offset {2}" -f $bytes[$i], $fname, $i)
            }
        }

        $raw = [System.Text.Encoding]::ASCII.GetString($bytes)
        if ($raw -match $legacyPattern) {
            throw ("Legacy terminology bleed '{0}' detected in {1}" -f $Matches[0], $fname)
        }
        if ($raw -match '(?i)\\Users\\[^"\\]+') {
            throw ("Windows user path PII detected in {0}" -f $fname)
        }
        if (-not [string]::IsNullOrWhiteSpace($env:USERNAME) -and $env:USERNAME.Length -ge 3) {
            if ($raw.IndexOf(("\Users\" + $env:USERNAME), [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                throw ("Host username PII detected in {0}" -f $fname)
            }
        }

        $parsedMap[$fname] = $raw | ConvertFrom-Json
    }
    Assert-Check ($parsedMap.Count -eq 10) "All 10 fixture JSONs parse cleanly, are 100% 7-bit ASCII (no BOM), and have zero PII or legacy jargon"

    # 2. Validate v1.1.0 intake schema fields & NODE_xx redaction across all 5 intake fixtures
    $requiredIntakeTop = @(
        'schemaVersion', 'generatedUtc', 'scanElapsedMs', 'rigTag', 'hostLabel', 'evaluatedAsAdmin',
        'silicon', 'memory', 'gpu', 'pcieBus', 'usbTopology', 'displays', 'audio', 'network',
        'osPosture', 'faceitSecurity', 'cs2'
    )
    foreach ($iname in $intakeNames) {
        $inObj = $parsedMap[$iname]
        $missingTop = @($requiredIntakeTop | Where-Object { -not (Test-HasProp $inObj $_) })
        Assert-Check ($missingTop.Count -eq 0 -and $inObj.schemaVersion -eq "1.0.0") ("Intake {0} has all required top-level schema fields" -f $iname)

        $hasV110 = (Test-HasProp $inObj.silicon 'amdPpmSvc') -and
                   (Test-HasProp $inObj.osPosture 'powerOverlayGuid') -and
                   (Test-HasProp $inObj.osPosture 'backgroundBloatDetected')
        Assert-Check $hasV110 ("Intake {0} includes v1.1.0 fields (amdPpmSvc, powerOverlayGuid, backgroundBloatDetected)" -f $iname)

        $redactedOk = $true
        if ($inObj.gpu.primaryInstanceId -notmatch '\\NODE_\d+$') { $redactedOk = $false }
        foreach ($pn in @($inObj.pcieBus)) {
            if ($pn.instanceId -notmatch '\\NODE_\d+$') { $redactedOk = $false }
        }
        foreach ($xc in @($inObj.usbTopology.xhciControllers)) {
            if ($xc.instanceId -notmatch '\\NODE_\d+$') { $redactedOk = $false }
        }
        foreach ($un in @($inObj.usbTopology.devices)) {
            if ($un.instanceId -notmatch '\\NODE_\d+$') { $redactedOk = $false }
            if ($un.immediateParentId -notmatch '\\NODE_\d+$') { $redactedOk = $false }
            if ($un.rootControllerId -notmatch '\\NODE_\d+$') { $redactedOk = $false }
            foreach ($pc in @($un.parentChain)) {
                if ($pc -notmatch '\\NODE_\d+$') { $redactedOk = $false }
            }
        }
        foreach ($na in @($inObj.network.adapters)) {
            if ($na.pnpInstanceId -notmatch '\\NODE_\d+$') { $redactedOk = $false }
        }
        Assert-Check $redactedOk ("Intake {0} has 100% NODE_xx redacted PCIe/USB/NIC instance IDs" -f $iname)
    }

    # 3. Verify rig defect & edge-case scenarios across all 5 intake fixtures
    $in7950 = $parsedMap["intake-dual-ccd-7950x3d-broken.json"]
    $mouse7950 = @($in7950.usbTopology.devices | Where-Object { $_.roles -contains 'Mouse' }) | Select-Object -First 1
    $disp7950  = @($in7950.displays | Where-Object { $_.maxSupportedHz -eq 360 }) | Select-Object -First 1
    $wifi7950  = @($in7950.network.adapters | Where-Object { $_.isWireless -and $_.linkStatus -eq 'Up' }) | Select-Object -First 1
    $ok7950In = ($in7950.silicon.l3GroupCount -eq 2) -and
                ($in7950.silicon.maxL3GroupMiB -eq 96) -and
                ($in7950.silicon.minL3GroupMiB -eq 32) -and
                ($in7950.gpu.pcieCurrentWidth -eq 8) -and
                (-not $in7950.gpu.resizableBar.active) -and
                ($in7950.memory.configuredMTs -eq 4800) -and
                ($in7950.osPosture.gameBarNexus -eq 0) -and
                ($null -ne $mouse7950 -and $mouse7950.hopDepth -eq 2 -and $mouse7950.hasThirdPartyBridge -and $mouse7950.coResidentSiblings.Count -ge 1) -and
                ($null -ne $disp7950 -and [int]$disp7950.activeRefreshHz -eq 60) -and
                ($in7950.audio.virtualDspDetected -contains 'SteelSeries Sonar Virtual DSP') -and
                ($null -ne $wifi7950)
    Assert-Check $ok7950In "Intake 7950X3D broken scenario encodes all 8 defects (Dual-CCD GameBar=0, PCIe x8/ReBAR off, 4800 MT/s, ASMedia 2-hop mouse+DAC, 60/360Hz, Sonar, Wi-Fi)"

    $in14700 = $parsedMap["intake-intel-14700k-broken.json"]
    $mouse14700 = @($in14700.usbTopology.devices | Where-Object { $_.roles -contains 'Mouse' }) | Select-Object -First 1
    $ok14700In = ($in14700.silicon.pCoreCount -eq 8) -and
                 ($in14700.silicon.eCoreCount -eq 12) -and
                 ($in14700.silicon.logicalProcessors -eq 28) -and
                 ($in14700.silicon.microcodeHex -eq '0x123') -and
                 ($in14700.gpu.vendor -eq 'NVIDIA') -and
                 ($null -ne $mouse14700 -and $mouse14700.hopDepth -eq 2) -and
                 ($in14700.osPosture.mpoOverlayTestMode -eq 5) -and
                 ($in14700.osPosture.globalTimerReq -eq 1) -and
                 ($in14700.osPosture.sysResponsiveness -eq 10) -and
                 ($in14700.cs2.existingCvars.engine_low_latency_sleep_after_client_tick -eq 'true')
    Assert-Check $ok14700In "Intake 14700K broken scenario encodes all defects (8P+12E 28T, ucode 0x123, monitor-hub 2-hop mouse, OverlayTestMode=5, GlobalTimer=1, SysResp=10, sleep_after_client_tick=true)"

    $in9800 = $parsedMap["intake-single-ccd-9800x3d-drift.json"]
    $rtk9800 = @($in9800.network.adapters | Where-Object { $_.matchingDeviceId -match 'ven_10ec&dev_8125' }) | Select-Object -First 1
    $aud9800 = @($in9800.audio.endpoints | Where-Object { $_.flow -eq 'Render' }) | Select-Object -First 1
    $ok9800In = ($in9800.silicon.l3GroupCount -eq 1) -and
                ($in9800.silicon.maxL3GroupMiB -eq 96) -and
                ($in9800.gpu.primaryDeviceName -match '4080') -and
                ($in9800.osPosture.activePowerGuid -eq '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c') -and
                ($null -ne $rtk9800 -and $rtk9800.currentProperties.'*EEE' -eq '1' -and $rtk9800.currentProperties.PowerSavingMode -eq '1') -and
                ($in9800.cs2.cs2DriveRoot -eq 'D:\') -and
                ($null -ne $aud9800 -and $aud9800.sampleRateHz -eq 44100 -and $aud9800.disableSysFx -eq 0)
    Assert-Check $ok9800In "Intake 9800X3D drift scenario encodes all defects (1 L3 96MiB, High Perf plan, Realtek RTL8125 EEE=1 & PowerSaving=1, CS2 on D:, 44100Hz SysFx=0)"

    $in12700 = $parsedMap["intake-intel-12700k-alderlake.json"]
    $ucode12700 = ConvertFrom-HexMask $in12700.silicon.microcodeHex
    $ok12700In = ($in12700.silicon.vendor -eq 'GenuineIntel') -and
                 ($in12700.silicon.model -match '12700K') -and
                 ($in12700.silicon.architectureClass -eq 'IntelHybrid') -and
                 ($in12700.silicon.isHybrid -eq $true) -and
                 ($in12700.silicon.pCoreCount -eq 8) -and
                 ($in12700.silicon.eCoreCount -eq 4) -and
                 ($in12700.silicon.physicalCores -eq 12) -and
                 ($in12700.silicon.logicalProcessors -eq 20) -and
                 ((ConvertFrom-HexMask $in12700.silicon.pCoreMaskHex) -eq [uint64]0xFFFF) -and
                 ((ConvertFrom-HexMask $in12700.silicon.eCoreMaskHex) -eq [uint64]0xF0000) -and
                 ($ucode12700 -gt 0 -and $ucode12700 -lt [uint64]0x12F) -and
                 ($in12700.silicon.amdPpmSvc -eq 'NotPresent') -and
                 (@($in12700.osPosture.backgroundBloatDetected).Count -ge 1)
    Assert-Check $ok12700In "Intake 12700K Alder Lake scenario encodes 8P+4E (20T, P=0x0000FFFF, E=0x000F0000), ucode < 0x12F (0x38), amdPpmSvc=NotPresent, and bloatware telemetry"

    $in7600 = $parsedMap["intake-amd-7600x-wifi.json"]
    $wifiUp7600  = @($in7600.network.adapters | Where-Object { $_.isWireless -eq $true -and $_.linkStatus -eq 'Up' })
    $wiredUp7600 = @($in7600.network.adapters | Where-Object { $_.isWireless -eq $false -and $_.linkStatus -eq 'Up' })
    $ok7600In = ($in7600.silicon.vendor -eq 'AuthenticAMD') -and
                ($in7600.silicon.model -match '7600X') -and
                ($in7600.silicon.architectureClass -eq 'AmdStandard') -and
                ($in7600.silicon.physicalCores -eq 6) -and
                ($in7600.silicon.logicalProcessors -eq 12) -and
                ($in7600.silicon.l3GroupCount -eq 1) -and
                ($in7600.silicon.maxL3GroupMiB -eq 32) -and
                ($in7600.silicon.amdPpmSvc -in @('Stopped', 'Running')) -and
                ($wifiUp7600.Count -ge 1 -and $wiredUp7600.Count -eq 0) -and
                ($in7600.osPosture.powerOverlayGuid -eq '961cc777-2547-4f9d-8174-7d86181b8a7a') -and
                (@($in7600.osPosture.backgroundBloatDetected).Count -ge 1)
    Assert-Check $ok7600In "Intake 7600X Wi-Fi scenario encodes 6C/12T Zen 4 (1 L3 32MiB), active Wi-Fi with 0 active wired links, amdPpmSvc, Best Power Efficiency overlay GUID, and bloatware"

    # 4. Validate all 5 compiled profile JSONs strictly against profiles/profile.schema.json
    $reqTop   = @($schemaObj.required)
    $archEnum = @($schemaObj.properties.cpu.properties.architectureClass.enum)
    $gpuEnum  = @($schemaObj.properties.gpu.properties.vendor.enum)
    $dispEnum = @($schemaObj.properties.display.properties.mode.enum)
    $pollEnum = @($schemaObj.properties.usb.properties.mousePollingTargetHz.enum)
    $roleEnum = @($schemaObj.properties.usb.properties.targets.items.properties.role.enum)

    foreach ($pname in $profileNames) {
        $pObj = $parsedMap[$pname]
        $missing = @($reqTop | Where-Object { -not (Test-HasProp $pObj $_) })
        $validEnums = ($pObj.schemaVersion -eq '1.0.0') -and
                      ($archEnum -contains $pObj.cpu.architectureClass) -and
                      ($pObj.cpu.useMatchPowerPlan -is [bool]) -and
                      ($gpuEnum -contains $pObj.gpu.vendor) -and
                      ([int]$pObj.gpu.expectedPcieWidth -gt 0) -and
                      ($dispEnum -contains $pObj.display.mode) -and
                      ([int]$pObj.display.targetRefreshHz -ge 60) -and
                      ($pollEnum -contains [int]$pObj.usb.mousePollingTargetHz)
        $targetsOk = $true
        foreach ($t in @($pObj.usb.targets)) {
            if (($roleEnum -notcontains $t.role) -or [string]::IsNullOrWhiteSpace($t.vidPidMatch) -or ([int]$t.maxHopDepth -lt 1)) {
                $targetsOk = $false
            }
        }
        Assert-Check ($missing.Count -eq 0 -and $validEnums -and $targetsOk) ("Profile {0} conforms strictly to profiles/profile.schema.json" -f $pname)
    }

    # 5. Verify critical bitmask & microcode physics invariants across all 5 compiled profiles
    $p7950 = $parsedMap["profile-dual-ccd-7950x3d.json"]
    $gMask7950 = ConvertFrom-HexMask $p7950.pciIrq.gpuIrqMaskHex
    $xMask7950 = ConvertFrom-HexMask $p7950.pciIrq.xhciIrqMaskHex
    $vMask7950 = ConvertFrom-HexMask $p7950.cpu.voipAffinityMaskHex
    $ccd1Mask  = ConvertFrom-HexMask "0xFFFF0000"
    $ccd0Mask  = ConvertFrom-HexMask "0xFFFF"
    $gCore7950 = Resolve-PhysicalCoreForMask -Cores $in7950.silicon.cores -SingleBitMask $gMask7950
    $xCore7950 = Resolve-PhysicalCoreForMask -Cores $in7950.silicon.cores -SingleBitMask $xMask7950
    $phys7950 = ($p7950.cpu.architectureClass -eq 'AmdDualCcdX3d') -and
                ($p7950.cpu.useMatchPowerPlan -eq $false) -and
                ($null -ne $gCore7950 -and $null -ne $xCore7950 -and $gCore7950.CoreIndex -ne $xCore7950.CoreIndex) -and
                ($gCore7950.CoreIndex -ne 0 -and $xCore7950.CoreIndex -ne 0) -and
                (($gMask7950 -band $ccd1Mask) -ne 0) -and (($xMask7950 -band $ccd1Mask) -ne 0) -and
                (($vMask7950 -band $ccd1Mask) -ne 0) -and (($vMask7950 -band $ccd0Mask) -eq 0)
    Assert-Check $phys7950 "Physics invariants (7950X3D): CPPC Balanced (useMatchPowerPlan=false) with SMT-clear GPU/xHCI/VOIP masks isolated on CCD1 off CPU 0"

    $p14700 = $parsedMap["profile-intel-14700k.json"]
    $gMask14700 = ConvertFrom-HexMask $p14700.pciIrq.gpuIrqMaskHex
    $xMask14700 = ConvertFrom-HexMask $p14700.pciIrq.xhciIrqMaskHex
    $vMask14700 = ConvertFrom-HexMask $p14700.cpu.voipAffinityMaskHex
    $eCoreMask14700 = ConvertFrom-HexMask $in14700.silicon.eCoreMaskHex
    $gCore14700 = Resolve-PhysicalCoreForMask -Cores $in14700.silicon.cores -SingleBitMask $gMask14700
    $xCore14700 = Resolve-PhysicalCoreForMask -Cores $in14700.silicon.cores -SingleBitMask $xMask14700
    $phys14700 = ($p14700.cpu.architectureClass -eq 'IntelHybrid') -and
                 ($p14700.cpu.minMicrocodeHex -eq '0x12F') -and
                 ($p14700.cpu.useMatchPowerPlan -eq $true) -and
                 ($p14700.cpu.matchIdleStateMax -eq 1) -and
                 ($vMask14700 -eq $eCoreMask14700) -and
                 ($null -ne $gCore14700 -and $null -ne $xCore14700 -and $gCore14700.CoreIndex -ne $xCore14700.CoreIndex) -and
                 ($gCore14700.CoreIndex -ne 0 -and $xCore14700.CoreIndex -ne 0) -and
                 ($gCore14700.EfficiencyClass -eq 1 -and $xCore14700.EfficiencyClass -eq 1)
    Assert-Check $phys14700 "Physics invariants (14700K Raptor Lake): enforces minMicrocodeHex=0x12F, useMatchPowerPlan=true (C1E=1), E-core VOIP mask, and SMT-clear split P-core IRQ masks off CPU 0"

    $p9800 = $parsedMap["profile-single-ccd-9800x3d.json"]
    $gMask9800 = ConvertFrom-HexMask $p9800.pciIrq.gpuIrqMaskHex
    $xMask9800 = ConvertFrom-HexMask $p9800.pciIrq.xhciIrqMaskHex
    $gCore9800 = Resolve-PhysicalCoreForMask -Cores $in9800.silicon.cores -SingleBitMask $gMask9800
    $xCore9800 = Resolve-PhysicalCoreForMask -Cores $in9800.silicon.cores -SingleBitMask $xMask9800
    $phys9800 = ($p9800.cpu.architectureClass -eq 'AmdSingleCcdX3d') -and
                ($p9800.cpu.useMatchPowerPlan -eq $false) -and
                ($p9800.network.desiredProperties.'*EEE' -eq '0') -and
                ($p9800.network.desiredProperties.PowerSavingMode -eq '0') -and
                ($p9800.network.desiredProperties.GreenEthernet -eq '0') -and
                ($p9800.audio.sampleRateHz -eq 48000) -and
                ($p9800.audio.disableSysFx -eq $true) -and
                ($null -ne $gCore9800 -and $null -ne $xCore9800 -and $gCore9800.CoreIndex -ne $xCore9800.CoreIndex) -and
                ($gCore9800.CoreIndex -ne 0 -and $xCore9800.CoreIndex -ne 0)
    Assert-Check $phys9800 "Physics invariants (9800X3D): CPPC Balanced (useMatchPowerPlan=false), Realtek desiredProperties (*EEE=0, PowerSavingMode=0), 48kHz SysFxOff=true, and SMT-clear split IRQ masks off CPU 0"

    $p12700 = $parsedMap["profile-intel-12700k.json"]
    $gMask12700 = ConvertFrom-HexMask $p12700.pciIrq.gpuIrqMaskHex
    $xMask12700 = ConvertFrom-HexMask $p12700.pciIrq.xhciIrqMaskHex
    $vMask12700 = ConvertFrom-HexMask $p12700.cpu.voipAffinityMaskHex
    $pCoreMask12700 = ConvertFrom-HexMask $in12700.silicon.pCoreMaskHex
    $eCoreMask12700 = ConvertFrom-HexMask $in12700.silicon.eCoreMaskHex
    $gCore12700 = Resolve-PhysicalCoreForMask -Cores $in12700.silicon.cores -SingleBitMask $gMask12700
    $xCore12700 = Resolve-PhysicalCoreForMask -Cores $in12700.silicon.cores -SingleBitMask $xMask12700
    $phys12700 = ($p12700.cpu.architectureClass -eq 'IntelHybrid') -and
                 ([string]$p12700.cpu.minMicrocodeHex -eq '') -and
                 ($p12700.cpu.useMatchPowerPlan -eq $true) -and
                 ($vMask12700 -eq $eCoreMask12700 -and $vMask12700 -eq [uint64]0x000F0000) -and
                 (($gMask12700 -band $pCoreMask12700) -eq $gMask12700) -and
                 (($xMask12700 -band $pCoreMask12700) -eq $xMask12700) -and
                 ($null -ne $gCore12700 -and $null -ne $xCore12700 -and $gCore12700.CoreIndex -ne $xCore12700.CoreIndex) -and
                 ($gCore12700.CoreIndex -ne 0 -and $xCore12700.CoreIndex -ne 0) -and
                 ($gCore12700.EfficiencyClass -eq 1 -and $xCore12700.EfficiencyClass -eq 1)
    Assert-Check $phys12700 "Physics invariants (12700K Alder Lake): exempt from Raptor Lake 0x12F floor (minMicrocodeHex=''), E-core VOIP mask 0x000F0000, and single-bit non-CPU0 SMT-clear P-core GPU/xHCI IRQ split"

    $p7600 = $parsedMap["profile-amd-7600x-wifi.json"]
    $gMask7600 = ConvertFrom-HexMask $p7600.pciIrq.gpuIrqMaskHex
    $xMask7600 = ConvertFrom-HexMask $p7600.pciIrq.xhciIrqMaskHex
    $vMask7600 = ConvertFrom-HexMask $p7600.cpu.voipAffinityMaskHex
    $max6c12tMask = [uint64]0xFFF
    $gCore7600 = Resolve-PhysicalCoreForMask -Cores $in7600.silicon.cores -SingleBitMask $gMask7600
    $xCore7600 = Resolve-PhysicalCoreForMask -Cores $in7600.silicon.cores -SingleBitMask $xMask7600
    $wifiProps7600 = @($p7600.network.desiredProperties.PSObject.Properties)
    $phys7600 = ($p7600.cpu.architectureClass -eq 'AmdStandard') -and
                ([string]$p7600.cpu.minMicrocodeHex -eq '') -and
                ($p7600.cpu.useMatchPowerPlan -eq $true) -and
                ($gMask7600 -gt 0 -and $gMask7600 -le $max6c12tMask) -and
                ($xMask7600 -gt 0 -and $xMask7600 -le $max6c12tMask) -and
                ($vMask7600 -gt 0 -and $vMask7600 -le $max6c12tMask) -and
                ($null -ne $gCore7600 -and $null -ne $xCore7600 -and $gCore7600.CoreIndex -ne $xCore7600.CoreIndex) -and
                ($gCore7600.CoreIndex -ne 0 -and $xCore7600.CoreIndex -ne 0) -and
                (($vMask7600 -band [uint64]0x3) -eq 0) -and
                (($vMask7600 -band [uint64]$gCore7600.LogicalMask) -eq 0) -and
                (($vMask7600 -band [uint64]$xCore7600.LogicalMask) -eq 0) -and
                ($wifiProps7600.Count -eq 0)
    Assert-Check $phys7600 "Physics invariants (7600X 6C/12T Wi-Fi): all masks <= 0xFFF, single-bit non-CPU0 SMT-clear GPU/xHCI split, trailing VOIP mask disjoint from CPU 0 & IRQ cores, and empty safe Wi-Fi desiredProperties"

    # 6. Verify Raptor Lake vs Alder Lake & Core Ultra 0x12F Microcode Floor Scoping
    $ucodeScopeScript = [System.IO.Path]::Combine($ScratchOutputDir, "verify-ucode-scope.ps1")
    $ucodeScopeLines = @(
        ('. ''' + $srcAuditPs1 + ''''),
        '$r12 = [bool](Test-IsIntelRaptorLakeCpu -Vendor "GenuineIntel" -ModelName "12th Gen Intel(R) Core(TM) i7-12700K")',
        '$rUl = [bool](Test-IsIntelRaptorLakeCpu -Vendor "GenuineIntel" -ModelName "Intel(R) Core(TM) Ultra 7 265K")',
        '$r13 = [bool](Test-IsIntelRaptorLakeCpu -Vendor "GenuineIntel" -ModelName "13th Gen Intel(R) Core(TM) i7-13700K")',
        '$r14 = [bool](Test-IsIntelRaptorLakeCpu -Vendor "GenuineIntel" -ModelName "Intel(R) Core(TM) i7-14700K")',
        '$rAm = [bool](Test-IsIntelRaptorLakeCpu -Vendor "AuthenticAMD" -ModelName "AMD Ryzen 5 7600X 6-Core Processor")',
        'Write-Output ("RL_SCOPE:12700K=" + $r12 + ";ULTRA=" + $rUl + ";13700K=" + $r13 + ";14700K=" + $r14 + ";AMD=" + $rAm)'
    )
    [System.IO.File]::WriteAllLines($ucodeScopeScript, $ucodeScopeLines, (New-Object System.Text.UTF8Encoding($false)))
    $ucodeScopeOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $ucodeScopeScript 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $ucodeScopeOut -match 'RL_SCOPE:12700K=False;ULTRA=False;13700K=True;14700K=True;AMD=False') ("Microcode 0x12F floor helper exempts 12700K Alder Lake, Core Ultra & AMD while targeting 13th/14th Gen Raptor Lake ({0})" -f ($ucodeScopeOut.Trim()))

    # 7. Execute hardslate.ps1 -ApplyBaseline -WhatIfSwitch and -EnterMatch -WhatIfSwitch across all 5 compiled fixture profiles
    $env:HARDSLATE_LITE_HOME = $isolatedHome

    $prof7950Path  = [System.IO.Path]::Combine($fixturesDir, "profile-dual-ccd-7950x3d.json")
    $prof14700Path = [System.IO.Path]::Combine($fixturesDir, "profile-intel-14700k.json")
    $prof9800Path  = [System.IO.Path]::Combine($fixturesDir, "profile-single-ccd-9800x3d.json")
    $prof12700Path = [System.IO.Path]::Combine($fixturesDir, "profile-intel-12700k.json")
    $prof7600Path  = [System.IO.Path]::Combine($fixturesDir, "profile-amd-7600x-wifi.json")

    $outBase7950 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ApplyBaseline -WhatIfSwitch -ProfilePath $prof7950Path 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $outBase7950 -match 'AmdDualCcdX3d' -and $outBase7950 -match 'Would lock Windows Balanced scheme' -and $outBase7950 -match 'Dual-CCD X3D Guard: Kept GameBar presence') "Dry-run -ApplyBaseline (7950X3D): ExitCode=0, CPPC Balanced + Dual-CCD X3D GameBar guard verified"

    $outMatch7950 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -EnterMatch -WhatIfSwitch -ProfilePath $prof7950Path 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $outMatch7950 -match 'Arming Match Mode' -and $outMatch7950 -match 'AmdDualCcdX3d' -and $outMatch7950 -match 'Would lock Windows Balanced scheme for Ryzen X3D CPPC') "Dry-run -EnterMatch (7950X3D): ExitCode=0, Ryzen X3D CPPC Balanced lock verified"

    $outBase14700 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ApplyBaseline -WhatIfSwitch -ProfilePath $prof14700Path 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $outBase14700 -match 'IntelHybrid' -and $outBase14700 -match 'Would provision HARDSLATE Match Power Plan' -and $outBase14700 -match 'IDLESTATEMAX=1 \(2us C1E\)' -and $outBase14700 -match 'UseNexusForGameBarEnabled.*= 0') "Dry-run -ApplyBaseline (14700K): ExitCode=0, Match Plan C1E provisioning + GameBar Nexus=0 verified"

    $outMatch14700 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -EnterMatch -WhatIfSwitch -ProfilePath $prof14700Path 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $outMatch14700 -match 'Arming Match Mode' -and $outMatch14700 -match 'IntelHybrid' -and $outMatch14700 -match 'Would switch active power scheme -> c4b00002-c520-4360-9360-c4b000000002 \(2us C1E Match Plan\)') "Dry-run -EnterMatch (14700K): ExitCode=0, 2us C1E Match Plan switch verified"

    $outBase9800 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ApplyBaseline -WhatIfSwitch -ProfilePath $prof9800Path 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $outBase9800 -match 'AmdSingleCcdX3d' -and $outBase9800 -match 'Would lock Windows Balanced scheme' -and $outBase9800 -match 'UseNexusForGameBarEnabled.*= 0') "Dry-run -ApplyBaseline (9800X3D): ExitCode=0, CPPC Balanced + GameBar Nexus=0 verified"

    $outMatch9800 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -EnterMatch -WhatIfSwitch -ProfilePath $prof9800Path 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $outMatch9800 -match 'Arming Match Mode' -and $outMatch9800 -match 'AmdSingleCcdX3d' -and $outMatch9800 -match 'Would lock Windows Balanced scheme for Ryzen X3D CPPC') "Dry-run -EnterMatch (9800X3D): ExitCode=0, Ryzen X3D CPPC Balanced lock verified"

    $outBase12700 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ApplyBaseline -WhatIfSwitch -ProfilePath $prof12700Path 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $outBase12700 -match 'IntelHybrid' -and $outBase12700 -match 'Would provision HARDSLATE Match Power Plan' -and $outBase12700 -match 'IDLESTATEMAX=1 \(2us C1E\)' -and $outBase12700 -match 'UseNexusForGameBarEnabled.*= 0') "Dry-run -ApplyBaseline (12700K Alder Lake): ExitCode=0, Match Plan C1E provisioning + GameBar Nexus=0 verified"

    $outMatch12700 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -EnterMatch -WhatIfSwitch -ProfilePath $prof12700Path 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $outMatch12700 -match 'Arming Match Mode' -and $outMatch12700 -match 'IntelHybrid' -and $outMatch12700 -match 'Would switch active power scheme -> c4b00002-c520-4360-9360-c4b000000002 \(2us C1E Match Plan\)') "Dry-run -EnterMatch (12700K Alder Lake): ExitCode=0, 2us C1E Match Plan switch verified"

    $outBase7600 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ApplyBaseline -WhatIfSwitch -ProfilePath $prof7600Path 2>&1) -join "`n"
    $noWifiNicMutation = ($outBase7600 -notmatch '4d36e972-e325-11ce-bfc1-08002be10318')
    Assert-Check ($LASTEXITCODE -eq 0 -and $outBase7600 -match 'AmdStandard' -and $outBase7600 -match 'Would provision HARDSLATE Match Power Plan' -and $outBase7600 -match 'UseNexusForGameBarEnabled.*= 0' -and $noWifiNicMutation) "Dry-run -ApplyBaseline (7600X Wi-Fi): ExitCode=0, AmdStandard C1E Match Plan + non-destructive Wi-Fi NIC dry-run safety verified"

    $outMatch7600 = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -EnterMatch -WhatIfSwitch -ProfilePath $prof7600Path 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $outMatch7600 -match 'Arming Match Mode' -and $outMatch7600 -match 'AmdStandard' -and $outMatch7600 -match 'Would switch active power scheme -> c4b00002-c520-4360-9360-c4b000000002 \(2us C1E Match Plan\)') "Dry-run -EnterMatch (7600X Wi-Fi): ExitCode=0, 2us C1E Match Plan switch verified"

    Write-Host ""
    Write-Host ("ALL {0} SYNTHETIC FIXTURE TORTURE-TEST CHECKS PASSED." -f $passed) -ForegroundColor Cyan
} finally {
    $env:HARDSLATE_LITE_HOME = $prevHome
    if ([System.IO.Directory]::Exists($isolatedHome)) {
        try { [System.IO.Directory]::Delete($isolatedHome, $true) } catch {}
    }
    if ($createdScratch -and [System.IO.Directory]::Exists($ScratchOutputDir)) {
        try { [System.IO.Directory]::Delete($ScratchOutputDir, $true) } catch {}
    }
}
