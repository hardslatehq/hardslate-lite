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

    # Fail-closed centralized pre-mutation snapshot gate before any live Match Mode mutation
    $snapCtx = $null
    if (-not $WhatIf) {
        $snapCtx = Invoke-HardslatePreMutationSnapshotGate -Profile $Profile -Reason "EnterMatchMode" -LogSink $LogSink
    }

    $cpuCfg  = Get-SafeProp $Profile 'cpu'
    $dispCfg = Get-SafeProp $Profile 'display'
    $audCfg  = Get-SafeProp $Profile 'audio'

    $topo    = [HardslateLiteNative.SiliconInterop]::QueryTopology()
    $cpuName = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "ProcessorNameString")).Trim()
    $cpuVen  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()
    $liveArch = Resolve-CpuArchitectureClass -Vendor $cpuVen -ModelName $cpuName -Topo $topo
    $archClass = [string](Get-SafeProp $cpuCfg 'architectureClass' $liveArch)

    Write-HardslateLiteLog -Level INFO -Message ("Arming Match Mode (Profile='{0}', Arch='{1}', WhatIf={2})..." -f (Get-SafeProp $Profile 'codename' 'AUTO'), $archClass, $WhatIf) -Sink $LogSink

    $matchChanges = New-Object System.Collections.Generic.List[object]
    $existingMatchState = Get-HardslateMatchState
    $alreadyArmed = [bool](Get-SafeProp $existingMatchState 'matchModeActive' $false)
    if ($alreadyArmed -and -not $WhatIf) {
        Write-HardslateLiteLog -Level INFO -Message "Match Mode already armed; preserving original Work Desk rollback snapshot." -Sink $LogSink
    }

    $curSchemeNow = ([string][HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()).Trim().ToLowerInvariant()
    $prevScheme = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousPowerGuid' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousPowerGuid' '')
    } else {
        $curSchemeNow
    }
    $dispSnap = $null
    if (-not $alreadyArmed) {
        try { $dispSnap = [HardslateLiteNative.DisplayInterop]::CaptureActiveLayout() } catch {}
    }

    $eps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $prevRenderMult  = ($eps | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultMultimedia } | Select-Object -First 1)
    $prevRenderComm  = ($eps | Where-Object { $_.Flow -eq 'Render' -and $_.IsDefaultCommunications } | Select-Object -First 1)
    $prevCaptureMult = ($eps | Where-Object { $_.Flow -eq 'Capture' -and $_.IsDefaultMultimedia } | Select-Object -First 1)
    $prevCaptureComm = ($eps | Where-Object { $_.Flow -eq 'Capture' -and ($_.IsDefaultCommunications -or $_.IsDefaultMultimedia) } | Select-Object -First 1)

    $savedPrevRenderId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousRenderId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousRenderId' '')
    } elseif ($null -ne $prevRenderMult) { $prevRenderMult.Id } else { "" }
    $savedPrevRenderCommId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousRenderCommId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousRenderCommId' '')
    } elseif ($null -ne $prevRenderComm) { $prevRenderComm.Id } else { $savedPrevRenderId }
    $savedPrevCaptureId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousCaptureId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousCaptureId' '')
    } elseif ($null -ne $prevCaptureComm) { $prevCaptureComm.Id } else { "" }
    $savedPrevCaptureMultId = if ($alreadyArmed -and -not [string]::IsNullOrWhiteSpace([string](Get-SafeProp $existingMatchState 'previousCaptureMultId' ''))) {
        [string](Get-SafeProp $existingMatchState 'previousCaptureMultId' '')
    } elseif ($null -ne $prevCaptureMult) { $prevCaptureMult.Id } else { $savedPrevCaptureId }

    # 1. Power Scheme Switch
    $useMatchPlan  = [bool](Get-SafeProp $cpuCfg 'useMatchPowerPlan' ($archClass -notin @('AmdSingleCcdX3d', 'AmdDualCcdX3d')))
    $matchPlanGuid = ([string](Get-SafeProp $cpuCfg 'matchPowerPlanGuid' $script:DefaultMatchPowerGuid)).ToLowerInvariant()
    if ($archClass -in @('AmdSingleCcdX3d', 'AmdDualCcdX3d')) {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message "Would lock Windows Balanced scheme for Ryzen X3D CPPC & V-Cache scheduler." -Sink $LogSink
        } else {
            if ($curSchemeNow -ne $script:BalancedPowerGuid) {
                $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($script:BalancedPowerGuid)
                $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH POWER"; Target = "Active Power Scheme"; Before = $curSchemeNow; After = ($script:BalancedPowerGuid + " (Balanced)"); AutoRollback = $true })
            }
            Write-HardslateLiteLog -Level OK -Message "Ryzen X3D CPPC Balanced scheme active." -Sink $LogSink
        }
    } elseif ($useMatchPlan) {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would switch active power scheme -> {0} (2us C1E Match Plan)." -f $matchPlanGuid) -Sink $LogSink
        } else {
            if ([HardslateLiteNative.PowerInterop]::SchemeExists($matchPlanGuid)) {
                if ($curSchemeNow -ne $matchPlanGuid) {
                    $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($matchPlanGuid)
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH POWER"; Target = "Active Power Scheme"; Before = $curSchemeNow; After = $matchPlanGuid; AutoRollback = $true })
                }
                Write-HardslateLiteLog -Level OK -Message ("Activated Match Power Scheme ({0})." -f $matchPlanGuid) -Sink $LogSink
            } else {
                Write-HardslateLiteLog -Level WARN -Message "Match Power Plan not provisioned yet; click 3. APPLY BASELINE once as Administrator." -Sink $LogSink
            }
        }
    }

    # 2. Display Routing & Refresh Rate Lock
    $dispMode   = [string](Get-SafeProp $dispCfg 'mode' 'SharedPrimary')
    $monMatch   = [string](Get-SafeProp $dispCfg 'matchMonitorMatch' '')
    $targetHz   = [int](Get-SafeProp $dispCfg 'targetRefreshHz' 144)
    $detachSec  = [bool](Get-SafeProp $dispCfg 'detachSecondariesInMatch' $false)
    $activeDisps = @([HardslateLiteNative.DisplayInterop]::GetDisplays($true))
    $didTopologySwap = $false

    if ($dispMode -eq 'DedicatedSwap' -or ($detachSec -and $activeDisps.Count -gt 1)) {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would switch to single Match monitor '{0}' @ {1} Hz." -f $monMatch, $targetHz) -Sink $LogSink
        } else {
            $rc = [HardslateLiteNative.DisplayInterop]::SwitchToSingleMonitor($monMatch, $targetHz)
            if ($rc -eq 0) {
                $didTopologySwap = $true
                Start-Sleep -Milliseconds 350
                $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH DISPLAY"; Target = ("Display Layout ({0})" -f $monMatch); Before = ("{0} active display(s)" -f $activeDisps.Count); After = ("Single display @ {0} Hz" -f $targetHz); AutoRollback = $true })
                Write-HardslateLiteLog -Level OK -Message ("Switched to single Match display '{0}' @ {1} Hz." -f $monMatch, $targetHz) -Sink $LogSink
            } else {
                Write-HardslateLiteLog -Level WARN -Message ("Single-monitor switch returned {0}; keeping current display topology." -f $rc) -Sink $LogSink
            }
        }
    } else {
        if ($WhatIf) {
            Write-HardslateLiteLog -Level DRYRUN -Message ("Would enforce {0} Hz on primary display '{1}'." -f $targetHz, $monMatch) -Sink $LogSink
        } else {
            $rc = [HardslateLiteNative.DisplayInterop]::EnforceRefreshRate($monMatch, $targetHz, 0, 0)
            if ($rc -eq 0) {
                Write-HardslateLiteLog -Level OK -Message ("Verified {0} Hz refresh rate on primary display." -f $targetHz) -Sink $LogSink
            } else {
                Write-HardslateLiteLog -Level WARN -Message ("Could not lock {0} Hz at current resolution on '{1}' (rc={2}); keeping active display mode." -f $targetHz, $monMatch, $rc) -Sink $LogSink
            }
        }
    }

    # 3. Symmetrical CoreAudio Render + Capture Lock
    $epsAfter = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $wantRate = [int](Get-SafeProp $audCfg 'sampleRateHz' 48000)
    $wantBits = [int](Get-SafeProp $audCfg 'preferredBits' 24)
    $renMatch = [string](Get-SafeProp $audCfg 'renderMatch' '')
    $capMatch = [string](Get-SafeProp $audCfg 'captureMatch' '')
    $audioMutatedList = New-Object System.Collections.Generic.List[object]

    if (-not [string]::IsNullOrWhiteSpace($renMatch)) {
        $renEp = $epsAfter | Where-Object { $_.Flow -eq 'Render' -and $_.FriendlyName -match [regex]::Escape($renMatch) } | Select-Object -First 1
        if ($null -ne $renEp) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would set default Render endpoint (all roles) -> '{0}' ({1}Hz)" -f $renEp.FriendlyName, $wantRate) -Sink $LogSink
            } else {
                $audioMutatedList.Add([ordered]@{ id = [string]$renEp.Id; friendlyName = [string]$renEp.FriendlyName; sampleRateHz = [int]$renEp.SampleRateHz; bitsPerSample = [int]$renEp.BitsPerSample; disableSysFx = [int]$renEp.DisableSysFx })
                $needRole = (-not $renEp.IsDefaultMultimedia) -or (-not $renEp.IsDefaultCommunications)
                $needFmt  = ([int]$renEp.SampleRateHz -ne $wantRate) -or ([int]$renEp.DisableSysFx -ne 1)
                if ($needRole) {
                    $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointAllRoles($renEp.Id)
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH AUDIO"; Target = "Default Render Endpoint"; Before = $(if ($null -ne $prevRenderMult) { $prevRenderMult.FriendlyName } else { "(unknown)" }); After = $renEp.FriendlyName; AutoRollback = $true })
                }
                if ($needFmt) {
                    $beforeAud = "{0}Hz/{1}bit SysFxOff={2}" -f $renEp.SampleRateHz, $renEp.BitsPerSample, ($renEp.DisableSysFx -eq 1)
                    $null = [HardslateLiteNative.CoreAudioInterop]::ConfigureEndpoint($renEp.Id, $wantRate, $wantBits, $true)
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH AUDIO"; Target = ("Render Format: {0}" -f $renEp.FriendlyName); Before = $beforeAud; After = ("{0}Hz/{1}bit SysFxOff=True" -f $wantRate, $wantBits); AutoRollback = $true })
                }
                Write-HardslateLiteLog -Level OK -Message ("Locked Match Render audio -> '{0}'" -f $renEp.FriendlyName) -Sink $LogSink
            }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($capMatch)) {
        $capEp = $epsAfter | Where-Object { $_.Flow -eq 'Capture' -and $_.FriendlyName -match [regex]::Escape($capMatch) } | Select-Object -First 1
        if ($null -ne $capEp) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would set default Capture endpoint (all roles) -> '{0}' ({1}Hz)" -f $capEp.FriendlyName, $wantRate) -Sink $LogSink
            } else {
                $audioMutatedList.Add([ordered]@{ id = [string]$capEp.Id; friendlyName = [string]$capEp.FriendlyName; sampleRateHz = [int]$capEp.SampleRateHz; bitsPerSample = [int]$capEp.BitsPerSample; disableSysFx = [int]$capEp.DisableSysFx })
                $needRole = (-not $capEp.IsDefaultMultimedia) -or (-not $capEp.IsDefaultCommunications)
                $needFmt  = ([int]$capEp.SampleRateHz -ne $wantRate) -or ([int]$capEp.DisableSysFx -ne 1)
                if ($needRole) {
                    $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointAllRoles($capEp.Id)
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH AUDIO"; Target = "Default Capture Endpoint"; Before = $(if ($null -ne $prevCaptureComm) { $prevCaptureComm.FriendlyName } else { "(unknown)" }); After = $capEp.FriendlyName; AutoRollback = $true })
                }
                if ($needFmt) {
                    $beforeCap = "{0}Hz/{1}bit SysFxOff={2}" -f $capEp.SampleRateHz, $capEp.BitsPerSample, ($capEp.DisableSysFx -eq 1)
                    $null = [HardslateLiteNative.CoreAudioInterop]::ConfigureEndpoint($capEp.Id, $wantRate, $wantBits, $true)
                    $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH AUDIO"; Target = ("Capture Format: {0}" -f $capEp.FriendlyName); Before = $beforeCap; After = ("{0}Hz/{1}bit SysFxOff=True" -f $wantRate, $wantBits); AutoRollback = $true })
                }
                Write-HardslateLiteLog -Level OK -Message ("Locked Match Capture mic -> '{0}'" -f $capEp.FriendlyName) -Sink $LogSink
            }
        }
    }

    # 4. Optional VOIP / Discord Background Core Fence (NEVER touches cs2.exe / steam.exe / FACEIT)
    if ($FenceVoip) {
        $voipHex = [string](Get-SafeProp $cpuCfg 'voipAffinityMaskHex' '')
        $voipMask = ConvertFrom-HexUInt64 -Hex $voipHex
        $discProcs = @(Get-Process -Name "Discord" -ErrorAction SilentlyContinue)
        if ($discProcs.Count -gt 0) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would fence {0} Discord process(es) to BelowNormal{1}." -f $discProcs.Count, $(if ($voipMask -gt 0) { " + Mask " + $voipHex } else { "" })) -Sink $LogSink
            } else {
                foreach ($dp in $discProcs) {
                    try {
                        $dp.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal
                        if ($voipMask -gt 0) { $dp.ProcessorAffinity = (ConvertTo-SignedAffinityIntPtr -Mask $voipMask) }
                    } catch {}
                }
                $matchChanges.Add([PSCustomObject]@{ Domain = "MATCH VOIP"; Target = ("Discord ({0} process(es))" -f $discProcs.Count); Before = "Normal / All CPUs"; After = ("BelowNormal" + $(if ($voipMask -gt 0) { " + Mask " + $voipHex } else { "" })); AutoRollback = $true })
                Write-HardslateLiteLog -Level OK -Message ("Fenced {0} Discord VOIP process(es) off primary CS2 render threads." -f $discProcs.Count) -Sink $LogSink
            }
        }
    }

    # 5. Optional Browser / Work App Trim
    if ($CloseBrowsers) {
        foreach ($bn in @("chrome", "msedge", "firefox", "brave", "opera", "Teams", "Slack")) {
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

    if (-not $WhatIf) {
        $saveDidSwap = if ($alreadyArmed) { [bool](Get-SafeProp $existingMatchState 'didDisplaySwap' $false) -or $didTopologySwap } else { $didTopologySwap }
        $savePathCnt = if ($alreadyArmed) { [int](Get-SafeProp $existingMatchState 'displayPathCount' 0) } elseif ($null -ne $dispSnap) { $dispSnap.PathCount } else { 0 }
        $saveModeCnt = if ($alreadyArmed) { [int](Get-SafeProp $existingMatchState 'displayModeCount' 0) } elseif ($null -ne $dispSnap) { $dispSnap.ModeCount } else { 0 }
        $savePathsB64 = if ($alreadyArmed) { [string](Get-SafeProp $existingMatchState 'displayPathsBase64' '') } elseif ($null -ne $dispSnap) { $dispSnap.PathsBase64 } else { "" }
        $saveModesB64 = if ($alreadyArmed) { [string](Get-SafeProp $existingMatchState 'displayModesBase64' '') } elseif ($null -ne $dispSnap) { $dispSnap.ModesBase64 } else { "" }
        $savePriorAudio = if ($alreadyArmed -and $null -ne (Get-SafeProp $existingMatchState 'previousAudioFormats')) {
            @(Get-SafeProp $existingMatchState 'previousAudioFormats' @())
        } else {
            $audioMutatedList.ToArray()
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
            previousRenderId       = $savedPrevRenderId
            previousRenderCommId   = $savedPrevRenderCommId
            previousCaptureId      = $savedPrevCaptureId
            previousCaptureMultId  = $savedPrevCaptureMultId
            previousAudioFormats   = $savePriorAudio
        }
        Write-HardslateUtf8FileAtomic -Path (Get-HardslateMatchStatePath) -Content ($saveObj | ConvertTo-Json -Depth 6) -DisallowOverwrite $false
        if ($null -ne $snapCtx) {
            $null = Write-HardslateChangeReceipt -Operation "ARM MATCH MODE" -Profile $Profile -Changes $matchChanges.ToArray() -SnapshotPath $snapCtx.SnapshotPath -GoldenSnapshotPath $snapCtx.GoldenSnapshotPath -LogSink $LogSink
        }
        Write-HardslateLiteLog -Level OK -Message "MATCH MODE ARMED." -Sink $LogSink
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
        return
    }
    $st = Get-HardslateMatchState

    if (-not $WhatIf -and -not [bool](Get-SafeProp $st 'matchModeActive' $false)) {
        Write-HardslateLiteLog -Level INFO -Message "Daily Work Mode is already active." -Sink $LogSink
        return
    }

    Write-HardslateLiteLog -Level INFO -Message ("Restoring Daily Work Mode (WhatIf={0})..." -f $WhatIf) -Sink $LogSink

    $exitChanges = New-Object System.Collections.Generic.List[object]
    $restoreGuid = [string](Get-SafeProp $st 'previousPowerGuid' $script:BalancedPowerGuid)
    if ([string]::IsNullOrWhiteSpace($restoreGuid)) { $restoreGuid = $script:BalancedPowerGuid }

    if ($WhatIf) {
        Write-HardslateLiteLog -Level DRYRUN -Message ("Would restore power scheme -> {0}" -f $restoreGuid) -Sink $LogSink
    } else {
        $curSch = ([string][HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()).Trim().ToLowerInvariant()
        if ($curSch -ne $restoreGuid.Trim().ToLowerInvariant()) {
            $null = [HardslateLiteNative.PowerInterop]::SetActiveScheme($restoreGuid)
            $exitChanges.Add([PSCustomObject]@{ Domain = "WORK POWER"; Target = "Active Power Scheme"; Before = $curSch; After = $restoreGuid; AutoRollback = $true })
        }
        Write-HardslateLiteLog -Level OK -Message ("Restored Daily Work Power Scheme ({0})." -f $restoreGuid) -Sink $LogSink
    }

    if ([bool](Get-SafeProp $st 'didDisplaySwap' $false)) {
        $pc = [int](Get-SafeProp $st 'displayPathCount' 0)
        $mc = [int](Get-SafeProp $st 'displayModeCount' 0)
        $pb = [string](Get-SafeProp $st 'displayPathsBase64' '')
        $mb = [string](Get-SafeProp $st 'displayModesBase64' '')
        if ($pc -gt 0 -and -not [string]::IsNullOrWhiteSpace($pb)) {
            if ($WhatIf) {
                Write-HardslateLiteLog -Level DRYRUN -Message ("Would restore {0}-path work display layout." -f $pc) -Sink $LogSink
            } else {
                $rc = [HardslateLiteNative.DisplayInterop]::RestoreLayout($pc, $mc, $pb, $mb)
                Start-Sleep -Milliseconds 350
                if ($rc -eq 0) {
                    $exitChanges.Add([PSCustomObject]@{ Domain = "WORK DISPLAY"; Target = "Display Layout"; Before = "Single Match Display"; After = ("Restored {0}-path layout" -f $pc); AutoRollback = $true })
                }
                Write-HardslateLiteLog -Level $(if ($rc -eq 0) { 'OK' } else { 'WARN' }) -Message ("Restored multi-monitor work layout (rc={0})." -f $rc) -Sink $LogSink
            }
        }
    }

    # Symmetrical Render + Capture Audio Roles & Format Rollback
    $prevRen     = [string](Get-SafeProp $st 'previousRenderId' '')
    $prevRenComm = [string](Get-SafeProp $st 'previousRenderCommId' $prevRen)
    $prevCap     = [string](Get-SafeProp $st 'previousCaptureId' '')
    $prevCapMult = [string](Get-SafeProp $st 'previousCaptureMultId' $prevCap)
    if (-not $WhatIf) {
        if (-not [string]::IsNullOrWhiteSpace($prevRen)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevRen, 0)
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevRen, 1)
        }
        if (-not [string]::IsNullOrWhiteSpace($prevRenComm)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevRenComm, 2)
        }
        if (-not [string]::IsNullOrWhiteSpace($prevCapMult)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevCapMult, 0)
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevCapMult, 1)
        }
        if (-not [string]::IsNullOrWhiteSpace($prevCap)) {
            $null = [HardslateLiteNative.CoreAudioInterop]::SetDefaultEndpointForRole($prevCap, 2)
        }

        foreach ($af in @(Get-SafeProp $st 'previousAudioFormats' @())) {
            $afId = [string](Get-SafeProp $af 'id' '')
            if ([string]::IsNullOrWhiteSpace($afId)) { continue }
            $afRate = [int](Get-SafeProp $af 'sampleRateHz' 0)
            $afBits = [int](Get-SafeProp $af 'bitsPerSample' 0)
            $afFx   = [int](Get-SafeProp $af 'disableSysFx' -1)
            $null = [HardslateLiteNative.CoreAudioInterop]::RestoreEndpointFormatAndSysFx($afId, $afRate, $afBits, $afFx)
        }

        # Restore normal affinity on any running Discord processes
        $n = [Environment]::ProcessorCount
        $allMask = if ($n -ge 64) { [uint64]::MaxValue } else { (([uint64]1 -shl $n) - [uint64]1) }
        foreach ($dp in @(Get-Process -Name "Discord" -ErrorAction SilentlyContinue)) {
            try {
                $dp.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::Normal
                $dp.ProcessorAffinity = (ConvertTo-SignedAffinityIntPtr -Mask $allMask)
            } catch {}
        }

        $cleanState = [ordered]@{
            matchModeActive = $false
            exitedUtc       = (Get-Date).ToUniversalTime().ToString("o")
        }
        Write-HardslateUtf8FileAtomic -Path (Get-HardslateMatchStatePath) -Content ($cleanState | ConvertTo-Json -Depth 3) -DisallowOverwrite $false
        $paths = Get-HardslateBackupPaths
        $null = Write-HardslateChangeReceipt -Operation "RESTORE WORK DESK" -Changes $exitChanges.ToArray() -SnapshotPath $paths.LatestPointerPath -GoldenSnapshotPath $paths.GoldenSnapshotPath -LogSink $LogSink
        Write-HardslateLiteLog -Level OK -Message "DAILY WORK MODE RESTORED." -Sink $LogSink
    }
}

