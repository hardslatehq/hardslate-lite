# ============================================================================
# HARDSLATE // MODULE 05: MATCH DECK WPF UI & ENTRY DISPATCHER
# Architectural Dark UI: Obsidian #0A0B0E | Gunmetal #101319 | Steel #262D3B
# Tactical Amber #E2A434 | Zero Neon Green Dots | Non-Blocking Async Bench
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
        return "Click 3. APPLY BASELINE (as Administrator) or arm MATCH MODE to lock the target power scheme and idle latency ceiling."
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
        return "Arm MATCH MODE or set Windows Advanced Display Settings to your monitor's maximum native refresh rate."
    }
    if ($domNorm -eq 'AUDIO' -or $probe -match '(?i)CoreAudio|WASAPI|Virtual Audio|Surround') {
        return "Click 3. APPLY BASELINE or arm MATCH MODE to lock 48 kHz direct WASAPI format and disable virtual surround DSPs."
    }
    if ($domNorm -eq 'KERNEL' -or $probe -match '(?i)MMCSS|Timer Isolation') {
        return "Click 3. APPLY BASELINE (as Administrator) to enforce safe MMCSS packet unthrottling and Windows 11 per-process timer isolation."
    }
    if ($domNorm -eq 'FACEIT AC' -or $probe -match '(?i)Secure Boot|TPM|TestSigning|Code Integrity') {
        return "Enable UEFI Secure Boot, TPM 2.0 (fTPM/PTT), and standard Windows Code Integrity (TestSigning Off) for FACEIT AC compliance."
    }
    if ($domNorm -eq 'CS2' -or $probe -match '(?i)autoexec') {
        return "Click 3. APPLY BASELINE to provision the two-tier CS2 autoexec.cfg + hardslate_prefs.cfg chain and verify launch options."
    }

    if ($stNorm -eq 'FAIL') {
        return ("Critical invariant failure in {0} ({1}) - remediate in BIOS/Windows or run 3. APPLY BASELINE as Administrator." -f $dom, $chk).Trim()
    }
    return ("Configuration drift detected in {0} ({1}) - run 3. APPLY BASELINE as Administrator or review telemetry above." -f $dom, $chk).Trim()
}

