# ============================================================================
# HARDSLATE // MODULE 02: 100% READ-ONLY HARDWARE & TOPOLOGY INTAKE ENGINE
# Zero System Mutations | Anonymized PII by Default | Multi-Drive VDF Discovery
# ============================================================================

function Get-IntakeSafeProp {
    param($Obj, [string]$Name, $Default = $null)
    if ($null -eq $Obj) { return $Default }
    if ($Obj -is [System.Collections.IDictionary]) {
        if ($Obj.Contains($Name)) {
            $val = $Obj[$Name]
            if ($null -ne $val) { return $val }
        }
        return $Default
    }
    $p = $Obj.PSObject.Properties[$Name]
    if ($null -ne $p -and $null -ne $p.Value) { return $p.Value }
    return $Default
}

function Get-VdfBalancedBlocks {
    param(
        [string]$RawText,
        [string]$HeaderPattern
    )
    $results = New-Object System.Collections.Generic.List[object]
    if ([string]::IsNullOrEmpty($RawText) -or [string]::IsNullOrEmpty($HeaderPattern)) {
        return $results.ToArray()
    }
    $hdrMatches = [regex]::Matches($RawText, $HeaderPattern)
    foreach ($hm in $hdrMatches) {
        $openIdx = $hm.Index + $hm.Length - 1
        if ($openIdx -lt 0 -or $openIdx -ge $RawText.Length -or $RawText[$openIdx] -ne '{') { continue }
        $depth = 0
        $inQuotes = $false
        $escaped = $false
        $closeIdx = -1
        for ($j = $openIdx; $j -lt $RawText.Length; $j++) {
            $ch = $RawText[$j]
            if ($inQuotes) {
                if ($escaped) {
                    $escaped = $false
                } elseif ($ch -eq '\') {
                    $escaped = $true
                } elseif ($ch -eq '"') {
                    $inQuotes = $false
                }
            } else {
                if ($ch -eq '"') {
                    $inQuotes = $true
                } elseif ($ch -eq '{') {
                    $depth++
                } elseif ($ch -eq '}') {
                    $depth--
                    if ($depth -eq 0) {
                        $closeIdx = $j
                        break
                    }
                }
            }
        }
        if ($closeIdx -gt $openIdx) {
            $results.Add([PSCustomObject]@{
                Match = $hm
                Body  = $RawText.Substring($openIdx, $closeIdx - $openIdx + 1)
            })
        }
    }
    return $results.ToArray()
}

function Get-CpuMicrocodeHex {
    $raw = Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "Update Revision"
    if ($null -eq $raw) {
        $raw = Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "Previous Update Revision"
    }
    if ($null -ne $raw) {
        try {
            $bytes = [byte[]]@($raw)
            if ($bytes.Length -ge 8) {
                $hi = [BitConverter]::ToUInt32($bytes, 4)
                $lo = [BitConverter]::ToUInt32($bytes, 0)
                $rev = if ($hi -ne 0) { $hi } else { $lo }
                if ($rev -ne 0) { return ("0x{0:X}" -f $rev) }
            } elseif ($bytes.Length -ge 4) {
                $rev = [BitConverter]::ToUInt32($bytes, 0)
                if ($rev -ne 0) { return ("0x{0:X}" -f $rev) }
            }
        } catch {}
    }
    return "Unknown"
}

function Resolve-CpuArchitectureClass {
    param(
        [string]$Vendor,
        [string]$ModelName,
        [object]$Topo
    )
    $isIntel = ($Vendor -match 'Intel')
    $isAmd   = ($Vendor -match 'AMD')
    $hasX3d  = ($ModelName -match 'X3D') -or ($null -ne $Topo -and [int]$Topo.MaxL3GroupMiB -ge 64 -and $isAmd)

    if ($isIntel) {
        if (($null -ne $Topo -and [bool]$Topo.IsHybrid) -or ($ModelName -match '(1[2-4]\d{3}|Core.*Ultra)')) {
            return "IntelHybrid"
        }
        return "IntelStandard"
    }
    if ($isAmd) {
        if ($hasX3d) {
            $multiCcd = ($null -ne $Topo -and ([int]$Topo.L3GroupCount -ge 2 -or [int]$Topo.PhysicalCores -gt 8)) -or ($ModelName -match '(7900|7950|9900|9950)X3D')
            if ($multiCcd) { return "AmdDualCcdX3d" }
            return "AmdSingleCcdX3d"
        }
        return "AmdStandard"
    }
    return "GenericX64"
}