function Invoke-HardslateToggleMatchMode {
    param(
        [object]$Profile = $null,
        [scriptblock]$LogSink = $null
    )
    $st = Get-HardslateMatchState
    if ([bool](Get-SafeProp $st 'matchModeActive' $false)) {
        Exit-HardslateMatchMode -WhatIf $false -LogSink $LogSink
    } else {
        Enter-HardslateMatchMode -Profile $Profile -WhatIf $false -FenceVoip $true -CloseBrowsers $false -LogSink $LogSink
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
    $desk = [Environment]::GetFolderPath("Desktop")
    if ([string]::IsNullOrWhiteSpace($desk) -or -not [System.IO.Directory]::Exists($desk)) {
        throw "Desktop folder unavailable in current session."
    }

    $psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $wsh = New-Object -ComObject WScript.Shell

    $lnkToggle = [System.IO.Path]::Combine($desk, "HARDSLATE Match Mode Toggle.lnk")
    $s1 = $wsh.CreateShortcut($lnkToggle)
    $s1.TargetPath = $psExe
    $s1.Arguments = ("-NoProfile -ExecutionPolicy Bypass -File `"{0}`" -ToggleMatchMode" -f $RunnerScriptPath)
    $s1.WorkingDirectory = [System.IO.Path]::GetDirectoryName($RunnerScriptPath)
    $s1.Description = "Toggle HARDSLATE between CS2 Match Mode and Daily Work Mode"
    $s1.IconLocation = "$env:SystemRoot\System32\shell32.dll,137"
    $s1.Save()

    $lnkDeck = [System.IO.Path]::Combine($desk, "HARDSLATE Deck.lnk")
    $s2 = $wsh.CreateShortcut($lnkDeck)
    $s2.TargetPath = $psExe
    $s2.Arguments = ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"" -f $RunnerScriptPath)
    $s2.WorkingDirectory = [System.IO.Path]::GetDirectoryName($RunnerScriptPath)
    $s2.Description = "Open HARDSLATE Match Deck"
    $s2.IconLocation = "$env:SystemRoot\System32\shell32.dll,238"
    $s2.Save()

    Write-HardslateLiteLog -Level OK -Message ("Created Desktop shortcuts: '{0}' & '{1}'" -f $lnkToggle, $lnkDeck) -Sink $LogSink
    return @($lnkToggle, $lnkDeck)
}
