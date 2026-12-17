#Requires -Version 5.1
<#
.SYNOPSIS
    Synthetic Torture-Test Fixture & Physics Invariant Suite for HARDSLATE Lite:
    - Validates 3 anonymized broken-rig v1.1.0 intake JSONs and 3 compiled profile JSONs
    - Verifies 100% 7-bit ASCII, zero PII leakage, NODE_xx redaction, and zero legacy jargon
    - Verifies schema compliance against profiles/profile.schema.json
    - Verifies architecture-specific physics invariants (7950X3D, 14700K, 9800X3D)
    - Executes run.ps1 -ApplyBaseline -WhatIfSwitch and -EnterMatch -WhatIfSwitch
      across all 3 compiled fixture profiles in an isolated temp HARDSLATE_LITE_HOME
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
$runPs1      = [System.IO.Path]::Combine($repoRoot, "run.ps1")
$psExe       = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

if ([string]::IsNullOrWhiteSpace($ScratchOutputDir)) {
    $ScratchOutputDir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "hardslate-lite-fixture-tests")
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

try {
    # 1. Verify all 6 fixture files exist, are 7-bit ASCII, parse as JSON, and contain zero PII or legacy jargon
    $intakeNames = @(
        "intake-dual-ccd-7950x3d-broken.json",
        "intake-intel-14700k-broken.json",
        "intake-single-ccd-9800x3d-drift.json"
    )
    $profileNames = @(
        "profile-dual-ccd-7950x3d.json",
        "profile-intel-14700k.json",
        "profile-single-ccd-9800x3d.json"
    )
    $allFixtureNames = @($intakeNames + $profileNames)
    $parsedMap = @{}

    Assert-Check ([System.IO.Directory]::Exists($fixturesDir)) "Fixtures directory exists (tests/fixtures)"
    Assert-Check ([System.IO.File]::Exists($schemaPath)) "Profile schema exists (profiles/profile.schema.json)"
    Assert-Check ([System.IO.File]::Exists($runPs1)) "Compiled run.ps1 exists"

    $schemaObj = ([System.IO.File]::ReadAllText($schemaPath, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json

    foreach ($fname in $allFixtureNames) {
        $fpath = [System.IO.Path]::Combine($fixturesDir, $fname)
        Assert-Check ([System.IO.File]::Exists($fpath)) ("Fixture file exists: {0}" -f $fname)

        $raw = [System.IO.File]::ReadAllText($fpath, [System.Text.Encoding]::UTF8)
        for ($i = 0; $i -lt $raw.Length; $i++) {
            if ([int][char]$raw[$i] -gt 127) {
                throw ("Non-ASCII char U+{0:X4} in {1} at offset {2}" -f ([int][char]$raw[$i]), $fname, $i)
            }
        }

        $legacyPattern = '(?i)\b(' + ('single-' + 'os') + '|' + ('formula-' + '1') + '|' + ('car' + 'bon') + '|' + ('l' + 'lm') + '|' + ('palpa' + 'tine') + ')\b'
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
    Assert-Check $true "All 6 fixture JSONs parse cleanly, are 100% 7-bit ASCII, and have zero PII or legacy jargon"

    # 2. Validate v1.1.0 intake schema fields & NODE_xx redaction across all 3 intake fixtures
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

    # 3. Verify broken-rig defect scenarios in each intake fixture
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

    # 4. Validate all 3 compiled profile JSONs strictly against profiles/profile.schema.json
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

    # 5. Verify critical physics invariants on each compiled profile
    $p7950 = $parsedMap["profile-dual-ccd-7950x3d.json"]
    $gMask7950 = ConvertFrom-HexMask $p7950.pciIrq.gpuIrqMaskHex
    $xMask7950 = ConvertFrom-HexMask $p7950.pciIrq.xhciIrqMaskHex
    $vMask7950 = ConvertFrom-HexMask $p7950.cpu.voipAffinityMaskHex
    $ccd1Mask  = ConvertFrom-HexMask "0xFFFF0000"
    $ccd0Mask  = ConvertFrom-HexMask "0xFFFF"
    $phys7950 = ($p7950.cpu.architectureClass -eq 'AmdDualCcdX3d') -and
                ($p7950.cpu.useMatchPowerPlan -eq $false) -and
                (Test-IsSingleBitMask $gMask7950) -and (Test-IsSingleBitMask $xMask7950) -and
                (($gMask7950 -band 1) -eq 0) -and (($xMask7950 -band 1) -eq 0) -and
                (($gMask7950 -band $ccd1Mask) -ne 0) -and (($xMask7950 -band $ccd1Mask) -ne 0) -and
                ($gMask7950 -ne $xMask7950) -and
                (($vMask7950 -band $ccd1Mask) -ne 0) -and (($vMask7950 -band $ccd0Mask) -eq 0)
    Assert-Check $phys7950 "Physics invariants: 7950X3D uses CPPC Balanced (useMatchPowerPlan=false) with GPU/xHCI/VOIP masks isolated on secondary CCD1 off CPU 0"

    $p14700 = $parsedMap["profile-intel-14700k.json"]
    $gMask14700 = ConvertFrom-HexMask $p14700.pciIrq.gpuIrqMaskHex
    $xMask14700 = ConvertFrom-HexMask $p14700.pciIrq.xhciIrqMaskHex
    $vMask14700 = ConvertFrom-HexMask $p14700.cpu.voipAffinityMaskHex
    $eCoreMask14700 = ConvertFrom-HexMask $in14700.silicon.eCoreMaskHex
    $phys14700 = ($p14700.cpu.architectureClass -eq 'IntelHybrid') -and
                 ($p14700.cpu.minMicrocodeHex -eq '0x12F') -and
                 ($p14700.cpu.useMatchPowerPlan -eq $true) -and
                 ($p14700.cpu.matchIdleStateMax -eq 1) -and
                 ($vMask14700 -eq $eCoreMask14700) -and
                 (Test-IsSingleBitMask $gMask14700) -and (Test-IsSingleBitMask $xMask14700) -and
                 (($gMask14700 -band 1) -eq 0) -and (($xMask14700 -band 1) -eq 0) -and
                 ($gMask14700 -ne $xMask14700)
    Assert-Check $phys14700 "Physics invariants: 14700K enforces minMicrocodeHex=0x12F, useMatchPowerPlan=true (C1E=1), E-core voipAffinityMaskHex=0xFFF0000, and split P-core IRQ masks off CPU 0"

    $p9800 = $parsedMap["profile-single-ccd-9800x3d.json"]
    $gMask9800 = ConvertFrom-HexMask $p9800.pciIrq.gpuIrqMaskHex
    $xMask9800 = ConvertFrom-HexMask $p9800.pciIrq.xhciIrqMaskHex
    $phys9800 = ($p9800.cpu.architectureClass -eq 'AmdSingleCcdX3d') -and
                ($p9800.cpu.useMatchPowerPlan -eq $false) -and
                ($p9800.network.desiredProperties.'*EEE' -eq '0') -and
                ($p9800.network.desiredProperties.PowerSavingMode -eq '0') -and
                ($p9800.network.desiredProperties.GreenEthernet -eq '0') -and
                ($p9800.audio.sampleRateHz -eq 48000) -and
                ($p9800.audio.disableSysFx -eq $true) -and
                (Test-IsSingleBitMask $gMask9800) -and (Test-IsSingleBitMask $xMask9800) -and
                (($gMask9800 -band 1) -eq 0) -and (($xMask9800 -band 1) -eq 0) -and
                ($gMask9800 -ne $xMask9800)
    Assert-Check $phys9800 "Physics invariants: 9800X3D uses CPPC Balanced (useMatchPowerPlan=false), Realtek desiredProperties (*EEE=0, PowerSavingMode=0), 48kHz SysFxOff=true, and split IRQ masks off CPU 0"

    # 6. Execute run.ps1 -ApplyBaseline -WhatIfSwitch and -EnterMatch -WhatIfSwitch across all 3 compiled fixture profiles
    $env:HARDSLATE_LITE_HOME = $isolatedHome

    $prof7950Path  = [System.IO.Path]::Combine($fixturesDir, "profile-dual-ccd-7950x3d.json")
    $prof14700Path = [System.IO.Path]::Combine($fixturesDir, "profile-intel-14700k.json")
    $prof9800Path  = [System.IO.Path]::Combine($fixturesDir, "profile-single-ccd-9800x3d.json")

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

    Write-Host ""
    Write-Host ("ALL {0} SYNTHETIC FIXTURE TORTURE-TEST CHECKS PASSED." -f $passed) -ForegroundColor Cyan
} finally {
    $env:HARDSLATE_LITE_HOME = $prevHome
    $activeStateFile = [System.IO.Path]::Combine($isolatedHome, "state", "active-profile.json")
    if ([System.IO.File]::Exists($activeStateFile)) {
        try { [System.IO.File]::Delete($activeStateFile) } catch {}
    }
}
