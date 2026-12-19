# ============================================================================
# HARDSLATE // MODULE 05: MATCH DECK WPF UI & ENTRY DISPATCHER
# Machined Hairline Chassis (Aligned to hardslate.com):
# Obsidian #0A0B0E | Card #101319 | Raised #131720 | Well #0C0E13 | Term #06070A
# Hairline #262D3B | Strong #354054 | Amber #E2A434/#F3BA52 | Sage #84C5A8 | Crimson #E56464
# ============================================================================

function Ensure-HardslateCachedRunner {
    param([string]$SelfScriptText = "")
    Initialize-HardslateLiteStorage
    $cachedPath = [System.IO.Path]::Combine($script:HardslateLiteAppDir, "run.ps1")
    if (-not [string]::IsNullOrWhiteSpace($script:HardslateEntryScriptPath) -and [System.IO.File]::Exists($script:HardslateEntryScriptPath)) {
        try {
            if ($script:HardslateEntryScriptPath -ne $cachedPath) {
                [System.IO.File]::Copy($script:HardslateEntryScriptPath, $cachedPath, $true)
            }
            return $script:HardslateEntryScriptPath
        } catch {
            return $script:HardslateEntryScriptPath
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($SelfScriptText)) {
        Write-HardslateUtf8File -Path $cachedPath -Content $SelfScriptText
    }
    return $cachedPath
}

function Get-HardslateUiStatePath {
    Initialize-HardslateLiteStorage
    return [System.IO.Path]::Combine($script:HardslateLiteAppDir, "state", "ui-state.json")
}

function Get-HardslateUiState {
    $p = Get-HardslateUiStatePath
    if (-not [System.IO.File]::Exists($p)) {
        return [PSCustomObject]@{ trustNoticeDismissed = $false; dismissedUtc = "" }
    }
    try {
        $obj = (Read-HardslateUtf8File -Path $p) | ConvertFrom-Json
        return [PSCustomObject]@{
            trustNoticeDismissed = [bool](Get-SafeProp $obj 'trustNoticeDismissed' $false)
            dismissedUtc         = [string](Get-SafeProp $obj 'dismissedUtc' '')
        }
    } catch {
        return [PSCustomObject]@{ trustNoticeDismissed = $false; dismissedUtc = "" }
    }
}

function Save-HardslateUiState {
    param([bool]$TrustNoticeDismissed)
    $payload = [ordered]@{
        trustNoticeDismissed = $TrustNoticeDismissed
        dismissedUtc         = if ($TrustNoticeDismissed) { (Get-Date).ToUniversalTime().ToString("o") } else { "" }
    }
    Write-HardslateUtf8File -Path (Get-HardslateUiStatePath) -Content ($payload | ConvertTo-Json -Depth 3)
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
        return "Click 3. APPLY BASELINE to provision the two-tier CS2 autoexec.cfg + hardslate_prefs.cfg chain and verify launch options."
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
        Width="1360" Height="880" MinWidth="1080" MinHeight="690"
        WindowStartupLocation="CenterScreen"
        Background="#0A0B0E"
        Foreground="#EDEFF4"
        FontFamily="Segoe UI Variable Text, Segoe UI"
        TextOptions.TextFormattingMode="Display"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True">

    <Window.Resources>
        <!-- Exact hardslate.com :root Surface, Hairline, Ink & Semantic Tokens -->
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

        <!-- Subtle 64px Hairline Architectural Grid & Focal Top Washes (Matching hardslate.com) -->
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
                        <Pen Brush="#22262D3B" Thickness="1"/>
                    </GeometryDrawing.Pen>
                </GeometryDrawing>
            </DrawingBrush.Drawing>
        </DrawingBrush>

        <LinearGradientBrush x:Key="CanvasTopGlowBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#09E2A434" Offset="0"/>
            <GradientStop Color="#000A0B0E" Offset="0.48"/>
        </LinearGradientBrush>

        <LinearGradientBrush x:Key="AmberPanelWashBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#14E2A434" Offset="0"/>
            <GradientStop Color="#00131720" Offset="0.65"/>
        </LinearGradientBrush>

        <LinearGradientBrush x:Key="SagePanelWashBrush" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#1084C5A8" Offset="0"/>
            <GradientStop Color="#00101319" Offset="0.65"/>
        </LinearGradientBrush>

        <!-- Secondary Button (.btn) -->
        <Style TargetType="Button" x:Key="TacticalBtn">
            <Setter Property="Background" Value="#101319"/>
            <Setter Property="Foreground" Value="#EDEFF4"/>
            <Setter Property="BorderBrush" Value="#354054"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI Semibold, Segoe UI"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="11.5"/>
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
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.84"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Solid Amber Primary CTA (site btn-amber / cmd-copy-btn) -->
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

        <!-- Amber Outline Action (Elevated Enforcement / Secondary Amber) -->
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

        <!-- Ghost Utility Button (site btn-ghost) -->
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
                                <Setter TargetName="Bd" Property="Background" Value="#101319"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#354054"/>
                                <Setter Property="Foreground" Value="#EDEFF4"/>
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

        <!-- Segmented Control Button (.seg-btn) -->
        <Style TargetType="Button" x:Key="SegmentBtn">
            <Setter Property="Background" Value="#0C0E13"/>
            <Setter Property="Foreground" Value="#9AA4B5"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Height" Value="28"/>
            <Setter Property="Padding" Value="11,0"/>
            <Setter Property="Margin" Value="0,0,4,0"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="11"/>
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

        <!-- Mode Switch Tab Button (Header Work Desk / Match Mode) -->
        <Style TargetType="Button" x:Key="ModeTabBtn">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#7D8899"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0,0,0,2"/>
            <Setter Property="Height" Value="28"/>
            <Setter Property="Padding" Value="13,0"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI Semibold, Segoe UI"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="11"/>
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
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Custom Dark CheckBox -->
        <Style TargetType="CheckBox" x:Key="DarkCheck">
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
            <Setter Property="Height" Value="28"/>
            <Setter Property="Padding" Value="8,3"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Style.Triggers>
                <Trigger Property="IsKeyboardFocused" Value="True">
                    <Setter Property="BorderBrush" Value="#E2A434"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <!-- Matrix Column Header (Custom Dark Template - Zero Aero White Hairlines) -->
        <Style TargetType="GridViewColumnHeader">
            <Setter Property="Background" Value="#0C0E13"/>
            <Setter Property="Foreground" Value="#7D8899"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="10"/>
            <Setter Property="Padding" Value="12,8"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="0,0,1,1"/>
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

    <!-- Canvas Backdrop: Obsidian + Subtle 64px Hairline Grid + Faint Amber Top Glow -->
    <Grid Background="#0A0B0E">
        <Rectangle Fill="{StaticResource CanvasGridBrush}" IsHitTestVisible="False"/>
        <Rectangle Fill="{StaticResource CanvasTopGlowBrush}" IsHitTestVisible="False"/>

        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="2"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
            </Grid.RowDefinitions>

            <!-- 2px Anodized Top Armed Rail (Steel in Work Desk -> Amber in Match Mode) -->
            <Border x:Name="ArmedTopRail" Grid.Row="0" Background="#262D3B"/>

            <!-- Full-Bleed Sticky Tactical Header (Aligned to hardslate.com .site-header) -->
            <Border Grid.Row="1" Background="#EB0A0B0E" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="20,12">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <!-- M12-A Brand Lockup -->
                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Width="32" Height="32" Background="#101319" BorderBrush="#354054" BorderThickness="1" CornerRadius="2" Margin="0,0,12,0" VerticalAlignment="Center">
                            <Viewbox Width="22" Height="24" Stretch="Uniform">
                                <Canvas Width="160" Height="180">
                                    <Path Data="M22,46 L64,25 L64,145 L22,166 Z" Fill="#EDEFF4"/>
                                    <Path Data="M96,35 L138,14 L138,134 L96,155 Z" Fill="#EDEFF4"/>
                                    <Path Data="M22,106 L138,48 L138,78 L22,136 Z" Fill="#E2A434"/>
                                </Canvas>
                            </Viewbox>
                        </Border>
                        <StackPanel VerticalAlignment="Center">
                            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                <TextBlock x:Name="TxtBrandTitle" Text="HARDSLATE" FontFamily="Bahnschrift, Segoe UI Semibold, Segoe UI" FontSize="20" FontWeight="Bold" Foreground="#EDEFF4"/>
                                <Border x:Name="BadgeProfile" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="9,3" Margin="14,0,0,0" VerticalAlignment="Center">
                                    <TextBlock x:Name="TxtProfileTag" Text="AUTO-SCAN" FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="SemiBold" Foreground="#9AA4B5"/>
                                </Border>
                            </StackPanel>
                            <TextBlock x:Name="TxtSubHeader"
                                       Text="CS2 &amp; FACEIT Hardware Audit, USB Topology &amp; Match Mode  |  Ring-3 Read-Only on Launch"
                                       FontSize="11.5" Foreground="#9AA4B5" Margin="0,3,0,0"/>
                        </StackPanel>
                    </StackPanel>

                    <!-- Header Controls, Mode Switch & Live Telemetry Counters -->
                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnPrivacyToggle" Style="{StaticResource GhostBtn}" Height="32" Padding="12,0" Margin="0,0,8,0" Content="SAFETY &amp; PRIVACY"/>
                        <Button x:Name="BtnAdmin" Style="{StaticResource TacticalBtn}" Height="32" Padding="13,0" Margin="0,0,12,0" Content="ELEVATE ADMIN"/>

                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="3" Margin="0,0,14,0" VerticalAlignment="Center">
                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnWorkSwitch" Style="{StaticResource ModeTabBtn}" Margin="0,0,2,0" Content="WORK DESK"/>
                                <Button x:Name="BtnMatchSwitch" Style="{StaticResource ModeTabBtn}" Margin="0" Content="MATCH MODE"/>
                            </StackPanel>
                        </Border>

                        <Border Background="{StaticResource PassBg}" BorderBrush="{StaticResource PassBorder}" BorderThickness="1" CornerRadius="2" Padding="10,5" Margin="0,0,6,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtPass" Text="PASS --" FontFamily="Cascadia Mono, Consolas" FontSize="11" FontWeight="Bold" Foreground="{StaticResource PassText}"/>
                        </Border>
                        <Border Background="{StaticResource WarnBg}" BorderBrush="{StaticResource WarnBorder}" BorderThickness="1" CornerRadius="2" Padding="10,5" Margin="0,0,6,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtWarn" Text="WARN --" FontFamily="Cascadia Mono, Consolas" FontSize="11" FontWeight="Bold" Foreground="{StaticResource WarnText}"/>
                        </Border>
                        <Border Background="{StaticResource FailBg}" BorderBrush="{StaticResource FailBorder}" BorderThickness="1" CornerRadius="2" Padding="10,5" Margin="0,0,14,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtFail" Text="FAIL --" FontFamily="Cascadia Mono, Consolas" FontSize="11" FontWeight="Bold" Foreground="{StaticResource FailText}"/>
                        </Border>

                        <StackPanel VerticalAlignment="Center" MinWidth="74">
                            <TextBlock x:Name="TxtLatency" Text="SCAN -- ms" FontFamily="Cascadia Mono, Consolas" FontSize="10" Foreground="#7D8899"/>
                            <TextBlock x:Name="TxtClock" Text="--:--:--" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#9AA4B5" Margin="0,2,0,0"/>
                        </StackPanel>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- Main Machined Deck Workspace -->
            <Grid Grid.Row="2" Margin="20,16,20,20">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>

                <!-- ROW 0: Unified 4-Bay Machined Hairline Hardware Bar (1px internal hairlines) -->
                <Border Grid.Row="0" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Margin="0,0,0,12">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="1"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="1"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="1"/>
                            <ColumnDefinition Width="*"/>
                        </Grid.ColumnDefinitions>

                        <StackPanel Grid.Column="0" Margin="16,12">
                            <TextBlock Text="01 / SILICON" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#7D8899"/>
                            <TextBlock x:Name="TxtBayCpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,6,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                        </StackPanel>
                        <Border Grid.Column="1" Background="#262D3B"/>

                        <StackPanel Grid.Column="2" Margin="16,12">
                            <TextBlock Text="02 / GRAPHICS" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#7D8899"/>
                            <TextBlock x:Name="TxtBayGpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,6,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                        </StackPanel>
                        <Border Grid.Column="3" Background="#262D3B"/>

                        <StackPanel Grid.Column="4" Margin="16,12">
                            <TextBlock Text="03 / DISPLAY" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#7D8899"/>
                            <TextBlock x:Name="TxtBayDisp" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,6,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                        </StackPanel>
                        <Border Grid.Column="5" Background="#262D3B"/>

                        <StackPanel Grid.Column="6" Margin="16,12">
                            <TextBlock Text="04 / AUDIO" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#7D8899"/>
                            <TextBlock x:Name="TxtBayAudio" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,6,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                        </StackPanel>
                    </Grid>
                </Border>

                <!-- ROW 1: Single-Row Divided Command Bar -->
                <Border Grid.Row="1" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,0,12">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>

                        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                            <Button x:Name="BtnExportIntake" Style="{StaticResource PrimaryAmberBtn}" Padding="15,0" Content="1. EXPORT INTAKE"/>
                            <Button x:Name="BtnLoadProfile" Style="{StaticResource TacticalBtn}" Content="2. LOAD PROFILE"/>
                            <Button x:Name="BtnResetProfile" Style="{StaticResource GhostBtn}" Visibility="Collapsed" Content="AUTO-SCAN" ToolTip="Clear loaded custom profile and return to live hardware auto-scan"/>
                            <Button x:Name="BtnDryRun" Style="{StaticResource GhostBtn}" Content="PREVIEW (-WHATIF)"/>
                            <Button x:Name="BtnEnforce" Style="{StaticResource AmberOutlineBtn}" Padding="15,0" Margin="0,0,12,0" Content="3. APPLY BASELINE"/>

                            <Border Width="1" Height="22" Background="#262D3B" Margin="0,0,12,0" VerticalAlignment="Center"/>

                            <Button x:Name="BtnToggleBench" Style="{StaticResource TacticalBtn}" Padding="13,0" Content="POLL BENCH"/>
                            <Button x:Name="BtnToggleCs2" Style="{StaticResource TacticalBtn}" Padding="13,0" Margin="0" Content="CS2 PREFS"/>
                        </StackPanel>

                        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                            <CheckBox x:Name="ChkFenceVoip" Style="{StaticResource DarkCheck}" Content="Fence Discord" IsChecked="True" Margin="0,0,14,0"/>
                            <CheckBox x:Name="ChkCloseBrowsers" Style="{StaticResource DarkCheck}" Content="Trim Browsers" IsChecked="False" Margin="0,0,14,0"/>

                            <Border Width="1" Height="22" Background="#262D3B" Margin="0,0,12,0" VerticalAlignment="Center"/>

                            <Button x:Name="BtnShortcut" Style="{StaticResource GhostBtn}" Padding="12,0" Content="SHORTCUT"/>
                            <Button x:Name="BtnRollback" Style="{StaticResource GhostBtn}" Padding="12,0" Margin="0" Content="ROLLBACK"/>
                        </StackPanel>
                    </Grid>
                </Border>

                <!-- ROW 2: First-Run Sage Trust Vault (Aligned to hardslate.com .trust-vault) -->
                <Border x:Name="BannerTrust" Grid.Row="2" Visibility="Collapsed" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Margin="0,0,0,12">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="2"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>
                        <Border Grid.Row="0" Background="#84C5A8"/>
                        <Grid Grid.Row="1" Background="{StaticResource SagePanelWashBrush}">
                            <Grid Margin="18,14,18,16">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>

                                <StackPanel Grid.Column="0" Margin="0,0,20,0">
                                    <TextBlock Text="SAFETY &amp; PRIVACY  /  READ-ONLY ON LAUNCH"
                                               FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="Bold" Foreground="#84C5A8" Margin="0,0,0,4"/>
                                    <TextBlock Text="Safe Around Steam Inventories &amp; FACEIT AC"
                                               FontSize="13.5" FontWeight="SemiBold" Foreground="#EDEFF4" Margin="0,0,0,7"/>
                                    <TextBlock TextWrapping="Wrap" FontSize="11.5" Foreground="#AEB7C6" LineHeight="18" Margin="0,0,0,4"
                                               Text="- Zero network uploads or Steam access: 1. EXPORT INTAKE saves locally to your Desktop and strips Windows usernames, PC names, Steam IDs, MACs, and USB serials. Inspect the JSON in Notepad before sharing."/>
                                    <TextBlock TextWrapping="Wrap" FontSize="11.5" Foreground="#AEB7C6" LineHeight="18" Margin="0,0,0,4"
                                               Text="- VAC &amp; FACEIT AC safe (Ring-3 only): Uses standard Windows APIs with zero kernel .sys drivers, zero memory access or hooks on cs2.exe or FACEIT AC, and keeps Secure Boot, TPM 2.0, and HVCI intact."/>
                                    <TextBlock TextWrapping="Wrap" FontSize="11.5" Foreground="#9AA4B5" LineHeight="18"
                                               Text="- Plain-text &amp; reversible: Preview changes with PREVIEW (-WHATIF), undo changes with ROLLBACK, and close HARDSLATE completely before launching CS2."/>
                                </StackPanel>

                                <StackPanel Grid.Column="1" VerticalAlignment="Center">
                                    <Button x:Name="BtnDismissTrust" Style="{StaticResource PrimaryAmberBtn}" Height="32" Padding="14,0" Margin="0,0,0,8" Content="GOT IT - DON'T SHOW AGAIN"/>
                                    <Button x:Name="BtnInspectScript" Style="{StaticResource GhostBtn}" Height="30" Padding="14,0" Margin="0" Content="INSPECT SCRIPT IN NOTEPAD"/>
                                </StackPanel>
                            </Grid>
                            <Border Width="8" Height="8" BorderBrush="#73E2A434" BorderThickness="1,0,0,1" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="6,0,0,6" IsHitTestVisible="False"/>
                            <Border Width="8" Height="8" BorderBrush="#73E2A434" BorderThickness="0,0,1,1" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,6,6" IsHitTestVisible="False"/>
                        </Grid>
                    </Grid>
                </Border>

                <!-- ROW 3: Inline Amber Confirmation Banner (Zero Light-Mode Win32 Dialogs) -->
                <Border x:Name="BannerConfirm" Grid.Row="3" Visibility="Collapsed" Background="#131720" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Margin="0,0,0,12">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="2"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>
                        <Border Grid.Row="0" Background="#E2A434"/>
                        <Grid Grid.Row="1" Background="{StaticResource AmberPanelWashBrush}">
                            <Grid Margin="16,11">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock x:Name="TxtConfirmPrompt" Grid.Column="0" Text="Confirm action?" FontSize="12" Foreground="#EDEFF4" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,14,0"/>
                                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                    <Button x:Name="BtnConfirmYes" Style="{StaticResource PrimaryAmberBtn}" Height="30" Padding="14,0" Content="CONFIRM"/>
                                    <Button x:Name="BtnConfirmNo" Style="{StaticResource GhostBtn}" Height="30" Padding="13,0" Margin="0" Content="CANCEL"/>
                                </StackPanel>
                            </Grid>
                        </Grid>
                    </Grid>
                </Border>

                <!-- ROW 4: Collapsible Async WM_INPUT Mouse Bench (Aligned to hardslate.com #calculator) -->
                <Border x:Name="DrawerPollBench" Grid.Row="4" Visibility="Collapsed" Background="#131720" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Margin="0,0,0,12">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="2"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>
                        <Border Grid.Row="0" Background="#E2A434"/>
                        <Grid Grid.Row="1" Background="{StaticResource AmberPanelWashBrush}">
                            <Grid Margin="16,13,16,16">
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                </Grid.RowDefinitions>

                                <Grid Grid.Row="0" Margin="0,0,0,12">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>

                                    <Grid Grid.Column="0" Margin="0,0,12,0" VerticalAlignment="Center">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="Auto"/>
                                            <ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Grid.Column="0" Text="MOUSE POLL BENCH" FontFamily="Cascadia Mono, Consolas" FontWeight="Bold" FontSize="11.5" Foreground="#E2A434" VerticalAlignment="Center"/>
                                        <TextBlock x:Name="TxtBenchHeadline" Grid.Column="1" Text="  /  Move mouse in smooth continuous circles during 3.0s capture" FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#9AA4B5" VerticalAlignment="Center" TextWrapping="Wrap" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                                    </Grid>

                                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                        <TextBlock Text="POLL" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                        <Button x:Name="BtnHz1000" Style="{StaticResource SegmentBtn}" Content="1000" Tag="1000"/>
                                        <Button x:Name="BtnHz2000" Style="{StaticResource SegmentBtn}" Content="2000" Tag="2000"/>
                                        <Button x:Name="BtnHz4000" Style="{StaticResource SegmentBtn}" Content="4000" Tag="4000"/>
                                        <Button x:Name="BtnHz8000" Style="{StaticResource SegmentBtn}" Content="8000" Tag="8000" Margin="0,0,14,0"/>

                                        <TextBlock Text="DPI" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                        <Button x:Name="BtnDpi400" Style="{StaticResource SegmentBtn}" Content="400" Tag="400"/>
                                        <Button x:Name="BtnDpi800" Style="{StaticResource SegmentBtn}" Content="800" Tag="800"/>
                                        <Button x:Name="BtnDpi1600" Style="{StaticResource SegmentBtn}" Content="1600" Tag="1600"/>
                                        <Button x:Name="BtnDpi3200" Style="{StaticResource SegmentBtn}" Content="3200" Tag="3200" Margin="0,0,14,0"/>

                                        <Button x:Name="BtnRunBench" Style="{StaticResource PrimaryAmberBtn}" Height="30" Padding="15,0" Margin="0" Content="CAPTURE 3.0s"/>
                                    </StackPanel>
                                </Grid>

                                <!-- Fused 4-Well Recessed Terminal Readouts -->
                                <Border Grid.Row="1" Background="#06070A" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                                    <Grid>
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="1"/>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="1"/>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="1"/>
                                            <ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>

                                        <StackPanel Grid.Column="0" Margin="14,10">
                                            <TextBlock Text="SUSTAINED RATE" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                            <TextBlock x:Name="TxtBenchHz" Text="-- Hz" FontFamily="Cascadia Mono, Consolas" FontSize="14.5" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,5,0,0"/>
                                        </StackPanel>
                                        <Border Grid.Column="1" Background="#262D3B"/>

                                        <StackPanel Grid.Column="2" Margin="14,10">
                                            <TextBlock Text="POLL INTERVAL" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                            <TextBlock x:Name="TxtBenchCadence" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="14.5" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,5,0,0"/>
                                        </StackPanel>
                                        <Border Grid.Column="3" Background="#262D3B"/>

                                        <StackPanel Grid.Column="4" Margin="14,10">
                                            <TextBlock Text="PEAK HAND SPEED" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                            <TextBlock x:Name="TxtBenchIps" Text="-- in/s" FontFamily="Cascadia Mono, Consolas" FontSize="14.5" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,5,0,0"/>
                                        </StackPanel>
                                        <Border Grid.Column="5" Background="#262D3B"/>

                                        <StackPanel Grid.Column="6" Margin="14,10">
                                            <TextBlock Text="USB JITTER (STD DEV)" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7D8899"/>
                                            <TextBlock x:Name="TxtBenchJitter" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="14.5" FontWeight="Bold" Foreground="#EDEFF4" Margin="0,5,0,0"/>
                                        </StackPanel>
                                    </Grid>
                                </Border>
                            </Grid>
                            <Border Width="8" Height="8" BorderBrush="#73E2A434" BorderThickness="1,0,0,1" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="6,0,0,6" IsHitTestVisible="False"/>
                            <Border Width="8" Height="8" BorderBrush="#73E2A434" BorderThickness="0,0,1,1" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,6,6" IsHitTestVisible="False"/>
                        </Grid>
                    </Grid>
                </Border>

                <!-- ROW 5: Collapsible CS2 Writable Prefs Strip -->
                <Border x:Name="DrawerCs2Tuner" Grid.Row="5" Visibility="Collapsed" Background="#131720" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Margin="0,0,0,12">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="2"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>
                        <Border Grid.Row="0" Background="#354054"/>
                        <Grid Grid.Row="1" Margin="16,12">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>

                            <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                                <TextBlock Text="CS2 WRITABLE PREFS" FontFamily="Cascadia Mono, Consolas" FontWeight="Bold" FontSize="11" Foreground="#E2A434" VerticalAlignment="Center" Margin="0,0,16,0"/>

                                <TextBlock Text="SENS" FontFamily="Cascadia Mono, Consolas" FontSize="10" Foreground="#7D8899" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                <TextBox x:Name="TxtCsSens" Style="{StaticResource DarkInput}" Width="58" Margin="0,0,14,0" Text="1.25"/>

                                <TextBlock Text="SIZE" FontFamily="Cascadia Mono, Consolas" FontSize="10" Foreground="#7D8899" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                <TextBox x:Name="TxtCsSize" Style="{StaticResource DarkInput}" Width="52" Margin="0,0,14,0" Text="2.0"/>

                                <TextBlock Text="GAP" FontFamily="Cascadia Mono, Consolas" FontSize="10" Foreground="#7D8899" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                <TextBox x:Name="TxtCsGap" Style="{StaticResource DarkInput}" Width="54" Margin="0,0,14,0" Text="-2.5"/>

                                <TextBlock Text="THICK" FontFamily="Cascadia Mono, Consolas" FontSize="10" Foreground="#7D8899" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                <TextBox x:Name="TxtCsThick" Style="{StaticResource DarkInput}" Width="52" Margin="0,0,14,0" Text="0.5"/>

                                <TextBlock Text="COLOR (1=Grn 2=Yel 4=Cyn)" FontFamily="Cascadia Mono, Consolas" FontSize="10" Foreground="#7D8899" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                <TextBox x:Name="TxtCsColor" Style="{StaticResource DarkInput}" Width="42" Margin="0,0,16,0" Text="1"/>

                                <CheckBox x:Name="ChkCsDot" Style="{StaticResource DarkCheck}" Content="Dot" Margin="0,0,14,0"/>
                                <CheckBox x:Name="ChkCsOutline" Style="{StaticResource DarkCheck}" Content="Outline"/>
                            </StackPanel>

                            <Button x:Name="BtnSaveCs2Prefs" Grid.Column="1" Style="{StaticResource PrimaryAmberBtn}" Height="30" Margin="0" Padding="15,0" Content="SAVE PREFS.CFG"/>
                        </Grid>
                    </Grid>
                </Border>

                <!-- ROW 6: Unified Split Hairline Chassis - Checks & Inspector (Left) | Terminal Stream (Right) -->
                <Border Grid.Row="6" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="2.18*"/>
                            <ColumnDefinition Width="1"/>
                            <ColumnDefinition Width="1.10*"/>
                        </Grid.ColumnDefinitions>

                        <!-- Left: Hardware & OS Checks Matrix + Selected Check Inspector -->
                        <Grid Grid.Column="0">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>

                            <Border Grid.Row="0" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="16,10">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>

                                    <TextBlock Grid.Column="0" Text="HARDWARE &amp; OS CHECKS" FontFamily="Cascadia Mono, Consolas" FontSize="11" FontWeight="Bold" Foreground="#EDEFF4" VerticalAlignment="Center" Margin="0,0,16,0"/>

                                    <Grid Grid.Column="1">
                                        <TextBox x:Name="TxtFilter" Style="{StaticResource DarkInput}" Height="28" Padding="9,3"/>
                                        <TextBlock x:Name="TxtFilterHint" Text="Filter area, check, or live reading..." FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#7D8899" VerticalAlignment="Center" Margin="10,0,0,0" IsHitTestVisible="False"/>
                                    </Grid>

                                    <StackPanel Grid.Column="2" Orientation="Horizontal" Margin="14,0,0,0" VerticalAlignment="Center">
                                        <CheckBox x:Name="ChkIssuesOnly" Style="{StaticResource DarkCheck}" Content="Drift Only" Margin="0,0,14,0"/>
                                        <Button x:Name="BtnRefresh" Style="{StaticResource TacticalBtn}" Height="28" Margin="0" Padding="13,0" Content="RESCAN"/>
                                    </StackPanel>
                                </Grid>
                            </Border>

                            <ListView x:Name="LvChecks" Grid.Row="1" Background="#101319" BorderThickness="0" Foreground="#EDEFF4"
                                      ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                                      VirtualizingPanel.IsVirtualizing="True">
                                <ListView.ItemContainerStyle>
                                    <Style TargetType="ListViewItem">
                                        <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
                                        <Setter Property="Padding" Value="6,8"/>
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
                                        <GridViewColumn Header="STATUS" Width="76">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <Border Style="{StaticResource StatusTagBorder}" Margin="4,0,6,0">
                                                        <TextBlock Text="{Binding Status}" Style="{StaticResource StatusTagText}"/>
                                                    </Border>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                        <GridViewColumn Header="AREA" Width="96">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <TextBlock Text="{Binding Domain}" FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="SemiBold" Foreground="#9AA4B5" VerticalAlignment="Center" Margin="4,0,8,0"/>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                        <GridViewColumn Header="CHECK" Width="252">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <TextBlock Text="{Binding Check}" FontSize="12" FontWeight="SemiBold" Foreground="#EDEFF4" VerticalAlignment="Center" Margin="4,0,12,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Check}"/>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                        <GridViewColumn x:Name="ColDetail" Header="LIVE READING" Width="420">
                                            <GridViewColumn.CellTemplate>
                                                <DataTemplate>
                                                    <TextBlock Text="{Binding Detail}" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#AEB7C6" VerticalAlignment="Center" Margin="4,0,10,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Detail}"/>
                                                </DataTemplate>
                                            </GridViewColumn.CellTemplate>
                                        </GridViewColumn>
                                    </GridView>
                                </ListView.View>
                            </ListView>

                            <!-- Docked Selected Check Inspector (Dynamic 2px Semantic Left Rail like .verdict-panel) -->
                            <Border x:Name="BorderInspector" Grid.Row="2" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,1,0,0">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="3"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Border x:Name="InspectorAccentRail" Grid.Column="0" Background="#354054"/>

                                    <Grid Grid.Column="1" Margin="16,12">
                                        <Grid.RowDefinitions>
                                            <RowDefinition Height="Auto"/>
                                            <RowDefinition Height="Auto"/>
                                            <RowDefinition Height="Auto"/>
                                        </Grid.RowDefinitions>

                                        <Grid Grid.Row="0" Margin="0,0,0,7">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <WrapPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,10,0">
                                                <TextBlock Text="SELECTED CHECK INSPECTOR" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#7D8899" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                                <Border x:Name="BadgeInspectorStatus" CornerRadius="2" BorderThickness="1" Padding="7,2" MinWidth="46" Background="{StaticResource InfoBg}" BorderBrush="{StaticResource InfoBorder}" VerticalAlignment="Center" Margin="0,0,10,0">
                                                    <TextBlock x:Name="TxtInspectorStatus" Text="INFO" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="{StaticResource InfoText}" HorizontalAlignment="Center"/>
                                                </Border>
                                                <TextBlock x:Name="TxtInspectorDomain" Text="AREA" FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="Bold" Foreground="#9AA4B5" VerticalAlignment="Center"/>
                                                <TextBlock Text="  /  " FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#354054" VerticalAlignment="Center"/>
                                                <TextBlock x:Name="TxtInspectorCheck" Text="Select a check row" FontSize="12.5" FontWeight="SemiBold" Foreground="#EDEFF4" VerticalAlignment="Center" TextWrapping="Wrap"/>
                                            </WrapPanel>
                                            <Button x:Name="BtnCopyCheck" Grid.Column="1" Style="{StaticResource GhostBtn}" Height="24" Padding="10,0" Margin="0" FontSize="10.5" VerticalAlignment="Center" Content="COPY CHECK"/>
                                        </Grid>

                                        <Grid Grid.Row="1" Margin="0,0,0,5">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="80"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Grid.Column="0" Text="READING" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#7D8899" Margin="0,2,0,0"/>
                                            <TextBlock x:Name="TxtInspectorDetail" Grid.Column="1" Text="--" FontFamily="Cascadia Mono, Consolas" FontSize="11.2" Foreground="#EDEFF4" TextWrapping="Wrap"/>
                                        </Grid>

                                        <Grid Grid.Row="2">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="80"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Grid.Column="0" Text="ACTION" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="#E2A434" Margin="0,2,0,0"/>
                                            <TextBlock x:Name="TxtInspectorFixHint" Grid.Column="1" Text="--" FontSize="11.5" Foreground="#AEB7C6" TextWrapping="Wrap"/>
                                        </Grid>
                                    </Grid>
                                </Grid>
                            </Border>
                        </Grid>

                        <!-- Internal 1px Vertical Hairline Divider -->
                        <Border Grid.Column="1" Background="#262D3B"/>

                        <!-- Right: Recessed Terminal Execution Stream (#06070A terminal well) -->
                        <Grid Grid.Column="2" Background="#06070A">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>

                            <Border Grid.Row="0" Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="14,10">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Text="EXECUTION STREAM" FontFamily="Cascadia Mono, Consolas" FontSize="11" FontWeight="Bold" Foreground="#EDEFF4" VerticalAlignment="Center"/>
                                    <StackPanel Grid.Column="1" Orientation="Horizontal">
                                        <Button x:Name="BtnCopyLog" Style="{StaticResource GhostBtn}" Height="28" Padding="11,0" Content="COPY"/>
                                        <Button x:Name="BtnClearLog" Style="{StaticResource GhostBtn}" Height="28" Margin="0" Padding="11,0" Content="CLEAR"/>
                                    </StackPanel>
                                </Grid>
                            </Border>

                            <TextBox x:Name="TxtConsole" Grid.Row="1" Background="#06070A" Foreground="#AEB7C6"
                                     BorderThickness="0" Padding="14,12" FontFamily="Cascadia Mono, Consolas" FontSize="11"
                                     IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
                        </Grid>
                    </Grid>
                </Border>
            </Grid>
        </Grid>
    </Grid>
</Window>
'@
}

function Start-HardslateLiteWpfDeck {
    param(
        [string]$InitialProfilePath = "",
        [string]$CachedRunnerPath = "",
        [bool]$ValidateUiOnly = $false
    )

    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName WindowsBase
    Initialize-HardslateLiteNative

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
        'ArmedTopRail', 'TxtBrandTitle', 'BadgeProfile', 'TxtProfileTag', 'BtnPrivacyToggle', 'BtnAdmin', 'TxtSubHeader',
        'BtnWorkSwitch', 'BtnMatchSwitch', 'TxtPass', 'TxtWarn', 'TxtFail', 'TxtLatency', 'TxtClock',
        'TxtBayCpu', 'TxtBayGpu', 'TxtBayDisp', 'TxtBayAudio',
        'BtnExportIntake', 'BtnLoadProfile', 'BtnResetProfile', 'BtnDryRun', 'BtnEnforce', 'BtnToggleBench', 'BtnToggleCs2',
        'ChkFenceVoip', 'ChkCloseBrowsers', 'BtnShortcut', 'BtnRollback',
        'BannerTrust', 'BtnDismissTrust', 'BtnInspectScript',
        'BannerConfirm', 'TxtConfirmPrompt', 'BtnConfirmYes', 'BtnConfirmNo',
        'DrawerPollBench', 'TxtBenchHeadline', 'BtnHz1000', 'BtnHz2000', 'BtnHz4000', 'BtnHz8000',
        'BtnDpi400', 'BtnDpi800', 'BtnDpi1600', 'BtnDpi3200', 'BtnRunBench',
        'TxtBenchHz', 'TxtBenchCadence', 'TxtBenchIps', 'TxtBenchJitter',
        'DrawerCs2Tuner', 'TxtCsSens', 'TxtCsSize', 'TxtCsGap', 'TxtCsThick', 'TxtCsColor',
        'ChkCsDot', 'ChkCsOutline', 'BtnSaveCs2Prefs',
        'TxtFilter', 'TxtFilterHint', 'ChkIssuesOnly', 'BtnRefresh', 'LvChecks', 'ColDetail',
        'BorderInspector', 'InspectorAccentRail', 'BadgeInspectorStatus', 'TxtInspectorStatus', 'TxtInspectorDomain',
        'TxtInspectorCheck', 'TxtInspectorDetail', 'TxtInspectorFixHint', 'BtnCopyCheck',
        'BtnCopyLog', 'BtnClearLog', 'TxtConsole'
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
        ActiveProfile   = Get-ActiveOrAutoHardslateProfile -ExplicitProfilePath $InitialProfilePath
        RunnerPath      = $CachedRunnerPath
        SelectedHz      = 2000
        SelectedDpi     = 1600
        ActiveDisplayHz = 240.0
        PendingConfirm  = $null
        PendingCancel   = $null
        LastChecks      = @()
        MatchModeActive = $false
        IsBusy          = $false
    }

    $resolveActiveDisplayHz = {
        $hz = 0.0
        try {
            $disps = @([HardslateLiteNative.DisplayInterop]::GetDisplays($true))
            $dispCfg = Get-SafeProp $state.ActiveProfile 'display'
            $monMatch = [string](Get-SafeProp $dispCfg 'primaryMonitorMatch' '')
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
            $profHz = [double](Get-SafeProp $dispCfg2 'matchRefreshHz' 0)
            if ($profHz -gt 0.0) { $hz = $profHz } else { $hz = 240.0 }
        }
        return $hz
    }

    $updateBenchCalculatorHeadline = {
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) { return }
        $calc = Format-HardslatePollBenchCalc -PollHz ([int]$state.SelectedHz) -Dpi ([int]$state.SelectedDpi) -DisplayHz ([double]$state.ActiveDisplayHz)
        $ui['TxtBenchHeadline'].Text = $calc.Headline
        if ($calc.Tone -eq 'WARN') {
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['FailText']
        } elseif ($calc.Tone -eq 'CAUTION') {
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
        } else {
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['TextSecondary']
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
                $b.Background      = $win.Resources['BgWell']
                $b.Foreground      = $win.Resources['TextSecondary']
                $b.BorderBrush     = $win.Resources['BorderHairline']
                $b.BorderThickness = (New-Object System.Windows.Thickness(1))
            }
        }
        foreach ($b in $dpiButtons) {
            if ([int]$b.Tag -eq [int]$state.SelectedDpi) {
                $b.Background      = $win.Resources['AmberWashStrong']
                $b.Foreground      = $win.Resources['AccentAmberBright']
                $b.BorderBrush     = $win.Resources['AccentAmber']
                $b.BorderThickness = (New-Object System.Windows.Thickness(1, 1, 1, 2))
            } else {
                $b.Background      = $win.Resources['BgWell']
                $b.Foreground      = $win.Resources['TextSecondary']
                $b.BorderBrush     = $win.Resources['BorderHairline']
                $b.BorderThickness = (New-Object System.Windows.Thickness(1))
            }
        }
        & $updateBenchCalculatorHeadline
    }

    $state.ActiveDisplayHz = & $resolveActiveDisplayHz
    $usbInit = Get-SafeProp $state.ActiveProfile 'usb'
    if ($null -ne $usbInit) {
        $state.SelectedHz  = [int](Get-SafeProp $usbInit 'mousePollingTargetHz' 2000)
        $state.SelectedDpi = [int](Get-SafeProp $usbInit 'mouseDpi' 1600)
    }
    & $updateSegmentVisuals

    $appendConsole = {
        param([string]$ts, [string]$lvl, [string]$msg)
        $safe = Format-HardslateSafeText -Text $msg
        $line = "{0} [{1,-6}] {2}`r`n" -f $ts, $lvl, $safe
        $ui['TxtConsole'].AppendText($line)
        $ui['TxtConsole'].ScrollToEnd()
    }

    $showConfirmBanner = {
        param(
            [string]$PromptText,
            [string]$ActionLabel,
            [scriptblock]$OnConfirm,
            [string]$CancelLabel = "CANCEL",
            [scriptblock]$OnCancel = $null
        )
        $ui['TxtConfirmPrompt'].Text = $PromptText
        $ui['BtnConfirmYes'].Content = $ActionLabel
        $ui['BtnConfirmNo'].Content  = $CancelLabel
        $state.PendingConfirm = $OnConfirm
        $state.PendingCancel  = $OnCancel
        $ui['BtnConfirmNo'].Visibility = if ($null -eq $OnConfirm -and $null -eq $OnCancel) { 'Collapsed' } else { 'Visible' }
        $ui['BannerConfirm'].Visibility = 'Visible'
    }

    $hideConfirmBanner = {
        $state.PendingConfirm = $null
        $state.PendingCancel  = $null
        $ui['BtnConfirmNo'].Content = "CANCEL"
        $ui['BannerConfirm'].Visibility = 'Collapsed'
        $ui['BtnConfirmNo'].Visibility = 'Visible'
    }

    $invokeBusyAction = {
        param([scriptblock]$Work)
        if ($state.IsBusy) { return }
        $state.IsBusy = $true
        [System.Windows.Input.Mouse]::OverrideCursor = [System.Windows.Input.Cursors]::Wait
        try {
            $win.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{})
            & $Work
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        } finally {
            [System.Windows.Input.Mouse]::OverrideCursor = $null
            $state.IsBusy = $false
            try {
                $win.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{})
            } catch {}
        }
    }

    $guardCs2NotRunning = {
        if (Test-HardslateCs2Running) {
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
            $psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
            $profArg = ""
            $loadedPath = [string](Get-SafeProp $state.ActiveProfile '_loadedPath' '')
            if (-not [string]::IsNullOrWhiteSpace($loadedPath)) {
                $profArg = " -ProfilePath `"$loadedPath`""
            }
            Start-Process -FilePath $psExe -Verb RunAs -WindowStyle Hidden -ArgumentList ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"{1}" -f $state.RunnerPath, $profArg)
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
        $target = $visibleItems | Where-Object { $_.Status -in @('FAIL', 'WARN') } | Select-Object -First 1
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
        if ($AutoSelect) {
            & $selectPreferredRow
        } else {
            $curSel = $ui['LvChecks'].SelectedItem
            $visNow = @($view)
            if ($null -ne $curSel -and ($visNow -contains $curSel)) {
                & $updateInspector
            } else {
                & $selectPreferredRow
            }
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
        }
    }

    $runAuditToUi = {
        param([bool]$PreserveBenchHeadline = $false)
        $snap = Invoke-HardslateLiteAudit -Profile $state.ActiveProfile
        $state.MatchModeActive  = [bool]$snap.MatchModeActive
        $ui['TxtBayCpu'].Text   = $snap.CpuSummary
        $ui['TxtBayGpu'].Text   = $snap.GpuSummary
        $ui['TxtBayDisp'].Text  = $snap.DisplaySummary
        $ui['TxtBayAudio'].Text = $snap.AudioSummary
        $ui['TxtPass'].Text     = ("PASS {0}" -f $snap.PassCount)
        $ui['TxtWarn'].Text     = ("WARN {0}" -f $snap.WarnCount)
        $ui['TxtFail'].Text     = ("FAIL {0}" -f $snap.FailCount)
        $ui['TxtLatency'].Text  = ("SCAN {0} ms" -f $snap.ElapsedMs)
        $ui['TxtClock'].Text    = (Get-Date).ToString("HH:mm:ss")

        if ($snap.IsAutoScan) {
            $ui['TxtProfileTag'].Text         = ("AUTO-SCAN / {0}" -f $snap.ArchClass)
            $ui['BadgeProfile'].Background    = $win.Resources['BgWell']
            $ui['BadgeProfile'].BorderBrush   = $win.Resources['BorderHairline']
            $ui['TxtProfileTag'].Foreground   = $win.Resources['TextSecondary']
            $ui['BtnResetProfile'].Visibility = 'Collapsed'
        } else {
            $ui['TxtProfileTag'].Text         = ("PROFILE / {0}" -f $snap.Codename)
            $ui['BadgeProfile'].Background    = $win.Resources['AmberWash']
            $ui['BadgeProfile'].BorderBrush   = $win.Resources['AmberLine']
            $ui['TxtProfileTag'].Foreground   = $win.Resources['AccentAmberBright']
            $ui['BtnResetProfile'].Visibility = 'Visible'
        }

        $state.ActiveDisplayHz = & $resolveActiveDisplayHz
        if (-not $PreserveBenchHeadline) {
            & $updateBenchCalculatorHeadline
        }

        if ($snap.MatchModeActive) {
            $ui['ArmedTopRail'].Background    = $win.Resources['AccentAmber']
            $ui['BtnMatchSwitch'].Background  = $win.Resources['AmberWashStrong']
            $ui['BtnMatchSwitch'].Foreground  = $win.Resources['AccentAmberBright']
            $ui['BtnMatchSwitch'].BorderBrush = $win.Resources['AccentAmberBright']
            $ui['BtnWorkSwitch'].Background   = [Windows.Media.Brushes]::Transparent
            $ui['BtnWorkSwitch'].Foreground   = $win.Resources['TextMuted']
            $ui['BtnWorkSwitch'].BorderBrush  = [Windows.Media.Brushes]::Transparent
        } else {
            $ui['ArmedTopRail'].Background    = $win.Resources['BorderHairline']
            $ui['BtnWorkSwitch'].Background   = $win.Resources['BgCardRaised']
            $ui['BtnWorkSwitch'].Foreground   = $win.Resources['TextPrimary']
            $ui['BtnWorkSwitch'].BorderBrush  = $win.Resources['BorderStrong']
            $ui['BtnMatchSwitch'].Background  = [Windows.Media.Brushes]::Transparent
            $ui['BtnMatchSwitch'].Foreground  = $win.Resources['TextMuted']
            $ui['BtnMatchSwitch'].BorderBrush = [Windows.Media.Brushes]::Transparent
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
        return $snap
    }

    & $updateAdminBadge
    $initialSnap = & $runAuditToUi

    # Show Safety & Privacy Trust Vault on first run only (persisted in ui-state.json)
    $uiState = Get-HardslateUiState
    if (-not $uiState.trustNoticeDismissed) {
        $ui['BannerTrust'].Visibility = 'Visible'
    }

    $csSnap = Get-HardslateCs2PrefsSnapshot
    $ui['TxtCsSens'].Text         = $csSnap.Sensitivity
    $ui['TxtCsSize'].Text         = $csSnap.Size
    $ui['TxtCsGap'].Text          = $csSnap.Gap
    $ui['TxtCsThick'].Text        = $csSnap.Thickness
    $ui['TxtCsColor'].Text        = $csSnap.Color
    $ui['ChkCsDot'].IsChecked     = ($csSnap.Dot -eq '1')
    $ui['ChkCsOutline'].IsChecked = ($csSnap.Outline -eq '1')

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

    # Responsive last-column auto-stretch on resize (leaves clean scrollbar clearance)
    $ui['LvChecks'].Add_SizeChanged({
        try {
            $avail = $ui['LvChecks'].ActualWidth - 456
            if ($avail -gt 280) {
                $ui['ColDetail'].Width = [Math]::Floor($avail)
            }
        } catch {}
    })

    # Non-blocking 100ms timer for async WM_INPUT Poll Benchmark
    $benchTimer = New-Object System.Windows.Threading.DispatcherTimer
    $benchTimer.Interval = [TimeSpan]::FromMilliseconds(100)
    $benchTimer.Add_Tick({
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) {
            $el   = [HardslateLiteNative.RawInputBenchInterop]::LiveElapsedMs
            $pkts = [HardslateLiteNative.RawInputBenchInterop]::LivePacketCount
            $remSec = [Math]::Max(0.0, (3000 - $el) / 1000.0)
            $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
            $ui['TxtBenchHeadline'].Text = ("  /  CAPTURING... {0:0.0}s remaining  |  {1} packets  |  Keep swirling smoothly" -f $remSec, $pkts)
        } else {
            $benchTimer.Stop()
            $ui['BtnRunBench'].IsEnabled = $true
            $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $rep) {
                $ui['TxtBenchHeadline'].Text = ("  /  " + $rep.Headline)
                if ($rep.Verdict -eq 'PASS') {
                    $ui['TxtBenchHeadline'].Foreground = $win.Resources['PassText']
                } elseif ($rep.Verdict -eq 'FAIL') {
                    $ui['TxtBenchHeadline'].Foreground = $win.Resources['FailText']
                } else {
                    $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
                }
                $ui['TxtBenchHz'].Text       = ("{0} Hz (pk {1})" -f $rep.SaturatedHz, $rep.PeakBurstHz)
                $ui['TxtBenchCadence'].Text  = ("{0} us" -f $rep.TrueCadenceUs)
                $ui['TxtBenchIps'].Text      = ("{0} in/s (req {1})" -f $rep.PeakHandSpeedIps, $rep.RequiredIps)
                $ui['TxtBenchJitter'].Text   = ("+/-{0} us" -f $rep.JitterStdDevUs)
                $lvl = if ($rep.Verdict -eq 'PASS') { 'OK' } else { 'WARN' }
                Write-HardslateLiteLog -Level $lvl -Message ("Poll Bench: " + $rep.Summary) -Sink $appendConsole
                if ([bool]$rep.Success) {
                    try { $null = & $runAuditToUi $true } catch {}
                }
            }
        }
    })

    $invokeRescanAction = {
        & $invokeBusyAction {
            $null = & $runAuditToUi
        }
    }

    # Event Handlers
    $ui['TxtFilter'].Add_TextChanged({ & $refreshFilter })
    $ui['ChkIssuesOnly'].Add_Click({ & $refreshFilter })
    $ui['BtnRefresh'].Add_Click({ & $invokeRescanAction })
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

    $win.Add_PreviewKeyDown({
        param($sender, $e)
        if ($state.IsBusy) { return }
        if ($e.Key -eq [System.Windows.Input.Key]::F5) {
            $e.Handled = $true
            & $invokeRescanAction
            return
        }
        if ($e.Key -eq [System.Windows.Input.Key]::F -and
            [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::Control) {
            $e.Handled = $true
            $null = $ui['TxtFilter'].Focus()
            $ui['TxtFilter'].SelectAll()
            return
        }
        if ($e.Key -eq [System.Windows.Input.Key]::Escape) {
            if ($ui['BannerConfirm'].Visibility -eq 'Visible') {
                $e.Handled = $true
                & $hideConfirmBanner
                return
            }
            if ($ui['TxtFilter'].IsKeyboardFocused -or $ui['TxtFilter'].IsKeyboardFocusWithin -or $ui['TxtFilter'].IsFocused) {
                $e.Handled = $true
                $ui['TxtFilter'].Clear()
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

    $ui['BtnPrivacyToggle'].Add_Click({
        $ui['BannerTrust'].Visibility = if ($ui['BannerTrust'].Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }
    })

    $ui['BtnDismissTrust'].Add_Click({
        try { Save-HardslateUiState -TrustNoticeDismissed $true } catch {}
        $ui['BannerTrust'].Visibility = 'Collapsed'
        Write-HardslateLiteLog -Level INFO -Message "Safety & Privacy notice dismissed (re-open anytime via SAFETY & PRIVACY)." -Sink $appendConsole
    })

    $ui['BtnInspectScript'].Add_Click({
        if (-not [string]::IsNullOrWhiteSpace($state.RunnerPath) -and [System.IO.File]::Exists($state.RunnerPath)) {
            try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $state.RunnerPath) } catch {}
        }
    })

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
        }
    }

    $ui['BtnExportIntake'].Add_Click({
        if ($state.IsBusy) { return }
        $curBench = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
        if ($null -eq $curBench -or (-not [bool]$curBench.Success)) {
            & $showConfirmBanner `
                "POLL BENCH (3.0s) has not been run yet. Running it first records your real mouse Hz, DPI saturation, USB jitter, and CS2 eDPI inside the exported intake." `
                "OPEN POLL BENCH" {
                    $ui['DrawerPollBench'].Visibility = 'Visible'
                    Write-HardslateLiteLog -Level INFO -Message "Opened POLL BENCH: pick your actual mouse DPI, click RUN 3.0s CAPTURE, swirl smoothly, then click 1. EXPORT INTAKE." -Sink $appendConsole
                } `
                "SKIP & EXPORT" {
                    & $doExportIntakeNow
                }
            return
        }
        & $doExportIntakeNow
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
                $null = & $runAuditToUi
            }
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
            $null = & $runAuditToUi
        }
    })

    $ui['BtnDryRun'].Add_Click({
        if ($state.IsBusy) { return }
        & $invokeBusyAction {
            Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $true -LogSink $appendConsole
            $null = & $runAuditToUi
        }
    })

    $ui['BtnEnforce'].Add_Click({
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        if (-not (Test-HardslateLiteAdmin)) {
            & $showConfirmBanner "Administrator privileges are required to apply baseline hardware and OS settings." "ELEVATE NOW" $triggerAdminRelaunch
            return
        }
        & $invokeBusyAction {
            Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $false -LogSink $appendConsole
            $null = & $runAuditToUi
        }
    })

    $ui['BtnMatchSwitch'].Add_Click({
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
        }
    })

    $ui['BtnWorkSwitch'].Add_Click({
        if ($state.IsBusy) { return }
        if (-not $state.MatchModeActive) {
            Write-HardslateLiteLog -Level INFO -Message "Daily Work Mode is already active." -Sink $appendConsole
            return
        }
        & $invokeBusyAction {
            Exit-HardslateMatchMode -WhatIf $false -LogSink $appendConsole
            $null = & $runAuditToUi
        }
    })

    $ui['BtnToggleBench'].Add_Click({
        $ui['DrawerPollBench'].Visibility = if ($ui['DrawerPollBench'].Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }
    })

    $ui['BtnToggleCs2'].Add_Click({
        $ui['DrawerCs2Tuner'].Visibility = if ($ui['DrawerCs2Tuner'].Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }
    })

    $ui['BtnRunBench'].Add_Click({
        if ([HardslateLiteNative.RawInputBenchInterop]::IsCaptureRunning) { return }
        $started = [HardslateLiteNative.RawInputBenchInterop]::StartAsyncCapture(3000, [int]$state.SelectedHz, [int]$state.SelectedDpi)
        if (-not $started) {
            $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $rep) {
                $ui['TxtBenchHeadline'].Foreground = $win.Resources['FailText']
                $ui['TxtBenchHeadline'].Text = ("  /  " + $rep.Headline)
                Write-HardslateLiteLog -Level WARN -Message $rep.Summary -Sink $appendConsole
            }
            return
        }
        $ui['BtnRunBench'].IsEnabled = $false
        $ui['TxtBenchHeadline'].Foreground = $win.Resources['AccentAmberBright']
        $ui['TxtBenchHeadline'].Text = ("  /  CAPTURING 3.0s @ {0} Hz ({1} DPI) - Swirl mouse smoothly in circles..." -f $state.SelectedHz, $state.SelectedDpi)
        $benchTimer.Start()
    })

    $ui['BtnSaveCs2Prefs'].Add_Click({
        try {
            Update-HardslateCs2CrosshairAndSens `
                -Sensitivity ($ui['TxtCsSens'].Text.Trim()) `
                -Size ($ui['TxtCsSize'].Text.Trim()) `
                -Gap ($ui['TxtCsGap'].Text.Trim()) `
                -Thickness ($ui['TxtCsThick'].Text.Trim()) `
                -Color ($ui['TxtCsColor'].Text.Trim()) `
                -Dot ([bool]$ui['ChkCsDot'].IsChecked) `
                -Outline ([bool]$ui['ChkCsOutline'].IsChecked) `
                -LogSink $appendConsole
            $csNow = Get-HardslateCs2PrefsSnapshot
            $ui['TxtCsSens'].Text  = $csNow.Sensitivity
            $ui['TxtCsSize'].Text  = $csNow.Size
            $ui['TxtCsGap'].Text   = $csNow.Gap
            $ui['TxtCsThick'].Text = $csNow.Thickness
            $ui['TxtCsColor'].Text = $csNow.Color
            $null = & $runAuditToUi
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

    $ui['BtnRollback'].Add_Click({
        if ($state.IsBusy) { return }
        if (-not (& $guardCs2NotRunning)) { return }
        if (-not (Test-HardslateLiteAdmin)) {
            & $showConfirmBanner "Administrator privileges are required to restore pre-enforcement system settings." "ELEVATE NOW" $triggerAdminRelaunch
            return
        }
        & $showConfirmBanner "Restore pre-enforcement Windows registry, mouse acceleration, PCIe/NIC state, active power scheme, and autoexec.cfg backup?" "CONFIRM ROLLBACK" {
            if (-not (& $guardCs2NotRunning)) { return }
            & $invokeBusyAction {
                Restore-HardslatePreApplyBackup -LogSink $appendConsole
                $null = & $runAuditToUi
            }
        }
    })

    $win.Add_Closed({
        try { $benchTimer.Stop() } catch {}
    })

    $null = $win.ShowDialog()
}

function Invoke-HardslateLiteMain {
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
        [switch]$ValidateUi,
        [switch]$WhatIfSwitch,
        [string]$SelfScriptText = ""
    )

    $null = Initialize-HardslateLiteLog -Component "HardslateLite"
    $cachedRunner = Ensure-HardslateCachedRunner -SelfScriptText $SelfScriptText

    if ($ExportIntake) {
        $null = Export-HardslateLiteIntake -RigTag $RigTag -OutputPath $IntakeOutputPath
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
        Invoke-HardslateLiteEnforce -Profile $prof -WhatIf ([bool]$WhatIfSwitch)
        return
    }

    if ($EnterMatch) {
        Enter-HardslateMatchMode -Profile $prof -WhatIf ([bool]$WhatIfSwitch)
        return
    }

    if ($ExitMatch) {
        Exit-HardslateMatchMode -WhatIf ([bool]$WhatIfSwitch)
        return
    }

    if ($ToggleMatchMode) {
        Invoke-HardslateToggleMatchMode -Profile $prof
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
        if (-not [string]::IsNullOrWhiteSpace($ProfilePath)) { $extra = (" -ProfilePath `"{0}`"" -f $ProfilePath) }
        Start-Process -FilePath $psExe -WindowStyle Hidden -ArgumentList ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"{1}" -f $cachedRunner, $extra)
        return
    }

    Start-HardslateLiteWpfDeck -InitialProfilePath $ProfilePath -CachedRunnerPath $cachedRunner -ValidateUiOnly ([bool]$ValidateUi)
}
