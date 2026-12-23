# ============================================================================
# HARDSLATE // MODULE 05: MATCH DECK WPF UI & ENTRY DISPATCHER
# Machined Hairline Chassis (Aligned to hardslate.com):
# Obsidian #0A0B0E | Card #101319 | Raised #131720 | Well #0C0E13 | Term #06070A
# Hairline #262D3B | Strong #354054 | Amber #E2A434/#F3BA52 | Sage #84C5A8 | Crimson #E56464
# ============================================================================

function Ensure-HardslateCachedRunner {
    param([string]$SelfScriptText = "")
    Initialize-HardslateLiteStorage
    $cachedPath = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "hardslate.ps1")
    if (-not [string]::IsNullOrWhiteSpace($script:HardslateEntryScriptPath) -and [System.IO.File]::Exists($script:HardslateEntryScriptPath)) {
        try {
            if ($script:HardslateEntryScriptPath -ne $cachedPath) {
                $srcInfo = New-Object System.IO.FileInfo($script:HardslateEntryScriptPath)
                if ($srcInfo.Length -ge 50000) {
                    [System.IO.File]::Copy($script:HardslateEntryScriptPath, $cachedPath, $true)
                }
            }
            return $script:HardslateEntryScriptPath
        } catch {
            return $script:HardslateEntryScriptPath
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($SelfScriptText) -and
        $SelfScriptText.Length -ge 50000 -and
        $SelfScriptText.IndexOf("function Invoke-HardslateLiteMain", [System.StringComparison]::Ordinal) -ge 0) {
        $normalized = $SelfScriptText -replace "`r`n", "`n" -replace "`r", "`n" -replace "`n", "`r`n"
        Write-HardslateUtf8File -Path $cachedPath -Content $normalized
    }
    return $cachedPath
}

function Show-HardslateSingleInstanceNotice {
    try {
        Add-Type -AssemblyName PresentationFramework
        Add-Type -AssemblyName PresentationCore
        Add-Type -AssemblyName WindowsBase
        $noticeXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="HARDSLATE - Already Running"
        Width="460" Height="196" ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen"
        Background="#0A0B0E" Foreground="#EDEFF4"
        FontFamily="Segoe UI Variable Text, Segoe UI"
        UseLayoutRounding="True" SnapsToDevicePixels="True">
    <Border Background="#131720" BorderBrush="#354054" BorderThickness="1" Margin="14" CornerRadius="2">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="2"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <Border Grid.Row="0" Background="#E2A434"/>
            <StackPanel Grid.Row="1" Margin="20,16,20,8" VerticalAlignment="Center">
                <TextBlock Text="INSTANCE ALREADY ACTIVE" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#F3BA52"/>
                <TextBlock Text="HARDSLATE Match Deck is already open in this Windows session." FontSize="13.5" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,6,0,4" TextWrapping="Wrap"/>
                <TextBlock Text="Switch to the existing HARDSLATE window instead of launching a second instance." FontSize="11.5" Foreground="#9AA4B5" TextWrapping="Wrap"/>
            </StackPanel>
            <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="20,4,20,14">
                <Button x:Name="BtnSingleOk" Content="OK" Width="88" Height="30"
                        Background="#E2A434" Foreground="#0A0B0E" BorderBrush="#F3BA52" BorderThickness="1"
                        FontFamily="Bahnschrift, Segoe UI Semibold, Segoe UI" FontWeight="Bold" FontSize="11" Cursor="Hand"/>
            </StackPanel>
        </Grid>
    </Border>
</Window>
'@
        [xml]$nx = $noticeXaml
        $nWin = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader($nx)))
        try { $nWin.Icon = New-HardslateWindowIcon } catch {}
        $nWin.Add_SourceInitialized({
            try {
                $h = (New-Object System.Windows.Interop.WindowInteropHelper($nWin)).Handle
                [HardslateLiteNative.DwmWindowInterop]::ApplyDarkObsidianFrame($h)
            } catch {}
        })
        $okBtn = $nWin.FindName("BtnSingleOk")
        if ($null -ne $okBtn) {
            $okBtn.Add_Click({ $nWin.Close() })
        }
        $null = $nWin.ShowDialog()
    } catch {}
}

function Get-HardslateUiStatePath {
    Initialize-HardslateLiteStorage
    return [System.IO.Path]::Combine($script:HardslateLiteAppDir, "state", "ui-state.json")
}

function Get-HardslateUiState {
    $p = Get-HardslateUiStatePath
    if (-not [System.IO.File]::Exists($p)) {
        return [PSCustomObject]@{
            trustNoticeDismissed    = $false
            dismissedUtc            = ""
            ghubOmmPromptDismissed  = $false
            ghubOmmDismissedUtc     = ""
        }
    }
    try {
        $obj = (Read-HardslateUtf8File -Path $p) | ConvertFrom-Json
        return [PSCustomObject]@{
            trustNoticeDismissed    = [bool](Get-SafeProp $obj 'trustNoticeDismissed' $false)
            dismissedUtc            = [string](Get-SafeProp $obj 'dismissedUtc' '')
            ghubOmmPromptDismissed  = [bool](Get-SafeProp $obj 'ghubOmmPromptDismissed' $false)
            ghubOmmDismissedUtc     = [string](Get-SafeProp $obj 'ghubOmmDismissedUtc' '')
        }
    } catch {
        return [PSCustomObject]@{
            trustNoticeDismissed    = $false
            dismissedUtc            = ""
            ghubOmmPromptDismissed  = $false
            ghubOmmDismissedUtc     = ""
        }
    }
}

function Save-HardslateUiState {
    param(
        [Nullable[bool]]$TrustNoticeDismissed = $null,
        [Nullable[bool]]$GhubOmmPromptDismissed = $null
    )
    $cur = Get-HardslateUiState
    $newTrust = if ($null -ne $TrustNoticeDismissed) { [bool]$TrustNoticeDismissed } else { [bool]$cur.trustNoticeDismissed }
    $newTrustUtc = if ($null -ne $TrustNoticeDismissed) {
        if ($newTrust) { (Get-Date).ToUniversalTime().ToString("o") } else { "" }
    } else {
        [string]$cur.dismissedUtc
    }
    $newGhub = if ($null -ne $GhubOmmPromptDismissed) { [bool]$GhubOmmPromptDismissed } else { [bool]$cur.ghubOmmPromptDismissed }
    $newGhubUtc = if ($null -ne $GhubOmmPromptDismissed) {
        if ($newGhub) { (Get-Date).ToUniversalTime().ToString("o") } else { "" }
    } else {
        [string]$cur.ghubOmmDismissedUtc
    }
    $payload = [ordered]@{
        trustNoticeDismissed    = $newTrust
        dismissedUtc            = $newTrustUtc
        ghubOmmPromptDismissed  = $newGhub
        ghubOmmDismissedUtc     = $newGhubUtc
    }
    Write-HardslateUtf8File -Path (Get-HardslateUiStatePath) -Content ($payload | ConvertTo-Json -Depth 3)
}

