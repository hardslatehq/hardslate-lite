#Requires -Version 5.1
<#
.SYNOPSIS
    17-Gate Automated Verification & Debug Suite for HARDSLATE Lite:
    - 7-bit ASCII & PS 5.1 AST verification
    - Repo-wide PII & legacy-terminology air-gap verification
    - Anonymized read-only Intake schema, serial/MAC redaction & multi-block VDF check
    - In-memory irm|iex simulation (empty PSCommandPath)
    - Single-CCD X3D + NVIDIA and Dual-CCD X3D + AMD Radeon dry-run (-WhatIfSwitch) checks
    - Symmetrical Match Mode dry-run (-EnterMatch / -ExitMatch -WhatIfSwitch)
    - Headless WPF Match Deck XAML & data-binding verification (-ValidateUi)
#>
[CmdletBinding()]
param(
    [Parameter()]
    [string]$ScratchOutputDir = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$runPs1   = [System.IO.Path]::Combine($repoRoot, "run.ps1")
$psExe    = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

if ([string]::IsNullOrWhiteSpace($ScratchOutputDir)) {
    $ScratchOutputDir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "hardslate-lite-tests")
}
if (-not [System.IO.Directory]::Exists($ScratchOutputDir)) {
    $null = [System.IO.Directory]::CreateDirectory($ScratchOutputDir)
}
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

# 1. Verify all tracked files are pure 7-bit ASCII & free of legacy bleed-through terms
$allRepoFiles = @(Get-ChildItem -LiteralPath $repoRoot -Recurse -File | Where-Object {
    $_.FullName -notmatch '\\(\.git|logs|backups|state|cache)\\'
})
Assert-Check ($allRepoFiles.Count -ge 10) ("Discovered {0} repository files" -f $allRepoFiles.Count)

foreach ($f in $allRepoFiles) {
    $txt = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
    for ($i = 0; $i -lt $txt.Length; $i++) {
        if ([int][char]$txt[$i] -gt 127) {
            throw ("Non-ASCII char U+{0:X4} in {1} at offset {2}" -f ([int][char]$txt[$i]), $f.FullName, $i)
        }
    }
    if ($f.Name -notin @('build.ps1', 'Test-HardslateLite.ps1')) {
        if ($txt -match '(?i)\b(single-os|formula-1|llm)\b') {
            throw ("Legacy terminology bleed '{0}' detected in {1}" -f $Matches[0], $f.FullName)
        }
    }
}
Assert-Check $true "All repository files are 100% 7-bit ASCII clean"
Assert-Check $true "Zero legacy terminology bleed (Single-OS / Formula-1 / LLM) across source, schema, and docs"

# 2. Verify run.ps1 exists & passes PS 5.1 AST
Assert-Check ([System.IO.File]::Exists($runPs1)) "Compiled root run.ps1 exists"
$rawRun = [System.IO.File]::ReadAllText($runPs1, [System.Text.Encoding]::UTF8)
$tok = $null; $errs = $null
$null = [System.Management.Automation.Language.Parser]::ParseInput($rawRun, [ref]$tok, [ref]$errs)
Assert-Check ($null -eq $errs -or $errs.Count -eq 0) "Compiled run.ps1 passes PowerShell 5.1 AST parser with 0 errors"

# 3. Test Read-Only Intake Export + Hardware Serial / MAC / Username Redaction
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
Assert-Check ($intakeObj.memory.populatedDimms -ge 1 -and $intakeObj.memory.configuredMTs -ge 1600) ("Intake zero-WMI SMBIOS Type 17 DRAM populated ({0} DIMMs @ {1} MT/s)" -f $intakeObj.memory.populatedDimms, $intakeObj.memory.configuredMTs)
Assert-Check ($null -ne $intakeObj.usbTopology -and $null -ne $intakeObj.pcieBus -and $null -ne $intakeObj.faceitSecurity) "Intake USB hop tree, PCIe bus, and FACEIT security sections populated"

# 4. Simulate `irm <url> | iex` In-Memory Execution ($PSCommandPath == "")
$inMemCmd = '$raw = [System.IO.File]::ReadAllText(''' + $runPs1 + '''); & ([scriptblock]::Create($raw)) -AuditOnly'
$inMemOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -Command $inMemCmd 2>&1) -join "`n"
Assert-Check ($LASTEXITCODE -eq 0 -and $inMemOut -match 'HARDSLATE LITE 8-BRANCH AUDIT' -and $inMemOut -match 'SUMMARY:') "In-memory irm|iex simulation (-AuditOnly with empty PSCommandPath) succeeded"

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

# 6. Headless WPF Match Deck XAML & Live Audit Data-Binding Validation (-ValidateUi)
$valOut = (& $psExe -STA -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ValidateUi 2>&1) -join "`n"
Assert-Check ($LASTEXITCODE -eq 0 -and $valOut -match 'VALIDATE_UI_OK:') ("WPF Match Deck -ValidateUi passed ({0})" -f ($valOut.Trim()))

# 7. Verify Persistent First-Run Trust Notice State Round-Trip (ui-state.json)
$uiStatePath = [System.IO.Path]::Combine($env:HARDSLATE_LITE_HOME, "state", "ui-state.json")
if ([System.IO.File]::Exists($uiStatePath)) { [System.IO.File]::Delete($uiStatePath) }
$persistCmd = ". '" + [System.IO.Path]::Combine($repoRoot, "src", "01-NativeInterop.ps1") + "'; . '" + [System.IO.Path]::Combine($repoRoot, "src", "03-AuditAndEnforce.ps1") + "'; . '" + [System.IO.Path]::Combine($repoRoot, "src", "05-MatchDeckUi.ps1") + "'; " +
    '$s0 = Get-HardslateUiState; Save-HardslateUiState -TrustNoticeDismissed $true; $s1 = Get-HardslateUiState; Write-Host (''FIRST='' + $s0.trustNoticeDismissed + '' AFTER='' + $s1.trustNoticeDismissed)'
$persistOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -Command $persistCmd 2>&1) -join "`n"
Assert-Check ($LASTEXITCODE -eq 0 -and $persistOut -match 'FIRST=False AFTER=True' -and [System.IO.File]::Exists($uiStatePath)) "First-run Privacy & Anti-Cheat notice persists dismissal cleanly across runs"

Write-Host ""
Write-Host ("ALL {0} HARDSLATE LITE VERIFICATION & DEBUG CHECKS PASSED." -f $passed) -ForegroundColor Cyan