function Resolve-SteamAndCs2Discovery {
    $steamRoot = [string](Get-HardslateRegValue -Path "HKCU:\Software\Valve\Steam" -Name "SteamPath")
    if ([string]::IsNullOrWhiteSpace($steamRoot)) {
        $steamRoot = [string](Get-HardslateRegValue -Path "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam" -Name "InstallPath")
    }
    if ([string]::IsNullOrWhiteSpace($steamRoot) -and [System.IO.Directory]::Exists("C:\Program Files (x86)\Steam")) {
        $steamRoot = "C:\Program Files (x86)\Steam"
    }
    if (-not [string]::IsNullOrWhiteSpace($steamRoot)) {
        $steamRoot = $steamRoot.Replace('/', '\').TrimEnd('\')
    }

    $libraries = New-Object System.Collections.Generic.List[string]
    $cs2InstallDir = ""
    $activeAccountId = ""

    if (-not [string]::IsNullOrWhiteSpace($steamRoot) -and [System.IO.Directory]::Exists($steamRoot)) {
        $libraries.Add($steamRoot)
        $libVdf = [System.IO.Path]::Combine($steamRoot, "steamapps", "libraryfolders.vdf")
        if ([System.IO.File]::Exists($libVdf)) {
            $rawLib = Read-HardslateUtf8File -Path $libVdf
            $pathMatches = [regex]::Matches($rawLib, '"path"\s+"([^"]+)"')
            foreach ($m in $pathMatches) {
                $p = $m.Groups[1].Value.Replace('\\', '\').TrimEnd('\')
                if (-not [string]::IsNullOrWhiteSpace($p) -and -not $libraries.Contains($p)) {
                    $libraries.Add($p)
                }
            }

            # Prefer library block explicitly containing app "730"
            $blocks = [regex]::Split($rawLib, '(?m)^\s*"\d+"\s*$')
            foreach ($blk in $blocks) {
                if ($blk -match '"730"\s+"\d+"' -and $blk -match '"path"\s+"([^"]+)"') {
                    $candRoot = $Matches[1].Replace('\\', '\').TrimEnd('\')
                    $candCs2 = [System.IO.Path]::Combine($candRoot, "steamapps", "common", "Counter-Strike Global Offensive")
                    if ([System.IO.Directory]::Exists($candCs2)) {
                        $cs2InstallDir = $candCs2
                        break
                    }
                }
            }
        }

        if ([string]::IsNullOrWhiteSpace($cs2InstallDir)) {
            foreach ($lib in $libraries) {
                $cand = [System.IO.Path]::Combine($lib, "steamapps", "common", "Counter-Strike Global Offensive")
                if ([System.IO.Directory]::Exists($cand)) {
                    $cs2InstallDir = $cand
                    break
                }
            }
        }

        # Resolve MostRecent Steam user from loginusers.vdf -> SteamID3 = (SteamID64 - 0x0110000100000000)
        $loginVdf = [System.IO.Path]::Combine($steamRoot, "config", "loginusers.vdf")
        if ([System.IO.File]::Exists($loginVdf)) {
            $rawLogin = Read-HardslateUtf8File -Path $loginVdf
            $userBlocks = @(Get-VdfBalancedBlocks -RawText $rawLogin -HeaderPattern '"(7656\d{13})"\s*\{')
            foreach ($ub in $userBlocks) {
                $sid64Str = $ub.Match.Groups[1].Value
                $body = $ub.Body
                if ($body -match '(?mi)(?:^|[ \t{])"MostRecent"\s+"1"') {
                    try {
                        $sid64 = [uint64]::Parse($sid64Str)
                        $sid3  = $sid64 - [uint64]0x0110000100000000
                        $candUd = [System.IO.Path]::Combine($steamRoot, "userdata", $sid3.ToString())
                        if ([System.IO.Directory]::Exists($candUd)) {
                            $activeAccountId = $sid3.ToString()
                            break
                        }
                    } catch {}
                }
            }
        }

        # Fallback: most recently modified userdata/<id>/730 folder
        if ([string]::IsNullOrWhiteSpace($activeAccountId)) {
            $udRoot = [System.IO.Path]::Combine($steamRoot, "userdata")
            if ([System.IO.Directory]::Exists($udRoot)) {
                $dirs = @(Get-ChildItem -LiteralPath $udRoot -Directory -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -match '^\d+$' -and $_.Name -ne '0' })
                $with730 = @($dirs | Where-Object { [System.IO.Directory]::Exists([System.IO.Path]::Combine($_.FullName, "730")) } |
                    Sort-Object LastWriteTimeUtc -Descending)
                if ($with730.Count -gt 0) {
                    $activeAccountId = $with730[0].Name
                } elseif ($dirs.Count -gt 0) {
                    $activeAccountId = ($dirs | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1).Name
                }
            }
        }
    }

    $cfgDir = if (-not [string]::IsNullOrWhiteSpace($cs2InstallDir)) { [System.IO.Path]::Combine($cs2InstallDir, "game", "csgo", "cfg") } else { "" }
    $autoexecPath = if (-not [string]::IsNullOrWhiteSpace($cfgDir)) { [System.IO.Path]::Combine($cfgDir, "autoexec.cfg") } else { "" }
    $prefsPath    = if (-not [string]::IsNullOrWhiteSpace($cfgDir)) { [System.IO.Path]::Combine($cfgDir, "hardslate_prefs.cfg") } else { "" }
    $userdata730  = if (-not [string]::IsNullOrWhiteSpace($steamRoot) -and -not [string]::IsNullOrWhiteSpace($activeAccountId)) {
        [System.IO.Path]::Combine($steamRoot, "userdata", $activeAccountId, "730", "local", "cfg")
    } else { "" }
    $videoTxtPath       = if (-not [string]::IsNullOrWhiteSpace($userdata730)) { [System.IO.Path]::Combine($userdata730, "cs2_video.txt") } else { "" }
    $machineConvarsVcfg = if (-not [string]::IsNullOrWhiteSpace($userdata730)) { [System.IO.Path]::Combine($userdata730, "cs2_machine_convars.vcfg") } else { "" }
    $userConvarsVcfg    = if (-not [string]::IsNullOrWhiteSpace($userdata730)) { [System.IO.Path]::Combine($userdata730, "cs2_user_convars_0_slot0.vcfg") } else { "" }
    $userKeysVcfg       = if (-not [string]::IsNullOrWhiteSpace($userdata730)) { [System.IO.Path]::Combine($userdata730, "cs2_user_keys_0_slot0.vcfg") } else { "" }
    $localConfigVdf = if (-not [string]::IsNullOrWhiteSpace($steamRoot) -and -not [string]::IsNullOrWhiteSpace($activeAccountId)) {
        [System.IO.Path]::Combine($steamRoot, "userdata", $activeAccountId, "config", "localconfig.vdf")
    } else { "" }

    return [PSCustomObject]@{
        SteamRoot              = $steamRoot
        Libraries              = $libraries.ToArray()
        Cs2InstallDir          = $cs2InstallDir
        Cs2CfgDir              = $cfgDir
        AutoexecPath           = $autoexecPath
        PrefsPath              = $prefsPath
        ActiveAccountId        = $activeAccountId
        Userdata730Cfg         = $userdata730
        VideoTxtPath           = $videoTxtPath
        MachineConvarsVcfgPath = $machineConvarsVcfg
        UserConvarsVcfgPath    = $userConvarsVcfg
        UserKeysVcfgPath       = $userKeysVcfg
        LocalConfigVdf         = $localConfigVdf
    }
}

function Parse-Cs2VideoSettings {
    param([string]$VideoTxtPath)
    $map = [ordered]@{}
    if ([string]::IsNullOrWhiteSpace($VideoTxtPath) -or -not [System.IO.File]::Exists($VideoTxtPath)) {
        return $map
    }
    $raw = Read-HardslateUtf8File -Path $VideoTxtPath
    $keysOfInterest = @(
        'setting.fullscreen', 'setting.nowindowborder', 'setting.fullscreen_min_on_focus_loss',
        'setting.defaultres', 'setting.defaultresheight', 'setting.refreshrate_numerator', 'setting.refreshrate_denominator',
        'setting.mat_vsync', 'setting.r_low_latency', 'setting.msaa_samples', 'setting.r_csgo_CMAA_enable',
        'setting.shaderquality', 'setting.r_texturefilteringquality', 'setting.SC_hdr_enabled_override',
        'setting.cpu_level', 'setting.gpu_mem_level', 'setting.prefer_performance_cores'
    )
    foreach ($k in $keysOfInterest) {
        $pat = '"' + [regex]::Escape($k) + '"\s+"([^"]*)"'
        if ($raw -match $pat) {
            $map[$k] = $Matches[1]
        }
    }
    return $map
}

function Parse-SteamCs2LaunchAndOverlay {
    param([string]$LocalConfigVdfPath)
    $out = [ordered]@{
        exists           = $false
        launchOptions    = ""
        overlayAppEnable = ""
        globalOverlay    = ""
    }
    if ([string]::IsNullOrWhiteSpace($LocalConfigVdfPath) -or -not [System.IO.File]::Exists($LocalConfigVdfPath)) {
        return $out
    }
    $out.exists = $true
    $raw = Read-HardslateUtf8File -Path $LocalConfigVdfPath
    # Scan every "730" block in localconfig.vdf using balanced brace extraction
    $appBlocks = @(Get-VdfBalancedBlocks -RawText $raw -HeaderPattern '"730"\s*\{')
    foreach ($ab in $appBlocks) {
        $blk = $ab.Body
        if ([string]::IsNullOrEmpty($out.launchOptions) -and $blk -match '(?mi)(?:^|[ \t{])"LaunchOptions"\s+"((?:[^"\\]|\\.)*)"') {
            $out.launchOptions = [regex]::Replace($Matches[1], '\\(["\\])', '$1')
        }
        if ([string]::IsNullOrEmpty($out.overlayAppEnable) -and $blk -match '(?mi)(?:^|[ \t{])"OverlayAppEnable"\s+"((?:[^"\\]|\\.)*)"') {
            $out.overlayAppEnable = $Matches[1]
        }
    }
    $sysBlocks = @(Get-VdfBalancedBlocks -RawText $raw -HeaderPattern '(?i)"system"\s*\{')
    foreach ($sb in $sysBlocks) {
        if ([string]::IsNullOrEmpty($out.globalOverlay) -and $sb.Body -match '(?mi)(?:^|[ \t{])"EnableGameOverlay"\s+"((?:[^"\\]|\\.)*)"') {
            $out.globalOverlay = $Matches[1]
            break
        }
    }
    return $out
}

function Parse-ExistingCs2Cvars {
    param([string[]]$CandidateFiles)
    $cvars = [ordered]@{}
    $tracked = @(
        'sensitivity', 'zoom_sensitivity_ratio', 'volume', 'snd_mixahead', 'rate',
        'fps_max', 'fps_max_ui', 'cl_crosshairsize', 'cl_crosshair_length', 'cl_crosshairthickness',
        'cl_crosshairgap', 'cl_crosshaircolor', 'cl_crosshairdot', 'cl_crosshair_drawoutline',
        'cl_crosshairstyle', 'cl_crosshairalpha', 'engine_low_latency_sleep_after_client_tick',
        'r_fullscreen_gamma', 'speaker_config'
    )
    $hasMultiActionBind = $false
    foreach ($f in $CandidateFiles) {
        if ([string]::IsNullOrWhiteSpace($f) -or -not [System.IO.File]::Exists($f)) { continue }
        $isVcfg = $f.EndsWith(".vcfg", [System.StringComparison]::OrdinalIgnoreCase)
        $lines = [System.IO.File]::ReadAllLines($f, [System.Text.Encoding]::UTF8)
        foreach ($ln in $lines) {
            $trim = $ln.Trim()
            if ([string]::IsNullOrWhiteSpace($trim) -or $trim.StartsWith("//")) { continue }

            $segments = New-Object System.Collections.Generic.List[string]
            if ($isVcfg) {
                $segments.Add($trim)
            } else {
                $sb = New-Object System.Text.StringBuilder
                $inQ = $false
                for ($ci = 0; $ci -lt $trim.Length; $ci++) {
                    $c = $trim[$ci]
                    if ($c -eq '"') {
                        $inQ = -not $inQ
                        $null = $sb.Append($c)
                    } elseif (-not $inQ -and $c -eq '/' -and ($ci + 1) -lt $trim.Length -and $trim[$ci + 1] -eq '/') {
                        break
                    } elseif (-not $inQ -and $c -eq ';') {
                        $segText = $sb.ToString().Trim()
                        if (-not [string]::IsNullOrWhiteSpace($segText)) { $segments.Add($segText) }
                        $sb.Length = 0
                    } else {
                        $null = $sb.Append($c)
                    }
                }
                $lastSeg = $sb.ToString().Trim()
                if (-not [string]::IsNullOrWhiteSpace($lastSeg)) { $segments.Add($lastSeg) }
            }

            foreach ($seg in $segments) {
                if (-not $isVcfg -and $seg -match '(?i)^bind\s+\S+\s+"[^"]*;\s*[+-]?(jump|attack|throw)') {
                    $hasMultiActionBind = $true
                }
                foreach ($tk in $tracked) {
                    if ($seg -match ('(?i)^"?' + [regex]::Escape($tk) + '"?\s+"?([^"\s;/]+)"?')) {
                        $rawVal = $Matches[1].Trim()
                        # Strict non-PII allowlist: only numeric or boolean cvar values are ever captured
                        if ($rawVal -match '^(?i)(-?\d+(\.\d+)?|true|false)$') {
                            $normVal = $rawVal
                            if ($isVcfg -and $rawVal -match '^-?\d+\.\d+$') {
                                $dv = 0.0
                                if ([double]::TryParse($rawVal, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$dv)) {
                                    if ([Math]::Abs($dv) -lt 1e-9) { $dv = 0.0 }
                                    $normVal = $dv.ToString("0.######", [System.Globalization.CultureInfo]::InvariantCulture)
                                }
                            }
                            $cvars[$tk] = $normVal
                        }
                        break
                    }
                }
            }
        }
    }
    $cvars['_hasIllegalMultiActionJumpthrow'] = $hasMultiActionBind
    return $cvars
}

function Scan-NicClassRegistry {
    $adapters = New-Object System.Collections.Generic.List[object]
    $trackedKeys = @(
        '*EEE', 'EEELinkAdvertisement', 'AdvancedEEE', 'GreenEthernet', 'PowerSavingMode', 'ULPMode',
        'EnableGreenEthernet', 'GigaLite', 'ReduceSpeedOnPowerDown', '*FlowControl', '*InterruptModeration',
        'ITR', '*IdleRestriction', '*Uro', '*RscIPv4', '*RscIPv6', '*LsoV2IPv4', '*LsoV2IPv6',
        '*PMARPOffload', '*PMNSOffload', '*WakeOnMagicPacket', '*WakeOnPattern', '*RSS', '*NumRssQueues',
        '*TCPChecksumOffloadIPv4', '*UDPChecksumOffloadIPv4', 'PnPCapabilities'
    )

    $normGuid = {
        param([string]$Raw)
        if ([string]::IsNullOrWhiteSpace($Raw)) { return "" }
        $t = $Raw.Trim().ToUpperInvariant()
        if (-not $t.StartsWith("{")) { $t = "{" + $t }
        if (-not $t.EndsWith("}"))   { $t = $t + "}" }
        return $t
    }

    $liveByGuid = @{}
    $liveByPnp  = @{}
    try {
        $liveNics = @(Get-NetAdapter -Physical -ErrorAction Stop)
        foreach ($ln in $liveNics) {
            if ($null -eq $ln) { continue }
            $ifGuid = & $normGuid ([string](Get-IntakeSafeProp $ln 'InterfaceGuid' ''))
            if (-not [string]::IsNullOrWhiteSpace($ifGuid)) {
                $liveByGuid[$ifGuid] = $ln
            }
            $pnpId = ([string](Get-IntakeSafeProp $ln 'PnPDeviceID' '')).Trim().ToUpperInvariant()
            if (-not [string]::IsNullOrWhiteSpace($pnpId)) {
                $liveByPnp[$pnpId] = $ln
            }
        }
    } catch {}

    $classPath = "SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}"
    $baseKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($classPath, $false)
    if ($null -eq $baseKey) { return @() }

    $rawEntries = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($subName in @($baseKey.GetSubKeyNames())) {
            if ($subName -notmatch '^\d{4}$') { continue }
            $sk = $baseKey.OpenSubKey($subName, $false)
            if ($null -eq $sk) { continue }
            try {
                $desc = [string]$sk.GetValue("DriverDesc", "")
                $compId = [string]$sk.GetValue("MatchingDeviceId", "")
                if ([string]::IsNullOrWhiteSpace($desc)) { continue }
                if ($desc -match 'WAN Miniport|Virtual|Hyper-V|TAP-Windows|WireGuard|Tailscale|Loopback|Bluetooth') { continue }
                if ($compId -notmatch '^(?i)(pci\\|usb\\)') { continue }

                $netCfgId = & $normGuid ([string]$sk.GetValue("NetCfgInstanceId", ""))
                $props = [ordered]@{}
                $propKinds = [ordered]@{}
                $valNames = @($sk.GetValueNames())
                foreach ($tk in $trackedKeys) {
                    if ($valNames -contains $tk) {
                        $props[$tk] = [string]$sk.GetValue($tk)
                        try {
                            $propKinds[$tk] = $sk.GetValueKind($tk).ToString()
                        } catch {
                            $propKinds[$tk] = if ($tk -eq 'PnPCapabilities') { 'DWord' } else { 'String' }
                        }
                    }
                }

                $rawEntries.Add([PSCustomObject]@{
                    ClassIndex       = $subName
                    DriverDesc       = $desc
                    MatchingDeviceId = $compId
                    DriverVersion    = [string]$sk.GetValue("DriverVersion", "")
                    NetCfgInstanceId = $netCfgId
                    Props            = $props
                    PropKinds        = $propKinds
                    MatchedLive      = $null
                })
            } finally {
                $sk.Dispose()
            }
        }
    } finally {
        $baseKey.Dispose()
    }

    $claimedGuids = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $claimedPnps  = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    # Pass 1: Strict 1:1 NetCfgInstanceId == InterfaceGuid match so ghost class keys can never hijack live NICs
    foreach ($entry in $rawEntries) {
        if (-not [string]::IsNullOrWhiteSpace($entry.NetCfgInstanceId) -and
            $liveByGuid.ContainsKey($entry.NetCfgInstanceId) -and
            -not $claimedGuids.Contains($entry.NetCfgInstanceId)) {
            $liveObj = $liveByGuid[$entry.NetCfgInstanceId]
            $entry.MatchedLive = $liveObj
            $null = $claimedGuids.Add($entry.NetCfgInstanceId)
            $livePnp = ([string](Get-IntakeSafeProp $liveObj 'PnPDeviceID' '')).Trim().ToUpperInvariant()
            if (-not [string]::IsNullOrWhiteSpace($livePnp)) {
                $null = $claimedPnps.Add($livePnp)
            }
        }
    }

    # Pass 2: Fallback by MatchingDeviceId prefix ONLY when NetCfgInstanceId is absent AND live adapter is unclaimed
    foreach ($entry in $rawEntries) {
        if ($null -ne $entry.MatchedLive) { continue }
        if (-not [string]::IsNullOrWhiteSpace($entry.NetCfgInstanceId)) { continue }
        $compUpper = $entry.MatchingDeviceId.ToUpperInvariant()
        foreach ($kv in $liveByPnp.GetEnumerator()) {
            $candPnp  = $kv.Key
            $candLive = $kv.Value
            $candGuid = & $normGuid ([string](Get-IntakeSafeProp $candLive 'InterfaceGuid' ''))
            if ($claimedPnps.Contains($candPnp)) { continue }
            if (-not [string]::IsNullOrWhiteSpace($candGuid) -and $claimedGuids.Contains($candGuid)) { continue }
            if ($candPnp.StartsWith($compUpper)) {
                $entry.MatchedLive = $candLive
                $null = $claimedPnps.Add($candPnp)
                if (-not [string]::IsNullOrWhiteSpace($candGuid)) {
                    $null = $claimedGuids.Add($candGuid)
                }
                break
            }
        }
    }

    foreach ($entry in $rawEntries) {
        $matchedLive = $entry.MatchedLive
        $isWifi = ($entry.DriverDesc -match 'Wi-Fi|Wireless|802\.11|WLAN')
        $adapters.Add([ordered]@{
            classIndex        = $entry.ClassIndex
            driverDesc        = $entry.DriverDesc
            matchingDeviceId  = $entry.MatchingDeviceId
            driverVersion     = $entry.DriverVersion
            netCfgInstanceId  = $entry.NetCfgInstanceId
            isPresent         = ($null -ne $matchedLive)
            adapterName       = if ($null -ne $matchedLive) { [string](Get-IntakeSafeProp $matchedLive 'Name' '') } else { "" }
            linkStatus        = if ($null -ne $matchedLive) { [string](Get-IntakeSafeProp $matchedLive 'Status' 'Unknown') } else { "Unknown" }
            linkSpeed         = if ($null -ne $matchedLive) { [string](Get-IntakeSafeProp $matchedLive 'LinkSpeed' '') } else { "" }
            pnpInstanceId     = if ($null -ne $matchedLive) { [string](Get-IntakeSafeProp $matchedLive 'PnPDeviceID' '') } else { "" }
            isWireless        = $isWifi
            currentProperties = $entry.Props
            propertyKinds     = $entry.PropKinds
        })
    }
    return $adapters.ToArray()
}

function Scan-VirtualAudioSoftware {
    param([object[]]$Endpoints)
    $hits = New-Object System.Collections.Generic.List[string]
    $patterns = @(
        @{ Label = "SteelSeries Sonar Virtual DSP"; Regex = 'Sonar|SteelSeries GG' },
        @{ Label = "Nahimic Companion APO"; Regex = 'Nahimic' },
        @{ Label = "Voicemeeter Virtual Mixer"; Regex = 'Voicemeeter|VB-Audio' },
        @{ Label = "Logitech G HUB Surround APO"; Regex = 'lghub' },
        @{ Label = "HyperX NGENUITY Spatial APO"; Regex = 'NGENUITY' },
        @{ Label = "Razer Synapse / THX Spatial"; Regex = 'Razer.*THX|THX Spatial|RzSynapse' },
        @{ Label = "Corsair iCUE Audio APO"; Regex = 'iCUE' },
        @{ Label = "NVIDIA Broadcast Noise Removal"; Regex = 'NVIDIA Broadcast|RTX Voice' },
        @{ Label = "Dolby / DTS Spatial Sound"; Regex = 'Dolby Atmos|DTS Sound' }
    )

    foreach ($ep in $Endpoints) {
        foreach ($p in $patterns) {
            if ([string]$ep.FriendlyName -match $p.Regex -and -not $hits.Contains($p.Label)) {
                $hits.Add($p.Label)
            }
        }
    }

    try {
        $procs = @(Get-Process -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName)
        $joinedProcs = $procs -join " "
        foreach ($p in $patterns) {
            if ($joinedProcs -match $p.Regex -and -not $hits.Contains($p.Label)) {
                $hits.Add($p.Label)
            }
        }
    } catch {}

    return $hits.ToArray()
}

function Scan-BackgroundBloatSoftware {
    $hits = New-Object System.Collections.Generic.List[string]
    $patterns = @(
        @{ Label = "ASUS Armoury Crate";                Regex = 'ArmouryCrate|AsusCertService' },
        @{ Label = "Corsair iCUE";                      Regex = 'iCUE' },
        @{ Label = "MSI Center / Dragon Center";        Regex = 'MSI\.CentralServer|DragonCenter' },
        @{ Label = "NZXT CAM";                          Regex = 'NZXT CAM' },
        @{ Label = "Razer Synapse";                     Regex = 'RzSynapse|RazerAppEngine' },
        @{ Label = "Logitech G HUB";                    Regex = '^(?i)(?:lghub(?:_agent|_updater|_system_tray)?|logi_lamparray_service)$' },
        @{ Label = "Lian Li L-Connect";                 Regex = 'L-Connect' },
        @{ Label = "Overwolf";                          Regex = 'Overwolf' },
        @{ Label = "Medal.tv";                          Regex = 'Medal' },
        @{ Label = "RivaTuner / MSI Afterburner";       Regex = 'RTSS|MSIAfterburner' },
        @{ Label = "Wallpaper Engine";                  Regex = 'wallpaper32|wallpaper64' },
        @{ Label = "NVIDIA GeForce Experience Overlay"; Regex = 'NVIDIA Share|NVIDIA Overlay' },
        @{ Label = "SteelSeries Moments / Outplayed";   Regex = 'SteelSeriesMoments|Outplayed' }
    )

    try {
        $procs = @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.ProcessName })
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

function Get-HardslateLogitechGHubPosture {
    param(
        [AllowNull()][string[]]$ProcessNames = $null,
        [AllowNull()][string[]]$ServiceNames = $null,
        [AllowNull()][object[]]$UsbDevices = $null,
        [AllowNull()][object[]]$AudioEndpoints = $null,
        [AllowNull()][object]$SyntheticOverride = $null,
        [switch]$SkipLiveHostProbes
    )

    $ommUrl = "https://support.logi.com/hc/en-us/articles/360059641133"

    if ($null -ne $SyntheticOverride) {
        $sRun = @(Get-IntakeSafeProp $SyntheticOverride 'runningProcesses' @(Get-IntakeSafeProp $SyntheticOverride 'RunningProcesses' @()) |
            Where-Object { $null -ne $_ -and -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ })
        $sSvc = @(Get-IntakeSafeProp $SyntheticOverride 'activeServices' @(Get-IntakeSafeProp $SyntheticOverride 'ActiveServices' @()) |
            Where-Object { $null -ne $_ -and -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ })
        $sInst = [bool](Get-IntakeSafeProp $SyntheticOverride 'installed' (Get-IntakeSafeProp $SyntheticOverride 'Installed' $false))
        $sDet  = [bool](Get-IntakeSafeProp $SyntheticOverride 'detected' (Get-IntakeSafeProp $SyntheticOverride 'Detected' ($sInst -or $sRun.Count -gt 0 -or $sSvc.Count -gt 0)))
        $sMou  = [bool](Get-IntakeSafeProp $SyntheticOverride 'hasLogitechMouse' (Get-IntakeSafeProp $SyntheticOverride 'HasLogitechMouse' $false))
        $sAud  = [bool](Get-IntakeSafeProp $SyntheticOverride 'hasLogitechAudioDevice' (Get-IntakeSafeProp $SyntheticOverride 'HasLogitechAudioDevice' $false))
        return [PSCustomObject]@{
            Detected               = $sDet
            Installed              = $sInst
            RunningProcesses       = $sRun
            ActiveServices         = $sSvc
            HasLogitechMouse       = $sMou
            HasLogitechAudioDevice = $sAud
            UninstallExecutable    = ""
            UninstallArguments     = ""
            OmmSupportUrl          = $ommUrl
        }
    }

    $runningProcs   = New-Object System.Collections.Generic.List[string]
    $activeServices = New-Object System.Collections.Generic.List[string]
    $installed      = $false
    $uninstExe      = ""
    $uninstArgs     = ""
    $hasLogiMouse   = $false
    $hasLogiAudio   = $false

    $ghubProcRx = '^(?i)(?:lghub(?:_agent|_updater|_system_tray)?|logi_lamparray_service)$'
    try {
        $procs = if ($null -ne $ProcessNames) {
            @($ProcessNames)
        } elseif (-not $SkipLiveHostProbes) {
            @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.ProcessName })
        } else {
            @()
        }
        foreach ($pn in $procs) {
            if (-not [string]::IsNullOrWhiteSpace($pn) -and ($pn -match $ghubProcRx) -and (-not $runningProcs.Contains($pn))) {
                $runningProcs.Add($pn)
            }
        }
    } catch {}

    $ghubSvcTargets = @('LGHUBUpdaterService', 'logi_lamparray_service')
    try {
        if ($null -ne $ServiceNames) {
            foreach ($sn in @($ServiceNames)) {
                if (-not [string]::IsNullOrWhiteSpace($sn) -and ($ghubSvcTargets -contains $sn) -and (-not $activeServices.Contains($sn))) {
                    $activeServices.Add($sn)
                }
            }
        } elseif (-not $SkipLiveHostProbes) {
            foreach ($svcName in $ghubSvcTargets) {
                $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
                if ($null -ne $svc) {
                    $stStr = [string]$svc.Status
                    $startType = ""
                    try {
                        $rk = "HKLM:\SYSTEM\CurrentControlSet\Services\$svcName"
                        $svStart = Get-HardslateRegValue -Path $rk -Name "Start"
                        if ($null -ne $svStart) { $startType = [string]$svStart }
                    } catch {}
                    if ($stStr -eq 'Running' -or $startType -ne '4') {
                        $activeServices.Add(("{0} ({1})" -f $svcName, $stStr))
                    }
                }
            }
        }
    } catch {}

    if (-not $SkipLiveHostProbes) {
        $parseUninstallCmd = {
            param([string]$RawCmd)
            if ([string]::IsNullOrWhiteSpace($RawCmd)) { return @{ Exe = ""; Args = "" } }
            $trim = $RawCmd.Trim()
            if ($trim.StartsWith('"')) {
                $endQ = $trim.IndexOf('"', 1)
                if ($endQ -gt 1) {
                    return @{
                        Exe  = $trim.Substring(1, $endQ - 1).Trim()
                        Args = $trim.Substring($endQ + 1).Trim()
                    }
                }
            }
            if ($trim -match '^(?i)([a-z]:\\.+?\.exe)(?:\s+(.*))?$') {
                return @{
                    Exe  = $Matches[1].Trim()
                    Args = if ($Matches.Count -ge 3 -and $null -ne $Matches[2]) { $Matches[2].Trim() } else { "" }
                }
            }
            return @{ Exe = $trim; Args = "" }
        }

        $uninstRoots = @(
            "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
            "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall",
            "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall"
        )
        foreach ($ur in $uninstRoots) {
            if (-not (Test-Path -LiteralPath $ur)) { continue }
            try {
                foreach ($sk in @(Get-ChildItem -LiteralPath $ur -ErrorAction SilentlyContinue)) {
                    try {
                        $gp = Get-ItemProperty -LiteralPath $sk.PSPath -ErrorAction SilentlyContinue
                        if ($null -eq $gp) { continue }
                        $dn = [string](Get-IntakeSafeProp $gp 'DisplayName' '')
                        if ($dn -match '(?i)^Logitech\s+G\s*HUB(?:\b|$)') {
                            $installed = $true
                            $rawU = [string](Get-IntakeSafeProp $gp 'UninstallString' '')
                            if (-not [string]::IsNullOrWhiteSpace($rawU) -and [string]::IsNullOrWhiteSpace($uninstExe)) {
                                $parsed = & $parseUninstallCmd $rawU
                                if (-not [string]::IsNullOrWhiteSpace($parsed.Exe) -and [System.IO.File]::Exists($parsed.Exe)) {
                                    $uninstExe  = $parsed.Exe
                                    $uninstArgs = $parsed.Args
                                }
                            }
                        }
                    } catch {}
                }
            } catch {}
        }

        $pfDir = [Environment]::GetFolderPath('ProgramFiles')
        if (-not [string]::IsNullOrWhiteSpace($pfDir)) {
            $candUninst = [System.IO.Path]::Combine($pfDir, "LGHUB", "lghub_uninstaller.exe")
            $candMain   = [System.IO.Path]::Combine($pfDir, "LGHUB", "lghub.exe")
            if ([System.IO.File]::Exists($candUninst)) {
                $installed = $true
                if ([string]::IsNullOrWhiteSpace($uninstExe)) {
                    $uninstExe  = $candUninst
                    $uninstArgs = "--uninstall"
                }
            } elseif ([System.IO.File]::Exists($candMain)) {
                $installed = $true
            }
        }
    }

    foreach ($ud in @($UsbDevices)) {
        if ($null -eq $ud) { continue }
        $iid   = [string](Get-IntakeSafeProp $ud 'InstanceId' (Get-IntakeSafeProp $ud 'instanceId' ''))
        $dname = [string](Get-IntakeSafeProp $ud 'DisplayName' (Get-IntakeSafeProp $ud 'displayName' ''))
        $isLogiVid = ($iid -match '(?i)VID_046D')
        if (-not $isLogiVid -and $dname -notmatch '(?i)\bLogitech\b|LIGHTSPEED|SUPERLIGHT') { continue }
        $isMouseRole = [bool](Get-IntakeSafeProp $ud 'IsMouse' $false) -or [bool](Get-IntakeSafeProp $ud 'IsWirelessReceiver' $false)
        $isAudioRole = [bool](Get-IntakeSafeProp $ud 'IsAudio' $false)
        $rolesArr    = @(Get-IntakeSafeProp $ud 'roles' @())
        if ($rolesArr -contains 'Mouse' -or $rolesArr -contains 'WirelessReceiver') { $isMouseRole = $true }
        if ($rolesArr -contains 'Audio') { $isAudioRole = $true }
        if ($isMouseRole) { $hasLogiMouse = $true }
        if ($isAudioRole) { $hasLogiAudio = $true }
    }

    foreach ($ae in @($AudioEndpoints)) {
        if ($null -eq $ae) { continue }
        $aname = [string](Get-IntakeSafeProp $ae 'FriendlyName' (Get-IntakeSafeProp $ae 'friendlyName' ''))
        if ($aname -match '(?i)\b(?:Logitech|Blue\s*Yeti|Yeti\s*GX|G733|G435|G535|G935|G635|PRO\s*X\s*(?:2\s*)?(?:Wireless|LIGHTSPEED))\b') {
            $hasLogiAudio = $true
        }
    }

    $detected = ($installed -or $runningProcs.Count -gt 0 -or $activeServices.Count -gt 0)
    return [PSCustomObject]@{
        Detected               = [bool]$detected
        Installed              = [bool]$installed
        RunningProcesses       = $runningProcs.ToArray()
        ActiveServices         = $activeServices.ToArray()
        HasLogitechMouse       = [bool]$hasLogiMouse
        HasLogitechAudioDevice = [bool]$hasLogiAudio
        UninstallExecutable    = [string]$uninstExe
        UninstallArguments     = [string]$uninstArgs
        OmmSupportUrl          = $ommUrl
    }
}

