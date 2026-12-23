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
$runPs1    = [System.IO.Path]::Combine($repoRoot, "hardslate.ps1")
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
    Assert-Check ($readmeRaw -match '(?m)^#\s+HARDSLATE\s*$' -and $readmeRaw -match 'irm\s+https://hardslate\.com/hardslate\.ps1\s*\|\s*iex' -and $readmeRaw -notmatch 'HARDSLATE\s*//\s*LITE') "README.md aligned to HARDSLATE header and irm https://hardslate.com/hardslate.ps1 | iex"

    # 2. Verify hardslate.ps1 exists, uses uniform CRLF, passes PS 5.1 AST & exports v1.5.0 CLI parameters
    Assert-Check ([System.IO.File]::Exists($runPs1)) "Compiled root hardslate.ps1 exists"
    $rawRun = [System.IO.File]::ReadAllText($runPs1, [System.Text.Encoding]::UTF8)
    $hasMixedEol = [regex]::IsMatch($rawRun, "(?<!`r)`n|`r(?!`n)")
    Assert-Check (-not $hasMixedEol) "Compiled hardslate.ps1 has uniform CRLF line endings (zero mixed LF/CRLF)"
    $tok = $null; $errs = $null
    $runAst = [System.Management.Automation.Language.Parser]::ParseInput($rawRun, [ref]$tok, [ref]$errs)
    Assert-Check ($null -eq $errs -or $errs.Count -eq 0) "Compiled hardslate.ps1 passes PowerShell 5.1 AST parser with 0 errors"
    $topParamNames = @($runAst.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
    $rbkTargetAst  = $runAst.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'RollbackTarget' } | Select-Object -First 1
    $rbkTargetSet  = if ($null -ne $rbkTargetAst) { $rbkTargetAst.Extent.Text -match "ValidateSet\s*\(\s*'Golden'\s*,\s*'Latest'\s*\)" } else { $false }
    $cliParamsOk   = ($topParamNames -contains 'ValidateUi') -and ($topParamNames -contains 'Rollback') -and
                     ($topParamNames -contains 'RollbackTarget') -and $rbkTargetSet -and
                     ($topParamNames -contains 'IncludeSteamCs2Files') -and ($topParamNames -contains 'CompileLocalProfile') -and
                     ($topParamNames -contains 'ManageAutoexec') -and ($topParamNames -contains 'InvokingUser')
    Assert-Check $cliParamsOk "Compiled hardslate.ps1 CLI AST exposes -ValidateUi, -Rollback, -RollbackTarget (Golden|Latest), -IncludeSteamCs2Files, -CompileLocalProfile, -ManageAutoexec & -InvokingUser"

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
    $mb = $intakeObj.mouseBench
    $mbSchemaOk = ($null -ne $mb) -and
                  ($null -ne $mb.PSObject.Properties['captured']) -and
                  ($null -ne $mb.PSObject.Properties['selectedDpi']) -and
                  ($null -ne $mb.PSObject.Properties['measuredSaturatedHz']) -and
                  ($null -ne $mb.PSObject.Properties['measuredTier']) -and
                  ($null -ne $mb.PSObject.Properties['jitterStdDevUs']) -and
                  (-not [bool]$mb.captured)
    Assert-Check $mbSchemaOk "Intake mouseBench schema block populated cleanly (captured=False when POLL BENCH not run)"

    # 4. Simulate `irm https://hardslate.com/hardslate.ps1 | iex` In-Memory Execution ($PSCommandPath == "")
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
        '$reqNames = @("BorderInspector", "InspectorAccentRail", "TxtInspectorStatus", "TxtInspectorDomain", "TxtInspectorCheck", "TxtInspectorDetail", "TxtInspectorFixHint")',
        '$missingNames = @($reqNames | Where-Object { $null -eq $x.SelectSingleNode(("//*[@x:Name=''" + $_ + "'']"), $ns) })',
        '$rawXaml = Get-HardslateMatchDeckXaml',
        '$hasM12A = ($rawXaml -match "M22,46 L64,25 L64,145 L22,166 Z") -and ($rawXaml -match "M22,106 L138,48 L138,78 L22,136 Z")',
        '$hasSiteTokens = ($rawXaml -match "#0A0B0E") -and ($rawXaml -match "#101319") -and ($rawXaml -match "#131720") -and ($rawXaml -match "#0C0E13") -and ($rawXaml -match "#06070A") -and ($rawXaml -match "#262D3B") -and ($rawXaml -match "#354054") -and ($rawXaml -match "#E2A434") -and ($rawXaml -match "#F3BA52") -and ($rawXaml -match "#84C5A8") -and ($rawXaml -match "#E56464") -and ($rawXaml -match "#EDEFF4")',
        '$noOffPaletteBlue = ($rawXaml -notmatch "#101720|#2E4460|#9EC5F0")',
        'Initialize-HardslateLiteNative',
        '$hasDwmInterop = [bool](([System.Management.Automation.PSTypeName]"HardslateLiteNative.DwmWindowInterop").Type)',
        '$passHint = Get-HardslateCheckFixHint -Status "PASS" -Domain "SILICON" -Check "CPU" -Detail "OK"',
        '$warnHint = Get-HardslateCheckFixHint -Status "WARN" -Domain "POWER" -Check "Win11 Power Mode Slider" -Detail "961cc777-2547-4f9d-8174-7d86181b8a7a"',
        'Write-Output ("TITLE=" + $title)',
        'Write-Output ("BRAND_OK=" + ($title -match "^HARDSLATE\b" -and $title -notmatch "//\s*LITE|HARDSLATE\s+LITE" -and $hasBrand -and -not $hasLegacyHeader))',
        'Write-Output ("CHASSIS_OK=" + ($hasM12A -and $hasSiteTokens -and $noOffPaletteBlue -and $hasDwmInterop))',
        'Write-Output ("INSPECTOR_OK=" + ($hasInspHdr -and $missingNames.Count -eq 0 -and $passHint -eq "Compliant - no action required." -and -not [string]::IsNullOrWhiteSpace($warnHint)))'
    )
    [System.IO.File]::WriteAllLines($uiCheckScript, $uiCheckLines, (New-Object System.Text.UTF8Encoding($false)))
    $uiCheckOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $uiCheckScript 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $uiCheckOut -match 'BRAND_OK=True') "WPF Window Title and command header rebranded cleanly to HARDSLATE"
    Assert-Check ($LASTEXITCODE -eq 0 -and $uiCheckOut -match 'CHASSIS_OK=True') "WPF Match Deck aligned to hardslate.com Machined Hairline Chassis (M12-A mark, site tokens, Sage vault, DWM dark frame)"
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

    # 8b. Verify v1.2.2 Regressions (autoexec.cfg regex scoping, UI FixHint button parity, Work Mode no-op guard)
    $src03Raw = [System.IO.File]::ReadAllText([System.IO.Path]::Combine($repoRoot, "src", "03-AuditAndEnforce.ps1"), [System.Text.Encoding]::ASCII)
    $src04Raw = [System.IO.File]::ReadAllText([System.IO.Path]::Combine($repoRoot, "src", "04-MatchMode.ps1"), [System.Text.Encoding]::ASCII)
    $noStaleHintLabels = ($src03Raw -notmatch 'ENFORCE BASELINE|ENTER MATCH|EXIT MATCH') -and ($src04Raw -notmatch 'ENFORCE BASELINE|ENTER MATCH|EXIT MATCH')
    Assert-Check $noStaleHintLabels "Zero stale FixHint button names (ENFORCE BASELINE / ENTER MATCH / EXIT MATCH) across src/03 and src/04"

    $sleepRx = '(?mi)^\s*engine_low_latency_sleep_after_client_tick\s+"?(1|true)"?(?:\s|//|$)'
    $cleanCfg = "engine_low_latency_sleep_after_client_tick `"false`"`r`ncl_allow_animated_avatars `"true`"`r`n// engine_low_latency_sleep_after_client_tick true"
    $badCfg1  = "engine_low_latency_sleep_after_client_tick `"true`""
    $badCfg2  = "engine_low_latency_sleep_after_client_tick 1"
    $rxOk = (-not ($cleanCfg -match $sleepRx)) -and ($badCfg1 -match $sleepRx) -and ($badCfg2 -match $sleepRx)
    Assert-Check $rxOk "CS2 autoexec.cfg Reflex sleep regex ignores unrelated 'true' lines/comments and catches 1/true overrides"

    $noopExitOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ExitMatch 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $noopExitOut -match 'Daily Work Mode is already active') "Exit-HardslateMatchMode safely no-ops when Match Mode is not armed"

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

    $siteJsRaw = [System.IO.File]::ReadAllText($siteJs, [System.Text.Encoding]::ASCII)
    $noJsClipboardWrite = ($siteJsRaw -notmatch 'navigator\.clipboard|writeText|clipboardData|execCommand\s*\(\s*["'']copy["'']')
    Assert-Check $noJsClipboardWrite "Site app.js uses Select-Only flow with zero JS clipboard writes or clipboardData access (prevents uBlock Origin ClickFix alerts)"

    # 10. Verify v1.3.0 Unit Invariants (Zero Host Mutation):
    #     (1) Bit-63 ConvertTo-SignedAffinityIntPtr, (2) Dual-CCD Compute-DefaultSafeIrqMasks,
    #     (3) Resolve-DimmChannelEstimate, (4) Steam -threads/-high & _hasIllegalMultiActionJumpthrow,
    #     (5) Cross-rig profile mismatch & cs2.exe running guard, (6) Window.Icon, BtnResetProfile, BtnCopyCheck & Clear-HardslateActiveProfile
    $v130UnitScript = [System.IO.Path]::Combine($ScratchOutputDir, "verify-v130-units.ps1")
    $v130UnitLines = @(
        'Set-StrictMode -Version Latest',
        '$ErrorActionPreference = "Stop"',
        ('$repoRoot = ''' + $repoRoot + ''''),
        ('$scratch  = ''' + $ScratchOutputDir + ''''),
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "v130-home")',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "01-NativeInterop.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "02-IntakeEngine.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "03-AuditAndEnforce.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "04-MatchMode.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "05-MatchDeckUi.ps1"))',
        '',
        '# (1) Bit-63 ConvertTo-SignedAffinityIntPtr without OverflowException',
        '$u64Bit63 = ConvertFrom-HexUInt64 -Hex "0x8000000000000000"',
        '$ptrBit63 = ConvertTo-SignedAffinityIntPtr -Mask $u64Bit63',
        '$ptrMax64 = ConvertTo-SignedAffinityIntPtr -Mask ([uint64]::MaxValue)',
        '$ptrBit01 = ConvertTo-SignedAffinityIntPtr -Mask ([uint64]2)',
        '$bit63Ok  = ($u64Bit63 -eq ([uint64]1 -shl 63)) -and ($ptrBit63 -is [IntPtr]) -and ($ptrBit63.ToInt64() -eq [int64]::MinValue) -and ($ptrMax64.ToInt64() -eq -1L) -and ($ptrBit01.ToInt64() -eq 2L)',
        'Write-Output ("BIT63_OK=" + $bit63Ok)',
        '',
        '# (2) Dual-CCD Compute-DefaultSafeIrqMasks isolates GPU/xHCI/VOIP onto smaller L3 CCD off CCD0 and off CPU 0',
        '$in7950Raw = [System.IO.File]::ReadAllText([System.IO.Path]::Combine($repoRoot, "tests", "fixtures", "intake-dual-ccd-7950x3d-broken.json"), [System.Text.Encoding]::UTF8)',
        '$in7950Obj = $in7950Raw | ConvertFrom-Json',
        '$dualIrq   = Compute-DefaultSafeIrqMasks -Topo $in7950Obj.silicon -ArchClass "AmdDualCcdX3d"',
        '$xM = ConvertFrom-HexUInt64 -Hex $dualIrq.XhciHex',
        '$gM = ConvertFrom-HexUInt64 -Hex $dualIrq.GpuHex',
        '$vM = ConvertFrom-HexUInt64 -Hex $dualIrq.VoipHex',
        '$ccd0Vcache = ConvertFrom-HexUInt64 -Hex "0xFFFF"',
        '$ccd1Freq   = ConvertFrom-HexUInt64 -Hex "0xFFFF0000"',
        '$xSingleBit = ($xM -gt 0) -and (($xM -band ($xM - [uint64]1)) -eq 0)',
        '$gSingleBit = ($gM -gt 0) -and (($gM -band ($gM - [uint64]1)) -eq 0)',
        '$xCore = @($in7950Obj.silicon.cores | Where-Object { (([uint64]$_.LogicalMask) -band $xM) -eq $xM }) | Select-Object -First 1',
        '$gCore = @($in7950Obj.silicon.cores | Where-Object { (([uint64]$_.LogicalMask) -band $gM) -eq $gM }) | Select-Object -First 1',
        '$dualCcdOk = $xSingleBit -and $gSingleBit -and ($vM -gt 0) -and',
        '             ($null -ne $xCore) -and ($null -ne $gCore) -and ($xCore.CoreIndex -ne $gCore.CoreIndex) -and',
        '             (($xM -band $ccd0Vcache) -eq 0) -and (($gM -band $ccd0Vcache) -eq 0) -and (($vM -band $ccd0Vcache) -eq 0) -and',
        '             (($xM -band $ccd1Freq) -eq $xM) -and (($gM -band $ccd1Freq) -eq $gM) -and (($vM -band $ccd1Freq) -eq $vM) -and',
        '             (($xM -band [uint64]1) -eq 0) -and (($gM -band [uint64]1) -eq 0) -and (($vM -band [uint64]1) -eq 0) -and',
        '             (($vM -band ([uint64]$xCore.LogicalMask)) -eq 0) -and (($vM -band ([uint64]$gCore.LogicalMask)) -eq 0)',
        'Write-Output ("DUAL_CCD_OK=" + $dualCcdOk)',
        '',
        '# (3) Resolve-DimmChannelEstimate (A2+B2 => 2, A1+A2 => 1, single DIMM => 1) + DRAM Channel Audit Check',
        '$chDual   = Resolve-DimmChannelEstimate -Dimms @([pscustomobject]@{ DeviceLocator = "DIMM_A2"; BankLabel = "P0 CHANNEL A" }, [pscustomobject]@{ DeviceLocator = "DIMM_B2"; BankLabel = "P0 CHANNEL B" })',
        '$chSame   = Resolve-DimmChannelEstimate -Dimms @([pscustomobject]@{ DeviceLocator = "DIMM_A1"; BankLabel = "P0 CHANNEL A" }, [pscustomobject]@{ DeviceLocator = "DIMM_A2"; BankLabel = "P0 CHANNEL A" })',
        '$chSingle = Resolve-DimmChannelEstimate -Dimms @([pscustomobject]@{ DeviceLocator = "DIMM_A2"; BankLabel = "P0 CHANNEL A" })',
        '$inSameCh = ($in7950Raw | ConvertFrom-Json)',
        '$inSameCh.memory.dimms[0].deviceLocator = "DIMM_A1"',
        '$inSameCh.memory.dimms[0].bankLabel     = "P0 CHANNEL A"',
        '$inSameCh.memory.dimms[1].deviceLocator = "DIMM_A2"',
        '$inSameCh.memory.dimms[1].bankLabel     = "P0 CHANNEL A"',
        '$prof7950 = Import-HardslateLiteProfile -ProfilePath ([System.IO.Path]::Combine($repoRoot, "tests", "fixtures", "profile-dual-ccd-7950x3d.json"))',
        '$audSameCh = Invoke-HardslateLiteAudit -Profile $prof7950 -SyntheticIntake $inSameCh',
        '$dramChRow = @($audSameCh.Checks | Where-Object { $_.Domain -eq "MEMORY" -and $_.Check -eq "DRAM Channel Topology" }) | Select-Object -First 1',
        '$dimmEstOk = ($chDual -eq 2) -and ($chSame -eq 1) -and ($chSingle -eq 1) -and ($null -ne $dramChRow) -and ($dramChRow.Status -eq "WARN")',
        'Write-Output ("DIMM_CH_OK=" + $dimmEstOk)',
        '',
        '# (4) Steam -threads/-high launch-option warning, _hasIllegalMultiActionJumpthrow, cs2_video.txt sync, BCD timer & HVCI WARN',
        '$cs2MockDir = [System.IO.Path]::Combine($scratch, "mock-cs2")',
        '$cfgDir     = [System.IO.Path]::Combine($cs2MockDir, "game", "csgo", "cfg")',
        '$udCfgDir   = [System.IO.Path]::Combine($cs2MockDir, "userdata", "12345", "730", "local", "cfg")',
        '$udVdfDir   = [System.IO.Path]::Combine($cs2MockDir, "userdata", "12345", "config")',
        'foreach ($d in @($cfgDir, $udCfgDir, $udVdfDir)) { $null = [System.IO.Directory]::CreateDirectory($d) }',
        '$aeMock  = [System.IO.Path]::Combine($cfgDir, "autoexec.cfg")',
        '$prMock  = [System.IO.Path]::Combine($cfgDir, "hardslate_prefs.cfg")',
        '$vidMock = [System.IO.Path]::Combine($udCfgDir, "cs2_video.txt")',
        '$vdfMock = [System.IO.Path]::Combine($udVdfDir, "localconfig.vdf")',
        'Write-HardslateUtf8File -Path $aeMock -Content ("rate `"786432`"`r`nexec hardslate_prefs.cfg`r`n")',
        'Write-HardslateUtf8File -Path $prMock -Content ("sensitivity `"1.2`"`r`nbind `"v`" `"-attack; +jump`"`r`n")',
        'Write-HardslateUtf8File -Path $vidMock -Content ("`"video.cfg`"`r`n{`r`n`t`"setting.fullscreen`"`t`t`"0`"`r`n`t`"setting.mat_vsync`"`t`t`"0`"`r`n`t`"setting.refreshrate_numerator`"`t`t`"60`"`r`n`t`"setting.refreshrate_denominator`"`t`t`"1`"`r`n}`r`n")',
        'Write-HardslateUtf8File -Path $vdfMock -Content ("`"UserLocalConfigStore`"`r`n{`r`n`t`"system`"`r`n`t{`r`n`t`t`"EnableGameOverlay`"`t`t`"1`"`r`n`t}`r`n`t`"Software`"`r`n`t{`r`n`t`t`"Valve`"`r`n`t`t{`r`n`t`t`t`"Steam`"`r`n`t`t`t{`r`n`t`t`t`t`"apps`"`r`n`t`t`t`t{`r`n`t`t`t`t`t`"730`"`r`n`t`t`t`t`t{`r`n`t`t`t`t`t`t`"LaunchOptions`"`t`t`"-high -threads 16 -novid`"`r`n`t`t`t`t`t`t`"OverlayAppEnable`"`t`t`"1`"`r`n`t`t`t`t`t}`r`n`t`t`t`t}`r`n`t`t`t}`r`n`t`t}`r`n`t}`r`n}`r`n")',
        '$parsedCvars = Parse-ExistingCs2Cvars -CandidateFiles @($aeMock, $prMock)',
        '$origSteamFn = ${function:Resolve-SteamAndCs2Discovery}',
        'function Resolve-SteamAndCs2Discovery { return [PSCustomObject]@{ SteamRoot = $cs2MockDir; Libraries = @($cs2MockDir); Cs2InstallDir = $cs2MockDir; Cs2CfgDir = $cfgDir; AutoexecPath = $aeMock; PrefsPath = $prMock; ActiveAccountId = "12345"; Userdata730Cfg = $udCfgDir; VideoTxtPath = $vidMock; LocalConfigVdf = $vdfMock } }',
        '$autoProf = Build-AutoBaselineProfileFromLiveHost',
        '$autoProf.display.targetRefreshHz = 240',
        '$audCs2 = Invoke-HardslateLiteAudit -Profile $autoProf',
        '${function:Resolve-SteamAndCs2Discovery} = $origSteamFn',
        '$loRow   = @($audCs2.Checks | Where-Object { $_.Domain -eq "CS2" -and $_.Check -eq "Steam Launch Options & Overlay" }) | Select-Object -First 1',
        '$bindRow = @($audCs2.Checks | Where-Object { $_.Domain -eq "CS2" -and $_.Check -eq "CS2 Multi-Action Bind Compliance" }) | Select-Object -First 1',
        '$vidRow  = @($audCs2.Checks | Where-Object { $_.Domain -eq "CS2" -and $_.Check -match "cs2_video\.txt" }) | Select-Object -First 1',
        '$inBcdHvci = ($in7950Raw | ConvertFrom-Json)',
        '$inBcdHvci | Add-Member -MemberType NoteProperty -Name "rawBcdText" -Value ("Windows Boot Loader`r`n-------------------`r`nidentifier {current}`r`nuseplatformclock Yes`r`n") -Force',
        '$inBcdHvci.faceitSecurity.hvciActive = $false',
        '$audBcdHvci = Invoke-HardslateLiteAudit -Profile $prof7950 -SyntheticIntake $inBcdHvci',
        '$bcdRow  = @($audBcdHvci.Checks | Where-Object { $_.Domain -eq "KERNEL" -and $_.Check -match "BCD Hardware Timer" }) | Select-Object -First 1',
        '$hvciRow = @($audBcdHvci.Checks | Where-Object { $_.Domain -eq "FACEIT AC" }) | Select-Object -First 1',
        '$cs2AndAuditOk = ([bool]$parsedCvars["_hasIllegalMultiActionJumpthrow"]) -and',
        '                 ($null -ne $loRow -and $loRow.Status -eq "WARN" -and $loRow.Detail -match "-high" -and $loRow.Detail -match "-threads") -and',
        '                 ($null -ne $bindRow -and $bindRow.Status -eq "WARN") -and',
        '                 ($null -ne $vidRow -and $vidRow.Status -eq "WARN") -and',
        '                 ($null -ne $bcdRow -and $bcdRow.Status -eq "FAIL" -and $bcdRow.FixHint -match "bcdedit /deletevalue useplatformclock") -and',
        '                 ($null -ne $hvciRow -and $hvciRow.Status -eq "WARN")',
        'Write-Output ("CS2_AUDIT_OK=" + $cs2AndAuditOk)',
        '',
        '# (5) Cross-rig profile mismatch guard blocks live enforce on wrong vendor / out-of-bounds mask while allowing -WhatIf',
        '$liveTopo = [HardslateLiteNative.SiliconInterop]::QueryTopology()',
        '$liveVen  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()',
        '$wrongProfPath = if ($liveVen -match "(?i)Intel") {',
        '    [System.IO.Path]::Combine($repoRoot, "tests", "fixtures", "profile-dual-ccd-7950x3d.json")',
        '} else {',
        '    [System.IO.Path]::Combine($repoRoot, "tests", "fixtures", "profile-intel-14700k.json")',
        '}',
        '$wrongProf = Import-HardslateLiteProfile -ProfilePath $wrongProfPath',
        '$audMismatch = Invoke-HardslateLiteAudit -Profile $wrongProf',
        '$hwMatchRow  = @($audMismatch.Checks | Where-Object { $_.Domain -eq "SILICON" -and $_.Check -eq "Profile Hardware Match" }) | Select-Object -First 1',
        '$whatIfAllowed = $false',
        'try { Invoke-HardslateLiteEnforce -Profile $wrongProf -WhatIf $true; $whatIfAllowed = $true } catch {}',
        '$wrongVenBlocked = $false',
        'try { Invoke-HardslateLiteEnforce -Profile $wrongProf -WhatIf $false } catch { if ($_.Exception.Message -match "Cross-rig hardware safety block") { $wrongVenBlocked = $true } }',
        '$oobCheck = Test-HardslateProfileHardwareMatch -Profile ([pscustomobject]@{ cpu = [pscustomobject]@{ architectureClass = "IntelHybrid"; expectedModelSubstring = "" }; pciIrq = [pscustomobject]@{ gpuIrqMaskHex = "0x100000"; xhciIrqMaskHex = "0x4" } }) -LiveVendor "GenuineIntel" -LiveModelName "Intel Core" -LiveLogicalProcessors 16',
        '$oobLiveBlocked = $true',
        'if ([int]$liveTopo.LogicalProcessors -lt 64) {',
        '    $oobLiveBlocked = $false',
        '    $oobProf = Build-AutoBaselineProfileFromLiveHost',
        '    $oobProf.isAutoScan = $false',
        '    $oobProf.pciIrq.gpuIrqMaskHex = ("0x{0:X}" -f ([uint64]1 -shl [int]$liveTopo.LogicalProcessors))',
        '    $oobWhatIfOk = $false',
        '    try { Invoke-HardslateLiteEnforce -Profile $oobProf -WhatIf $true; $oobWhatIfOk = $true } catch {}',
        '    try { Invoke-HardslateLiteEnforce -Profile $oobProf -WhatIf $false } catch { if ($oobWhatIfOk -and $_.Exception.Message -match "Cross-rig hardware safety block.*IRQ mask exceeds") { $oobLiveBlocked = $true } }',
        '}',
        '$origCs2Run = ${function:Test-HardslateCs2Running}',
        'function Test-HardslateCs2Running { return $true }',
        '$cs2EnfBlocked = $false; $cs2RbkBlocked = $false',
        'try { Invoke-HardslateLiteEnforce -Profile (Build-AutoBaselineProfileFromLiveHost) -WhatIf $false } catch { if ($_.Exception.Message -match "cs2\.exe") { $cs2EnfBlocked = $true } }',
        'try { Restore-HardslatePreApplyBackup } catch { if ($_.Exception.Message -match "cs2\.exe") { $cs2RbkBlocked = $true } }',
        '${function:Test-HardslateCs2Running} = $origCs2Run',
        '$guardOk = ($null -ne $hwMatchRow -and $hwMatchRow.Status -eq "FAIL") -and $whatIfAllowed -and $wrongVenBlocked -and ($oobCheck.Status -eq "FAIL" -and $oobCheck.MaskOutOfBounds) -and $oobLiveBlocked -and $cs2EnfBlocked -and $cs2RbkBlocked',
        'Write-Output ("CROSS_RIG_OK=" + $guardOk)',
        '',
        '# (6) Window.Icon, BtnResetProfile, BtnCopyCheck & Clear-HardslateActiveProfile round-trip',
        'Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase',
        '[xml]$xamlDoc = Get-HardslateMatchDeckXaml',
        '$winObj = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader($xamlDoc)))',
        '$winObj.Icon = New-HardslateWindowIcon',
        '$btnReset = $winObj.FindName("BtnResetProfile")',
        '$btnCopy  = $winObj.FindName("BtnCopyCheck")',
        '$stateJsonPath = Get-HardslateActiveProfileStatePath',
        '$loadedCustom  = Import-HardslateLiteProfile -ProfilePath ([System.IO.Path]::Combine($repoRoot, "profiles", "examples", "synthetic-9800x3d-nvidia.json"))',
        '$hadStateAfterImport = [System.IO.File]::Exists($stateJsonPath) -and (-not (Get-ActiveOrAutoHardslateProfile).isAutoScan)',
        '$clearedProf = Clear-HardslateActiveProfile',
        '$stateGoneAfterClear = (-not [System.IO.File]::Exists($stateJsonPath)) -and ([bool]$clearedProf.isAutoScan) -and ($clearedProf.profileId -eq "auto-live-scan") -and ([bool](Get-ActiveOrAutoHardslateProfile).isAutoScan)',
        '$uiRoundTripOk = ($null -ne $winObj.Icon) -and ($winObj.Icon.PixelWidth -eq 32) -and ($winObj.Icon.PixelHeight -eq 32) -and',
        '                 ($null -ne $btnReset) -and ([string]$btnReset.Content -eq "AUTO-SCAN") -and',
        '                 ($null -ne $btnCopy) -and ([string]$btnCopy.Content -eq "COPY CHECK") -and',
        '                 $hadStateAfterImport -and $stateGoneAfterClear',
        'Write-Output ("UI_RESET_OK=" + $uiRoundTripOk)',
        '',
        '# (7) Rollback snapshot v1.5.0 schema symmetry (Golden + History + Latest + CS2 SHA-256 + CoreAudio + Defender ledger) & WhatIf reboot tracking',
        '$bkpPath = Save-HardslatePreApplyBackup -Profile (Build-AutoBaselineProfileFromLiveHost)',
        'Add-HardslateBackupDefenderExclusions -BackupPath $bkpPath -AddedPaths @("C:\Mock\CS2\game", "C:\Mock\CS2\game")',
        '$bkpObj  = (Read-HardslateUtf8File -Path $bkpPath) | ConvertFrom-Json',
        '$bkpPaths = Get-HardslateBackupPaths',
        '$bkpSymOk = ($bkpObj.schemaVersion -eq "1.5.0") -and',
        '            ([System.IO.File]::Exists($bkpPaths.GoldenSnapshotPath)) -and',
        '            ([System.IO.File]::Exists($bkpPaths.LatestPointerPath)) -and',
        '            ([System.IO.File]::Exists($bkpPaths.DefenderLedgerPath)) -and',
        '            ($null -ne $bkpObj.PSObject.Properties["balancedPower"]) -and',
        '            ($null -ne $bkpObj.PSObject.Properties["matchPlanExistedBefore"]) -and',
        '            ($null -ne $bkpObj.PSObject.Properties["coreAudioEndpoints"]) -and',
        '            ($null -ne $bkpObj.PSObject.Properties["coreAudioDefaults"]) -and',
        '            ($null -ne $bkpObj.PSObject.Properties["cs2Files"]) -and',
        '            (@($bkpObj.defenderExclusionsAdded).Count -eq 1) -and',
        '            ($null -ne $script:LastEnforceRebootState) -and',
        '            ($script:LastEnforceRebootState.RebootRequired -is [bool])',
        'Write-Output ("ROLLBACK_SNAP_OK=" + $bkpSymOk)',
        '',
        '# (8) Mouse Polling, DPI Saturation & CS2 eDPI Kinematics Diagnostics + Synthetic Audit Wiring',
        '$k8k  = Test-HardslateMouseKinematics -MeasuredHz 7950 -SelectedDpi 800  -JitterStdDevUs 22 -DisplayHz 360 -PhysicalCores 8 -Cs2Sensitivity 1.0',
        '$k4kM = Test-HardslateMouseKinematics -MeasuredHz 3980 -SelectedDpi 1600 -JitterStdDevUs 18 -DisplayHz 144 -PhysicalCores 8 -Cs2Sensitivity 0.55',
        '$k4kC = Test-HardslateMouseKinematics -MeasuredHz 3980 -SelectedDpi 1600 -JitterStdDevUs 18 -DisplayHz 360 -PhysicalCores 6 -Cs2Sensitivity 0.55',
        '$kEdp = Test-HardslateMouseKinematics -MeasuredHz 1995 -SelectedDpi 3200 -JitterStdDevUs 16 -DisplayHz 240 -PhysicalCores 8 -Cs2Sensitivity 1.0',
        '$kOk  = Test-HardslateMouseKinematics -MeasuredHz 1995 -SelectedDpi 1600 -JitterStdDevUs 15 -DisplayHz 360 -PhysicalCores 8 -Cs2Sensitivity 0.55',
        '$inKinWarn = ($in7950Raw | ConvertFrom-Json)',
        '$inKinWarn | Add-Member -MemberType NoteProperty -Name "mouseBench" -Value ([pscustomobject]@{ captured = $true; selectedDpi = 800; targetHz = 8000; measuredSaturatedHz = 7950; jitterStdDevUs = 24.0 }) -Force',
        '$audKinWarn = Invoke-HardslateLiteAudit -Profile $prof7950 -SyntheticIntake $inKinWarn',
        '$kinWarnRow = @($audKinWarn.Checks | Where-Object { $_.Domain -eq "INPUT" -and $_.Check -eq "Mouse Polling & DPI Kinematics" }) | Select-Object -First 1',
        '$inKinPass = ($in7950Raw | ConvertFrom-Json)',
        '$inKinPass | Add-Member -MemberType NoteProperty -Name "mouseBench" -Value ([pscustomobject]@{ captured = $true; selectedDpi = 1600; targetHz = 2000; measuredSaturatedHz = 1995; jitterStdDevUs = 15.0 }) -Force',
        '$inKinPass.cs2.existingCvars | Add-Member -MemberType NoteProperty -Name "sensitivity" -Value "0.55" -Force',
        '$audKinPass = Invoke-HardslateLiteAudit -Profile $prof7950 -SyntheticIntake $inKinPass',
        '$kinPassRow = @($audKinPass.Checks | Where-Object { $_.Domain -eq "INPUT" -and $_.Check -eq "Mouse Polling & DPI Kinematics" }) | Select-Object -First 1',
        '$inKinInfo = ($in7950Raw | ConvertFrom-Json)',
        '$inKinInfo | Add-Member -MemberType NoteProperty -Name "mouseBench" -Value ([pscustomobject]@{ captured = $false; selectedDpi = 1600; targetHz = 2000; measuredSaturatedHz = 0; jitterStdDevUs = 0 }) -Force',
        '$audKinInfo = Invoke-HardslateLiteAudit -Profile $prof7950 -SyntheticIntake $inKinInfo',
        '$kinInfoRow = @($audKinInfo.Checks | Where-Object { $_.Domain -eq "INPUT" -and $_.Check -eq "Mouse Polling & DPI Kinematics" }) | Select-Object -First 1',
        '$kinOk = ($k8k.Status -eq "WARN" -and $k8k.Detail -match "8000 Hz" -and $k8k.Detail -match "under-saturated") -and',
        '         ($k4kM.Status -eq "WARN" -and $k4kM.Detail -match "4000 Hz polling overkill" -and $k4kM.Detail -match "144 Hz") -and',
        '         ($k4kC.Status -eq "WARN" -and $k4kC.Detail -match "4000 Hz polling overkill" -and $k4kC.Detail -match "6 physical CPU cores") -and',
        '         ($kEdp.Status -eq "WARN" -and $kEdp.Edpi -eq 3200 -and $kEdp.Detail -match "CS2 eDPI too high") -and',
        '         ($kOk.Status -eq "PASS" -and $kOk.Edpi -eq 880 -and $kOk.Cm360 -gt 45 -and $kOk.Cm360 -lt 49) -and',
        '         ($null -ne $kinWarnRow -and $kinWarnRow.Status -eq "WARN" -and $kinWarnRow.FixHint -match "2000 Hz") -and',
        '         ($null -ne $kinPassRow -and $kinPassRow.Status -eq "PASS") -and',
        '         ($null -ne $kinInfoRow -and $kinInfoRow.Status -eq "INFO" -and $kinInfoRow.FixHint -match "POLL BENCH")',
        'Write-Output ("MOUSE_KIN_OK=" + $kinOk)'
    )
    [System.IO.File]::WriteAllLines($v130UnitScript, $v130UnitLines, (New-Object System.Text.UTF8Encoding($false)))
    $v130Out = (& $psExe -STA -NoProfile -ExecutionPolicy Bypass -File $v130UnitScript 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v130Out -match 'BIT63_OK=True') "v1.3.0 Bit-63 (0x8000000000000000) ConvertTo-SignedAffinityIntPtr verified without OverflowException"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v130Out -match 'DUAL_CCD_OK=True') "v1.3.0 Dual-CCD Compute-DefaultSafeIrqMasks isolates GPU/xHCI/VOIP onto smaller L3 CCD off CCD0 and off CPU 0"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v130Out -match 'DIMM_CH_OK=True') "v1.3.0 Resolve-DimmChannelEstimate (A2+B2=>2, A1+A2=>1, 1xDIMM=>1) & DRAM Channel Topology WARN verified"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v130Out -match 'CS2_AUDIT_OK=True') "v1.3.0 Steam -threads/-high launch warning, _hasIllegalMultiActionJumpthrow, cs2_video.txt sync, BCD timer & HVCI WARN verified"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v130Out -match 'CROSS_RIG_OK=True') "v1.3.0 Cross-rig profile mismatch & cs2.exe guards block live enforce while allowing -WhatIf"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v130Out -match 'UI_RESET_OK=True') "v1.3.0 Window.Icon (32x32), BtnResetProfile, BtnCopyCheck & Clear-HardslateActiveProfile round-trip verified"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v130Out -match 'ROLLBACK_SNAP_OK=True') "v1.5.0 Rollback snapshot schema symmetry (Golden, History, Latest, CS2 SHA-256, CoreAudio, Balanced AC, MatchPlan, Defender ledger) verified"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v130Out -match 'MOUSE_KIN_OK=True') "Mouse polling overkill (8000/4000 Hz), DPI saturation, CS2 eDPI (>1600) & INPUT audit row verified"

    # 11. Verify Hardened CS2 Non-Destructive Invariants, Fail-Closed Snapshot Gate, Immutable Golden Snapshot, Change Receipts & Symmetrical Rollback
    $cs2SafetyScript = [System.IO.Path]::Combine($ScratchOutputDir, "verify-cs2-snapshot-hardening.ps1")
    $cs2SafetyLines = @(
        'Set-StrictMode -Version Latest',
        '$ErrorActionPreference = "Stop"',
        ('$repoRoot = ''' + $repoRoot + ''''),
        ('$scratch  = ''' + $ScratchOutputDir + ''''),
        '. ([System.IO.Path]::Combine($repoRoot, "src", "01-NativeInterop.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "02-IntakeEngine.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "03-AuditAndEnforce.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "04-MatchMode.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "05-MatchDeckUi.ps1"))',
        '',
        '# (1) Static guard: zero forbidden taste/audio/host_writeconfig emissions in Deploy-HardslateTwoTierCs2Config',
        '#     plus opt-in manageAutoexec default=false and zero fabricated defaults in UI XAML',
        '$src03Path = [System.IO.Path]::Combine($repoRoot, "src", "03-AuditAndEnforce.ps1")',
        '$src03Text = [System.IO.File]::ReadAllText($src03Path, [System.Text.Encoding]::UTF8)',
        '$toks = $null; $errs = $null',
        '$ast = [System.Management.Automation.Language.Parser]::ParseInput($src03Text, [ref]$toks, [ref]$errs)',
        '$deployFn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq "Deploy-HardslateTwoTierCs2Config" }, $true)',
        '$deployBody = if ($null -ne $deployFn) { $deployFn.Extent.Text } else { "" }',
        '$forbiddenTokens = @("sensitivity", "volume", "cl_crosshair", "snd_headphone_eq", "snd_spatialize_lerp", "snd_steamaudio_enable_perspective_correction", "snd_mixahead", "host_writeconfig", "hardslate_prefs")',
        '$leakedTokens = @($forbiddenTokens | Where-Object { $deployBody -match [regex]::Escape($_) })',
        '$schemaJson = ([System.IO.File]::ReadAllText([System.IO.Path]::Combine($repoRoot, "profiles", "profile.schema.json"), [System.Text.Encoding]::UTF8)) | ConvertFrom-Json',
        '$autoProfile = Build-AutoBaselineProfileFromLiveHost',
        '[xml]$xamlChk = Get-HardslateMatchDeckXaml',
        '$nsChk = New-Object System.Xml.XmlNamespaceManager($xamlChk.NameTable)',
        '$nsChk.AddNamespace("w", "http://schemas.microsoft.com/winfx/2006/xaml/presentation")',
        '$nsChk.AddNamespace("x", "http://schemas.microsoft.com/winfx/2006/xaml")',
        '$noFakeUiDefaults = $true',
        'foreach ($tbName in @("TxtCsSens", "TxtCsSize", "TxtCsGap", "TxtCsThick", "TxtCsColor")) {',
        '    $nd = $xamlChk.SelectSingleNode(("//*[@x:Name=''" + $tbName + "'']"), $nsChk)',
        '    if ($null -eq $nd -or -not [string]::IsNullOrEmpty([string]$nd.GetAttribute("Text"))) { $noFakeUiDefaults = $false }',
        '}',
        '$hasNewUiControls = ($null -ne $xamlChk.SelectSingleNode("//*[@x:Name=''ChkManageCs2Autoexec'']", $nsChk)) -and',
        '                    ($null -ne $xamlChk.SelectSingleNode("//*[@x:Name=''BtnChangeReceipt'']", $nsChk)) -and',
        '                    ($null -ne $xamlChk.SelectSingleNode("//*[@x:Name=''ModalPreApplyPreview'']", $nsChk)) -and',
        '                    ($null -ne $xamlChk.SelectSingleNode("//*[@x:Name=''ModalReceipt'']", $nsChk))',
        '$staticOk = ($null -ne $deployFn) -and ($leakedTokens.Count -eq 0) -and ($schemaJson.properties.cs2.properties.manageAutoexec.default -eq $false) -and ($autoProfile.cs2.manageAutoexec -eq $false) -and $noFakeUiDefaults -and $hasNewUiControls',
        'Write-Output ("STATIC_GUARD_OK=" + $staticOk)',
        '',
        '# Helper to stand up an isolated mock CS2 filesystem',
        '$newMockCs2 = {',
        '    param([string]$Tag, [bool]$CreateAutoexec)',
        '    $root = [System.IO.Path]::Combine($scratch, ("cs2-" + $Tag))',
        '    $cfg  = [System.IO.Path]::Combine($root, "game", "csgo", "cfg")',
        '    $ud   = [System.IO.Path]::Combine($root, "userdata", "99999", "730", "local", "cfg")',
        '    $null = [System.IO.Directory]::CreateDirectory($cfg)',
        '    $null = [System.IO.Directory]::CreateDirectory($ud)',
        '    $ae   = [System.IO.Path]::Combine($cfg, "autoexec.cfg")',
        '    $pr   = [System.IO.Path]::Combine($cfg, "hardslate_prefs.cfg")',
        '    $vc   = [System.IO.Path]::Combine($ud, "cs2_user_convars_0_slot0.vcfg")',
        '    $vk   = [System.IO.Path]::Combine($ud, "cs2_user_keys_0_slot0.vcfg")',
        '    $vd   = [System.IO.Path]::Combine($ud, "cs2_video.txt")',
        '    $vcfgText = "`"config`"`r`n{`r`n`t`"convars`"`r`n`t{`r`n`t`t`"sensitivity`"`t`t`"0.720000`"`r`n`t`t`"volume`"`t`t`"0.350000`"`r`n`t`t`"cl_crosshairsize`"`t`t`"1.500000`"`r`n`t`t`"cl_crosshairgap`"`t`t`"-3.000000`"`r`n`t`t`"cl_crosshairthickness`"`t`t`"1.000000`"`r`n`t`t`"cl_crosshaircolor`"`t`t`"4`"`r`n`t`t`"cl_crosshairdot`"`t`t`"true`"`r`n`t`t`"cl_crosshair_drawoutline`"`t`t`"false`"`r`n`t`t`"name`"`t`t`"PrivatePlayerHandle_RedactedId`"`r`n`t}`r`n}`r`n"',
        '    [System.IO.File]::WriteAllText($vc, $vcfgText, (New-Object System.Text.UTF8Encoding($false)))',
        '    [System.IO.File]::WriteAllText($vk, "`"config`"`r`n{`r`n`t`"bindings`"`r`n`t{`r`n`t`t`"MWHEELDOWN`"`t`t`"+jump`"`r`n`t}`r`n}`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '    [System.IO.File]::WriteAllText($vd, "`"video.cfg`"`r`n{`r`n`t`"setting.fullscreen`"`t`t`"1`"`r`n}`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '    if ($CreateAutoexec) {',
        '        $customAe = "// Player custom header`r`nbind `"mwheeldown`" `"+jump`"`r`nsensitivity `"0.72`"`r`nvolume `"0.35`"`r`n// Keep trailing custom alias`r`nalias `"+dj`" `"+jump; +duck`""',
        '        [System.IO.File]::WriteAllText($ae, $customAe, (New-Object System.Text.UTF8Encoding($false)))',
        '    }',
        '    return [PSCustomObject]@{ Root = $root; CfgDir = $cfg; UdDir = $ud; Autoexec = $ae; Prefs = $pr; Convars = $vc; Keys = $vk; Video = $vd }',
        '}',
        '',
        '$script:MockSteamObj = $null',
        'function Resolve-SteamAndCs2Discovery { return $script:MockSteamObj }',
        '',
        '# (2) Existing custom autoexec.cfg lines survive byte-for-byte after apply and are cleanly unpatched on restore',
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "home-existing-ae")',
        '$m1 = & $newMockCs2 "existing-ae" $true',
        '$script:MockSteamObj = [PSCustomObject]@{ SteamRoot = $m1.Root; Libraries = @($m1.Root); Cs2InstallDir = $m1.Root; Cs2CfgDir = $m1.CfgDir; AutoexecPath = $m1.Autoexec; PrefsPath = $m1.Prefs; ActiveAccountId = "99999"; Userdata730Cfg = $m1.UdDir; VideoTxtPath = $m1.Video; UserConvarsVcfgPath = $m1.Convars; UserKeysVcfgPath = $m1.Keys; LocalConfigVdf = "" }',
        '$origAeBytes  = [System.IO.File]::ReadAllBytes($m1.Autoexec)',
        '$origAeText   = [System.Text.Encoding]::UTF8.GetString($origAeBytes)',
        '$origAeSha    = Get-HardslateFileSha256 -Path $m1.Autoexec',
        '$origVcSha    = Get-HardslateFileSha256 -Path $m1.Convars',
        '$origVkSha    = Get-HardslateFileSha256 -Path $m1.Keys',
        '$origVdSha    = Get-HardslateFileSha256 -Path $m1.Video',
        'Deploy-HardslateTwoTierCs2Config -FpsMaxUi 360 -WhatIf $false',
        '$patchedText  = [System.IO.File]::ReadAllText($m1.Autoexec, [System.Text.Encoding]::UTF8)',
        '$userPrefixSurvived = $patchedText.StartsWith($origAeText + "`r`n// >>> HARDSLATE-ENGINE-BEGIN", [System.StringComparison]::Ordinal)',
        '$hasExactBlock = ($patchedText -match ''rate "786432"'') -and ($patchedText -match ''fps_max "0"'') -and ($patchedText -match ''fps_max_ui "360"'') -and ($patchedText -match ''engine_low_latency_sleep_after_client_tick "false"'') -and ($patchedText -match ''// <<< HARDSLATE-ENGINE-END'')',
        '$noBadLines = ($patchedText -notmatch "host_writeconfig|hardslate_prefs|snd_headphone_eq|snd_spatialize_lerp|snd_steamaudio_enable_perspective_correction|snd_mixahead")',
        '$noPrefsCreated = -not [System.IO.File]::Exists($m1.Prefs)',
        '$vcfgUntouched  = ((Get-HardslateFileSha256 -Path $m1.Convars) -eq $origVcSha) -and ((Get-HardslateFileSha256 -Path $m1.Keys) -eq $origVkSha) -and ((Get-HardslateFileSha256 -Path $m1.Video) -eq $origVdSha)',
        '# Simulate external modification to convars/video: default safe Golden restore leaves .vcfg/video untouched, while -IncludeSteamVcfgAndVideo restores byte-for-byte',
        '[System.IO.File]::WriteAllText($m1.Convars, "TAMPERED", (New-Object System.Text.UTF8Encoding($false)))',
        '[System.IO.File]::WriteAllText($m1.Video, "TAMPERED_VIDEO", (New-Object System.Text.UTF8Encoding($false)))',
        'Restore-HardslatePreApplyBackup -Target Golden -Cs2FilesOnly',
        '$restoredAeSha = Get-HardslateFileSha256 -Path $m1.Autoexec',
        '$defaultLeftSteamUntouched = ([System.IO.File]::ReadAllText($m1.Convars) -eq "TAMPERED") -and ([System.IO.File]::ReadAllText($m1.Video) -eq "TAMPERED_VIDEO")',
        'Restore-HardslatePreApplyBackup -Target Golden -Cs2FilesOnly -IncludeSteamVcfgAndVideo',
        '$restoredVcSha = Get-HardslateFileSha256 -Path $m1.Convars',
        '$restoredVdSha = Get-HardslateFileSha256 -Path $m1.Video',
        '$existingAeOk  = $userPrefixSurvived -and $hasExactBlock -and $noBadLines -and $noPrefsCreated -and $vcfgUntouched -and ($restoredAeSha -eq $origAeSha) -and $defaultLeftSteamUntouched -and ($restoredVcSha -eq $origVcSha) -and ($restoredVdSha -eq $origVdSha)',
        'Write-Output ("EXISTING_AE_OK=" + $existingAeOk)',
        '',
        '# (3) Fresh rig with no autoexec.cfg leaves cs2_user_convars_0_slot0.vcfg untouched, creates zero hardslate_prefs.cfg, reads live vcfg sens, and deletes newly created autoexec.cfg on restore',
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "home-fresh-rig")',
        '$m2 = & $newMockCs2 "fresh-rig" $false',
        '$script:MockSteamObj = [PSCustomObject]@{ SteamRoot = $m2.Root; Libraries = @($m2.Root); Cs2InstallDir = $m2.Root; Cs2CfgDir = $m2.CfgDir; AutoexecPath = $m2.Autoexec; PrefsPath = $m2.Prefs; ActiveAccountId = "99999"; Userdata730Cfg = $m2.UdDir; VideoTxtPath = $m2.Video; UserConvarsVcfgPath = $m2.Convars; UserKeysVcfgPath = $m2.Keys; LocalConfigVdf = "" }',
        '$freshVcSha = Get-HardslateFileSha256 -Path $m2.Convars',
        '$vcfgSnap   = Get-HardslateCs2PrefsSnapshot',
        '$vcfgReadOk = ($vcfgSnap.Sensitivity -eq "0.72") -and ($vcfgSnap.Size -eq "1.5") -and ($vcfgSnap.Gap -eq "-3") -and ($vcfgSnap.Thickness -eq "1") -and ($vcfgSnap.Color -eq "4") -and ($vcfgSnap.Dot -eq "1") -and ($vcfgSnap.Outline -eq "0")',
        '$parsedSafe = Parse-ExistingCs2Cvars -CandidateFiles @($m2.Convars)',
        '$noPiiInCvars = (-not $parsedSafe.Contains("name")) -and (($parsedSafe | ConvertTo-Json) -notmatch "PrivatePlayerHandle|RedactedId")',
        'Deploy-HardslateTwoTierCs2Config -FpsMaxUi 240 -WhatIf $false',
        '$freshAeCreated = [System.IO.File]::Exists($m2.Autoexec)',
        '$freshNoPrefs   = -not [System.IO.File]::Exists($m2.Prefs)',
        '$freshVcSame    = ((Get-HardslateFileSha256 -Path $m2.Convars) -eq $freshVcSha)',
        'Restore-HardslatePreApplyBackup -Target Golden -Cs2FilesOnly',
        '$freshAeDeleted = -not [System.IO.File]::Exists($m2.Autoexec)',
        '$freshVcStillOk = ((Get-HardslateFileSha256 -Path $m2.Convars) -eq $freshVcSha)',
        '$freshRigOk = $vcfgReadOk -and $noPiiInCvars -and $freshAeCreated -and $freshNoPrefs -and $freshVcSame -and $freshAeDeleted -and $freshVcStillOk',
        'Write-Output ("FRESH_RIG_OK=" + $freshRigOk)',
        '',
        '# (4) Immutable golden-original-snapshot.json is never overwritten on consecutive runs + Change Receipt accuracy + Prefs writer isolation',
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "home-golden-immut")',
        '$m3 = & $newMockCs2 "golden-immut" $true',
        '$script:MockSteamObj = [PSCustomObject]@{ SteamRoot = $m3.Root; Libraries = @($m3.Root); Cs2InstallDir = $m3.Root; Cs2CfgDir = $m3.CfgDir; AutoexecPath = $m3.Autoexec; PrefsPath = $m3.Prefs; ActiveAccountId = "99999"; Userdata730Cfg = $m3.UdDir; VideoTxtPath = $m3.Video; UserConvarsVcfgPath = $m3.Convars; UserKeysVcfgPath = $m3.Keys; LocalConfigVdf = "" }',
        'Deploy-HardslateTwoTierCs2Config -FpsMaxUi 240 -WhatIf $false',
        '$bp3 = Get-HardslateBackupPaths',
        '$goldenSha1 = Get-HardslateFileSha256 -Path $bp3.GoldenSnapshotPath',
        '$goldenUtc1 = ((Read-HardslateUtf8File -Path $bp3.GoldenSnapshotPath) | ConvertFrom-Json).capturedUtc',
        '$aeAfterRun1Sha = Get-HardslateFileSha256 -Path $m3.Autoexec',
        'Start-Sleep -Milliseconds 30',
        'Deploy-HardslateTwoTierCs2Config -FpsMaxUi 360 -WhatIf $false',
        '$goldenSha2 = Get-HardslateFileSha256 -Path $bp3.GoldenSnapshotPath',
        '$goldenUtc2 = ((Read-HardslateUtf8File -Path $bp3.GoldenSnapshotPath) | ConvertFrom-Json).capturedUtc',
        '$aeAfterRun2Sha = Get-HardslateFileSha256 -Path $m3.Autoexec',
        '# Prefs writer must reject blank values (zero fabricated fallbacks) and never touch autoexec.cfg when saving confirmed values',
        '$blankRejected = $false',
        'try { Update-HardslateCs2CrosshairAndSens -Sensitivity "" -Size "2" -Gap "-2" -Thickness "1" -Color "1" -Dot $false -Outline $false -Confirmed $true } catch { $blankRejected = $true }',
        'Update-HardslateCs2CrosshairAndSens -Sensitivity "0.85" -Size "2" -Gap "-2" -Thickness "0.5" -Color "4" -Dot $true -Outline $false -Confirmed $true',
        '$aeUntouchedByPrefs = ((Get-HardslateFileSha256 -Path $m3.Autoexec) -eq $aeAfterRun2Sha)',
        '$goldenSha3 = Get-HardslateFileSha256 -Path $bp3.GoldenSnapshotPath',
        '$histSnaps  = @(Get-ChildItem -LiteralPath $bp3.HistoryDir -Filter "snapshot-*.json" -File)',
        '$latestPtr  = (Read-HardslateUtf8File -Path $bp3.LatestPointerPath) | ConvertFrom-Json',
        '$receiptTxt = Read-HardslateUtf8File -Path $bp3.LastReceiptPath',
        '$histRcpts  = @(Get-ChildItem -LiteralPath $bp3.HistoryDir -Filter "receipt-*.txt" -File)',
        '$goldenImmutOk = ($goldenSha1 -eq $goldenSha2) -and ($goldenSha2 -eq $goldenSha3) -and ($goldenUtc1 -eq $goldenUtc2) -and ($histSnaps.Count -ge 3) -and ([System.IO.File]::Exists($latestPtr.latestSnapshotPath)) -and $blankRejected -and $aeUntouchedByPrefs',
        '$receiptOk = ($receiptTxt -match "HARDSLATE CHANGE RECEIPT") -and ($receiptTxt -match "Domain \| Target \| Before Value \| After Value \| Automatic Rollback Supported") -and ($receiptTxt -match "sensitivity") -and ($receiptTxt -match "0\.85") -and ($histRcpts.Count -ge 3)',
        'Restore-HardslatePreApplyBackup -Target Golden -Cs2FilesOnly',
        '$prefsRemovedOnGolden = -not [System.IO.File]::Exists($m3.Prefs)',
        'Write-Output ("GOLDEN_IMMUT_OK=" + ($goldenImmutOk -and $prefsRemovedOnGolden))',
        'Write-Output ("RECEIPT_OK=" + $receiptOk)',
        '',
        '# (5) Snapshot write failure causes immediate fail-closed abort with zero disk/state mutations',
        '$blockedHome = [System.IO.Path]::Combine($scratch, "home-blocked-bkp")',
        '$null = [System.IO.Directory]::CreateDirectory($blockedHome)',
        '# Create a regular file named backups so directory creation / snapshot writes fail closed',
        '[System.IO.File]::WriteAllText([System.IO.Path]::Combine($blockedHome, "backups"), "BLOCK_DIR", (New-Object System.Text.UTF8Encoding($false)))',
        '$env:HARDSLATE_LITE_HOME = $blockedHome',
        '$m4 = & $newMockCs2 "fail-closed" $true',
        '$script:MockSteamObj = [PSCustomObject]@{ SteamRoot = $m4.Root; Libraries = @($m4.Root); Cs2InstallDir = $m4.Root; Cs2CfgDir = $m4.CfgDir; AutoexecPath = $m4.Autoexec; PrefsPath = $m4.Prefs; ActiveAccountId = "99999"; Userdata730Cfg = $m4.UdDir; VideoTxtPath = $m4.Video; UserConvarsVcfgPath = $m4.Convars; UserKeysVcfgPath = $m4.Keys; LocalConfigVdf = "" }',
        '$fcAeSha = Get-HardslateFileSha256 -Path $m4.Autoexec',
        '$fcVcSha = Get-HardslateFileSha256 -Path $m4.Convars',
        '$abortDeploy = $false; $abortPrefs = $false; $abortMatch = $false',
        'try { Deploy-HardslateTwoTierCs2Config -FpsMaxUi 360 -WhatIf $false } catch { if ($_.Exception.Message -match "FAIL-CLOSED SNAPSHOT GATE ABORT") { $abortDeploy = $true } }',
        'try { Update-HardslateCs2CrosshairAndSens -Sensitivity "0.9" -Size "2" -Gap "-2" -Thickness "0.5" -Color "1" -Dot $false -Outline $false -Confirmed $true } catch { if ($_.Exception.Message -match "FAIL-CLOSED SNAPSHOT GATE ABORT") { $abortPrefs = $true } }',
        'try { Enter-HardslateMatchMode -Profile (Build-AutoBaselineProfileFromLiveHost) -WhatIf $false } catch { if ($_.Exception.Message -match "FAIL-CLOSED SNAPSHOT GATE ABORT") { $abortMatch = $true } }',
        '$zeroDiskMutations = ((Get-HardslateFileSha256 -Path $m4.Autoexec) -eq $fcAeSha) -and ((Get-HardslateFileSha256 -Path $m4.Convars) -eq $fcVcSha) -and (-not [System.IO.File]::Exists($m4.Prefs))',
        'Write-Output ("FAIL_CLOSED_OK=" + ($abortDeploy -and $abortPrefs -and $abortMatch -and $zeroDiskMutations))'
    )
    [System.IO.File]::WriteAllLines($cs2SafetyScript, $cs2SafetyLines, (New-Object System.Text.UTF8Encoding($false)))
    $cs2SafetyOut = (& $psExe -STA -NoProfile -ExecutionPolicy Bypass -File $cs2SafetyScript 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $cs2SafetyOut -match 'STATIC_GUARD_OK=True') "Static guard: zero forbidden taste/audio/host_writeconfig emissions, opt-in autoexec=false, and zero fabricated UI defaults"
    Assert-Check ($LASTEXITCODE -eq 0 -and $cs2SafetyOut -match 'EXISTING_AE_OK=True') "Existing custom autoexec.cfg unpatches cleanly; default Golden rollback leaves Steam .vcfg/video untouched and -IncludeSteamVcfgAndVideo restores byte-for-byte"
    Assert-Check ($LASTEXITCODE -eq 0 -and $cs2SafetyOut -match 'FRESH_RIG_OK=True') "Fresh rig reads live .vcfg cvars (zero PII), leaves .vcfg untouched, creates zero hardslate_prefs.cfg, and deletes new autoexec.cfg on restore"
    Assert-Check ($LASTEXITCODE -eq 0 -and $cs2SafetyOut -match 'GOLDEN_IMMUT_OK=True') "Immutable golden-original-snapshot.json never overwritten across consecutive runs; Prefs writer rejects blanks and isolates autoexec.cfg"
    Assert-Check ($LASTEXITCODE -eq 0 -and $cs2SafetyOut -match 'RECEIPT_OK=True') "Human-readable last-changes-receipt.txt logs exact Before -> After mutations with timestamped history copy"
    Assert-Check ($LASTEXITCODE -eq 0 -and $cs2SafetyOut -match 'FAIL_CLOSED_OK=True') "Snapshot write failure triggers immediate fail-closed abort across CS2/Prefs/MatchMode with zero disk mutations"

    # 12. Verify isolated temp HARDSLATE_LITE_HOME dry-run (-ApplyBaseline -WhatIfSwitch) exits 0 across ALL example & local profiles
    $allProfileFiles = @()
    $exDir = [System.IO.Path]::Combine($repoRoot, "profiles", "examples")
    $locDir = [System.IO.Path]::Combine($repoRoot, "profiles", "local")
    if ([System.IO.Directory]::Exists($exDir))  { $allProfileFiles += @(Get-ChildItem -LiteralPath $exDir -Filter "*.json" -File) }
    if ([System.IO.Directory]::Exists($locDir)) { $allProfileFiles += @(Get-ChildItem -LiteralPath $locDir -Filter "*.json" -File) }
    $allProfDryOk = ($allProfileFiles.Count -ge 2)
    $isoProfHome = [System.IO.Path]::Combine($ScratchOutputDir, "isolated-profiles-home")
    $savedHomeForProf = $env:HARDSLATE_LITE_HOME
    try {
        $env:HARDSLATE_LITE_HOME = $isoProfHome
        foreach ($pf in $allProfileFiles) {
            $pfOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ApplyBaseline -WhatIfSwitch -ProfilePath $pf.FullName 2>&1) -join "`n"
            if ($LASTEXITCODE -ne 0 -or $pfOut -notmatch 'Baseline dry-run complete') {
                $allProfDryOk = $false
                throw ("Profile dry-run failed for {0} (exit={1}): {2}" -f $pf.Name, $LASTEXITCODE, $pfOut)
            }
        }
    } finally {
        $env:HARDSLATE_LITE_HOME = $savedHomeForProf
    }
    Assert-Check $allProfDryOk ("Isolated temp HARDSLATE_LITE_HOME dry-run (-ApplyBaseline -WhatIfSwitch) exited 0 across all {0} example & local profiles" -f $allProfileFiles.Count)

    # 13. v1.5.0 Regression Suite (Real iex self-caching, CS2 rollback scoping, PCIe DeviceClass guard, CoreAudio/MatchMode retention,
    #     Local compiled profile, -SkipDomains, Snapshot History, Rollback Diff, machine_convars, custom DPI 1200, UI XAML & Z-order)

    # 13a. Real `Get-Content -Raw hardslate.ps1 | Invoke-Expression` self-caching & cached script execution
    $iexCacheHome = [System.IO.Path]::Combine($ScratchOutputDir, "iex-cache-home")
    $cachedScript = [System.IO.Path]::Combine($iexCacheHome, "hardslate.ps1")
    $iexDriverPs1 = [System.IO.Path]::Combine($ScratchOutputDir, "run-real-iex.ps1")
    $iexDriverLines = @(
        'Set-StrictMode -Version Latest',
        '$ErrorActionPreference = "Stop"',
        ('$env:HARDSLATE_LITE_HOME = ''' + $iexCacheHome + ''''),
        '$PSDefaultParameterValues["Invoke-HardslateLiteMain:AuditOnly"] = $true',
        ('Get-Content -Raw -LiteralPath ''' + $runPs1 + ''' | Invoke-Expression')
    )
    [System.IO.File]::WriteAllLines($iexDriverPs1, $iexDriverLines, (New-Object System.Text.UTF8Encoding($false)))
    $realIexOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $iexDriverPs1 2>&1) -join "`n"
    $cachedExists = [System.IO.File]::Exists($cachedScript)
    $cachedSizeOk = $false
    $cachedBodyOk = $false
    $cachedAstOk  = $false
    if ($cachedExists) {
        $cachedInfo = New-Object System.IO.FileInfo($cachedScript)
        $cachedRaw  = [System.IO.File]::ReadAllText($cachedScript, [System.Text.Encoding]::UTF8)
        $cachedSizeOk = ($cachedInfo.Length -gt 512000)
        $cachedBodyOk = ($cachedRaw.IndexOf("function Invoke-HardslateLiteMain", [System.StringComparison]::Ordinal) -ge 0) -and
                        (-not $cachedRaw.TrimStart().StartsWith("Get-Content", [System.StringComparison]::OrdinalIgnoreCase)) -and
                        (-not $cachedRaw.TrimStart().StartsWith("irm ", [System.StringComparison]::OrdinalIgnoreCase))
        $cTok = $null; $cErr = $null
        $null = [System.Management.Automation.Language.Parser]::ParseInput($cachedRaw, [ref]$cTok, [ref]$cErr)
        $cachedAstOk = ($null -eq $cErr -or $cErr.Count -eq 0)
    }
    $cachedRunOut = ""
    $cachedRunRc  = -1
    if ($cachedExists) {
        $savedHomeForIex = $env:HARDSLATE_LITE_HOME
        try {
            $env:HARDSLATE_LITE_HOME = $iexCacheHome
            $cachedRunOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $cachedScript -AuditOnly 2>&1) -join "`n"
            $cachedRunRc  = $LASTEXITCODE
        } finally {
            $env:HARDSLATE_LITE_HOME = $savedHomeForIex
        }
    }
    Assert-Check ($LASTEXITCODE -eq 0 -and $realIexOut -match 'SUMMARY:' -and $cachedExists -and $cachedSizeOk -and $cachedBodyOk -and $cachedAstOk -and $cachedRunRc -eq 0 -and $cachedRunOut -match 'SUMMARY:') ("Real Get-Content -Raw hardslate.ps1 | Invoke-Expression cached full runner ({0:N1} KiB, 0 AST errors) and cached -AuditOnly exited 0" -f $(if ($cachedExists) { (New-Object System.IO.FileInfo($cachedScript)).Length / 1024.0 } else { 0.0 }))

    # 13b-13f. Consolidated zero-host-mutation v1.5.0 unit & integration checks
    $v150Script = [System.IO.Path]::Combine($ScratchOutputDir, "verify-v150-regressions.ps1")
    $v150Lines = @(
        'Set-StrictMode -Version Latest',
        '$ErrorActionPreference = "Stop"',
        ('$repoRoot = ''' + $repoRoot + ''''),
        ('$scratch  = ''' + $ScratchOutputDir + ''''),
        '. ([System.IO.Path]::Combine($repoRoot, "src", "01-NativeInterop.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "02-IntakeEngine.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "03-AuditAndEnforce.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "04-MatchMode.ps1"))',
        '. ([System.IO.Path]::Combine($repoRoot, "src", "05-MatchDeckUi.ps1"))',
        'Initialize-HardslateLiteNative',
        '',
        '$script:MockSteamV150 = $null',
        '$origSteamDisc = ${function:Resolve-SteamAndCs2Discovery}',
        'function Resolve-SteamAndCs2Discovery { if ($null -ne $script:MockSteamV150) { return $script:MockSteamV150 }; return (& $origSteamDisc) }',
        '',
        '# (A) CS2 rollback scoping: preserve non-HARDSLATE user autoexec, strip only HARDSLATE-ENGINE markers when user lines exist, leave .vcfg/video untouched unless -IncludeSteamVcfgAndVideo',
        '$makeCs2Rig = {',
        '    param([string]$Tag, [bool]$HasInitialAutoexec)',
        '    $root = [System.IO.Path]::Combine($scratch, ("v150-cs2-" + $Tag))',
        '    $cfg  = [System.IO.Path]::Combine($root, "game", "csgo", "cfg")',
        '    $ud   = [System.IO.Path]::Combine($root, "userdata", "77777", "730", "local", "cfg")',
        '    $null = [System.IO.Directory]::CreateDirectory($cfg)',
        '    $null = [System.IO.Directory]::CreateDirectory($ud)',
        '    $ae = [System.IO.Path]::Combine($cfg, "autoexec.cfg")',
        '    $pr = [System.IO.Path]::Combine($cfg, "hardslate_prefs.cfg")',
        '    $mc = [System.IO.Path]::Combine($ud, "cs2_machine_convars.vcfg")',
        '    $vc = [System.IO.Path]::Combine($ud, "cs2_user_convars_0_slot0.vcfg")',
        '    $vk = [System.IO.Path]::Combine($ud, "cs2_user_keys_0_slot0.vcfg")',
        '    $vd = [System.IO.Path]::Combine($ud, "cs2_video.txt")',
        '    [System.IO.File]::WriteAllText($mc, "`"config`"`r`n{`r`n`t`"convars`"`r`n`t{`r`n`t`t`"rate`"`t`t`"786432`"`r`n`t`t`"fps_max`"`t`t`"0.000000`"`r`n`t`t`"sensitivity`"`t`t`"0.880000`"`r`n`t}`r`n}`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '    [System.IO.File]::WriteAllText($vc, "`"config`"`r`n{`r`n`t`"convars`"`r`n`t{`r`n`t`t`"cl_crosshairsize`"`t`t`"2.000000`"`r`n`t`t`"cl_crosshairgap`"`t`t`"-2.000000`"`r`n`t`t`"cl_crosshairthickness`"`t`t`"0.500000`"`r`n`t`t`"cl_crosshaircolor`"`t`t`"1`"`r`n`t}`r`n}`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '    [System.IO.File]::WriteAllText($vk, "`"config`"`r`n{`r`n`t`"bindings`"`r`n`t{`r`n`t`t`"SPACE`"`t`t`"+jump`"`r`n`t}`r`n}`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '    [System.IO.File]::WriteAllText($vd, "`"video.cfg`"`r`n{`r`n`t`"setting.fullscreen`"`t`t`"1`"`r`n}`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '    if ($HasInitialAutoexec) {',
        '        [System.IO.File]::WriteAllText($ae, "// Initial user autoexec`r`nbind `"q`" `"lastinv`"", (New-Object System.Text.UTF8Encoding($false)))',
        '    }',
        '    return [PSCustomObject]@{ SteamRoot = $root; Libraries = @($root); Cs2InstallDir = $root; Cs2CfgDir = $cfg; AutoexecPath = $ae; PrefsPath = $pr; ActiveAccountId = "77777"; Userdata730Cfg = $ud; VideoTxtPath = $vd; MachineConvarsVcfgPath = $mc; UserConvarsVcfgPath = $vc; UserKeysVcfgPath = $vk; LocalConfigVdf = "" }',
        '}',
        '',
        '# Case A1: Snapshot when autoexec absent -> user writes own autoexec without markers -> default Golden rollback leaves user autoexec untouched',
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "v150-home-a1")',
        '$rigA1 = & $makeCs2Rig "a1" $false',
        '$script:MockSteamV150 = $rigA1',
        '$null = Save-HardslatePreApplyBackup -Profile (Build-AutoBaselineProfileFromLiveHost)',
        '$userOwnText = "// Hand-written user autoexec`r`nbind `"mouse4`" `"+voicerecord`"`r`n"',
        '[System.IO.File]::WriteAllText($rigA1.AutoexecPath, $userOwnText, (New-Object System.Text.UTF8Encoding($false)))',
        'Restore-HardslatePreApplyBackup -Target Golden -Cs2FilesOnly',
        '$a1Ok = [System.IO.File]::Exists($rigA1.AutoexecPath) -and ([System.IO.File]::ReadAllText($rigA1.AutoexecPath) -eq $userOwnText)',
        '',
        '# Case A2: Snapshot when autoexec absent -> Deploy creates HARDSLATE block -> user appends custom line -> default Golden rollback strips only markers & keeps user line',
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "v150-home-a2")',
        '$rigA2 = & $makeCs2Rig "a2" $false',
        '$script:MockSteamV150 = $rigA2',
        'Deploy-HardslateTwoTierCs2Config -FpsMaxUi 240 -WhatIf $false',
        '$userExtraLine = "bind `"f`" `"+lookatweapon`""',
        '[System.IO.File]::AppendAllText($rigA2.AutoexecPath, ("`r`n" + $userExtraLine + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))',
        'Restore-HardslatePreApplyBackup -Target Golden -Cs2FilesOnly',
        '$a2After = if ([System.IO.File]::Exists($rigA2.AutoexecPath)) { [System.IO.File]::ReadAllText($rigA2.AutoexecPath) } else { "" }',
        '$a2Ok = ($a2After -match [regex]::Escape($userExtraLine)) -and ($a2After -notmatch "HARDSLATE-ENGINE-BEGIN") -and ($a2After -notmatch "HARDSLATE-ENGINE-END")',
        '',
        '# Case A3: Existing autoexec -> Deploy appends block -> user edits autoexec AND Steam modifies .vcfg/.txt -> default rollback preserves user edit & leaves .vcfg/video untouched; -IncludeSteamVcfgAndVideo restores verbatim',
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "v150-home-a3")',
        '$rigA3 = & $makeCs2Rig "a3" $true',
        '$script:MockSteamV150 = $rigA3',
        '$origVcA3 = Get-HardslateFileSha256 -Path $rigA3.UserConvarsVcfgPath',
        '$origVdA3 = Get-HardslateFileSha256 -Path $rigA3.VideoTxtPath',
        'Deploy-HardslateTwoTierCs2Config -FpsMaxUi 360 -WhatIf $false',
        '$postSnapUserLine = "bind `"c`" `"slot8`""',
        '[System.IO.File]::AppendAllText($rigA3.AutoexecPath, ("`r`n" + $postSnapUserLine + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))',
        '[System.IO.File]::WriteAllText($rigA3.UserConvarsVcfgPath, "USER_MODIFIED_VCFG", (New-Object System.Text.UTF8Encoding($false)))',
        '[System.IO.File]::WriteAllText($rigA3.VideoTxtPath, "USER_MODIFIED_VIDEO", (New-Object System.Text.UTF8Encoding($false)))',
        '$diffSafe = Get-HardslateRollbackPendingDiff -Target Golden',
        '$diffInc  = Get-HardslateRollbackPendingDiff -Target Golden -IncludeSteamVcfgAndVideo',
        '$diffSafeHasAe  = @($diffSafe.Items | Where-Object { $_.Domain -eq "CS2" -and $_.Target -eq $rigA3.AutoexecPath }).Count -eq 1',
        '$diffSafeNoVcfg = @($diffSafe.Items | Where-Object { $_.Target -eq $rigA3.UserConvarsVcfgPath -or $_.Target -eq $rigA3.VideoTxtPath }).Count -eq 0',
        '$diffIncHasVcfg = @($diffInc.Items | Where-Object { $_.Target -eq $rigA3.UserConvarsVcfgPath }).Count -eq 1 -and @($diffInc.Items | Where-Object { $_.Target -eq $rigA3.VideoTxtPath }).Count -eq 1',
        'Restore-HardslatePreApplyBackup -Target Golden -Cs2FilesOnly',
        '$a3AfterSafe = [System.IO.File]::ReadAllText($rigA3.AutoexecPath)',
        '$a3SafeOk = ($a3AfterSafe -match "lastinv") -and ($a3AfterSafe -match [regex]::Escape($postSnapUserLine)) -and ($a3AfterSafe -notmatch "HARDSLATE-ENGINE-BEGIN") -and ([System.IO.File]::ReadAllText($rigA3.UserConvarsVcfgPath) -eq "USER_MODIFIED_VCFG") -and ([System.IO.File]::ReadAllText($rigA3.VideoTxtPath) -eq "USER_MODIFIED_VIDEO")',
        'Restore-HardslatePreApplyBackup -Target Golden -Cs2FilesOnly -IncludeSteamVcfgAndVideo',
        '$a3IncOk = ((Get-HardslateFileSha256 -Path $rigA3.UserConvarsVcfgPath) -eq $origVcA3) -and ((Get-HardslateFileSha256 -Path $rigA3.VideoTxtPath) -eq $origVdA3)',
        'Write-Output ("CS2_SCOPE_OK=" + ($a1Ok -and $a2Ok -and $a3SafeOk -and $a3IncOk))',
        'Write-Output ("RBK_DIFF_OK=" + ($diffSafeHasAe -and $diffSafeNoVcfg -and $diffIncHasVcfg))',
        '',
        '# (B) cs2_machine_convars.vcfg parsing + semicolon .cfg lines + Get-HardslateCs2PrefsSnapshot + zero cl_crosshair_length',
        '$semiCfg = [System.IO.Path]::Combine($rigA1.Cs2CfgDir, "semi-test.cfg")',
        '[System.IO.File]::WriteAllText($semiCfg, "fps_max `"0`"; rate `"786432`" // inline comment`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '$semiParsed = Parse-ExistingCs2Cvars -CandidateFiles @($semiCfg)',
        '$script:MockSteamV150 = $rigA1',
        '$machSnap = Get-HardslateCs2PrefsSnapshot',
        '$prefsDiff = Get-HardslateCs2PrefsPendingDiff -Sensitivity "0.88" -Size "2" -Gap "-2" -Thickness "0.5" -Color "1" -Dot $false -Outline $false',
        '$noCrosshairLen = ($prefsDiff.NewContent -notmatch "cl_crosshair_length") -and ($prefsDiff.NewContent -match "cl_crosshairsize")',
        '$machOk = ($semiParsed["fps_max"] -eq "0") -and ($semiParsed["rate"] -eq "786432") -and',
        '          ($machSnap.Sensitivity -eq "0.88") -and ($machSnap.LiveSensitivity -eq "0.88") -and',
        '          ($machSnap.SourceLabel -match "cs2_machine_convars\.vcfg") -and',
        '          ($machSnap.AutoexecLoadsPrefs -is [bool]) -and ($machSnap.HasPrefsFile -is [bool]) -and $noCrosshairLen',
        'Write-Output ("MACH_CONVARS_OK=" + $machOk)',
        '$script:MockSteamV150 = $null',
        '',
        '# (C) PCIe DeviceClass guard (synthetic + live Audit & Enforce -WhatIf)',
        '$synPci = @(',
        '    [pscustomobject]@{ InstanceId = "PCI\VEN_10DE&DEV_22BA&SUBSYS_0000\4&1&0&01"; FriendlyName = "NVIDIA High Definition Audio"; DeviceClass = "MEDIA" },',
        '    [pscustomobject]@{ InstanceId = "PCI\VEN_10DE&DEV_2684&SUBSYS_0000\4&1&0&00"; FriendlyName = "NVIDIA GeForce RTX 4090"; DeviceClass = "Display" },',
        '    [pscustomobject]@{ InstanceId = "PCI\VEN_1022&DEV_7901&SUBSYS_0000\4&2&0&00"; FriendlyName = "AMD SATA Controller"; DeviceClass = "HDC" },',
        '    [pscustomobject]@{ InstanceId = "PCI\VEN_1022&DEV_7904&SUBSYS_0000\4&2&0&01"; FriendlyName = "AMD NVMe Controller"; DeviceClass = "SCSIAdapter" },',
        '    [pscustomobject]@{ InstanceId = "PCI\VEN_1022&DEV_15B6&SUBSYS_0000\4&3&0&00"; FriendlyName = "AMD USB 3.10 eXtensible Host Controller 1"; DeviceClass = "USB" },',
        '    [pscustomobject]@{ InstanceId = "PCI\VEN_1022&DEV_15B7&SUBSYS_0000\4&3&0&01"; FriendlyName = "AMD USB 3.10 eXtensible Host Controller 2"; DeviceClass = "USB" }',
        ')',
        '$synUsb = @(',
        '    [pscustomobject]@{ InstanceId = "USB\VID_046D&PID_C547\NODE_01"; IsWirelessReceiver = $true; IsMouse = $true; IsHub = $false; RootControllerId = "PCI\VEN_1022&DEV_15B7&SUBSYS_0000\4&3&0&01" }',
        ')',
        '$pickGpu    = Resolve-HardslatePrimaryGpuPciNode -PciNodes $synPci -GpuMatch "VEN_10DE"',
        '$pickGpuBad = Resolve-HardslatePrimaryGpuPciNode -PciNodes $synPci -GpuMatch "VEN_1022"',
        '$pickXhci   = Resolve-HardslatePrimaryXhciPciNode -PciNodes $synPci -XhciMatch "VEN_1022" -UsbTree $synUsb',
        '$pickXBad   = Resolve-HardslatePrimaryXhciPciNode -PciNodes $synPci -XhciMatch "VEN_10DE" -UsbTree $synUsb',
        '$synGuardOk = ($null -ne $pickGpu -and $pickGpu.DeviceClass -eq "Display" -and $pickGpu.InstanceId -match "DEV_2684") -and',
        '              ($null -eq $pickGpuBad) -and',
        '              ($null -ne $pickXhci -and $pickXhci.DeviceClass -eq "USB" -and $pickXhci.InstanceId -match "DEV_15B7") -and',
        '              ($null -eq $pickXBad)',
        '$livePciAll = @([HardslateLiteNative.UsbPciInterop]::ScanPresentPciDevices())',
        '$liveDisp = $livePciAll | Where-Object { $_.DeviceClass -eq "Display" } | Select-Object -First 1',
        '$liveUsb  = $livePciAll | Where-Object { $_.DeviceClass -eq "USB" } | Select-Object -First 1',
        '$broadProf = Build-AutoBaselineProfileFromLiveHost',
        '$broadProf.pciIrq.enableGpuAndXhciPinning = $true',
        'if ($null -ne $liveDisp -and $liveDisp.InstanceId -match "(VEN_[0-9A-F]{4})") { $broadProf.pciIrq.gpuPciMatch = $Matches[1] }',
        'if ($null -ne $liveUsb -and $liveUsb.InstanceId -match "(VEN_[0-9A-F]{4})") { $broadProf.pciIrq.xhciPciMatch = $Matches[1] }',
        '$liveAudBroad = Invoke-HardslateLiteAudit -Profile $broadProf',
        '$liveEnfBroad = Invoke-HardslateLiteEnforce -Profile $broadProf -WhatIf $true -SilentWhatIf -PassThru',
        '$badClassIds  = @($livePciAll | Where-Object { $_.DeviceClass -in @("MEDIA", "HDC", "SCSIAdapter") } | ForEach-Object { [string]$_.InstanceId })',
        '$leakedBadClass = $false',
        'foreach ($ch in @($liveEnfBroad.Changes | Where-Object { $_.Domain -eq "PCIE IRQ" -and $_.Target -match "Affinity Policy" })) {',
        '    foreach ($bid in $badClassIds) {',
        '        if (-not [string]::IsNullOrWhiteSpace($bid) -and ([string]$ch.Target).IndexOf($bid, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {',
        '            $leakedBadClass = $true',
        '        }',
        '    }',
        '}',
        '$pinnedPolCount = @($liveEnfBroad.Changes | Where-Object { $_.Domain -eq "PCIE IRQ" -and $_.Target -match "Affinity Policy.*\[DevicePolicy\]" -and $_.After -eq "4" }).Count',
        '$audIrqBadName  = @($liveAudBroad.Checks | Where-Object { $_.Domain -eq "PCIE IRQ" -and $_.Detail -match "High Definition Audio|SATA|NVMe" }).Count',
        '$pcieGuardOk = $synGuardOk -and (-not $leakedBadClass) -and ($pinnedPolCount -le 2) -and ($audIrqBadName -eq 0)',
        'Write-Output ("PCIE_GUARD_OK=" + $pcieGuardOk)',
        '',
        '# (D) CoreAudio -1 DisableSysFx + 5-arg overload + DisplayInterop -87 guard + Match Mode partial-failure retention & rollback coordination',
        '$caType = [HardslateLiteNative.CoreAudioInterop]',
        '$m5 = $caType.GetMethod("RestoreEndpointFormatAndSysFx", [type[]]@([string], [int], [int], [int], [int]))',
        '$m4 = $caType.GetMethod("RestoreEndpointFormatAndSysFx", [type[]]@([string], [int], [int], [int]))',
        '$src01Txt = [System.IO.File]::ReadAllText([System.IO.Path]::Combine($repoRoot, "src", "01-NativeInterop.ps1"), [System.Text.Encoding]::ASCII)',
        '$hasNeg1Reset = ($src01Txt -match "restoreDisableSysFx == -1") -and ($src01Txt -match "vt = 0") -and ($src01Txt -match "vt = 19,\s*uintVal = 0")',
        '$dispInvalidRc1 = [HardslateLiteNative.DisplayInterop]::RestoreLayout(1, 1, "NOT_BASE64!!!", "")',
        '$dispInvalidRc2 = [HardslateLiteNative.DisplayInterop]::RestoreLayout(10, 0, [Convert]::ToBase64String((New-Object byte[] 72)), "")',
        '$propsOk = ($null -ne [HardslateLiteNative.PciDeviceTopologyNode].GetProperty("MaxBarMiB")) -and',
        '           ($null -ne [HardslateLiteNative.DisplayNodeSnapshot].GetProperty("MaxSupportedHzAtCurrentRes")) -and',
        '           ($null -ne [HardslateLiteNative.DisplayNodeSnapshot].GetProperty("HdrSupported")) -and',
        '           ($null -ne [HardslateLiteNative.DisplayNodeSnapshot].GetProperty("HdrEnabled")) -and',
        '           ($null -ne [HardslateLiteNative.DisplayNodeSnapshot].GetProperty("DpiScalePercent")) -and',
        '           ($null -ne [HardslateLiteNative.PollBenchReport].GetProperty("P99IntervalUs")) -and',
        '           ($null -ne [HardslateLiteNative.PollBenchReport].GetProperty("P999IntervalUs")) -and',
        '           ($null -ne [HardslateLiteNative.PollBenchReport].GetProperty("PeakStallUs")) -and',
        '           ($null -ne [HardslateLiteNative.PollBenchReport].GetProperty("DeviceCount")) -and',
        '           ($null -ne [HardslateLiteNative.DisplayInterop].GetProperty("LastRefreshEnforceRc"))',
        '$interopOk = ($null -ne $m5) -and ($null -ne $m4) -and $hasNeg1Reset -and ($dispInvalidRc1 -eq -87) -and ($dispInvalidRc2 -eq -87) -and $propsOk',
        'Write-Output ("INTEROP_V150_OK=" + $interopOk)',
        '',
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "v150-home-match-ret")',
        '$curLiveScheme = ([string][HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()).Trim().ToLowerInvariant()',
        '$msPath = Get-HardslateMatchStatePath',
        '$seedMatch = [ordered]@{',
        '    matchModeActive       = $true',
        '    armedUtc              = "2026-01-01T00:00:00Z"',
        '    previousPowerGuid     = $curLiveScheme',
        '    didDisplaySwap        = $true',
        '    displayPathCount      = 2',
        '    displayModeCount      = 2',
        '    displayPathsBase64    = "QUFB"',
        '    displayModesBase64    = "QkJC"',
        '    didRefreshChange      = $false',
        '    previousDisplayGdi    = ""',
        '    previousRefreshHz     = 0',
        '    previousRenderId      = ""',
        '    previousRenderCommId  = ""',
        '    previousCaptureId     = ""',
        '    previousCaptureMultId = ""',
        '    previousAudioFormats  = @()',
        '    fencedVoipNames       = @()',
        '}',
        'Write-HardslateUtf8FileAtomic -Path $msPath -Content ($seedMatch | ConvertTo-Json -Depth 6) -DisallowOverwrite $false',
        '$exitFailRet = Exit-HardslateMatchMode -WhatIf $false',
        '$afterFailSt = Get-HardslateMatchState',
        '$matchRetainOk = ($exitFailRet -eq $false) -and ([bool]$afterFailSt.matchModeActive) -and ($afterFailSt.displayPathsBase64 -eq "QUFB") -and ($afterFailSt.displayModesBase64 -eq "QkJC") -and ($afterFailSt.lastExitError -eq "RestoreLayout rc=-87")',
        '# Verify Restore-HardslatePreApplyBackup coordinates Exit-HardslateMatchMode when matchModeActive is true (using empty zero-mutation snapshot)',
        '$bpCoord = Get-HardslateBackupPaths',
        '$emptySnap = [ordered]@{',
        '    schemaVersion            = "1.5.0"',
        '    capturedUtc              = "2026-01-01T00:00:00Z"',
        '    snapshotKind             = "GoldenOriginal"',
        '    reason                   = "CoordTest"',
        '    activeScheme             = $curLiveScheme',
        '    matchPlanExistedBefore   = $true',
        '    matchPowerPlanGuid       = $script:DefaultMatchPowerGuid',
        '    registry                 = [ordered]@{}',
        '    pcieInterrupts           = @()',
        '    nicAdapters              = @()',
        '    coreAudioEndpoints       = @()',
        '    coreAudioDefaults        = $null',
        '    balancedPower            = $null',
        '    matchPlanSettings        = $null',
        '    defenderExclusionsBefore = @()',
        '    defenderExclusionsAdded  = @()',
        '    cs2Files                 = @()',
        '}',
        'Write-HardslateUtf8FileAtomic -Path $bpCoord.GoldenSnapshotPath -Content ($emptySnap | ConvertTo-Json -Depth 6) -DisallowOverwrite $false',
        '$coordDiff = Get-HardslateRollbackPendingDiff -Target Golden',
        '$diffHasMatchExit = @($coordDiff.Items | Where-Object { $_.Domain -eq "MATCH MODE" }).Count -eq 1',
        '$script:ExitMatchHookCalled = $false',
        '$origAdminFn = ${function:Test-HardslateLiteAdmin}',
        '$origExitFn  = ${function:Exit-HardslateMatchMode}',
        'function Test-HardslateLiteAdmin { return $true }',
        'function Exit-HardslateMatchMode { param([bool]$WhatIf = $false, [scriptblock]$LogSink = $null) $script:ExitMatchHookCalled = $true; return $true }',
        'try { Restore-HardslatePreApplyBackup -Target Golden } finally { ${function:Test-HardslateLiteAdmin} = $origAdminFn; ${function:Exit-HardslateMatchMode} = $origExitFn }',
        '$matchCoordOk = $matchRetainOk -and $diffHasMatchExit -and $script:ExitMatchHookCalled',
        'Write-Output ("MATCH_RETAIN_COORD_OK=" + $matchCoordOk)',
        '',
        '# (E) Local compiled profile (custom DPI 1200), granular -SkipDomains + -SilentWhatIf, Snapshot History & schema DPI range',
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "v150-home-local-comp")',
        '$compiled = New-HardslateLocalCompiledProfile -RigTag "ci-v150" -SelectedMouseDpi 1200 -SelectedPollingTargetHz 2000',
        '$compFileExists = [System.IO.File]::Exists($compiled.ProfilePath)',
        '$compJson = (Read-HardslateUtf8File -Path $compiled.ProfilePath) | ConvertFrom-Json',
        '$activeAfterComp = Get-ActiveOrAutoHardslateProfile',
        '$schemaV150 = ([System.IO.File]::ReadAllText([System.IO.Path]::Combine($repoRoot, "profiles", "profile.schema.json"), [System.Text.Encoding]::ASCII)) | ConvertFrom-Json',
        '$dpiSchemaOk = ([int]$schemaV150.properties.usb.properties.mouseDpi.minimum -eq 200) -and ([int]$schemaV150.properties.usb.properties.mouseDpi.maximum -eq 32000)',
        '$kin1200 = Test-HardslateMouseKinematics -MeasuredHz 1995 -SelectedDpi 1200 -JitterStdDevUs 15 -DisplayHz 360 -PhysicalCores 8 -Cs2Sensitivity 0.75',
        '$localCompOk = $compFileExists -and ($compJson.schemaVersion -eq "1.0.0") -and ([int]$compJson.usb.mouseDpi -eq 1200) -and ([int]$compJson.usb.mousePollingTargetHz -eq 2000) -and ($null -ne $compiled.PhysicalChecklist) -and (@($compiled.PhysicalChecklist) -notcontains "Hardware topology clean - zero mandatory physical USB port moves or BIOS corrections detected.") -and (-not [bool]$compJson.display.detachSecondariesInMatch) -and ($activeAfterComp.profileId -eq "local-compiled-ci-v150") -and (-not [bool]$activeAfterComp.isAutoScan) -and $dpiSchemaOk -and ($kin1200.Edpi -eq 900) -and ($kin1200.Status -eq "PASS")',
        'Write-Output ("LOCAL_COMP_DPI_OK=" + $localCompOk)',
        '',
        '$silentLogCount = 0',
        '$countSink = { param($ts, $lvl, $msg) $script:silentLogCount++ }',
        '$resAll  = Invoke-HardslateLiteEnforce -Profile $compiled.Profile -WhatIf $true -SilentWhatIf -PassThru -LogSink $countSink',
        '$allDoms = @("POWER", "OVERLAYS", "X3D CCD", "GPU", "INPUT", "KERNEL", "PCIE IRQ", "NETWORK", "AUDIO", "CS2", "DEFENDER")',
        '$resNone = Invoke-HardslateLiteEnforce -Profile $compiled.Profile -WhatIf $true -SilentWhatIf -SkipDomains $allDoms -PassThru -LogSink $countSink',
        '$partialSkipOk = $true',
        'if (@($resAll.Changes).Count -gt 0) {',
        '    $firstDom = [string]$resAll.Changes[0].Domain',
        '    $resPart  = Invoke-HardslateLiteEnforce -Profile $compiled.Profile -WhatIf $true -SilentWhatIf -SkipDomains @($firstDom) -PassThru -LogSink $countSink',
        '    $partialSkipOk = (@($resPart.Changes | Where-Object { $_.Domain -eq $firstDom }).Count -eq 0)',
        '}',
        '$skipOk = (@($resNone.Changes).Count -eq 0) -and $partialSkipOk -and ($silentLogCount -eq 0)',
        'Write-Output ("SKIP_DOMAINS_OK=" + $skipOk)',
        '',
        '$null = Save-HardslatePreApplyBackup -Profile $compiled.Profile -Reason "FirstRun"',
        'Start-Sleep -Milliseconds 30',
        '$null = Save-HardslatePreApplyBackup -Profile $compiled.Profile -Reason "SecondRun"',
        '$histList = @(Get-HardslateSnapshotHistory)',
        '$hasGoldenHist = @($histList | Where-Object { $_.Target -eq "Golden" -and $_.SnapshotKind -eq "GoldenOriginal" }).Count -eq 1',
        '$hasLatestHist = @($histList | Where-Object { $_.Target -eq "Latest" }).Count -eq 1',
        '$histOk = ($histList.Count -ge 3) -and $hasGoldenHist -and $hasLatestHist',
        'Write-Output ("SNAP_HISTORY_OK=" + $histOk)',
        '',
        '# (F) UI XAML v1.5.0 controls & ModalReceipt Z-order / confirm-banner collapse regression check',
        '[xml]$x15 = Get-HardslateMatchDeckXaml',
        '$ns15 = New-Object System.Xml.XmlNamespaceManager($x15.NameTable)',
        '$ns15.AddNamespace("w", "http://schemas.microsoft.com/winfx/2006/xaml/presentation")',
        '$ns15.AddNamespace("x", "http://schemas.microsoft.com/winfx/2006/xaml")',
        '$v15Names = @("TxtCustomDpi", "BtnCompileLocalProfile", "PanelPreApplyDomains", "CmbRollbackSnapshot", "ChkRollbackSteamFiles", "BtnPreviewRollbackDiff", "BtnRollbackSelected")',
        '$v15Missing = @($v15Names | Where-Object { $null -eq $x15.SelectSingleNode(("//*[@x:Name=''" + $_ + "'']"), $ns15) })',
        '$chkSteamNode = $x15.SelectSingleNode("//*[@x:Name=''ChkRollbackSteamFiles'']", $ns15)',
        '$chkSteamDefaultOff = ($null -ne $chkSteamNode) -and ([string]$chkSteamNode.GetAttribute("IsChecked") -eq "False")',
        '$modalRecNode  = $x15.SelectSingleNode("//*[@x:Name=''ModalReceipt'']", $ns15)',
        '$modalPreNode  = $x15.SelectSingleNode("//*[@x:Name=''ModalPreApplyPreview'']", $ns15)',
        '$bannerCfmNode = $x15.SelectSingleNode("//*[@x:Name=''BannerConfirm'']", $ns15)',
        '$zRec = [int]$modalRecNode.GetAttribute("Panel.ZIndex")',
        '$zPre = [int]$modalPreNode.GetAttribute("Panel.ZIndex")',
        '$zCfm = [int]$bannerCfmNode.GetAttribute("Panel.ZIndex")',
        '$src05Txt = [System.IO.File]::ReadAllText([System.IO.Path]::Combine($repoRoot, "src", "05-MatchDeckUi.ps1"), [System.Text.Encoding]::ASCII)',
        '$collapsesReceipt = ($src05Txt -match ''(?s)\$showConfirmBanner\s*=\s*\{.*?ModalReceipt.*?Collapsed'') -and',
        '                    ($src05Txt -match ''(?s)\$invokeRollbackWithTarget\s*=\s*\{.*?ModalReceipt.*?Collapsed'') -and',
        '                    ($src05Txt -match ''(?s)\$guardCs2NotRunning\s*=\s*\{.*?ModalReceipt.*?Collapsed'')',
        '$escapeBannerFirst = ($src05Txt.IndexOf("BannerConfirm''].Visibility -eq ''Visible''", [System.StringComparison]::Ordinal) -gt 0) -and',
        '                     ($src05Txt.IndexOf("ModalPreApplyPreview''].Visibility -eq ''Visible''", [System.StringComparison]::Ordinal) -gt $src05Txt.IndexOf("BannerConfirm''].Visibility -eq ''Visible''", [System.StringComparison]::Ordinal))',
        '$uiV150Ok = ($v15Missing.Count -eq 0) -and $chkSteamDefaultOff -and ($zCfm -gt $zRec) -and ($zCfm -gt $zPre) -and $collapsesReceipt -and $escapeBannerFirst',
        'Write-Output ("UI_V150_OK=" + $uiV150Ok)',
        '',
        '# (G) Simulation bug-pass regressions: missing -ProfilePath fail-fast, BOM+LF preservation, vcfg SafeReflexTick, orphaned prefs & synthetic powerSource isolation, 0 Hz match-mode dry-run',
        '$missingThrown = $false',
        'try { $null = Get-ActiveOrAutoHardslateProfile -ExplicitProfilePath ([System.IO.Path]::Combine($scratch, "does-not-exist-v150.json")) } catch { if ($_.Exception.Message -match "Profile file not found") { $missingThrown = $true } }',
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "v150-home-bom-vcfg")',
        '$rigG = & $makeCs2Rig "g1" $false',
        '$script:MockSteamV150 = $rigG',
        '[System.IO.File]::WriteAllText($rigG.AutoexecPath, "// BOM LF test`nbind `"q`" `"lastinv`"`n", (New-Object System.Text.UTF8Encoding($true)))',
        'Deploy-HardslateTwoTierCs2Config -FpsMaxUi 240 -WhatIf $false',
        '$bomBytes = [System.IO.File]::ReadAllBytes($rigG.AutoexecPath)',
        '$bomRaw   = [System.IO.File]::ReadAllText($rigG.AutoexecPath, [System.Text.Encoding]::UTF8)',
        '$bomLfOk  = ($bomBytes.Length -ge 3 -and $bomBytes[0] -eq 0xEF -and $bomBytes[1] -eq 0xBB -and $bomBytes[2] -eq 0xBF) -and (-not $bomRaw.Contains("`r`n"))',
        '# Orphaned hardslate_prefs.cfg must not override sensitivity when autoexec does not exec it; vcfg true sleep must warn unless autoexec overrides false',
        '[System.IO.File]::WriteAllText($rigG.AutoexecPath, "// clean user autoexec without exec prefs`r`nbind `"q`" `"lastinv`"`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '[System.IO.File]::WriteAllText($rigG.PrefsPath, "sensitivity `"9.99`"`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '[System.IO.File]::WriteAllText($rigG.MachineConvarsVcfgPath, "`"config`"`r`n{`r`n`t`"convars`"`r`n`t{`r`n`t`t`"sensitivity`"`t`t`"0.880000`"`r`n`t`t`"engine_low_latency_sleep_after_client_tick`"`t`t`"true`"`r`n`t}`r`n}`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '$audVcfgBad = Invoke-HardslateLiteAudit -Profile (Build-AutoBaselineProfileFromLiveHost)',
        '$aeChkBad   = $audVcfgBad.Checks | Where-Object { $_.Check -eq "CS2 Engine autoexec.cfg Posture" } | Select-Object -First 1',
        '$kinChkOrph = $audVcfgBad.Checks | Where-Object { $_.Check -eq "Mouse Polling & DPI Kinematics" } | Select-Object -First 1',
        '[System.IO.File]::AppendAllText($rigG.AutoexecPath, "engine_low_latency_sleep_after_client_tick false`r`n", (New-Object System.Text.UTF8Encoding($false)))',
        '$audVcfgFix = Invoke-HardslateLiteAudit -Profile (Build-AutoBaselineProfileFromLiveHost)',
        '$aeChkFix   = $audVcfgFix.Checks | Where-Object { $_.Check -eq "CS2 Engine autoexec.cfg Posture" } | Select-Object -First 1',
        '$vcfgAndOrphOk = ($null -ne $aeChkBad -and $aeChkBad.Status -eq "WARN" -and $aeChkBad.Detail -match "SafeReflexTick=False") -and',
        '                 ($null -ne $aeChkFix -and $aeChkFix.Detail -match "SafeReflexTick=True") -and',
        '                 ($null -ne $kinChkOrph -and $kinChkOrph.Detail -match "sensitivity=0\.88" -and $kinChkOrph.Detail -notmatch "9\.99")',
        '$script:MockSteamV150 = $null',
        '# Synthetic intake without osPosture.powerSource must not leak live AC Power Source',
        '$synMinNoPwr = [PSCustomObject]@{ silicon = [PSCustomObject]@{ vendor = "AuthenticAMD"; model = "AMD Ryzen 7 9800X3D"; architectureClass = "AmdSingleCcdX3d"; microcodeHex = "0xB404023"; physicalCores = 8; logicalProcessors = 16; smtActive = $true; isHybrid = $false; pCoreCount = 8; eCoreCount = 0; l3GroupCount = 1; amd3dVcacheSvc = "NotPresent" }; osPosture = [PSCustomObject]@{ activePowerGuid = "381b4222-f694-41f0-9685-ff5bb260df2e"; activePowerName = "Balanced"; powerOverlayGuid = "Default" } }',
        '$audNoPwr = Invoke-HardslateLiteAudit -Profile (Build-AutoBaselineProfileFromLiveHost) -SyntheticIntake $synMinNoPwr',
        '$synNoPwrLeakOk = (@($audNoPwr.Checks | Where-Object { $_.Check -eq "AC Power Source" }).Count -eq 0)',
        '# Match Mode dry-run with targetRefreshHz = 0 must not log bogus 0 Hz enforce message',
        '$zeroHzProf = Build-AutoBaselineProfileFromLiveHost',
        '$zeroHzProf.display.targetRefreshHz = 0',
        '$zeroHzProf.display.detachSecondariesInMatch = $false',
        '$mmLogs = New-Object System.Collections.Generic.List[string]',
        '$null = Enter-HardslateMatchMode -Profile $zeroHzProf -WhatIf $true -LogSink { param($ts,$lv,$msg) $mmLogs.Add($msg) }',
        '$zeroHzOk = (@($mmLogs | Where-Object { $_ -match "Would enforce 0 Hz" }).Count -eq 0)',
        'Write-Output ("SIM_PASS_REGRESSIONS_OK=" + ($missingThrown -and $bomLfOk -and $vcfgAndOrphOk -and $synNoPwrLeakOk -and $zeroHzOk))',
        '',
        '# (H) Logitech G HUB -> Onboard Memory Manager (OMM) detection, bloatware, conditional audit row, ui-state persistence & modal XAML',
        '$ghBloatHit = @(Get-RunningBloatwareDaemons -ProcessNames @("lghub_agent", "logi_lamparray_service", "explorer"))',
        '$ghClean = Get-HardslateLogitechGHubPosture -SkipLiveHostProbes -ProcessNames @("explorer") -ServiceNames @()',
        '$ghActive = Get-HardslateLogitechGHubPosture -SkipLiveHostProbes -ProcessNames @("lghub_agent", "lghub_updater") -ServiceNames @("LGHUBUpdaterService") -UsbDevices @([PSCustomObject]@{ InstanceId = "USB\VID_046D&PID_C547\NODE_01"; DisplayName = "PRO X SUPERLIGHT 2"; IsMouse = $true; IsWirelessReceiver = $true; IsAudio = $false }) -AudioEndpoints @([PSCustomObject]@{ FriendlyName = "Logitech PRO X Wireless Gaming Headset" })',
        '$synWithGhub = [PSCustomObject]@{ silicon = $synMinNoPwr.silicon; osPosture = [PSCustomObject]@{ activePowerGuid = "381b4222-f694-41f0-9685-ff5bb260df2e"; activePowerName = "Balanced"; powerOverlayGuid = "Default"; logitechGHub = [PSCustomObject]@{ detected = $true; installed = $true; runningProcesses = @("lghub_agent"); activeServices = @("LGHUBUpdaterService (Running)"); hasLogitechMouse = $true; hasLogitechAudioDevice = $true } } }',
        '$audWithGhub = Invoke-HardslateLiteAudit -Profile (Build-AutoBaselineProfileFromLiveHost) -SyntheticIntake $synWithGhub',
        '$audNoGhub   = Invoke-HardslateLiteAudit -Profile (Build-AutoBaselineProfileFromLiveHost) -SyntheticIntake $synMinNoPwr',
        '$ghRowHit    = $audWithGhub.Checks | Where-Object { $_.Check -eq "Logitech G HUB -> Onboard Memory Manager" } | Select-Object -First 1',
        '$ghRowMiss   = @($audNoGhub.Checks | Where-Object { $_.Check -eq "Logitech G HUB -> Onboard Memory Manager" }).Count',
        '$env:HARDSLATE_LITE_HOME = [System.IO.Path]::Combine($scratch, "v150-home-ghub-uistate")',
        'Save-HardslateUiState -TrustNoticeDismissed $true',
        'Save-HardslateUiState -GhubOmmPromptDismissed $true',
        '$uiStBoth = Get-HardslateUiState',
        '$ghNames = @("StripGhubOmmPrompt", "BtnStripOpenGhubOmm", "BtnStripDismissGhubOmm", "BtnInspectGhubOmm", "StripTuningGhubOmm", "BtnTuningOpenGhubOmm", "ModalGhubOmm", "BtnGhubOpenOmmUrl", "BtnGhubLaunchUninstall", "BtnGhubRescan")',
        '$ghMissing = @($ghNames | Where-Object { $null -eq $x15.SelectSingleNode(("//*[@x:Name=''" + $_ + "'']"), $ns15) })',
        '$modalGhubNode = $x15.SelectSingleNode("//*[@x:Name=''ModalGhubOmm'']", $ns15)',
        '$zGhub = [int]$modalGhubNode.GetAttribute("Panel.ZIndex")',
        '$ghubOmmOk = ($ghBloatHit -contains "Logitech G HUB") -and (-not $ghClean.Detected) -and',
        '             $ghActive.Detected -and ($ghActive.RunningProcesses.Count -eq 2) -and ($ghActive.ActiveServices.Count -eq 1) -and',
        '             $ghActive.HasLogitechMouse -and $ghActive.HasLogitechAudioDevice -and ($ghActive.OmmSupportUrl -match "360059641133") -and',
        '             ($null -ne $ghRowHit -and $ghRowHit.Status -eq "WARN" -and $ghRowHit.Domain -eq "INPUT" -and $ghRowHit.FixHint -match "OMM" -and $ghRowHit.FixHint -match "Blue VO!CE") -and',
        '             ($ghRowMiss -eq 0) -and $uiStBoth.trustNoticeDismissed -and $uiStBoth.ghubOmmPromptDismissed -and',
        '             ($ghMissing.Count -eq 0) -and ($zCfm -gt $zGhub)',
        'Write-Output ("GHUB_OMM_OK=" + $ghubOmmOk)'
    )
    [System.IO.File]::WriteAllLines($v150Script, $v150Lines, (New-Object System.Text.UTF8Encoding($false)))
    $v150Out = (& $psExe -STA -NoProfile -ExecutionPolicy Bypass -File $v150Script 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'CS2_SCOPE_OK=True') "v1.5.0 CS2 rollback scoping preserves user-created/edited autoexec.cfg, strips only HARDSLATE-ENGINE markers, and protects Steam .vcfg/video by default"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'RBK_DIFF_OK=True') "v1.5.0 Get-HardslateRollbackPendingDiff honors safe default Steam VCFG exclusion and -IncludeSteamVcfgAndVideo inclusion"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'MACH_CONVARS_OK=True') "v1.5.0 cs2_machine_convars.vcfg parsing, semicolon .cfg cvars, AutoexecLoadsPrefs & zero cl_crosshair_length verified"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'PCIE_GUARD_OK=True') "v1.5.0 PCIe DeviceClass guard prevents VEN_10DE/VEN_1022 from matching MEDIA/HDC/SCSIAdapter in Audit or Enforce -WhatIf"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'INTEROP_V150_OK=True') "v1.5.0 CoreAudio -1 DisableSysFx + 5-arg RestoreEndpointFormatAndSysFx, DisplayInterop -87 guard & new interop properties verified"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'MATCH_RETAIN_COORD_OK=True') "v1.5.0 Match Mode retains match-state.json on RestoreLayout failure and Restore-HardslatePreApplyBackup coordinates Exit-HardslateMatchMode"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'LOCAL_COMP_DPI_OK=True') "v1.5.0 New-HardslateLocalCompiledProfile & custom numeric DPI (1200) schema/kinematics verified"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'SKIP_DOMAINS_OK=True') "v1.5.0 Invoke-HardslateLiteEnforce granular -SkipDomains and -SilentWhatIf verified"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'SNAP_HISTORY_OK=True') "v1.5.0 Get-HardslateSnapshotHistory returns Golden + timestamped history snapshots cleanly"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'UI_V150_OK=True') "v1.5.0 UI XAML controls, ModalReceipt Z-order/collapse & BannerConfirm-first Escape handling verified"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'SIM_PASS_REGRESSIONS_OK=True') "v1.5.0 simulation-pass fixes verified (missing -ProfilePath fail-fast, BOM+LF autoexec, vcfg SafeReflexTick, orphaned prefs, synthetic powerSource, 0 Hz Match Mode)"
    Assert-Check ($LASTEXITCODE -eq 0 -and $v150Out -match 'GHUB_OMM_OK=True') "Logitech G HUB -> Onboard Memory Manager (OMM) detection, bloatware, conditional audit row, headset caveat, ui-state persistence & modal XAML verified"

    # 13g. CLI -Rollback -WhatIfSwitch must perform read-only dry-run without elevation or host mutation
    $rbkDryHome = [System.IO.Path]::Combine($ScratchOutputDir, "v150-home-local-comp")
    $savedHomeForRbk = $env:HARDSLATE_LITE_HOME
    try {
        $env:HARDSLATE_LITE_HOME = $rbkDryHome
        $rbkDryOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -Rollback -WhatIfSwitch 2>&1) -join "`n"
        $rbkDryRc  = $LASTEXITCODE
    } finally {
        $env:HARDSLATE_LITE_HOME = $savedHomeForRbk
    }
    Assert-Check ($rbkDryRc -eq 0 -and $rbkDryOut -match 'HARDSLATE ROLLBACK DRY-RUN' -and $rbkDryOut -notmatch 'Administrator privileges are required') "CLI -Rollback -WhatIfSwitch executes read-only diff dry-run cleanly without elevation"

    Write-Host ""
    Write-Host ("ALL {0} HARDSLATE VERIFICATION & DEBUG CHECKS PASSED." -f $passed) -ForegroundColor Cyan
} finally {
    $env:HARDSLATE_LITE_HOME = $prevHome
    if ($createdScratch -and [System.IO.Directory]::Exists($ScratchOutputDir)) {
        try { [System.IO.Directory]::Delete($ScratchOutputDir, $true) } catch {}
    }
}
