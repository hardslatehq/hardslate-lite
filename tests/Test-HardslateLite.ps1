#Requires -Version 5.1
<#
.SYNOPSIS
    Automated Verification & Debug Suite for HARDSLATE:
    - 7-bit ASCII (0 bytes > 127, no BOM) & PS 5.1 AST verification
    - Repo-wide PII, legacy-terminology air-gap & README hardslate.com launch URL verification
    - Anonymized read-only Intake schema, v1.1.0 telemetry, serial/MAC redaction & VDF check
    - In-memory irm|iex simulation (empty PSCommandPath)
    - Single-CCD X3D + NVIDIA and Dual-CCD X3D + AMD Radeon dry-run (-WhatIfSwitch) checks
    - Symmetrical Match Mode dry-run (-EnterMatch / -ExitMatch -WhatIfSwitch)
    - Headless WPF Match Deck XAML, "HARDSLATE" header/title rebrand & Selected Check Inspector verification
    - Audit physics verification (amdppm, 961cc777-2547-4f9d-8174-7d86181b8a7a power slider, bloatware, Raptor Lake 0x12F scoping)
#>
[CmdletBinding()]
param(
    [Parameter()]
    [string]$ScratchOutputDir = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot  = Split-Path -Parent $PSScriptRoot
$runPs1    = [System.IO.Path]::Combine($repoRoot, "run.ps1")
$readmeMd  = [System.IO.Path]::Combine($repoRoot, "README.md")
$psExe     = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

$createdScratch = $false
if ([string]::IsNullOrWhiteSpace($ScratchOutputDir)) {
    $ScratchOutputDir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), ("hardslate-lite-tests-" + [guid]::NewGuid().ToString("N").Substring(0, 8)))
    $createdScratch = $true
}
if (-not [System.IO.Directory]::Exists($ScratchOutputDir)) {
    $null = [System.IO.Directory]::CreateDirectory($ScratchOutputDir)
}

$prevHome = $env:HARDSLATE_LITE_HOME
$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($ScratchOutputDir, "app-home")

$passed = 0
function Assert-Check {
    param([bool]$Condition, [string]$Label)
    if (-not $Condition) {
        throw ("TEST FAILED: {0}" -f $Label)
    }
    $script:passed++
    Write-Host ("[PASS {0:D2}] {1}" -f $script:passed, $Label) -ForegroundColor Green
}