function Start-HardslateLogitechGHubUninstaller {
    param([scriptblock]$LogSink = $null)
    $posture = if ($null -ne (Get-Command -Name 'Get-HardslateLogitechGHubPosture' -ErrorAction SilentlyContinue)) {
        Get-HardslateLogitechGHubPosture
    } else {
        $null
    }
    $exePath = if ($null -ne $posture) { [string](Get-SafeProp $posture 'UninstallExecutable' '') } else { "" }
    $exeArgs = if ($null -ne $posture) { [string](Get-SafeProp $posture 'UninstallArguments' '') } else { "" }

    $safeRoots = @(
        [Environment]::GetFolderPath('ProgramFiles'),
        [Environment]::GetFolderPath('ProgramFilesX86'),
        [Environment]::GetFolderPath('LocalApplicationData'),
        [Environment]::GetFolderPath('CommonApplicationData')
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    $isSafeExe = $false
    if (-not [string]::IsNullOrWhiteSpace($exePath) -and $exePath.EndsWith(".exe", [System.StringComparison]::OrdinalIgnoreCase) -and [System.IO.File]::Exists($exePath)) {
        try {
            $fullExe = [System.IO.Path]::GetFullPath($exePath)
            foreach ($sr in $safeRoots) {
                $normRoot = [System.IO.Path]::GetFullPath($sr).TrimEnd('\') + '\'
                if ($fullExe.StartsWith($normRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $isSafeExe = $true
                    $exePath   = $fullExe
                    break
                }
            }
        } catch {}
    }

    if ($isSafeExe) {
        if (-not [string]::IsNullOrWhiteSpace($exeArgs)) {
            Start-Process -FilePath $exePath -ArgumentList $exeArgs
        } else {
            Start-Process -FilePath $exePath
        }
        Write-HardslateLiteLog -Level INFO -Message ("Launched official Logitech G HUB uninstaller: {0}" -f $exePath) -Sink $LogSink
        return [PSCustomObject]@{ Launched = $true; Method = "VendorUninstaller"; Target = $exePath }
    }

    Start-Process -FilePath "ms-settings:appsfeatures"
    Write-HardslateLiteLog -Level INFO -Message "Opened Windows Installed Apps (ms-settings:appsfeatures) - search 'Logitech G HUB' to uninstall cleanly." -Sink $LogSink
    return [PSCustomObject]@{ Launched = $true; Method = "WindowsApps"; Target = "ms-settings:appsfeatures" }
}

function Get-HardslateCheckFixHint {
    param(
        [object]$CheckRow = $null,
        [string]$Status = "",
        [string]$Domain = "",
        [string]$Check = "",
        [string]$Detail = "",
        [string]$FixHint = ""
    )
    $explicitHint = if (-not [string]::IsNullOrWhiteSpace($FixHint)) {
        $FixHint
    } else {
        [string](Get-SafeProp $CheckRow 'FixHint' '')
    }
    if (-not [string]::IsNullOrWhiteSpace($explicitHint)) {
        return $explicitHint.Trim()
    }

    $st  = if (-not [string]::IsNullOrWhiteSpace($Status)) { $Status } else { [string](Get-SafeProp $CheckRow 'Status' 'INFO') }
    $dom = if (-not [string]::IsNullOrWhiteSpace($Domain)) { $Domain } else { [string](Get-SafeProp $CheckRow 'Domain' '') }
    $chk = if (-not [string]::IsNullOrWhiteSpace($Check))  { $Check }  else { [string](Get-SafeProp $CheckRow 'Check' '') }
    $det = if (-not [string]::IsNullOrWhiteSpace($Detail)) { $Detail } else { [string](Get-SafeProp $CheckRow 'Detail' '') }

    $stNorm  = $st.Trim().ToUpperInvariant()
    $domNorm = $dom.Trim().ToUpperInvariant()
    $probe   = ("{0} {1} {2}" -f $dom, $chk, $det)

    if ($stNorm -eq 'PASS') {
        return "Compliant - no action required."
    }
    if ($stNorm -eq 'INFO') {
        return "Informational telemetry - no action required."
    }

    if ($probe -match '(?i)microcode') {
        return "Update motherboard BIOS to the latest microcode release (0x12F or newer on 13th/14th Gen Intel Raptor Lake)."
    }
    if ($probe -match '(?i)amd3dvcache|Dual-CCD') {
        return "Install AMD Chipset Drivers, ensure amd3dvcacheSvc is Running, and keep Windows Game Mode and Xbox Game Bar enabled for CCD parking."
    }
    if ($probe -match '(?i)amdppm') {
        return "Install AMD Chipset Drivers and ensure the amdppm processor power driver service is enabled and running."
    }
    if ($probe -match '(?i)961cc777|Power Slider|Power Efficiency|OverlayAcPower') {
        return "Open Windows Settings > System > Power and set Power Mode to Balanced or Best Performance."
    }
    if ($probe -match '(?i)G\s*HUB|Onboard Memory Manager') {
        return "Flash DPI, polling rate, and side-button binds to mouse onboard memory using portable Logitech Onboard Memory Manager (OMM) FIRST, then uninstall G HUB. Click MIGRATE TO OMM -> for the step-by-step guide."
    }
    if ($probe -match '(?i)bloat|RGB') {
        return "Exit background RGB lighting and overlay utilities and disable them from Windows Startup before CS2 or FACEIT matches."
    }
    if ($domNorm -eq 'POWER' -or $probe -match '(?i)Power Scheme|Match Plan|C1E|Balanced Plan') {
        return "Click 3. APPLY BASELINE (as Administrator) or switch to MATCH MODE to lock the target power scheme and idle latency ceiling."
    }
    if ($domNorm -eq 'MEMORY' -or $probe -match '(?i)DRAM|DIMM|XMP|EXPO') {
        return "Enable XMP or EXPO in motherboard BIOS and verify DIMMs populate the primary dual-channel slots."
    }
    if ($probe -match '(?i)Resizable BAR|Smart Access Memory|PCIe Link') {
        return "Seat the GPU in the primary CPU PCIe x16 slot and enable Above 4G Decoding and Resizable BAR (SAM) in BIOS."
    }
    if ($probe -match '(?i)Hardware-Accelerated GPU|HwSchMode') {
        return "Click 3. APPLY BASELINE (as Administrator) or enable Hardware-Accelerated GPU Scheduling in Windows Graphics Settings, then reboot."
    }
    if ($probe -match '(?i)Independent Flip|MPO|OverlayTestMode|GameDVR|Dynamic Lighting|LampArray|Pointer Precision|EPP') {
        return "Click 3. APPLY BASELINE (as Administrator) to enforce deterministic Ring-3 presentation, overlay, and raw mouse settings."
    }
    if ($domNorm -eq 'USB' -or $probe -match '(?i)USB Route|DAC Isolation') {
        return "Move high-polling HID peripherals to direct rear motherboard USB ports and isolate them from USB audio DAC hubs."
    }
    if ($domNorm -in @('PCIE IRQ', 'STORAGE') -or $probe -match '(?i)MSI|Affinity|NVMe') {
        return "Click 3. APPLY BASELINE (as Administrator) to enforce MSI-X mode, core-safe GPU/xHCI affinity, and native multi-queue NVMe interrupts."
    }
    if ($probe -match '(?i)Wi-Fi|Wireless|Transport Medium') {
        return "Switch from Wi-Fi to wired Ethernet to eliminate wireless packet jitter during CS2 subtick ticks."
    }
    if ($domNorm -eq 'NETWORK' -or $probe -match '(?i)Ethernet|EEE|Coalescing') {
        return "Click 3. APPLY BASELINE (as Administrator) to disable Energy Efficient Ethernet (EEE), power-saving offloads, and flow control."
    }
    if ($domNorm -eq 'DISPLAY' -or $probe -match '(?i)Refresh Rate') {
        return "Switch to MATCH MODE or set Windows Advanced Display Settings to your monitor's maximum native refresh rate."
    }
    if ($domNorm -eq 'AUDIO' -or $probe -match '(?i)CoreAudio|WASAPI|Virtual Audio|Surround') {
        return "Click 3. APPLY BASELINE or switch to MATCH MODE to lock 48 kHz direct WASAPI format and disable virtual surround DSPs."
    }
    if ($domNorm -eq 'KERNEL' -or $probe -match '(?i)MMCSS|Timer Isolation') {
        return "Click 3. APPLY BASELINE (as Administrator) to enforce safe MMCSS packet unthrottling and Windows 11 per-process timer isolation."
    }
    if ($domNorm -eq 'FACEIT AC' -or $probe -match '(?i)Secure Boot|TPM|TestSigning|Code Integrity') {
        return "Enable UEFI Secure Boot, TPM 2.0 (fTPM/PTT), and standard Windows Code Integrity (TestSigning Off) for FACEIT AC compliance."
    }
    if ($domNorm -eq 'INPUT' -or $probe -match '(?i)Kinematics|Polling|eDPI') {
        return "Run POLL BENCH (3.0s) with your actual mouse DPI, target 2000 Hz (or 4000 Hz only at >= 1600 DPI on 360+ Hz monitors with low USB jitter), and keep CS2 eDPI within 600-1200."
    }
    if ($domNorm -eq 'CS2' -or $probe -match '(?i)autoexec') {
        return "CS2 player settings are never touched by default. Enable the opt-in CS2 engine block checkbox before 3. APPLY BASELINE to insert only the 4-line HARDSLATE-ENGINE block, and verify Steam launch options."
    }

    if ($stNorm -eq 'FAIL') {
        return ("Critical invariant failure in {0} ({1}) - remediate in BIOS/Windows or run 3. APPLY BASELINE as Administrator." -f $dom, $chk).Trim()
    }
    return ("Configuration drift detected in {0} ({1}) - run 3. APPLY BASELINE as Administrator or review telemetry above." -f $dom, $chk).Trim()
}

function New-HardslateWindowIcon {
    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName WindowsBase

    $conv = New-Object System.Windows.Media.BrushConverter
    $tileBrush   = [System.Windows.Media.SolidColorBrush]$conv.ConvertFromInvariantString("#101319")
    $borderBrush = [System.Windows.Media.SolidColorBrush]$conv.ConvertFromInvariantString("#354054")
    $slabBrush   = [System.Windows.Media.SolidColorBrush]$conv.ConvertFromInvariantString("#EDEFF4")
    $amberBrush  = [System.Windows.Media.SolidColorBrush]$conv.ConvertFromInvariantString("#E2A434")
    $tileBrush.Freeze()
    $borderBrush.Freeze()
    $slabBrush.Freeze()
    $amberBrush.Freeze()

    $borderPen = New-Object System.Windows.Media.Pen($borderBrush, 1.0)
    $borderPen.Freeze()

    $vis = New-Object System.Windows.Media.DrawingVisual
    $dc = $vis.RenderOpen()
    try {
        $tileRect = New-Object System.Windows.Rect(0.5, 0.5, 31.0, 31.0)
        $dc.DrawRoundedRectangle($tileBrush, $borderPen, $tileRect, 2.0, 2.0)

        $tg = New-Object System.Windows.Media.TransformGroup
        $tg.Children.Add((New-Object System.Windows.Media.ScaleTransform(0.1333333, 0.1333333)))
        $tg.Children.Add((New-Object System.Windows.Media.TranslateTransform(5.3333333, 4.0)))
        $dc.PushTransform($tg)

        $dc.DrawGeometry($slabBrush, $null, [System.Windows.Media.Geometry]::Parse("M22,46 L64,25 L64,145 L22,166 Z"))
        $dc.DrawGeometry($slabBrush, $null, [System.Windows.Media.Geometry]::Parse("M96,35 L138,14 L138,134 L96,155 Z"))
        $dc.DrawGeometry($amberBrush, $null, [System.Windows.Media.Geometry]::Parse("M22,106 L138,48 L138,78 L22,136 Z"))

        $dc.Pop()
    } finally {
        $dc.Close()
    }

    $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap(32, 32, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($vis)
    $rtb.Freeze()

    $frame = [System.Windows.Media.Imaging.BitmapFrame]::Create($rtb)
    $frame.Freeze()
    return $frame
}

function Format-HardslatePollBenchCalc {
    param(
        [int]$PollHz = 2000,
        [int]$Dpi = 1600,
        [double]$DisplayHz = 240.0
    )
    if ($PollHz -le 0) { $PollHz = 2000 }
    if ($Dpi -le 0) { $Dpi = 1600 }
    if ($DisplayHz -le 0.0) { $DisplayHz = 240.0 }

    $speedIps = [double]$PollHz / [double]$Dpi
    $speedCms = $speedIps * 2.54
    $frameMs = 1000.0 / $DisplayHz
    $pollsPerFrame = [double]$PollHz / $DisplayHz
    $dispHzRound = [int][Math]::Round($DisplayHz)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture

    $tone = 'PASS'
    $headline = ""
    if ($PollHz -eq 8000 -and $Dpi -lt 3200) {
        $tone = 'WARN'
        $headline = [string]::Format($inv,
            "  /  WARN: 8000 Hz @ {0} DPI needs {1:0.00} in/s ({2:0.00} cm/s) + heavy CPU load  |  {3:0.00} ms frame ({4} Hz, {5:0.00} USB polls/frame)",
            $Dpi, $speedIps, $speedCms, $frameMs, $dispHzRound, $pollsPerFrame)
    } elseif ($speedIps -ge 5.0) {
        $tone = 'WARN'
        $headline = [string]::Format($inv,
            "  /  WARN: Under-saturated - needs {0:0.00} in/s ({1:0.00} cm/s) @ {2} DPI  |  {3:0.00} ms frame ({4} Hz, {5:0.00} USB polls/frame)",
            $speedIps, $speedCms, $Dpi, $frameMs, $dispHzRound, $pollsPerFrame)
    } elseif ($PollHz -eq 8000) {
        $tone = 'CAUTION'
        $headline = [string]::Format($inv,
            "  /  CAUTION: Sat {0:0.00} in/s ({1:0.00} cm/s)  |  {2:0.00} ms frame ({3} Hz, {4:0.00} USB polls/frame) - watch 8000 Hz CPU load",
            $speedIps, $speedCms, $frameMs, $dispHzRound, $pollsPerFrame)
    } else {
        $tone = 'PASS'
        $headline = [string]::Format($inv,
            "  /  Sat {0:0.00} in/s ({1:0.00} cm/s)  |  {2:0.00} ms frame ({3} Hz)  |  {4:0.00} USB polls/frame",
            $speedIps, $speedCms, $frameMs, $dispHzRound, $pollsPerFrame)
    }

    return [PSCustomObject]@{
        Tone          = $tone
        Headline      = $headline
        SpeedIps      = $speedIps
        SpeedCms      = $speedCms
        FrameMs       = $frameMs
        PollsPerFrame = $pollsPerFrame
    }
}

function Get-HardslateMatchDeckXaml {
    return @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="HARDSLATE - CS2 &amp; FACEIT Hardware Audit &amp; Match Mode"
        Width="1220" Height="780" MinWidth="1120" MinHeight="680"
        WindowStartupLocation="CenterScreen"
        Background="#0A0B0E"
        Foreground="#EDEFF4"
        FontFamily="Segoe UI Variable Text, Segoe UI"
        TextOptions.TextFormattingMode="Display"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True">

    <Window.Resources>
        <!-- Exact hardslate.com Surface, Hairline, Ink & Semantic Tokens -->
        <SolidColorBrush x:Key="BgObsidian" Color="#0A0B0E"/>
        <SolidColorBrush x:Key="BgCard" Color="#101319"/>
        <SolidColorBrush x:Key="BgCardRaised" Color="#131720"/>
        <SolidColorBrush x:Key="BgCardHover" Color="#141821"/>
        <SolidColorBrush x:Key="BgWell" Color="#0C0E13"/>
        <SolidColorBrush x:Key="BgTerminal" Color="#06070A"/>

        <SolidColorBrush x:Key="BorderHairline" Color="#262D3B"/>
        <SolidColorBrush x:Key="BorderStrong" Color="#354054"/>

        <SolidColorBrush x:Key="AccentAmber" Color="#E2A434"/>
        <SolidColorBrush x:Key="AccentAmberBright" Color="#F3BA52"/>
        <SolidColorBrush x:Key="AmberWash" Color="#1CE2A434"/>
        <SolidColorBrush x:Key="AmberWashStrong" Color="#2EE2A434"/>
        <SolidColorBrush x:Key="AmberLine" Color="#61E2A434"/>

        <SolidColorBrush x:Key="TextPrimary" Color="#EDEFF4"/>
        <SolidColorBrush x:Key="TextBody" Color="#AEB7C6"/>
        <SolidColorBrush x:Key="TextSecondary" Color="#9AA4B5"/>
        <SolidColorBrush x:Key="TextMuted" Color="#7D8899"/>

        <SolidColorBrush x:Key="PassText" Color="#84C5A8"/>
        <SolidColorBrush x:Key="PassBg" Color="#1C84C5A8"/>
        <SolidColorBrush x:Key="PassBorder" Color="#5C84C5A8"/>

        <SolidColorBrush x:Key="WarnText" Color="#E2A434"/>
        <SolidColorBrush x:Key="WarnBg" Color="#1CE2A434"/>
        <SolidColorBrush x:Key="WarnBorder" Color="#61E2A434"/>

        <SolidColorBrush x:Key="FailText" Color="#E56464"/>
        <SolidColorBrush x:Key="FailBg" Color="#1CE56464"/>
        <SolidColorBrush x:Key="FailBorder" Color="#61E56464"/>

        <SolidColorBrush x:Key="InfoText" Color="#9AA4B5"/>
        <SolidColorBrush x:Key="InfoBg" Color="#0C0E13"/>
        <SolidColorBrush x:Key="InfoBorder" Color="#262D3B"/>

        <!-- Calm 64px Hairline Architectural Grid & Focal Top Washes -->
        <DrawingBrush x:Key="CanvasGridBrush" TileMode="Tile" Viewport="0,0,64,64" ViewportUnits="Absolute">
            <DrawingBrush.Drawing>
                <GeometryDrawing>
                    <GeometryDrawing.Geometry>
                        <GeometryGroup>
                            <LineGeometry StartPoint="0,0" EndPoint="64,0"/>
                            <LineGeometry StartPoint="0,0" EndPoint="0,64"/>
                        </GeometryGroup>
                    </GeometryDrawing.Geometry>
                    <GeometryDrawing.Pen>
                        <Pen Brush="#14262D3B" Thickness="1"/>
                    </GeometryDrawing.Pen>
                </GeometryDrawing>
            </DrawingBrush.Drawing>
        </DrawingBrush>

        <LinearGradientBrush x:Key="CanvasTopGlowBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#08E2A434" Offset="0"/>
            <GradientStop Color="#000A0B0E" Offset="0.42"/>
        </LinearGradientBrush>

        <LinearGradientBrush x:Key="AmberPanelWashBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#14E2A434" Offset="0"/>
            <GradientStop Color="#00131720" Offset="0.65"/>
        </LinearGradientBrush>

        <LinearGradientBrush x:Key="SagePanelWashBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#1084C5A8" Offset="0"/>
            <GradientStop Color="#00101319" Offset="0.65"/>
        </LinearGradientBrush>

        <LinearGradientBrush x:Key="CrimsonPanelWashBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#12E56464" Offset="0"/>
            <GradientStop Color="#00131720" Offset="0.65"/>
        </LinearGradientBrush>

        <!-- Custom Dark ToolTip (Zero Aero White Popups) -->
        <Style TargetType="ToolTip">
            <Setter Property="Background" Value="#131720"/>
            <Setter Property="Foreground" Value="#EDEFF4"/>
            <Setter Property="BorderBrush" Value="#354054"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,6"/>
            <Setter Property="FontFamily" Value="Segoe UI Variable Text, Segoe UI"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="HasDropShadow" Value="True"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ToolTip">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Secondary Button -->
        <Style TargetType="Button" x:Key="TacticalBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="#101319"/>
            <Setter Property="Foreground" Value="#EDEFF4"/>
            <Setter Property="BorderBrush" Value="#354054"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI Semibold, Segoe UI"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="Height" Value="34"/>
            <Setter Property="Padding" Value="14,0"/>
            <Setter Property="Margin" Value="0,0,8,0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter x:Name="Cp" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#141821"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#E2A434"/>
                                <Setter Property="Foreground" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.84"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.55"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Solid Amber Primary CTA -->
        <Style TargetType="Button" x:Key="PrimaryAmberBtn" BasedOn="{StaticResource TacticalBtn}">
            <Setter Property="Background" Value="#E2A434"/>
            <Setter Property="Foreground" Value="#0A0B0E"/>
            <Setter Property="BorderBrush" Value="#F3BA52"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#F3BA52"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                                <Setter Property="Foreground" Value="#0A0B0E"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Amber Outline Action -->
        <Style TargetType="Button" x:Key="AmberOutlineBtn" BasedOn="{StaticResource TacticalBtn}">
            <Setter Property="Background" Value="#1CE2A434"/>
            <Setter Property="Foreground" Value="#F3BA52"/>
            <Setter Property="BorderBrush" Value="#61E2A434"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#2EE2A434"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                                <Setter Property="Foreground" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Ghost Utility Button -->
        <Style TargetType="Button" x:Key="GhostBtn" BasedOn="{StaticResource TacticalBtn}">
            <Setter Property="Background" Value="#0C0E13"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#141821"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#354054"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Quiet Danger Ghost Button (Rollback) -->
        <Style TargetType="Button" x:Key="DangerGhostBtn" BasedOn="{StaticResource GhostBtn}">
            <Setter Property="Foreground" Value="#7D8899"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#1CE56464"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#E56464"/>
                                <Setter Property="Foreground" Value="#E56464"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#E56464"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Calm Sage Ghost Button (First-Run Strip Dismiss) -->
        <Style TargetType="Button" x:Key="SageGhostBtn" BasedOn="{StaticResource GhostBtn}">
            <Setter Property="Background" Value="#1C84C5A8"/>
            <Setter Property="Foreground" Value="#84C5A8"/>
            <Setter Property="BorderBrush" Value="#5C84C5A8"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#2E84C5A8"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#84C5A8"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#84C5A8"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Quiet Inline Link Button -->
        <Style TargetType="Button" x:Key="LinkBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="10.5"/>
            <Setter Property="Padding" Value="4,2"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="1"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter Property="Foreground" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Header Primary Navigation Tab Button -->
        <Style TargetType="Button" x:Key="NavTabBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0,0,0,2"/>
            <Setter Property="Height" Value="55"/>
            <Setter Property="Padding" Value="10,0"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI Semibold, Segoe UI"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#101319"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Clickable Needs Attention Drift Row Button -->
        <Style TargetType="Button" x:Key="IssueRowBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="0,0,0,1"/>
            <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Padding" Value="20,9"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="RowBd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="2"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <Border x:Name="RowRail" Grid.Column="0" Background="Transparent"/>
                                <Border Grid.Column="1" Padding="{TemplateBinding Padding}">
                                    <ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Center"/>
                                </Border>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="RowBd" Property="Background" Value="#141821"/>
                                <Setter TargetName="RowRail" Property="Background" Value="#E2A434"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="RowBd" Property="Background" Value="#141821"/>
                                <Setter TargetName="RowRail" Property="Background" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="RowBd" Property="Opacity" Value="0.88"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Segmented Control Button (Poll Bench HZ / DPI) -->
        <Style TargetType="Button" x:Key="SegmentBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="#0C0E13"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Height" Value="36"/>
            <Setter Property="Padding" Value="8,0"/>
            <Setter Property="Margin" Value="0,0,6,0"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#354054"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Header Mode Switch Button (Work Desk / Match Mode) -->
        <Style TargetType="Button" x:Key="ModeTabBtn">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#7D8899"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0,0,0,2"/>
            <Setter Property="Height" Value="28"/>
            <Setter Property="Padding" Value="11,0"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI Semibold, Segoe UI"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="10.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="1"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Custom Dark CheckBox -->
        <Style TargetType="CheckBox" x:Key="DarkCheck">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Background="Transparent">
                            <Border x:Name="ChkBox" Width="15" Height="15"
                                    Background="#06070A" BorderBrush="#354054" BorderThickness="1"
                                    CornerRadius="2" Margin="0,0,7,0" VerticalAlignment="Center">
                                <Path x:Name="ChkMark"
                                      Data="M 2.5,7.5 L 6,11 L 12.5,3.5"
                                      Stroke="#F3BA52" StrokeThickness="1.8"
                                      Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="ChkBox" Property="BorderBrush" Value="#E2A434"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="ChkBox" Property="BorderBrush" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="ChkBox" Property="Background" Value="#2EE2A434"/>
                                <Setter TargetName="ChkBox" Property="BorderBrush" Value="#E2A434"/>
                                <Setter TargetName="ChkMark" Property="Visibility" Value="Visible"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Recessed Terminal Input -->
        <Style TargetType="TextBox" x:Key="DarkInput">
            <Setter Property="Background" Value="#06070A"/>
            <Setter Property="Foreground" Value="#EDEFF4"/>
            <Setter Property="CaretBrush" Value="#F3BA52"/>
            <Setter Property="SelectionBrush" Value="#E2A434"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Height" Value="32"/>
            <Setter Property="Padding" Value="10,4"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Style.Triggers>
                <Trigger Property="IsKeyboardFocused" Value="True">
                    <Setter Property="BorderBrush" Value="#E2A434"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <!-- Custom Dark ComboBoxItem (Zero Light Aero Dropdowns) -->
        <Style TargetType="ComboBoxItem" x:Key="DarkComboItem">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#AEB7C6"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="10.5"/>
            <Setter Property="Padding" Value="10,7"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBoxItem">
                        <Border x:Name="ItemBd" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
                            <ContentPresenter VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsHighlighted" Value="True">
                                <Setter TargetName="ItemBd" Property="Background" Value="#141821"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="ItemBd" Property="Background" Value="#2EE2A434"/>
                                <Setter Property="Foreground" Value="#F3BA52"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Foreground" Value="#7D8899"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Custom Dark ComboBox -->
        <Style TargetType="ComboBox" x:Key="DarkCombo">
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Background" Value="#06070A"/>
            <Setter Property="Foreground" Value="#EDEFF4"/>
            <Setter Property="BorderBrush" Value="#354054"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Height" Value="32"/>
            <Setter Property="Padding" Value="10,0,28,0"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="10.5"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <ToggleButton x:Name="ToggleBtn" Focusable="False"
                                          IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"
                                          ClickMode="Press">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Border x:Name="CbBd"
                                                Background="#06070A"
                                                BorderBrush="#354054"
                                                BorderThickness="1"
                                                CornerRadius="2">
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="26"/>
                                                </Grid.ColumnDefinitions>
                                                <Path x:Name="CbArrow" Grid.Column="1"
                                                      Data="M 0,0 L 4,4 L 8,0"
                                                      Stroke="#9AA4B5" StrokeThickness="1.5"
                                                      HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                            </Grid>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsMouseOver" Value="True">
                                                <Setter TargetName="CbBd" Property="Background" Value="#101319"/>
                                                <Setter TargetName="CbBd" Property="BorderBrush" Value="#E2A434"/>
                                                <Setter TargetName="CbArrow" Property="Stroke" Value="#F3BA52"/>
                                            </Trigger>
                                            <Trigger Property="IsChecked" Value="True">
                                                <Setter TargetName="CbBd" Property="BorderBrush" Value="#E2A434"/>
                                                <Setter TargetName="CbArrow" Property="Stroke" Value="#F3BA52"/>
                                            </Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <ContentPresenter x:Name="ContentSite"
                                              IsHitTestVisible="False"
                                              Content="{TemplateBinding SelectionBoxItem}"
                                              ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                                              ContentTemplateSelector="{TemplateBinding ItemTemplateSelector}"
                                              Margin="10,0,28,0"
                                              VerticalAlignment="Center"
                                              HorizontalAlignment="Left"/>
                            <Popup x:Name="PART_Popup"
                                   Placement="Bottom"
                                   IsOpen="{TemplateBinding IsDropDownOpen}"
                                   AllowsTransparency="True"
                                   Focusable="False"
                                   PopupAnimation="None">
                                <Border x:Name="DropDownBorder"
                                        MinWidth="{TemplateBinding ActualWidth}"
                                        MaxHeight="220"
                                        Background="#101319"
                                        BorderBrush="#354054"
                                        BorderThickness="1"
                                        CornerRadius="2"
                                        Margin="0,2,0,0">
                                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                                        <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Contained"/>
                                    </ScrollViewer>
                                </Border>
                            </Popup>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.5"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Matrix Column Header (Custom Dark Template, Zero Aero White Hairlines & Zero Padding Stub) -->
        <Style TargetType="GridViewColumnHeader">
            <Setter Property="Background" Value="#0C0E13"/>
            <Setter Property="Foreground" Value="#7D8899"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="10"/>
            <Setter Property="Padding" Value="12,9"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="0,0,0,1"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="GridViewColumnHeader">
                        <Border x:Name="HdrBd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}"
                                              VerticalAlignment="Center"
                                              RecognizesAccessKey="True"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="Role" Value="Padding">
                                <Setter TargetName="HdrBd" Property="Background" Value="#0C0E13"/>
                                <Setter TargetName="HdrBd" Property="BorderThickness" Value="0,0,0,1"/>
                                <Setter Property="IsHitTestVisible" Value="False"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="HdrBd" Property="Background" Value="#141821"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Geometric Semantic Status Tags -->
        <Style TargetType="Border" x:Key="StatusTagBorder">
            <Setter Property="CornerRadius" Value="2"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="8,3"/>
            <Setter Property="MinWidth" Value="50"/>
            <Setter Property="HorizontalAlignment" Value="Left"/>
            <Setter Property="Background" Value="{StaticResource InfoBg}"/>
            <Setter Property="BorderBrush" Value="{StaticResource InfoBorder}"/>
            <Style.Triggers>
                <DataTrigger Binding="{Binding Status}" Value="PASS">
                    <Setter Property="Background" Value="{StaticResource PassBg}"/>
                    <Setter Property="BorderBrush" Value="{StaticResource PassBorder}"/>
                </DataTrigger>
                <DataTrigger Binding="{Binding Status}" Value="WARN">
                    <Setter Property="Background" Value="{StaticResource WarnBg}"/>
                    <Setter Property="BorderBrush" Value="{StaticResource WarnBorder}"/>
                </DataTrigger>
                <DataTrigger Binding="{Binding Status}" Value="FAIL">
                    <Setter Property="Background" Value="{StaticResource FailBg}"/>
                    <Setter Property="BorderBrush" Value="{StaticResource FailBorder}"/>
                </DataTrigger>
            </Style.Triggers>
        </Style>

        <Style TargetType="TextBlock" x:Key="StatusTagText">
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="10"/>
            <Setter Property="HorizontalAlignment" Value="Center"/>
            <Setter Property="Foreground" Value="{StaticResource InfoText}"/>
            <Style.Triggers>
                <DataTrigger Binding="{Binding Status}" Value="PASS">
                    <Setter Property="Foreground" Value="{StaticResource PassText}"/>
                </DataTrigger>
                <DataTrigger Binding="{Binding Status}" Value="WARN">
                    <Setter Property="Foreground" Value="{StaticResource WarnText}"/>
                </DataTrigger>
                <DataTrigger Binding="{Binding Status}" Value="FAIL">
                    <Setter Property="Foreground" Value="{StaticResource FailText}"/>
                </DataTrigger>
            </Style.Triggers>
        </Style>

        <!-- Machined Obsidian ScrollBar -->
        <Style TargetType="ScrollBar">
            <Setter Property="Width" Value="8"/>
            <Setter Property="MinWidth" Value="8"/>
            <Setter Property="Background" Value="#06070A"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Grid Background="{TemplateBinding Background}">
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.Thumb>
                                    <Thumb>
                                        <Thumb.Template>
                                            <ControlTemplate TargetType="Thumb">
                                                <Border x:Name="ThumbBd" Background="#262D3B" CornerRadius="1" Margin="1,2"/>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="ThumbBd" Property="Background" Value="#354054"/>
                                                    </Trigger>
                                                </ControlTemplate.Triggers>
                                            </ControlTemplate>
                                        </Thumb.Template>
                                    </Thumb>
                                </Track.Thumb>
                            </Track>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="Orientation" Value="Horizontal">
                    <Setter Property="Width" Value="Auto"/>
                    <Setter Property="MinWidth" Value="0"/>
                    <Setter Property="Height" Value="8"/>
                    <Setter Property="MinHeight" Value="8"/>
                    <Setter Property="Template">
                        <Setter.Value>
                            <ControlTemplate TargetType="ScrollBar">
                                <Grid Background="{TemplateBinding Background}">
                                    <Track x:Name="PART_Track" IsDirectionReversed="False">
                                        <Track.Thumb>
                                            <Thumb>
                                                <Thumb.Template>
                                                    <ControlTemplate TargetType="Thumb">
                                                        <Border x:Name="ThumbBdH" Background="#262D3B" CornerRadius="1" Margin="2,1"/>
                                                        <ControlTemplate.Triggers>
                                                            <Trigger Property="IsMouseOver" Value="True">
                                                                <Setter TargetName="ThumbBdH" Property="Background" Value="#354054"/>
                                                            </Trigger>
                                                        </ControlTemplate.Triggers>
                                                    </ControlTemplate>
                                                </Thumb.Template>
                                            </Thumb>
                                        </Track.Thumb>
                                    </Track>
                                </Grid>
                            </ControlTemplate>
                        </Setter.Value>
                    </Setter>
                </Trigger>
            </Style.Triggers>
        </Style>
    </Window.Resources>

    <!-- Root Canvas Backdrop: Obsidian + Soft 64px Hairline Grid + Subtle Top Glow -->
    <Grid Background="#0A0B0E">
        <Rectangle Fill="{StaticResource CanvasGridBrush}" IsHitTestVisible="False"/>
        <Rectangle Fill="{StaticResource CanvasTopGlowBrush}" IsHitTestVisible="False"/>

        <!-- Main Window Layout Shell -->
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="2"/>
                <RowDefinition Height="56"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="34"/>
            </Grid.RowDefinitions>

            <!-- ROW 0: 2px Anodized Top Armed Rail (Steel in Work Desk, Amber in Match Mode) -->
            <Border x:Name="ArmedTopRail" Grid.Row="0" Background="#262D3B"/>

            <!-- ROW 1: Minimal Persistent Header -->
            <Border Grid.Row="1" Background="#EB0A0B0E" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="28,0">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <!-- Left: M12-A Brand Mark, HARDSLATE Wordmark, Profile Chip & Reset Trigger -->
                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Width="28" Height="28" Background="#101319" BorderBrush="#354054" BorderThickness="1" CornerRadius="2" Margin="0,0,10,0" VerticalAlignment="Center">
                            <Viewbox Width="18" Height="20" Stretch="Uniform">
                                <Canvas Width="160" Height="180">
                                    <Path Data="M22,46 L64,25 L64,145 L22,166 Z" Fill="#EDEFF4"/>
                                    <Path Data="M96,35 L138,14 L138,134 L96,155 Z" Fill="#EDEFF4"/>
                                    <Path Data="M22,106 L138,48 L138,78 L22,136 Z" Fill="#E2A434"/>
                                </Canvas>
                            </Viewbox>
                        </Border>
                        <TextBlock x:Name="TxtBrandTitle" Text="HARDSLATE"
                                   FontFamily="Bahnschrift, Segoe UI Semibold, Segoe UI" FontSize="18" FontWeight="Bold"
                                   Foreground="#EDEFF4" VerticalAlignment="Center"/>
                        <Border x:Name="BadgeProfile" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1"
                                CornerRadius="2" Padding="8,3" Margin="12,0,0,0" MaxWidth="168" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtProfileTag" Text="AUTO-SCAN" FontFamily="Cascadia Mono, Consolas"
                                       FontSize="10" FontWeight="SemiBold" Foreground="#9AA4B5"
                                       TextTrimming="CharacterEllipsis"
                                       ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                        </Border>
                        <Button x:Name="BtnResetProfile" Style="{StaticResource GhostBtn}"
                                Height="24" FontSize="10" Padding="8,0" Margin="6,0,0,0"
                                Visibility="Collapsed" Content="AUTO-SCAN"
                                ToolTip="Clear loaded custom profile and return to live hardware auto-scan"/>
                    </StackPanel>

                    <!-- Center-Left: Clean 3-Tab Navigation -->
                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Margin="12,0,0,0">
                        <Border Width="1" Height="20" Background="#262D3B" Margin="0,0,10,0" VerticalAlignment="Center"/>
                        <Button x:Name="BtnNavOverview" Style="{StaticResource NavTabBtn}" Content="OVERVIEW" Margin="0,0,4,0"/>
                        <Button x:Name="BtnNavDiagnostics" Style="{StaticResource NavTabBtn}" Margin="0,0,4,0">
                            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                <TextBlock Text="DIAGNOSTICS" VerticalAlignment="Center"/>
                                <Border x:Name="BadgeNavDiag" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1"
                                        CornerRadius="2" Padding="5,1" Margin="7,0,0,0" VerticalAlignment="Center">
                                    <TextBlock x:Name="TxtNavDiagBadge" Text="0" FontFamily="Cascadia Mono, Consolas"
                                               FontSize="9.5" FontWeight="Bold" Foreground="#7D8899"/>
                                </Border>
                            </StackPanel>
                        </Button>
                        <Button x:Name="BtnNavTuning" Style="{StaticResource NavTabBtn}" Content="TUNING" Margin="0"/>
                    </StackPanel>

                    <!-- Right: Mode Switch Segmented Pill, Admin Status & Safety Trigger -->
                    <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2"
                                Padding="2" Margin="0,0,10,0" VerticalAlignment="Center">
                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnWorkSwitch" Style="{StaticResource ModeTabBtn}" Margin="0,0,2,0" Content="WORK DESK"/>
                                <Button x:Name="BtnMatchSwitch" Style="{StaticResource ModeTabBtn}" Margin="0" Content="MATCH MODE"/>
                            </StackPanel>
                        </Border>
                        <Button x:Name="BtnAdmin" Style="{StaticResource TacticalBtn}" Height="30" Padding="10,0"
                                FontSize="10.5" Margin="0,0,8,0" Content="ELEVATE ADMIN"/>
                        <Button x:Name="BtnPrivacyToggle" Style="{StaticResource GhostBtn}" Height="30" Padding="10,0"
                                FontSize="10.5" Margin="0" Content="SAFETY"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 2: Primary Tabbed Workspace Host -->
            <Grid Grid.Row="2">
                <!-- VIEW 1: OVERVIEW (Default Calm Launch View) -->
                <ScrollViewer x:Name="ViewOverview" Visibility="Visible"
                              VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <Border Padding="28,16,28,14"
                            MinHeight="{Binding ViewportHeight, RelativeSource={RelativeSource AncestorType=ScrollViewer}}">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>

                        <!-- Row 0 Notice Stack: First-Run Trust Strip + One-Time Dismissible G HUB -> OMM Prompt -->
                        <StackPanel Grid.Row="0">
                            <!-- First-Run Slim Sage Reassurance Strip (Only when trustNoticeDismissed is False) -->
                            <Border x:Name="StripTrustFirstRun" Visibility="Collapsed"
                                    Background="#101319" BorderBrush="#5C84C5A8" BorderThickness="1" CornerRadius="2"
                                    Margin="0,0,0,12">
                                <Grid Background="{StaticResource SagePanelWashBrush}">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="2"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <Border Grid.Column="0" Background="#84C5A8"/>
                                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Margin="14,6,12,6">
                                        <Border Background="{StaticResource PassBg}" BorderBrush="{StaticResource PassBorder}"
                                                BorderThickness="1" CornerRadius="2" Padding="7,2" Margin="0,0,10,0" VerticalAlignment="Center">
                                            <TextBlock Text="READ-ONLY" FontFamily="Cascadia Mono, Consolas" FontSize="9.5"
                                                       FontWeight="Bold" Foreground="#84C5A8"/>
                                        </Border>
                                        <TextBlock Text="Ring-3 only, zero uploads, VAC &amp; FACEIT AC safe. Nothing changes until you apply."
                                                   FontSize="11.5" Foreground="#AEB7C6" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                                    </StackPanel>
                                    <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,4,12,4">
                                        <Button x:Name="BtnTrustDetails" Style="{StaticResource LinkBtn}" Content="DETAILS" Margin="0,0,10,0"/>
                                        <Button x:Name="BtnStripInspectScript" Style="{StaticResource LinkBtn}" Content="INSPECT SCRIPT" Margin="0,0,12,0"/>
                                        <Button x:Name="BtnStripDismissTrust" Style="{StaticResource SageGhostBtn}"
                                                Height="24" Padding="11,0" FontSize="10" Margin="0" Content="GOT IT"/>
                                    </StackPanel>
                                </Grid>
                            </Border>

                            <!-- One-Time Dismissible Logitech G HUB -> Onboard Memory Manager Strip (Only when G HUB detected) -->
                            <Border x:Name="StripGhubOmmPrompt" Visibility="Collapsed"
                                    Background="#101319" BorderBrush="#66E2A434" BorderThickness="1" CornerRadius="2"
                                    Margin="0,0,0,12">
                                <Grid Background="{StaticResource AmberPanelWashBrush}">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="2"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <Border Grid.Column="0" Background="#E2A434"/>
                                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Margin="14,6,12,6">
                                        <Border Background="{StaticResource WarnBg}" BorderBrush="{StaticResource WarnBorder}"
                                                BorderThickness="1" CornerRadius="2" Padding="7,2" Margin="0,0,10,0" VerticalAlignment="Center">
                                            <TextBlock Text="G HUB DETECTED" FontFamily="Cascadia Mono, Consolas" FontSize="9.5"
                                                       FontWeight="Bold" Foreground="#E2A434"/>
                                        </Border>
                                        <TextBlock Text="Replace Logitech G HUB with portable Onboard Memory Manager (OMM) to cut background daemons &amp; HID stalls."
                                                   FontSize="11.5" Foreground="#EDEFF4" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                                    </StackPanel>
                                    <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,4,12,4">
                                        <Button x:Name="BtnStripOpenGhubOmm" Style="{StaticResource AmberOutlineBtn}"
                                                Height="24" Padding="11,0" FontSize="10" Margin="0,0,8,0" Content="WHY OMM &amp; MIGRATE -&gt;"/>
                                        <Button x:Name="BtnStripDismissGhubOmm" Style="{StaticResource GhostBtn}"
                                                Height="24" Padding="10,0" FontSize="10" Margin="0" Content="DISMISS"/>
                                    </StackPanel>
                                </Grid>
                            </Border>
                        </StackPanel>

                        <!-- Top Band: Aligned Swiss 2-Column Grid (1.48* Hero | 18px Gutter | 1* Match Mode) -->
                        <Grid Grid.Row="1">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="1.48*"/>
                                <ColumnDefinition Width="18"/>
                                <ColumnDefinition Width="1*"/>
                            </Grid.ColumnDefinitions>

                            <!-- TOP-LEFT: Focal Readiness Hero Card (#131720 Raised Surface) -->
                            <Border Grid.Column="0" Background="#131720" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="2"/>
                                        <RowDefinition Height="*"/>
                                        <RowDefinition Height="Auto"/>
                                    </Grid.RowDefinitions>

                                    <Border x:Name="HeroTopRail" Grid.Row="0" Background="#E2A434"/>

                                    <Grid x:Name="HeroWashOverlay" Grid.Row="1" Background="{StaticResource AmberPanelWashBrush}">
                                        <Grid Margin="24,14,24,12">
                                            <Grid.RowDefinitions>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                            </Grid.RowDefinitions>

                                            <!-- Kicker & Quiet Rescan -->
                                            <Grid Grid.Row="0">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBlock Grid.Column="0" Text="SYSTEM READINESS"
                                                           FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold"
                                                           Foreground="#7D8899" VerticalAlignment="Center"/>
                                                <Button x:Name="BtnOverviewRescan" Grid.Column="1" Style="{StaticResource GhostBtn}"
                                                        Height="26" Padding="11,0" FontSize="10" Margin="0" Content="RESCAN"
                                                        ToolTip="Re-run live hardware &amp; OS audit (F5)"/>
                                            </Grid>

                                            <!-- Calm Verdict Headline -->
                                            <TextBlock x:Name="TxtHeroVerdict" Grid.Row="1" Text="Scanning Hardware..."
                                                       FontFamily="Bahnschrift, Segoe UI Semibold, Segoe UI" FontSize="25" FontWeight="Bold"
                                                       Foreground="#EDEFF4" Margin="0,5,0,2"/>

                                            <!-- 1-Line Contextual Summary -->
                                            <TextBlock x:Name="TxtHeroSummary" Grid.Row="2"
                                                       Text="Evaluating silicon, power, memory, USB, audio, network, and CS2 posture."
                                                       FontSize="12" Foreground="#AEB7C6" Margin="0,0,0,11" TextTrimming="CharacterEllipsis"/>

                                            <!-- Slim 6px Proportional Segmented Health Bar -->
                                            <Border Grid.Row="3" Height="6" Background="#06070A" BorderBrush="#262D3B"
                                                    BorderThickness="1" CornerRadius="1" Margin="0,0,0,9">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition x:Name="PassBarCol" Width="1*"/>
                                                        <ColumnDefinition x:Name="WarnBarCol" Width="0"/>
                                                        <ColumnDefinition x:Name="FailBarCol" Width="0"/>
                                                    </Grid.ColumnDefinitions>
                                                    <Border Grid.Column="0" Background="#84C5A8"/>
                                                    <Border Grid.Column="1" Background="#E2A434"/>
                                                    <Border Grid.Column="2" Background="#E56464"/>
                                                </Grid>
                                            </Border>

                                            <!-- Inline Semantic Counts Strip -->
                                            <Grid Grid.Row="4">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                                                    <Border Width="6" Height="6" Background="#84C5A8" CornerRadius="1" Margin="0,0,6,0" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="TxtPass" Text="PASS --" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="11" FontWeight="Bold" Foreground="#84C5A8" Margin="0,0,18,0" VerticalAlignment="Center"/>

                                                    <Button x:Name="BtnHeroWarn" Style="{StaticResource LinkBtn}" Padding="2,1" Margin="0,0,14,0"
                                                            ToolTip="Filter warning items in Diagnostics">
                                                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                                            <Border Width="6" Height="6" Background="#E2A434" CornerRadius="1" Margin="0,0,6,0" VerticalAlignment="Center"/>
                                                            <TextBlock x:Name="TxtWarn" Text="WARN --" FontFamily="Cascadia Mono, Consolas"
                                                                       FontSize="11" FontWeight="Bold" Foreground="#E2A434" VerticalAlignment="Center"/>
                                                        </StackPanel>
                                                    </Button>

                                                    <Button x:Name="BtnHeroFail" Style="{StaticResource LinkBtn}" Padding="2,1"
                                                            ToolTip="Filter failed items in Diagnostics">
                                                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                                            <Border Width="6" Height="6" Background="#E56464" CornerRadius="1" Margin="0,0,6,0" VerticalAlignment="Center"/>
                                                            <TextBlock x:Name="TxtFail" Text="FAIL --" FontFamily="Cascadia Mono, Consolas"
                                                                       FontSize="11" FontWeight="Bold" Foreground="#E56464" VerticalAlignment="Center"/>
                                                        </StackPanel>
                                                    </Button>
                                                </StackPanel>
                                                <TextBlock x:Name="TxtTotalChecks" Grid.Column="1" Text="-- total checks"
                                                           FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#7D8899" VerticalAlignment="Center"/>
                                            </Grid>
                                        </Grid>
                                        <!-- Subtle 8x8 Machined Corner L-Ticks -->
                                        <Border Width="8" Height="8" BorderBrush="#59E2A434" BorderThickness="1,0,0,1" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="6,0,0,6" IsHitTestVisible="False"/>
                                        <Border Width="8" Height="8" BorderBrush="#59E2A434" BorderThickness="0,0,1,1" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,6,6" IsHitTestVisible="False"/>
                                    </Grid>

                                    <!-- Integrated Quiet Hardware Spec Footer Strip (Split Model + Right-Aligned Spec Meta) -->
                                    <Border Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="22,9">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>

                                            <StackPanel x:Name="BayCpuBox" Grid.Column="0" Background="Transparent">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="Auto"/>
                                                        <ColumnDefinition Width="*"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="CPU" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="TxtBayCpuMeta" Grid.Column="1" Text="" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#9AA4B5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="6,0,0,0" TextTrimming="CharacterEllipsis"/>
                                                </Grid>
                                                <TextBlock x:Name="TxtBayCpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4"
                                                           Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                            <Border Grid.Column="1" Width="1" Background="#262D3B" Margin="10,2"/>

                                            <StackPanel x:Name="BayGpuBox" Grid.Column="2" Background="Transparent">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="Auto"/>
                                                        <ColumnDefinition Width="*"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="GPU" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="TxtBayGpuMeta" Grid.Column="1" Text="" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#9AA4B5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="6,0,0,0" TextTrimming="CharacterEllipsis"/>
                                                </Grid>
                                                <TextBlock x:Name="TxtBayGpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4"
                                                           Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                            <Border Grid.Column="3" Width="1" Background="#262D3B" Margin="10,2"/>

                                            <StackPanel x:Name="BayDispBox" Grid.Column="4" Background="Transparent">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="Auto"/>
                                                        <ColumnDefinition Width="*"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="DISPLAY" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="TxtBayDispMeta" Grid.Column="1" Text="" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#9AA4B5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="6,0,0,0" TextTrimming="CharacterEllipsis"/>
                                                </Grid>
                                                <TextBlock x:Name="TxtBayDisp" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4"
                                                           Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                            <Border Grid.Column="5" Width="1" Background="#262D3B" Margin="10,2"/>

                                            <StackPanel x:Name="BayAudioBox" Grid.Column="6" Background="Transparent">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="Auto"/>
                                                        <ColumnDefinition Width="*"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock Grid.Column="0" Text="AUDIO" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                    <TextBlock x:Name="TxtBayAudioMeta" Grid.Column="1" Text="" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#9AA4B5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="6,0,0,0" TextTrimming="CharacterEllipsis"/>
                                                </Grid>
                                                <TextBlock x:Name="TxtBayAudio" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4"
                                                           Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                        </Grid>
                                    </Border>
                                </Grid>
                            </Border>

                            <!-- TOP-RIGHT: Session / Match Mode Card (#101319 Quiet Card) -->
                            <Border Grid.Column="2" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="2"/>
                                        <RowDefinition Height="*"/>
                                    </Grid.RowDefinitions>
                                    <Border x:Name="MatchCardTopRail" Grid.Row="0" Background="#262D3B"/>
                                    <Grid Grid.Row="1">
                                        <Rectangle x:Name="MatchCardWash" Fill="{StaticResource AmberPanelWashBrush}" Visibility="Collapsed" IsHitTestVisible="False"/>
                                        <Grid Margin="22,14,22,14">
                                            <Grid.RowDefinitions>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="*"/>
                                                <RowDefinition Height="Auto"/>
                                            </Grid.RowDefinitions>

                                            <Grid Grid.Row="0">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBlock Grid.Column="0" Text="SESSION MODE" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                <Border x:Name="BadgeMatchPosture" Grid.Column="1" Background="#0C0E13" BorderBrush="#262D3B"
                                                        BorderThickness="1" CornerRadius="2" Padding="8,2" VerticalAlignment="Center">
                                                    <TextBlock x:Name="TxtMatchPosture" Text="WORK DESK" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="9.5" FontWeight="Bold" Foreground="#9AA4B5"/>
                                                </Border>
                                            </Grid>

                                            <StackPanel Grid.Row="1" Margin="0,8,0,0">
                                                <TextBlock x:Name="TxtMatchTitle" Text="Daily Work Desk"
                                                           FontSize="16" FontWeight="SemiBold" Foreground="#EDEFF4"/>
                                                <TextBlock x:Name="TxtMatchDesc" Text="Standard desktop posture. Arm Match Mode before CS2."
                                                           FontSize="11.5" Foreground="#9AA4B5" Margin="0,3,0,0" TextWrapping="Wrap"/>
                                            </StackPanel>

                                            <Border Grid.Row="2" Height="1" Background="#262D3B" Margin="0,11,0,10"/>

                                            <StackPanel Grid.Row="3" Orientation="Horizontal" VerticalAlignment="Top">
                                                <CheckBox x:Name="ChkFenceVoip" Style="{StaticResource DarkCheck}" Content="Fence Discord" IsChecked="True" Margin="0,0,18,0"/>
                                                <CheckBox x:Name="ChkCloseBrowsers" Style="{StaticResource DarkCheck}" Content="Trim Browsers" IsChecked="False"/>
                                            </StackPanel>

                                            <Grid Grid.Row="4" Margin="0,12,0,0" VerticalAlignment="Bottom">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <Button x:Name="BtnMatchCardToggle" Grid.Column="0" Style="{StaticResource TacticalBtn}"
                                                        Height="32" Margin="0,0,8,0" Content="ARM MATCH MODE"/>
                                                <Button x:Name="BtnShortcut" Grid.Column="1" Style="{StaticResource GhostBtn}"
                                                        Height="32" Padding="12,0" FontSize="10.5" Margin="0" Content="DESKTOP SHORTCUT"
                                                        ToolTip="Create a Desktop shortcut to toggle Match Mode directly"/>
                                            </Grid>
                                        </Grid>
                                    </Grid>
                                </Grid>
                            </Border>
                        </Grid>

                        <!-- Bottom Band: Same Aligned Swiss 2-Column Grid (1.48* Needs Attention | 18px Gutter | 1* Baseline Workflow) -->
                        <Grid Grid.Row="2" Margin="0,14,0,0">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="1.48*"/>
                                <ColumnDefinition Width="18"/>
                                <ColumnDefinition Width="1*"/>
                            </Grid.ColumnDefinitions>

                            <!-- BOTTOM-LEFT: Needs Attention Card -->
                            <Border Grid.Column="0" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="Auto"/>
                                        <RowDefinition Height="*"/>
                                        <RowDefinition Height="Auto"/>
                                    </Grid.RowDefinitions>

                                    <Border Grid.Row="0" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="22,10">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                                                <TextBlock Text="NEEDS ATTENTION" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                <Border x:Name="BadgeAttention" Background="{StaticResource WarnBg}" BorderBrush="{StaticResource WarnBorder}"
                                                        BorderThickness="1" CornerRadius="2" Padding="7,2" Margin="10,0,0,0" VerticalAlignment="Center">
                                                    <TextBlock x:Name="TxtAttentionCount" Text="0 DRIFT" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="9.5" FontWeight="Bold" Foreground="#E2A434"/>
                                                </Border>
                                            </StackPanel>
                                            <Button x:Name="BtnViewAllChecks" Grid.Column="1" Style="{StaticResource LinkBtn}"
                                                    Content="Inspect all checks ->" VerticalAlignment="Center"/>
                                        </Grid>
                                    </Border>

                                    <Grid Grid.Row="1">
                                        <!-- Calm Sage Empty State (Visible when 0 FAIL & 0 WARN) -->
                                        <Border x:Name="EmptyAttentionState" Visibility="Collapsed" Background="{StaticResource SagePanelWashBrush}" Padding="28,24">
                                            <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
                                                <Border Width="34" Height="34" Background="{StaticResource PassBg}" BorderBrush="{StaticResource PassBorder}"
                                                        BorderThickness="1" CornerRadius="2" HorizontalAlignment="Center" Margin="0,0,0,12">
                                                    <Path Data="M 9,17 L 15,23 L 25,11" Stroke="#84C5A8" StrokeThickness="2.2"
                                                          StrokeStartLineCap="Square" StrokeEndLineCap="Square"/>
                                                </Border>
                                                <TextBlock Text="Zero drift detected across all checks"
                                                           FontSize="14" FontWeight="SemiBold" Foreground="#EDEFF4" HorizontalAlignment="Center"/>
                                                <TextBlock Text="Hardware, Windows baseline, and CS2 posture are compliant."
                                                           FontSize="11.5" Foreground="#9AA4B5" HorizontalAlignment="Center" Margin="0,5,0,0"/>
                                            </StackPanel>
                                        </Border>

                                        <!-- Top Prioritized Drift Rows (Max 4 + overflow link) -->
                                        <ScrollViewer x:Name="ScrollTopIssues" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                                            <StackPanel x:Name="PanelTopIssues"/>
                                        </ScrollViewer>
                                    </Grid>

                                    <!-- Card Footer: Poll Bench Status Prompt + Drift Filter Shortcut -->
                                    <Border Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="22,9">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                                                <TextBlock x:Name="TxtPollPrompt" Text="Mouse Poll Bench not run yet"
                                                           FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                <Button x:Name="BtnJumpPollBench" Style="{StaticResource LinkBtn}"
                                                        Foreground="#E2A434" Margin="8,0,0,0" Content="Open Tuning ->"/>
                                            </StackPanel>
                                            <Button x:Name="BtnViewDriftOnly" Grid.Column="1" Style="{StaticResource LinkBtn}"
                                                    Content="View drift only ->" VerticalAlignment="Center"/>
                                        </Grid>
                                    </Border>
                                </Grid>
                            </Border>

                            <!-- BOTTOM-RIGHT: Guided 1-2-3 Baseline Workflow Card -->
                            <Border Grid.Column="2" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="Auto"/>
                                        <RowDefinition Height="*"/>
                                        <RowDefinition Height="Auto"/>
                                    </Grid.RowDefinitions>

                                    <Border Grid.Row="0" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="22,7">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <StackPanel Grid.Column="0" Orientation="Vertical" VerticalAlignment="Center">
                                                <TextBlock Text="BASELINE WORKFLOW" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10" FontWeight="Bold" Foreground="#7D8899"/>
                                                <TextBlock x:Name="TxtWorkflowMode" Text="AUTO-SCAN" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="9.5" FontWeight="SemiBold" Foreground="#9AA4B5"
                                                           Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                                            </StackPanel>
                                            <Button x:Name="BtnCompileLocalProfile" Grid.Column="1" Style="{StaticResource AmberOutlineBtn}"
                                                    Height="24" Padding="9,0" FontSize="9.5" Margin="10,0,0,0" VerticalAlignment="Center" Content="AUTO-COMPILE"
                                                    ToolTip="Compile a deterministic rig profile locally from live silicon, USB, PCIe, NIC, display, audio, and CS2 telemetry"/>
                                        </Grid>
                                    </Border>

                                    <!-- 3 Guided Workflow Steps (Top-Aligned to Row 1 of Needs Attention) -->
                                    <StackPanel Grid.Row="1" Margin="22,2,22,4" VerticalAlignment="Top">
                                        <!-- Step 01 -->
                                        <Border BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="0,10">
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="24"/>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="144"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBlock x:Name="TxtStep01" Grid.Column="0" Text="01" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10.5" FontWeight="Bold" Foreground="#E2A434" VerticalAlignment="Center"/>
                                                <StackPanel Grid.Column="1" Margin="0,0,10,0" VerticalAlignment="Center">
                                                    <TextBlock Text="Export Intake" FontSize="13" FontWeight="SemiBold" Foreground="#EDEFF4"/>
                                                    <TextBlock Text="Anonymized snapshot to Desktop" FontSize="11" Foreground="#9AA4B5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                                                </StackPanel>
                                                <Button x:Name="BtnExportIntake" Grid.Column="2" Style="{StaticResource PrimaryAmberBtn}"
                                                        Height="32" Margin="0" Padding="8,0" FontSize="10.5" Content="1. EXPORT INTAKE"/>
                                            </Grid>
                                        </Border>

                                        <!-- Step 02 -->
                                        <Border BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="0,10">
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="24"/>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="144"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBlock x:Name="TxtStep02" Grid.Column="0" Text="02" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10.5" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                <StackPanel Grid.Column="1" Margin="0,0,10,0" VerticalAlignment="Center">
                                                    <TextBlock Text="Load Profile" FontSize="13" FontWeight="SemiBold" Foreground="#EDEFF4"/>
                                                    <TextBlock Text="Import compiled hardware JSON" FontSize="11" Foreground="#9AA4B5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                                                </StackPanel>
                                                <Button x:Name="BtnLoadProfile" Grid.Column="2" Style="{StaticResource TacticalBtn}"
                                                        Height="32" Margin="0" Padding="8,0" FontSize="10.5" Content="2. LOAD PROFILE"/>
                                            </Grid>
                                        </Border>

                                        <!-- Step 03 -->
                                        <Border Padding="0,10">
                                            <StackPanel>
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="24"/>
                                                        <ColumnDefinition Width="*"/>
                                                        <ColumnDefinition Width="144"/>
                                                    </Grid.ColumnDefinitions>
                                                    <TextBlock x:Name="TxtStep03" Grid.Column="0" Text="03" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="10.5" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                                    <StackPanel Grid.Column="1" Margin="0,0,10,0" VerticalAlignment="Center">
                                                        <TextBlock Text="Apply Baseline" FontSize="13" FontWeight="SemiBold" Foreground="#EDEFF4"/>
                                                        <TextBlock Text="Preview diff, snapshot &amp; lock OS/audio" FontSize="11" Foreground="#9AA4B5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                                                    </StackPanel>
                                                    <Button x:Name="BtnEnforce" Grid.Column="2" Style="{StaticResource AmberOutlineBtn}"
                                                            Height="32" Margin="0" Padding="8,0" FontSize="10.5" Content="3. APPLY BASELINE"/>
                                                </Grid>
                                                <CheckBox x:Name="ChkManageCs2Autoexec" Style="{StaticResource DarkCheck}" IsChecked="False"
                                                          FontSize="10.5" Margin="24,8,0,0"
                                                          Content="Opt-in: Manage CS2 engine block in autoexec.cfg"
                                                          ToolTip="Off by default. Inserts only a 4-line delimited engine block while preserving 100% of existing player lines byte-for-byte."/>
                                            </StackPanel>
                                        </Border>
                                    </StackPanel>

                                    <!-- Quiet Utility Footer: Preview Dry-Run, Change Receipt & Safely Separated Rollback -->
                                    <Border Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="22,9">
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="8"/>
                                                <ColumnDefinition Width="Auto"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <Button x:Name="BtnDryRun" Grid.Column="0" Style="{StaticResource GhostBtn}"
                                                    Height="28" Padding="10,0" FontSize="10" Margin="0" Content="PREVIEW (-WHATIF)"
                                                    ToolTip="Simulate baseline changes safely without writing to Windows"/>
                                            <Button x:Name="BtnChangeReceipt" Grid.Column="2" Style="{StaticResource GhostBtn}"
                                                    Height="28" Padding="10,0" FontSize="10" Margin="0" Content="CHANGE RECEIPT"
                                                    ToolTip="Inspect last before/after change ledger and rollback snapshot status"/>
                                            <Button x:Name="BtnRollback" Grid.Column="4" Style="{StaticResource DangerGhostBtn}"
                                                    Height="28" Padding="10,0" FontSize="10" Margin="0" Content="ROLLBACK"
                                                    ToolTip="Restore immutable pre-HARDSLATE golden snapshot (Windows, PCIe/NIC, audio, power, and CS2 files)"/>
                                        </Grid>
                                    </Border>
                                </Grid>
                            </Border>
                        </Grid>
                        </Grid>
                    </Border>
                </ScrollViewer>

                <!-- VIEW 2: DIAGNOSTICS (Full-Width 34-Row Audit Matrix & Selected Check Inspector) -->
                <Grid x:Name="ViewDiagnostics" Visibility="Collapsed" Margin="28,20,28,20">
                    <Border Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>

                            <!-- Clean Top Filter Toolbar -->
                            <Border Grid.Row="0" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="20,12">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>

                                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,18,0">
                                        <TextBlock Text="HARDWARE &amp; OS CHECKS" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="11" FontWeight="Bold" Foreground="#EDEFF4" VerticalAlignment="Center"/>
                                        <TextBlock x:Name="TxtFilterCount" Text="0 of 0" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10.5" Foreground="#7D8899" VerticalAlignment="Center" Margin="12,0,0,0"/>
                                    </StackPanel>

                                    <Grid Grid.Column="1">
                                        <TextBox x:Name="TxtFilter" Style="{StaticResource DarkInput}" Height="32" Padding="10,4"/>
                                        <TextBlock x:Name="TxtFilterHint" Text="Filter area, check, or live reading... (Ctrl+F)"
                                                   FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#7D8899"
                                                   VerticalAlignment="Center" Margin="11,0,0,0" IsHitTestVisible="False"/>
                                    </Grid>

                                    <StackPanel Grid.Column="2" Orientation="Horizontal" Margin="16,0,0,0" VerticalAlignment="Center">
                                        <CheckBox x:Name="ChkIssuesOnly" Style="{StaticResource DarkCheck}" Content="Drift Only" Margin="0,0,16,0"/>
                                        <Button x:Name="BtnRefresh" Style="{StaticResource TacticalBtn}" Height="32" Margin="0" Padding="14,0" Content="RESCAN"/>
                                    </StackPanel>
                                </Grid>
                            </Border>

                            <!-- Full-Width Airy Audit Matrix -->
                            <ListView x:Name="LvChecks" Grid.Row="1" Background="#101319" BorderThickness="0" Foreground="#EDEFF4"
                                      ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                                      VirtualizingPanel.IsVirtualizing="True">
                                <ListView.ItemContainerStyle>
                                    <Style TargetType="ListViewItem">
                                        <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
                                        <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
                                        <Setter Property="Padding" Value="8,10"/>
                                        <Setter Property="Background" Value="Transparent"/>
                                        <Setter Property="BorderBrush" Value="#262D3B"/>
                                        <Setter Property="BorderThickness" Value="0,0,0,1"/>
                                        <Setter Property="Template">
                                            <Setter.Value>
                                                <ControlTemplate TargetType="ListViewItem">
                                                    <Border x:Name="RowBd"
                                                            Background="{TemplateBinding Background}"
                                                            BorderBrush="{TemplateBinding BorderBrush}"
                                                            BorderThickness="{TemplateBinding BorderThickness}">
                                                        <Grid>
                                                            <Grid.ColumnDefinitions>
                                                                <ColumnDefinition Width="2"/>
                                                                <ColumnDefinition Width="*"/>
                                                            </Grid.ColumnDefinitions>
                                                            <Border x:Name="RowRail" Grid.Column="0" Background="Transparent"/>
                                                            <Border Grid.Column="1" Padding="{TemplateBinding Padding}">
                                                                <GridViewRowPresenter VerticalAlignment="Center"/>
                                                            </Border>
                                                        </Grid>
                                                    </Border>
                                                    <ControlTemplate.Triggers>
                                                        <Trigger Property="IsMouseOver" Value="True">
                                                            <Setter TargetName="RowBd" Property="Background" Value="#141821"/>
                                                        </Trigger>
                                                        <Trigger Property="IsSelected" Value="True">
                                                            <Setter TargetName="RowBd" Property="Background" Value="#131720"/>
                                                            <Setter TargetName="RowRail" Property="Background" Value="#E2A434"/>
                                                        </Trigger>
                                                    </ControlTemplate.Triggers>
                                                </ControlTemplate>
                                            </Setter.Value>
                                        </Setter>
                                    </Style>
                                </ListView.ItemContainerStyle>
                                <ListView.View>
                                    <GridView>
                                        <GridViewColumn Header="STATUS" Width="82">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <Border Style="{StaticResource StatusTagBorder}" Margin="6,0,6,0">
                                                        <TextBlock Text="{Binding Status}" Style="{StaticResource StatusTagText}"/>
                                                    </Border>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                        <GridViewColumn Header="AREA" Width="108">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <TextBlock Text="{Binding Domain}" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="10.5" FontWeight="SemiBold" Foreground="#9AA4B5"
                                                               VerticalAlignment="Center" Margin="4,0,8,0"/>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                        <GridViewColumn Header="CHECK" Width="268">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <TextBlock Text="{Binding Check}" FontSize="12.5" FontWeight="SemiBold"
                                                               Foreground="#EDEFF4" VerticalAlignment="Center" Margin="4,0,12,0"
                                                               TextTrimming="CharacterEllipsis" ToolTip="{Binding Check}"/>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                        <GridViewColumn x:Name="ColDetail" Header="LIVE READING" Width="660">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <TextBlock Text="{Binding Detail}" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="11.5" Foreground="#AEB7C6" VerticalAlignment="Center"
                                                               Margin="4,0,12,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Detail}"/>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                    </GridView>
                                </ListView.View>
                            </ListView>

                            <!-- Docked Selected Check Inspector (Dynamic 3px Semantic Left Rail) -->
                            <Border x:Name="BorderInspector" Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="3"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Border x:Name="InspectorAccentRail" Grid.Column="0" Background="#354054"/>

                                    <Grid Grid.Column="1" Margin="20,14">
                                        <Grid.RowDefinitions>
                                            <RowDefinition Height="Auto"/>
                                            <RowDefinition Height="Auto"/>
                                            <RowDefinition Height="Auto"/>
                                        </Grid.RowDefinitions>

                                        <Grid Grid.Row="0" Margin="0,0,0,8">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <WrapPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,12,0">
                                                <TextBlock Text="SELECTED CHECK INSPECTOR" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                                <Border x:Name="BadgeInspectorStatus" CornerRadius="2" BorderThickness="1" Padding="7,2" MinWidth="46"
                                                        Background="{StaticResource InfoBg}" BorderBrush="{StaticResource InfoBorder}"
                                                        VerticalAlignment="Center" Margin="0,0,10,0">
                                                    <TextBlock x:Name="TxtInspectorStatus" Text="INFO" FontFamily="Cascadia Mono, Consolas"
                                                               FontSize="10" FontWeight="Bold" Foreground="{StaticResource InfoText}" HorizontalAlignment="Center"/>
                                                </Border>
                                                <TextBlock x:Name="TxtInspectorDomain" Text="AREA" FontFamily="Cascadia Mono, Consolas"
                                                           FontSize="10.5" FontWeight="Bold" Foreground="#9AA4B5" VerticalAlignment="Center"/>
                                                <TextBlock Text="  /  " FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#354054" VerticalAlignment="Center"/>
                                                <TextBlock x:Name="TxtInspectorCheck" Text="Select a check row" FontSize="13" FontWeight="SemiBold"
                                                           Foreground="#EDEFF4" VerticalAlignment="Center" TextWrapping="Wrap"/>
                                            </WrapPanel>
                                            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                                <Button x:Name="BtnInspectGhubOmm" Style="{StaticResource AmberOutlineBtn}" Visibility="Collapsed"
                                                        Height="28" Padding="12,0" Margin="0,0,8,0" FontSize="10.5" VerticalAlignment="Center" Content="MIGRATE TO OMM -&gt;"/>
                                                <Button x:Name="BtnCopyCheck" Style="{StaticResource GhostBtn}"
                                                        Height="28" Padding="12,0" Margin="0" FontSize="10.5" VerticalAlignment="Center" Content="COPY CHECK"/>
                                            </StackPanel>
                                        </Grid>

                                        <Grid Grid.Row="1" Margin="0,0,0,6">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="76"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Grid.Column="0" Text="READING" FontFamily="Cascadia Mono, Consolas"
                                                       FontSize="10" FontWeight="Bold" Foreground="#7D8899" Margin="0,2,0,0"/>
                                            <TextBlock x:Name="TxtInspectorDetail" Grid.Column="1" Text="--" FontFamily="Cascadia Mono, Consolas"
                                                       FontSize="11.5" Foreground="#EDEFF4" TextWrapping="Wrap"/>
                                        </Grid>

                                        <Grid Grid.Row="2">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="76"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Grid.Column="0" Text="ACTION" FontFamily="Cascadia Mono, Consolas"
                                                       FontSize="10" FontWeight="Bold" Foreground="#E2A434" Margin="0,2,0,0"/>
                                            <TextBlock x:Name="TxtInspectorFixHint" Grid.Column="1" Text="--" FontSize="12"
                                                       Foreground="#AEB7C6" TextWrapping="Wrap"/>
                                        </Grid>
                                    </Grid>
                                </Grid>
                            </Border>
                        </Grid>
                    </Border>
                </Grid>

                <!-- VIEW 3: TUNING (Dedicated Mouse Poll Bench & CS2 Writable Prefs Workspace) -->
                <ScrollViewer x:Name="ViewTuning" Visibility="Collapsed"
                              VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <StackPanel Margin="28,22,28,20">
                        <!-- Contextual Logitech G HUB -> Onboard Memory Manager Banner (Only visible when G HUB detected) -->
                        <Border x:Name="StripTuningGhubOmm" Visibility="Collapsed"
                                Background="#101319" BorderBrush="#66E2A434" BorderThickness="1" CornerRadius="2"
                                Margin="0,0,0,14">
                            <Grid Background="{StaticResource AmberPanelWashBrush}">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="2"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <Border Grid.Column="0" Background="#E2A434"/>
                                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Margin="14,7,12,7">
                                    <Border Background="{StaticResource WarnBg}" BorderBrush="{StaticResource WarnBorder}"
                                            BorderThickness="1" CornerRadius="2" Padding="7,2" Margin="0,0,10,0" VerticalAlignment="Center">
                                        <TextBlock Text="G HUB DETECTED" FontFamily="Cascadia Mono, Consolas" FontSize="9.5"
                                                   FontWeight="Bold" Foreground="#E2A434"/>
                                    </Border>
                                    <TextBlock Text="Logitech G HUB is active/installed. Switch to portable Onboard Memory Manager (OMM) for zero-daemon mouse polling."
                                               FontSize="11.5" Foreground="#EDEFF4" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                                </StackPanel>
                                <Button x:Name="BtnTuningOpenGhubOmm" Grid.Column="2" Style="{StaticResource AmberOutlineBtn}"
                                        Height="26" Padding="12,0" FontSize="10" Margin="0,5,12,5" Content="WHY OMM &amp; MIGRATE -&gt;"/>
                            </Grid>
                        </Border>

                        <!-- CARD 1: Fused 2-Column Mouse Poll Bench Calculator Chassis -->
                        <Border Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                            <Grid>
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="2"/>
                                    <RowDefinition Height="Auto"/>
                                </Grid.RowDefinitions>
                                <Border Grid.Row="0" Background="#E2A434"/>

                                <Grid Grid.Row="1">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="1*"/>
                                        <ColumnDefinition Width="1"/>
                                        <ColumnDefinition Width="1.35*"/>
                                    </Grid.ColumnDefinitions>

                                    <!-- Left: Controls -->
                                    <StackPanel Grid.Column="0" Background="#101319" Margin="24,20">
                                        <TextBlock Text="01 / INPUT TELEMETRY" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" FontWeight="Bold" Foreground="#E2A434"/>
                                        <TextBlock Text="Mouse Poll Bench (3.0s)" FontSize="16" FontWeight="SemiBold"
                                                   Foreground="#EDEFF4" Margin="0,4,0,18"/>

                                        <TextBlock Text="POLL RATE (HZ)" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" FontWeight="Bold" Foreground="#7D8899" Margin="0,0,0,8"/>
                                        <Grid Margin="0,0,0,16">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>
                                            <Button x:Name="BtnHz1000" Grid.Column="0" Style="{StaticResource SegmentBtn}" Content="1000" Tag="1000" Margin="0"/>
                                            <Button x:Name="BtnHz2000" Grid.Column="2" Style="{StaticResource SegmentBtn}" Content="2000" Tag="2000" Margin="0"/>
                                            <Button x:Name="BtnHz4000" Grid.Column="4" Style="{StaticResource SegmentBtn}" Content="4000" Tag="4000" Margin="0"/>
                                            <Button x:Name="BtnHz8000" Grid.Column="6" Style="{StaticResource SegmentBtn}" Content="8000" Tag="8000" Margin="0"/>
                                        </Grid>

                                        <TextBlock Text="MOUSE DPI (PRESET OR CUSTOM 200-32000)" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" FontWeight="Bold" Foreground="#7D8899" Margin="0,0,0,8"/>
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="6"/>
                                                <ColumnDefinition Width="1.25*"/>
                                            </Grid.ColumnDefinitions>
                                            <Button x:Name="BtnDpi400" Grid.Column="0" Style="{StaticResource SegmentBtn}" Content="400" Tag="400" Margin="0"/>
                                            <Button x:Name="BtnDpi800" Grid.Column="2" Style="{StaticResource SegmentBtn}" Content="800" Tag="800" Margin="0"/>
                                            <Button x:Name="BtnDpi1600" Grid.Column="4" Style="{StaticResource SegmentBtn}" Content="1600" Tag="1600" Margin="0"/>
                                            <Button x:Name="BtnDpi3200" Grid.Column="6" Style="{StaticResource SegmentBtn}" Content="3200" Tag="3200" Margin="0"/>
                                            <TextBox x:Name="TxtCustomDpi" Grid.Column="8" Style="{StaticResource DarkInput}" Height="36"
                                                     Padding="6,4" HorizontalContentAlignment="Center" MaxLength="5" Text="1600"
                                                     ToolTip="Enter any numeric mouse DPI between 200 and 32000 (e.g. 1000, 1200, 2400)"/>
                                        </Grid>

                                        <Button x:Name="BtnRunBench" Style="{StaticResource PrimaryAmberBtn}"
                                                Height="40" Margin="0,18,0,0" FontSize="12" Content="CAPTURE 3.0s"/>
                                        <TextBlock Text="Move mouse in smooth continuous circles during capture."
                                                   FontSize="11.5" Foreground="#7D8899" Margin="0,9,0,0"/>
                                    </StackPanel>

                                    <!-- Internal 1px Vertical Hairline -->
                                    <Border Grid.Column="1" Background="#262D3B"/>

                                    <!-- Right: Focal Raised Telemetry Wells & Verdict Panel -->
                                    <Grid Grid.Column="2" Background="#131720">
                                        <Rectangle Fill="{StaticResource AmberPanelWashBrush}" IsHitTestVisible="False"/>
                                        <Grid Margin="24,20">
                                            <Grid.RowDefinitions>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="*"/>
                                                <RowDefinition Height="Auto"/>
                                            </Grid.RowDefinitions>

                                            <TextBlock Grid.Row="0" Text="LIVE RAW INPUT READOUT" FontFamily="Cascadia Mono, Consolas"
                                                       FontSize="10" FontWeight="Bold" Foreground="#7D8899" Margin="0,0,0,12"/>

                                            <Grid Grid.Row="1">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="10"/>
                                                    <ColumnDefinition Width="*"/>
                                                </Grid.ColumnDefinitions>
                                                <Grid.RowDefinitions>
                                                    <RowDefinition Height="*"/>
                                                    <RowDefinition Height="10"/>
                                                    <RowDefinition Height="*"/>
                                                </Grid.RowDefinitions>

                                                <Border Grid.Row="0" Grid.Column="0" Background="#06070A" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="16,14">
                                                    <StackPanel VerticalAlignment="Center">
                                                        <TextBlock Text="SUSTAINED RATE" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                                        <TextBlock x:Name="TxtBenchHz" Text="-- Hz" FontFamily="Cascadia Mono, Consolas" FontSize="16" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,6,0,0"/>
                                                    </StackPanel>
                                                </Border>
                                                <Border Grid.Row="0" Grid.Column="2" Background="#06070A" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="16,14">
                                                    <StackPanel VerticalAlignment="Center">
                                                        <TextBlock Text="POLL INTERVAL" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                                        <TextBlock x:Name="TxtBenchCadence" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="16" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,6,0,0"/>
                                                    </StackPanel>
                                                </Border>
                                                <Border Grid.Row="2" Grid.Column="0" Background="#06070A" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="16,14">
                                                    <StackPanel VerticalAlignment="Center">
                                                        <TextBlock Text="PEAK HAND SPEED" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                                        <TextBlock x:Name="TxtBenchIps" Text="-- in/s" FontFamily="Cascadia Mono, Consolas" FontSize="16" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,6,0,0"/>
                                                    </StackPanel>
                                                </Border>
                                                <Border Grid.Row="2" Grid.Column="2" Background="#06070A" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="16,14">
                                                    <StackPanel VerticalAlignment="Center">
                                                        <TextBlock Text="USB JITTER (STD DEV / P99 / PEAK)" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                                        <TextBlock x:Name="TxtBenchJitter" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="15" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,6,0,0" TextWrapping="Wrap"/>
                                                    </StackPanel>
                                                </Border>
                                            </Grid>

                                            <!-- Recessed Kinematics Verdict Panel -->
                                            <Border Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Margin="0,14,0,0">
                                                <Grid>
                                                    <Grid.ColumnDefinitions>
                                                        <ColumnDefinition Width="3"/>
                                                        <ColumnDefinition Width="*"/>
                                                    </Grid.ColumnDefinitions>
                                                    <Border x:Name="BenchVerdictRail" Grid.Column="0" Background="#354054"/>
                                                    <TextBlock x:Name="TxtBenchHeadline" Grid.Column="1"
                                                               Text="Move mouse in smooth continuous circles during 3.0s capture."
                                                               FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#9AA4B5"
                                                               Padding="14,12" TextWrapping="Wrap"/>
                                                </Grid>
                                            </Border>
                                        </Grid>
                                        <!-- Subtle 8x8 Machined Corner L-Ticks -->
                                        <Border Width="8" Height="8" BorderBrush="#59E2A434" BorderThickness="1,0,0,1" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="6,0,0,6" IsHitTestVisible="False"/>
                                        <Border Width="8" Height="8" BorderBrush="#59E2A434" BorderThickness="0,0,1,1" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,6,6" IsHitTestVisible="False"/>
                                    </Grid>
                                </Grid>
                            </Grid>
                        </Border>

                        <!-- CARD 2: CS2 Live Cvar Inspector & Optional Prefs Export -->
                        <Border Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Margin="0,20,0,0" Padding="24,20">
                            <StackPanel>
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <StackPanel Grid.Column="0">
                                        <TextBlock Text="02 / COUNTER-STRIKE 2" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" FontWeight="Bold" Foreground="#7D8899"/>
                                        <TextBlock Text="Live Player Cvars (Read from CS2 VCFG / Optional Prefs Export)" FontSize="15.5" FontWeight="SemiBold"
                                                   Foreground="#EDEFF4" Margin="0,4,0,0"/>
                                        <TextBlock x:Name="TxtCs2Source" Text="Source: Scanning..." FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" Foreground="#7D8899" Margin="0,4,0,0"/>
                                        <TextBlock x:Name="TxtCs2PrefsNotice" Text="" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="10" Foreground="#9AA4B5" Margin="0,4,0,0" TextWrapping="Wrap"/>
                                    </StackPanel>
                                    <Border x:Name="BadgeLiveEdpi" Grid.Column="1" Background="#0C0E13" BorderBrush="#262D3B"
                                            BorderThickness="1" CornerRadius="2" Padding="12,6" VerticalAlignment="Center">
                                        <TextBlock x:Name="TxtLiveEdpi" Text="eDPI --" FontFamily="Cascadia Mono, Consolas"
                                                   FontSize="11" FontWeight="SemiBold" Foreground="#9AA4B5"/>
                                    </Border>
                                </Grid>

                                <!-- Structured Horizontal Form with Labels Above Inputs (Zero Fabricated Defaults) -->
                                <Grid Margin="0,18,0,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="14"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="14"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="14"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="14"/>
                                        <ColumnDefinition Width="1.35*"/>
                                    </Grid.ColumnDefinitions>

                                    <StackPanel Grid.Column="0">
                                        <TextBlock Text="SENSITIVITY" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="SemiBold" Foreground="#7D8899" Margin="0,0,0,6"/>
                                        <TextBox x:Name="TxtCsSens" Style="{StaticResource DarkInput}" Height="34" Text=""/>
                                    </StackPanel>

                                    <StackPanel Grid.Column="2">
                                        <TextBlock Text="SIZE" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="SemiBold" Foreground="#7D8899" Margin="0,0,0,6"/>
                                        <TextBox x:Name="TxtCsSize" Style="{StaticResource DarkInput}" Height="34" Text=""/>
                                    </StackPanel>

                                    <StackPanel Grid.Column="4">
                                        <TextBlock Text="GAP" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="SemiBold" Foreground="#7D8899" Margin="0,0,0,6"/>
                                        <TextBox x:Name="TxtCsGap" Style="{StaticResource DarkInput}" Height="34" Text=""/>
                                    </StackPanel>

                                    <StackPanel Grid.Column="6">
                                        <TextBlock Text="THICKNESS" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="SemiBold" Foreground="#7D8899" Margin="0,0,0,6"/>
                                        <TextBox x:Name="TxtCsThick" Style="{StaticResource DarkInput}" Height="34" Text=""/>
                                    </StackPanel>

                                    <StackPanel Grid.Column="8">
                                        <TextBlock Text="COLOR (1=Grn 2=Yel 4=Cyn)" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="SemiBold" Foreground="#7D8899" Margin="0,0,0,6"/>
                                        <TextBox x:Name="TxtCsColor" Style="{StaticResource DarkInput}" Height="34" Text=""/>
                                    </StackPanel>
                                </Grid>

                                <!-- Bottom Action Row -->
                                <Border BorderBrush="#262D3B" BorderThickness="0,1,0,0" Margin="0,18,0,0" Padding="0,14,0,0">
                                    <Grid>
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                                            <CheckBox x:Name="ChkCsDot" Style="{StaticResource DarkCheck}" Content="Center Dot" Margin="0,0,22,0"/>
                                            <CheckBox x:Name="ChkCsOutline" Style="{StaticResource DarkCheck}" Content="Outline"/>
                                        </StackPanel>
                                        <Button x:Name="BtnSaveCs2Prefs" Grid.Column="1" Style="{StaticResource AmberOutlineBtn}"
                                                Height="34" Padding="18,0" Margin="0" Content="REVIEW &amp; SAVE PREFS.CFG"
                                                ToolTip="Preview exact diff and create verified snapshot before writing hardslate_prefs.cfg (never touches autoexec.cfg or Steam VCFG)"/>
                                    </Grid>
                                </Border>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </ScrollViewer>
            </Grid>

            <!-- ROW 3: Collapsible Recessed Activity Log Drawer (Collapsed by Default on Launch) -->
            <Border x:Name="DrawerActivityLog" Grid.Row="3" Visibility="Collapsed" Height="192"
                    Background="#06070A" BorderBrush="#354054" BorderThickness="0,1,0,0">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="34"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>

                    <Border Grid.Row="0" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="28,0">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Grid.Column="0" Text="ACTIVITY LOG" FontFamily="Cascadia Mono, Consolas"
                                       FontSize="10" FontWeight="Bold" Foreground="#EDEFF4" VerticalAlignment="Center"/>
                            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                <Button x:Name="BtnCopyLog" Style="{StaticResource GhostBtn}" Height="24" Padding="10,0" FontSize="10" Margin="0,0,6,0" Content="COPY"/>
                                <Button x:Name="BtnClearLog" Style="{StaticResource GhostBtn}" Height="24" Padding="10,0" FontSize="10" Margin="0,0,6,0" Content="CLEAR"/>
                                <Button x:Name="BtnHideLog" Style="{StaticResource GhostBtn}" Height="24" Padding="10,0" FontSize="10" Margin="0" Content="HIDE"/>
                            </StackPanel>
                        </Grid>
                    </Border>

                    <TextBox x:Name="TxtConsole" Grid.Row="1" Background="#06070A" Foreground="#AEB7C6"
                             BorderThickness="0" Padding="28,10" FontFamily="Cascadia Mono, Consolas" FontSize="11"
                             IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
                </Grid>
            </Border>

            <!-- ROW 4: Persistent Thin Bottom Status Bar (34px) -->
            <Border Grid.Row="4" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="28,0">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,16,0">
                        <Border x:Name="DotLogStatus" Width="6" Height="6" Background="#84C5A8" CornerRadius="1" Margin="0,0,8,0" VerticalAlignment="Center"/>
                        <TextBlock x:Name="TxtStatusLatest" Text="Initializing hardware audit..."
                                   FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#9AA4B5"
                                   VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                    </StackPanel>

                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock x:Name="TxtLatency" Text="SCAN -- ms" FontFamily="Cascadia Mono, Consolas"
                                   FontSize="10.5" Foreground="#7D8899" VerticalAlignment="Center"/>
                        <TextBlock Text="  |  " FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#262D3B" VerticalAlignment="Center"/>
                        <TextBlock x:Name="TxtClock" Text="--:--:--" FontFamily="Cascadia Mono, Consolas"
                                   FontSize="10.5" Foreground="#7D8899" VerticalAlignment="Center"/>
                        <Button x:Name="BtnToggleLog" Style="{StaticResource GhostBtn}" Height="24" Padding="10,0"
                                FontSize="10" Margin="14,0,0,0" ToolTip="Toggle execution log drawer (Ctrl+L)">
                            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                <Border x:Name="DotLogUnread" Width="6" Height="6" Background="#E2A434" CornerRadius="1"
                                        Margin="0,0,6,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                                <TextBlock x:Name="TxtToggleLogLabel" Text="ACTIVITY LOG  +" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                    </StackPanel>
                </Grid>
            </Border>
        </Grid>

        <!-- OVERLAY: On-Demand Safety & Privacy Modal Sheet (Never Shoves Workspace Layout) -->
        <Grid x:Name="BannerTrust" Panel.ZIndex="50" Visibility="Collapsed">
            <Border x:Name="BackdropTrust" Background="#CC0A0B0E"/>
            <Border MaxWidth="620" Margin="28" HorizontalAlignment="Center" VerticalAlignment="Center"
                    Background="#131720" BorderBrush="#354054" BorderThickness="1" CornerRadius="2">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="2"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="#84C5A8"/>
                    <Grid Grid.Row="1" Background="{StaticResource SagePanelWashBrush}">
                        <StackPanel Margin="28,22,28,24">
                            <Grid Margin="0,0,0,6">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="SAFETY &amp; PRIVACY  /  READ-ONLY ON LAUNCH"
                                           FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="Bold"
                                           Foreground="#84C5A8" VerticalAlignment="Center"/>
                                <Button x:Name="BtnCloseTrustModal" Grid.Column="1" Style="{StaticResource GhostBtn}"
                                        Height="26" Padding="10,0" FontSize="10" Margin="0" Content="CLOSE"/>
                            </Grid>

                            <TextBlock Text="Safe Around Steam Inventories &amp; FACEIT AC"
                                       FontSize="16" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,0,0,14"/>

                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#AEB7C6" LineHeight="19" Margin="0,0,0,8"
                                       Text="- Zero network uploads or Steam access: 1. EXPORT INTAKE saves locally to your Desktop and strips Windows usernames, PC names, Steam IDs, MACs, and USB serials. Inspect the JSON in Notepad before sharing."/>
                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#AEB7C6" LineHeight="19" Margin="0,0,0,8"
                                       Text="- VAC &amp; FACEIT AC safe (Ring-3 only): Uses standard Windows APIs with zero kernel .sys drivers, zero memory access or hooks on cs2.exe or FACEIT AC, and keeps Secure Boot, TPM 2.0, and HVCI intact."/>
                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#9AA4B5" LineHeight="19"
                                       Text="- Plain-text &amp; reversible: Preview changes with PREVIEW (-WHATIF), undo changes with ROLLBACK, and close HARDSLATE completely before launching CS2."/>

                            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,20,0,0">
                                <Button x:Name="BtnInspectScript" Style="{StaticResource TacticalBtn}"
                                        Height="34" Padding="14,0" Margin="0,0,10,0" Content="INSPECT SCRIPT IN NOTEPAD"/>
                                <Button x:Name="BtnDismissTrust" Style="{StaticResource PrimaryAmberBtn}"
                                        Height="34" Padding="16,0" Margin="0" Content="GOT IT - DON'T SHOW AGAIN"/>
                            </StackPanel>
                        </StackPanel>
                    </Grid>
                </Grid>
            </Border>
        </Grid>

        <!-- OVERLAY: Pre-Apply Diff Preview Modal (Always Shown Before 3. APPLY BASELINE) -->
        <Grid x:Name="ModalPreApplyPreview" Panel.ZIndex="60" Visibility="Collapsed">
            <Border x:Name="BackdropPreApply" Background="#CC0A0B0E"/>
            <Border MaxWidth="820" MaxHeight="600" Margin="28" HorizontalAlignment="Center" VerticalAlignment="Center"
                    Background="#131720" BorderBrush="#61E2A434" BorderThickness="1" CornerRadius="2">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="2"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="#E2A434"/>
                    <Grid Grid.Row="1" Background="{StaticResource AmberPanelWashBrush}" Margin="24,16,24,12">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel Grid.Column="0">
                            <TextBlock x:Name="TxtPreApplyHeader" Text="PRE-APPLY DIFF PREVIEW  /  0 PENDING CHANGES"
                                       FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="Bold" Foreground="#F3BA52"/>
                            <TextBlock Text="Review every OS, audio, and CS2 change before committing"
                                       FontSize="15" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,4,0,0"/>
                        </StackPanel>
                        <Border x:Name="BadgePreApplyCs2" Grid.Column="1" Background="{StaticResource PassBg}" BorderBrush="{StaticResource PassBorder}"
                                BorderThickness="1" CornerRadius="2" Padding="10,4" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtPreApplyCs2State" Text="CS2 AUTOEXEC: UNTOUCHED"
                                       FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="Bold" Foreground="#84C5A8"/>
                        </Border>
                    </Grid>

                    <Border x:Name="BorderPreApplyDomains" Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="24,10">
                        <StackPanel>
                            <TextBlock Text="TARGET DOMAINS (UNCHECK ANY DOMAIN TO SKIP)" FontFamily="Cascadia Mono, Consolas"
                                       FontSize="9.5" FontWeight="Bold" Foreground="#7D8899" Margin="0,0,0,6"/>
                            <WrapPanel x:Name="PanelPreApplyDomains" Orientation="Horizontal"/>
                        </StackPanel>
                    </Border>

                    <Border Grid.Row="3" Background="#06070A" BorderBrush="#262D3B" BorderThickness="0,1,0,1" Padding="24,12">
                        <TextBox x:Name="TxtPreApplyDiff" Background="#06070A" Foreground="#EDEFF4" BorderThickness="0"
                                 FontFamily="Cascadia Mono, Consolas" FontSize="11" IsReadOnly="True"
                                 TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" MinHeight="200" MaxHeight="300"/>
                    </Border>

                    <Grid Grid.Row="4" Margin="24,14">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock Grid.Column="0" Text="A SHA-256 verified snapshot (plus immutable golden original) is saved before any change runs."
                                   FontSize="11" Foreground="#9AA4B5" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,16,0"/>
                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                            <Button x:Name="BtnCancelPreApply" Style="{StaticResource GhostBtn}" Height="32" Padding="14,0" Margin="0,0,8,0" Content="CANCEL"/>
                            <Button x:Name="BtnConfirmPreApply" Style="{StaticResource PrimaryAmberBtn}" Height="32" Padding="16,0" Margin="0" Content="CONFIRM &amp; APPLY"/>
                        </StackPanel>
                    </Grid>
                </Grid>
            </Border>
        </Grid>

        <!-- OVERLAY: Human-Readable Change Receipt & Rollback Status Modal -->
        <Grid x:Name="ModalReceipt" Panel.ZIndex="55" Visibility="Collapsed">
            <Border x:Name="BackdropReceipt" Background="#CC0A0B0E"/>
            <Border MaxWidth="860" MaxHeight="620" Margin="28" HorizontalAlignment="Center" VerticalAlignment="Center"
                    Background="#131720" BorderBrush="#354054" BorderThickness="1" CornerRadius="2">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="2"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="#84C5A8"/>
                    <StackPanel Grid.Row="1" Margin="24,16,24,12">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Grid.Column="0" Text="CHANGE RECEIPT  &amp;  ROLLBACK SNAPSHOT STATUS"
                                       FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="Bold" Foreground="#84C5A8" VerticalAlignment="Center"/>
                            <Button x:Name="BtnCloseReceiptModal" Grid.Column="1" Style="{StaticResource GhostBtn}"
                                    Height="26" Padding="10,0" FontSize="10" Margin="0" Content="CLOSE"/>
                        </Grid>
                        <Grid Margin="0,10,0,0">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="12"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <Border Grid.Column="0" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="12,8">
                                <StackPanel>
                                    <TextBlock Text="IMMUTABLE GOLDEN ORIGINAL" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899"/>
                                    <TextBlock x:Name="TxtReceiptGolden" Text="Not captured yet" FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                </StackPanel>
                            </Border>
                            <Border Grid.Column="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="12,8">
                                <StackPanel>
                                    <TextBlock Text="LATEST PRE-MUTATION SNAPSHOT" FontFamily="Cascadia Mono, Consolas" FontSize="9" FontWeight="Bold" Foreground="#7D8899"/>
                                    <TextBlock x:Name="TxtReceiptLatest" Text="Not captured yet" FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                                </StackPanel>
                            </Border>
                        </Grid>
                    </StackPanel>

                    <Border Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="24,10">
                        <StackPanel>
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="SNAPSHOT" FontFamily="Cascadia Mono, Consolas"
                                           FontSize="9.5" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center"/>
                                <ComboBox x:Name="CmbRollbackSnapshot" Grid.Column="1" Style="{StaticResource DarkCombo}"
                                          ItemContainerStyle="{StaticResource DarkComboItem}" Margin="10,0,10,0"/>
                                <Button x:Name="BtnPreviewRollbackDiff" Grid.Column="2" Style="{StaticResource TacticalBtn}"
                                        Height="32" Padding="12,0" Margin="0,0,8,0" Content="PREVIEW DIFF"
                                        ToolTip="Compare live host settings against the selected rollback snapshot without making changes"/>
                                <Button x:Name="BtnRollbackSelected" Grid.Column="3" Style="{StaticResource AmberOutlineBtn}"
                                        Height="32" Padding="12,0" Margin="0" Content="ROLLBACK SELECTED"
                                        ToolTip="Restore the snapshot selected in the dropdown"/>
                            </Grid>
                            <CheckBox x:Name="ChkRollbackSteamFiles" Style="{StaticResource DarkCheck}" IsChecked="False"
                                      FontSize="10.5" Margin="0,8,0,0"
                                      Content="Include CS2 Steam VCFG &amp; Video (off by default to leave your CS2 settings &amp; keybinds untouched)"
                                      ToolTip="Off by default. Check only if you want rollback to overwrite cs2_user_convars_0_slot0.vcfg, cs2_user_keys_0_slot0.vcfg, and cs2_video.txt from the snapshot."/>
                        </StackPanel>
                    </Border>

                    <Border Grid.Row="3" Background="#06070A" BorderBrush="#262D3B" BorderThickness="0,1,0,1" Padding="24,12">
                        <TextBox x:Name="TxtReceiptBody" Background="#06070A" Foreground="#AEB7C6" BorderThickness="0"
                                 FontFamily="Cascadia Mono, Consolas" FontSize="11" IsReadOnly="True"
                                 TextWrapping="NoWrap" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Auto"
                                 MinHeight="175" MaxHeight="275"/>
                    </Border>

                    <Grid Grid.Row="4" Margin="24,14">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <Button x:Name="BtnOpenReceiptNotepad" Grid.Column="0" Style="{StaticResource TacticalBtn}" Height="32" Padding="12,0" Margin="0" Content="OPEN RECEIPT IN NOTEPAD"/>
                        <StackPanel Grid.Column="2" Orientation="Horizontal">
                            <Button x:Name="BtnRollbackLatest" Style="{StaticResource GhostBtn}" Height="32" Padding="12,0" Margin="0,0,8,0" Content="ROLLBACK LATEST"/>
                            <Button x:Name="BtnRollbackGolden" Style="{StaticResource DangerGhostBtn}" Height="32" Padding="12,0" Margin="0" Content="ROLLBACK ORIGINAL"/>
                        </StackPanel>
                    </Grid>
                </Grid>
            </Border>
        </Grid>

        <!-- OVERLAY: Logitech G HUB -> Onboard Memory Manager Guided Migration Sheet -->
        <Grid x:Name="ModalGhubOmm" Panel.ZIndex="58" Visibility="Collapsed">
            <Border x:Name="BackdropGhubOmm" Background="#CC0A0B0E"/>
            <Border MaxWidth="760" MaxHeight="576" Margin="24" HorizontalAlignment="Center" VerticalAlignment="Center"
                    Background="#131720" BorderBrush="#354054" BorderThickness="1" CornerRadius="2">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="2"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="#E2A434"/>

                    <!-- Header -->
                    <Border Grid.Row="1" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="24,14,24,12">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <StackPanel Grid.Column="0" Margin="0,0,12,0">
                                <TextBlock Text="PERIPHERAL HYGIENE  /  LOGITECH G HUB -&gt; ONBOARD MEMORY MANAGER"
                                           FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#E2A434"/>
                                <TextBlock Text="Replace Logitech G HUB with Onboard Memory Manager (OMM)"
                                           FontSize="16" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,4,0,0"/>
                            </StackPanel>
                            <Button x:Name="BtnCloseGhubModal" Grid.Column="1" Style="{StaticResource GhostBtn}"
                                    Height="26" Padding="10,0" FontSize="10" Margin="0" VerticalAlignment="Top" Content="CLOSE"/>
                        </Grid>
                    </Border>

                    <!-- Scrollable Body -->
                    <ScrollViewer Grid.Row="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                        <StackPanel Margin="24,14,24,16">
                            <!-- Live Detection Summary -->
                            <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,0,12">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="86"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="LIVE STATUS" FontFamily="Cascadia Mono, Consolas"
                                               FontSize="10" FontWeight="Bold" Foreground="#E2A434" Margin="0,1,0,0"/>
                                    <TextBlock x:Name="TxtGhubModalStatus" Grid.Column="1" Text="Scanning Logitech G HUB posture..."
                                               FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#EDEFF4" TextWrapping="Wrap"/>
                                </Grid>
                            </Border>

                            <!-- Honest Headset / Racing Wheel Caveat -->
                            <Border x:Name="BorderGhubHeadsetCaveat" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,9" Margin="0,0,0,14">
                                <TextBlock x:Name="TxtGhubHeadsetCaveat" FontSize="11.5" Foreground="#9AA4B5" TextWrapping="Wrap"
                                           Text="When to keep G HUB: Keep G HUB only if you actively rely on Blue VO!CE mic EQ / Logitech headset software DSP or a Logitech racing wheel. For Logitech G mice (Superlight, PRO X, G305, G502, etc.), OMM handles DPI, report rate, button maps, and LIGHTSPEED pairing without any background software."/>
                            </Border>

                            <!-- Section 1: Why OMM Is Best -->
                            <TextBlock Text="WHY ONBOARD MEMORY MANAGER (OMM) IS BEST FOR CS2" FontFamily="Cascadia Mono, Consolas"
                                       FontSize="10" FontWeight="Bold" Foreground="#84C5A8" Margin="0,0,0,8"/>

                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#AEB7C6" LineHeight="18" Margin="0,0,0,6"
                                       Text="- Zero Background Daemons: OMM is a single portable .exe (~10 MB). Flash your mouse EEPROM once and close it - eliminates lghub_agent, lghub_updater, lghub_system_tray, logi_lamparray_service, and Chromium UI wakeups."/>
                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#AEB7C6" LineHeight="18" Margin="0,0,0,6"
                                       Text="- Hardware-Native DPI &amp; Polling: DPI stages, polling rate (1000-8000 Hz), and side-button binds execute inside the mouse MCU hardware - prevents mid-round DPI drops or HID polling stalls when G HUB updates or switches profiles."/>
                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#AEB7C6" LineHeight="18" Margin="0,0,0,6"
                                       Text="- Clean Audio &amp; USB Pipeline: Removes Logitech G HUB Surround APO audio hooks and HID LampArray RGB polling so CS2 native HRTF and mouse USB interrupts stay deterministic."/>
                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#AEB7C6" LineHeight="18" Margin="0,0,0,14"
                                       Text="- Portable &amp; Anti-Cheat Clean: Hardware onboard slots travel with the mouse across reinstalls and LANs with zero resident macro/scripting engine running next to FACEIT AC."/>

                            <!-- Section 2: Safe Order of Operations -->
                            <TextBlock Text="SAFE 4-STEP MIGRATION ORDER (FLASH OMM FIRST, UNINSTALL SECOND)" FontFamily="Cascadia Mono, Consolas"
                                       FontSize="10" FontWeight="Bold" Foreground="#E2A434" Margin="0,0,0,8"/>

                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#EDEFF4" LineHeight="18" Margin="0,0,0,5"
                                       Text="01. Click OPEN OFFICIAL LOGITECH OMM PAGE below and run portable OnboardMemoryManager.exe BEFORE uninstalling G HUB."/>
                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#EDEFF4" LineHeight="18" Margin="0,0,0,5"
                                       Text="02. Turn Onboard Memory Mode ON, set your single CS2 DPI stage (remove extra unused stages), lock report rate (2000 Hz recommended), bind side buttons in Slot 1, then close OMM."/>
                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#EDEFF4" LineHeight="18" Margin="0,0,0,5"
                                       Text="03. Click LAUNCH LOGITECH UNINSTALLER below (runs Logitech's signed uninstaller or Windows Installed Apps) to cleanly remove G HUB and its services."/>
                            <TextBlock TextWrapping="Wrap" FontSize="12" Foreground="#EDEFF4" LineHeight="18"
                                       Text="04. Click RE-SCAN AUDIT below, then run POLL BENCH (3.0s) in Tuning to verify zero lghub daemons and clean USB polling cadence."/>
                        </StackPanel>
                    </ScrollViewer>

                    <!-- Action Footer -->
                    <Border Grid.Row="3" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="24,12">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <StackPanel Grid.Column="0" Orientation="Horizontal">
                                <Button x:Name="BtnGhubOpenOmmUrl" Style="{StaticResource PrimaryAmberBtn}" Height="32" Padding="14,0" Margin="0,0,8,0"
                                        Content="OPEN OFFICIAL LOGITECH OMM PAGE"
                                        ToolTip="Opens official Logitech Support article 360059641133 in your default browser"/>
                                <Button x:Name="BtnGhubLaunchUninstall" Style="{StaticResource DangerGhostBtn}" Height="32" Padding="12,0" Margin="0"
                                        Content="LAUNCH LOGITECH UNINSTALLER"
                                        ToolTip="Runs Logitech's official uninstaller (or opens Windows Installed Apps) after confirming OMM is saved"/>
                            </StackPanel>
                            <Button x:Name="BtnGhubRescan" Grid.Column="2" Style="{StaticResource TacticalBtn}" Height="32" Padding="12,0" Margin="0"
                                    Content="RE-SCAN AUDIT"/>
                        </Grid>
                    </Border>
                </Grid>
            </Border>
        </Grid>

        <!-- OVERLAY: Global Inline Amber Confirmation Banner (Elevated Above All Modals at ZIndex=80) -->
        <Border x:Name="BannerConfirm" Panel.ZIndex="80" Visibility="Collapsed"
                VerticalAlignment="Top" Margin="28,66,28,0"
                Background="#131720" BorderBrush="#E2A434" BorderThickness="1" CornerRadius="2">
            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="2"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <Border Grid.Row="0" Background="#E2A434"/>
                <Grid Grid.Row="1" Background="{StaticResource AmberPanelWashBrush}">
                    <Grid Margin="18,12">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock x:Name="TxtConfirmPrompt" Grid.Column="0" Text="Confirm action?"
                                   FontSize="12" Foreground="#EDEFF4" VerticalAlignment="Center"
                                   TextWrapping="Wrap" Margin="0,0,16,0"/>
                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                            <Button x:Name="BtnConfirmYes" Style="{StaticResource PrimaryAmberBtn}" Height="30" Padding="14,0" Content="CONFIRM"/>
                            <Button x:Name="BtnConfirmNo" Style="{StaticResource GhostBtn}" Height="30" Padding="13,0" Margin="0" Content="CANCEL"/>
                        </StackPanel>
                    </Grid>
                </Grid>
            </Grid>
        </Border>
    </Grid>
</Window>
'@
}

function Start-HardslateLiteWpfDeck {
    param(
        [string]$InitialProfilePath = "",
        [string]$CachedRunnerPath = "",
        [bool]$ValidateUiOnly = $false,
        [string]$InvokingUser = ""
    )

    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName WindowsBase
    Initialize-HardslateLiteNative

    $mutexState = @{
        Mutex    = $null
        HasLock  = $false
        Released = $false
    }
    $releaseInstanceMutex = {
        if ($mutexState.Released) { return }
        $mutexState.Released = $true
        if ($null -ne $mutexState.Mutex) {
            try {
                if ($mutexState.HasLock) {
                    $mutexState.Mutex.ReleaseMutex()
                }
            } catch {}
            try { $mutexState.Mutex.Dispose() } catch {}
            $mutexState.Mutex = $null
        }
    }

    if (-not $ValidateUiOnly) {
        try {
            $createdNew = $false
            $mutexState.Mutex = New-Object System.Threading.Mutex($false, "Local\HardslateLiteMatchDeck", [ref]$createdNew)
            try {
                $mutexState.HasLock = $mutexState.Mutex.WaitOne(800, $false)
            } catch [System.Threading.AbandonedMutexException] {
                $mutexState.HasLock = $true
            }
            if (-not $mutexState.HasLock) {
                Write-HardslateLiteLog -Level WARN -Message "HARDSLATE Match Deck is already running in this session (Local\HardslateLiteMatchDeck held)."
                & $releaseInstanceMutex
                Show-HardslateSingleInstanceNotice
                return
            }
        } catch {
            $mutexState.HasLock = $false
        }
    }

    try {
    [xml]$xamlXml = Get-HardslateMatchDeckXaml
    $reader = New-Object System.Xml.XmlNodeReader($xamlXml)
    $win = [Windows.Markup.XamlReader]::Load($reader)
    $win.Icon = New-HardslateWindowIcon

    $win.Add_SourceInitialized({
        try {
            $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($win)).Handle
            [HardslateLiteNative.DwmWindowInterop]::ApplyDarkObsidianFrame($hwnd)
        } catch {}
    })

    $ctrlNames = @(
        'ArmedTopRail', 'TxtBrandTitle', 'BadgeProfile', 'TxtProfileTag', 'BtnResetProfile',
        'BtnNavOverview', 'BtnNavDiagnostics', 'BadgeNavDiag', 'TxtNavDiagBadge', 'BtnNavTuning',
        'BtnWorkSwitch', 'BtnMatchSwitch', 'BtnAdmin', 'BtnPrivacyToggle',
        'BannerConfirm', 'TxtConfirmPrompt', 'BtnConfirmYes', 'BtnConfirmNo',
        'ViewOverview', 'ViewDiagnostics', 'ViewTuning',
        'StripTrustFirstRun', 'BtnTrustDetails', 'BtnStripInspectScript', 'BtnStripDismissTrust',
        'StripGhubOmmPrompt', 'BtnStripOpenGhubOmm', 'BtnStripDismissGhubOmm',
        'HeroTopRail', 'HeroWashOverlay', 'BtnOverviewRescan', 'TxtHeroVerdict', 'TxtHeroSummary',
        'PassBarCol', 'WarnBarCol', 'FailBarCol', 'TxtPass', 'BtnHeroWarn', 'TxtWarn', 'BtnHeroFail', 'TxtFail', 'TxtTotalChecks',
        'BayCpuBox', 'TxtBayCpu', 'TxtBayCpuMeta', 'BayGpuBox', 'TxtBayGpu', 'TxtBayGpuMeta',
        'BayDispBox', 'TxtBayDisp', 'TxtBayDispMeta', 'BayAudioBox', 'TxtBayAudio', 'TxtBayAudioMeta',
        'MatchCardTopRail', 'MatchCardWash', 'BadgeMatchPosture', 'TxtMatchPosture', 'TxtMatchTitle', 'TxtMatchDesc',
        'ChkFenceVoip', 'ChkCloseBrowsers', 'BtnMatchCardToggle', 'BtnShortcut',
        'BadgeAttention', 'TxtAttentionCount', 'BtnViewAllChecks', 'EmptyAttentionState', 'ScrollTopIssues', 'PanelTopIssues',
        'TxtPollPrompt', 'BtnJumpPollBench', 'BtnViewDriftOnly',
        'TxtWorkflowMode', 'BtnCompileLocalProfile', 'TxtStep01', 'TxtStep02', 'TxtStep03', 'BtnExportIntake', 'BtnLoadProfile', 'BtnEnforce', 'ChkManageCs2Autoexec', 'BtnDryRun', 'BtnChangeReceipt', 'BtnRollback',
        'TxtFilterCount', 'TxtFilter', 'TxtFilterHint', 'ChkIssuesOnly', 'BtnRefresh', 'LvChecks', 'ColDetail',
        'BorderInspector', 'InspectorAccentRail', 'BadgeInspectorStatus', 'TxtInspectorStatus', 'TxtInspectorDomain',
        'TxtInspectorCheck', 'TxtInspectorDetail', 'TxtInspectorFixHint', 'BtnInspectGhubOmm', 'BtnCopyCheck',
        'StripTuningGhubOmm', 'BtnTuningOpenGhubOmm',
        'BtnHz1000', 'BtnHz2000', 'BtnHz4000', 'BtnHz8000',
        'BtnDpi400', 'BtnDpi800', 'BtnDpi1600', 'BtnDpi3200', 'TxtCustomDpi', 'BtnRunBench',
        'TxtBenchHz', 'TxtBenchCadence', 'TxtBenchIps', 'TxtBenchJitter', 'BenchVerdictRail', 'TxtBenchHeadline',
        'TxtCs2Source', 'TxtCs2PrefsNotice', 'BadgeLiveEdpi', 'TxtLiveEdpi', 'TxtCsSens', 'TxtCsSize', 'TxtCsGap', 'TxtCsThick', 'TxtCsColor',
        'ChkCsDot', 'ChkCsOutline', 'BtnSaveCs2Prefs',
        'DrawerActivityLog', 'BtnCopyLog', 'BtnClearLog', 'BtnHideLog', 'TxtConsole',
        'DotLogStatus', 'TxtStatusLatest', 'TxtLatency', 'TxtClock', 'BtnToggleLog', 'DotLogUnread', 'TxtToggleLogLabel',
        'BannerTrust', 'BackdropTrust', 'BtnCloseTrustModal', 'BtnInspectScript', 'BtnDismissTrust',
        'ModalPreApplyPreview', 'BackdropPreApply', 'TxtPreApplyHeader', 'BadgePreApplyCs2', 'TxtPreApplyCs2State',
        'BorderPreApplyDomains', 'PanelPreApplyDomains', 'TxtPreApplyDiff', 'BtnCancelPreApply', 'BtnConfirmPreApply',
        'ModalReceipt', 'BackdropReceipt', 'BtnCloseReceiptModal', 'TxtReceiptGolden', 'TxtReceiptLatest',
        'CmbRollbackSnapshot', 'BtnPreviewRollbackDiff', 'BtnRollbackSelected', 'ChkRollbackSteamFiles',
        'TxtReceiptBody', 'BtnOpenReceiptNotepad', 'BtnRollbackLatest', 'BtnRollbackGolden',
        'ModalGhubOmm', 'BackdropGhubOmm', 'BtnCloseGhubModal', 'TxtGhubModalStatus',
        'BorderGhubHeadsetCaveat', 'TxtGhubHeadsetCaveat', 'BtnGhubOpenOmmUrl', 'BtnGhubLaunchUninstall', 'BtnGhubRescan'
    )
    $ui = @{}
    foreach ($n in $ctrlNames) {
        $found = $win.FindName($n)
        if ($null -eq $found) { throw ("Missing required XAML control: {0}" -f $n) }
        $ui[$n] = $found
    }

    $rows = New-Object 'System.Collections.ObjectModel.ObservableCollection[HardslateLiteNative.AuditRowItem]'
    $ui['LvChecks'].ItemsSource = $rows
    $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)

    $state = @{
        ActiveProfile       = Get-ActiveOrAutoHardslateProfile -ExplicitProfilePath $InitialProfilePath
        RunnerPath          = $CachedRunnerPath
        ActiveTab           = 'Overview'
        SelectedHz          = 2000
        SelectedDpi         = 1600
        ActiveDisplayHz     = 240.0
        PendingConfirm      = $null
        PendingCancel       = $null
        LastChecks          = @()
        MatchModeActive     = $false
        IsBusy              = $false
        SyncingDpiText      = $false
        SyncingAutoexecUi   = $false
        PreApplyChanges     = @()
        PreApplySkipDomains = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        SnapshotHistory     = @()
        LastGhubPosture     = $null
    }

    $resizeDetailColumn = {
        try {
            $avail = $ui['LvChecks'].ActualWidth - 486
            if ($avail -gt 320) {
                $ui['ColDetail'].Width = [Math]::Floor($avail)
            }
        } catch {}
    }

    $setActiveTab = {
        param([string]$TabName)
        $state.ActiveTab = $TabName
        $ui['ViewOverview'].Visibility    = if ($TabName -eq 'Overview')    { 'Visible' } else { 'Collapsed' }
        $ui['ViewDiagnostics'].Visibility = if ($TabName -eq 'Diagnostics') { 'Visible' } else { 'Collapsed' }
        $ui['ViewTuning'].Visibility      = if ($TabName -eq 'Tuning')      { 'Visible' } else { 'Collapsed' }

        $tabMap = @(
            @{ Name = 'Overview';    Btn = $ui['BtnNavOverview'] },
            @{ Name = 'Diagnostics'; Btn = $ui['BtnNavDiagnostics'] },
            @{ Name = 'Tuning';      Btn = $ui['BtnNavTuning'] }
        )
        foreach ($entry in $tabMap) {
            $b = $entry.Btn
            if ($entry.Name -eq $TabName) {
                $b.Foreground  = $win.Resources['AccentAmberBright']
                $b.BorderBrush = $win.Resources['AccentAmber']
                $b.Background  = $win.Resources['BgCard']
            } else {
                $b.ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
            }
        }

        if ($TabName -eq 'Diagnostics') {
            try {
                $null = $win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Loaded, [action]{
                    & $resizeDetailColumn
                })
            } catch {}
        }
    }

    $setLogDrawerOpen = {
        param([bool]$Open)
        if ($Open) {
            $ui['DrawerActivityLog'].Visibility = 'Visible'
            $ui['TxtToggleLogLabel'].Text       = 'ACTIVITY LOG  -'
            $ui['DotLogUnread'].Visibility      = 'Collapsed'
            $ui['BtnToggleLog'].Background      = $win.Resources['BgCardRaised']
            $ui['BtnToggleLog'].BorderBrush     = $win.Resources['BorderStrong']
            $ui['BtnToggleLog'].Foreground      = $win.Resources['TextPrimary']
            try { $ui['TxtConsole'].ScrollToEnd() } catch {}
        } else {
            $ui['DrawerActivityLog'].Visibility = 'Collapsed'
            $ui['TxtToggleLogLabel'].Text       = 'ACTIVITY LOG  +'
            $ui['BtnToggleLog'].ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
            $ui['BtnToggleLog'].ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
            $ui['BtnToggleLog'].ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
        }
    }

    $resolveActiveDisplayHz = {
        $hz = 0.0
        try {
            $disps = @([HardslateLiteNative.DisplayInterop]::GetDisplays($true))
            $dispCfg = Get-SafeProp $state.ActiveProfile 'display'
            $monMatch = [string](Get-SafeProp $dispCfg 'matchMonitorMatch' '')
            if (-not [string]::IsNullOrWhiteSpace($monMatch)) {
                $m = $disps | Where-Object { $_.IsActive -and $_.FriendlyName -match [regex]::Escape($monMatch) } | Select-Object -First 1
                if ($null -ne $m -and [double]$m.ActiveRefreshHz -gt 0.0) {
                    $hz = [double]$m.ActiveRefreshHz
                }
            }
            if ($hz -le 0.0) {
                foreach ($d in $disps) {
                    if ($d.IsActive -and [double]$d.ActiveRefreshHz -gt $hz) {
                        $hz = [double]$d.ActiveRefreshHz
                    }
                }
            }
        } catch {}
        if ($hz -le 0.0) {
            $dispCfg2 = Get-SafeProp $state.ActiveProfile 'display'
            $profHz = [double](Get-SafeProp $dispCfg2 'targetRefreshHz' 0)
            if ($profHz -gt 0.0) { $hz = $profHz } else { $hz = 240.0 }
        }
        return $hz
    }

    $cleanBenchHeadline = {
        param([string]$Text)
        if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
        return ($Text -replace '^\s*/\s*', '').Trim()
    }

    $updateLiveEdpi = {
        $rawSens = ([string]$ui['TxtCsSens'].Text).Trim()
        $sensVal = 0.0
        if ([double]::TryParse($rawSens, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$sensVal) -and $sensVal -gt 0.0) {
            $edpi = [int][Math]::Round($sensVal * [double]$state.SelectedDpi)
            $inv = [System.Globalization.CultureInfo]::InvariantCulture
            $ui['TxtLiveEdpi'].Text = [string]::Format($inv, "eDPI {0}  ({1} DPI x {2:0.##})", $edpi, [int]$state.SelectedDpi, $sensVal)
            if ($edpi -gt 1600 -or $edpi -lt 400) {
                $ui['BadgeLiveEdpi'].Background  = $win.Resources['WarnBg']
                $ui['BadgeLiveEdpi'].BorderBrush = $win.Resources['WarnBorder']
                $ui['TxtLiveEdpi'].Foreground    = $win.Resources['WarnText']
            } elseif ($edpi -ge 600 -and $edpi -le 1200) {
                $ui['BadgeLiveEdpi'].Background  = $win.Resources['PassBg']
                $ui['BadgeLiveEdpi'].BorderBrush = $win.Resources['PassBorder']
                $ui['TxtLiveEdpi'].Foreground    = $win.Resources['PassText']
            } else {
                $ui['BadgeLiveEdpi'].Background  = $win.Resources['BgWell']
                $ui['BadgeLiveEdpi'].BorderBrush = $win.Resources['BorderHairline']
                $ui['TxtLiveEdpi'].Foreground    = $win.Resources['TextSecondary']
            }
        } else {
            $ui['TxtLiveEdpi'].Text          = ("eDPI --  ({0} DPI)" -f [int]$state.SelectedDpi)
            $ui['BadgeLiveEdpi'].Background  = $win.Resources['BgWell']
            $ui['BadgeLiveEdpi'].BorderBrush = $win.Resources['BorderHairline']
            $ui['TxtLiveEdpi'].Foreground    = $win.Resources['TextMuted']
        }
    }

    $updateBenchCalculatorHeadline = {
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) { return }
        $calc = Format-HardslatePollBenchCalc -PollHz ([int]$state.SelectedHz) -Dpi ([int]$state.SelectedDpi) -DisplayHz ([double]$state.ActiveDisplayHz)
        $ui['TxtBenchHeadline'].Text = (& $cleanBenchHeadline $calc.Headline)
        if ($calc.Tone -eq 'WARN') {
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['FailText']
            $ui['BenchVerdictRail'].Background = $win.Resources['FailText']
        } elseif ($calc.Tone -eq 'CAUTION') {
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
            $ui['BenchVerdictRail'].Background = $win.Resources['AccentAmber']
        } else {
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['TextSecondary']
            $ui['BenchVerdictRail'].Background = $win.Resources['PassText']
        }
    }

    $hzButtons  = @($ui['BtnHz1000'], $ui['BtnHz2000'], $ui['BtnHz4000'], $ui['BtnHz8000'])
    $dpiButtons = @($ui['BtnDpi400'], $ui['BtnDpi800'], $ui['BtnDpi1600'], $ui['BtnDpi3200'])

    $updateSegmentVisuals = {
        foreach ($b in $hzButtons) {
            if ([int]$b.Tag -eq [int]$state.SelectedHz) {
                $b.Background      = $win.Resources['AmberWashStrong']
                $b.Foreground      = $win.Resources['AccentAmberBright']
                $b.BorderBrush     = $win.Resources['AccentAmber']
                $b.BorderThickness = (New-Object System.Windows.Thickness(1, 1, 1, 2))
            } else {
                $b.ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
                $b.ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BorderThicknessProperty)
            }
        }
        $dpiMatchedPreset = $false
        foreach ($b in $dpiButtons) {
            if ([int]$b.Tag -eq [int]$state.SelectedDpi) {
                $dpiMatchedPreset  = $true
                $b.Background      = $win.Resources['AmberWashStrong']
                $b.Foreground      = $win.Resources['AccentAmberBright']
                $b.BorderBrush     = $win.Resources['AccentAmber']
                $b.BorderThickness = (New-Object System.Windows.Thickness(1, 1, 1, 2))
            } else {
                $b.ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
                $b.ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
                $b.ClearValue([System.Windows.Controls.Control]::BorderThicknessProperty)
            }
        }
        if (-not $state.SyncingDpiText) {
            $state.SyncingDpiText = $true
            try {
                $ui['TxtCustomDpi'].Text = [string]([int]$state.SelectedDpi)
            } finally {
                $state.SyncingDpiText = $false
            }
        }
        if (-not $dpiMatchedPreset) {
            $ui['TxtCustomDpi'].BorderBrush = $win.Resources['AccentAmber']
            $ui['TxtCustomDpi'].Foreground  = $win.Resources['AccentAmberBright']
        } else {
            $ui['TxtCustomDpi'].ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
            $ui['TxtCustomDpi'].ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
        }
        & $updateBenchCalculatorHeadline
        & $updateLiveEdpi
    }

    $updatePollPromptFooter = {
        $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
        if ($null -ne $rep -and [bool]$rep.Success) {
            $repDpi = [int](Get-SafeProp $rep 'MouseDpi' 0)
            if ($repDpi -le 0) { $repDpi = [int]$state.SelectedDpi }
            $ui['TxtPollPrompt'].Text       = ("Poll Bench: {0} Hz @ {1} DPI (+/-{2} us)" -f $rep.SaturatedHz, $repDpi, $rep.JitterStdDevUs)
            $ui['TxtPollPrompt'].Foreground = $win.Resources['PassText']
            $ui['BtnJumpPollBench'].Content = "Re-run ->"
        } else {
            $ui['TxtPollPrompt'].Text       = "Mouse Poll Bench not run yet"
            $ui['TxtPollPrompt'].Foreground = $win.Resources['TextMuted']
            $ui['BtnJumpPollBench'].Content = "Open Tuning ->"
        }
    }

    $state.ActiveDisplayHz = & $resolveActiveDisplayHz
    $usbInit = Get-SafeProp $state.ActiveProfile 'usb'
    if ($null -ne $usbInit) {
        $state.SelectedHz  = [int](Get-SafeProp $usbInit 'mousePollingTargetHz' 2000)
        $state.SelectedDpi = [int](Get-SafeProp $usbInit 'mouseDpi' 1600)
    }
    & $updateSegmentVisuals
    & $updatePollPromptFooter

    $appendConsole = {
        param([string]$ts, [string]$lvl, [string]$msg)
        $safe = Format-HardslateSafeText -Text $msg
        $line = "{0} [{1,-6}] {2}`r`n" -f $ts, $lvl, $safe
        $ui['TxtConsole'].AppendText($line)
        $ui['TxtConsole'].ScrollToEnd()

        $oneLine = ($safe -replace '[\r\n]+', ' ').Trim()
        $ui['TxtStatusLatest'].Text = $oneLine
        switch ($lvl) {
            'OK'    { $ui['DotLogStatus'].Background = $win.Resources['PassText'] }
            'WARN'  { $ui['DotLogStatus'].Background = $win.Resources['WarnText'] }
            'ERROR' { $ui['DotLogStatus'].Background = $win.Resources['FailText'] }
            default { $ui['DotLogStatus'].Background = $win.Resources['TextMuted'] }
        }

        if ($lvl -eq 'ERROR') {
            & $setLogDrawerOpen $true
        } elseif ($lvl -eq 'WARN' -and $ui['DrawerActivityLog'].Visibility -ne 'Visible') {
            $ui['DotLogUnread'].Background = $win.Resources['WarnText']
            $ui['DotLogUnread'].Visibility = 'Visible'
        }
    }

    $showConfirmBanner = {
        param(
            [string]$PromptText,
            [string]$ActionLabel,
            [scriptblock]$OnConfirm,
            [string]$CancelLabel = "CANCEL",
            [scriptblock]$OnCancel = $null
        )
        $ui['ModalReceipt'].Visibility         = 'Collapsed'
        $ui['ModalPreApplyPreview'].Visibility = 'Collapsed'
        $ui['BannerTrust'].Visibility          = 'Collapsed'
        $ui['TxtConfirmPrompt'].Text           = $PromptText
        $ui['BtnConfirmYes'].Content           = $ActionLabel
        $ui['BtnConfirmNo'].Content            = $CancelLabel
        $state.PendingConfirm                  = $OnConfirm
        $state.PendingCancel                   = $OnCancel
        $ui['BtnConfirmNo'].Visibility         = if ($null -eq $OnConfirm -and $null -eq $OnCancel) { 'Collapsed' } else { 'Visible' }
        $ui['BannerConfirm'].Visibility        = 'Visible'
    }

    $hideConfirmBanner = {
        $state.PendingConfirm = $null
        $state.PendingCancel  = $null
        $ui['BtnConfirmNo'].Content = "CANCEL"
        $ui['BannerConfirm'].Visibility = 'Collapsed'
        $ui['BtnConfirmNo'].Visibility = 'Visible'
    }

    $invokeBusyAction = {
        param(
            [scriptblock]$Work,
            [string]$StatusLabel = "Running operation..."
        )
        if ($state.IsBusy) { return }
        $state.IsBusy = $true
        [System.Windows.Input.Mouse]::OverrideCursor = [System.Windows.Input.Cursors]::Wait
        try {
            $ui['TxtStatusLatest'].Text    = $StatusLabel
            $ui['DotLogStatus'].Background = $win.Resources['AccentAmber']
            $win.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Render, [action]{})
            $win.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{})
            & $Work
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        } finally {
            [System.Windows.Input.Mouse]::OverrideCursor = $null
            $state.IsBusy = $false
            try {
                $win.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Render, [action]{})
                $win.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{})
            } catch {}
        }
    }

    $guardCs2NotRunning = {
        if (Test-HardslateCs2Running) {
            $ui['ModalReceipt'].Visibility         = 'Collapsed'
            $ui['ModalPreApplyPreview'].Visibility = 'Collapsed'
            $cs2Msg = "Close Counter-Strike 2 completely before applying baseline, rollback, or Match Mode changes."
            Write-HardslateLiteLog -Level ERROR -Message $cs2Msg -Sink $appendConsole
            & $showConfirmBanner $cs2Msg "DISMISS" $null
            return $false
        }
        return $true
    }

    $triggerAdminRelaunch = {
        if (Test-HardslateLiteAdmin) { return }
        if ([string]::IsNullOrWhiteSpace($state.RunnerPath) -or -not [System.IO.File]::Exists($state.RunnerPath)) {
            Write-HardslateLiteLog -Level ERROR -Message "Runner cache path unavailable for UAC relaunch." -Sink $appendConsole
            return
        }
        try {
            $psExe = if ((-not [Environment]::Is64BitProcess) -and [Environment]::Is64BitOperatingSystem -and [System.IO.File]::Exists("$env:SystemRoot\Sysnative\WindowsPowerShell\v1.0\powershell.exe")) {
                "$env:SystemRoot\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
            } else {
                "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
            }
            $extraArgs = ""
            $loadedPath = [string](Get-SafeProp $state.ActiveProfile '_loadedPath' '')
            if (-not [string]::IsNullOrWhiteSpace($loadedPath)) {
                $extraArgs += (" -ProfilePath `"{0}`"" -f $loadedPath)
            }
            if (-not [string]::IsNullOrWhiteSpace($env:USERNAME)) {
                $extraArgs += (" -InvokingUser `"{0}`"" -f $env:USERNAME)
            }
            Start-Process -FilePath $psExe -Verb RunAs -WindowStyle Hidden -ArgumentList ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"{1}" -f $state.RunnerPath, $extraArgs)
            & $releaseInstanceMutex
            $win.Close()
        } catch {
            Write-HardslateLiteLog -Level WARN -Message ("UAC elevation cancelled: {0}" -f $_.Exception.Message) -Sink $appendConsole
        }
    }

    $updateInspector = {
        $sel = $ui['LvChecks'].SelectedItem
        if ($null -eq $sel) {
            $ui['InspectorAccentRail'].Background   = $win.Resources['BorderStrong']
            $ui['BadgeInspectorStatus'].Background  = $win.Resources['InfoBg']
            $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['InfoBorder']
            $ui['TxtInspectorStatus'].Foreground    = $win.Resources['InfoText']
            $ui['TxtInspectorStatus'].Text          = "INFO"
            if ($rows.Count -gt 0) {
                $ui['TxtInspectorDomain'].Text  = "FILTER"
                $ui['TxtInspectorCheck'].Text   = "No matching check rows"
                $ui['TxtInspectorDetail'].Text  = "Clear the search filter or uncheck Drift Only to inspect all hardware and OS checks."
                $ui['TxtInspectorFixHint'].Text = "No remediation required."
            } else {
                $ui['TxtInspectorDomain'].Text  = "IDLE"
                $ui['TxtInspectorCheck'].Text   = "Select a check row"
                $ui['TxtInspectorDetail'].Text  = "--"
                $ui['TxtInspectorFixHint'].Text = "--"
            }
            $ui['TxtInspectorFixHint'].Foreground = $win.Resources['TextSecondary']
            $ui['BtnInspectGhubOmm'].Visibility = 'Collapsed'
            $ui['BtnCopyCheck'].IsEnabled = $false
            return
        }

        $ui['BtnCopyCheck'].IsEnabled = $true

        $rowIdx = $rows.IndexOf($sel)
        $rawCheck = if ($rowIdx -ge 0 -and $rowIdx -lt $state.LastChecks.Count) { $state.LastChecks[$rowIdx] } else { $sel }

        $st  = ([string]$sel.Status).Trim().ToUpperInvariant()
        $dom = [string]$sel.Domain
        $chk = [string]$sel.Check
        $det = [string]$sel.Detail

        $rowHint = [string]$sel.FixHint
        if ([string]::IsNullOrWhiteSpace($rowHint) -and $null -ne $rawCheck) {
            $rowHint = [string](Get-SafeProp $rawCheck 'FixHint' '')
        }
        $resolvedHint = Get-HardslateCheckFixHint -CheckRow $rawCheck -Status $st -Domain $dom -Check $chk -Detail $det -FixHint $rowHint

        $ui['TxtInspectorStatus'].Text  = $st
        $ui['TxtInspectorDomain'].Text  = $dom
        $ui['TxtInspectorCheck'].Text   = $chk
        $ui['TxtInspectorDetail'].Text  = $det
        $ui['TxtInspectorFixHint'].Text = $resolvedHint

        $isGhubRow = ($chk -match '(?i)Logitech G HUB|Onboard Memory Manager') -or (($chk -match '(?i)Bloatware|Virtual Audio') -and ($det -match '(?i)Logitech G HUB'))
        $ui['BtnInspectGhubOmm'].Visibility = if ($isGhubRow) { 'Visible' } else { 'Collapsed' }

        switch ($st) {
            'PASS' {
                $ui['InspectorAccentRail'].Background   = $win.Resources['PassText']
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['PassBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['PassBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['PassText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['PassText']
            }
            'WARN' {
                $ui['InspectorAccentRail'].Background   = $win.Resources['AccentAmber']
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['WarnBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['WarnBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['WarnText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['AccentAmberBright']
            }
            'FAIL' {
                $ui['InspectorAccentRail'].Background   = $win.Resources['FailText']
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['FailBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['FailBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['FailText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['FailText']
            }
            default {
                $ui['InspectorAccentRail'].Background   = $win.Resources['BorderStrong']
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['InfoBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['InfoBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['InfoText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['TextSecondary']
            }
        }
    }

    $selectPreferredRow = {
        $visibleItems = @($view)
        if ($visibleItems.Count -eq 0) {
            $ui['LvChecks'].SelectedItem = $null
            & $updateInspector
            return
        }
        $target = $visibleItems | Where-Object { $_.Status -eq 'FAIL' } | Select-Object -First 1
        if ($null -eq $target) {
            $target = $visibleItems | Where-Object { $_.Status -eq 'WARN' } | Select-Object -First 1
        }
        if ($null -eq $target) {
            $target = $visibleItems[0]
        }
        $ui['LvChecks'].SelectedItem = $target
        try { $ui['LvChecks'].ScrollIntoView($target) } catch {}
        & $updateInspector
    }

    $ui['LvChecks'].Add_SelectionChanged({ & $updateInspector })

    $refreshFilter = {
        param([bool]$AutoSelect = $false)
        $rawQ = [string]$ui['TxtFilter'].Text
        $ui['TxtFilterHint'].Visibility = if ([string]::IsNullOrEmpty($rawQ)) { 'Visible' } else { 'Collapsed' }
        $q = $rawQ.Trim()
        $driftOnly = ([bool]$ui['ChkIssuesOnly'].IsChecked)
        $view.Filter = {
            param($item)
            if ($driftOnly -and $item.Status -in @('PASS', 'INFO')) { return $false }
            if ([string]::IsNullOrWhiteSpace($q)) { return $true }
            return ($item.Domain.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or
                    $item.Check.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or
                    $item.Detail.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
        }
        $visNow = @($view)
        $ui['TxtFilterCount'].Text = ("{0} of {1}" -f $visNow.Count, $rows.Count)
        if ($AutoSelect) {
            & $selectPreferredRow
        } else {
            $curSel = $ui['LvChecks'].SelectedItem
            if ($null -ne $curSel -and ($visNow -contains $curSel)) {
                & $updateInspector
            } else {
                & $selectPreferredRow
            }
        }
    }

    $jumpToDiagnostics = {
        param(
            [bool]$DriftOnly = $false,
            [object]$TargetRow = $null
        )
        & $setActiveTab 'Diagnostics'
        $ui['TxtFilter'].Text = ""
        $ui['ChkIssuesOnly'].IsChecked = $DriftOnly
        & $refreshFilter ($null -eq $TargetRow)
        if ($null -ne $TargetRow) {
            $ui['LvChecks'].SelectedItem = $TargetRow
            & $updateInspector
            try {
                $selCapture = $TargetRow
                $null = $win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Loaded, [action]{
                    try { $ui['LvChecks'].ScrollIntoView($selCapture) } catch {}
                }.GetNewClosure())
            } catch {}
        }
    }

    $populateOverviewNeedsAttention = {
        param($Snap)
        $panel = $ui['PanelTopIssues']
        $panel.Children.Clear()

        $failRows = @($rows | Where-Object { $_.Status -eq 'FAIL' })
        $warnRows = @($rows | Where-Object { $_.Status -eq 'WARN' })
        $issueRows = @($failRows + $warnRows)
        $issueCount = $issueRows.Count

        $ui['BtnViewAllChecks'].Content = ("Inspect all {0} checks ->" -f $Snap.Checks.Count)

        if ($issueCount -eq 0) {
            $ui['BadgeAttention'].Background  = $win.Resources['PassBg']
            $ui['BadgeAttention'].BorderBrush = $win.Resources['PassBorder']
            $ui['TxtAttentionCount'].Foreground = $win.Resources['PassText']
            $ui['TxtAttentionCount'].Text       = "ALL CLEAR"
            $ui['EmptyAttentionState'].Visibility = 'Visible'
            $ui['ScrollTopIssues'].Visibility     = 'Collapsed'
            $ui['BtnViewDriftOnly'].Visibility    = 'Collapsed'
            return
        }

        if ($Snap.FailCount -gt 0) {
            $ui['BadgeAttention'].Background    = $win.Resources['FailBg']
            $ui['BadgeAttention'].BorderBrush   = $win.Resources['FailBorder']
            $ui['TxtAttentionCount'].Foreground = $win.Resources['FailText']
            $ui['TxtAttentionCount'].Text       = if ($Snap.WarnCount -gt 0) { ("{0} FAIL / {1} WARN" -f $Snap.FailCount, $Snap.WarnCount) } else { ("{0} FAIL" -f $Snap.FailCount) }
        } else {
            $ui['BadgeAttention'].Background    = $win.Resources['WarnBg']
            $ui['BadgeAttention'].BorderBrush   = $win.Resources['WarnBorder']
            $ui['TxtAttentionCount'].Foreground = $win.Resources['WarnText']
            $ui['TxtAttentionCount'].Text       = ("{0} DRIFT" -f $Snap.WarnCount)
        }

        $ui['EmptyAttentionState'].Visibility = 'Collapsed'
        $ui['ScrollTopIssues'].Visibility     = 'Visible'
        $ui['BtnViewDriftOnly'].Visibility    = 'Visible'

        $maxShown = [Math]::Min(4, $issueCount)
        for ($idx = 0; $idx -lt $maxShown; $idx++) {
            $rowItem = $issueRows[$idx]
            $isFail = ($rowItem.Status -eq 'FAIL')

            $btn = New-Object System.Windows.Controls.Button
            $btn.Style = $win.Resources['IssueRowBtn']

            $grid = New-Object System.Windows.Controls.Grid
            $c0 = New-Object System.Windows.Controls.ColumnDefinition
            $c0.Width = New-Object System.Windows.GridLength(62, [System.Windows.GridUnitType]::Pixel)
            $c1 = New-Object System.Windows.Controls.ColumnDefinition
            $c1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
            $c2 = New-Object System.Windows.Controls.ColumnDefinition
            $c2.Width = [System.Windows.GridLength]::Auto
            $grid.ColumnDefinitions.Add($c0)
            $grid.ColumnDefinitions.Add($c1)
            $grid.ColumnDefinitions.Add($c2)

            $badge = New-Object System.Windows.Controls.Border
            $badge.CornerRadius = New-Object System.Windows.CornerRadius(2)
            $badge.BorderThickness = New-Object System.Windows.Thickness(1)
            $badge.Padding = New-Object System.Windows.Thickness(7, 2, 7, 2)
            $badge.MinWidth = 48
            $badge.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
            $badge.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
            $badge.Background  = if ($isFail) { $win.Resources['FailBg'] } else { $win.Resources['WarnBg'] }
            $badge.BorderBrush = if ($isFail) { $win.Resources['FailBorder'] } else { $win.Resources['WarnBorder'] }

            $badgeTxt = New-Object System.Windows.Controls.TextBlock
            $badgeTxt.Text = $rowItem.Status
            $badgeTxt.FontFamily = New-Object System.Windows.Media.FontFamily("Cascadia Mono, Consolas")
            $badgeTxt.FontSize = 9.5
            $badgeTxt.FontWeight = [System.Windows.FontWeights]::Bold
            $badgeTxt.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
            $badgeTxt.Foreground = if ($isFail) { $win.Resources['FailText'] } else { $win.Resources['WarnText'] }
            $badge.Child = $badgeTxt
            [System.Windows.Controls.Grid]::SetColumn($badge, 0)
            $null = $grid.Children.Add($badge)

            $textStack = New-Object System.Windows.Controls.StackPanel
            $textStack.VerticalAlignment = [System.Windows.VerticalAlignment]::Center

            $titleRow = New-Object System.Windows.Controls.Grid
            $tc0 = New-Object System.Windows.Controls.ColumnDefinition
            $tc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
            $tc1 = New-Object System.Windows.Controls.ColumnDefinition
            $tc1.Width = [System.Windows.GridLength]::Auto
            $titleRow.ColumnDefinitions.Add($tc0)
            $titleRow.ColumnDefinitions.Add($tc1)

            $chkTxt = New-Object System.Windows.Controls.TextBlock
            $chkTxt.Text = $rowItem.Check
            $chkTxt.FontSize = 12.5
            $chkTxt.FontWeight = [System.Windows.FontWeights]::SemiBold
            $chkTxt.Foreground = $win.Resources['TextPrimary']
            $chkTxt.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
            $chkTxt.ToolTip = $rowItem.Check
            [System.Windows.Controls.Grid]::SetColumn($chkTxt, 0)
            $null = $titleRow.Children.Add($chkTxt)

            $domTxt = New-Object System.Windows.Controls.TextBlock
            $domTxt.Text = $rowItem.Domain
            $domTxt.FontFamily = New-Object System.Windows.Media.FontFamily("Cascadia Mono, Consolas")
            $domTxt.FontSize = 9.5
            $domTxt.FontWeight = [System.Windows.FontWeights]::SemiBold
            $domTxt.Foreground = $win.Resources['TextMuted']
            $domTxt.Margin = New-Object System.Windows.Thickness(8, 2, 0, 0)
            $domTxt.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
            [System.Windows.Controls.Grid]::SetColumn($domTxt, 1)
            $null = $titleRow.Children.Add($domTxt)
            $null = $textStack.Children.Add($titleRow)

            $hintTxt = New-Object System.Windows.Controls.TextBlock
            $hintTxt.Text = $rowItem.FixHint
            $hintTxt.FontSize = 11.5
            $hintTxt.Foreground = $win.Resources['TextSecondary']
            $hintTxt.Margin = New-Object System.Windows.Thickness(0, 3, 0, 0)
            $hintTxt.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
            $hintTxt.ToolTip = $rowItem.FixHint
            $null = $textStack.Children.Add($hintTxt)

            [System.Windows.Controls.Grid]::SetColumn($textStack, 1)
            $null = $grid.Children.Add($textStack)

            $chev = New-Object System.Windows.Controls.TextBlock
            $chev.Text = ">"
            $chev.FontFamily = New-Object System.Windows.Media.FontFamily("Cascadia Mono, Consolas")
            $chev.FontSize = 12
            $chev.Foreground = $win.Resources['TextMuted']
            $chev.Margin = New-Object System.Windows.Thickness(12, 0, 0, 0)
            $chev.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
            [System.Windows.Controls.Grid]::SetColumn($chev, 2)
            $null = $grid.Children.Add($chev)

            $btn.Content = $grid
            $capturedItem = $rowItem
            $btn.Add_Click({
                & $jumpToDiagnostics $false $capturedItem
            }.GetNewClosure())
            $null = $panel.Children.Add($btn)
        }

        if ($issueCount -gt 4) {
            $rem = $issueCount - 4
            $moreBtn = New-Object System.Windows.Controls.Button
            $moreBtn.Style = $win.Resources['LinkBtn']
            $moreBtn.Content = ("+ {0} more items in Diagnostics ->" -f $rem)
            $moreBtn.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
            $moreBtn.Margin = New-Object System.Windows.Thickness(18, 8, 18, 8)
            $moreBtn.Add_Click({
                & $jumpToDiagnostics $true $null
            })
            $null = $panel.Children.Add($moreBtn)
        }
    }

    $updateAdminBadge = {
        if (Test-HardslateLiteAdmin) {
            $ui['BtnAdmin'].Content     = "ADMIN ACTIVE"
            $ui['BtnAdmin'].IsEnabled   = $false
            $ui['BtnAdmin'].Background  = $win.Resources['PassBg']
            $ui['BtnAdmin'].Foreground  = $win.Resources['PassText']
            $ui['BtnAdmin'].BorderBrush = $win.Resources['PassBorder']
        } else {
            $ui['BtnAdmin'].Content   = "ELEVATE ADMIN"
            $ui['BtnAdmin'].IsEnabled = $true
            $ui['BtnAdmin'].ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
            $ui['BtnAdmin'].ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
            $ui['BtnAdmin'].ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
        }
    }

    $splitHardwareBay = {
        param([string]$Raw)
        if ([string]::IsNullOrWhiteSpace($Raw)) { return @("Unknown", "") }
        $parts = $Raw -split '\|', 2
        $primary = $parts[0].Trim()
        $meta = if ($parts.Count -gt 1) { $parts[1].Trim() } else { "" }
        return @($primary, $meta)
    }

    $runAuditToUi = {
        param([bool]$PreserveBenchHeadline = $false)
        $snap = Invoke-HardslateLiteAudit -Profile $state.ActiveProfile
        $state.MatchModeActive  = [bool]$snap.MatchModeActive

        $cpuParts = & $splitHardwareBay $snap.CpuSummary
        $gpuParts = & $splitHardwareBay $snap.GpuSummary
        $dspParts = & $splitHardwareBay $snap.DisplaySummary
        $audParts = & $splitHardwareBay $snap.AudioSummary

        $ui['TxtBayCpu'].Text       = $cpuParts[0]
        $ui['TxtBayCpuMeta'].Text   = $cpuParts[1]
        $ui['BayCpuBox'].ToolTip    = $snap.CpuSummary
        $ui['TxtBayGpu'].Text       = $gpuParts[0]
        $ui['TxtBayGpuMeta'].Text   = $gpuParts[1]
        $ui['BayGpuBox'].ToolTip    = $snap.GpuSummary
        $ui['TxtBayDisp'].Text      = $dspParts[0]
        $ui['TxtBayDispMeta'].Text  = $dspParts[1]
        $ui['BayDispBox'].ToolTip   = $snap.DisplaySummary
        $ui['TxtBayAudio'].Text     = $audParts[0]
        $ui['TxtBayAudioMeta'].Text = $audParts[1]
        $ui['BayAudioBox'].ToolTip  = $snap.AudioSummary

        $ui['TxtPass'].Text     = ("PASS {0}" -f $snap.PassCount)
        $ui['TxtWarn'].Text     = ("WARN {0}" -f $snap.WarnCount)
        $ui['TxtFail'].Text     = ("FAIL {0}" -f $snap.FailCount)
        $ui['TxtTotalChecks'].Text = if ($snap.InfoCount -gt 0) {
            ("{0} total ({1} info)" -f $snap.Checks.Count, $snap.InfoCount)
        } else {
            ("{0} total checks" -f $snap.Checks.Count)
        }
        $ui['TxtLatency'].Text  = ("SCAN {0} ms" -f $snap.ElapsedMs)
        $ui['TxtClock'].Text    = (Get-Date).ToString("HH:mm:ss")

        # Update Readiness Hero Verdict, Accent Rail, Top Wash & Segmented Health Bar
        $scoredCount = [int]$snap.PassCount + [int]$snap.WarnCount + [int]$snap.FailCount
        $issueCount  = [int]$snap.FailCount + [int]$snap.WarnCount

        if ($snap.FailCount -gt 0) {
            $ui['HeroTopRail'].Background     = $win.Resources['FailText']
            $ui['HeroWashOverlay'].Background = $win.Resources['CrimsonPanelWashBrush']
            $ui['TxtHeroVerdict'].Text        = if ($snap.FailCount -eq 1) { "1 Critical Failure" } else { "{0} Critical Failures" -f $snap.FailCount }
            $ui['TxtHeroSummary'].Text        = ("{0} of {1} checks passed - resolve critical failures before competitive play." -f $snap.PassCount, $scoredCount)
        } elseif ($snap.WarnCount -gt 0) {
            $ui['HeroTopRail'].Background     = $win.Resources['AccentAmber']
            $ui['HeroWashOverlay'].Background = $win.Resources['AmberPanelWashBrush']
            $ui['TxtHeroVerdict'].Text        = ("{0} of {1} Checks Ready" -f $snap.PassCount, $scoredCount)
            $ui['TxtHeroSummary'].Text        = if ($snap.WarnCount -eq 1) { "1 drift item needs attention before your next match." } else { "{0} drift items need attention before your next match." -f $snap.WarnCount }
        } else {
            $ui['HeroTopRail'].Background     = $win.Resources['PassText']
            $ui['HeroWashOverlay'].Background = $win.Resources['SagePanelWashBrush']
            $ui['TxtHeroVerdict'].Text        = "All Systems Ready"
            $ui['TxtHeroSummary'].Text        = ("All {0} checks passed with zero detected drift." -f $scoredCount)
        }

        if ($scoredCount -le 0) {
            $ui['PassBarCol'].Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
            $ui['WarnBarCol'].Width = New-Object System.Windows.GridLength(0, [System.Windows.GridUnitType]::Pixel)
            $ui['FailBarCol'].Width = New-Object System.Windows.GridLength(0, [System.Windows.GridUnitType]::Pixel)
        } else {
            $ui['PassBarCol'].Width = if ($snap.PassCount -gt 0) { New-Object System.Windows.GridLength($snap.PassCount, [System.Windows.GridUnitType]::Star) } else { New-Object System.Windows.GridLength(0, [System.Windows.GridUnitType]::Pixel) }
            $ui['WarnBarCol'].Width = if ($snap.WarnCount -gt 0) { New-Object System.Windows.GridLength($snap.WarnCount, [System.Windows.GridUnitType]::Star) } else { New-Object System.Windows.GridLength(0, [System.Windows.GridUnitType]::Pixel) }
            $ui['FailBarCol'].Width = if ($snap.FailCount -gt 0) { New-Object System.Windows.GridLength($snap.FailCount, [System.Windows.GridUnitType]::Star) } else { New-Object System.Windows.GridLength(0, [System.Windows.GridUnitType]::Pixel) }
        }

        # Update Header Diagnostics Tab Badge
        if ($snap.FailCount -gt 0) {
            $ui['BadgeNavDiag'].Background    = $win.Resources['FailBg']
            $ui['BadgeNavDiag'].BorderBrush   = $win.Resources['FailBorder']
            $ui['TxtNavDiagBadge'].Foreground = $win.Resources['FailText']
            $ui['TxtNavDiagBadge'].Text       = [string]$issueCount
        } elseif ($snap.WarnCount -gt 0) {
            $ui['BadgeNavDiag'].Background    = $win.Resources['WarnBg']
            $ui['BadgeNavDiag'].BorderBrush   = $win.Resources['WarnBorder']
            $ui['TxtNavDiagBadge'].Foreground = $win.Resources['WarnText']
            $ui['TxtNavDiagBadge'].Text       = [string]$issueCount
        } else {
            $ui['BadgeNavDiag'].Background    = $win.Resources['BgWell']
            $ui['BadgeNavDiag'].BorderBrush   = $win.Resources['BorderHairline']
            $ui['TxtNavDiagBadge'].Foreground = $win.Resources['TextMuted']
            $ui['TxtNavDiagBadge'].Text       = [string]$snap.Checks.Count
        }

        # Profile Badge & Single Amber CTA Discipline
        if ($snap.IsAutoScan) {
            $ui['TxtProfileTag'].Text         = ("AUTO-SCAN / {0}" -f $snap.ArchClass)
            $ui['BadgeProfile'].Background    = $win.Resources['BgWell']
            $ui['BadgeProfile'].BorderBrush   = $win.Resources['BorderHairline']
            $ui['TxtProfileTag'].Foreground   = $win.Resources['TextSecondary']
            $ui['BtnResetProfile'].Visibility = 'Collapsed'
            $ui['TxtWorkflowMode'].Text       = "AUTO-SCAN"
            $ui['TxtWorkflowMode'].Foreground = $win.Resources['TextSecondary']
            $ui['TxtStep01'].Foreground       = $win.Resources['AccentAmber']
            $ui['TxtStep03'].Foreground       = $win.Resources['TextMuted']
            $ui['BtnExportIntake'].Style      = $win.Resources['PrimaryAmberBtn']
            $ui['BtnEnforce'].Style           = $win.Resources['AmberOutlineBtn']
        } else {
            $ui['TxtProfileTag'].Text         = ("PROFILE / {0}" -f $snap.Codename)
            $ui['BadgeProfile'].Background    = $win.Resources['AmberWash']
            $ui['BadgeProfile'].BorderBrush   = $win.Resources['AmberLine']
            $ui['TxtProfileTag'].Foreground   = $win.Resources['AccentAmberBright']
            $ui['BtnResetProfile'].Visibility = 'Visible'
            $ui['TxtWorkflowMode'].Text       = ("PROFILE / {0}" -f $snap.Codename)
            $ui['TxtWorkflowMode'].Foreground = $win.Resources['AccentAmberBright']
            $ui['TxtStep01'].Foreground       = $win.Resources['TextMuted']
            $ui['TxtStep03'].Foreground       = $win.Resources['AccentAmber']
            $ui['BtnExportIntake'].Style      = $win.Resources['TacticalBtn']
            $ui['BtnEnforce'].Style           = $win.Resources['PrimaryAmberBtn']
        }

        $state.ActiveDisplayHz = & $resolveActiveDisplayHz
        if (-not $PreserveBenchHeadline) {
            & $updateBenchCalculatorHeadline
        }
        & $updatePollPromptFooter

        # Synchronize Header Mode Switch + Overview Match Mode Card
        if ($snap.MatchModeActive) {
            $ui['ArmedTopRail'].Background       = $win.Resources['AccentAmber']
            $ui['BtnMatchSwitch'].Background     = $win.Resources['AmberWashStrong']
            $ui['BtnMatchSwitch'].Foreground     = $win.Resources['AccentAmberBright']
            $ui['BtnMatchSwitch'].BorderBrush    = $win.Resources['AccentAmberBright']
            $ui['BtnWorkSwitch'].ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
            $ui['BtnWorkSwitch'].ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
            $ui['BtnWorkSwitch'].ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)

            $ui['MatchCardTopRail'].Background   = $win.Resources['AccentAmber']
            $ui['MatchCardWash'].Visibility      = 'Visible'
            $ui['BadgeMatchPosture'].Background  = $win.Resources['WarnBg']
            $ui['BadgeMatchPosture'].BorderBrush = $win.Resources['WarnBorder']
            $ui['TxtMatchPosture'].Foreground    = $win.Resources['AccentAmberBright']
            $ui['TxtMatchPosture'].Text          = "ARMED"
            $ui['TxtMatchTitle'].Text            = "Match Mode Armed"
            $ui['TxtMatchDesc'].Text             = "Low-latency power, audio, and display posture active."
            $ui['BtnMatchCardToggle'].Content    = "RETURN TO WORK DESK"
            $ui['BtnMatchCardToggle'].Style      = $win.Resources['AmberOutlineBtn']
        } else {
            $ui['ArmedTopRail'].Background       = $win.Resources['BorderHairline']
            $ui['BtnWorkSwitch'].Background      = $win.Resources['BgCardRaised']
            $ui['BtnWorkSwitch'].Foreground      = $win.Resources['TextPrimary']
            $ui['BtnWorkSwitch'].BorderBrush     = $win.Resources['BorderStrong']
            $ui['BtnMatchSwitch'].ClearValue([System.Windows.Controls.Control]::BackgroundProperty)
            $ui['BtnMatchSwitch'].ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
            $ui['BtnMatchSwitch'].ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)

            $ui['MatchCardTopRail'].Background   = $win.Resources['BorderHairline']
            $ui['MatchCardWash'].Visibility      = 'Collapsed'
            $ui['BadgeMatchPosture'].Background  = $win.Resources['BgWell']
            $ui['BadgeMatchPosture'].BorderBrush = $win.Resources['BorderHairline']
            $ui['TxtMatchPosture'].Foreground    = $win.Resources['TextSecondary']
            $ui['TxtMatchPosture'].Text          = "WORK DESK"
            $ui['TxtMatchTitle'].Text            = "Daily Work Desk"
            $ui['TxtMatchDesc'].Text             = "Standard desktop posture. Arm Match Mode before CS2."
            $ui['BtnMatchCardToggle'].Content    = "ARM MATCH MODE"
            $ui['BtnMatchCardToggle'].Style      = $win.Resources['TacticalBtn']
        }

        $state.LastChecks = @($snap.Checks)
        for ($i = 0; $i -lt $snap.Checks.Count; $i++) {
            $c = $snap.Checks[$i]
            $hintVal = Get-HardslateCheckFixHint -CheckRow $c
            if ($i -lt $rows.Count) {
                $rows[$i].Status  = $c.Status
                $rows[$i].Domain  = $c.Domain
                $rows[$i].Check   = $c.Check
                $rows[$i].Detail  = $c.Detail
                $rows[$i].FixHint = $hintVal
            } else {
                $item = New-Object HardslateLiteNative.AuditRowItem
                $item.Status  = $c.Status
                $item.Domain  = $c.Domain
                $item.Check   = $c.Check
                $item.Detail  = $c.Detail
                $item.FixHint = $hintVal
                $rows.Add($item)
            }
        }
        while ($rows.Count -gt $snap.Checks.Count) {
            $rows.RemoveAt($rows.Count - 1)
        }
        & $refreshFilter $true
        & $populateOverviewNeedsAttention $snap

        $ghubNow = Get-SafeProp $snap 'LogitechGHub' $null
        $state.LastGhubPosture = $ghubNow
        $ghubDetected = ($null -ne $ghubNow -and [bool](Get-SafeProp $ghubNow 'Detected' $false))
        $ui['StripTuningGhubOmm'].Visibility = if ($ghubDetected) { 'Visible' } else { 'Collapsed' }
        if ($ghubDetected) {
            $uStNow = Get-HardslateUiState
            $ui['StripGhubOmmPrompt'].Visibility = if (-not [bool]$uStNow.ghubOmmPromptDismissed) { 'Visible' } else { 'Collapsed' }
        } else {
            $ui['StripGhubOmmPrompt'].Visibility = 'Collapsed'
        }
        return $snap
    }

    $refreshGhubModalContent = {
        $gp = $state.LastGhubPosture
        if ($null -eq $gp -and ($null -ne (Get-Command -Name 'Get-HardslateLogitechGHubPosture' -ErrorAction SilentlyContinue))) {
            $gp = Get-HardslateLogitechGHubPosture
            $state.LastGhubPosture = $gp
        }
        if ($null -ne $gp -and [bool](Get-SafeProp $gp 'Detected' $false)) {
            $rList = @(Get-SafeProp $gp 'RunningProcesses' @())
            $sList = @(Get-SafeProp $gp 'ActiveServices' @())
            $rTxt  = if ($rList.Count -gt 0) { $rList -join ', ' } else { 'None running' }
            $sTxt  = if ($sList.Count -gt 0) { $sList -join ', ' } else { 'None active' }
            $mTxt  = if ([bool](Get-SafeProp $gp 'HasLogitechMouse' $false)) { 'Yes' } else { 'Not currently plugged in / generic HID' }
            $ui['TxtGhubModalStatus'].Text = ("Installed={0} | Running={1} | Services={2} | Logitech Mouse={3}" -f [bool](Get-SafeProp $gp 'Installed' $false), $rTxt, $sTxt, $mTxt)
            $ui['TxtGhubModalStatus'].Foreground = $win.Resources['AccentAmberBright']
            $ui['BtnGhubLaunchUninstall'].IsEnabled = $true
        } else {
            $ui['TxtGhubModalStatus'].Text = "Clean - Logitech G HUB is not installed or running on this PC."
            $ui['TxtGhubModalStatus'].Foreground = $win.Resources['PassText']
            $ui['BtnGhubLaunchUninstall'].IsEnabled = $false
        }
        if ($null -ne $gp -and [bool](Get-SafeProp $gp 'HasLogitechAudioDevice' $false)) {
            $ui['BorderGhubHeadsetCaveat'].BorderBrush = $win.Resources['WarnBorder']
            $ui['BorderGhubHeadsetCaveat'].Background  = $win.Resources['WarnBg']
            $ui['TxtGhubHeadsetCaveat'].Foreground     = $win.Resources['WarnText']
            $ui['TxtGhubHeadsetCaveat'].Text           = "HEADSET / AUDIO CAVEAT: A Logitech audio device was detected on this PC. Keep G HUB ONLY if you rely on Blue VO!CE mic EQ or Logitech headset software DSP. If you only use standard WASAPI stereo audio + a Logitech G mouse, migrating to OMM is still recommended."
        } else {
            $ui['BorderGhubHeadsetCaveat'].BorderBrush = $win.Resources['BorderHairline']
            $ui['BorderGhubHeadsetCaveat'].Background  = $win.Resources['BgWell']
            $ui['TxtGhubHeadsetCaveat'].Foreground     = $win.Resources['TextSecondary']
            $ui['TxtGhubHeadsetCaveat'].Text           = "When to keep G HUB: Keep G HUB only if you actively rely on Blue VO!CE mic EQ / Logitech headset software DSP or a Logitech racing wheel. For Logitech G mice (Superlight, PRO X, G305, G502, etc.), OMM handles DPI, report rate, button maps, and LIGHTSPEED pairing without any background software."
        }
    }

    $openGhubModal = {
        & $refreshGhubModalContent
        $ui['ModalGhubOmm'].Visibility = 'Visible'
    }

    $syncManageAutoexecCheckbox = {
        $state.SyncingAutoexecUi = $true
        try {
            $cs2P = Get-SafeProp $state.ActiveProfile 'cs2'
            $ui['ChkManageCs2Autoexec'].IsChecked = [bool](Get-SafeProp $cs2P 'manageAutoexec' $false)
        } finally {
            $state.SyncingAutoexecUi = $false
        }
    }

    $syncAutoexecCheckboxToProfile = {
        if ($state.SyncingAutoexecUi) { return }
        $cs2P = Get-SafeProp $state.ActiveProfile 'cs2'
        if ($null -ne $cs2P) {
            $checkedVal = [bool]$ui['ChkManageCs2Autoexec'].IsChecked
            if ($null -ne $cs2P.PSObject.Properties['manageAutoexec']) {
                $cs2P.manageAutoexec = $checkedVal
            } else {
                $cs2P | Add-Member -MemberType NoteProperty -Name 'manageAutoexec' -Value $checkedVal -Force
            }
        }
    }
    $ui['ChkManageCs2Autoexec'].Add_Checked($syncAutoexecCheckboxToProfile)
    $ui['ChkManageCs2Autoexec'].Add_Unchecked($syncAutoexecCheckboxToProfile)

    $refreshCs2PrefsUi = {
        $csSnap = Get-HardslateCs2PrefsSnapshot
        $ui['TxtCs2Source'].Text      = ("Source: {0}" -f $csSnap.SourceLabel)
        $ui['TxtCsSens'].Text         = $csSnap.Sensitivity
        $ui['TxtCsSize'].Text         = $csSnap.Size
        $ui['TxtCsGap'].Text          = $csSnap.Gap
        $ui['TxtCsThick'].Text        = $csSnap.Thickness
        $ui['TxtCsColor'].Text        = $csSnap.Color
        $ui['ChkCsDot'].IsChecked     = ($csSnap.Dot -eq '1')
        $ui['ChkCsOutline'].IsChecked = ($csSnap.Outline -eq '1')

        $loadsPrefs = [bool](Get-SafeProp $csSnap 'AutoexecLoadsPrefs' $false)
        $hasPrefs   = [bool](Get-SafeProp $csSnap 'HasPrefsFile' $false)
        if ($loadsPrefs) {
            $ui['TxtCs2PrefsNotice'].Text       = "autoexec.cfg contains 'exec hardslate_prefs.cfg' - saved prefs load automatically on CS2 launch."
            $ui['TxtCs2PrefsNotice'].Foreground = $win.Resources['PassText']
        } elseif ($hasPrefs) {
            $ui['TxtCs2PrefsNotice'].Text       = "Notice: hardslate_prefs.cfg exists, but autoexec.cfg does not include 'exec hardslate_prefs.cfg'. Add that line or run it in CS2 console to load saved prefs."
            $ui['TxtCs2PrefsNotice'].Foreground = $win.Resources['WarnText']
        } else {
            $ui['TxtCs2PrefsNotice'].Text       = "Optional export: saving writes hardslate_prefs.cfg without modifying autoexec.cfg. Add 'exec hardslate_prefs.cfg' to autoexec.cfg (or run in CS2 console) to load it."
            $ui['TxtCs2PrefsNotice'].Foreground = $win.Resources['TextMuted']
        }
        & $updateLiveEdpi
    }

    $refreshRollbackReceiptUi = {
        $rbkSt = Get-HardslateRollbackStatus
        if ($rbkSt.HasGolden) {
            $ui['TxtReceiptGolden'].Text       = ("LOCKED  |  {0}" -f $rbkSt.GoldenCapturedUtc)
            $ui['TxtReceiptGolden'].Foreground = $win.Resources['PassText']
        } else {
            $ui['TxtReceiptGolden'].Text       = "Not captured yet (captured automatically before first live change)"
            $ui['TxtReceiptGolden'].Foreground = $win.Resources['TextMuted']
        }
        if ($rbkSt.HasLatest) {
            $ui['TxtReceiptLatest'].Text       = ("{0}  ({1} snapshot(s))" -f $rbkSt.LatestCapturedUtc, [Math]::Max(1, [int]$rbkSt.HistoryCount))
            $ui['TxtReceiptLatest'].Foreground = $win.Resources['TextPrimary']
        } else {
            $ui['TxtReceiptLatest'].Text       = "No per-run snapshot captured yet"
            $ui['TxtReceiptLatest'].Foreground = $win.Resources['TextMuted']
        }
        if ($rbkSt.HasReceipt -and -not [string]::IsNullOrWhiteSpace($rbkSt.ReceiptText)) {
            $ui['TxtReceiptBody'].Text = $rbkSt.ReceiptText
            $ui['BtnOpenReceiptNotepad'].IsEnabled = $true
        } else {
            $ui['TxtReceiptBody'].Text = "No live mutations have been applied yet on this machine.`r`nOnce you apply a baseline, save CS2 prefs, or arm Match Mode, every actual Before -> After change will appear here."
            $ui['BtnOpenReceiptNotepad'].IsEnabled = $false
        }

        $ui['BtnRollbackLatest'].IsEnabled = [bool]$rbkSt.HasLatest
        $ui['BtnRollbackGolden'].IsEnabled = [bool]$rbkSt.HasAnyBackup
        $ui['BtnRollback'].IsEnabled       = [bool]$rbkSt.HasAnyBackup
        if ([bool]$rbkSt.HasAnyBackup) {
            $ui['BtnRollback'].ToolTip = "Restore immutable pre-HARDSLATE golden snapshot (Windows, PCIe/NIC, audio, power, and HARDSLATE CS2 files)"
        } else {
            $ui['BtnRollback'].ToolTip = "No rollback snapshot captured yet (created automatically before your first live change)"
        }

        # Populate Snapshot History Picker (Golden + Timestamped History)
        $ui['CmbRollbackSnapshot'].Items.Clear()
        $histItems = @()
        if ($null -ne (Get-Command -Name 'Get-HardslateSnapshotHistory' -ErrorAction SilentlyContinue)) {
            try { $histItems = @(Get-HardslateSnapshotHistory) } catch { $histItems = @() }
        }
        $state.SnapshotHistory = $histItems
        if ($histItems.Count -gt 0) {
            foreach ($h in $histItems) {
                $cbItem = New-Object System.Windows.Controls.ComboBoxItem
                $cbItem.Content = [string](Get-SafeProp $h 'Label' ([string](Get-SafeProp $h 'CapturedUtc' 'Snapshot')))
                $cbItem.Tag     = $h
                $null = $ui['CmbRollbackSnapshot'].Items.Add($cbItem)
            }
            $ui['CmbRollbackSnapshot'].SelectedIndex   = 0
            $ui['CmbRollbackSnapshot'].IsEnabled       = $true
            $ui['BtnPreviewRollbackDiff'].IsEnabled    = $true
            $ui['BtnRollbackSelected'].IsEnabled       = $true
        } else {
            $emptyItem = New-Object System.Windows.Controls.ComboBoxItem
            $emptyItem.Content   = "No snapshots captured yet"
            $emptyItem.IsEnabled = $false
            $null = $ui['CmbRollbackSnapshot'].Items.Add($emptyItem)
            $ui['CmbRollbackSnapshot'].SelectedIndex   = 0
            $ui['CmbRollbackSnapshot'].IsEnabled       = $false
            $ui['BtnPreviewRollbackDiff'].IsEnabled    = $false
            $ui['BtnRollbackSelected'].IsEnabled       = $false
        }

        if ($rbkSt.HasReceipt) {
            $ui['BtnChangeReceipt'].ToolTip = ("Last receipt ready ({0} snapshot(s) saved). Click to inspect changes and rollback status." -f [Math]::Max(1, [int]$rbkSt.HistoryCount))
        } else {
            $ui['BtnChangeReceipt'].ToolTip = "Inspect before/after change receipt and rollback snapshot status"
        }
        return $rbkSt
    }

    & $setActiveTab 'Overview'
    & $updateAdminBadge
    & $syncManageAutoexecCheckbox
    $initialSnap = & $runAuditToUi

    # Show Slim First-Run Sage Reassurance Strip only on first run (persisted in ui-state.json)
    $uiState = Get-HardslateUiState
    if (-not $uiState.trustNoticeDismissed) {
        $ui['StripTrustFirstRun'].Visibility = 'Visible'
    }

    & $refreshCs2PrefsUi
    $null = & $refreshRollbackReceiptUi

    if ($ValidateUiOnly) {
        if ($null -eq $win.Icon) {
            throw "ValidateUi failure: Synthesized M12-A Window Icon was null."
        }
        if ($initialSnap.Checks.Count -gt 0) {
            if ($null -eq $ui['LvChecks'].SelectedItem) {
                throw "ValidateUi failure: Selected Check Inspector did not auto-select a row."
            }
            if ([string]::IsNullOrWhiteSpace($ui['TxtInspectorCheck'].Text) -or
                [string]::IsNullOrWhiteSpace($ui['TxtInspectorDetail'].Text) -or
                [string]::IsNullOrWhiteSpace($ui['TxtInspectorFixHint'].Text) -or
                $ui['TxtInspectorFixHint'].Text -eq '--') {
                throw "ValidateUi failure: Selected Check Inspector fields were not populated."
            }
        }
        Write-Host ("VALIDATE_UI_OK: Checks={0} Pass={1} Warn={2} Fail={3} Info={4} Arch={5} ElapsedMs={6} Inspector={7}/{8}" -f `
            $initialSnap.Checks.Count, $initialSnap.PassCount, $initialSnap.WarnCount, $initialSnap.FailCount, $initialSnap.InfoCount, $initialSnap.ArchClass, $initialSnap.ElapsedMs, $ui['TxtInspectorStatus'].Text, $ui['TxtInspectorDomain'].Text)
        return
    }

    Write-HardslateLiteLog -Level OK -Message ("HARDSLATE v{0} ready ({1} checks in {2} ms)." -f $script:HardslateLiteVersion, $initialSnap.Checks.Count, $initialSnap.ElapsedMs) -Sink $appendConsole

    # Warn if UAC Over-the-Shoulder switched Windows user accounts (HKCU / %LOCALAPPDATA% differ)
    if (-not [string]::IsNullOrWhiteSpace($InvokingUser) -and ($InvokingUser.Trim() -ine $env:USERNAME)) {
        $otsMsg = "UAC Over-the-Shoulder elevation switched Windows user accounts. HKCU settings (mouse/GameDVR) and %LOCALAPPDATA%\HardslateLite snapshots now target the elevated administrator account instead of your original Windows user account."
        Write-HardslateLiteLog -Level WARN -Message $otsMsg -Sink $appendConsole
        & $showConfirmBanner $otsMsg "DISMISS" $null
    }

    # Responsive last-column auto-stretch on resize
    $ui['LvChecks'].Add_SizeChanged({ & $resizeDetailColumn })

    # Non-blocking 100ms timer for async WM_INPUT Poll Benchmark
    $benchTimer = New-Object System.Windows.Threading.DispatcherTimer
    $benchTimer.Interval = [TimeSpan]::FromMilliseconds(100)
    $benchTimer.Add_Tick({
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) {
            $el   = [HardslateLiteNative.RawInputBenchInterop]::LiveElapsedMs
            $pkts = [HardslateLiteNative.RawInputBenchInterop]::LivePacketCount
            $remSec = [Math]::Max(0.0, (3000 - $el) / 1000.0)
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
            $ui['BenchVerdictRail'].Background = $win.Resources['AccentAmber']
            $ui['TxtBenchHeadline'].Text = ("CAPTURING... {0:0.0}s remaining  |  {1} packets  |  Keep swirling smoothly" -f $remSec, $pkts)
        } else {
            $benchTimer.Stop()
            $ui['BtnRunBench'].IsEnabled = $true
            $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $rep) {
                $ui['TxtBenchHeadline'].Text = (& $cleanBenchHeadline $rep.Headline)
                if ($rep.Verdict -eq 'PASS') {
                    $ui['TxtBenchHeadline'].Foreground = $win.Resources['PassText']
                    $ui['BenchVerdictRail'].Background = $win.Resources['PassText']
                } elseif ($rep.Verdict -eq 'FAIL') {
                    $ui['TxtBenchHeadline'].Foreground = $win.Resources['FailText']
                    $ui['BenchVerdictRail'].Background = $win.Resources['FailText']
                } else {
                    $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
                    $ui['BenchVerdictRail'].Background = $win.Resources['AccentAmber']
                }
                $ui['TxtBenchHz'].Text       = ("{0} Hz (pk {1})" -f $rep.SaturatedHz, $rep.PeakBurstHz)
                $ui['TxtBenchCadence'].Text  = ("{0} us" -f $rep.TrueCadenceUs)
                $ui['TxtBenchIps'].Text      = ("{0} in/s (req {1})" -f $rep.PeakHandSpeedIps, $rep.RequiredIps)
                $p99Us = [double](Get-SafeProp $rep 'P99IntervalUs' 0.0)
                $peakStallUs = [double](Get-SafeProp $rep 'PeakStallUs' 0.0)
                if ($p99Us -gt 0.0 -or $peakStallUs -gt 0.0) {
                    $inv = [System.Globalization.CultureInfo]::InvariantCulture
                    $ui['TxtBenchJitter'].FontSize = 12.5
                    $ui['TxtBenchJitter'].Text     = [string]::Format($inv, "+/-{0} us  (p99 {1:0} / pk {2:0})", $rep.JitterStdDevUs, $p99Us, $peakStallUs)
                } else {
                    $ui['TxtBenchJitter'].FontSize = 15.0
                    $ui['TxtBenchJitter'].Text     = ("+/-{0} us" -f $rep.JitterStdDevUs)
                }
                $lvl = if ($rep.Verdict -eq 'PASS') { 'OK' } else { 'WARN' }
                Write-HardslateLiteLog -Level $lvl -Message ("Poll Bench: " + $rep.Summary) -Sink $appendConsole
                if ([bool]$rep.Success) {
                    try { $null = & $runAuditToUi $true } catch {}
                } else {
                    & $updatePollPromptFooter
                }
            }
        }
    })

    $invokeRescanAction = {
        & $invokeBusyAction {
            $null = & $runAuditToUi
        } "Scanning hardware & OS posture..."
    }

    $invokeEnterMatch = {
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        if ($state.MatchModeActive) {
            Write-HardslateLiteLog -Level INFO -Message "Match Mode is already armed." -Sink $appendConsole
            return
        }
        & $invokeBusyAction {
            Enter-HardslateMatchMode -Profile $state.ActiveProfile -WhatIf $false `
                -FenceVoip ([bool]$ui['ChkFenceVoip'].IsChecked) `
                -CloseBrowsers ([bool]$ui['ChkCloseBrowsers'].IsChecked) `
                -LogSink $appendConsole
            $null = & $runAuditToUi
            $null = & $refreshRollbackReceiptUi
        } "Arming Match Mode..."
    }

    $invokeExitMatch = {
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        if (-not $state.MatchModeActive) {
            Write-HardslateLiteLog -Level INFO -Message "Daily Work Mode is already active." -Sink $appendConsole
            return
        }
        & $invokeBusyAction {
            $null = Exit-HardslateMatchMode -WhatIf $false -LogSink $appendConsole
            $null = & $runAuditToUi
            $null = & $refreshRollbackReceiptUi
        } "Restoring Daily Work Desk..."
    }

    $inspectScriptAction = {
        if (-not [string]::IsNullOrWhiteSpace($state.RunnerPath) -and [System.IO.File]::Exists($state.RunnerPath)) {
            try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $state.RunnerPath) } catch {}
        }
    }

    $dismissTrustAction = {
        try { Save-HardslateUiState -TrustNoticeDismissed $true } catch {}
        $ui['BannerTrust'].Visibility        = 'Collapsed'
        $ui['StripTrustFirstRun'].Visibility = 'Collapsed'
        Write-HardslateLiteLog -Level INFO -Message "Safety & Privacy notice dismissed (re-open anytime via SAFETY)." -Sink $appendConsole
    }

    $ui['BtnStripOpenGhubOmm'].Add_Click({ & $openGhubModal })
    $ui['BtnTuningOpenGhubOmm'].Add_Click({ & $openGhubModal })
    $ui['BtnInspectGhubOmm'].Add_Click({ & $openGhubModal })
    $ui['BtnStripDismissGhubOmm'].Add_Click({
        try { Save-HardslateUiState -GhubOmmPromptDismissed $true } catch {}
        $ui['StripGhubOmmPrompt'].Visibility = 'Collapsed'
        Write-HardslateLiteLog -Level INFO -Message "Dismissed G HUB -> OMM launch banner (re-open anytime from Audit Inspector or Tuning)." -Sink $appendConsole
    })
    $ui['BtnCloseGhubModal'].Add_Click({ $ui['ModalGhubOmm'].Visibility = 'Collapsed' })
    $ui['BackdropGhubOmm'].Add_MouseLeftButtonUp({ $ui['ModalGhubOmm'].Visibility = 'Collapsed' })
    $ui['BtnGhubOpenOmmUrl'].Add_Click({
        $ommUrl = "https://support.logi.com/hc/en-us/articles/360059641133"
        try {
            Start-Process -FilePath $ommUrl
            Write-HardslateLiteLog -Level INFO -Message ("Opened official Logitech Onboard Memory Manager page: {0}" -f $ommUrl) -Sink $appendConsole
        } catch {
            Write-HardslateLiteLog -Level WARN -Message ("Could not open browser automatically. Visit: {0}" -f $ommUrl) -Sink $appendConsole
        }
    })
    $ui['BtnGhubLaunchUninstall'].Add_Click({
        if ($state.IsBusy) { return }
        & $showConfirmBanner "Confirm: Have you ALREADY saved your DPI, polling rate, and side-button binds to Onboard Memory via Logitech OMM? Uninstalling G HUB first will revert your mouse to factory onboard defaults." "LAUNCH UNINSTALLER" {
            try {
                $uRes = Start-HardslateLogitechGHubUninstaller -LogSink $appendConsole
                if ($null -ne $uRes -and $uRes.Method -eq 'WindowsApps') {
                    & $setLogDrawerOpen $true
                }
            } catch {
                Write-HardslateLiteLog -Level ERROR -Message ("Failed to launch Logitech G HUB uninstaller: {0}" -f $_.Exception.Message) -Sink $appendConsole
            }
        } "CANCEL" $null
    })
    $ui['BtnGhubRescan'].Add_Click({
        if ($state.IsBusy) { return }
        & $invokeRescanAction
        & $refreshGhubModalContent
    })

    # Navigation & Overview Shortcut Handlers
    $ui['BtnNavOverview'].Add_Click({ & $setActiveTab 'Overview' })
    $ui['BtnNavDiagnostics'].Add_Click({ & $setActiveTab 'Diagnostics' })
    $ui['BtnNavTuning'].Add_Click({ & $setActiveTab 'Tuning' })

    $ui['BtnOverviewRescan'].Add_Click({ & $invokeRescanAction })
    $ui['BtnHeroWarn'].Add_Click({ & $jumpToDiagnostics $true $null })
    $ui['BtnHeroFail'].Add_Click({ & $jumpToDiagnostics $true $null })
    $ui['BtnViewAllChecks'].Add_Click({ & $jumpToDiagnostics $false $null })
    $ui['BtnViewDriftOnly'].Add_Click({ & $jumpToDiagnostics $true $null })
    $ui['BtnJumpPollBench'].Add_Click({ & $setActiveTab 'Tuning' })

    # Diagnostics & Log Drawer Handlers
    $ui['TxtFilter'].Add_TextChanged({ & $refreshFilter })
    $ui['ChkIssuesOnly'].Add_Click({ & $refreshFilter })
    $ui['BtnRefresh'].Add_Click({ & $invokeRescanAction })
    $ui['BtnToggleLog'].Add_Click({
        $isOpen = ($ui['DrawerActivityLog'].Visibility -eq 'Visible')
        & $setLogDrawerOpen (-not $isOpen)
    })
    $ui['BtnHideLog'].Add_Click({ & $setLogDrawerOpen $false })
    $ui['BtnClearLog'].Add_Click({ $ui['TxtConsole'].Clear() })
    $ui['BtnCopyLog'].Add_Click({
        try { [System.Windows.Clipboard]::SetText($ui['TxtConsole'].Text) } catch {}
    })
    $ui['BtnCopyCheck'].Add_Click({
        try {
            $selRow = $ui['LvChecks'].SelectedItem
            if ($null -eq $selRow) { return }
            $clipLine = Format-HardslateSafeText -Text ("[{0}] {1} / {2} | {3} | {4}" -f `
                $ui['TxtInspectorStatus'].Text, `
                $ui['TxtInspectorDomain'].Text, `
                $ui['TxtInspectorCheck'].Text, `
                $ui['TxtInspectorDetail'].Text, `
                $ui['TxtInspectorFixHint'].Text)
            [System.Windows.Clipboard]::SetText($clipLine)
            Write-HardslateLiteLog -Level INFO -Message ("Copied check to clipboard: [{0}] {1} / {2}" -f $ui['TxtInspectorStatus'].Text, $ui['TxtInspectorDomain'].Text, $ui['TxtInspectorCheck'].Text) -Sink $appendConsole
        } catch {}
    })

    # Global Keyboard Shortcuts (F5, Ctrl+F, Ctrl+1/2/3, Ctrl+L, Esc)
    $win.Add_PreviewKeyDown({
        param($sender, $e)
        if ($state.IsBusy) { return }
        $mods = [System.Windows.Input.Keyboard]::Modifiers

        if ($e.Key -eq [System.Windows.Input.Key]::F5) {
            $e.Handled = $true
            & $invokeRescanAction
            return
        }
        if ($mods -eq [System.Windows.Input.ModifierKeys]::Control) {
            if ($e.Key -eq [System.Windows.Input.Key]::F) {
                $e.Handled = $true
                & $setActiveTab 'Diagnostics'
                $null = $ui['TxtFilter'].Focus()
                $ui['TxtFilter'].SelectAll()
                return
            }
            if ($e.Key -eq [System.Windows.Input.Key]::D1) {
                $e.Handled = $true
                & $setActiveTab 'Overview'
                return
            }
            if ($e.Key -eq [System.Windows.Input.Key]::D2) {
                $e.Handled = $true
                & $setActiveTab 'Diagnostics'
                return
            }
            if ($e.Key -eq [System.Windows.Input.Key]::D3) {
                $e.Handled = $true
                & $setActiveTab 'Tuning'
                return
            }
            if ($e.Key -eq [System.Windows.Input.Key]::L) {
                $e.Handled = $true
                $isOpen = ($ui['DrawerActivityLog'].Visibility -eq 'Visible')
                & $setLogDrawerOpen (-not $isOpen)
                return
            }
        }
        if ($e.Key -eq [System.Windows.Input.Key]::Escape) {
            if ($ui['BannerConfirm'].Visibility -eq 'Visible') {
                $e.Handled = $true
                & $hideConfirmBanner
                return
            }
            if ($ui['ModalPreApplyPreview'].Visibility -eq 'Visible') {
                $e.Handled = $true
                $ui['ModalPreApplyPreview'].Visibility = 'Collapsed'
                return
            }
            if ($ui['ModalGhubOmm'].Visibility -eq 'Visible') {
                $e.Handled = $true
                $ui['ModalGhubOmm'].Visibility = 'Collapsed'
                return
            }
            if ($ui['ModalReceipt'].Visibility -eq 'Visible') {
                $e.Handled = $true
                $ui['ModalReceipt'].Visibility = 'Collapsed'
                return
            }
            if ($ui['BannerTrust'].Visibility -eq 'Visible') {
                $e.Handled = $true
                $ui['BannerTrust'].Visibility = 'Collapsed'
                return
            }
            if ($ui['TxtFilter'].IsKeyboardFocused -or $ui['TxtFilter'].IsKeyboardFocusWithin -or $ui['TxtFilter'].IsFocused) {
                $e.Handled = $true
                $ui['TxtFilter'].Clear()
                return
            }
            if ($ui['DrawerActivityLog'].Visibility -eq 'Visible') {
                $e.Handled = $true
                & $setLogDrawerOpen $false
                return
            }
        }
    })

    $ui['BtnConfirmNo'].Add_Click({
        $cancelAct = $state.PendingCancel
        & $hideConfirmBanner
        if ($null -ne $cancelAct) {
            try { & $cancelAct } catch { Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole }
        }
    })
    $ui['BtnConfirmYes'].Add_Click({
        $act = $state.PendingConfirm
        & $hideConfirmBanner
        if ($null -ne $act) {
            try { & $act } catch { Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole }
        }
    })

    foreach ($hb in $hzButtons) {
        $hb.Add_Click({
            $state.SelectedHz = [int]$this.Tag
            & $updateSegmentVisuals
        }.GetNewClosure())
    }
    foreach ($db in $dpiButtons) {
        $db.Add_Click({
            $state.SelectedDpi = [int]$this.Tag
            & $updateSegmentVisuals
        }.GetNewClosure())
    }
    $ui['TxtCustomDpi'].Add_TextChanged({
        if ($state.SyncingDpiText) { return }
        $rawDpi = ([string]$ui['TxtCustomDpi'].Text).Trim()
        $parsedDpi = 0
        if ([int]::TryParse($rawDpi, [ref]$parsedDpi) -and $parsedDpi -ge 200 -and $parsedDpi -le 32000) {
            $state.SelectedDpi = $parsedDpi
            $state.SyncingDpiText = $true
            try {
                & $updateSegmentVisuals
            } finally {
                $state.SyncingDpiText = $false
            }
        } else {
            $ui['TxtCustomDpi'].BorderBrush = $win.Resources['FailText']
        }
    })
    $ui['TxtCustomDpi'].Add_LostFocus({
        $rawDpi = ([string]$ui['TxtCustomDpi'].Text).Trim()
        $parsedDpi = 0
        if (-not ([int]::TryParse($rawDpi, [ref]$parsedDpi) -and $parsedDpi -ge 200 -and $parsedDpi -le 32000)) {
            $state.SyncingDpiText = $true
            try {
                $ui['TxtCustomDpi'].Text = [string]([int]$state.SelectedDpi)
                & $updateSegmentVisuals
            } finally {
                $state.SyncingDpiText = $false
            }
        }
    })
    $ui['TxtCsSens'].Add_TextChanged({ & $updateLiveEdpi })

    $maybePromptNicRestart = {
        param([string]$SourceOp = 'ApplyBaseline')
        $varName = if ($SourceOp -eq 'Rollback') { 'LastRollbackRebootState' } else { 'LastEnforceRebootState' }
        $v = Get-Variable -Name $varName -Scope Script -ErrorAction SilentlyContinue
        $rSt = if ($null -ne $v) { $v.Value } else { $null }
        if ($null -eq $rSt) { return }
        $nicNeeded = [bool](Get-SafeProp $rSt 'NicResetRequired' $false)
        $rebNeeded = [bool](Get-SafeProp $rSt 'RebootRequired' $false)
        if ($nicNeeded -and -not $rebNeeded) {
            & $showConfirmBanner `
                "Ethernet NIC driver properties were updated (no full reboot required). Restart the Ethernet adapter now to apply changes? Connection will briefly drop for ~3 seconds." `
                "RESTART ETHERNET NIC" {
                    & $invokeBusyAction {
                        $okNic = Restart-HardslateTargetNic -Profile $state.ActiveProfile -LogSink $appendConsole
                        if ($okNic) {
                            Write-HardslateLiteLog -Level OK -Message "Ethernet adapter restarted cleanly; updated NIC properties are now active." -Sink $appendConsole
                        }
                        $null = & $runAuditToUi
                    } "Restarting target Ethernet NIC..."
                } `
                "LATER" $null
        }
    }

    $renderPreApplyFilteredDiff = {
        $state.PreApplySkipDomains.Clear()
        foreach ($child in $ui['PanelPreApplyDomains'].Children) {
            if ($child -is [System.Windows.Controls.CheckBox] -and (-not [bool]$child.IsChecked)) {
                $null = $state.PreApplySkipDomains.Add([string]$child.Tag)
            }
        }
        $allCh = @($state.PreApplyChanges)
        $activeCh = @($allCh | Where-Object { -not $state.PreApplySkipDomains.Contains([string]$_.Domain) })
        if ($state.PreApplySkipDomains.Count -gt 0) {
            $ui['TxtPreApplyHeader'].Text = ("PRE-APPLY DIFF PREVIEW  /  {0} OF {1} CHANGE(S) SELECTED ({2} DOMAIN SKIPPED)" -f $activeCh.Count, $allCh.Count, $state.PreApplySkipDomains.Count)
        } else {
            $ui['TxtPreApplyHeader'].Text = ("PRE-APPLY DIFF PREVIEW  /  {0} PENDING CHANGE(S)" -f $allCh.Count)
        }

        if ($allCh.Count -eq 0) {
            $ui['TxtPreApplyDiff'].Text = "Zero pending changes detected.`r`nAll targeted OS, registry, power, audio, and optional CS2 settings already match the active profile."
            $ui['BtnConfirmPreApply'].IsEnabled = $false
        } elseif ($activeCh.Count -eq 0) {
            $ui['TxtPreApplyDiff'].Text = "All pending domains are currently unchecked.`r`nCheck at least one domain above to commit changes."
            $ui['BtnConfirmPreApply'].IsEnabled = $false
        } else {
            $diffSb = New-Object System.Text.StringBuilder
            $idxNum = 0
            foreach ($ch in $activeCh) {
                $idxNum++
                $null = $diffSb.AppendLine(("{0:D2}. [{1}] {2}" -f $idxNum, $ch.Domain, (Format-HardslateSafeText -Text ([string]$ch.Target))))
                $null = $diffSb.AppendLine(("    Before : {0}" -f (Format-HardslateSafeText -Text ([string]$ch.Before))))
                $null = $diffSb.AppendLine(("    After  : {0}" -f (Format-HardslateSafeText -Text ([string]$ch.After))))
                $null = $diffSb.AppendLine("")
            }
            $ui['TxtPreApplyDiff'].Text = $diffSb.ToString().TrimEnd()
            $ui['BtnConfirmPreApply'].IsEnabled = $true
        }
    }

    # Safety & Privacy Strip / Modal Handlers
    $ui['BtnPrivacyToggle'].Add_Click({
        $ui['BannerTrust'].Visibility = if ($ui['BannerTrust'].Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }
    })
    $ui['BtnTrustDetails'].Add_Click({ $ui['BannerTrust'].Visibility = 'Visible' })
    $ui['BtnCloseTrustModal'].Add_Click({ $ui['BannerTrust'].Visibility = 'Collapsed' })
    $ui['BackdropTrust'].Add_MouseLeftButtonDown({ $ui['BannerTrust'].Visibility = 'Collapsed' })
    $ui['BtnStripInspectScript'].Add_Click($inspectScriptAction)
    $ui['BtnInspectScript'].Add_Click($inspectScriptAction)
    $ui['BtnStripDismissTrust'].Add_Click($dismissTrustAction)
    $ui['BtnDismissTrust'].Add_Click($dismissTrustAction)

    $ui['BtnAdmin'].Add_Click({ & $triggerAdminRelaunch })

    $doExportIntakeNow = {
        & $invokeBusyAction {
            $res = Export-HardslateLiteIntake -SelectedMouseDpi ([int]$state.SelectedDpi) -SelectedPollingTargetHz ([int]$state.SelectedHz) -LogSink $appendConsole
            $exportPath = $res.OutputPath
            $safeLabel = Format-HardslateSafeText -Text $exportPath
            Write-HardslateLiteLog -Level INFO -Message ("Share '{0}' to receive your HARDSLATE topology briefing and compiled profile JSON." -f $exportPath) -Sink $appendConsole
            & $showConfirmBanner ("Intake saved to '{0}' (read-only specs only; usernames, MACs & USB serials redacted). Inspect in Notepad before sharing?" -f $safeLabel) "OPEN IN NOTEPAD" {
                try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $exportPath) } catch {}
            }.GetNewClosure()
        } "Exporting anonymized hardware intake..."
    }

    $ui['BtnExportIntake'].Add_Click({
        if ($state.IsBusy) { return }
        $curBench = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
        if ($null -eq $curBench -or (-not [bool]$curBench.Success)) {
            & $showConfirmBanner `
                "POLL BENCH (3.0s) has not been run yet. Running it first records your real mouse Hz, DPI saturation, USB jitter, and CS2 eDPI inside the exported intake." `
                "OPEN POLL BENCH" {
                    & $setActiveTab 'Tuning'
                    Write-HardslateLiteLog -Level INFO -Message "Opened TUNING > Mouse Poll Bench: pick your actual mouse DPI, click CAPTURE 3.0s, swirl smoothly, then return to OVERVIEW to click 1. EXPORT INTAKE." -Sink $appendConsole
                } `
                "SKIP & EXPORT" {
                    & $doExportIntakeNow
                }
            return
        }
        & $doExportIntakeNow
    })

    $ui['BtnCompileLocalProfile'].Add_Click({
        if ($state.IsBusy) { return }
        & $setLogDrawerOpen $true
        $compileHolder = @{ Result = $null }
        & $invokeBusyAction {
            $res = New-HardslateLocalCompiledProfile `
                -SelectedMouseDpi ([int]$state.SelectedDpi) `
                -SelectedPollingTargetHz ([int]$state.SelectedHz) `
                -LogSink $appendConsole
            $compileHolder.Result = $res
            if ($null -ne $res) {
                $loadedProf = Get-SafeProp $res 'Profile' $null
                if ($null -eq $loadedProf) { $loadedProf = $res }
                $state.ActiveProfile = $loadedProf
                $usbCfg = Get-SafeProp $state.ActiveProfile 'usb'
                if ($null -ne $usbCfg) {
                    $state.SelectedHz  = [int](Get-SafeProp $usbCfg 'mousePollingTargetHz' $state.SelectedHz)
                    $state.SelectedDpi = [int](Get-SafeProp $usbCfg 'mouseDpi' $state.SelectedDpi)
                    & $updateSegmentVisuals
                }
                & $syncManageAutoexecCheckbox
                $null = & $runAuditToUi
            }
        } "Compiling local hardware profile..."

        $cRes = $compileHolder.Result
        if ($null -eq $cRes) { return }
        $cProf = Get-SafeProp $cRes 'Profile' $null
        if ($null -eq $cProf) { $cProf = $cRes }
        $codename = [string](Get-SafeProp $cProf 'codename' 'LOCAL-COMPILED')
        $outPath  = [string](Get-SafeProp $cRes 'ProfilePath' (Get-SafeProp $cRes 'OutputPath' (Get-SafeProp $cProf '_loadedPath' '')))
        $rawChecklist = @(Get-SafeProp $cRes 'PhysicalChecklist' (Get-SafeProp $cProf 'physicalChecklist' @()))
        $checklist = @($rawChecklist | Where-Object { $null -ne $_ -and -not [string]::IsNullOrWhiteSpace([string]$_) })
        if ($checklist.Count -gt 0) {
            Write-HardslateLiteLog -Level INFO -Message ("--- Physical Checklist ({0} item(s)) ---" -f $checklist.Count) -Sink $appendConsole
            $itemIdx = 0
            foreach ($ci in $checklist) {
                $itemIdx++
                $ciText = if ($ci -is [string]) {
                    $ci
                } else {
                    $partA = [string](Get-SafeProp $ci 'Title' (Get-SafeProp $ci 'Category' (Get-SafeProp $ci 'Step' '')))
                    $partB = [string](Get-SafeProp $ci 'Action' (Get-SafeProp $ci 'Detail' (Get-SafeProp $ci 'Description' ([string]$ci))))
                    if (-not [string]::IsNullOrWhiteSpace($partA) -and $partA -ne $partB) { ("{0}: {1}" -f $partA, $partB) } else { $partB }
                }
                Write-HardslateLiteLog -Level WARN -Message ("  {0}. {1}" -f $itemIdx, $ciText) -Sink $appendConsole
            }
            $firstHint = if ($checklist[0] -is [string]) { $checklist[0] } else { [string](Get-SafeProp $checklist[0] 'Action' (Get-SafeProp $checklist[0] 'Detail' ([string]$checklist[0]))) }
            $bannerMsg = "Compiled and loaded local rig profile '{0}' with {1} physical USB/BIOS checklist item(s) logged below. Top item: {2}" -f $codename, $checklist.Count, $firstHint
        } else {
            $bannerMsg = "Compiled and loaded local rig profile '{0}'. Zero physical USB/BIOS warnings detected. Click 3. APPLY BASELINE to preview and apply." -f $codename
        }
        if (-not [string]::IsNullOrWhiteSpace($outPath) -and [System.IO.File]::Exists($outPath)) {
            $capturedJsonPath = $outPath
            & $showConfirmBanner $bannerMsg "OPEN PROFILE JSON" {
                try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $capturedJsonPath) } catch {}
            }.GetNewClosure() "DISMISS" $null
        } else {
            & $showConfirmBanner $bannerMsg "DISMISS" $null
        }
    })

    $ui['BtnLoadProfile'].Add_Click({
        if ($state.IsBusy) { return }
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = "Select Compiled HARDSLATE Hardware Profile JSON"
        $dlg.Filter = "HARDSLATE Profile (*.json)|*.json"
        $rootDir = Get-HardslateLiteRoot
        $profDir = [System.IO.Path]::Combine($rootDir, "profiles")
        if ([System.IO.Directory]::Exists($profDir)) { $dlg.InitialDirectory = $profDir }
        if ($dlg.ShowDialog() -eq $true) {
            & $invokeBusyAction {
                $state.ActiveProfile = Import-HardslateLiteProfile -ProfilePath $dlg.FileName
                $usbCfg = Get-SafeProp $state.ActiveProfile 'usb'
                if ($null -ne $usbCfg) {
                    $state.SelectedHz  = [int](Get-SafeProp $usbCfg 'mousePollingTargetHz' 2000)
                    $state.SelectedDpi = [int](Get-SafeProp $usbCfg 'mouseDpi' 1600)
                    & $updateSegmentVisuals
                }
                Write-HardslateLiteLog -Level OK -Message ("Loaded profile '{0}' ({1})" -f (Get-SafeProp $state.ActiveProfile 'codename' 'CUSTOM'), $dlg.FileName) -Sink $appendConsole
                & $syncManageAutoexecCheckbox
                $null = & $runAuditToUi
            } "Loading compiled hardware profile..."
        }
    })

    $ui['BtnResetProfile'].Add_Click({
        if ($state.IsBusy) { return }
        & $invokeBusyAction {
            $state.ActiveProfile = Clear-HardslateActiveProfile
            $usbCfg = Get-SafeProp $state.ActiveProfile 'usb'
            if ($null -ne $usbCfg) {
                $state.SelectedHz  = [int](Get-SafeProp $usbCfg 'mousePollingTargetHz' 2000)
                $state.SelectedDpi = [int](Get-SafeProp $usbCfg 'mouseDpi' 1600)
                & $updateSegmentVisuals
            }
            Write-HardslateLiteLog -Level OK -Message "Cleared custom profile and returned to live hardware AUTO-SCAN baseline." -Sink $appendConsole
            & $syncManageAutoexecCheckbox
            $null = & $runAuditToUi
        } "Resetting to live hardware AUTO-SCAN..."
    })

    $ui['BtnDryRun'].Add_Click({
        if ($state.IsBusy) { return }
        $optInAutoexec = [bool]$ui['ChkManageCs2Autoexec'].IsChecked
        & $setLogDrawerOpen $true
        & $invokeBusyAction {
            $null = Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $true -ManageAutoexecOverride $optInAutoexec -LogSink $appendConsole
            $null = & $runAuditToUi
        } "Running -WhatIf baseline dry-run..."
    })

    $ui['BtnEnforce'].Add_Click({
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }

        # Block mismatched cross-rig profiles immediately BEFORE opening ModalPreApplyPreview
        try {
            $topoPre = [HardslateLiteNative.SiliconInterop]::QueryTopology()
            $cpuNamePre = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "ProcessorNameString")).Trim()
            $cpuVenPre  = ([string](Get-HardslateRegValue -Path "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -Name "VendorIdentifier")).Trim()
            $hwGuardPre = Test-HardslateProfileHardwareMatch -Profile $state.ActiveProfile -LiveVendor $cpuVenPre -LiveModelName $cpuNamePre -LiveLogicalProcessors ([int]$topoPre.LogicalProcessors)
            if ($hwGuardPre.VendorMismatch -or $hwGuardPre.MaskOutOfBounds) {
                $blockMsg = "Cross-rig hardware safety block: {0}. Click AUTO-SCAN or AUTO-COMPILE to generate a profile for this machine." -f $hwGuardPre.Detail
                Write-HardslateLiteLog -Level ERROR -Message $blockMsg -Sink $appendConsole
                & $showConfirmBanner $blockMsg "DISMISS" $null
                return
            }
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
            return
        }

        if (-not (Test-HardslateLiteAdmin)) {
            & $showConfirmBanner "Administrator privileges are required to apply baseline hardware and OS settings." "ELEVATE NOW" $triggerAdminRelaunch
            return
        }
        $optInAutoexec = [bool]$ui['ChkManageCs2Autoexec'].IsChecked
        $previewHolder = @{ Result = $null }
        & $invokeBusyAction {
            $previewHolder.Result = Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $true -ManageAutoexecOverride $optInAutoexec -SilentWhatIf -PassThru -LogSink $appendConsole
        } "Generating pre-apply diff preview..."
        $prevRes = $previewHolder.Result
        if ($null -eq $prevRes) { return }
        $pendingChanges = @($prevRes.Changes)
        $state.PreApplyChanges = $pendingChanges
        $state.PreApplySkipDomains.Clear()

        if ($optInAutoexec) {
            $ui['BadgePreApplyCs2'].Background  = $win.Resources['WarnBg']
            $ui['BadgePreApplyCs2'].BorderBrush = $win.Resources['WarnBorder']
            $ui['TxtPreApplyCs2State'].Foreground = $win.Resources['AccentAmberBright']
            $ui['TxtPreApplyCs2State'].Text       = "CS2 AUTOEXEC: ENGINE BLOCK ONLY (OPT-IN ON)"
        } else {
            $ui['BadgePreApplyCs2'].Background  = $win.Resources['PassBg']
            $ui['BadgePreApplyCs2'].BorderBrush = $win.Resources['PassBorder']
            $ui['TxtPreApplyCs2State'].Foreground = $win.Resources['PassText']
            $ui['TxtPreApplyCs2State'].Text       = "CS2 AUTOEXEC: UNTOUCHED (OPT-IN OFF)"
        }

        # Populate granular domain opt-out checkboxes
        $ui['PanelPreApplyDomains'].Children.Clear()
        $seenDoms = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        $orderedDoms = New-Object 'System.Collections.Generic.List[string]'
        foreach ($ch in $pendingChanges) {
            $dStr = ([string]$ch.Domain).Trim()
            if (-not [string]::IsNullOrWhiteSpace($dStr) -and $seenDoms.Add($dStr)) {
                $orderedDoms.Add($dStr)
            }
        }
        if ($orderedDoms.Count -gt 0) {
            $ui['BorderPreApplyDomains'].Visibility = 'Visible'
            foreach ($dName in $orderedDoms) {
                $cb = New-Object System.Windows.Controls.CheckBox
                $cb.Style      = $win.Resources['DarkCheck']
                $cb.Content    = $dName
                $cb.Tag        = $dName
                $cb.IsChecked  = $true
                $cb.FontFamily = New-Object System.Windows.Media.FontFamily("Cascadia Mono, Consolas")
                $cb.FontSize   = 10.5
                $cb.Margin     = New-Object System.Windows.Thickness(0, 2, 16, 2)
                $cb.Add_Checked({ & $renderPreApplyFilteredDiff })
                $cb.Add_Unchecked({ & $renderPreApplyFilteredDiff })
                $null = $ui['PanelPreApplyDomains'].Children.Add($cb)
            }
        } else {
            $ui['BorderPreApplyDomains'].Visibility = 'Collapsed'
        }

        & $renderPreApplyFilteredDiff
        $ui['ModalPreApplyPreview'].Visibility = 'Visible'
    })

    $ui['BtnCancelPreApply'].Add_Click({ $ui['ModalPreApplyPreview'].Visibility = 'Collapsed' })
    $ui['BackdropPreApply'].Add_MouseLeftButtonDown({ $ui['ModalPreApplyPreview'].Visibility = 'Collapsed' })
    $ui['BtnConfirmPreApply'].Add_Click({
        $ui['ModalPreApplyPreview'].Visibility = 'Collapsed'
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        $optInAutoexec = [bool]$ui['ChkManageCs2Autoexec'].IsChecked
        [string[]]$skipDoms = @($state.PreApplySkipDomains)
        & $setLogDrawerOpen $true
        & $invokeBusyAction {
            Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $false -ManageAutoexecOverride $optInAutoexec -SkipDomains $skipDoms -LogSink $appendConsole
            $null = & $runAuditToUi
            $null = & $refreshRollbackReceiptUi
            & $refreshCs2PrefsUi
        } "Applying hardware & OS baseline..."
        & $maybePromptNicRestart 'ApplyBaseline'
    })

    $ui['BtnMatchSwitch'].Add_Click($invokeEnterMatch)
    $ui['BtnWorkSwitch'].Add_Click($invokeExitMatch)
    $ui['BtnMatchCardToggle'].Add_Click({
        if ($state.MatchModeActive) {
            & $invokeExitMatch
        } else {
            & $invokeEnterMatch
        }
    })

    $ui['BtnRunBench'].Add_Click({
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) { return }
        $started = [HardslateLiteNative.RawInputBenchInterop]::StartAsyncCapture(3000, [int]$state.SelectedHz, [int]$state.SelectedDpi)
        if (-not $started) {
            $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $rep) {
                $ui['TxtBenchHeadline'].Foreground = $win.Resources['FailText']
                $ui['BenchVerdictRail'].Background = $win.Resources['FailText']
                $ui['TxtBenchHeadline'].Text = (& $cleanBenchHeadline $rep.Headline)
                Write-HardslateLiteLog -Level WARN -Message $rep.Summary -Sink $appendConsole
            }
            return
        }
        $ui['BtnRunBench'].IsEnabled = $false
        $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
        $ui['BenchVerdictRail'].Background = $win.Resources['AccentAmber']
        $ui['TxtBenchHeadline'].Text = ("CAPTURING 3.0s @ {0} Hz ({1} DPI) - Swirl mouse smoothly in circles..." -f $state.SelectedHz, $state.SelectedDpi)
        $benchTimer.Start()
    })

    $ui['BtnSaveCs2Prefs'].Add_Click({
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        $inSens  = $ui['TxtCsSens'].Text.Trim()
        $inSize  = $ui['TxtCsSize'].Text.Trim()
        $inGap   = $ui['TxtCsGap'].Text.Trim()
        $inThick = $ui['TxtCsThick'].Text.Trim()
        $inColor = $ui['TxtCsColor'].Text.Trim()
        $inDot   = [bool]$ui['ChkCsDot'].IsChecked
        $inOut   = [bool]$ui['ChkCsOutline'].IsChecked
        try {
            $plan = Get-HardslateCs2PrefsPendingDiff `
                -Sensitivity $inSens `
                -Size $inSize `
                -Gap $inGap `
                -Thickness $inThick `
                -Color $inColor `
                -Dot $inDot `
                -Outline $inOut
            if ($plan.Changes.Count -eq 0 -and $plan.Existed) {
                Write-HardslateLiteLog -Level 'NO-OP' -Message "hardslate_prefs.cfg already matches entered values; nothing to write." -Sink $appendConsole
                return
            }
            $summaryPairs = @($plan.Changes | ForEach-Object {
                $k = ([string]$_.Target -replace '^.*\[([^\]]+)\]$', '$1')
                ("{0}: {1} -> {2}" -f $k, $_.Before, $_.After)
            })
            $diffPreviewText = ("Write {0} change(s) to hardslate_prefs.cfg ONLY (autoexec.cfg & Steam VCFG untouched; verified snapshot saved first)? [{1}]" -f $plan.Changes.Count, ($summaryPairs -join ', '))
            & $showConfirmBanner $diffPreviewText "CONFIRM & SAVE" {
                if (-not (& $guardCs2NotRunning)) { return }
                & $invokeBusyAction {
                    Update-HardslateCs2CrosshairAndSens `
                        -Sensitivity $inSens `
                        -Size $inSize `
                        -Gap $inGap `
                        -Thickness $inThick `
                        -Color $inColor `
                        -Dot $inDot `
                        -Outline $inOut `
                        -Confirmed $true `
                        -LogSink $appendConsole
                    & $refreshCs2PrefsUi
                    $null = & $refreshRollbackReceiptUi
                    $null = & $runAuditToUi
                }
            }.GetNewClosure()
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnShortcut'].Add_Click({
        try {
            $null = Install-HardslateDesktopShortcut -RunnerScriptPath $state.RunnerPath -LogSink $appendConsole
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $invokeRollbackWithTarget = {
        param(
            [string]$RollbackTarget = 'Golden',
            [string]$SnapshotPath = '',
            [bool]$IncludeSteamFiles = $false,
            [string]$SnapshotLabel = ''
        )
        if ($state.IsBusy) { return }
        $ui['ModalReceipt'].Visibility         = 'Collapsed'
        $ui['ModalPreApplyPreview'].Visibility = 'Collapsed'
        if (-not (& $guardCs2NotRunning)) { return }
        if (-not (Test-HardslateLiteAdmin)) {
            & $showConfirmBanner "Administrator privileges are required to restore pre-enforcement system settings." "ELEVATE NOW" $triggerAdminRelaunch
            return
        }
        $rbkLabel = if (-not [string]::IsNullOrWhiteSpace($SnapshotLabel)) {
            ("snapshot '{0}'" -f $SnapshotLabel)
        } elseif ($RollbackTarget -eq 'Latest') {
            "latest pre-mutation snapshot"
        } else {
            "immutable pre-HARDSLATE golden original snapshot"
        }
        $steamNote = if ($IncludeSteamFiles) {
            "INCLUDING Steam CS2 .vcfg & cs2_video.txt verbatim restore"
        } else {
            "leaving Steam CS2 .vcfg & cs2_video.txt untouched"
        }
        & $showConfirmBanner ("Restore {0} (Windows registry, mouse, PCIe/NIC, CoreAudio formats/roles, power plans, Defender exclusions, and HARDSLATE CS2 files - {1})?" -f $rbkLabel, $steamNote) "CONFIRM ROLLBACK" {
            if (-not (& $guardCs2NotRunning)) { return }
            $ui['ModalReceipt'].Visibility = 'Collapsed'
            & $setLogDrawerOpen $true
            & $invokeBusyAction {
                $rbkParams = @{
                    Target  = $RollbackTarget
                    LogSink = $appendConsole
                }
                if ($RollbackTarget -eq 'Explicit' -and -not [string]::IsNullOrWhiteSpace($SnapshotPath)) {
                    $rbkParams['SnapshotPath'] = $SnapshotPath
                }
                if ($IncludeSteamFiles) {
                    $rbkParams['IncludeSteamVcfgAndVideo'] = $true
                }
                Restore-HardslatePreApplyBackup @rbkParams
                $null = & $runAuditToUi
                $null = & $refreshRollbackReceiptUi
                & $refreshCs2PrefsUi
            } "Restoring rollback snapshot..."
            & $maybePromptNicRestart 'Rollback'
        }.GetNewClosure()
    }

    $ui['BtnChangeReceipt'].Add_Click({
        $null = & $refreshRollbackReceiptUi
        $ui['ModalReceipt'].Visibility = 'Visible'
    })
    $ui['BtnCloseReceiptModal'].Add_Click({ $ui['ModalReceipt'].Visibility = 'Collapsed' })
    $ui['BackdropReceipt'].Add_MouseLeftButtonDown({ $ui['ModalReceipt'].Visibility = 'Collapsed' })
    $ui['BtnOpenReceiptNotepad'].Add_Click({
        $stR = Get-HardslateRollbackStatus
        if ($stR.HasReceipt -and [System.IO.File]::Exists($stR.ReceiptPath)) {
            try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $stR.ReceiptPath) } catch {}
        }
    })
    $ui['BtnPreviewRollbackDiff'].Add_Click({
        if ($state.IsBusy) { return }
        $selCb = $ui['CmbRollbackSnapshot'].SelectedItem
        $snapEntry = if ($null -ne $selCb) { $selCb.Tag } else { $null }
        if ($null -eq $snapEntry) { return }
        $tgt    = [string](Get-SafeProp $snapEntry 'Target' 'Explicit')
        $spath  = [string](Get-SafeProp $snapEntry 'Path' '')
        $slabel = [string](Get-SafeProp $snapEntry 'Label' $tgt)
        $incSteam = [bool]$ui['ChkRollbackSteamFiles'].IsChecked

        $diffHolder = @{ Result = $null }
        & $invokeBusyAction {
            $dArgs = @{ Target = $tgt }
            if (-not [string]::IsNullOrWhiteSpace($spath)) { $dArgs['SnapshotPath'] = $spath }
            if ($incSteam) { $dArgs['IncludeSteamVcfgAndVideo'] = $true }
            $diffHolder.Result = Get-HardslateRollbackPendingDiff @dArgs
        } "Computing pre-rollback diff..."

        $dRes = $diffHolder.Result
        if ($null -eq $dRes) { return }
        $dItems = @(Get-SafeProp $dRes 'Items' @())
        $sbDiff = New-Object System.Text.StringBuilder
        $null = $sbDiff.AppendLine("================ PRE-ROLLBACK PENDING DIFF ================")
        $null = $sbDiff.AppendLine(("Snapshot  : {0}" -f $slabel))
        $null = $sbDiff.AppendLine(("Captured  : {0}" -f [string](Get-SafeProp $dRes 'CapturedUtc' '')))
        $null = $sbDiff.AppendLine(("CS2 VCFG  : {0}" -f $(if ($incSteam) { "INCLUDED (overwrite .vcfg & cs2_video.txt)" } else { "EXCLUDED (safe default - leaves .vcfg & cs2_video.txt untouched)" })))
        $null = $sbDiff.AppendLine(("Changes   : {0}" -f $dItems.Count))
        $null = $sbDiff.AppendLine("===========================================================")
        $null = $sbDiff.AppendLine("")
        if ($dItems.Count -eq 0) {
            $null = $sbDiff.AppendLine("Zero pending rollback changes detected.")
            $null = $sbDiff.AppendLine("Live host settings already match the selected snapshot.")
        } else {
            $nIdx = 0
            foreach ($it in $dItems) {
                $nIdx++
                $dom = [string](Get-SafeProp $it 'Domain' 'SYSTEM')
                $tName = [string](Get-SafeProp $it 'Target' '')
                $curV = [string](Get-SafeProp $it 'Current' (Get-SafeProp $it 'Before' ''))
                $resV = [string](Get-SafeProp $it 'Restored' (Get-SafeProp $it 'After' ''))
                $null = $sbDiff.AppendLine(("{0:D2}. [{1}] {2}" -f $nIdx, $dom, (Format-HardslateSafeText -Text $tName)))
                $null = $sbDiff.AppendLine(("    Current  : {0}" -f (Format-HardslateSafeText -Text $curV)))
                $null = $sbDiff.AppendLine(("    Restored : {0}" -f (Format-HardslateSafeText -Text $resV)))
                $null = $sbDiff.AppendLine("")
            }
        }
        $ui['TxtReceiptBody'].Text = $sbDiff.ToString().TrimEnd()
    })
    $ui['BtnRollbackSelected'].Add_Click({
        $selCb = $ui['CmbRollbackSnapshot'].SelectedItem
        $snapEntry = if ($null -ne $selCb) { $selCb.Tag } else { $null }
        if ($null -eq $snapEntry) { return }
        $tgt    = [string](Get-SafeProp $snapEntry 'Target' 'Explicit')
        $spath  = [string](Get-SafeProp $snapEntry 'Path' '')
        $slabel = [string](Get-SafeProp $snapEntry 'Label' '')
        & $invokeRollbackWithTarget $tgt $spath ([bool]$ui['ChkRollbackSteamFiles'].IsChecked) $slabel
    })
    $ui['BtnRollbackLatest'].Add_Click({ & $invokeRollbackWithTarget 'Latest' '' ([bool]$ui['ChkRollbackSteamFiles'].IsChecked) '' })
    $ui['BtnRollbackGolden'].Add_Click({ & $invokeRollbackWithTarget 'Golden' '' ([bool]$ui['ChkRollbackSteamFiles'].IsChecked) '' })
    $ui['BtnRollback'].Add_Click({ & $invokeRollbackWithTarget 'Golden' '' $false '' })

    $win.Add_Closed({
        try { $benchTimer.Stop() } catch {}
        & $releaseInstanceMutex
    })

    $null = $win.ShowDialog()
    } finally {
        & $releaseInstanceMutex
    }
}

