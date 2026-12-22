#Requires -Version 5.1
<#
.SYNOPSIS
    Compiles src\01..05 into standalone 7-bit-ASCII hardslate.ps1, validates PowerShell 5.1 AST,
    and enforces strict PII and legacy-terminology air-gap checks.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = $PSScriptRoot
$srcDir   = [System.IO.Path]::Combine($repoRoot, "src")
$outFile  = [System.IO.Path]::Combine($repoRoot, "hardslate.ps1")

$modules = @(
    "01-NativeInterop.ps1",
    "02-IntakeEngine.ps1",
    "03-AuditAndEnforce.ps1",
    "04-MatchMode.ps1",
    "05-MatchDeckUi.ps1"
)

$header = @'
#Requires -Version 5.1
<#
.SYNOPSIS
    HARDSLATE v1.4.0 - Counter-Strike 2 & FACEIT Hardware Audit, Topology & Match Utility.
    Launch directly via: irm https://hardslate.com/hardslate.ps1 | iex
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

'@

$footer = @'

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
'@

$sb = New-Object System.Text.StringBuilder
$null = $sb.Append($header)

foreach ($m in $modules) {
    $mp = [System.IO.Path]::Combine($srcDir, $m)
    if (-not [System.IO.File]::Exists($mp)) {
        throw ("Missing module: {0}" -f $mp)
    }
    $content = [System.IO.File]::ReadAllText($mp, [System.Text.Encoding]::UTF8)
    $null = $sb.AppendLine("")
    $null = $sb.AppendLine($content.Trim())
    $null = $sb.AppendLine("")
}

$null = $sb.Append($footer)
$compiled = $sb.ToString()

# 1. Enforce strict 7-bit ASCII purity so PowerShell 5.1 Invoke-RestMethod never mangles characters
for ($i = 0; $i -lt $compiled.Length; $i++) {
    $code = [int][char]$compiled[$i]
    if ($code -gt 127) {
        $ctxStart = [Math]::Max(0, $i - 30)
        $ctxLen   = [Math]::Min(60, $compiled.Length - $ctxStart)
        throw ("Non-ASCII character U+{0:X4} detected at index {1}: '{2}'" -f $code, $i, $compiled.Substring($ctxStart, $ctxLen))
    }
}

# 2. Enforce structural PII & legacy-terminology air-gap
$leakPatterns = @(
    'C:\\Users\\[A-Za-z0-9_\-]+\\',
    '\b7656119\d{10}\b',
    '(?i)\bsingle-os\b',
    '(?i)\bformula-1\b',
    '(?i)\bcarbon\b',
    '(?i)\bllm\b',
    '(?i)\bpalpatine\b',
    '(?i)\bemperor\b'
)
foreach ($pat in $leakPatterns) {
    if ($compiled -match $pat) {
        throw ("AIR-GAP VIOLATION: Compiled hardslate.ps1 matched forbidden pattern '{0}' ('{1}')" -f $pat, $Matches[0])
    }
}

# 3. Validate PowerShell 5.1 AST Parser
$astTokens = $null
$parseErrors = $null
$null = [System.Management.Automation.Language.Parser]::ParseInput($compiled, [ref]$astTokens, [ref]$parseErrors)
if ($null -ne $parseErrors -and $parseErrors.Count -gt 0) {
    $errMsg = ($parseErrors | ForEach-Object { $_.ToString() }) -join "`n"
    throw ("PowerShell 5.1 AST syntax error in compiled hardslate.ps1:`n{0}" -f $errMsg)
}

[System.IO.File]::WriteAllText($outFile, $compiled, (New-Object System.Text.UTF8Encoding($false)))
$lineCount = ([regex]::Matches($compiled, "`n")).Count + 1
Write-Host ("[BUILD OK] Compiled {0} ({1} lines, {2:N1} KiB, 100% 7-bit ASCII, 0 AST errors)" -f $outFile, $lineCount, ($compiled.Length / 1024.0)) -ForegroundColor Green