function Get-HardslateMatchDeckXaml {
    return @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="HARDSLATE - CS2 &amp; FACEIT HARDWARE UTILITY"
        Width="1340" Height="870" MinWidth="1060" MinHeight="680"
        WindowStartupLocation="CenterScreen"
        Background="#0A0B0E"
        Foreground="#E6EAF2"
        FontFamily="Segoe UI"
        TextOptions.TextFormattingMode="Display"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True">

    <Window.Resources>
        <SolidColorBrush x:Key="BgObsidian" Color="#0A0B0E"/>
        <SolidColorBrush x:Key="BgPanel" Color="#101319"/>
        <SolidColorBrush x:Key="BgWell" Color="#0C0E13"/>
        <SolidColorBrush x:Key="BgCard" Color="#141922"/>
        <SolidColorBrush x:Key="BorderSteel" Color="#262D3B"/>
        <SolidColorBrush x:Key="BorderStrong" Color="#354054"/>
        <SolidColorBrush x:Key="AccentAmber" Color="#E2A434"/>
        <SolidColorBrush x:Key="AccentAmberBright" Color="#F3BA52"/>
        <SolidColorBrush x:Key="AccentAmberBg" Color="#271E0E"/>
        <SolidColorBrush x:Key="AccentAmberBorder" Color="#9E7120"/>
        <SolidColorBrush x:Key="TextPrimary" Color="#E8ECF4"/>
        <SolidColorBrush x:Key="TextSecondary" Color="#AEB8CA"/>
        <SolidColorBrush x:Key="TextMuted" Color="#778399"/>

        <SolidColorBrush x:Key="PassText" Color="#84C5A8"/>
        <SolidColorBrush x:Key="PassBg" Color="#11201A"/>
        <SolidColorBrush x:Key="PassBorder" Color="#214235"/>

        <SolidColorBrush x:Key="WarnText" Color="#E2A434"/>
        <SolidColorBrush x:Key="WarnBg" Color="#241B0D"/>
        <SolidColorBrush x:Key="WarnBorder" Color="#523C18"/>

        <SolidColorBrush x:Key="FailText" Color="#E56464"/>
        <SolidColorBrush x:Key="FailBg" Color="#271215"/>
        <SolidColorBrush x:Key="FailBorder" Color="#59252B"/>

        <SolidColorBrush x:Key="InfoText" Color="#93A1B8"/>
        <SolidColorBrush x:Key="InfoBg" Color="#151922"/>
        <SolidColorBrush x:Key="InfoBorder" Color="#2B3344"/>

        <!-- Tactical Button -->
        <Style TargetType="Button" x:Key="TacticalBtn">
            <Setter Property="Background" Value="#151A23"/>
            <Setter Property="Foreground" Value="#E8ECF4"/>
            <Setter Property="BorderBrush" Value="#2D3648"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Height" Value="34"/>
            <Setter Property="Padding" Value="14,0"/>
            <Setter Property="Margin" Value="0,0,9,0"/>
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
                                <Setter TargetName="Bd" Property="Background" Value="#1B222E"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#E2A434"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.78"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.38"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="Button" x:Key="AmberBtn" BasedOn="{StaticResource TacticalBtn}">
            <Setter Property="Background" Value="#261D0D"/>
            <Setter Property="Foreground" Value="#F3BA52"/>
            <Setter Property="BorderBrush" Value="#9E7120"/>
        </Style>

        <Style TargetType="Button" x:Key="SegmentBtn" BasedOn="{StaticResource TacticalBtn}">
            <Setter Property="Height" Value="26"/>
            <Setter Property="Padding" Value="10,0"/>
            <Setter Property="Margin" Value="0,0,4,0"/>
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
        </Style>

        <!-- Custom Dark Tactical CheckBox (Zero White Windows Chrome) -->
        <Style TargetType="CheckBox" x:Key="DarkCheck">
            <Setter Property="Foreground" Value="#AEB8CA"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Background="Transparent">
                            <Border x:Name="ChkBox" Width="15" Height="15"
                                    Background="#0B0D12" BorderBrush="#354056" BorderThickness="1"
                                    CornerRadius="2" Margin="0,0,7,0" VerticalAlignment="Center">
                                <Path x:Name="ChkMark"
                                      Data="M 2.5,7.5 L 6,11 L 12.5,3.5"
                                      Stroke="#E2A434" StrokeThickness="1.8"
                                      Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="ChkBox" Property="BorderBrush" Value="#E2A434"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="ChkBox" Property="Background" Value="#241B0D"/>
                                <Setter TargetName="ChkBox" Property="BorderBrush" Value="#9E7120"/>
                                <Setter TargetName="ChkMark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Dark TextBox -->
        <Style TargetType="TextBox" x:Key="DarkInput">
            <Setter Property="Background" Value="#0A0C10"/>
            <Setter Property="Foreground" Value="#E8ECF4"/>
            <Setter Property="CaretBrush" Value="#E2A434"/>
            <Setter Property="BorderBrush" Value="#2D3648"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Height" Value="28"/>
            <Setter Property="Padding" Value="7,3"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>

        <!-- 4-Bay Hardware Telemetry Card -->
        <Style TargetType="Border" x:Key="RackBay">
            <Setter Property="Background" Value="#101319"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="2"/>
            <Setter Property="Padding" Value="16,13"/>
            <Setter Property="Margin" Value="0,0,12,0"/>
        </Style>

        <!-- Matrix Header -->
        <Style TargetType="GridViewColumnHeader">
            <Setter Property="Background" Value="#0D1016"/>
            <Setter Property="Foreground" Value="#7E8AA2"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="10.5"/>
            <Setter Property="Padding" Value="12,9"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="0,0,0,1"/>
        </Style>

        <!-- Geometric Status Badges -->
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
            <Setter Property="FontSize" Value="10.5"/>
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

        <!-- Dark Obsidian ScrollBar -->
        <Style TargetType="ScrollBar">
            <Setter Property="Width" Value="9"/>
            <Setter Property="MinWidth" Value="9"/>
            <Setter Property="Background" Value="#0B0D12"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Grid Background="{TemplateBinding Background}">
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.Thumb>
                                    <Thumb>
                                        <Thumb.Template>
                                            <ControlTemplate TargetType="Thumb">
                                                <Border x:Name="ThumbBd" Background="#252D3D" CornerRadius="2" Margin="1,2"/>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="ThumbBd" Property="Background" Value="#3D4B66"/>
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
                    <Setter Property="Height" Value="9"/>
                    <Setter Property="MinHeight" Value="9"/>
                    <Setter Property="Template">
                        <Setter.Value>
                            <ControlTemplate TargetType="ScrollBar">
                                <Grid Background="{TemplateBinding Background}">
                                    <Track x:Name="PART_Track" IsDirectionReversed="False">
                                        <Track.Thumb>
                                            <Thumb>
                                                <Thumb.Template>
                                                    <ControlTemplate TargetType="Thumb">
                                                        <Border x:Name="ThumbBdH" Background="#252D3D" CornerRadius="2" Margin="2,1"/>
                                                        <ControlTemplate.Triggers>
                                                            <Trigger Property="IsMouseOver" Value="True">
                                                                <Setter TargetName="ThumbBdH" Property="Background" Value="#3D4B66"/>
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

    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="2"/>
            <RowDefinition Height="*"/>
        </Grid.RowDefinitions>

        <!-- 2px Anodized Top Armed Rail -->
        <Border x:Name="ArmedTopRail" Grid.Row="0" Background="#2B3342"/>

        <Grid Grid.Row="1" Margin="20,18,20,20">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
            </Grid.RowDefinitions>

            <!-- ROW 0: Command Header -->
            <Border Grid.Row="0" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="20,15" Margin="0,0,0,14">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" VerticalAlignment="Center">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Border Width="3" Height="20" Background="#E2A434" Margin="0,0,11,0"/>
                            <TextBlock x:Name="TxtBrandTitle" Text="HARDSLATE" FontFamily="Bahnschrift, Segoe UI" FontSize="21" FontWeight="Bold" Foreground="#F2F5FA"/>
                            <Border x:Name="BadgeProfile" Background="#141821" BorderBrush="#313B4E" BorderThickness="1" CornerRadius="2" Padding="10,4" Margin="16,0,0,0" VerticalAlignment="Center">
                                <TextBlock x:Name="TxtProfileTag" Text="AUTO-SCAN" FontFamily="Cascadia Mono, Consolas" FontSize="11" FontWeight="SemiBold" Foreground="#AEB8CA"/>
                            </Border>
                        </StackPanel>
                        <TextBlock x:Name="TxtSubHeader"
                                   Text="Counter-Strike 2 &amp; FACEIT Hardware Audit, Topology &amp; Match Utility  |  Ring-3 User-Mode"
                                   FontSize="12" Foreground="#8390A6" Margin="14,6,0,0"/>
                    </StackPanel>

                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnPrivacyToggle" Style="{StaticResource TacticalBtn}" Height="32" Padding="12,0" Margin="0,0,8,0" Content="SAFETY &amp; PRIVACY"/>
                        <Button x:Name="BtnAdmin" Style="{StaticResource TacticalBtn}" Height="32" Padding="13,0" Margin="0,0,14,0" Content="ELEVATE ADMIN"/>

                        <Border Background="#0A0C10" BorderBrush="#2F384A" BorderThickness="1" CornerRadius="2" Padding="3" Margin="0,0,16,0" VerticalAlignment="Center">
                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnWorkSwitch" Style="{StaticResource TacticalBtn}" Height="28" Margin="0,0,3,0" Padding="13,0" BorderThickness="0" Content="WORK DESK"/>
                                <Button x:Name="BtnMatchSwitch" Style="{StaticResource TacticalBtn}" Height="28" Margin="0" Padding="13,0" BorderThickness="0" Content="MATCH MODE"/>
                            </StackPanel>
                        </Border>

                        <Border Background="{StaticResource PassBg}" BorderBrush="{StaticResource PassBorder}" BorderThickness="1" CornerRadius="2" Padding="11,6" Margin="0,0,7,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtPass" Text="PASS --" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="Bold" Foreground="{StaticResource PassText}"/>
                        </Border>
                        <Border Background="{StaticResource WarnBg}" BorderBrush="{StaticResource WarnBorder}" BorderThickness="1" CornerRadius="2" Padding="11,6" Margin="0,0,7,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtWarn" Text="WARN --" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="Bold" Foreground="{StaticResource WarnText}"/>
                        </Border>
                        <Border Background="{StaticResource FailBg}" BorderBrush="{StaticResource FailBorder}" BorderThickness="1" CornerRadius="2" Padding="11,6" Margin="0,0,14,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtFail" Text="FAIL --" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="Bold" Foreground="{StaticResource FailText}"/>
                        </Border>

                        <StackPanel VerticalAlignment="Center" MinWidth="74">
                            <TextBlock x:Name="TxtLatency" Text="SCAN -- ms" FontFamily="Cascadia Mono, Consolas" FontSize="10" Foreground="#778399"/>
                            <TextBlock x:Name="TxtClock" Text="--:--:--" FontFamily="Cascadia Mono, Consolas" FontSize="12" Foreground="#AEB8CA" Margin="0,2,0,0"/>
                        </StackPanel>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 1: 4-Bay Hardware Telemetry Rack -->
            <UniformGrid Grid.Row="1" Columns="4" Margin="0,0,-12,14">
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="01 // SILICON &amp; MICROCODE" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" FontWeight="Bold" Foreground="#778399"/>
                        <TextBlock x:Name="TxtBayCpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#E8ECF4" Margin="0,7,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                    </StackPanel>
                </Border>
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="02 // GRAPHICS &amp; PCIE" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" FontWeight="Bold" Foreground="#778399"/>
                        <TextBlock x:Name="TxtBayGpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#E8ECF4" Margin="0,7,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                    </StackPanel>
                </Border>
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="03 // DISPLAY ROUTING" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" FontWeight="Bold" Foreground="#778399"/>
                        <TextBlock x:Name="TxtBayDisp" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#E8ECF4" Margin="0,7,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                    </StackPanel>
                </Border>
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="04 // COREAUDIO WASAPI" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" FontWeight="Bold" Foreground="#778399"/>
                        <TextBlock x:Name="TxtBayAudio" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#E8ECF4" Margin="0,7,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
                    </StackPanel>
                </Border>
            </UniformGrid>

            <!-- ROW 2: Single-Row Divided Command Bar (Zero Orphan Line Wrapping) -->
            <Border Grid.Row="2" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,11" Margin="0,0,0,14">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnExportIntake" Style="{StaticResource AmberBtn}" Padding="15,0" Content="1. EXPORT INTAKE"/>
                        <Button x:Name="BtnLoadProfile" Style="{StaticResource TacticalBtn}" Content="2. LOAD PROFILE"/>
                        <Button x:Name="BtnDryRun" Style="{StaticResource TacticalBtn}" Content="PREVIEW (-WHATIF)"/>
                        <Button x:Name="BtnEnforce" Style="{StaticResource AmberBtn}" Padding="15,0" Margin="0,0,14,0" Content="3. APPLY BASELINE"/>

                        <Border Width="1" Height="22" Background="#273040" Margin="0,0,14,0" VerticalAlignment="Center"/>

                        <Button x:Name="BtnToggleBench" Style="{StaticResource TacticalBtn}" Padding="13,0" Content="POLL BENCH"/>
                        <Button x:Name="BtnToggleCs2" Style="{StaticResource TacticalBtn}" Padding="13,0" Margin="0" Content="CS2 PREFS"/>
                    </StackPanel>

                    <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                        <CheckBox x:Name="ChkFenceVoip" Style="{StaticResource DarkCheck}" Content="Fence Discord" IsChecked="True" Margin="0,0,14,0"/>
                        <CheckBox x:Name="ChkCloseBrowsers" Style="{StaticResource DarkCheck}" Content="Trim Browsers" IsChecked="False" Margin="0,0,14,0"/>

                        <Border Width="1" Height="22" Background="#273040" Margin="0,0,14,0" VerticalAlignment="Center"/>

                        <Button x:Name="BtnShortcut" Style="{StaticResource TacticalBtn}" Padding="12,0" Content="SHORTCUT"/>
                        <Button x:Name="BtnRollback" Style="{StaticResource TacticalBtn}" Padding="12,0" Margin="0" Content="ROLLBACK"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 3: First-Run Only Privacy & Anti-Cheat Notice Card (Persisted in ui-state.json) -->
            <Border x:Name="BannerTrust" Grid.Row="3" Visibility="Collapsed" Background="#101720" BorderBrush="#2E4460" BorderThickness="1" CornerRadius="2" Padding="18,14" Margin="0,0,0,14">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" Margin="0,0,18,0">
                        <TextBlock Text="PRIVACY &amp; ANTI-CHEAT NOTICE  //  READ-ONLY HARDWARE SPECS ONLY"
                                   FontFamily="Bahnschrift, Segoe UI" FontSize="12" FontWeight="Bold" Foreground="#9EC5F0" Margin="0,0,0,6"/>
                        <TextBlock TextWrapping="Wrap" FontSize="11.5" Foreground="#C8D3E4" LineHeight="18" Margin="0,0,0,4"
                                   Text="- No Personal Data or Steam Account Access: 1. EXPORT INTAKE runs locally and never uploads anything on its own. It never touches Steam login tokens, cookies, API keys, or inventory data, and strips Windows usernames, PC names, MAC addresses, and USB serials before saving. Open the JSON in Notepad to inspect every line before sharing."/>
                        <TextBlock TextWrapping="Wrap" FontSize="11.5" Foreground="#C8D3E4" LineHeight="18" Margin="0,0,0,4"
                                   Text="- FACEIT AC &amp; VAC Compliant (User-Mode Only): Uses standard Windows Ring-3 APIs with zero kernel .sys drivers, zero memory access or injection into cs2.exe, steam.exe, or FACEIT AC, and keeps Secure Boot, TPM 2.0, HVCI, and Kernel DMA Protection intact."/>
                        <TextBlock TextWrapping="Wrap" FontSize="11.5" Foreground="#98A6BD" LineHeight="18"
                                   Text="- Plain-Text &amp; Reversible: Every line of this script is human-readable plain text, PREVIEW (-WHATIF) makes zero changes, and ROLLBACK restores your pre-apply backup."/>
                    </StackPanel>

                    <StackPanel Grid.Column="1" VerticalAlignment="Center">
                        <Button x:Name="BtnDismissTrust" Style="{StaticResource AmberBtn}" Height="32" Padding="14,0" Margin="0,0,0,8" Content="GOT IT - DON'T SHOW AGAIN"/>
                        <Button x:Name="BtnInspectScript" Style="{StaticResource TacticalBtn}" Height="30" Padding="14,0" Margin="0" Content="INSPECT SCRIPT IN NOTEPAD"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 4: Inline Dark Confirmation Banner (Zero Light-Mode Win32 MessageBoxes) -->
            <Border x:Name="BannerConfirm" Grid.Row="4" Visibility="Collapsed" Background="#1A150C" BorderBrush="#9E7120" BorderThickness="1" CornerRadius="2" Padding="16,11" Margin="0,0,0,14">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="TxtConfirmPrompt" Grid.Column="0" Text="Confirm action?" FontSize="12" Foreground="#F2F5FA" VerticalAlignment="Center"/>
                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnConfirmYes" Style="{StaticResource AmberBtn}" Height="30" Padding="14,0" Content="CONFIRM"/>
                        <Button x:Name="BtnConfirmNo" Style="{StaticResource TacticalBtn}" Height="30" Padding="13,0" Margin="0" Content="CANCEL"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 5: Collapsible Async WM_INPUT Polling & Kinematics Verifier -->
            <Border x:Name="DrawerPollBench" Grid.Row="5" Visibility="Collapsed" Background="#101319" BorderBrush="#9E7120" BorderThickness="1" CornerRadius="2" Padding="16,14" Margin="0,0,0,14">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <Grid Grid.Row="0" Margin="0,0,0,12">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>

                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="WM_INPUT USB CADENCE VERIFIER" FontFamily="Bahnschrift, Segoe UI" FontWeight="Bold" FontSize="12.5" Foreground="#F3BA52" VerticalAlignment="Center"/>
                            <TextBlock x:Name="TxtBenchHeadline" Text="  |  Move mouse in smooth continuous circles during 3.0s capture" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#AEB8CA" VerticalAlignment="Center"/>
                        </StackPanel>

                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="TARGET" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,7,0"/>
                            <Button x:Name="BtnHz1000" Style="{StaticResource SegmentBtn}" Content="1000" Tag="1000"/>
                            <Button x:Name="BtnHz2000" Style="{StaticResource SegmentBtn}" Content="2000" Tag="2000"/>
                            <Button x:Name="BtnHz4000" Style="{StaticResource SegmentBtn}" Content="4000" Tag="4000"/>
                            <Button x:Name="BtnHz8000" Style="{StaticResource SegmentBtn}" Content="8000" Tag="8000" Margin="0,0,14,0"/>

                            <TextBlock Text="DPI" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,7,0"/>
                            <Button x:Name="BtnDpi400" Style="{StaticResource SegmentBtn}" Content="400" Tag="400"/>
                            <Button x:Name="BtnDpi800" Style="{StaticResource SegmentBtn}" Content="800" Tag="800"/>
                            <Button x:Name="BtnDpi1600" Style="{StaticResource SegmentBtn}" Content="1600" Tag="1600"/>
                            <Button x:Name="BtnDpi3200" Style="{StaticResource SegmentBtn}" Content="3200" Tag="3200" Margin="0,0,14,0"/>

                            <Button x:Name="BtnRunBench" Style="{StaticResource AmberBtn}" Height="30" Padding="15,0" Margin="0" Content="CAPTURE 3.0s"/>
                        </StackPanel>
                    </Grid>

                    <UniformGrid Grid.Row="1" Columns="4" Margin="0,0,-12,0">
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,12,0">
                            <StackPanel>
                                <TextBlock Text="SUSTAINED RATE" FontFamily="Bahnschrift, Segoe UI" FontSize="10" Foreground="#778399"/>
                                <TextBlock x:Name="TxtBenchHz" Text="-- Hz" FontFamily="Cascadia Mono, Consolas" FontSize="14" FontWeight="Bold" Foreground="#E8ECF4" Margin="0,5,0,0"/>
                            </StackPanel>
                        </Border>
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,12,0">
                            <StackPanel>
                                <TextBlock Text="TRUE CADENCE" FontFamily="Bahnschrift, Segoe UI" FontSize="10" Foreground="#778399"/>
                                <TextBlock x:Name="TxtBenchCadence" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="14" FontWeight="Bold" Foreground="#E8ECF4" Margin="0,5,0,0"/>
                            </StackPanel>
                        </Border>
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,12,0">
                            <StackPanel>
                                <TextBlock Text="PEAK HAND VELOCITY" FontFamily="Bahnschrift, Segoe UI" FontSize="10" Foreground="#778399"/>
                                <TextBlock x:Name="TxtBenchIps" Text="-- in/s" FontFamily="Cascadia Mono, Consolas" FontSize="14" FontWeight="Bold" Foreground="#E8ECF4" Margin="0,5,0,0"/>
                            </StackPanel>
                        </Border>
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,12,0">
                            <StackPanel>
                                <TextBlock Text="USB JITTER (STDDEV)" FontFamily="Bahnschrift, Segoe UI" FontSize="10" Foreground="#778399"/>
                                <TextBlock x:Name="TxtBenchJitter" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="14" FontWeight="Bold" Foreground="#E8ECF4" Margin="0,5,0,0"/>
                            </StackPanel>
                        </Border>
                    </UniformGrid>
                </Grid>
            </Border>

            <!-- ROW 6: Collapsible CS2 Crosshair & Sensitivity Calibration Strip -->
            <Border x:Name="DrawerCs2Tuner" Grid.Row="6" Visibility="Collapsed" Background="#12151D" BorderBrush="#354054" BorderThickness="1" CornerRadius="2" Padding="16,13" Margin="0,0,0,14">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock Text="CS2 WRITABLE PREFS //" FontFamily="Bahnschrift, Segoe UI" FontWeight="Bold" FontSize="12" Foreground="#E2A434" VerticalAlignment="Center" Margin="0,0,16,0"/>

                        <TextBlock Text="SENS" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="TxtCsSens" Style="{StaticResource DarkInput}" Width="58" Margin="0,0,14,0" Text="1.25"/>

                        <TextBlock Text="SIZE" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="TxtCsSize" Style="{StaticResource DarkInput}" Width="52" Margin="0,0,14,0" Text="2.0"/>

                        <TextBlock Text="GAP" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="TxtCsGap" Style="{StaticResource DarkInput}" Width="54" Margin="0,0,14,0" Text="-2.5"/>

                        <TextBlock Text="THICK" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="TxtCsThick" Style="{StaticResource DarkInput}" Width="52" Margin="0,0,14,0" Text="0.5"/>

                        <TextBlock Text="COLOR (1=Grn 2=Yel 4=Cyn)" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" Foreground="#778399" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <TextBox x:Name="TxtCsColor" Style="{StaticResource DarkInput}" Width="42" Margin="0,0,16,0" Text="1"/>

                        <CheckBox x:Name="ChkCsDot" Style="{StaticResource DarkCheck}" Content="Dot" Margin="0,0,14,0"/>
                        <CheckBox x:Name="ChkCsOutline" Style="{StaticResource DarkCheck}" Content="Outline"/>
                    </StackPanel>

                    <Button x:Name="BtnSaveCs2Prefs" Grid.Column="1" Style="{StaticResource AmberBtn}" Height="30" Margin="0" Padding="15,0" Content="SAVE PREFS.CFG"/>
                </Grid>
            </Border>

            <!-- ROW 7: Split Deck - Invariant Matrix (Left) & Execution Stream (Right) -->
            <Grid Grid.Row="7">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="2.18*"/>
                    <ColumnDefinition Width="16"/>
                    <ColumnDefinition Width="1.10*"/>
                </Grid.ColumnDefinitions>

                <!-- Left: Hardware & OS Invariant Matrix -->
                <Border Grid.Column="0" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <Border Grid.Row="0" Background="#0D1016" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="16,11">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>

                                <TextBlock Grid.Column="0" Text="HARDWARE &amp; OS INVARIANT MATRIX" FontFamily="Bahnschrift, Segoe UI" FontSize="11.5" FontWeight="Bold" Foreground="#B8C2D4" VerticalAlignment="Center" Margin="0,0,16,0"/>

                                <Grid Grid.Column="1">
                                    <TextBox x:Name="TxtFilter" Style="{StaticResource DarkInput}" Height="28" Padding="9,3"/>
                                    <TextBlock x:Name="TxtFilterHint" Text="Filter domain, invariant, or telemetry..." FontSize="11.5" Foreground="#566175" VerticalAlignment="Center" Margin="11,0,0,0" IsHitTestVisible="False"/>
                                </Grid>

                                <StackPanel Grid.Column="2" Orientation="Horizontal" Margin="14,0,0,0" VerticalAlignment="Center">
                                    <CheckBox x:Name="ChkIssuesOnly" Style="{StaticResource DarkCheck}" Content="Drift Only" Margin="0,0,14,0"/>
                                    <Button x:Name="BtnRefresh" Style="{StaticResource TacticalBtn}" Height="28" Margin="0" Padding="13,0" Content="RESCAN"/>
                                </StackPanel>
                            </Grid>
                        </Border>

                        <ListView x:Name="LvChecks" Grid.Row="1" Background="Transparent" BorderThickness="0" Foreground="#E8ECF4"
                                  ScrollViewer.HorizontalScrollBarVisibility="Auto"
                                  VirtualizingPanel.IsVirtualizing="True">
                            <ListView.ItemContainerStyle>
                                <Style TargetType="ListViewItem">
                                    <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
                                    <Setter Property="Padding" Value="8,8"/>
                                    <Setter Property="Background" Value="Transparent"/>
                                    <Setter Property="BorderBrush" Value="#1A202B"/>
                                    <Setter Property="BorderThickness" Value="0,0,0,1"/>
                                    <Setter Property="Template">
                                        <Setter.Value>
                                            <ControlTemplate TargetType="ListViewItem">
                                                <Border x:Name="RowBd"
                                                        Background="{TemplateBinding Background}"
                                                        BorderBrush="{TemplateBinding BorderBrush}"
                                                        BorderThickness="{TemplateBinding BorderThickness}"
                                                        Padding="{TemplateBinding Padding}">
                                                    <GridViewRowPresenter VerticalAlignment="Center"/>
                                                </Border>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="RowBd" Property="Background" Value="#151A24"/>
                                                    </Trigger>
                                                    <Trigger Property="IsSelected" Value="True">
                                                        <Setter TargetName="RowBd" Property="Background" Value="#1C2331"/>
                                                        <Setter TargetName="RowBd" Property="BorderBrush" Value="#E2A434"/>
                                                    </Trigger>
                                                </ControlTemplate.Triggers>
                                            </ControlTemplate>
                                        </Setter.Value>
                                    </Setter>
                                </Style>
                            </ListView.ItemContainerStyle>
                            <ListView.View>
                                <GridView>
                                    <GridViewColumn Header="STATE" Width="76">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <Border Style="{StaticResource StatusTagBorder}" Margin="4,0,6,0">
                                                    <TextBlock Text="{Binding Status}" Style="{StaticResource StatusTagText}"/>
                                                </Border>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                    <GridViewColumn Header="DOMAIN" Width="96">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <TextBlock Text="{Binding Domain}" FontFamily="Bahnschrift, Segoe UI" FontSize="11.5" FontWeight="SemiBold" Foreground="#95A3BA" VerticalAlignment="Center" Margin="4,0,8,0"/>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                    <GridViewColumn Header="SUBSYSTEM INVARIANT" Width="252">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <TextBlock Text="{Binding Check}" FontSize="12" FontWeight="SemiBold" Foreground="#E8ECF4" VerticalAlignment="Center" Margin="4,0,12,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Check}"/>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                    <GridViewColumn x:Name="ColDetail" Header="LIVE TELEMETRY &amp; VERIFICATION" Width="490">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <TextBlock Text="{Binding Detail}" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#AEB8CA" VerticalAlignment="Center" Margin="4,0,10,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Detail}"/>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                </GridView>
                            </ListView.View>
                        </ListView>

                        <!-- Bottom: Compact Selected Check Inspector Bar -->
                        <Border x:Name="BorderInspector" Grid.Row="2" Background="#0A0B0E" BorderBrush="#262D3B" BorderThickness="0,1,0,0" Padding="16,11">
                            <Grid>
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                </Grid.RowDefinitions>

                                <WrapPanel Grid.Row="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,0,6">
                                    <Border Width="2" Height="13" Background="#E2A434" VerticalAlignment="Center" Margin="0,0,8,0"/>
                                    <TextBlock Text="SELECTED CHECK INSPECTOR" FontFamily="Bahnschrift, Segoe UI" FontSize="10.5" FontWeight="Bold" Foreground="#E2A434" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                    <Border x:Name="BadgeInspectorStatus" CornerRadius="2" BorderThickness="1" Padding="7,2" MinWidth="46" Background="{StaticResource InfoBg}" BorderBrush="{StaticResource InfoBorder}" VerticalAlignment="Center" Margin="0,0,10,0">
                                        <TextBlock x:Name="TxtInspectorStatus" Text="INFO" FontFamily="Cascadia Mono, Consolas" FontSize="10" FontWeight="Bold" Foreground="{StaticResource InfoText}" HorizontalAlignment="Center"/>
                                    </Border>
                                    <TextBlock x:Name="TxtInspectorDomain" Text="DOMAIN" FontFamily="Bahnschrift, Segoe UI" FontSize="11" FontWeight="Bold" Foreground="#95A3BA" VerticalAlignment="Center"/>
                                    <TextBlock Text="  //  " FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#4E596D" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtInspectorCheck" Text="Select an invariant check row" FontSize="12" FontWeight="SemiBold" Foreground="#F2F5FA" VerticalAlignment="Center" TextWrapping="Wrap"/>
                                </WrapPanel>

                                <Grid Grid.Row="1" Margin="0,0,0,4">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="TELEMETRY" FontFamily="Bahnschrift, Segoe UI" FontSize="10" FontWeight="Bold" Foreground="#778399" Margin="0,2,0,0"/>
                                    <TextBlock x:Name="TxtInspectorDetail" Grid.Column="1" Text="--" FontFamily="Cascadia Mono, Consolas" FontSize="11.2" Foreground="#D4DCEB" TextWrapping="Wrap"/>
                                </Grid>

                                <Grid Grid.Row="2">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="FIX HINT" FontFamily="Bahnschrift, Segoe UI" FontSize="10" FontWeight="Bold" Foreground="#E2A434" Margin="0,2,0,0"/>
                                    <TextBlock x:Name="TxtInspectorFixHint" Grid.Column="1" Text="--" FontSize="11.5" Foreground="#AEB8CA" TextWrapping="Wrap"/>
                                </Grid>
                            </Grid>
                        </Border>
                    </Grid>
                </Border>

                <!-- Right: Live Execution Stream -->
                <Border Grid.Column="2" Background="#0D0F14" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <Border Grid.Row="0" Background="#0B0D12" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="16,11">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Text="EXECUTION STREAM" FontFamily="Bahnschrift, Segoe UI" FontSize="11.5" FontWeight="Bold" Foreground="#B8C2D4" VerticalAlignment="Center"/>
                                <StackPanel Grid.Column="1" Orientation="Horizontal">
                                    <Button x:Name="BtnCopyLog" Style="{StaticResource TacticalBtn}" Height="28" Padding="11,0" Content="COPY"/>
                                    <Button x:Name="BtnClearLog" Style="{StaticResource TacticalBtn}" Height="28" Margin="0" Padding="11,0" Content="CLEAR"/>
                                </StackPanel>
                            </Grid>
                        </Border>

                        <TextBox x:Name="TxtConsole" Grid.Row="1" Background="Transparent" Foreground="#BAC4D6"
                                 BorderThickness="0" Padding="14,12" FontFamily="Cascadia Mono, Consolas" FontSize="11"
                                 IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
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

    $ctrlNames = @(
        'ArmedTopRail', 'TxtBrandTitle', 'BadgeProfile', 'TxtProfileTag', 'BtnPrivacyToggle', 'BtnAdmin', 'TxtSubHeader',
        'BtnWorkSwitch', 'BtnMatchSwitch', 'TxtPass', 'TxtWarn', 'TxtFail', 'TxtLatency', 'TxtClock',
        'TxtBayCpu', 'TxtBayGpu', 'TxtBayDisp', 'TxtBayAudio',
        'BtnExportIntake', 'BtnLoadProfile', 'BtnDryRun', 'BtnEnforce', 'BtnToggleBench', 'BtnToggleCs2',
        'ChkFenceVoip', 'ChkCloseBrowsers', 'BtnShortcut', 'BtnRollback',
        'BannerTrust', 'BtnDismissTrust', 'BtnInspectScript',
        'BannerConfirm', 'TxtConfirmPrompt', 'BtnConfirmYes', 'BtnConfirmNo',
        'DrawerPollBench', 'TxtBenchHeadline', 'BtnHz1000', 'BtnHz2000', 'BtnHz4000', 'BtnHz8000',
        'BtnDpi400', 'BtnDpi800', 'BtnDpi1600', 'BtnDpi3200', 'BtnRunBench',
        'TxtBenchHz', 'TxtBenchCadence', 'TxtBenchIps', 'TxtBenchJitter',
        'DrawerCs2Tuner', 'TxtCsSens', 'TxtCsSize', 'TxtCsGap', 'TxtCsThick', 'TxtCsColor',
        'ChkCsDot', 'ChkCsOutline', 'BtnSaveCs2Prefs',
        'TxtFilter', 'TxtFilterHint', 'ChkIssuesOnly', 'BtnRefresh', 'LvChecks', 'ColDetail',
        'BorderInspector', 'BadgeInspectorStatus', 'TxtInspectorStatus', 'TxtInspectorDomain',
        'TxtInspectorCheck', 'TxtInspectorDetail', 'TxtInspectorFixHint',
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
        ActiveProfile  = Get-ActiveOrAutoHardslateProfile -ExplicitProfilePath $InitialProfilePath
        RunnerPath     = $CachedRunnerPath
        SelectedHz     = 2000
        SelectedDpi    = 1600
        PendingConfirm = $null
        LastChecks     = @()
    }

    $hzButtons  = @($ui['BtnHz1000'], $ui['BtnHz2000'], $ui['BtnHz4000'], $ui['BtnHz8000'])
    $dpiButtons = @($ui['BtnDpi400'], $ui['BtnDpi800'], $ui['BtnDpi1600'], $ui['BtnDpi3200'])

    $updateSegmentVisuals = {
        foreach ($b in $hzButtons) {
            if ([int]$b.Tag -eq [int]$state.SelectedHz) {
                $b.Background  = $win.Resources['AccentAmberBg']
                $b.Foreground  = $win.Resources['AccentAmberBright']
                $b.BorderBrush = $win.Resources['AccentAmberBorder']
            } else {
                $b.Background  = $win.Resources['BgCard']
                $b.Foreground  = $win.Resources['TextSecondary']
                $b.BorderBrush = $win.Resources['BorderSteel']
            }
        }
        foreach ($b in $dpiButtons) {
            if ([int]$b.Tag -eq [int]$state.SelectedDpi) {
                $b.Background  = $win.Resources['AccentAmberBg']
                $b.Foreground  = $win.Resources['AccentAmberBright']
                $b.BorderBrush = $win.Resources['AccentAmberBorder']
            } else {
                $b.Background  = $win.Resources['BgCard']
                $b.Foreground  = $win.Resources['TextSecondary']
                $b.BorderBrush = $win.Resources['BorderSteel']
            }
        }
    }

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
        param([string]$PromptText, [string]$ActionLabel, [scriptblock]$OnConfirm)
        $ui['TxtConfirmPrompt'].Text = $PromptText
        $ui['BtnConfirmYes'].Content = $ActionLabel
        $state.PendingConfirm = $OnConfirm
        $ui['BannerConfirm'].Visibility = 'Visible'
    }

    $hideConfirmBanner = {
        $state.PendingConfirm = $null
        $ui['BannerConfirm'].Visibility = 'Collapsed'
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
            Start-Process -FilePath $psExe -Verb RunAs -ArgumentList ("-STA -NoProfile -ExecutionPolicy Bypass -File `"{0}`"{1}" -f $state.RunnerPath, $profArg)
            $win.Close()
        } catch {
            Write-HardslateLiteLog -Level WARN -Message ("UAC elevation cancelled: {0}" -f $_.Exception.Message) -Sink $appendConsole
        }
    }

    $updateInspector = {
        $sel = $ui['LvChecks'].SelectedItem
        if ($null -eq $sel) {
            $ui['BadgeInspectorStatus'].Background  = $win.Resources['InfoBg']
            $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['InfoBorder']
            $ui['TxtInspectorStatus'].Foreground    = $win.Resources['InfoText']
            $ui['TxtInspectorStatus'].Text          = "INFO"
            if ($rows.Count -gt 0) {
                $ui['TxtInspectorDomain'].Text  = "FILTER"
                $ui['TxtInspectorCheck'].Text   = "No matching invariant rows"
                $ui['TxtInspectorDetail'].Text  = "Clear the search filter or uncheck Drift Only to inspect all hardware and OS invariants."
                $ui['TxtInspectorFixHint'].Text = "No remediation required."
            } else {
                $ui['TxtInspectorDomain'].Text  = "IDLE"
                $ui['TxtInspectorCheck'].Text   = "Select an invariant check row"
                $ui['TxtInspectorDetail'].Text  = "--"
                $ui['TxtInspectorFixHint'].Text = "--"
            }
            $ui['TxtInspectorFixHint'].Foreground = $win.Resources['TextSecondary']
            return
        }

        $rowIdx = $rows.IndexOf($sel)
        $rawCheck = if ($rowIdx -ge 0 -and $rowIdx -lt $state.LastChecks.Count) { $state.LastChecks[$rowIdx] } else { $sel }

        $st  = ([string]$sel.Status).Trim().ToUpperInvariant()
        $dom = [string]$sel.Domain
        $chk = [string]$sel.Check
        $det = [string]$sel.Detail

        $rowHint = [string](Get-SafeProp $sel 'FixHint' '')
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
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['PassBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['PassBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['PassText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['PassText']
            }
            'WARN' {
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['WarnBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['WarnBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['WarnText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['AccentAmberBright']
            }
            'FAIL' {
                $ui['BadgeInspectorStatus'].Background  = $win.Resources['FailBg']
                $ui['BadgeInspectorStatus'].BorderBrush = $win.Resources['FailBorder']
                $ui['TxtInspectorStatus'].Foreground    = $win.Resources['FailText']
                $ui['TxtInspectorFixHint'].Foreground   = $win.Resources['FailText']
            }
            default {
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
        $view.Refresh()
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
            $ui['BtnAdmin'].Content = "ADMIN ACTIVE"
            $ui['BtnAdmin'].IsEnabled = $false
            $ui['BtnAdmin'].Foreground = $win.Resources['PassText']
            $ui['BtnAdmin'].BorderBrush = $win.Resources['PassBorder']
        } else {
            $ui['BtnAdmin'].Content = "ELEVATE ADMIN"
            $ui['BtnAdmin'].IsEnabled = $true
        }
    }

    $runAuditToUi = {
        $snap = Invoke-HardslateLiteAudit -Profile $state.ActiveProfile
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
            $ui['TxtProfileTag'].Text = ("AUTO-SCAN // {0}" -f $snap.ArchClass)
            $ui['BadgeProfile'].BorderBrush = $win.Resources['BorderStrong']
            $ui['TxtProfileTag'].Foreground = $win.Resources['TextSecondary']
        } else {
            $ui['TxtProfileTag'].Text = ("PROFILE // {0}" -f $snap.Codename)
            $ui['BadgeProfile'].BorderBrush = $win.Resources['AccentAmber']
            $ui['TxtProfileTag'].Foreground = $win.Resources['AccentAmberBright']
        }

        if ($snap.MatchModeActive) {
            $ui['ArmedTopRail'].Background   = $win.Resources['AccentAmber']
            $ui['BtnMatchSwitch'].Background = $win.Resources['AccentAmberBg']
            $ui['BtnMatchSwitch'].Foreground = $win.Resources['AccentAmberBright']
            $ui['BtnWorkSwitch'].Background  = [Windows.Media.Brushes]::Transparent
            $ui['BtnWorkSwitch'].Foreground  = $win.Resources['TextMuted']
        } else {
            $ui['ArmedTopRail'].Background   = $win.Resources['BorderStrong']
            $ui['BtnWorkSwitch'].Background  = $win.Resources['BgCard']
            $ui['BtnWorkSwitch'].Foreground  = $win.Resources['TextPrimary']
            $ui['BtnMatchSwitch'].Background = [Windows.Media.Brushes]::Transparent
            $ui['BtnMatchSwitch'].Foreground = $win.Resources['TextMuted']
        }

        $state.LastChecks = @($snap.Checks)
        for ($i = 0; $i -lt $snap.Checks.Count; $i++) {
            $c = $snap.Checks[$i]
            $hintVal = Get-HardslateCheckFixHint -CheckRow $c
            if ($i -lt $rows.Count) {
                $rows[$i].Status = $c.Status
                $rows[$i].Domain = $c.Domain
                $rows[$i].Check  = $c.Check
                $rows[$i].Detail = $c.Detail
                Add-Member -InputObject $rows[$i] -MemberType NoteProperty -Name "FixHint" -Value $hintVal -Force
            } else {
                $item = New-Object HardslateLiteNative.AuditRowItem
                $item.Status = $c.Status
                $item.Domain = $c.Domain
                $item.Check  = $c.Check
                $item.Detail = $c.Detail
                Add-Member -InputObject $item -MemberType NoteProperty -Name "FixHint" -Value $hintVal -Force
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

    # Show Privacy & Anti-Cheat Notice Card on first run only (persisted in ui-state.json)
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

    # Responsive last-column auto-stretch on resize
    $ui['LvChecks'].Add_SizeChanged({
        try {
            $avail = $ui['LvChecks'].ActualWidth - 448
            if ($avail -gt 380) {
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
            $ui['TxtBenchHeadline'].Text = ("  |  CAPTURING... {0:0.0}s remaining  |  {1} packets  |  Keep swirling smoothly" -f $remSec, $pkts)
        } else {
            $benchTimer.Stop()
            $ui['BtnRunBench'].IsEnabled = $true
            $rep = [HardslateLiteNative.RawInputBenchInterop]::LastCompletedReport
            if ($null -ne $rep) {
                $ui['TxtBenchHeadline'].Text = ("  |  " + $rep.Headline)
                $ui['TxtBenchHz'].Text       = ("{0} Hz (pk {1})" -f $rep.SaturatedHz, $rep.PeakBurstHz)
                $ui['TxtBenchCadence'].Text  = ("{0} us" -f $rep.TrueCadenceUs)
                $ui['TxtBenchIps'].Text      = ("{0} in/s (req {1})" -f $rep.PeakHandSpeedIps, $rep.RequiredIps)
                $ui['TxtBenchJitter'].Text   = ("+/-{0} us" -f $rep.JitterStdDevUs)
                $lvl = if ($rep.Verdict -eq 'PASS') { 'OK' } else { 'WARN' }
                Write-HardslateLiteLog -Level $lvl -Message ("Poll Bench: " + $rep.Summary) -Sink $appendConsole
            }
        }
    })

    # Event Handlers
    $ui['TxtFilter'].Add_TextChanged({ & $refreshFilter })
    $ui['ChkIssuesOnly'].Add_Click({ & $refreshFilter })
    $ui['BtnRefresh'].Add_Click({ $null = & $runAuditToUi })
    $ui['BtnClearLog'].Add_Click({ $ui['TxtConsole'].Clear() })
    $ui['BtnCopyLog'].Add_Click({
        try { [System.Windows.Clipboard]::SetText($ui['TxtConsole'].Text) } catch {}
    })

    $ui['BtnConfirmNo'].Add_Click({ & $hideConfirmBanner })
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
        Write-HardslateLiteLog -Level INFO -Message "Privacy & Anti-Cheat notice dismissed (re-open anytime via SAFETY & PRIVACY)." -Sink $appendConsole
    })

    $ui['BtnInspectScript'].Add_Click({
        if (-not [string]::IsNullOrWhiteSpace($state.RunnerPath) -and [System.IO.File]::Exists($state.RunnerPath)) {
            try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $state.RunnerPath) } catch {}
        }
    })

    $ui['BtnAdmin'].Add_Click({ & $triggerAdminRelaunch })

    $ui['BtnExportIntake'].Add_Click({
        try {
            $res = Export-HardslateLiteIntake -LogSink $appendConsole
            $exportPath = $res.OutputPath
            $safeLabel = Format-HardslateSafeText -Text $exportPath
            Write-HardslateLiteLog -Level INFO -Message ("Share '{0}' to receive your HARDSLATE topology briefing and compiled profile JSON." -f $exportPath) -Sink $appendConsole
            & $showConfirmBanner ("Intake saved to '{0}' (read-only specs only; usernames, MACs & USB serials redacted). Inspect in Notepad before sharing?" -f $safeLabel) "OPEN IN NOTEPAD" {
                try { Start-Process -FilePath "notepad.exe" -ArgumentList ("`"{0}`"" -f $exportPath) } catch {}
            }.GetNewClosure()
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnLoadProfile'].Add_Click({
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = "Select Compiled HARDSLATE Hardware Profile JSON"
        $dlg.Filter = "HARDSLATE Profile (*.json)|*.json"
        $rootDir = Get-HardslateLiteRoot
        $profDir = [System.IO.Path]::Combine($rootDir, "profiles")
        if ([System.IO.Directory]::Exists($profDir)) { $dlg.InitialDirectory = $profDir }
        if ($dlg.ShowDialog() -eq $true) {
            try {
                $state.ActiveProfile = Import-HardslateLiteProfile -ProfilePath $dlg.FileName
                $usbCfg = Get-SafeProp $state.ActiveProfile 'usb'
                if ($null -ne $usbCfg) {
                    $state.SelectedHz  = [int](Get-SafeProp $usbCfg 'mousePollingTargetHz' 2000)
                    $state.SelectedDpi = [int](Get-SafeProp $usbCfg 'mouseDpi' 1600)
                    & $updateSegmentVisuals
                }
                Write-HardslateLiteLog -Level OK -Message ("Loaded profile '{0}' ({1})" -f (Get-SafeProp $state.ActiveProfile 'codename' 'CUSTOM'), $dlg.FileName) -Sink $appendConsole
                $null = & $runAuditToUi
            } catch {
                Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
            }
        }
    })

    $ui['BtnDryRun'].Add_Click({
        try {
            Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $true -LogSink $appendConsole
            $null = & $runAuditToUi
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnEnforce'].Add_Click({
        if (-not (Test-HardslateLiteAdmin)) {
            & $showConfirmBanner "Administrator privileges are required to apply baseline hardware and OS settings." "ELEVATE NOW" $triggerAdminRelaunch
            return
        }
        try {
            Invoke-HardslateLiteEnforce -Profile $state.ActiveProfile -WhatIf $false -LogSink $appendConsole
            $null = & $runAuditToUi
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnMatchSwitch'].Add_Click({
        try {
            Enter-HardslateMatchMode -Profile $state.ActiveProfile -WhatIf $false `
                -FenceVoip ([bool]$ui['ChkFenceVoip'].IsChecked) `
                -CloseBrowsers ([bool]$ui['ChkCloseBrowsers'].IsChecked) `
                -LogSink $appendConsole
            $null = & $runAuditToUi
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnWorkSwitch'].Add_Click({
        try {
            Exit-HardslateMatchMode -WhatIf $false -LogSink $appendConsole
            $null = & $runAuditToUi
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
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
                $ui['TxtBenchHeadline'].Text = ("  |  " + $rep.Headline)
                Write-HardslateLiteLog -Level WARN -Message $rep.Summary -Sink $appendConsole
            }
            return
        }
        $ui['BtnRunBench'].IsEnabled = $false
        $ui['TxtBenchHeadline'].Text = ("  |  CAPTURING 3.0s @ {0} Hz ({1} DPI) - Swirl mouse smoothly in circles..." -f $state.SelectedHz, $state.SelectedDpi)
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
        if (-not (Test-HardslateLiteAdmin)) {
            & $showConfirmBanner "Administrator privileges are required to restore pre-enforcement system settings." "ELEVATE NOW" $triggerAdminRelaunch
            return
        }
        & $showConfirmBanner "Restore pre-enforcement Windows registry, active power scheme, and original autoexec.cfg backup?" "CONFIRM ROLLBACK" {
            Restore-HardslatePreApplyBackup -LogSink $appendConsole
            $null = & $runAuditToUi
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
        Write-Host ("================ HARDSLATE LITE 8-BRANCH AUDIT ({0} ms | {1}) ================" -f $snap.ElapsedMs, $snap.Codename) -ForegroundColor Cyan
        foreach ($c in $snap.Checks) {
            $col = switch ($c.Status) { 'PASS' { 'Green' } 'WARN' { 'Yellow' } 'FAIL' { 'Red' } default { 'Gray' } }
            Write-Host ("[{0,-4}] [{1,-9}] {2,-36} | {3}" -f $c.Status, $c.Domain, $c.Check, $c.Detail) -ForegroundColor $col
        }
        Write-Host ("SUMMARY: PASS={0} | WARN={1} | FAIL={2} | INFO={3}" -f $snap.PassCount, $snap.WarnCount, $snap.FailCount, $snap.InfoCount) -ForegroundColor Cyan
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
        $extra = ""
        if (-not [string]::IsNullOrWhiteSpace($ProfilePath)) { $extra += (" -ProfilePath `"{0}`"" -f $ProfilePath) }
        if ($ValidateUi) {
            $out = & $psExe -STA -NoProfile -ExecutionPolicy Bypass -File $cachedRunner -ValidateUi $extra 2>&1
            $out | ForEach-Object { Write-Host $_ }
            if ($LASTEXITCODE -ne 0) { throw ("STA -ValidateUi exited with code {0}" -f $LASTEXITCODE) }
            return
        }
        Start-Process -FilePath $psExe -ArgumentList ("-STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"{0}`"{1}" -f $cachedRunner, $extra)
        return
    }

    Start-HardslateLiteWpfDeck -InitialProfilePath $ProfilePath -CachedRunnerPath $cachedRunner -ValidateUiOnly ([bool]$ValidateUi)
}
