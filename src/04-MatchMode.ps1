# ============================================================================
# HARDSLATE // MODULE 04: REVERSIBLE LAYER-2 MATCH MODE & DESKTOP SHORTCUT
# Symmetrical Power / Display / Audio Lock & Rollback | Zero Anti-Cheat Touch
# ============================================================================

function Get-HardslateMatchStatePath {
    return [System.IO.Path]::Combine((Get-HardslateStateBaseDir), "state", "match-state.json")
}

function Get-HardslateMatchState {
    $p = Get-HardslateMatchStatePath
    if (-not [System.IO.File]::Exists($p)) {
        return [PSCustomObject]@{ matchModeActive = $false }
    }
    try {
        return ((Read-HardslateUtf8File -Path $p) | ConvertFrom-Json)
    } catch {
        return [PSCustomObject]@{ matchModeActive = $false }
    }
}

function Resolve-HardslateLatestSnapshotPath {
    $paths = Get-HardslateBackupPaths
    if ([System.IO.File]::Exists($paths.LatestPointerPath)) {
        try {
            $ptrObj = (Read-HardslateUtf8File -Path $paths.LatestPointerPath) | ConvertFrom-Json
            $candSnap = [string](Get-SafeProp $ptrObj 'latestSnapshotPath' '')
            if (-not [string]::IsNullOrWhiteSpace($candSnap) -and [System.IO.File]::Exists($candSnap)) {
                return $candSnap
            }
        } catch {}
    }
    return $paths.GoldenSnapshotPath
}