try {
    # 1. Verify all tracked files are pure 7-bit ASCII (0 bytes > 127, no BOM) & free of legacy bleed-through terms
    $allRepoFiles = @(Get-ChildItem -LiteralPath $repoRoot -Recurse -File | Where-Object {
        $_.FullName -notmatch '\\(\.git|logs|backups|state|cache)\\'
    })
    Assert-Check ($allRepoFiles.Count -ge 14) ("Discovered {0} repository files" -f $allRepoFiles.Count)

    $legacyPattern = '(?i)\b(' + ('single-' + 'os') + '|' + ('formula-' + '1') + '|' + ('car' + 'bon') + '|' + ('l' + 'lm') + '|' + ('palpa' + 'tine') + '|' + ('empe' + 'ror') + ')\b'

    foreach ($f in $allRepoFiles) {
        $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
        for ($i = 0; $i -lt $bytes.Length; $i++) {
            if ($bytes[$i] -gt 127) {
                throw ("Non-ASCII byte 0x{0:X2} in {1} at offset {2}" -f $bytes[$i], $f.FullName, $i)
            }
        }
        $txt = [System.Text.Encoding]::ASCII.GetString($bytes)
        if ($f.Name -ne 'build.ps1') {
            if ($txt -match $legacyPattern) {
                throw ("Legacy terminology bleed '{0}' detected in {1}" -f $Matches[0], $f.FullName)
            }
        }
    }
    Assert-Check $true "All repository files are 100% 7-bit ASCII clean (0 bytes > 127, zero UTF-8 BOM)"
    Assert-Check $true "Zero legacy terminology bleed across source, schema, fixtures, tests, and docs"

    $readmeRaw = [System.IO.File]::ReadAllText($readmeMd, [System.Text.Encoding]::UTF8)
    Assert-Check ($readmeRaw -match '(?m)^#\s+HARDSLATE\s*$' -and $readmeRaw -match 'irm\s+https://hardslate\.com/run\.ps1\s*\|\s*iex' -and $readmeRaw -notmatch 'HARDSLATE\s*//\s*LITE') "README.md aligned to HARDSLATE header and irm https://hardslate.com/run.ps1 | iex"

    # 2. Verify run.ps1 exists & passes PS 5.1 AST
    Assert-Check ([System.IO.File]::Exists($runPs1)) "Compiled root run.ps1 exists"
    $rawRun = [System.IO.File]::ReadAllText($runPs1, [System.Text.Encoding]::UTF8)
    $tok = $null; $errs = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($rawRun, [ref]$tok, [ref]$errs)
    Assert-Check ($null -eq $errs -or $errs.Count -eq 0) "Compiled run.ps1 passes PowerShell 5.1 AST parser with 0 errors"

    # 3. Test Read-Only Intake Export + Hardware Serial / MAC / Username Redaction + v1.1.0 Telemetry
    $intakeFile = [System.IO.Path]::Combine($ScratchOutputDir, "intake-ci-smoke.json")
    if ([System.IO.File]::Exists($intakeFile)) { [System.IO.File]::Delete($intakeFile) }
    $outIntake = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ExportIntake -RigTag "ci-smoke" -IntakeOutputPath $intakeFile 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and [System.IO.File]::Exists($intakeFile)) "Read-only -ExportIntake succeeded"

    $rawIntakeJson = [System.IO.File]::ReadAllText($intakeFile, [System.Text.Encoding]::UTF8)
    $intakeObj = $rawIntakeJson | ConvertFrom-Json
    Assert-Check ($intakeObj.schemaVersion -eq "1.0.0") "Intake JSON schemaVersion == 1.0.0"
    Assert-Check ($intakeObj.hostLabel -eq "ci-smoke") "Intake JSON anonymized hostLabel == ci-smoke"

    $userLeak = (-not [string]::IsNullOrWhiteSpace($env:USERNAME)) -and ($rawIntakeJson.IndexOf(("\Users\" + $env:USERNAME), [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
    $consoleLeak = (-not [string]::IsNullOrWhiteSpace($env:USERNAME)) -and ($outIntake.IndexOf(("\Users\" + $env:USERNAME), [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
    Assert-Check (-not $userLeak -and -not $consoleLeak) "Zero Windows username path leakage in exported intake JSON or console logs"

    $allRedactedNodes = $true
    foreach ($pn in @($intakeObj.pcieBus)) {
        if ($pn.instanceId -notmatch '\\NODE_\d+$') { $allRedactedNodes = $false }
    }
    foreach ($un in @($intakeObj.usbTopology.devices)) {
        if ($un.instanceId -notmatch '\\NODE_\d+$') { $allRedactedNodes = $false }
    }
    Assert-Check $allRedactedNodes "All PCIe MAC EUI-64s and USB hardware serial numbers redacted to NODE_xx tokens"

    Assert-Check ($intakeObj.silicon.physicalCores -ge 1 -and $intakeObj.silicon.microcodeHex -match '^0x[0-9A-F]+$' -and $intakeObj.silicon.maxL3GroupMiB -gt 0) ("Intake silicon, L3 cache & microcode populated ({0}C/{1}T, L3={2}MiB, ucode={3})" -f $intakeObj.silicon.physicalCores, $intakeObj.silicon.logicalProcessors, $intakeObj.silicon.maxL3GroupMiB, $intakeObj.silicon.microcodeHex)
    Assert-Check ($null -ne $intakeObj.silicon.PSObject.Properties['amdPpmSvc'] -and $null -ne $intakeObj.osPosture.PSObject.Properties['powerOverlayGuid'] -and $null -ne $intakeObj.osPosture.PSObject.Properties['backgroundBloatDetected']) "Intake v1.1.0 fields populated (amdPpmSvc, powerOverlayGuid, backgroundBloatDetected)"
    Assert-Check ($intakeObj.memory.populatedDimms -ge 1 -and $intakeObj.memory.configuredMTs -ge 1600) ("Intake zero-WMI SMBIOS Type 17 DRAM populated ({0} DIMMs @ {1} MT/s)" -f $intakeObj.memory.populatedDimms, $intakeObj.memory.configuredMTs)
    Assert-Check ($null -ne $intakeObj.usbTopology -and $null -ne $intakeObj.pcieBus -and $null -ne $intakeObj.faceitSecurity) "Intake USB hop tree, PCIe bus, and FACEIT security sections populated"

    # 4. Simulate `irm https://hardslate.com/run.ps1 | iex` In-Memory Execution ($PSCommandPath == "")
    $inMemCmd = '$raw = [System.IO.File]::ReadAllText(''' + $runPs1 + '''); & ([scriptblock]::Create($raw)) -AuditOnly'
    $inMemOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -Command $inMemCmd 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $inMemOut -match 'HARDSLATE(?:\s+LITE)?\s+8-BRANCH AUDIT' -and $inMemOut -match 'SUMMARY:') "In-memory irm|iex simulation (-AuditOnly with empty PSCommandPath) succeeded"

    # 5. Multi-Branch Synthetic Profile & Match Mode Dry-Runs (-WhatIfSwitch)
    $activeStateFile = [System.IO.Path]::Combine($env:HARDSLATE_LITE_HOME, "state", "active-profile.json")
    try {
        $profSingleX3d = [System.IO.Path]::Combine($repoRoot, "profiles", "examples", "synthetic-9800x3d-nvidia.json")
        $drySingle = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ApplyBaseline -WhatIfSwitch -ProfilePath $profSingleX3d 2>&1) -join "`n"
        Assert-Check ($LASTEXITCODE -eq 0 -and $drySingle -match 'AmdSingleCcdX3d' -and $drySingle -match 'UseNexusForGameBarEnabled.*= 0') "Single-CCD X3D + NVIDIA dry-run (-WhatIfSwitch) verified CPPC Balanced + GameBar Nexus=0"

        $profDualX3d = [System.IO.Path]::Combine($repoRoot, "profiles", "examples", "synthetic-7950x3d-radeon.json")
        $dryDual = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ApplyBaseline -WhatIfSwitch -ProfilePath $profDualX3d 2>&1) -join "`n"
        Assert-Check ($LASTEXITCODE -eq 0 -and $dryDual -match 'Dual-CCD X3D Guard: Kept GameBar presence') "Dual-CCD X3D + Radeon dry-run (-WhatIfSwitch) verified GameBar & amd3dvcacheSvc preservation"

        $dryMatch = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -EnterMatch -WhatIfSwitch -ProfilePath $profDualX3d 2>&1) -join "`n"
        $dryExit  = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ExitMatch -WhatIfSwitch 2>&1) -join "`n"
        Assert-Check ($LASTEXITCODE -eq 0 -and $dryMatch -match 'Arming Match Mode' -and $dryExit -match 'Restoring Daily Work Mode') "Match Mode Enter & Exit dry-runs (-WhatIfSwitch) succeeded cleanly"
    } finally {
        if ([System.IO.File]::Exists($activeStateFile)) {
            [System.IO.File]::Delete($activeStateFile)
        }
    }

    # 6. Headless WPF Match Deck XAML, "HARDSLATE" Rebrand & Selected Check Inspector Verification (-ValidateUi)
    $valOut = (& $psExe -STA -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ValidateUi 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $valOut -match 'VALIDATE_UI_OK:' -and $valOut -match 'Inspector=') ("WPF Match Deck -ValidateUi & Selected Check Inspector auto-select passed ({0})" -f ($valOut.Trim()))

    $uiCheckScript = [System.IO.Path]::Combine($ScratchOutputDir, "verify-ui-xaml.ps1")
    $uiCheckLines = @(
        ('$repoRoot = ''' + $repoRoot + ''''),
        '. ([System.IO.Path]::Combine($repoRoot, "src", "01-NativeInterop.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "03-AuditAndEnforce.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "05-MatchDeckUi.ps1"))',
        '[xml]$x = Get-HardslateMatchDeckXaml',
        '$title = [string]$x.Window.Title',
        '$ns = New-Object System.Xml.XmlNamespaceManager($x.NameTable)',
        '$ns.AddNamespace("w", "http://schemas.microsoft.com/winfx/2006/xaml/presentation")',
        '$ns.AddNamespace("x", "http://schemas.microsoft.com/winfx/2006/xaml")',
        '$tbs = @($x.SelectNodes("//w:TextBlock", $ns))',
        '$hasBrand = @($tbs | Where-Object { [string]$_.Text -eq "HARDSLATE" }).Count -ge 1',
        '$hasLegacyHeader = @($tbs | Where-Object { [string]$_.Text -match "//\s*LITE|HARDSLATE\s+LITE" }).Count -gt 0',
        '$hasInspHdr = @($tbs | Where-Object { [string]$_.Text -match "(?i)SELECTED CHECK INSPECTOR" }).Count -ge 1',
        '$reqNames = @("BorderInspector", "TxtInspectorStatus", "TxtInspectorDomain", "TxtInspectorCheck", "TxtInspectorDetail", "TxtInspectorFixHint")',
        '$missingNames = @($reqNames | Where-Object { $null -eq $x.SelectSingleNode(("//*[@x:Name=''" + $_ + "'']"), $ns) })',
        '$passHint = Get-HardslateCheckFixHint -Status "PASS" -Domain "SILICON" -Check "CPU" -Detail "OK"',
        '$warnHint = Get-HardslateCheckFixHint -Status "WARN" -Domain "POWER" -Check "Win11 Power Mode Slider" -Detail "961cc777-2547-4f9d-8174-7d86181b8a7a"',
        'Write-Output ("TITLE=" + $title)',
        'Write-Output ("BRAND_OK=" + ($title -match "^HARDSLATE\b" -and $title -notmatch "//\s*LITE|HARDSLATE\s+LITE" -and $hasBrand -and -not $hasLegacyHeader))',
        'Write-Output ("INSPECTOR_OK=" + ($hasInspHdr -and $missingNames.Count -eq 0 -and $passHint -eq "Compliant - no action required." -and -not [string]::IsNullOrWhiteSpace($warnHint)))'
    )
    [System.IO.File]::WriteAllLines($uiCheckScript, $uiCheckLines, (New-Object System.Text.UTF8Encoding($false)))
    $uiCheckOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $uiCheckScript 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $uiCheckOut -match 'BRAND_OK=True') "WPF Window Title and command header rebranded cleanly to HARDSLATE"
    Assert-Check ($LASTEXITCODE -eq 0 -and $uiCheckOut -match 'INSPECTOR_OK=True') "WPF Selected Check Inspector XAML controls and FixHint fallback helper verified"

    # 7. Verify New Audit Physics Checks (amdppm, 961cc777-2547-4f9d-8174-7d86181b8a7a slider, bloatware, Raptor Lake 0x12F scoping)
    $physCheckScript = [System.IO.Path]::Combine($ScratchOutputDir, "verify-audit-physics.ps1")
    $physCheckLines = @(
        ('$repoRoot = ''' + $repoRoot + ''''),
        '. ([System.IO.Path]::Combine($repoRoot, "src", "01-NativeInterop.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "02-IntakeEngine.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "03-AuditAndEnforce.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "04-MatchMode.ps1"))',
        '$rl12 = Test-IsIntelRaptorLakeCpu -Vendor "GenuineIntel" -ModelName "12th Gen Intel(R) Core(TM) i7-12700K"',
        '$rlUl = Test-IsIntelRaptorLakeCpu -Vendor "GenuineIntel" -ModelName "Intel(R) Core(TM) Ultra 9 285K"',
        '$rl13 = Test-IsIntelRaptorLakeCpu -Vendor "GenuineIntel" -ModelName "13th Gen Intel(R) Core(TM) i7-13700K"',
        '$rl14 = Test-IsIntelRaptorLakeCpu -Vendor "GenuineIntel" -ModelName "Intel(R) Core(TM) i7-14700K"',
        '$rlAm = Test-IsIntelRaptorLakeCpu -Vendor "AuthenticAMD" -ModelName "AMD Ryzen 5 7600X 6-Core Processor"',
        '$bloatHit = @(Get-RunningBloatwareDaemons -ProcessNames @("iCUE", "Overwolf", "svchost"))',
        '$bloatZero = @(Get-RunningBloatwareDaemons -ProcessNames @("explorer", "svchost"))',
        '$script:OrigGetReg = ${function:Get-HardslateRegValue}',
        '$script:MockRegMap = @{}',
        '$script:MockUcode = "0x12F"',
        'function Get-HardslateRegValue { param([Parameter(Mandatory=$true)][string]$Path, [Parameter(Mandatory=$true)][string]$Name) $k = ($Path + "|" + $Name); if ($script:MockRegMap.ContainsKey($k)) { return $script:MockRegMap[$k] }; return (& $script:OrigGetReg -Path $Path -Name $Name) }',
        'function Get-CpuMicrocodeHex { return $script:MockUcode }',
        '',
        '# Case A: AMD 7600X + Best Power Efficiency slider (961cc777-2547-4f9d-8174-7d86181b8a7a) + disabled amdppm Start=4',
        '$prof7600 = Import-HardslateLiteProfile -ProfilePath ([System.IO.Path]::Combine($repoRoot, "tests", "fixtures", "profile-amd-7600x-wifi.json"))',
        '$script:MockRegMap = @{',
        '    "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0|VendorIdentifier" = "AuthenticAMD"',
        '    "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0|ProcessorNameString" = "AMD Ryzen 5 7600X 6-Core Processor"',
        '    "HKLM:\SYSTEM\CurrentControlSet\Services\amdppm|Start" = 4',
        '    "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes|ActiveOverlayAcPowerScheme" = "{961cc777-2547-4f9d-8174-7d86181b8a7a}"',
        '}',
        '$script:MockUcode = "0xA601209"',
        '$snapAmd = Invoke-HardslateLiteAudit -Profile $prof7600',
        '$ppmRow = @($snapAmd.Checks | Where-Object { $_.Check -match "(?i)amdppm" }) | Select-Object -First 1',
        '$sliderWarnRow = @($snapAmd.Checks | Where-Object { $_.Detail -match "961cc777-2547-4f9d-8174-7d86181b8a7a" }) | Select-Object -First 1',
        '$bloatRow = @($snapAmd.Checks | Where-Object { $_.Check -match "(?i)Bloatware" }) | Select-Object -First 1',
        '',
        '# Case B: Intel 12700K Alder Lake (ucode 0x38, even with minMicrocodeHex=0x12F) -> zero 0x12F false warning & zero amdppm check',
        '$prof12700 = Import-HardslateLiteProfile -ProfilePath ([System.IO.Path]::Combine($repoRoot, "tests", "fixtures", "profile-intel-12700k.json"))',
        '$prof12700.cpu.minMicrocodeHex = "0x12F"',
        '$script:MockRegMap = @{',
        '    "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0|VendorIdentifier" = "GenuineIntel"',
        '    "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0|ProcessorNameString" = "12th Gen Intel(R) Core(TM) i7-12700K"',
        '    "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes|ActiveOverlayAcPowerScheme" = ""',
        '}',
        '$script:MockUcode = "0x38"',
        '$snapAlder = Invoke-HardslateLiteAudit -Profile $prof12700',
        '$alderUcodeWarn = @($snapAlder.Checks | Where-Object { $_.Domain -eq "SILICON" -and $_.Check -match "Microcode" -and $_.Status -ne "PASS" }).Count',
        '$alderPpmCount  = @($snapAlder.Checks | Where-Object { $_.Check -match "(?i)amdppm" }).Count',
        '$sliderPassRow  = @($snapAlder.Checks | Where-Object { $_.Check -match "(?i)Power Mode Slider" }) | Select-Object -First 1',
        '',
        '# Case C: Intel 14700K Raptor Lake (ucode 0x123) -> WARN on 0x12F microcode floor with BIOS FixHint',
        '$prof14700 = Import-HardslateLiteProfile -ProfilePath ([System.IO.Path]::Combine($repoRoot, "tests", "fixtures", "profile-intel-14700k.json"))',
        '$script:MockRegMap = @{',
        '    "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0|VendorIdentifier" = "GenuineIntel"',
        '    "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0|ProcessorNameString" = "Intel(R) Core(TM) i7-14700K"',
        '}',
        '$script:MockUcode = "0x123"',
        '$snapRaptor = Invoke-HardslateLiteAudit -Profile $prof14700',
        '$raptorUcodeRow = @($snapRaptor.Checks | Where-Object { $_.Check -eq "CPU Microcode Floor" }) | Select-Object -First 1',
        '',
        '$rlOk = (-not $rl12) -and (-not $rlUl) -and $rl13 -and $rl14 -and (-not $rlAm)',
        '$bloatOk = ($bloatHit.Count -eq 2) -and ($bloatZero.Count -eq 0) -and ($null -ne $bloatRow) -and (-not [string]::IsNullOrWhiteSpace($bloatRow.FixHint))',
        '$amdOk = ($null -ne $ppmRow) -and ($ppmRow.Status -eq "WARN") -and (-not [string]::IsNullOrWhiteSpace($ppmRow.FixHint)) -and ($alderPpmCount -eq 0)',
        '$sliderOk = ($null -ne $sliderWarnRow) -and ($sliderWarnRow.Status -eq "WARN") -and (-not [string]::IsNullOrWhiteSpace($sliderWarnRow.FixHint)) -and ($null -ne $sliderPassRow) -and ($sliderPassRow.Status -eq "PASS")',
        '$ucodeScopeOk = ($alderUcodeWarn -eq 0) -and ($null -ne $raptorUcodeRow) -and ($raptorUcodeRow.Status -eq "WARN") -and ($raptorUcodeRow.FixHint -match "BIOS|0x12F")',
        'Write-Output ("RL_OK=" + $rlOk + ";BLOAT_OK=" + $bloatOk + ";AMDPPM_OK=" + $amdOk + ";SLIDER_OK=" + $sliderOk + ";UCODE_OK=" + $ucodeScopeOk)'
    )
    [System.IO.File]::WriteAllLines($physCheckScript, $physCheckLines, (New-Object System.Text.UTF8Encoding($false)))
    $physCheckOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $physCheckScript 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $physCheckOut -match 'RL_OK=True;BLOAT_OK=True;AMDPPM_OK=True;SLIDER_OK=True;UCODE_OK=True') ("Audit physics verified: amdppm, Win11 961cc777 power slider, bloatware daemon detector, and Raptor Lake 0x12F microcode scoping ({0})" -f ($physCheckOut.Trim()))

    # 8. Verify Persistent First-Run Trust Notice State Round-Trip (ui-state.json)
    $uiStatePath = [System.IO.Path]::Combine($env:HARDSLATE_LITE_HOME, "state", "ui-state.json")
    if ([System.IO.File]::Exists($uiStatePath)) { [System.IO.File]::Delete($uiStatePath) }
    $persistCmd = ". '" + [System.IO.Path]::Combine($repoRoot, "src", "01-NativeInterop.ps1") + "'; . '" + [System.IO.Path]::Combine($repoRoot, "src", "03-AuditAndEnforce.ps1") + "'; . '" + [System.IO.Path]::Combine($repoRoot, "src", "05-MatchDeckUi.ps1") + "'; " +
        '$s0 = Get-HardslateUiState; Save-HardslateUiState -TrustNoticeDismissed $true; $s1 = Get-HardslateUiState; Write-Host (''FIRST='' + $s0.trustNoticeDismissed + '' AFTER='' + $s1.trustNoticeDismissed)'
    $persistOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -Command $persistCmd 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $persistOut -match 'FIRST=False AFTER=True' -and [System.IO.File]::Exists($uiStatePath)) "First-run Privacy & Anti-Cheat notice persists dismissal cleanly across runs"

    # 9. Verify Static Site Asset Cache-Bust Hashes & .htaccess Cache Discipline
    $siteDir      = [System.IO.Path]::Combine($repoRoot, "docs", "site")
    $siteIndex    = [System.IO.Path]::Combine($siteDir, "index.html")
    $siteCss      = [System.IO.Path]::Combine($siteDir, "styles.css")
    $siteJs       = [System.IO.Path]::Combine($siteDir, "app.js")
    $siteFavicon  = [System.IO.Path]::Combine($siteDir, "hardslate-favicon.svg")
    $siteHtaccess = [System.IO.Path]::Combine($siteDir, ".htaccess")
    Assert-Check ([System.IO.File]::Exists($siteIndex) -and [System.IO.File]::Exists($siteCss) -and [System.IO.File]::Exists($siteJs) -and [System.IO.File]::Exists($siteFavicon) -and [System.IO.File]::Exists($siteHtaccess)) "All 5 static site deployment assets exist in docs\site\"

    $indexHtmlRaw = [System.IO.File]::ReadAllText($siteIndex, [System.Text.Encoding]::ASCII)
    $cssSha8      = (Get-FileHash -LiteralPath $siteCss -Algorithm SHA256).Hash.ToLowerInvariant().Substring(0, 8)
    $jsSha8       = (Get-FileHash -LiteralPath $siteJs -Algorithm SHA256).Hash.ToLowerInvariant().Substring(0, 8)
    $favSha8      = (Get-FileHash -LiteralPath $siteFavicon -Algorithm SHA256).Hash.ToLowerInvariant().Substring(0, 8)
    $hashesSynced = ($indexHtmlRaw.IndexOf(('href="./styles.css?v=' + $cssSha8 + '"'), [System.StringComparison]::Ordinal) -ge 0) -and
                    ($indexHtmlRaw.IndexOf(('src="./app.js?v=' + $jsSha8 + '"'), [System.StringComparison]::Ordinal) -ge 0) -and
                    ($indexHtmlRaw.IndexOf(('href="./hardslate-favicon.svg?v=' + $favSha8 + '"'), [System.StringComparison]::Ordinal) -ge 0)
    Assert-Check $hashesSynced ("Site index.html cache-bust query hashes match live asset SHA-256 (css={0}, js={1}, svg={2})" -f $cssSha8, $jsSha8, $favSha8)

    $htaccessRaw = [System.IO.File]::ReadAllText($siteHtaccess, [System.Text.Encoding]::ASCII)
    $htaccessOk  = ($htaccessRaw -match '(?m)^\s*AddType\s+text/plain\s+\.ps1\s*$') -and
                   ($htaccessRaw -match 'no-cache,\s*must-revalidate') -and
                   ($htaccessRaw -match 'text/css\s+"access plus 1 hour"')
    Assert-Check $htaccessOk "Site .htaccess enforces text/plain for .ps1, no-cache for HTML/PS1, and overrides 7-day CSS TTL"

    Write-Host ""
    Write-Host ("ALL {0} HARDSLATE VERIFICATION & DEBUG CHECKS PASSED." -f $passed) -ForegroundColor Cyan
} finally {
    $env:HARDSLATE_LITE_HOME = $prevHome
    if ($createdScratch -and [System.IO.Directory]::Exists($ScratchOutputDir)) {
        try { [System.IO.Directory]::Delete($ScratchOutputDir, $true) } catch {}
    }
}