function Test-GpuResizableBar {
    param([object]$Nvml, [object[]]$PciDevices)
    # Priority 1: NVML BAR1 aperture (NVIDIA)
    if ($null -ne $Nvml -and [bool](Get-IntakeSafeProp $Nvml 'Available' $false) -and [int](Get-IntakeSafeProp $Nvml 'Bar1TotalMiB' 0) -ge 512) {
        $bar1MiB = [int](Get-IntakeSafeProp $Nvml 'Bar1TotalMiB' 0)
        return [ordered]@{
            verified   = $true
            active     = ($bar1MiB -ge 2048)
            barSizeMiB = $bar1MiB
            source     = "NVML BAR1"
        }
    }

    # Priority 2: Zero-WMI CfgMgr32 PCIe BAR aperture from primary Display GPU
    if ($null -ne $PciDevices) {
        $gpuPci = @($PciDevices | Where-Object {
            $null -ne $_ -and [string](Get-IntakeSafeProp $_ 'DeviceClass' (Get-IntakeSafeProp $_ 'deviceClass' '')) -eq 'Display'
        })
        $primaryGpuPci = $gpuPci | Where-Object {
            $iid = [string](Get-IntakeSafeProp $_ 'InstanceId' (Get-IntakeSafeProp $_ 'instanceId' ''))
            $fn  = [string](Get-IntakeSafeProp $_ 'FriendlyName' (Get-IntakeSafeProp $_ 'friendlyName' ''))
            ($iid -match 'VEN_10DE|VEN_1002') -and ($fn -notmatch 'Radeon\(TM\) Graphics$')
        } | Select-Object -First 1
        if ($null -eq $primaryGpuPci) {
            $primaryGpuPci = $gpuPci | Where-Object {
                $iid = [string](Get-IntakeSafeProp $_ 'InstanceId' (Get-IntakeSafeProp $_ 'instanceId' ''))
                $fn  = [string](Get-IntakeSafeProp $_ 'FriendlyName' (Get-IntakeSafeProp $_ 'friendlyName' ''))
                ($iid -match 'VEN_8086') -and ($fn -match '(?i)Arc')
            } | Select-Object -First 1
        }
        if ($null -eq $primaryGpuPci) {
            $primaryGpuPci = $gpuPci | Select-Object -First 1
        }
        if ($null -ne $primaryGpuPci) {
            $cfgBarMiB = [int](Get-IntakeSafeProp $primaryGpuPci 'MaxBarMiB' (Get-IntakeSafeProp $primaryGpuPci 'maxBarMiB' 0))
            if ($cfgBarMiB -gt 0) {
                return [ordered]@{
                    verified   = $true
                    active     = ($cfgBarMiB -ge 2048)
                    barSizeMiB = $cfgBarMiB
                    source     = "CfgMgr32 PCIe BAR"
                }
            }
        }
    }

    # Priority 3: Vendor-agnostic Win32_DeviceMemoryAddress fallback if neither NVML nor CfgMgr32 MaxBarMiB is available
    try {
        $memRanges = @(Get-CimInstance -ClassName Win32_DeviceMemoryAddress -ErrorAction Stop)
        $maxSpanMiB = 0
        foreach ($mr in $memRanges) {
            if ($null -ne $mr.StartingAddress -and $null -ne $mr.EndingAddress) {
                $spanBytes = ([uint64]$mr.EndingAddress - [uint64]$mr.StartingAddress + [uint64]1)
                $spanMiB = $spanBytes / (1024.0 * 1024.0)
                $isPow2 = ($spanBytes -gt 0) -and (($spanBytes -band ($spanBytes - [uint64]1)) -eq 0)
                if ($isPow2 -and $spanMiB -gt $maxSpanMiB -and $spanMiB -le 65536) {
                    $maxSpanMiB = [int][Math]::Round($spanMiB)
                }
            }
        }
        if ($maxSpanMiB -gt 0) {
            return [ordered]@{
                verified   = $true
                active     = ($maxSpanMiB -ge 2048)
                barSizeMiB = $maxSpanMiB
                source     = "Win32_DeviceMemoryAddress (SystemMMIO)"
            }
        }
    } catch {}

    return [ordered]@{
        verified   = $false
        active     = $false
        barSizeMiB = 0
        source     = "Unavailable"
    }
}