function Enter-HardslateMatchMode {
    param(
        [object]$Profile = $null,
        [bool]$WhatIf = $false,
        [bool]$FenceVoip = $true,
        [bool]$CloseBrowsers = $false,
        [scriptblock]$LogSink = $null
    )
    Initialize-HardslateLiteNative
    if (-not $WhatIf -and (Test-HardslateCs2Running)) {
        Write-HardslateLiteLog -Level WARN -Message "Counter-Strike 2 (cs2.exe) is running - close CS2 before switching Match Mode display/audio state." -Sink $LogSink
        return
    }
    if ($null -eq $Profile) {
        $Profile = Get-ActiveOrAutoHardslateProfile
    }

    $cpuCfg   = Get-SafeProp $Profile 'cpu'
    $dispCfg  = Get-SafeProp $Profile 'display'
    $audCfg   = Get-SafeProp $Profile 'audio'
    $matchCfg = Get-SafeProp $Profile 'matchMode'

    $topo    = [HardslateLiteNative.SiliconInterop]::QueryTopology()
    $cpuName = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "ProcessorNameString")).Trim()
    $cpuVen  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()
    $liveArch = Resolve-CpuArchitectureClass -Vendor $cpuVen -ModelName $cpuName -Topo $topo
    $archClass = [string](Get-SafeProp $cpuCfg 'architectureClass' $liveArch)
    if ([string]::IsNullOrWhiteSpace($archClass)) {
        $archClass = $liveArch
    }

    # Cross-rig hardware safety guard & fail-closed pre-mutation snapshot gate (live mode only)
    $snapCtx = $null
    if (-not $WhatIf) {
        $hwGuard = Test-HardslateProfileHardwareMatch -Profile $Profile -LiveVendor $cpuVen -LiveModelName $cpuName -LiveLogicalProcessors ([int]$topo.LogicalProcessors)
        if ($hwGuard.VendorMismatch -or $hwGuard.MaskOutOfBounds) {
            throw ("Cross-rig hardware safety block: {0}. Click AUTO-SCAN or load a profile compiled for this machine." -f $hwGuard.Detail)
        }
        $snapCtx = Invoke-HardslatePreMutationSnapshotGate -Profile $Profile -Reason "EnterMatchMode" -LogSink $LogSink
    }

    Write-HardslateLiteLog -Level INFO -Message ("Arming Match Mode (Profile='{0}', Arch='{1}', WhatIf={2})..." -f (Get-SafeProp $Profile 'codename' 'AUTO'), $archClass, $WhatIf) -Sink $LogSink

    $matchChanges = New-Object System.Collections.Generic.List[object]
    $existingMatchState = Get-HardslateMatchState
    $alreadyArmed = [bool](Get-SafeProp $existingMatchState 'matchModeActive' $false)
    if ($alreadyArmed -and -not $WhatIf) {
        Write-HardslateLiteLog -Level INFO -Message "Match Mode already armed; preserving original Work Desk rollback snapshot." -Sink $LogSink
    }

    # Capture complete prior Work Desk state BEFORE any live mutation
    $curSchemeNow = ([string][HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()).Trim().ToLowerInvariant()
    $prevScheme = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousPowerGuid' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousPowerGuid' '')
    } else {
        $curSchemeNow
    }

    $dispMode   = [string](Get-SafeProp $dispCfg 'mode' 'SharedPrimary')
    $monMatch   = [string](Get-SafeProp $dispCfg 'matchMonitorMatch' '')
    $targetHz   = [int](Get-SafeProp $dispCfg 'targetRefreshHz' 144)
    $detachSec  = [bool](Get-SafeProp $dispCfg 'detachSecondariesInMatch' $false)
    $activeDisps = @([HardslateLiteNative.DisplayInterop]::GetDisplays($true))

    $dispSnap = $null
    $existingPathsB64 = if ($alreadyArmed) { [string](Get-SafeProp $existingMatchState 'displayPathsBase64' '') } else { "" }
    if (-not $alreadyArmed -or [string]::IsNullOrWhiteSpace($existingPathsB64)) {
        try { $dispSnap = [HardslateLiteNative.DisplayInterop]::CaptureActiveLayout() } catch {}
    }

    $hzBeforeCall = 0.0
    $gdiBeforeCall = ""
    try { $hzBeforeCall = [double][HardslateLiteNative.DisplayInterop]::GetCurrentRefreshHz($monMatch) } catch { $hzBeforeCall = 0.0 }
    try { $gdiBeforeCall = [string][HardslateLiteNative.DisplayInterop]::GetCurrentGdiName($monMatch) } catch { $gdiBeforeCall = "" }

    $priorDisplayGdi = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousDisplayGdi' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousDisplayGdi' '')
    } else {
        $gdiBeforeCall
    }
    $priorRefreshHz = if ($alreadyArmed -and ([int](Get-SafeProp $existingMatchState 'previousRefreshHz' 0)) -gt 0) {
        [int](Get-SafeProp $existingMatchState 'previousRefreshHz' 0)
    } elseif ($hzBeforeCall -gt 0.0) {
        [int][Math]::Round($hzBeforeCall)
    } else {
        0
    }

    $epsBefore = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $prevRenderMult  = ($epsBefore | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultMultimedia } | Select-Object -First 1)
    $prevRenderComm  = ($epsBefore | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultCommunications } | Select-Object -First 1)
    if ($null -eq $prevRenderComm) { $prevRenderComm = $prevRenderMult }
    $prevCaptureMult = ($epsBefore | Where-Object { $_.Flow -eq 'Capture' -and $_.IsDefaultMultimedia } | Select-Object -First 1)
    $prevCaptureComm = ($epsBefore | Where-Object { $_.Flow -eq 'Capture' -and $_.IsDefaultCommunications } | Select-Object -First 1)
    if ($null -eq $prevCaptureComm) { $prevCaptureComm = $prevCaptureMult }

    $savedPrevRenderId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousRenderId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousRenderId' '')
    } elseif ($null -ne $prevRenderMult) { [string]$prevRenderMult.Id } else { "" }
    $savedPrevRenderCommId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousRenderCommId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousRenderCommId' '')
    } elseif ($null -ne $prevRenderComm) { [string]$prevRenderComm.Id } else { $savedPrevRenderId }
    $savedPrevCaptureId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousCaptureId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousCaptureId' '')
    } elseif ($null -ne $prevCaptureComm) { [string]$prevCaptureComm.Id } else { "" }
    $savedPrevCaptureMultId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousCaptureMultId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousCaptureMultId' '')
    } elseif ($null -ne $prevCaptureMult) { [string]$prevCaptureMult.Id } else { $savedPrevCaptureId }

    $didTopologySwap     = $false
    $didRefreshChange    = $false
    $anyMutationOccurred = $false
    $completedCleanly    = $false
    $audioMutatedList    = New-Object System.Collections.Generic.List[object]
    $fencedVoipNames     = New-Object System.Collections.Generic.List[string]

    try {
        # 1. Power Scheme Switch
        $useMatchPlan  = [bool](Get-SafeProp $cpuCfg 'useMatchPowerPlan' ($archClass -notin @('AmdSingleCcdX3d', 'AmdDualCcdX3d')))
        $matchPlanGuid = ([string](Get-SafeProp $cpuCfg 'matchPowerPlanGuid' $script:DefaultMatchPowerGuid)).Trim().Trim('{', '}').ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($matchPlanGuid)) { $matchPlanGuid = $script:DefaultMatchPowerGuid }

        if ($archClass -in @('AmdSingleCcdX3d', 'AmdDualCcdX3d')) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message "Would lock Windows Balanced scheme for Ryzen X3D CPPC & V-Cache scheduler." -Sink $LogSink
            } else {
                if ($curSchemeNow -ne $script:BalancedPowerGuid) {
                    $swOk = [HardslateLiteNative.PowerInterop]::SetActiveScheme($script:BalancedPowerGuid)
                    if ($swOk) {
                        $anyMutationOccurred = $true
                        $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH POWER"; Target = "Active Power Scheme"; Before = $curSchemeNow; After = ($script:BalancedPowerGuid + " (Balanced)"); AutoRollback = $true })
                        Write-HardslateLiteLog -Level OK -Message "Ryzen X3D CPPC Balanced scheme active." -Sink $LogSink
                    } else {
                        Write-HardslateLiteLog -Level WARN -Message ("Could not switch active power scheme to Balanced ({0})." -f $script:BalancedPowerGuid) -Sink $LogSink
                    }
                } else {
                    Write-HardslateLiteLog -Level OK -Message "Ryzen X3D CPPC Balanced scheme active." -Sink $LogSink
                }
            }
        } elseif ($useMatchPlan) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would switch active power scheme -> {0} (2us C1E Match Plan)." -f $matchPlanGuid) -Sink $LogSink
            } else {
                if ([HardslateLiteNative.PowerInterop]::SchemeExists($matchPlanGuid)) {
                    if ($curSchemeNow -ne $matchPlanGuid) {
                        $swOk = [HardslateLiteNative.PowerInterop]::SetActiveScheme($matchPlanGuid)
                        if ($swOk) {
                            $anyMutationOccurred = $true
                            $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH POWER"; Target = "Active Power Scheme"; Before = $curSchemeNow; After = $matchPlanGuid; AutoRollback = $true })
                            Write-HardslateLiteLog -Level OK -Message ("Activated Match Power Scheme ({0})." -f $matchPlanGuid) -Sink $LogSink
                        } else {
                            Write-HardslateLiteLog -Level WARN -Message ("Could not activate Match Power Scheme ({0})." -f $matchPlanGuid) -Sink $LogSink
                        }
                    } else {
                        Write-HardslateLiteLog -Level OK -Message ("Activated Match Power Scheme ({0})." -f $matchPlanGuid) -Sink $LogSink
                    }
                } else {
                    Write-HardslateLiteLog -Level WARN -Message "Match Power Plan not provisioned yet; click 3. APPLY BASELINE once as Administrator." -Sink $LogSink
                }
            }
        }

        # 2. Display Routing & Refresh Rate Lock
        if ($dispMode -eq 'DedicatedSwap' -or ($detachSec -and $activeDisps.Count -gt 1)) {
            if ($WhatIf) {
                $hzTag = if ($targetHz -gt 0) { " @ {0} Hz" -f $targetHz } else { "" }
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would switch to single Match monitor '{0}'{1}." -f $monMatch, $hzTag) -Sink $LogSink
            } else {
                $rc = [HardslateLiteNative.DisplayInterop]::SwitchToSingleMonitor($monMatch, $targetHz)
                if ($rc -eq 0) {
                    $didTopologySwap = $true
                    $anyMutationOccurred = $true
                    Start-Sleep -Milliseconds 350
                    $hzRc = 0
                    try { $hzRc = [int][HardslateLiteNative.DisplayInterop]::LastRefreshEnforceRc } catch { $hzRc = 0 }
                    if ($targetHz -gt 0 -and $hzRc -ne 0) {
                        $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH DISPLAY"; Target = ("Display Layout ({0})" -f $monMatch); Before = ("{0} active display(s)" -f $activeDisps.Count); After = ("Single display (refresh lock rc={0})" -f $hzRc); AutoRollback = $true })
                        Write-HardslateLiteLog -Level WARN -Message ("Switched to single Match display '{0}', but enforcing {1} Hz failed (LastRefreshEnforceRc={2})." -f $monMatch, $targetHz, $hzRc) -Sink $LogSink
                    } else {
                        $hzTag = if ($targetHz -gt 0) { " @ {0} Hz" -f $targetHz } else { "" }
                        $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH DISPLAY"; Target = ("Display Layout ({0})" -f $monMatch); Before = ("{0} active display(s)" -f $activeDisps.Count); After = ("Single display{0}" -f $hzTag); AutoRollback = $true })
                        Write-HardslateLiteLog -Level OK -Message ("Switched to single Match display '{0}'{1}." -f $monMatch, $hzTag) -Sink $LogSink
                    }
                } else {
                    Write-HardslateLiteLog -Level WARN -Message ("Single-monitor switch returned {0}; keeping current display topology." -f $rc) -Sink $LogSink
                }
            }
        } elseif ($targetHz -gt 0) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would enforce {0} Hz on primary display '{1}'." -f $targetHz, $monMatch) -Sink $LogSink
            } else {
                $rc = [HardslateLiteNative.DisplayInterop]::EnforceRefreshRate($monMatch, $targetHz, 0, 0)
                if ($rc -eq 0) {
                    $hzAfterCall = 0.0
                    try { $hzAfterCall = [double][HardslateLiteNative.DisplayInterop]::GetCurrentRefreshHz($monMatch) } catch { $hzAfterCall = 0.0 }
                    $beforeRound = [int][Math]::Round($hzBeforeCall)
                    $afterRound  = [int][Math]::Round($hzAfterCall)
                    $hzChanged   = ($beforeRound -gt 0) -and ($afterRound -gt 0) -and ([Math]::Abs($hzAfterCall - $hzBeforeCall) -ge 1.0 -or $afterRound -ne $beforeRound)
                    if ($hzChanged) {
                        $didRefreshChange = $true
                        $anyMutationOccurred = $true
                        if ([string]::IsNullOrWhiteSpace($priorDisplayGdi)) { $priorDisplayGdi = $gdiBeforeCall }
                        if ($priorRefreshHz -le 0) { $priorRefreshHz = $beforeRound }
                        $dispLabel = if (-not [string]::IsNullOrWhiteSpace($monMatch)) { $monMatch } elseif (-not [string]::IsNullOrWhiteSpace($gdiBeforeCall)) { $gdiBeforeCall } else { "Primary Display" }
                        $matchChanges.Add([PSCustomObject]@{
                            Domain       = "MATCH DISPLAY"
                            Target       = ("Refresh Rate ({0})" -f $dispLabel)
                            Before       = ("{0} Hz" -f $beforeRound)
                            After        = ("{0} Hz" -f $afterRound)
                            AutoRollback = $true
                        })
                        Write-HardslateLiteLog -Level OK -Message ("Locked {0} Hz refresh rate on primary display (was {1} Hz)." -f $afterRound, $beforeRound) -Sink $LogSink
                    } else {
                        Write-HardslateLiteLog -Level OK -Message ("Verified {0} Hz refresh rate on primary display." -f $targetHz) -Sink $LogSink
                    }
                } else {
                    Write-HardslateLiteLog -Level WARN -Message ("Could not lock {0} Hz at current resolution on '{1}' (rc={2}); keeping active display mode." -f $targetHz, $monMatch, $rc) -Sink $LogSink
                }
            }
        }

        # 3. Symmetrical CoreAudio Render + Capture Lock
        $epsAfter = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
        $wantRate = [int](Get-SafeProp $audCfg 'sampleRateHz' 48000)
        $wantBits = [int](Get-SafeProp $audCfg 'preferredBits' 24)
        $disFx    = [bool](Get-SafeProp $audCfg 'disableSysFx' $true)
        $renMatch = [string](Get-SafeProp $audCfg 'renderMatch' '')
        $capMatch = [string](Get-SafeProp $audCfg 'captureMatch' '')

        $audioSpecs = @(
            @{ Flow = 'Render';  Match = $renMatch; PrevDef = $prevRenderMult;  RoleKind = 'Render' },
            @{ Flow = 'Capture'; Match = $capMatch; PrevDef = $prevCaptureComm; RoleKind = 'Capture' }
        )

        foreach ($spec in $audioSpecs) {
            $flow = $spec.Flow
            $pat  = $spec.Match
            $ep   = $null
            if (-not [string]::IsNullOrWhiteSpace($pat)) {
                $ep = $epsAfter | Where-Object { $_.Flow -eq $flow -and $_.FriendlyName -match [regex]::Escape($pat) } | Select-Object -First 1
            } else {
                if ($flow -eq 'Render') {
                    $ep = $epsAfter | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultMultimedia } | Select-Object -First 1
                    if ($null -eq $ep) {
                        $ep = $epsAfter | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultCommunications } | Select-Object -First 1
                    }
                } else {
                    $ep = $epsAfter | Where-Object { $_.Flow -eq 'Capture' -and $_.IsDefaultCommunications } | Select-Object -First 1
                    if ($null -eq $ep) {
                        $ep = $epsAfter | Where-Object { $_.Flow -eq 'Capture' -and $_.IsDefaultMultimedia } | Select-Object -First 1
                    }
                }
            }
            if ($null -eq $ep) { continue }

            $needRole = (-not [bool]$ep.IsDefaultMultimedia) -or (-not [bool]$ep.IsDefaultCommunications)
            $rateOk   = ($wantRate -le 0) -or ([int]$ep.SampleRateHz -eq $wantRate)
            $bitsOk   = ($wantBits -le 0) -or ([int]$ep.BitsPerSample -eq $wantBits) -or ($wantBits -eq 24 -and [int]$ep.BitsPerSample -ge 24)
            $fxOk     = (-not $disFx) -or ([int]$ep.DisableSysFx -eq 1)
            $needFmt  = (-not $rateOk) -or (-not $bitsOk) -or (-not $fxOk)

            if ($WhatIf) {
                if ($needRole -or $needFmt) {
                    Write-HardslateLiteLog -Level DRYRUN -Message ("Would lock Match {0} endpoint '{1}' (role={2}, {3}Hz/{4}bit, SysFxOff={5})." -f $flow, $ep.FriendlyName, $needRole, $wantRate, $wantBits, $disFx) -Sink $LogSink
                } else {
                    Write-HardslateLiteLog -Level 'NO-OP' -Message ("Match {0} audio '{1}' already locked ({2}Hz/{3}bit, SysFxOff={4})." -f $flow, $ep.FriendlyName, $ep.SampleRateHz, $ep.BitsPerSample, ($ep.DisableSysFx -eq 1)) -Sink $LogSink
                }
                continue
            }

            if ($needRole) {
                $anyMutationOccurred = $true
                $roleRc = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointAllRoles($ep.Id)
                if ($roleRc -eq 0) {
                    $prevDefObj = $spec.PrevDef
                    $prevDefName = if ($null -ne $prevDefObj) { [string]$prevDefObj.FriendlyName } else { "(unknown)" }
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH AUDIO"; Target = ("Default {0} Endpoint" -f $flow); Before = $prevDefName; After = [string]$ep.FriendlyName; AutoRollback = $true })
                } else {
                    Write-HardslateLiteLog -Level WARN -Message ("Could not set default {0} endpoint '{1}' (hr=0x{2:X8})." -f $flow, $ep.FriendlyName, $roleRc) -Sink $LogSink
                }
            }

            if ($needFmt) {
                $anyMutationOccurred = $true
                $audioMutatedList.Add([ordered]@{
                    id            = [string]$ep.Id
                    friendlyName  = [string]$ep.FriendlyName
                    sampleRateHz  = [int]$ep.SampleRateHz
                    bitsPerSample = [int]$ep.BitsPerSample
                    containerBits = [int]$ep.ContainerBits
                    disableSysFx  = [int]$ep.DisableSysFx
                })
                $beforeAud = "{0}Hz/{1}bit SysFxOff={2}" -f $ep.SampleRateHz, $ep.BitsPerSample, ($ep.DisableSysFx -eq 1)
                $ar = [HardslateLiteNative.CoreAudioInterop]::ConfigureEndpoint($ep.Id, $wantRate, $wantBits, $disFx)
                if ($null -ne $ar) {
                    if ($ar.Success -or $ar.AppliedRateHz -gt 0) {
                        $appliedRate = if ($ar.AppliedRateHz -gt 0) { $ar.AppliedRateHz } else { $wantRate }
                        $appliedBits = if ($ar.AppliedValidBits -gt 0) { $ar.AppliedValidBits } else { $wantBits }
                        $matchChanges.Add([PSCustomObject]@{
                            Domain       = "MATCH AUDIO"
                            Target       = ("{0} Format: {1}" -f $flow, $ep.FriendlyName)
                            Before       = $beforeAud
                            After        = ("{0}Hz/{1}bit SysFxOff={2}" -f $appliedRate, $appliedBits, $disFx)
                            AutoRollback = $true
                        })
                    } elseif ($disFx -and ([string]$ar.Summary -match 'SysFxOff=1')) {
                        $matchChanges.Add([PSCustomObject]@{
                            Domain       = "MATCH AUDIO"
                            Target       = ("{0} Format: {1}" -f $flow, $ep.FriendlyName)
                            Before       = $beforeAud
                            After        = ("{0}Hz/{1}bit SysFxOff=True" -f $ep.SampleRateHz, $ep.BitsPerSample)
                            AutoRollback = $true
                        })
                    }
                    if (-not $ar.Success) {
                        Write-HardslateLiteLog -Level WARN -Message ("CoreAudio {0} '{1}' lock warning: {2}" -f $flow, $ep.FriendlyName, $ar.Summary) -Sink $LogSink
                    }
                }
            }

            if ($needRole -or $needFmt) {
                Write-HardslateLiteLog -Level OK -Message ("Locked Match {0} audio -> '{1}'" -f $flow, $ep.FriendlyName) -Sink $LogSink
            } else {
                Write-HardslateLiteLog -Level 'NO-OP' -Message ("Match {0} audio already locked -> '{1}' ({2}Hz/{3}bit, SysFxOff={4})." -f $flow, $ep.FriendlyName, $ep.SampleRateHz, $ep.BitsPerSample, ($ep.DisableSysFx -eq 1)) -Sink $LogSink
            }
        }

        # 4. Optional VOIP Background Core Fence (NEVER touches cs2.exe / steam.exe / FACEIT)
        if ($FenceVoip) {
            $defaultVoipNames = @("Discord", "DiscordPTB", "DiscordCanary", "ts3client_win64", "TeamSpeak", "Mumble")
            $rawVoipNames = Get-SafeProp $cpuCfg 'voipProcessNames' $null
            $voipNames = @()
            if ($null -ne $rawVoipNames) {
                $voipNames = @($rawVoipNames | ForEach-Object { ([string]$_).Trim() -replace '(?i)\.exe$', '' } |
                    Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and $_ -notmatch '(?i)^(cs2|steam|steamwebhelper|faceit.*)$' } |
                    Select-Object -Unique)
            }
            if ($voipNames.Count -eq 0) {
                $voipNames = $defaultVoipNames
            }

            $liveLogProcs = [int]$topo.LogicalProcessors
            if ($liveLogProcs -le 0) { $liveLogProcs = [Environment]::ProcessorCount }
            $maxValidMask = if ($liveLogProcs -ge 64) {
                [uint64]::MaxValue
            } else {
                (([uint64]1 -shl $liveLogProcs) - [uint64]1)
            }

            $voipHex  = [string](Get-SafeProp $cpuCfg 'voipAffinityMaskHex' '')
            $voipMask = ConvertFrom-HexUInt64 -Hex $voipHex
            $effectiveVoipMask = $voipMask
            $effectiveVoipHex  = $voipHex
            if ($voipMask -gt 0 -and $liveLogProcs -lt 64 -and $voipMask -gt $maxValidMask) {
                $clampedMask = $voipMask -band $maxValidMask
                if ($clampedMask -gt 0) {
                    Write-HardslateLiteLog -Level WARN -Message ("VOIP affinity mask {0} exceeds {1}-thread bound (0x{2:X}); clamping to 0x{3:X}." -f $voipHex, $liveLogProcs, $maxValidMask, $clampedMask) -Sink $LogSink
                    $effectiveVoipMask = $clampedMask
                    $effectiveVoipHex  = ("0x{0:X}" -f $clampedMask)
                } else {
                    Write-HardslateLiteLog -Level WARN -Message ("VOIP affinity mask {0} exceeds {1}-thread bound (0x{2:X}); skipping affinity pin and setting BelowNormal priority only." -f $voipHex, $liveLogProcs, $maxValidMask) -Sink $LogSink
                    $effectiveVoipMask = [uint64]0
                    $effectiveVoipHex  = ""
                }
            }

            foreach ($vn in $voipNames) {
                $vProcs = @(Get-Process -Name $vn -ErrorAction SilentlyContinue)
                if ($vProcs.Count -eq 0) { continue }
                if ($WhatIf) {
                    Write-HardslateLiteLog -Level DRYRUN -Message ("Would fence {0} '{1}' VOIP process(es) to BelowNormal{2}." -f $vProcs.Count, $vn, $(if ($effectiveVoipMask -gt 0) { " + Mask " + $effectiveVoipHex } else { "" })) -Sink $LogSink
                } else {
                    $fencedCount = 0
                    foreach ($vp in $vProcs) {
                        $didThis = $false
                        try {
                            $vp.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal
                            $didThis = $true
                        } catch {}
                        if ($effectiveVoipMask -gt 0) {
                            try {
                                $vp.ProcessorAffinity = (ConvertTo-SignedAffinityIntPtr -Mask $effectiveVoipMask)
                                $didThis = $true
                            } catch {}
                        }
                        if ($didThis) { $fencedCount++ }
                    }
                    if ($fencedCount -gt 0) {
                        $anyMutationOccurred = $true
                        if (-not ($fencedVoipNames -contains $vn)) {
                            $fencedVoipNames.Add($vn)
                        }
                        $matchChanges.Add([PSCustomObject]@{
                            Domain       = "MATCH VOIP"
                            Target       = ("{0} ({1} process(es))" -f $vn, $fencedCount)
                            Before       = "Normal / All CPUs"
                            After        = ("BelowNormal" + $(if ($effectiveVoipMask -gt 0) { " + Mask " + $effectiveVoipHex } else { "" }))
                            AutoRollback = $true
                        })
                        Write-HardslateLiteLog -Level OK -Message ("Fenced {0} '{1}' VOIP process(es) off primary CS2 render threads." -f $fencedCount, $vn) -Sink $LogSink
                    } else {
                        Write-HardslateLiteLog -Level WARN -Message ("Could not fence '{0}' VOIP process(es) (access denied or process exited); skipped." -f $vn) -Sink $LogSink
                    }
                }
            }
        }

        # 5. Optional Browser / Work App Trim
        if ($CloseBrowsers) {
            $defaultCloseApps = @("chrome", "msedge", "firefox", "brave", "opera", "Teams", "Slack")
            $rawCloseApps = Get-SafeProp $matchCfg 'closeAppProcessNames' $null
            $closeAppNames = @()
            if ($null -ne $rawCloseApps) {
                $closeAppNames = @($rawCloseApps | ForEach-Object { ([string]$_).Trim() -replace '(?i)\.exe$', '' } |
                    Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and $_ -notmatch '(?i)^(cs2|steam|steamwebhelper|faceit.*|explorer|powershell|pwsh)$' } |
                    Select-Object -Unique)
            }
            if ($closeAppNames.Count -eq 0) {
                $closeAppNames = $defaultCloseApps
            }

            foreach ($bn in $closeAppNames) {
                $procs = @(Get-Process -Name $bn -ErrorAction SilentlyContinue)
                if ($procs.Count -gt 0) {
                    if ($WhatIf) {
                        Write-HardslateLiteLog -Level DRYRUN -Message ("Would close {0} '{1}' background window(s)." -f $procs.Count, $bn) -Sink $LogSink
                    } else {
                        foreach ($pr in $procs) {
                            try { $null = $pr.CloseMainWindow() } catch {}
                        }
                        $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH APPS"; Target = ("Process: {0}" -f $bn); Before = ("{0} running" -f $procs.Count); After = "Graceful close sent"; AutoRollback = $false })
                        Write-HardslateLiteLog -Level OK -Message ("Sent graceful close to '{0}'." -f $bn) -Sink $LogSink
                    }
                }
            }
        }

        $completedCleanly = $true
    } finally {
        if (-not $WhatIf -and ($completedCleanly -or $anyMutationOccurred -or $alreadyArmed)) {
            $saveDidSwap = if ($alreadyArmed) { [bool](Get-SafeProp $existingMatchState 'didDisplaySwap' $false) -or $didTopologySwap } else { $didTopologySwap }
            $useExistingDisp = $alreadyArmed -and (-not [string]::IsNullOrWhiteSpace($existingPathsB64))
            $savePathCnt  = if ($useExistingDisp) { [int](Get-SafeProp $existingMatchState 'displayPathCount' 0) } elseif ($null -ne $dispSnap) { [int]$dispSnap.PathCount } else { 0 }
            $saveModeCnt  = if ($useExistingDisp) { [int](Get-SafeProp $existingMatchState 'displayModeCount' 0) } elseif ($null -ne $dispSnap) { [int]$dispSnap.ModeCount } else { 0 }
            $savePathsB64 = if ($useExistingDisp) { $existingPathsB64 } elseif ($null -ne $dispSnap) { [string]$dispSnap.PathsBase64 } else { "" }
            $saveModesB64 = if ($useExistingDisp) { [string](Get-SafeProp $existingMatchState 'displayModesBase64' '') } elseif ($null -ne $dispSnap) { [string]$dispSnap.ModesBase64 } else { "" }
            $saveDidRef   = if ($alreadyArmed) { [bool](Get-SafeProp $existingMatchState 'didRefreshChange' $false) -or $didRefreshChange } else { $didRefreshChange }

            $mergedAudioList = New-Object System.Collections.Generic.List[object]
            $seenAudioIds = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
            if ($alreadyArmed -and $null -ne (Get-SafeProp $existingMatchState 'previousAudioFormats')) {
                foreach ($oldAf in @(Get-SafeProp $existingMatchState 'previousAudioFormats' @())) {
                    $oldId = [string](Get-SafeProp $oldAf 'id' '')
                    if (-not [string]::IsNullOrWhiteSpace($oldId) -and $seenAudioIds.Add($oldId)) {
                        $mergedAudioList.Add([ordered]@{
                            id            = $oldId
                            friendlyName  = [string](Get-SafeProp $oldAf 'friendlyName' $oldId)
                            sampleRateHz  = [int](Get-SafeProp $oldAf 'sampleRateHz' 0)
                            bitsPerSample = [int](Get-SafeProp $oldAf 'bitsPerSample' 0)
                            containerBits = [int](Get-SafeProp $oldAf 'containerBits' 0)
                            disableSysFx  = [int](Get-SafeProp $oldAf 'disableSysFx' -1)
                        })
                    }
                }
            }
            foreach ($newAf in $audioMutatedList) {
                $newId = [string](Get-SafeProp $newAf 'id' '')
                if (-not [string]::IsNullOrWhiteSpace($newId) -and $seenAudioIds.Add($newId)) {
                    $mergedAudioList.Add($newAf)
                }
            }

            $mergedVoipList = New-Object System.Collections.Generic.List[string]
            $seenVoipNames = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
            if ($alreadyArmed -and $null -ne (Get-SafeProp $existingMatchState 'fencedVoipNames')) {
                foreach ($oldVn in @(Get-SafeProp $existingMatchState 'fencedVoipNames' @())) {
                    $vStr = ([string]$oldVn).Trim()
                    if (-not [string]::IsNullOrWhiteSpace($vStr) -and $seenVoipNames.Add($vStr)) {
                        $mergedVoipList.Add($vStr)
                    }
                }
            }
            foreach ($newVn in $fencedVoipNames) {
                $vStr = ([string]$newVn).Trim()
                if (-not [string]::IsNullOrWhiteSpace($vStr) -and $seenVoipNames.Add($vStr)) {
                    $mergedVoipList.Add($vStr)
                }
            }

            $saveObj = [ordered]@{
                matchModeActive        = $true
                armedUtc               = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'armedUtc' ''))) { [string](Get-SafeProp $existingMatchState 'armedUtc' '') } else { (Get-Date).ToUniversalTime().ToString("o") }
                previousPowerGuid      = $prevScheme
                didDisplaySwap         = $saveDidSwap
                displayPathCount       = $savePathCnt
                displayModeCount       = $saveModeCnt
                displayPathsBase64     = $savePathsB64
                displayModesBase64     = $saveModesB64
                didRefreshChange       = $saveDidRef
                previousDisplayGdi     = $priorDisplayGdi
                previousRefreshHz      = $priorRefreshHz
                previousRenderId       = $savedPrevRenderId
                previousRenderCommId   = $savedPrevRenderCommId
                previousCaptureId      = $savedPrevCaptureId
                previousCaptureMultId  = $savedPrevCaptureMultId
                previousAudioFormats   = $mergedAudioList.ToArray()
                fencedVoipNames        = $mergedVoipList.ToArray()
            }

            if ($completedCleanly) {
                Write-HardslateUtf8FileAtomic -Path (Get-HardslateMatchStatePath) -Content ($saveObj | ConvertTo-Json -Depth 6) -DisallowOverwrite $false
                if ($null -ne $snapCtx) {
                    $null = Write-HardslateChangeReceipt -Operation "ARM MATCH MODE" -Profile $Profile -Changes $matchChanges.ToArray() -SnapshotPath $snapCtx.SnapshotPath -GoldenSnapshotPath $snapCtx.GoldenSnapshotPath -LogSink $LogSink
                }
                Write-HardslateLiteLog -Level OK -Message "MATCH MODE ARMED." -Sink $LogSink
            } else {
                try {
                    Write-HardslateUtf8FileAtomic -Path (Get-HardslateMatchStatePath) -Content ($saveObj | ConvertTo-Json -Depth 6) -DisallowOverwrite $false
                    Write-HardslateLiteLog -Level WARN -Message "Match Mode encountered an error after partial mutation; persisted captured Work Desk state to match-state.json for safe rollback." -Sink $LogSink
                } catch {}
                if ($null -ne $snapCtx -and $matchChanges.Count -gt 0) {
                    try {
                        $null = Write-HardslateChangeReceipt -Operation "ARM MATCH MODE (PARTIAL)" -Profile $Profile -Changes $matchChanges.ToArray() -SnapshotPath $snapCtx.SnapshotPath -GoldenSnapshotPath $snapCtx.GoldenSnapshotPath -LogSink $LogSink
                    } catch {}
                }
            }
        }
    }
}