function Invoke-HardslateLiteMain {
    [CmdletBinding()]
    param(
        [string]$ProfilePath = "",
        [switch]$ExportIntake,
        [string]$RigTag = "",
        [string]$IntakeOutputPath = "",
        [switch]$AuditOnly,
        [switch]$ApplyBaseline,
        [switch]$EnterMatch,
        [switch]$ExitMatch,
        [switch]$ToggleMatchMode,
        [switch]$InstallShortcuts,
        [switch]$Rollback,
        [ValidateSet('Golden','Latest')]
        [string]$RollbackTarget = "Golden",
        [switch]$IncludeSteamCs2Files,
        [switch]$CompileLocalProfile,
        [switch]$ManageAutoexec,
        [string]$InvokingUser = "",
        [switch]$ValidateUi,
        [switch]$WhatIfSwitch,
        [string]$SelfScriptText = ""
    )

    $null = Initialize-HardslateLiteLog -Component "HardslateLite"
    $cachedRunner = Ensure-HardslateCachedRunner -SelfScriptText $SelfScriptText

    # Auto-relaunch from 32-bit WOW64 PowerShell into native 64-bit PowerShell via Sysnative
    if ((-not [Environment]::Is64BitProcess) -and [Environment]::Is64BitOperatingSystem) {
        $sysnativePs = "$env:SystemRoot\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
        if ([System.IO.File]::Exists($sysnativePs) -and [System.IO.File]::Exists($cachedRunner)) {
            $isCliMode = ([bool]$ExportIntake -or [bool]$AuditOnly -or [bool]$ApplyBaseline -or
                          [bool]$EnterMatch -or [bool]$ExitMatch -or [bool]$ToggleMatchMode -or
                          [bool]$InstallShortcuts -or [bool]$Rollback -or [bool]$CompileLocalProfile -or [bool]$ValidateUi)
            $fwdArgs = New-Object 'System.Collections.Generic.List[string]'
            if (-not $isCliMode -or $ValidateUi) { $fwdArgs.Add('-STA') }
            $fwdArgs.Add('-NoProfile')
            $fwdArgs.Add('-ExecutionPolicy')
            $fwdArgs.Add('Bypass')
            if (-not $isCliMode) {
                $fwdArgs.Add('-WindowStyle')
                $fwdArgs.Add('Hidden')
            }
            $fwdArgs.Add('-File')
            $fwdArgs.Add($cachedRunner)
            if (-not [string]::IsNullOrWhiteSpace($ProfilePath)) { $fwdArgs.Add('-ProfilePath'); $fwdArgs.Add($ProfilePath) }
            if ($ExportIntake) { $fwdArgs.Add('-ExportIntake') }
            if (-not [string]::IsNullOrWhiteSpace($RigTag)) { $fwdArgs.Add('-RigTag'); $fwdArgs.Add($RigTag) }
            if (-not [string]::IsNullOrWhiteSpace($IntakeOutputPath)) { $fwdArgs.Add('-IntakeOutputPath'); $fwdArgs.Add($IntakeOutputPath) }
            if ($AuditOnly) { $fwdArgs.Add('-AuditOnly') }
            if ($ApplyBaseline) { $fwdArgs.Add('-ApplyBaseline') }
            if ($EnterMatch) { $fwdArgs.Add('-EnterMatch') }
            if ($ExitMatch) { $fwdArgs.Add('-ExitMatch') }
            if ($ToggleMatchMode) { $fwdArgs.Add('-ToggleMatchMode') }
            if ($InstallShortcuts) { $fwdArgs.Add('-InstallShortcuts') }
            if ($Rollback) {
                $fwdArgs.Add('-Rollback')
                $fwdArgs.Add('-RollbackTarget')
                $fwdArgs.Add($RollbackTarget)
            }
            if ($IncludeSteamCs2Files) { $fwdArgs.Add('-IncludeSteamCs2Files') }
            if ($CompileLocalProfile) { $fwdArgs.Add('-CompileLocalProfile') }
            if ($ManageAutoexec) { $fwdArgs.Add('-ManageAutoexec') }
            if (-not [string]::IsNullOrWhiteSpace($InvokingUser)) { $fwdArgs.Add('-InvokingUser'); $fwdArgs.Add($InvokingUser) }
            if ($ValidateUi) { $fwdArgs.Add('-ValidateUi') }
            if ($WhatIfSwitch) { $fwdArgs.Add('-WhatIfSwitch') }

            if ($isCliMode) {
                & $sysnativePs @($fwdArgs.ToArray())
                if ($LASTEXITCODE -ne 0) {
                    throw ("64-bit PowerShell relaunch exited with code {0}" -f $LASTEXITCODE)
                }
            } else {
                $quotedLine = (@($fwdArgs.ToArray()) | ForEach-Object {
                    if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
                }) -join ' '
                Start-Process -FilePath $sysnativePs -WindowStyle Hidden -ArgumentList $quotedLine
            }
            return
        }
    }

    if ($ExportIntake) {
        $null = Export-HardslateLiteIntake -RigTag $RigTag -OutputPath $IntakeOutputPath
        return
    }

    if ($CompileLocalProfile) {
        $compiledOut = New-HardslateLocalCompiledProfile
        $cProf = Get-SafeProp $compiledOut 'Profile' $null
        if ($null -eq $cProf) { $cProf = $compiledOut }
        $cPath = [string](Get-SafeProp $compiledOut 'ProfilePath' (Get-SafeProp $compiledOut 'OutputPath' (Get-SafeProp $cProf '_loadedPath' '')))
        $rawChecklist = @(Get-SafeProp $compiledOut 'PhysicalChecklist' (Get-SafeProp $cProf 'physicalChecklist' @()))
        $cChecklist = @($rawChecklist | Where-Object { $null -ne $_ -and -not [string]::IsNullOrWhiteSpace([string]$_) })
        Write-Host ("[COMPILED] Profile='{0}' Path='{1}' ChecklistItems={2}" -f (Get-SafeProp $cProf 'codename' 'LOCAL'), $cPath, $cChecklist.Count) -ForegroundColor Green
        if ($cChecklist.Count -eq 0) {
            Write-Host "  - Hardware topology clean: zero mandatory physical USB port moves or BIOS corrections detected." -ForegroundColor Gray
        } else {
            foreach ($ci in $cChecklist) {
                $ciText = if ($ci -is [string]) { $ci } else { [string](Get-SafeProp $ci 'Action' (Get-SafeProp $ci 'Detail' ([string]$ci))) }
                Write-Host ("  - {0}" -f $ciText) -ForegroundColor Yellow
            }
        }
        return
    }

    if ($Rollback) {
        if ($WhatIfSwitch) {
            $diffRes = Get-HardslateRollbackPendingDiff -Target $RollbackTarget -IncludeSteamVcfgAndVideo:$IncludeSteamCs2Files
            $dItems = @(Get-SafeProp $diffRes 'Items' @())
            Write-Host ""
            Write-Host ("================ HARDSLATE ROLLBACK DRY-RUN ({0} | {1} change(s)) ================" -f $RollbackTarget, $dItems.Count) -ForegroundColor DarkYellow
            Write-Host ("Snapshot : {0} (Captured: {1})" -f [string](Get-SafeProp $diffRes 'SnapshotPath' ''), [string](Get-SafeProp $diffRes 'CapturedUtc' '')) -ForegroundColor Gray
            Write-Host ("CS2 VCFG : {0}" -f $(if ($IncludeSteamCs2Files) { "INCLUDED" } else { "EXCLUDED (safe default)" })) -ForegroundColor Gray
            if ($dItems.Count -eq 0) {
                Write-Host "[DRYRUN] Zero pending rollback changes - live host already matches snapshot." -ForegroundColor Green
            } else {
                foreach ($it in $dItems) {
                    Write-Host ("[DRYRUN] [{0}] {1}: {2} -> {3}" -f [string](Get-SafeProp $it 'Domain' 'SYSTEM'), [string](Get-SafeProp $it 'Target' ''), [string](Get-SafeProp $it 'Current' ''), [string](Get-SafeProp $it 'Restored' '')) -ForegroundColor Yellow
                }
            }
            return
        }
        Restore-HardslatePreApplyBackup -Target $RollbackTarget -IncludeSteamVcfgAndVideo:$IncludeSteamCs2Files
        return
    }

    $prof = Get-ActiveOrAutoHardslateProfile -ExplicitProfilePath $ProfilePath

    if ($AuditOnly) {
        $snap = Invoke-HardslateLiteAudit -Profile $prof
        Write-Host ""
        Write-Host ("================ HARDSLATE 8-BRANCH AUDIT ({0} ms | {1}) ================" -f $snap.ElapsedMs, $snap.Codename) -ForegroundColor DarkYellow
        foreach ($c in $snap.Checks) {
            $col = switch ($c.Status) { 'PASS' { 'Green' } 'WARN' { 'Yellow' } 'FAIL' { 'Red' } default { 'Gray' } }
            Write-Host ("[{0,-4}] [{1,-9}] {2,-36} | {3}" -f $c.Status, $c.Domain, $c.Check, $c.Detail) -ForegroundColor $col
        }
        Write-Host ("SUMMARY: PASS={0} | WARN={1} | FAIL={2} | INFO={3}" -f $snap.PassCount, $snap.WarnCount, $snap.FailCount, $snap.InfoCount) -ForegroundColor DarkYellow
        return
    }

    if ($ApplyBaseline) {
        $enfParams = @{
            Profile = $prof
            WhatIf  = [bool]$WhatIfSwitch
        }
        if ($ManageAutoexec) {
            $enfParams['ManageAutoexecOverride'] = $true
        }
        Invoke-HardslateLiteEnforce @enfParams
        return
    }

    if ($EnterMatch) {
        Enter-HardslateMatchMode -Profile $prof -WhatIf ([bool]$WhatIfSwitch)
        return
    }

    if ($ExitMatch) {
        $null = Exit-HardslateMatchMode -WhatIf ([bool]$WhatIfSwitch)
        return
    }

    if ($ToggleMatchMode) {
        $null = Invoke-HardslateToggleMatchMode -Profile $prof
        return
    }

    if ($InstallShortcuts) {
        $null = Install-HardslateDesktopShortcut -RunnerScriptPath $cachedRunner
        return
    }

    if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne [System.Threading.ApartmentState]::STA) {
        $psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        if ($ValidateUi) {
            $valArgs = @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $cachedRunner, '-ValidateUi')
            if (-not [string]::IsNullOrWhiteSpace($ProfilePath)) {
                $valArgs += @('-ProfilePath', $ProfilePath)
            }
            $out = & $psExe @valArgs 2>&1
            $out | ForEach-Object { Write-Host $_ }
            if ($LASTEXITCODE -ne 0) { throw ("STA -ValidateUi exited with code {0}" -f $LASTEXITCODE) }
            return
        }
        $extra = ""
        if (-not [string]::IsNullOrWhiteSpace($ProfilePath)) { $extra += (" -ProfilePath `"{0}`"" -f $ProfilePath) }
        if (-not [string]::IsNullOrWhiteSpace($InvokingUser)) { $extra += (" -InvokingUser `"{0}`"" -f $InvokingUser) }
        Start-Process -FilePath $psExe -WindowStyle Hidden -ArgumentList ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"{1}" -f $cachedRunner, $extra)
        return
    }

    Start-HardslateLiteWpfDeck -InitialProfilePath $ProfilePath -CachedRunnerPath $cachedRunner -ValidateUiOnly ([bool]$ValidateUi) -InvokingUser $InvokingUser
}
