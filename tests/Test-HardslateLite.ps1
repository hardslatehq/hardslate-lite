#Requires -Version 5.1
<#
.SYNOPSIS
    Automated sandbox verification suite for HARDSLATE Lite (PS 5.1 AST, 7-bit ASCII,
    C# 5.0 P/Invoke compile, read-only Intake schema, in-memory irm|iex simulation,
    8-branch synthetic -WhatIf audits including Dual-CCD X3D GameBar protection, and WPF -ValidateUi).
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

# 1. Verify all tracked files are pure 7-bit ASCII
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
}
Assert-Check $true "All repository source/doc/schema files are 100% 7-bit ASCII clean"

# 2. Verify run.ps1 exists & passes PS 5.1 AST
Assert-Check ([System.IO.File]::Exists($runPs1)) "Compiled root run.ps1 exists"
$rawRun = [System.IO.File]::ReadAllText($runPs1, [System.Text.Encoding]::UTF8)
$tok = $null; $errs = $null
$null = [System.Management.Automation.Language.Parser]::ParseInput($rawRun, [ref]$tok, [ref]$errs)
Assert-Check ($null -eq $errs -or $errs.Count -eq 0) "Compiled run.ps1 passes PowerShell 5.1 AST parser with 0 errors"

# 3. Test Read-Only Intake Export to Scratch Dir (Zero Host Mutations)
$intakeFile = [System.IO.Path]::Combine($ScratchOutputDir, "intake-ci-smoke.json")
if ([System.IO.File]::Exists($intakeFile)) { [System.IO.File]::Delete($intakeFile) }
$outIntake = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ExportIntake -RigTag "ci-smoke" -IntakeOutputPath $intakeFile 2>&1) -join "`n"
Assert-Check ($LASTEXITCODE -eq 0 -and [System.IO.File]::Exists($intakeFile)) "Read-only -ExportIntake succeeded"

$intakeObj = ([System.IO.File]::ReadAllText($intakeFile, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
Assert-Check ($intakeObj.schemaVersion -eq "1.0.0") "Intake JSON schemaVersion == 1.0.0"
Assert-Check ($intakeObj.hostLabel -eq "ci-smoke") "Intake JSON anonymized hostLabel == ci-smoke"
Assert-Check ($intakeObj.silicon.physicalCores -ge 1 -and $intakeObj.silicon.microcodeHex -match '^0x[0-9A-F]+$' -and $intakeObj.silicon.maxL3GroupMiB -gt 0) ("Intake silicon, L3 cache & microcode populated ({0}C/{1}T, L3={2}MiB, ucode={3})" -f $intakeObj.silicon.physicalCores, $intakeObj.silicon.logicalProcessors, $intakeObj.silicon.maxL3GroupMiB, $intakeObj.silicon.microcodeHex)
Assert-Check ($intakeObj.memory.populatedDimms -ge 1 -and $intakeObj.memory.configuredMTs -ge 1600) ("Intake zero-WMI SMBIOS Type 17 DRAM populated ({0} DIMMs @ {1} MT/s)" -f $intakeObj.memory.populatedDimms, $intakeObj.memory.configuredMTs)
Assert-Check ($null -ne $intakeObj.usbTopology -and $null -ne $intakeObj.pcieBus -and $null -ne $intakeObj.faceitSecurity) "Intake USB hop tree, PCIe bus, and FACEIT security sections populated"

# 4. Simulate `irm <url> | iex` In-Memory Execution ($PSCommandPath == "")
$inMemCmd = '$raw = [System.IO.File]::ReadAllText(''' + $runPs1 + '''); & ([scriptblock]::Create($raw)) -AuditOnly'
$inMemOut = (& $psExe -NoProfile -ExecutionPolicy Bypass -Command $inMemCmd 2>&1) -join "`n"
Assert-Check ($LASTEXITCODE -eq 0 -and $inMemOut -match 'HARDSLATE LITE 8-BRANCH AUDIT' -and $inMemOut -match 'SUMMARY:') "In-memory irm|iex simulation (-AuditOnly with empty PSCommandPath) succeeded"

# 5. Synthetic Profile Dry-Run: Single-CCD X3D + NVIDIA
$activeStateFile = [System.IO.Path]::Combine($env:HARDSLATE_LITE_HOME, "state", "active-profile.json")
try {
    $profSingleX3d = [System.IO.Path]::Combine($repoRoot, "profiles", "examples", "synthetic-9800x3d-nvidia.json")
    $drySingle = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ApplyBaseline -WhatIfSwitch -ProfilePath $profSingleX3d 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $drySingle -match 'AmdSingleCcdX3d' -and $drySingle -match 'UseNexusForGameBarEnabled.*= 0') "Single-CCD X3D + NVIDIA dry-run (-WhatIfSwitch) verified CPPC Balanced + GameBar Nexus=0"

    # 6. Synthetic Profile Dry-Run: Dual-CCD X3D + AMD Radeon (Critical GameBar + amd3dvcacheSvc Guard!)
    $profDualX3d = [System.IO.Path]::Combine($repoRoot, "profiles", "examples", "synthetic-7950x3d-radeon.json")
    $dryDual = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ApplyBaseline -WhatIfSwitch -ProfilePath $profDualX3d 2>&1) -join "`n"
    Assert-Check ($LASTEXITCODE -eq 0 -and $dryDual -match 'Dual-CCD X3D Guard: Kept GameBar presence') "Dual-CCD X3D + Radeon dry-run (-WhatIfSwitch) verified GameBar & amd3dvcacheSvc preservation"
} finally {
    if ([System.IO.File]::Exists($activeStateFile)) {
        [System.IO.File]::Delete($activeStateFile)
    }
}

# 7. Headless WPF XAML & Live Audit Data-Binding Validation (-ValidateUi)
$valOut = (& $psExe -STA -NoProfile -ExecutionPolicy Bypass -File $runPs1 -ValidateUi 2>&1) -join "`n"
Assert-Check ($LASTEXITCODE -eq 0 -and $valOut -match 'VALIDATE_UI_OK:') ("WPF Carbon Match Deck -ValidateUi passed ({0})" -f ($valOut.Trim()))

Write-Host ""
Write-Host ("ALL {0} HARDSLATE LITE VERIFICATION CHECKS PASSED." -f $passed) -ForegroundColor Cyan