function Resolve-DimmChannelEstimate {
    param([AllowNull()][object[]]$Dimms = @())
    if ($null -eq $Dimms) { return 0 }
    $list = @($Dimms | Where-Object { $null -ne $_ })
    if ($list.Count -eq 0) { return 0 }
    if ($list.Count -eq 1) { return 1 }

    $channels = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $controllers = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($d in $list) {
        $loc = ""
        $bank = ""
        if ($d -is [System.Collections.IDictionary]) {
            foreach ($k in $d.Keys) {
                if ([string]$k -ieq 'deviceLocator') { $loc = [string]$d[$k] }
                elseif ([string]$k -ieq 'bankLabel') { $bank = [string]$d[$k] }
            }
        } else {
            foreach ($p in $d.PSObject.Properties) {
                if ($p.Name -ieq 'deviceLocator' -and $null -ne $p.Value) { $loc = [string]$p.Value }
                elseif ($p.Name -ieq 'bankLabel' -and $null -ne $p.Value) { $bank = [string]$p.Value }
            }
        }

        $combined = ("{0} {1}" -f $loc, $bank).Trim()
        if ([string]::IsNullOrWhiteSpace($combined)) { continue }

        if ($combined -match '(?i)(?:^|[^a-z0-9])(?:DIMM[_ -]?A\d*|CHANNEL[_ -]?A\d*|CH[_ -]?A\d*|A[12])(?:$|[^a-z0-9])') {
            $null = $channels.Add("A")
        }
        if ($combined -match '(?i)(?:^|[^a-z0-9])(?:DIMM[_ -]?B\d*|CHANNEL[_ -]?B\d*|CH[_ -]?B\d*|B[12])(?:$|[^a-z0-9])') {
            $null = $channels.Add("B")
        }
        if ($combined -match '(?i)(?:^|[^a-z0-9])Controller[_ -]?(\d+)(?:$|[^a-z0-9])') {
            $null = $controllers.Add($Matches[1])
        }
    }

    if ($channels.Count -ge 2 -or $controllers.Count -ge 2) { return 2 }
    if ($channels.Count -eq 1) { return 1 }
    return 0
}