function Exit-HardslateMatchMode {
    param(
        [bool]$WhatIf = $false,
        [scriptblock]$LogSink = $null
    )
    Initialize-HardslateLiteNative
    if (-not $WhatIf -and (Test-HardslateCs2Running)) {
        Write-HardslateLiteLog -Level WARN -Message "Counter-Strike 2 (cs2.exe) is running - close CS2 before switching Match Mode display/audio state." -Sink $LogSink
        return $false
    }
    $st = Get-HardslateMatchState

    if (-not $WhatIf -and -not [bool](Get-SafeProp $st 'matchModeActive' $false)) {
        Write-HardslateLiteLog -Level INFO -Message "Daily Work Mode is already active." -Sink $LogSink
        return $true
    }

    Write-HardslateLiteLog -Level INFO -Message ("Restoring Daily Work Mode (WhatIf={0})..." -f $WhatIf) -Sink $LogSink

    $exitChanges         = New-Object System.Collections.Generic.List[object]
    $restoreLayoutFailed = $false
    $restoreLayoutRc     = 0
    $hadPartialFailure   = $false

    # 1. Power Scheme Restore
    $restoreGuid = ([string](Get-SafeProp $st 'previousPowerGuid' $script:BalancedPowerGuid)).Trim().Trim('{', '}').ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($restoreGuid)) { $restoreGuid = $script:BalancedPowerGuid }

    if ($WhatIf) {
        Write-HardslateLiteLog -Level DRYRUN -Message ("Would restore power scheme -> {0}" -f $restoreGuid) -Sink $LogSink
    } else {
        $curSch = ([string][HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()).Trim().ToLowerInvariant()
        if ($curSch -ne $restoreGuid) {
            $targetSch = if ([HardslateLiteNative.PowerInterop]::SchemeExists($restoreGuid)) { $restoreGuid } else { $script:BalancedPowerGuid }
            $swOk = [HardslateLiteNative.PowerInterop]::SetActiveScheme($targetSch)
            if ($swOk) {
                $exitChanges.Add([PSCustomObject]@{ Domain = "WORK POWER"; Target = "Active Power Scheme"; Before = $curSch; After = $targetSch; AutoRollback = $true })
                Write-HardslateLiteLog -Level OK -Message ("Restored Daily Work Power Scheme ({0})." -f $targetSch) -Sink $LogSink
            } else {
                $hadPartialFailure = $true
                Write-HardslateLiteLog -Level WARN -Message ("Could not restore Daily Work Power Scheme ({0})." -f $targetSch) -Sink $LogSink
            }
        } else {
            Write-HardslateLiteLog -Level OK -Message ("Restored Daily Work Power Scheme ({0})." -f $restoreGuid) -Sink $LogSink
        }
    }

    # 2. Display Topology OR SharedPrimary Refresh Rate Restore
    $didSwap   = [bool](Get-SafeProp $st 'didDisplaySwap' $false)
    $didRefChg = [bool](Get-SafeProp $st 'didRefreshChange' $false)
    $prevGdi   = [string](Get-SafeProp $st 'previousDisplayGdi' '')
    $prevHz    = [int](Get-SafeProp $st 'previousRefreshHz' 0)

    if ($didSwap) {
        $pc = [int](Get-SafeProp $st 'displayPathCount' 0)
        $mc = [int](Get-SafeProp $st 'displayModeCount' 0)
        $pb = [string](Get-SafeProp $st 'displayPathsBase64' '')
        $mb = [string](Get-SafeProp $st 'displayModesBase64' '')
        if ($pc -gt 0 -and -not [string]::IsNullOrWhiteSpace($pb)) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would restore {0}-path work display layout." -f $pc) -Sink $LogSink
            } else {
                $rc = -87
                try {
                    $rc = [int][HardslateLiteNative.DisplayInterop]::RestoreLayout($pc, $mc, $pb, $mb)
                } catch {
                    $rc = -87
                }
                if ($rc -eq 0) {
                    Start-Sleep -Milliseconds 350
                    $exitChanges.Add([PSCustomObject]@{ Domain = "WORK DISPLAY"; Target = "Display Layout"; Before = "Single Match Display"; After = ("Restored {0}-path layout" -f $pc); AutoRollback = $true })
                    Write-HardslateLiteLog -Level OK -Message ("Restored multi-monitor work layout (rc={0})." -f $rc) -Sink $LogSink
                } else {
                    $restoreLayoutFailed = $true
                    $restoreLayoutRc     = $rc
                    $hadPartialFailure   = $true
                    Write-HardslateLiteLog -Level WARN -Message ("Failed to restore multi-monitor work layout (RestoreLayout rc={0}). Preserving saved display layout in match-state.json so you can retry Work Desk once all monitors wake up." -f $rc) -Sink $LogSink
                }
            }
        }
    } elseif ($didRefChg -and -not [string]::IsNullOrWhiteSpace($prevGdi) -and $prevHz -gt 0) {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would restore display '{0}' refresh rate -> {1} Hz." -f $prevGdi, $prevHz) -Sink $LogSink
        } else {
            $curHzBefore = ""
            try {
                $curD = @([HardslateLiteNative.DisplayInterop]::GetDisplays($true)) | Where-Object { ([string]$_.GdiName).Equals($prevGdi, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
                if ($null -ne $curD -and [double]$curD.ActiveRefreshHz -gt 0.0) {
                    $curHzBefore = ("{0} Hz" -f [int][Math]::Round([double]$curD.ActiveRefreshHz))
                }
            } catch {}
            if ([string]::IsNullOrWhiteSpace($curHzBefore)) { $curHzBefore = "Match Refresh Rate" }

            $refRc = -1
            try {
                $refRc = [int][HardslateLiteNative.DisplayInterop]::SetDisplayRefreshHz($prevGdi, $prevHz)
            } catch {
                $refRc = -1
            }
            if ($refRc -eq 0) {
                $exitChanges.Add([PSCustomObject]@{
                    Domain       = "WORK DISPLAY"
                    Target       = ("Refresh Rate ({0})" -f $prevGdi)
                    Before       = $curHzBefore
                    After        = ("{0} Hz" -f $prevHz)
                    AutoRollback = $true
                })
                Write-HardslateLiteLog -Level OK -Message ("Restored display '{0}' refresh rate -> {1} Hz." -f $prevGdi, $prevHz) -Sink $LogSink
            } else {
                $hadPartialFailure = $true
                Write-HardslateLiteLog -Level WARN -Message ("Could not restore display '{0}' refresh rate to {1} Hz (rc={2})." -f $prevGdi, $prevHz, $refRc) -Sink $LogSink
            }
        }
    }

    # 3. Symmetrical Render + Capture Audio Roles & Format Rollback
    $prevRen     = [string](Get-SafeProp $st 'previousRenderId' '')
    $prevRenComm = [string](Get-SafeProp $st 'previousRenderCommId' $prevRen)
    $prevCap     = [string](Get-SafeProp $st 'previousCaptureId' '')
    $prevCapMult = [string](Get-SafeProp $st 'previousCaptureMultId' $prevCap)
    $savedAudioFmts = @(Get-SafeProp $st 'previousAudioFormats' @())

    $hasFencedProp = ($null -ne $st -and $null -ne $st.PSObject.Properties['fencedVoipNames'])
    $voipToRestore = @()
    if ($hasFencedProp) {
        $voipToRestore = @(Get-SafeProp $st 'fencedVoipNames' @() | ForEach-Object { ([string]$_).Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    } elseif ([bool](Get-SafeProp $st 'matchModeActive' $false)) {
        $voipToRestore = @("Discord")
    }

    if ($WhatIf) {
        if ($savedAudioFmts.Count -gt 0) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would restore {0} CoreAudio endpoint format(s)." -f $savedAudioFmts.Count) -Sink $LogSink
        }
        if ($voipToRestore.Count -gt 0) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would restore normal priority & all-CPU affinity on fenced VOIP app(s): {0}." -f ($voipToRestore -join ', ')) -Sink $LogSink
        }
        return $true
    }

    $liveEps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $liveById = @{}
    foreach ($lep in $liveEps) {
        if ($null -ne $lep -and -not [string]::IsNullOrWhiteSpace([string]$lep.Id)) {
            $liveById[([string]$lep.Id).ToLowerInvariant()] = $lep
        }
    }
    $curRenMultEp = ($liveEps | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultMultimedia } | Select-Object -First 1)
    $curRenCommEp = ($liveEps | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultCommunications } | Select-Object -First 1)
    $curCapMultEp = ($liveEps | Where-Object { $_.Flow -eq 'Capture' -and $_.IsDefaultMultimedia } | Select-Object -First 1)
    $curCapCommEp = ($liveEps | Where-Object { $_.Flow -eq 'Capture' -and $_.IsDefaultCommunications } | Select-Object -First 1)

    $roleRestores = @(
        @{ TargetId = $prevRen;     CurEp = $curRenMultEp; Roles = @(0, 1); Label = "Default Render Endpoint (Multimedia)" },
        @{ TargetId = $prevRenComm; CurEp = $curRenCommEp; Roles = @(2);    Label = "Default Render Endpoint (Communications)" },
        @{ TargetId = $prevCapMult; CurEp = $curCapMultEp; Roles = @(0, 1); Label = "Default Capture Endpoint (Multimedia)" },
        @{ TargetId = $prevCap;     CurEp = $curCapCommEp; Roles = @(2);    Label = "Default Capture Endpoint (Communications)" }
    )

    foreach ($rr in $roleRestores) {
        $tid = [string]$rr.TargetId
        if ([string]::IsNullOrWhiteSpace($tid)) { continue }
        $curEp = $rr.CurEp
        $curId = if ($null -ne $curEp) { [string]$curEp.Id } else { "" }
        if ($curId.Equals($tid, [System.StringComparison]::OrdinalIgnoreCase)) { continue }

        $tidKey = $tid.ToLowerInvariant()
        if (-not $liveById.ContainsKey($tidKey)) {
            Write-HardslateLiteLog -Level WARN -Message ("Saved {0} is currently disconnected; skipped default role restore." -f $rr.Label) -Sink $LogSink
            continue
        }
        $targetEp = $liveById[$tidKey]
        $anyRoleOk = $false
        foreach ($roleIdx in $rr.Roles) {
            $hrRole = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($tid, [int]$roleIdx)
            if ($hrRole -eq 0) { $anyRoleOk = $true }
        }
        if ($anyRoleOk) {
            $beforeName = if ($null -ne $curEp) { [string]$curEp.FriendlyName } else { "(none)" }
            $exitChanges.Add([PSCustomObject]@{
                Domain       = "WORK AUDIO"
                Target       = $rr.Label
                Before       = $beforeName
                After        = [string]$targetEp.FriendlyName
                AutoRollback = $true
            })
            Write-HardslateLiteLog -Level OK -Message ("Restored {0} -> '{1}'." -f $rr.Label, $targetEp.FriendlyName) -Sink $LogSink
        } else {
            $hadPartialFailure = $true
            Write-HardslateLiteLog -Level WARN -Message ("Could not restore {0} -> '{1}'." -f $rr.Label, $targetEp.FriendlyName) -Sink $LogSink
        }
    }

    foreach ($af in $savedAudioFmts) {
        $afId = [string](Get-SafeProp $af 'id' '')
        if ([string]::IsNullOrWhiteSpace($afId)) { continue }
        $afName          = [string](Get-SafeProp $af 'friendlyName' $afId)
        $afRate          = [int](Get-SafeProp $af 'sampleRateHz' 0)
        $afBits          = [int](Get-SafeProp $af 'bitsPerSample' 0)
        $afContainerBits = [int](Get-SafeProp $af 'containerBits' 0)
        $afFx            = [int](Get-SafeProp $af 'disableSysFx' -1)

        $idKey = $afId.ToLowerInvariant()
        if (-not $liveById.ContainsKey($idKey)) {
            Write-HardslateLiteLog -Level WARN -Message ("Saved CoreAudio endpoint '{0}' is currently disconnected; skipped format restore." -f $afName) -Sink $LogSink
            continue
        }
        $liveEp = $liveById[$idKey]

        $sameRate = ($afRate -le 0) -or ([int]$liveEp.SampleRateHz -eq $afRate)
        $sameBits = ($afBits -le 0) -or ([int]$liveEp.BitsPerSample -eq $afBits)
        $sameCont = ($afContainerBits -le 0) -or ([int]$liveEp.ContainerBits -eq $afContainerBits)
        $sameFx   = if ($afFx -lt 0) { ([int]$liveEp.DisableSysFx -le 0) } else { ([int]$liveEp.DisableSysFx -eq $afFx) }
        if ($sameRate -and $sameBits -and $sameCont -and $sameFx) { continue }

        $beforeFmt    = "{0}Hz/{1}bit SysFxOff={2}" -f $liveEp.SampleRateHz, $liveEp.BitsPerSample, ($liveEp.DisableSysFx -eq 1)
        $afterFxLabel = if ($afFx -eq 1) { "True" } elseif ($afFx -eq 0) { "False" } else { "Default" }
        $afterFmt     = "{0}Hz/{1}bit SysFxOff={2}" -f $afRate, $afBits, $afterFxLabel

        $restOk = $false
        try {
            $restOk = [bool][HardslateLiteNative.CoreAudioInterop]::RestoreEndpointFormatAndSysFx($afId, $afRate, $afBits, $afContainerBits, $afFx)
        } catch {
            $restOk = $false
        }
        if ($restOk) {
            $exitChanges.Add([PSCustomObject]@{
                Domain       = "WORK AUDIO"
                Target       = ("Audio Format: {0}" -f $afName)
                Before       = $beforeFmt
                After        = $afterFmt
                AutoRollback = $true
            })
            Write-HardslateLiteLog -Level OK -Message ("Restored CoreAudio format on '{0}' -> {1}." -f $afName, $afterFmt) -Sink $LogSink
        } else {
            $hadPartialFailure = $true
            Write-HardslateLiteLog -Level WARN -Message ("Could not restore CoreAudio format on '{0}' -> {1}." -f $afName, $afterFmt) -Sink $LogSink
        }
    }

    # 4. Restore normal priority & all-CPU affinity ONLY on VOIP processes that were actually fenced
    if ($voipToRestore.Count -gt 0) {
        $nProcs  = [Environment]::ProcessorCount
        $allMask = if ($nProcs -ge 64) { [uint64]::MaxValue } else { (([uint64]1 -shl $nProcs) - [uint64]1) }
        $allPtr  = ConvertTo-SignedAffinityIntPtr -Mask $allMask
        foreach ($vn in $voipToRestore) {
            $vProcs = @(Get-Process -Name $vn -ErrorAction SilentlyContinue)
            if ($vProcs.Count -eq 0) { continue }
            $restoredCount = 0
            foreach ($vp in $vProcs) {
                $didRestore = $false
                try {
                    $vp.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::Normal
                    $didRestore = $true
                } catch {}
                try {
                    $vp.ProcessorAffinity = $allPtr
                    $didRestore = $true
                } catch {}
                if ($didRestore) { $restoredCount++ }
            }
            if ($restoredCount -gt 0) {
                $exitChanges.Add([PSCustomObject]@{
                    Domain       = "WORK VOIP"
                    Target       = ("{0} ({1} process(es))" -f $vn, $restoredCount)
                    Before       = "BelowNormal / Fenced"
                    After        = "Normal / All CPUs"
                    AutoRollback = $true
                })
                Write-HardslateLiteLog -Level OK -Message ("Restored normal priority & affinity on {0} '{1}' process(es)." -f $restoredCount, $vn) -Sink $LogSink
            }
        }
    }

    # 5. Persist match-state.json non-destructively & write Change Receipt
    $paths = Get-HardslateBackupPaths
    $resolvedLatestSnap = Resolve-HardslateLatestSnapshotPath

    if ($restoreLayoutFailed) {
        $preservedState = [ordered]@{
            matchModeActive        = $true
            armedUtc               = [string](Get-SafeProp $st 'armedUtc' '')
            previousPowerGuid      = [string](Get-SafeProp $st 'previousPowerGuid' $restoreGuid)
            didDisplaySwap         = [bool](Get-SafeProp $st 'didDisplaySwap' $false)
            displayPathCount       = [int](Get-SafeProp $st 'displayPathCount' 0)
            displayModeCount       = [int](Get-SafeProp $st 'displayModeCount' 0)
            displayPathsBase64     = [string](Get-SafeProp $st 'displayPathsBase64' '')
            displayModesBase64     = [string](Get-SafeProp $st 'displayModesBase64' '')
            didRefreshChange       = [bool](Get-SafeProp $st 'didRefreshChange' $false)
            previousDisplayGdi     = [string](Get-SafeProp $st 'previousDisplayGdi' '')
            previousRefreshHz      = [int](Get-SafeProp $st 'previousRefreshHz' 0)
            previousRenderId       = [string](Get-SafeProp $st 'previousRenderId' '')
            previousRenderCommId   = [string](Get-SafeProp $st 'previousRenderCommId' '')
            previousCaptureId      = [string](Get-SafeProp $st 'previousCaptureId' '')
            previousCaptureMultId  = [string](Get-SafeProp $st 'previousCaptureMultId' '')
            previousAudioFormats   = @($savedAudioFmts)
            fencedVoipNames        = @($voipToRestore)
            lastExitError          = ("RestoreLayout rc={0}" -f $restoreLayoutRc)
            lastExitAttemptUtc     = (Get-Date).ToUniversalTime().ToString("o")
        }
        Write-HardslateUtf8FileAtomic -Path (Get-HardslateMatchStatePath) -Content ($preservedState | ConvertTo-Json -Depth 6) -DisallowOverwrite $false
        $null = Write-HardslateChangeReceipt -Operation "RESTORE WORK DESK (PARTIAL)" -Changes $exitChanges.ToArray() -SnapshotPath $resolvedLatestSnap -GoldenSnapshotPath $paths.GoldenSnapshotPath -LogSink $LogSink
        Write-HardslateLiteLog -Level WARN -Message ("Work Desk restore incomplete (RestoreLayout rc={0}). Original display layout preserved in match-state.json; wake all monitors and retry Work Desk." -f $restoreLayoutRc) -Sink $LogSink
        return $false
    }

    $cleanState = [ordered]@{
        matchModeActive = $false
        exitedUtc       = (Get-Date).ToUniversalTime().ToString("o")
    }
    Write-HardslateUtf8FileAtomic -Path (Get-HardslateMatchStatePath) -Content ($cleanState | ConvertTo-Json -Depth 3) -DisallowOverwrite $false
    $opLabel = if ($hadPartialFailure) { "RESTORE WORK DESK (PARTIAL)" } else { "RESTORE WORK DESK" }
    $null = Write-HardslateChangeReceipt -Operation $opLabel -Changes $exitChanges.ToArray() -SnapshotPath $resolvedLatestSnap -GoldenSnapshotPath $paths.GoldenSnapshotPath -LogSink $LogSink
    if ($hadPartialFailure) {
        Write-HardslateLiteLog -Level WARN -Message "DAILY WORK MODE RESTORED WITH WARNINGS." -Sink $LogSink
        return $false
    }
    Write-HardslateLiteLog -Level OK -Message "DAILY WORK MODE RESTORED." -Sink $LogSink
    return $true
}