function Get-HardslateBcdTimerPosture {
    param([string]$RawBcdText = "")

    $evaluated = $false
    $text = ""
    if (-not [string]::IsNullOrWhiteSpace($RawBcdText)) {
        $evaluated = $true
        $text = $RawBcdText
    } elseif (Test-HardslateLiteAdmin) {
        try {
            $bcdOut = (@(& bcdedit.exe /enum `{current`} 2>&1) -join "`n")
            if ($LASTEXITCODE -eq 0 -and $bcdOut -match '\{current\}') {
                $evaluated = $true
                $text = $bcdOut
            }
        } catch {}
    }

    $usePlatformClock  = $false
    $disableDynTick    = "Default"
    $tscSyncPolicy     = "Default"
    $testSigning       = $false
    $noIntegrityChecks = $false
    $debugEnabled      = $false
    $bcdClean          = $false

    if ($evaluated) {
        $usePlatformClock  = ($text -match '(?im)^\s*useplatformclock\s+Yes\b')
        $testSigning       = ($text -match '(?im)^\s*testsigning\s+Yes\b')
        $noIntegrityChecks = ($text -match '(?im)^\s*nointegritychecks\s+Yes\b')
        $debugEnabled      = ($text -match '(?im)^\s*debug\s+Yes\b')

        if ($text -match '(?im)^\s*disabledynamictick\s+(\S+)') {
            $rawTick = $Matches[1].Trim()
            if ($rawTick -ieq 'Yes') { $disableDynTick = 'Yes' }
            elseif ($rawTick -ieq 'No') { $disableDynTick = 'No' }
            else { $disableDynTick = $rawTick }
        }

        if ($text -match '(?im)^\s*tscsyncpolicy\s+(\S+)') {
            $rawTsc = $Matches[1].Trim()
            if ($rawTsc -ieq 'Enhanced') { $tscSyncPolicy = 'Enhanced' }
            elseif ($rawTsc -ieq 'Legacy') { $tscSyncPolicy = 'Legacy' }
            elseif ($rawTsc -ieq 'Default') { $tscSyncPolicy = 'Default' }
            else { $tscSyncPolicy = $rawTsc }
        }

        $bcdClean = (-not ($usePlatformClock -or $testSigning -or $noIntegrityChecks -or $debugEnabled))
    }

    return [PSCustomObject]@{
        Evaluated          = [bool]$evaluated
        UsePlatformClock   = [bool]$usePlatformClock
        DisableDynamicTick = [string]$disableDynTick
        TscSyncPolicy      = [string]$tscSyncPolicy
        TestSigning        = [bool]$testSigning
        NoIntegrityChecks  = [bool]$noIntegrityChecks
        BcdClean           = [bool]$bcdClean
    }
}

function Get-HardslatePowerSource {
    $lineStatus = "Unknown"
    $isOnBattery = $false
    $batteryPct = -1

    try {
        if (-not ([System.Management.Automation.PSTypeName]'System.Windows.Forms.SystemInformation').Type) {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        }
        $ps = [System.Windows.Forms.SystemInformation]::PowerStatus
        if ($null -ne $ps) {
            $rawLine = [string]$ps.PowerLineStatus
            if ($rawLine -eq 'Online') {
                $lineStatus = 'Online'
                $isOnBattery = $false
            } elseif ($rawLine -eq 'Offline') {
                $lineStatus = 'Offline'
                $isOnBattery = $true
            } else {
                $lineStatus = 'Unknown'
                $isOnBattery = $false
            }

            $chargeFlags = [int]$ps.BatteryChargeStatus
            $noBattery = (($chargeFlags -band 128) -ne 0) -or ($chargeFlags -eq 255)
            $rawPct = [double]$ps.BatteryLifePercent
            if (-not $noBattery -and $rawPct -ge 0.0 -and $rawPct -le 1.0) {
                $batteryPct = [int][Math]::Round($rawPct * 100.0)
            }
        }
    } catch {}

    return [PSCustomObject]@{
        PowerLineStatus = $lineStatus
        IsOnBattery     = [bool]$isOnBattery
        BatteryPercent  = [int]$batteryPct
    }
}

function Export-HardslateLiteIntake {
    [CmdletBinding()]
    param(
        [string]$RigTag = "",
        [string]$OutputPath = "",
        [bool]$IncludeRawHostName = $false,
        [int]$SelectedMouseDpi = 0,
        [int]$SelectedPollingTargetHz = 0,
        [scriptblock]$LogSink = $null
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Initialize-HardslateLiteNative

    if (-not [string]::IsNullOrWhiteSpace($RigTag)) {
        $RigTag = ($RigTag -replace '[^a-zA-Z0-9\-_]', '').ToLowerInvariant()
    }
    if ([string]::IsNullOrWhiteSpace($RigTag)) {
        # Build non-PII short rig hash from host name if omitted or empty after sanitization
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try {
            $hb = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes([string]$env:COMPUTERNAME))
            $RigTag = "rig-" + (([System.BitConverter]::ToString($hb) -replace '-', '').Substring(0, 6).ToLowerInvariant())
        } finally {
            $sha.Dispose()
        }
    }

    if ([string]::IsNullOrWhiteSpace($OutputPath)) {
        $desktopDir = [Environment]::GetFolderPath("Desktop")
        $baseDir = if (-not [string]::IsNullOrWhiteSpace($desktopDir) -and [System.IO.Directory]::Exists($desktopDir)) {
            $desktopDir
        } else {
            [System.IO.Path]::Combine($script:HardslateLiteAppDir, "intakes")
        }
        $OutputPath = [System.IO.Path]::Combine($baseDir, ("intake-{0}.json" -f $RigTag))
    }

    Write-HardslateLiteLog -Level INFO -Message ("Running 100% read-only hardware & topology intake ({0})..." -f $RigTag) -Sink $LogSink

    # 1. Silicon, Microcode, Board & RAM
    $topo = [HardslateLiteNative.SiliconInterop]::QueryTopology()
    $cpuName = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "ProcessorNameString")).Trim()
    $cpuVen  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()
    $ucode   = Get-CpuMicrocodeHex
    $archCls = Resolve-CpuArchitectureClass -Vendor $cpuVen -ModelName $cpuName -Topo $topo

    $boardMfg = ""; $boardProd = ""; $biosVer = ""; $biosDate = ""
    try {
        $bb = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction Stop | Select-Object -First 1
        if ($null -ne $bb) { $boardMfg = [string]$bb.Manufacturer; $boardProd = [string]$bb.Product }
    } catch {
        $boardMfg  = [string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" -Name "BaseBoardManufacturer")
        $boardProd = [string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" -Name "BaseBoardProduct")
    }
    try {
        $bi = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop | Select-Object -First 1
        if ($null -ne $bi) { $biosVer = [string]$bi.SMBIOSBIOSVersion; $biosDate = [string]$bi.ReleaseDate }
    } catch {
        $biosVer  = [string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" -Name "BIOSVersion")
        $biosDate = [string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" -Name "BIOSReleaseDate")
    }

    $dimms = New-Object System.Collections.Generic.List[object]
    $ramSpeed = 0
    $smDimms = @([HardslateLiteNative.SiliconInterop]::QuerySmbiosDimms())
    if ($smDimms.Count -gt 0) {
        foreach ($sd in $smDimms) {
            if ([int]$sd.ConfiguredMTs -gt $ramSpeed) { $ramSpeed = [int]$sd.ConfiguredMTs }
            $dimms.Add([ordered]@{
                deviceLocator = $sd.DeviceLocator
                bankLabel     = $sd.BankLabel
                capacityGiB   = $sd.CapacityGiB
                configuredMTs = $sd.ConfiguredMTs
                jedecMTs      = $sd.JedecMTs
                manufacturer  = $sd.Manufacturer
                partNumber    = $sd.PartNumber
            })
        }
    } else {
        try {
            $mems = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
            foreach ($m in $mems) {
                $spd = if ($null -ne $m.ConfiguredClockSpeed -and [int]$m.ConfiguredClockSpeed -gt 0) { [int]$m.ConfiguredClockSpeed } else { [int]$m.Speed }
                if ($spd -gt $ramSpeed) { $ramSpeed = $spd }
                $dimms.Add([ordered]@{
                    deviceLocator = [string]$m.DeviceLocator
                    bankLabel     = [string]$m.BankLabel
                    capacityGiB   = [Math]::Round(([double]$m.Capacity / 1GB), 1)
                    configuredMTs = $spd
                    jedecMTs      = [int]$m.Speed
                    manufacturer  = ([string]$m.Manufacturer).Trim()
                    partNumber    = ([string]$m.PartNumber).Trim()
                })
            }
        } catch {}
    }

    # Deterministic session-scoped anonymizer for 3rd-segment PCIe MAC EUI-64s & USB hardware serials
    $instTokenMap = @{}
    $redactInstanceId = {
        param([string]$RawId)
        if ([string]::IsNullOrWhiteSpace($RawId)) { return "" }
        $parts = $RawId -split '\\'
        if ($parts.Count -lt 3) { return $RawId }
        $key = $RawId.ToUpperInvariant()
        if (-not $instTokenMap.ContainsKey($key)) {
            $instTokenMap[$key] = ("NODE_{0:D2}" -f ($instTokenMap.Count + 1))
        }
        return ("{0}\{1}\{2}" -f $parts[0], $parts[1], $instTokenMap[$key])
    }

    # 2. PCIe Topology, GPU Vendor Branch & ReBAR
    $pciNodes = @([HardslateLiteNative.UsbPciInterop]::ScanPresentPciDevices())
    $nvml = [HardslateLiteNative.NvidiaInterop]::QueryNvml()
    $drsErr = ""
    $drsValues = [ordered]@{}
    if ($nvml.Available) {
        $sids = [uint32[]]@(0x1057EB71, 0x00A879CF, 0x00CE2691, 0x101E61A9, 0x00198FFF)
        $rawDrs = [HardslateLiteNative.NvidiaInterop]::QueryCs2DrsSettings($sids, [ref]$drsErr)
        foreach ($kv in $rawDrs.GetEnumerator()) {
            $drsValues[("0x{0:X8}" -f $kv.Key)] = ("0x{0:X8}" -f $kv.Value)
        }
    }

    $gpuPci = @($pciNodes | Where-Object { $_.DeviceClass -eq 'Display' })
    $primaryGpuPci = $gpuPci | Where-Object { $_.InstanceId -match 'VEN_10DE|VEN_1002' -and $_.FriendlyName -notmatch 'Radeon\(TM\) Graphics$' } | Select-Object -First 1
    if ($null -eq $primaryGpuPci) { $primaryGpuPci = $gpuPci | Select-Object -First 1 }
    $gpuVendor = if ($nvml.Available -or ($null -ne $primaryGpuPci -and $primaryGpuPci.InstanceId -match 'VEN_10DE')) { "NVIDIA" }
                 elseif ($null -ne $primaryGpuPci -and $primaryGpuPci.InstanceId -match 'VEN_1002') { "AMD" }
                 elseif ($null -ne $primaryGpuPci -and $primaryGpuPci.InstanceId -match 'VEN_8086') { "Intel" }
                 else { "Unknown" }
    $rebar = Test-GpuResizableBar -Nvml $nvml -PciDevices $pciNodes

    $pciFormatted = New-Object System.Collections.Generic.List[object]
    foreach ($pn in $pciNodes) {
        $pciFormatted.Add([ordered]@{
            instanceId          = (& $redactInstanceId $pn.InstanceId)
            friendlyName        = $pn.FriendlyName
            deviceClass         = $pn.DeviceClass
            service             = $pn.Service
            currentLinkWidth    = $pn.CurrentLinkWidth
            maxLinkWidth        = $pn.MaxLinkWidth
            currentLinkSpeedGen = $pn.CurrentLinkSpeedGen
            maxLinkSpeedGen     = $pn.MaxLinkSpeedGen
            maxBarMiB           = [int](Get-IntakeSafeProp $pn 'MaxBarMiB' 0)
            largeBarDetected    = [bool](Get-IntakeSafeProp $pn 'LargeBarDetected' $false)
            hwMsiSupported      = $pn.HwMsiSupported
            msiEnabledReg       = $pn.MsiEnabledReg
            irqPolicyReg        = $pn.IrqPolicyReg
            irqMaskReg          = $pn.IrqMaskReg
            irqMaskHex          = $pn.IrqMaskHex
        })
    }

    # 3. Full CfgMgr32 USB Hop & Sibling Graph
    $usbNodes = @([HardslateLiteNative.UsbPciInterop]::ScanPresentUsbTree())
    $usbFormatted = New-Object System.Collections.Generic.List[object]
    foreach ($u in $usbNodes) {
        $sameHubSiblings = @($usbNodes | Where-Object {
            $_.InstanceId -ne $u.InstanceId -and
            -not [string]::IsNullOrWhiteSpace($u.ImmediateParentId) -and
            $_.ImmediateParentId -eq $u.ImmediateParentId -and
            -not $_.IsHub
        } | ForEach-Object { "{0} ({1})" -f $_.DisplayName, $_.LocationInfo })

        $roles = New-Object System.Collections.Generic.List[string]
        if ($u.IsMouse) { $roles.Add("Mouse") }
        if ($u.IsKeyboard) { $roles.Add("Keyboard") }
        if ($u.IsAudio) { $roles.Add("Audio") }
        if ($u.IsWirelessReceiver) { $roles.Add("WirelessReceiver") }
        if ($u.IsHub) { $roles.Add("Hub") }
        if ($roles.Count -eq 0) { $roles.Add("Peripheral") }

        $redactedChain = @($u.ParentChain | ForEach-Object { & $redactInstanceId $_ })

        $usbFormatted.Add([ordered]@{
            displayName         = $u.DisplayName
            friendlyName        = $u.FriendlyName
            busReportedName     = $u.BusReportedName
            instanceId          = (& $redactInstanceId $u.InstanceId)
            roles               = $roles.ToArray()
            hopDepth            = $u.HopDepth
            isDirectRootPort    = $u.IsDirectRootPort
            locationInfo        = $u.LocationInfo
            portNumber          = $u.PortNumber
            immediateParentId   = (& $redactInstanceId $u.ImmediateParentId)
            immediateParent     = $u.ImmediateParentName
            rootControllerId    = (& $redactInstanceId $u.RootControllerId)
            rootControllerName  = $u.RootControllerName
            hasThirdPartyBridge = $u.HasThirdPartyBridge
            bridgeWarning       = $u.BridgeWarning
            coResidentSiblings  = $sameHubSiblings
            parentChain         = $redactedChain
        })
    }

    # 4. Display EDIDs & Refresh Rates (Sanitize raw Windows DevicePath UIDs)
    $rawDisplays = @([HardslateLiteNative.DisplayInterop]::GetDisplays($false))
    $displays = New-Object System.Collections.Generic.List[object]
    foreach ($d in $rawDisplays) {
        $hasCurResProp = ($null -ne $d.PSObject.Properties['MaxSupportedHzAtCurrentRes'])
        $maxHzCurRes   = if ($hasCurResProp) { [int]$d.MaxSupportedHzAtCurrentRes } else { [int]$d.MaxSupportedHz }
        $displays.Add([ordered]@{
            friendlyName               = $d.FriendlyName
            gdiName                    = $d.GdiName
            isActive                   = $d.IsActive
            isAvailable                = $d.IsAvailable
            width                      = $d.Width
            height                     = $d.Height
            activeRefreshHz            = $d.ActiveRefreshHz
            maxSupportedHz             = $d.MaxSupportedHz
            maxSupportedHzAtCurrentRes = $maxHzCurRes
            hdrSupported               = [bool](Get-IntakeSafeProp $d 'HdrSupported' $false)
            hdrEnabled                 = [bool](Get-IntakeSafeProp $d 'HdrEnabled' $false)
            dpiScalePercent            = [int](Get-IntakeSafeProp $d 'DpiScalePercent' 100)
        })
    }

    # 5. CoreAudio Endpoints & Virtual DSP Detection (Sanitize raw Endpoint GUIDs)
    $rawAudioEps = @([HardslateLiteNative.CoreAudioInterop]::EnumActiveEndpoints(2))
    $virtualApos = @(Scan-VirtualAudioSoftware -Endpoints $rawAudioEps)
    $audioEps = New-Object System.Collections.Generic.List[object]
    $epIdx = 0
    foreach ($ae in $rawAudioEps) {
        $epIdx++
        $audioEps.Add([ordered]@{
            slotId                  = ("{0}_{1:D2}" -f $ae.Flow.ToUpperInvariant(), $epIdx)
            flow                    = $ae.Flow
            friendlyName            = $ae.FriendlyName
            sampleRateHz            = $ae.SampleRateHz
            channels                = $ae.Channels
            bitsPerSample           = $ae.BitsPerSample
            containerBits           = $ae.ContainerBits
            disableSysFx            = $ae.DisableSysFx
            isDefaultMultimedia     = $ae.IsDefaultMultimedia
            isDefaultCommunications = $ae.IsDefaultCommunications
        })
    }

    # 6. Physical NICs & Registry Keys (Sanitize MAC-derived pnpInstanceId; omit raw netCfgInstanceId GUID)
    $rawNics = @(Scan-NicClassRegistry)
    $nics = New-Object System.Collections.Generic.List[object]
    foreach ($rn in $rawNics) {
        $nics.Add([ordered]@{
            classIndex        = $rn.classIndex
            driverDesc        = $rn.driverDesc
            matchingDeviceId  = $rn.matchingDeviceId
            driverVersion     = $rn.driverVersion
            isPresent         = [bool](Get-IntakeSafeProp $rn 'isPresent' $false)
            adapterName       = $rn.adapterName
            linkStatus        = $rn.linkStatus
            linkSpeed         = $rn.linkSpeed
            pnpInstanceId     = (& $redactInstanceId $rn.pnpInstanceId)
            isWireless        = $rn.isWireless
            currentProperties = $rn.currentProperties
            propertyKinds     = (Get-IntakeSafeProp $rn 'propertyKinds' ([ordered]@{}))
        })
    }

    # 7. OS / Power / Security / Dual-CCD X3D Guard Posture
    $isAdmin = Test-HardslateLiteAdmin
    $activePlanGuid = [HardslateLiteNative.PowerInterop]::GetActiveSchemeGuid()
    $activePlanName = [HardslateLiteNative.PowerInterop]::GetSchemeFriendlyName($activePlanGuid)
    $procSubGuid    = "54533251-82be-4824-96c1-47b60b740d00"
    $idleMaxSet     = "9943e905-9a30-4ec1-9b99-44dd3b76f7a2"
    $idleDisSet     = "5d76a2ca-e8c0-402f-a133-2158492d58ad"
    $idleStateMax   = [HardslateLiteNative.PowerInterop]::ReadAcDword($activePlanGuid, $procSubGuid, $idleMaxSet)
    $idleDisable    = [HardslateLiteNative.PowerInterop]::ReadAcDword($activePlanGuid, $procSubGuid, $idleDisSet)
    $powerSource    = Get-HardslatePowerSource

    $secBoot       = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State" -Name "UEFISecureBootEnabled"
    $tpmVer        = [HardslateLiteNative.SiliconInterop]::QueryTpmVersionTbs()
    $dmaPol        = [HardslateLiteNative.SiliconInterop]::QueryKernelDmaGuard()
    $ciOpts        = [HardslateLiteNative.SiliconInterop]::QueryCodeIntegrityOptions()
    $hvciOn        = ($ciOpts -ge 0 -and (($ciOpts -band 0x0400) -ne 0))
    $hvciAuditOnly = ($ciOpts -ge 0 -and (($ciOpts -band 0x0400) -eq 0) -and (($ciOpts -band 0x0800) -ne 0))
    $testSig       = ($ciOpts -ge 0 -and (($ciOpts -band 0x0002) -ne 0))

    $vcacheSvcState = "NotPresent"
    try {
        $svc = Get-Service -Name "amd3dvcacheSvc" -ErrorAction SilentlyContinue
        if ($null -ne $svc) { $vcacheSvcState = [string]$svc.Status }
    } catch {}

    $amdPpmSvcState = "NotPresent"
    try {
        $ppmSvc = Get-Service -Name "amdppm" -ErrorAction SilentlyContinue
        if ($null -ne $ppmSvc) {
            $amdPpmSvcState = if ($ppmSvc.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Running) { "Running" } else { "Stopped" }
        } else {
            $ppmDrv = Get-CimInstance -ClassName Win32_SystemDriver -Filter "Name='amdppm'" -ErrorAction Stop | Select-Object -First 1
            if ($null -ne $ppmDrv) {
                $amdPpmSvcState = if ([string]$ppmDrv.State -eq "Running") { "Running" } else { "Stopped" }
            }
        }
    } catch {
        try {
            $ppmSc = New-Object System.ServiceProcess.ServiceController("amdppm")
            try {
                $amdPpmSvcState = if ($ppmSc.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Running) { "Running" } else { "Stopped" }
            } finally {
                $ppmSc.Dispose()
            }
        } catch {}
    }

    $rawOverlayGuid = [string](Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes" -Name "ActiveOverlayAcPowerScheme")
    $powerOverlayGuid = if (-not [string]::IsNullOrWhiteSpace($rawOverlayGuid)) { $rawOverlayGuid.Trim() } else { "Default" }
    $backgroundBloat = @(Scan-BackgroundBloatSoftware)
    $ghubPosture     = Get-HardslateLogitechGHubPosture -UsbDevices $usbNodes -AudioEndpoints $rawAudioEps

    $bcdPosture = Get-HardslateBcdTimerPosture
    $bcdClean = if ($bcdPosture.Evaluated) { [bool]$bcdPosture.BcdClean } else { $null }

    # 8. Multi-Drive Steam & CS2 Intake
    $steamInfo = Resolve-SteamAndCs2Discovery
    $videoMap  = Parse-Cs2VideoSettings -VideoTxtPath $steamInfo.VideoTxtPath
    $vdfState  = Parse-SteamCs2LaunchAndOverlay -LocalConfigVdfPath $steamInfo.LocalConfigVdf
    $intakeCvarFiles = New-Object System.Collections.Generic.List[string]
    foreach ($cf in @($steamInfo.MachineConvarsVcfgPath, $steamInfo.UserConvarsVcfgPath, $steamInfo.AutoexecPath)) {
        if (-not [string]::IsNullOrWhiteSpace($cf)) { $intakeCvarFiles.Add($cf) }
    }
    if (-not [string]::IsNullOrWhiteSpace($steamInfo.AutoexecPath) -and [System.IO.File]::Exists($steamInfo.AutoexecPath)) {
        $intakeAeRaw = Read-HardslateUtf8File -Path $steamInfo.AutoexecPath
        if ($intakeAeRaw -match '(?mi)^\s*exec\s+"?hardslate_prefs(?:\.cfg)?"?' -and -not [string]::IsNullOrWhiteSpace($steamInfo.PrefsPath)) {
            $intakeCvarFiles.Add($steamInfo.PrefsPath)
        }
    }
    $cvarMap   = Parse-ExistingCs2Cvars -CandidateFiles $intakeCvarFiles.ToArray()

    $sw.Stop()

    $payload = [ordered]@{
        schemaVersion = "1.0.0"
        generatedUtc  = (Get-Date).ToUniversalTime().ToString("o")
        scanElapsedMs = [int]$sw.ElapsedMilliseconds
        rigTag        = $RigTag
        hostLabel     = if ($IncludeRawHostName) { [string]$env:COMPUTERNAME } else { $RigTag }
        evaluatedAsAdmin = $isAdmin
        silicon = [ordered]@{
            vendor            = $cpuVen
            model             = $cpuName
            architectureClass = $archCls
            microcodeHex      = $ucode
            motherboard       = ("{0} {1}" -f $boardMfg, $boardProd).Trim()
            biosVersion       = $biosVer
            biosReleaseDate   = $biosDate
            physicalCores     = $topo.PhysicalCores
            logicalProcessors = $topo.LogicalProcessors
            smtActive         = $topo.SmtActive
            isHybrid          = $topo.IsHybrid
            pCoreCount        = $topo.PCoreCount
            eCoreCount        = $topo.ECoreCount
            pCoreMaskHex      = ("0x{0:X}" -f $topo.PCoreMask)
            eCoreMaskHex      = ("0x{0:X}" -f $topo.ECoreMask)
            l3GroupCount      = $topo.L3GroupCount
            maxL3GroupMiB     = $topo.MaxL3GroupMiB
            minL3GroupMiB     = $topo.MinL3GroupMiB
            amd3dVcacheSvc    = $vcacheSvcState
            amdPpmSvc         = $amdPpmSvcState
            cores             = $topo.Cores
            l3Groups          = $topo.L3Groups
        }
        memory = [ordered]@{
            installedGiB         = $topo.InstalledRamGiB
            populatedDimms       = $dimms.Count
            configuredMTs        = $ramSpeed
            channelCountEstimate = (Resolve-DimmChannelEstimate -Dimms $dimms.ToArray())
            dimms                = $dimms.ToArray()
        }
        gpu = [ordered]@{
            vendor            = $gpuVendor
            primaryDeviceName = if ($nvml.Available -and -not [string]::IsNullOrWhiteSpace($nvml.Name)) { $nvml.Name } elseif ($null -ne $primaryGpuPci) { $primaryGpuPci.FriendlyName } else { "Unknown" }
            primaryInstanceId = if ($null -ne $primaryGpuPci) { (& $redactInstanceId $primaryGpuPci.InstanceId) } else { "" }
            driverVersion     = if ($nvml.Available) { $nvml.DriverVersion } else { "" }
            pcieCurrentWidth  = if ($nvml.Available -and $nvml.PcieLinkWidth -gt 0) { $nvml.PcieLinkWidth } elseif ($null -ne $primaryGpuPci) { $primaryGpuPci.CurrentLinkWidth } else { -1 }
            pcieMaxWidth      = if ($null -ne $primaryGpuPci) { $primaryGpuPci.MaxLinkWidth } else { -1 }
            pcieCurrentGen    = if ($null -ne $primaryGpuPci) { $primaryGpuPci.CurrentLinkSpeedGen } else { -1 }
            pcieMaxGen        = if ($null -ne $primaryGpuPci) { $primaryGpuPci.MaxLinkSpeedGen } else { -1 }
            resizableBar      = $rebar
            nvapiCs2Drs       = $drsValues
            nvapiNote         = $drsErr
        }
        pcieBus = $pciFormatted.ToArray()
        usbTopology = [ordered]@{
            xhciControllers = @($pciFormatted | Where-Object { $_.deviceClass -eq 'USB' })
            devices         = $usbFormatted.ToArray()
        }
        displays = $displays.ToArray()
        audio = [ordered]@{
            endpoints          = $audioEps.ToArray()
            virtualDspDetected = $virtualApos
        }
        network = [ordered]@{
            adapters = $nics.ToArray()
        }
        osPosture = [ordered]@{
            osBuild            = [string](Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -Name "CurrentBuild")
            displayVersion     = [string](Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -Name "DisplayVersion")
            activePowerGuid    = $activePlanGuid
            activePowerName    = $activePlanName
            powerOverlayGuid   = $powerOverlayGuid
            idleStateMax       = $idleStateMax
            idleDisable        = $idleDisable
            hagsMode           = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" -Name "HwSchMode"
            mpoOverlayTestMode = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" -Name "OverlayTestMode"
            dxGlobalSettings   = [string](Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences" -Name "DirectXUserGlobalSettings")
            autoGameMode       = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "AutoGameModeEnabled"
            gameBarNexus       = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "UseNexusForGameBarEnabled"
            appCaptureEnabled  = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" -Name "AppCaptureEnabled"
            gameDvrEnabled     = Get-HardslateRegValue -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled"
            dynamicLighting    = Get-HardslateRegValue -Path "HKCU:\Software\Microsoft\Lighting" -Name "AmbientLightingEnabled"
            mouseSpeed         = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed")
            mouseThresh1       = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1")
            mouseThresh2       = [string](Get-HardslateRegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2")
            networkThrottling  = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "NetworkThrottlingIndex"
            sysResponsiveness  = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "SystemResponsiveness"
            mmcssGamesPriority = Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "Priority"
            mmcssGamesCategory = [string](Get-HardslateRegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" -Name "Scheduling Category")
            globalTimerReq     = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "GlobalTimerResolutionRequests"
            serializeTimers    = Get-HardslateRegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "SerializeTimerExpiration"
            powerSource        = [ordered]@{
                powerLineStatus = [string]$powerSource.PowerLineStatus
                isOnBattery     = [bool]$powerSource.IsOnBattery
                batteryPercent  = [int]$powerSource.BatteryPercent
            }
            backgroundBloatDetected = $backgroundBloat
            logitechGHub = [ordered]@{
                detected               = [bool]$ghubPosture.Detected
                installed              = [bool]$ghubPosture.Installed
                runningProcesses       = @($ghubPosture.RunningProcesses)
                activeServices         = @($ghubPosture.ActiveServices)
                hasLogitechMouse       = [bool]$ghubPosture.HasLogitechMouse
                hasLogitechAudioDevice = [bool]$ghubPosture.HasLogitechAudioDevice
            }
        }
        faceitSecurity = [ordered]@{
            secureBootEnabled  = ($secBoot -eq 1)
            tpmVersionTbs      = $tpmVer
            kernelDmaGuard     = $dmaPol
            hvciActive         = $hvciOn
            hvciAuditOnly      = $hvciAuditOnly
            testSigningActive  = $testSig
            bcdClean           = $bcdClean
        }
        cs2 = [ordered]@{
            steamFound         = (-not [string]::IsNullOrWhiteSpace($steamInfo.SteamRoot))
            libraryCount       = $steamInfo.Libraries.Count
            cs2Installed       = (-not [string]::IsNullOrWhiteSpace($steamInfo.Cs2InstallDir))
            cs2DriveRoot       = if (-not [string]::IsNullOrWhiteSpace($steamInfo.Cs2InstallDir)) { [System.IO.Path]::GetPathRoot($steamInfo.Cs2InstallDir) } else { "" }
            activeUserResolved = (-not [string]::IsNullOrWhiteSpace($steamInfo.ActiveAccountId))
            launchAndOverlay   = $vdfState
            videoSettings      = $videoMap
            existingCvars      = $cvarMap
        }
        mouseBench = $(
            $benchRep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $benchRep -and [bool]$benchRep.Success) {
                [ordered]@{
                    captured            = $true
                    selectedDpi         = [int]$benchRep.MouseDpi
                    targetHz            = [int]$benchRep.TargetHz
                    measuredSaturatedHz = [double]$benchRep.SaturatedHz
                    peakBurstHz         = [double]$benchRep.PeakBurstHz
                    measuredTier        = [string]$benchRep.TierLabel
                    trueCadenceUs       = [double]$benchRep.TrueCadenceUs
                    jitterStdDevUs      = [double]$benchRep.JitterStdDevUs
                    p99IntervalUs       = [double](Get-IntakeSafeProp $benchRep 'P99IntervalUs' 0.0)
                    p999IntervalUs      = [double](Get-IntakeSafeProp $benchRep 'P999IntervalUs' 0.0)
                    peakStallUs         = [double](Get-IntakeSafeProp $benchRep 'PeakStallUs' 0.0)
                    deviceCount         = [int](Get-IntakeSafeProp $benchRep 'DeviceCount' 0)
                    peakHandSpeedIps    = [double]$benchRep.PeakHandSpeedIps
                    requiredIps         = [double]$benchRep.RequiredIps
                    sampleCount         = [int]$benchRep.SampleCount
                    verdict             = [string]$benchRep.Verdict
                    summary             = [string]$benchRep.Summary
                }
            } else {
                $effDpi = if ($SelectedMouseDpi -gt 0) { $SelectedMouseDpi } elseif ($null -ne $benchRep -and [int]$benchRep.MouseDpi -gt 0) { [int]$benchRep.MouseDpi } else { 0 }
                $effTargetHz = if ($SelectedPollingTargetHz -gt 0) { $SelectedPollingTargetHz } elseif ($null -ne $benchRep -and [int]$benchRep.TargetHz -gt 0) { [int]$benchRep.TargetHz } else { 0 }
                [ordered]@{
                    captured            = $false
                    selectedDpi         = $effDpi
                    targetHz            = $effTargetHz
                    measuredSaturatedHz = 0
                    peakBurstHz         = 0
                    measuredTier        = "UNMEASURED"
                    trueCadenceUs       = 0
                    jitterStdDevUs      = 0
                    p99IntervalUs       = 0
                    p999IntervalUs      = 0
                    peakStallUs         = 0
                    deviceCount         = 0
                    peakHandSpeedIps    = 0
                    requiredIps         = 0
                    sampleCount         = 0
                    verdict             = if ($null -ne $benchRep -and -not [string]::IsNullOrWhiteSpace([string]$benchRep.Verdict)) { [string]$benchRep.Verdict } else { "UNMEASURED" }
                    summary             = if ($null -ne $benchRep -and -not [string]::IsNullOrWhiteSpace([string]$benchRep.Summary)) { [string]$benchRep.Summary } else { "POLL BENCH (3.0s) was not completed before export." }
                }
            }
        )
    }

    $json = $payload | ConvertTo-Json -Depth 10
    Write-HardslateUtf8File -Path $OutputPath -Content $json
    Write-HardslateLiteLog -Level OK -Message ("Intake exported in {0} ms -> {1}" -f $sw.ElapsedMilliseconds, $OutputPath) -Sink $LogSink

    return [PSCustomObject]@{
        OutputPath = $OutputPath
        RigTag     = $RigTag
        ElapsedMs  = [int]$sw.ElapsedMilliseconds
        Payload    = $payload
    }
}