function Invoke-HardslateToggleMatchMode {
    param(
        [object]$Profile = $null,
        [scriptblock]$LogSink = $null
    )
    if (Test-HardslateCs2Running) {
        if ($null -eq $LogSink) {
            Write-HardslateLiteLog -Level WARN -Message "Counter-Strike 2 (cs2.exe) is running - close CS2 before toggling Match Mode from the Desktop shortcut." -Sink $null
        } else {
            Write-HardslateLiteLog -Level WARN -Message "Counter-Strike 2 (cs2.exe) is running - close CS2 before toggling Match Mode display/audio state." -Sink $LogSink
        }
        return $false
    }
    $st = Get-HardslateMatchState
    if ([bool](Get-SafeProp $st 'matchModeActive' $false)) {
        return (Exit-HardslateMatchMode -WhatIf $false -LogSink $LogSink)
    } else {
        Enter-HardslateMatchMode -Profile $Profile -WhatIf $false -FenceVoip $true -CloseBrowsers $false -LogSink $LogSink
        return [bool](Get-SafeProp (Get-HardslateMatchState) 'matchModeActive' $false)
    }
}

function Install-HardslateDesktopShortcut {
    param(
        [string]$RunnerScriptPath,
        [scriptblock]$LogSink = $null
    )
    if ([string]::IsNullOrWhiteSpace($RunnerScriptPath) -or -not [System.IO.File]::Exists($RunnerScriptPath)) {
        throw "Cached runner script path is missing; cannot create Desktop shortcut."
    }
    $runnerInfo = New-Object System.IO.FileInfo($RunnerScriptPath)
    if ($runnerInfo.Length -lt 10000) {
        throw ("Cached runner script '{0}' is too small ({1} bytes; minimum 10000 bytes). Re-run full hardslate.ps1 before creating Desktop shortcuts." -f $RunnerScriptPath, $runnerInfo.Length)
    }
    $desk = [Environment]::GetFolderPath("Desktop")
    if ([string]::IsNullOrWhiteSpace($desk) -or -not [System.IO.Directory]::Exists($desk)) {
        throw "Desktop folder unavailable in current session."
    }

    $psExe = if ((-not [Environment]::Is64BitProcess) -and [Environment]::Is64BitOperatingSystem) {
        "$env:SystemRoot\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
    } else {
        "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    }

    $lnkToggle = [System.IO.Path]::Combine($desk, "HARDSLATE Match Mode Toggle.lnk")
    $lnkDeck   = [System.IO.Path]::Combine($desk, "HARDSLATE Deck.lnk")
    $wsh = New-Object -ComObject WScript.Shell
    try {
        $s1 = $wsh.CreateShortcut($lnkToggle)
        $s1.TargetPath = $psExe
        $s1.Arguments = ("-NoProfile -ExecutionPolicy Bypass -File `"{0}`" -ToggleMatchMode" -f $RunnerScriptPath)
        $s1.WorkingDirectory = [System.IO.Path]::GetDirectoryName($RunnerScriptPath)
        $s1.Description = "Toggle HARDSLATE between CS2 Match Mode and Daily Work Mode"
        $s1.IconLocation = "$env:SystemRoot\System32\shell32.dll,137"
        $s1.Save()

        $s2 = $wsh.CreateShortcut($lnkDeck)
        $s2.TargetPath = $psExe
        $s2.Arguments = ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"" -f $RunnerScriptPath)
        $s2.WorkingDirectory = [System.IO.Path]::GetDirectoryName($RunnerScriptPath)
        $s2.Description = "Open HARDSLATE Match Deck"
        $s2.IconLocation = "$env:SystemRoot\System32\shell32.dll,238"
        $s2.Save()
    } finally {
        try { $null = [System.Runtime.InteropServices.Marshal]::ReleaseComObject($wsh) } catch {}
    }

    Write-HardslateLiteLog -Level OK -Message ("Created Desktop shortcuts: '{0}' & '{1}'" -f $lnkToggle, $lnkDeck) -Sink $LogSink
    return @($lnkToggle, $lnkDeck)
}
