# ============================================================================
# HARDSLATE LITE // MODULE 05: CARBON MATCH DECK WPF UI & ENTRY DISPATCHER
# Concept 2 Visual Language: Obsidian #0A0B0E | Gunmetal #101319 | Steel #262D3B
# CS2 Tactical Amber #E2A434 | Zero Neon Green Dots | 4K-to-720p Responsive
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

function Get-CarbonMatchDeckXaml {
    return @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="HARDSLATE // LITE - CS2 &amp; FACEIT HARDWARE RUNNER"
        Width="1240" Height="820" MinWidth="960" MinHeight="640"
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
        <SolidColorBrush x:Key="BgCard" Color="#131720"/>
        <SolidColorBrush x:Key="BorderSteel" Color="#262D3B"/>
        <SolidColorBrush x:Key="BorderStrong" Color="#343E52"/>
        <SolidColorBrush x:Key="AccentAmber" Color="#E2A434"/>
        <SolidColorBrush x:Key="AccentAmberBg" Color="#261D0D"/>
        <SolidColorBrush x:Key="TextPrimary" Color="#E6EAF2"/>
        <SolidColorBrush x:Key="TextSecondary" Color="#AAB4C6"/>
        <SolidColorBrush x:Key="TextMuted" Color="#727D92"/>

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

        <Style TargetType="Button" x:Key="TacticalBtn">
            <Setter Property="Background" Value="#161B24"/>
            <Setter Property="Foreground" Value="#E6EAF2"/>
            <Setter Property="BorderBrush" Value="#2F384A"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Padding" Value="13,7"/>
            <Setter Property="Margin" Value="0,0,7,0"/>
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

        <Style TargetType="Border" x:Key="RackBay">
            <Setter Property="Background" Value="#101319"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="2"/>
            <Setter Property="Padding" Value="12,9"/>
            <Setter Property="Margin" Value="0,0,8,0"/>
        </Style>

        <Style TargetType="GridViewColumnHeader">
            <Setter Property="Background" Value="#0E1117"/>
            <Setter Property="Foreground" Value="#7A869C"/>
            <Setter Property="FontFamily" Value="Bahnschrift, Segoe UI"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="10.5"/>
            <Setter Property="Padding" Value="9,6"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="BorderBrush" Value="#262D3B"/>
            <Setter Property="BorderThickness" Value="0,0,0,1"/>
        </Style>

        <Style TargetType="Border" x:Key="StatusTagBorder">
            <Setter Property="CornerRadius" Value="1"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="7,2"/>
            <Setter Property="MinWidth" Value="46"/>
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

        <!-- 2px Anodized Armed Rail -->
        <Border x:Name="ArmedTopRail" Grid.Row="0" Background="#2B3342"/>

        <Grid Grid.Row="1" Margin="14,12,14,14">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
            </Grid.RowDefinitions>

            <!-- ROW 0: Forged Carbon Command Header -->
            <Border Grid.Row="0" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="14,10" Margin="0,0,0,9">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" VerticalAlignment="Center">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Border Width="3" Height="18" Background="#E2A434" Margin="0,0,9,0"/>
                            <TextBlock Text="HARDSLATE" FontFamily="Bahnschrift, Segoe UI" FontSize="19" FontWeight="Bold" Foreground="#F0F3F8"/>
                            <TextBlock Text=" // LITE" FontFamily="Bahnschrift, Segoe UI" FontSize="19" FontWeight="SemiBold" Foreground="#E2A434"/>
                            <Border x:Name="BadgeProfile" Background="#151922" BorderBrush="#2F384A" BorderThickness="1" CornerRadius="2" Padding="8,2" Margin="12,0,0,0" VerticalAlignment="Center">
                                <TextBlock x:Name="TxtProfileTag" Text="PROFILE: LIVE AUTO-SCAN" FontFamily="Cascadia Mono, Consolas" FontSize="10.5" FontWeight="SemiBold" Foreground="#AAB4C6"/>
                            </Border>
                            <Button x:Name="BtnAdmin" Style="{StaticResource TacticalBtn}" Padding="9,3" Margin="8,0,0,0" Content="ELEVATE ADMIN"/>
                        </StackPanel>
                        <TextBlock x:Name="TxtSubHeader"
                                   Text="Single-OS Formula-1 CS2 &amp; FACEIT Hardware Runner  |  100% Ring-3 User-Mode  |  Zero Runtime Tokens"
                                   FontSize="11.5" Foreground="#7A869C" Margin="12,3,0,0"/>
                    </StackPanel>

                    <!-- Dual-Position WORK | MATCH Switch + Rectangular Tally -->
                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Background="#0B0D12" BorderBrush="#2F384A" BorderThickness="1" CornerRadius="2" Padding="2" Margin="0,0,12,0" VerticalAlignment="Center">
                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnWorkSwitch" Style="{StaticResource TacticalBtn}" Margin="0" Padding="11,5" BorderThickness="0" Content="WORK DESK"/>
                                <Button x:Name="BtnMatchSwitch" Style="{StaticResource TacticalBtn}" Margin="0" Padding="11,5" BorderThickness="0" Content="MATCH ARMED"/>
                            </StackPanel>
                        </Border>

                        <Border Background="{StaticResource PassBg}" BorderBrush="{StaticResource PassBorder}" BorderThickness="1" CornerRadius="2" Padding="9,4" Margin="0,0,5,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtPass" Text="PASS --" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="Bold" Foreground="{StaticResource PassText}"/>
                        </Border>
                        <Border Background="{StaticResource WarnBg}" BorderBrush="{StaticResource WarnBorder}" BorderThickness="1" CornerRadius="2" Padding="9,4" Margin="0,0,5,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtWarn" Text="WARN --" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="Bold" Foreground="{StaticResource WarnText}"/>
                        </Border>
                        <Border Background="{StaticResource FailBg}" BorderBrush="{StaticResource FailBorder}" BorderThickness="1" CornerRadius="2" Padding="9,4" Margin="0,0,10,0" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtFail" Text="FAIL --" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="Bold" Foreground="{StaticResource FailText}"/>
                        </Border>

                        <StackPanel VerticalAlignment="Center" MinWidth="68">
                            <TextBlock x:Name="TxtLatency" Text="SCAN -- ms" FontFamily="Cascadia Mono, Consolas" FontSize="9.5" Foreground="#727D92"/>
                            <TextBlock x:Name="TxtClock" Text="--:--:--" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#AAB4C6"/>
                        </StackPanel>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 1: 4-Bay Hardware Telemetry Rack -->
            <UniformGrid Grid.Row="1" Columns="4" Margin="0,0,-8,9">
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="01 // SILICON &amp; MICROCODE" FontFamily="Bahnschrift, Segoe UI" FontSize="10" FontWeight="Bold" Foreground="#727D92"/>
                        <TextBlock x:Name="TxtBayCpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="SemiBold" Foreground="#E6EAF2" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                    </StackPanel>
                </Border>
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="02 // GRAPHICS &amp; PCIE" FontFamily="Bahnschrift, Segoe UI" FontSize="10" FontWeight="Bold" Foreground="#727D92"/>
                        <TextBlock x:Name="TxtBayGpu" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="SemiBold" Foreground="#E6EAF2" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                    </StackPanel>
                </Border>
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="03 // DISPLAY ROUTING" FontFamily="Bahnschrift, Segoe UI" FontSize="10" FontWeight="Bold" Foreground="#727D92"/>
                        <TextBlock x:Name="TxtBayDisp" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="SemiBold" Foreground="#E6EAF2" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                    </StackPanel>
                </Border>
                <Border Style="{StaticResource RackBay}">
                    <StackPanel>
                        <TextBlock Text="04 // COREAUDIO WASAPI" FontFamily="Bahnschrift, Segoe UI" FontSize="10" FontWeight="Bold" Foreground="#727D92"/>
                        <TextBlock x:Name="TxtBayAudio" Text="Scanning..." FontFamily="Cascadia Mono, Consolas" FontSize="11.5" FontWeight="SemiBold" Foreground="#E6EAF2" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
                    </StackPanel>
                </Border>
            </UniformGrid>

            <!-- ROW 2: 3-Step Friend Workflow & Tactical Controls -->
            <Border Grid.Row="2" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2" Padding="10,8" Margin="0,0,0,9">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <WrapPanel Grid.Column="0" VerticalAlignment="Center">
                        <Button x:Name="BtnExportIntake" Style="{StaticResource AmberBtn}" Content="1. EXPORT INTAKE JSON"/>
                        <Button x:Name="BtnLoadProfile" Style="{StaticResource TacticalBtn}" Content="2. LOAD PROFILE JSON"/>
                        <Button x:Name="BtnDryRun" Style="{StaticResource TacticalBtn}" Content="DRY-RUN (-WHATIF)"/>
                        <Button x:Name="BtnEnforce" Style="{StaticResource AmberBtn}" Content="3. ENFORCE BASELINE"/>
                        <Button x:Name="BtnToggleBench" Style="{StaticResource TacticalBtn}" Content="POLL RATE BENCH"/>
                        <Button x:Name="BtnToggleCs2" Style="{StaticResource TacticalBtn}" Content="CS2 CROSSHAIR &amp; SENS"/>
                    </WrapPanel>

                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <CheckBox x:Name="ChkFenceVoip" Content="Fence Discord" IsChecked="True" Foreground="#AAB4C6" FontSize="11" VerticalAlignment="Center" Margin="0,0,10,0"/>
                        <CheckBox x:Name="ChkCloseBrowsers" Content="Trim Browsers" IsChecked="False" Foreground="#AAB4C6" FontSize="11" VerticalAlignment="Center" Margin="0,0,10,0"/>
                        <Button x:Name="BtnShortcut" Style="{StaticResource TacticalBtn}" Padding="10,6" Content="SHORTCUT"/>
                        <Button x:Name="BtnRollback" Style="{StaticResource TacticalBtn}" Padding="10,6" Margin="0" Content="ROLLBACK"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ROW 3: Collapsible WM_INPUT Conservation-of-Time Polling & Kinematics Verifier -->
            <Border x:Name="DrawerPollBench" Grid.Row="3" Visibility="Collapsed" Background="#101319" BorderBrush="#9E7120" BorderThickness="1" CornerRadius="2" Padding="12,10" Margin="0,0,0,9">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <Grid Grid.Row="0" Margin="0,0,0,8">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="WM_INPUT USB HID CADENCE &amp; KINEMATICS VERIFIER" FontFamily="Bahnschrift, Segoe UI" FontWeight="Bold" FontSize="12" Foreground="#F3BA52"/>
                            <TextBlock x:Name="TxtBenchHeadline" Text="  |  Move mouse in smooth continuous circles for 3.0s" FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#AAB4C6" VerticalAlignment="Center"/>
                        </StackPanel>
                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="TARGET" FontSize="10" Foreground="#727D92" VerticalAlignment="Center" Margin="0,0,5,0"/>
                            <ComboBox x:Name="CmbTargetHz" Width="105" Height="24" FontSize="11" SelectedIndex="1" Margin="0,0,10,0">
                                <ComboBoxItem Content="1000 Hz" Tag="1000"/>
                                <ComboBoxItem Content="2000 Hz" Tag="2000"/>
                                <ComboBoxItem Content="4000 Hz" Tag="4000"/>
                                <ComboBoxItem Content="8000 Hz" Tag="8000"/>
                            </ComboBox>
                            <TextBlock Text="DPI" FontSize="10" Foreground="#727D92" VerticalAlignment="Center" Margin="0,0,5,0"/>
                            <ComboBox x:Name="CmbMouseDpi" Width="82" Height="24" FontSize="11" SelectedIndex="2" Margin="0,0,10,0">
                                <ComboBoxItem Content="400" Tag="400"/>
                                <ComboBoxItem Content="800" Tag="800"/>
                                <ComboBoxItem Content="1600" Tag="1600"/>
                                <ComboBoxItem Content="3200" Tag="3200"/>
                            </ComboBox>
                            <Button x:Name="BtnRunBench" Style="{StaticResource AmberBtn}" Padding="12,4" Content="CAPTURE 3.0s"/>
                        </StackPanel>
                    </Grid>

                    <UniformGrid Grid.Row="1" Columns="4" Margin="0,0,-8,0">
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" Padding="10,6" Margin="0,0,8,0">
                            <StackPanel>
                                <TextBlock Text="SUSTAINED RATE" FontSize="9.5" Foreground="#727D92"/>
                                <TextBlock x:Name="TxtBenchHz" Text="-- Hz" FontFamily="Cascadia Mono, Consolas" FontSize="13" FontWeight="Bold" Foreground="#E6EAF2"/>
                            </StackPanel>
                        </Border>
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" Padding="10,6" Margin="0,0,8,0">
                            <StackPanel>
                                <TextBlock Text="TRUE CADENCE" FontSize="9.5" Foreground="#727D92"/>
                                <TextBlock x:Name="TxtBenchCadence" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="13" FontWeight="Bold" Foreground="#E6EAF2"/>
                            </StackPanel>
                        </Border>
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" Padding="10,6" Margin="0,0,8,0">
                            <StackPanel>
                                <TextBlock Text="PEAK HAND VELOCITY" FontSize="9.5" Foreground="#727D92"/>
                                <TextBlock x:Name="TxtBenchIps" Text="-- in/s" FontFamily="Cascadia Mono, Consolas" FontSize="13" FontWeight="Bold" Foreground="#E6EAF2"/>
                            </StackPanel>
                        </Border>
                        <Border Background="#0C0E13" BorderBrush="#262D3B" BorderThickness="1" Padding="10,6" Margin="0,0,8,0">
                            <StackPanel>
                                <TextBlock Text="USB JITTER (STDDEV)" FontSize="9.5" Foreground="#727D92"/>
                                <TextBlock x:Name="TxtBenchJitter" Text="-- us" FontFamily="Cascadia Mono, Consolas" FontSize="13" FontWeight="Bold" Foreground="#E6EAF2"/>
                            </StackPanel>
                        </Border>
                    </UniformGrid>
                </Grid>
            </Border>

            <!-- ROW 4: Collapsible Dark-Stone CS2 Crosshair & Sensitivity Calibration Strip -->
            <Border x:Name="DrawerCs2Tuner" Grid.Row="4" Visibility="Collapsed" Background="#12141B" BorderBrush="#343E52" BorderThickness="1" CornerRadius="2" Padding="12,9" Margin="0,0,0,9">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <WrapPanel Grid.Column="0" VerticalAlignment="Center">
                        <TextBlock Text="CS2 WRITABLE PREFS //" FontFamily="Bahnschrift, Segoe UI" FontWeight="Bold" FontSize="11.5" Foreground="#E2A434" VerticalAlignment="Center" Margin="0,0,12,0"/>
                        <TextBlock Text="SENS" FontSize="10" Foreground="#727D92" VerticalAlignment="Center" Margin="0,0,4,0"/>
                        <TextBox x:Name="TxtCsSens" Width="48" Height="23" Background="#0A0B0E" Foreground="#E6EAF2" BorderBrush="#2F384A" Padding="4,2" Margin="0,0,10,0" Text="1.25"/>
                        <TextBlock Text="SIZE" FontSize="10" Foreground="#727D92" VerticalAlignment="Center" Margin="0,0,4,0"/>
                        <TextBox x:Name="TxtCsSize" Width="42" Height="23" Background="#0A0B0E" Foreground="#E6EAF2" BorderBrush="#2F384A" Padding="4,2" Margin="0,0,10,0" Text="2.0"/>
                        <TextBlock Text="GAP" FontSize="10" Foreground="#727D92" VerticalAlignment="Center" Margin="0,0,4,0"/>
                        <TextBox x:Name="TxtCsGap" Width="44" Height="23" Background="#0A0B0E" Foreground="#E6EAF2" BorderBrush="#2F384A" Padding="4,2" Margin="0,0,10,0" Text="-2.5"/>
                        <TextBlock Text="THICK" FontSize="10" Foreground="#727D92" VerticalAlignment="Center" Margin="0,0,4,0"/>
                        <TextBox x:Name="TxtCsThick" Width="42" Height="23" Background="#0A0B0E" Foreground="#E6EAF2" BorderBrush="#2F384A" Padding="4,2" Margin="0,0,10,0" Text="0.5"/>
                        <TextBlock Text="COLOR (1=Grn 2=Yel 4=Cyn)" FontSize="10" Foreground="#727D92" VerticalAlignment="Center" Margin="0,0,4,0"/>
                        <TextBox x:Name="TxtCsColor" Width="34" Height="23" Background="#0A0B0E" Foreground="#E6EAF2" BorderBrush="#2F384A" Padding="4,2" Margin="0,0,10,0" Text="1"/>
                        <CheckBox x:Name="ChkCsDot" Content="Dot" Foreground="#AAB4C6" FontSize="11" VerticalAlignment="Center" Margin="0,0,8,0"/>
                        <CheckBox x:Name="ChkCsOutline" Content="Outline" Foreground="#AAB4C6" FontSize="11" VerticalAlignment="Center"/>
                    </WrapPanel>
                    <Button x:Name="BtnSaveCs2Prefs" Grid.Column="1" Style="{StaticResource AmberBtn}" Margin="0" Padding="12,5" Content="SAVE PREFS.CFG"/>
                </Grid>
            </Border>

            <!-- ROW 5: Split Deck - 8-Branch Audit Matrix (Left) & Execution Stream (Right) -->
            <Grid Grid.Row="5">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="2.15*"/>
                    <ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="1.15*"/>
                </Grid.ColumnDefinitions>

                <!-- Left: 8-Branch Subsystem Matrix -->
                <Border Grid.Column="0" Background="#101319" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <Border Grid.Row="0" Background="#0D1016" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="10,7">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="8-BRANCH HARDWARE &amp; OS INVARIANT MATRIX" FontFamily="Bahnschrift, Segoe UI" FontSize="11" FontWeight="Bold" Foreground="#AAB4C6" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                <TextBox x:Name="TxtFilter" Grid.Column="1" Height="23" Background="#090B0E" Foreground="#E6EAF2" BorderBrush="#262D3B" Padding="6,2" FontSize="11" VerticalContentAlignment="Center"/>
                                <StackPanel Grid.Column="2" Orientation="Horizontal" Margin="8,0,0,0">
                                    <CheckBox x:Name="ChkIssuesOnly" Content="Drift Only" Foreground="#AAB4C6" FontSize="11" VerticalAlignment="Center" Margin="0,0,8,0"/>
                                    <Button x:Name="BtnRefresh" Style="{StaticResource TacticalBtn}" Margin="0" Padding="10,4" Content="RESCAN"/>
                                </StackPanel>
                            </Grid>
                        </Border>

                        <ListView x:Name="LvChecks" Grid.Row="1" Background="Transparent" BorderThickness="0" Foreground="#E6EAF2"
                                  ScrollViewer.HorizontalScrollBarVisibility="Auto"
                                  VirtualizingPanel.IsVirtualizing="True">
                            <ListView.ItemContainerStyle>
                                <Style TargetType="ListViewItem">
                                    <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
                                    <Setter Property="Padding" Value="4,4"/>
                                    <Setter Property="Background" Value="Transparent"/>
                                    <Setter Property="BorderBrush" Value="#191E28"/>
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
                                    <GridViewColumn Header="STATE" Width="68">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <Border Style="{StaticResource StatusTagBorder}">
                                                    <TextBlock Text="{Binding Status}" Style="{StaticResource StatusTagText}"/>
                                                </Border>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                    <GridViewColumn Header="DOMAIN" Width="88">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <TextBlock Text="{Binding Domain}" FontFamily="Bahnschrift, Segoe UI" FontSize="11" FontWeight="SemiBold" Foreground="#93A1B8" VerticalAlignment="Center"/>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                    <GridViewColumn Header="SUBSYSTEM INVARIANT" Width="240">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <TextBlock Text="{Binding Check}" FontSize="11.5" FontWeight="SemiBold" Foreground="#E6EAF2" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                    <GridViewColumn Header="LIVE TELEMETRY &amp; VERIFICATION" Width="480">
                                        <GridViewColumn.CellTemplate>
                                            <DataTemplate>
                                                <TextBlock Text="{Binding Detail}" FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#AAB4C6" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" ToolTip="{Binding Detail}"/>
                                            </DataTemplate>
                                        </GridViewColumn.CellTemplate>
                                    </GridViewColumn>
                                </GridView>
                            </ListView.View>
                        </ListView>
                    </Grid>
                </Border>

                <!-- Right: Live Execution Stream -->
                <Border Grid.Column="2" Background="#0D0F14" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="2">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <Border Grid.Row="0" Background="#0B0D12" BorderBrush="#262D3B" BorderThickness="0,0,0,1" Padding="10,7">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Text="EXECUTION STREAM" FontFamily="Bahnschrift, Segoe UI" FontSize="11" FontWeight="Bold" Foreground="#AAB4C6" VerticalAlignment="Center"/>
                                <StackPanel Grid.Column="1" Orientation="Horizontal">
                                    <Button x:Name="BtnCopyLog" Style="{StaticResource TacticalBtn}" Padding="8,3" Content="COPY"/>
                                    <Button x:Name="BtnClearLog" Style="{StaticResource TacticalBtn}" Margin="0" Padding="8,3" Content="CLEAR"/>
                                </StackPanel>
                            </Grid>
                        </Border>

                        <TextBox x:Name="TxtConsole" Grid.Row="1" Background="Transparent" Foreground="#B8C2D4"
                                 BorderThickness="0" Padding="9,7" FontFamily="Cascadia Mono, Consolas" FontSize="10.5"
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

    [xml]$xamlXml = Get-CarbonMatchDeckXaml
    $reader = New-Object System.Xml.XmlNodeReader($xamlXml)
    $win = [Windows.Markup.XamlReader]::Load($reader)

    # Bind Controls
    $ctrlNames = @(
        'ArmedTopRail', 'BadgeProfile', 'TxtProfileTag', 'BtnAdmin', 'TxtSubHeader',
        'BtnWorkSwitch', 'BtnMatchSwitch', 'TxtPass', 'TxtWarn', 'TxtFail', 'TxtLatency', 'TxtClock',
        'TxtBayCpu', 'TxtBayGpu', 'TxtBayDisp', 'TxtBayAudio',
        'BtnExportIntake', 'BtnLoadProfile', 'BtnDryRun', 'BtnEnforce', 'BtnToggleBench', 'BtnToggleCs2',
        'ChkFenceVoip', 'ChkCloseBrowsers', 'BtnShortcut', 'BtnRollback',
        'DrawerPollBench', 'TxtBenchHeadline', 'CmbTargetHz', 'CmbMouseDpi', 'BtnRunBench',
        'TxtBenchHz', 'TxtBenchCadence', 'TxtBenchIps', 'TxtBenchJitter',
        'DrawerCs2Tuner', 'TxtCsSens', 'TxtCsSize', 'TxtCsGap', 'TxtCsThick', 'TxtCsColor',
        'ChkCsDot', 'ChkCsOutline', 'BtnSaveCs2Prefs',
        'TxtFilter', 'ChkIssuesOnly', 'BtnRefresh', 'LvChecks',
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
        ActiveProfile = Get-ActiveOrAutoHardslateProfile -ExplicitProfilePath $InitialProfilePath
        RunnerPath    = $CachedRunnerPath
    }

    $appendConsole = {
        param([string]$ts, [string]$lvl, [string]$msg)
        $line = "{0} [{1}] {2}`r`n" -f $ts, $lvl, $msg
        $ui['TxtConsole'].AppendText($line)
        $ui['TxtConsole'].ScrollToEnd()
    }

    $refreshFilter = {
        $q = ([string]$ui['TxtFilter'].Text).Trim()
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
            $ui['TxtProfileTag'].Text = ("AUTO-SCAN ({0})" -f $snap.ArchClass)
            $ui['BadgeProfile'].BorderBrush = $win.Resources['BorderStrong']
            $ui['TxtProfileTag'].Foreground = $win.Resources['TextSecondary']
        } else {
            $ui['TxtProfileTag'].Text = ("LOCKED: {0}" -f $snap.Codename)
            $ui['BadgeProfile'].BorderBrush = $win.Resources['AccentAmber']
            $ui['TxtProfileTag'].Foreground = $win.Resources['AccentAmber']
        }

        if ($snap.MatchModeActive) {
            $ui['ArmedTopRail'].Background = $win.Resources['AccentAmber']
            $ui['BtnMatchSwitch'].Background = $win.Resources['AccentAmberBg']
            $ui['BtnMatchSwitch'].Foreground = $win.Resources['AccentAmber']
            $ui['BtnWorkSwitch'].Background = [Windows.Media.Brushes]::Transparent
            $ui['BtnWorkSwitch'].Foreground = $win.Resources['TextMuted']
        } else {
            $ui['ArmedTopRail'].Background = $win.Resources['BorderStrong']
            $ui['BtnWorkSwitch'].Background = $win.Resources['BgCard']
            $ui['BtnWorkSwitch'].Foreground = $win.Resources['TextPrimary']
            $ui['BtnMatchSwitch'].Background = [Windows.Media.Brushes]::Transparent
            $ui['BtnMatchSwitch'].Foreground = $win.Resources['TextMuted']
        }

        # Sync observable rows in-place
        for ($i = 0; $i -lt $snap.Checks.Count; $i++) {
            $c = $snap.Checks[$i]
            if ($i -lt $rows.Count) {
                $rows[$i].Status = $c.Status
                $rows[$i].Domain = $c.Domain
                $rows[$i].Check  = $c.Check
                $rows[$i].Detail = $c.Detail
            } else {
                $item = New-Object HardslateLiteNative.AuditRowItem
                $item.Status = $c.Status
                $item.Domain = $c.Domain
                $item.Check  = $c.Check
                $item.Detail = $c.Detail
                $rows.Add($item)
            }
        }
        while ($rows.Count -gt $snap.Checks.Count) {
            $rows.RemoveAt($rows.Count - 1)
        }
        & $refreshFilter
        return $snap
    }

    & $updateAdminBadge
    $initialSnap = & $runAuditToUi

    # Populate CS2 Prefs Strip
    $csSnap = Get-HardslateCs2PrefsSnapshot
    $ui['TxtCsSens'].Text      = $csSnap.Sensitivity
    $ui['TxtCsSize'].Text      = $csSnap.Size
    $ui['TxtCsGap'].Text       = $csSnap.Gap
    $ui['TxtCsThick'].Text     = $csSnap.Thickness
    $ui['TxtCsColor'].Text     = $csSnap.Color
    $ui['ChkCsDot'].IsChecked  = ($csSnap.Dot -eq '1')
    $ui['ChkCsOutline'].IsChecked = ($csSnap.Outline -eq '1')

    if ($ValidateUiOnly) {
        Write-Host ("VALIDATE_UI_OK: Checks={0} Pass={1} Warn={2} Fail={3} Info={4} Arch={5} ElapsedMs={6}" -f `
            $initialSnap.Checks.Count, $initialSnap.PassCount, $initialSnap.WarnCount, $initialSnap.FailCount, $initialSnap.InfoCount, $initialSnap.ArchClass, $initialSnap.ElapsedMs)
        return
    }

    Write-HardslateLiteLog -Level OK -Message ("HARDSLATE Lite v{0} ready ({1} checks in {2} ms)." -f $script:HardslateLiteVersion, $initialSnap.Checks.Count, $initialSnap.ElapsedMs) -Sink $appendConsole

    # Wire Event Handlers
    $ui['TxtFilter'].Add_TextChanged({ & $refreshFilter })
    $ui['ChkIssuesOnly'].Add_Click({ & $refreshFilter })
    $ui['BtnRefresh'].Add_Click({ $null = & $runAuditToUi })
    $ui['BtnClearLog'].Add_Click({ $ui['TxtConsole'].Clear() })
    $ui['BtnCopyLog'].Add_Click({
        try { [System.Windows.Clipboard]::SetText($ui['TxtConsole'].Text) } catch {}
    })

    $ui['BtnAdmin'].Add_Click({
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
    })

    $ui['BtnExportIntake'].Add_Click({
        try {
            $res = Export-HardslateLiteIntake -LogSink $appendConsole
            Write-HardslateLiteLog -Level INFO -Message ("Send '{0}' to Carbon for your Physical USB Port & BIOS Briefing + compiled profile." -f $res.OutputPath) -Sink $appendConsole
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        }
    })

    $ui['BtnLoadProfile'].Add_Click({
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = "Select Compiled HARDSLATE Lite Hardware Profile JSON"
        $dlg.Filter = "HARDSLATE Profile (*.json)|*.json"
        $rootDir = Get-HardslateLiteRoot
        $profDir = [System.IO.Path]::Combine($rootDir, "profiles")
        if ([System.IO.Directory]::Exists($profDir)) { $dlg.InitialDirectory = $profDir }
        if ($dlg.ShowDialog() -eq $true) {
            try {
                $state.ActiveProfile = Import-HardslateLiteProfile -ProfilePath $dlg.FileName
                $usbCfg = Get-SafeProp $state.ActiveProfile 'usb'
                $hz = [string](Get-SafeProp $usbCfg 'mousePollingTargetHz' '2000')
                $dpi = [string](Get-SafeProp $usbCfg 'mouseDpi' '1600')
                foreach ($item in $ui['CmbTargetHz'].Items) { if ([string]$item.Tag -eq $hz) { $ui['CmbTargetHz'].SelectedItem = $item } }
                foreach ($item in $ui['CmbMouseDpi'].Items) { if ([string]$item.Tag -eq $dpi) { $ui['CmbMouseDpi'].SelectedItem = $item } }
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
        $selHzItem  = $ui['CmbTargetHz'].SelectedItem
        $selDpiItem = $ui['CmbMouseDpi'].SelectedItem
        $targetHz = if ($null -ne $selHzItem) { [int]$selHzItem.Tag } else { 2000 }
        $mouseDpi = if ($null -ne $selDpiItem) { [int]$selDpiItem.Tag } else { 1600 }

        $ui['BtnRunBench'].IsEnabled = $false
        $ui['TxtBenchHeadline'].Text = ("  |  CAPTURING 3.0s @ {0} Hz ({1} DPI) - SWIPE IN CONTINUOUS CIRCLES NOW..." -f $targetHz, $mouseDpi)
        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Background)

        try {
            $rep = [HardslateLiteNative.RawInputBenchInterop]::RunCapture(3000, $targetHz, $mouseDpi)
            $ui['TxtBenchHeadline'].Text = ("  |  " + $rep.Headline)
            $ui['TxtBenchHz'].Text      = ("{0} Hz (pk {1})" -f $rep.SaturatedHz, $rep.PeakBurstHz)
            $ui['TxtBenchCadence'].Text = ("{0} us" -f $rep.TrueCadenceUs)
            $ui['TxtBenchIps'].Text     = ("{0} in/s (req {1})" -f $rep.PeakHandSpeedIps, $rep.RequiredIps)
            $ui['TxtBenchJitter'].Text  = ("+/-{0} us" -f $rep.JitterStdDevUs)
            $lvl = if ($rep.Verdict -eq 'PASS') { 'OK' } else { 'WARN' }
            Write-HardslateLiteLog -Level $lvl -Message ("RawInput Bench: " + $rep.Summary) -Sink $appendConsole
        } catch {
            Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
        } finally {
            $ui['BtnRunBench'].IsEnabled = $true
        }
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
        $ans = [System.Windows.MessageBox]::Show(
            "Restore pre-enforcement Windows registry, active power scheme, and original autoexec.cfg backup?",
            "HARDSLATE Lite Rollback",
            [System.Windows.MessageBoxButton]::YesNo,
            [System.Windows.MessageBoxImage]::Question)
        if ($ans -eq [System.Windows.MessageBoxResult]::Yes) {
            try {
                Restore-HardslatePreApplyBackup -LogSink $appendConsole
                $null = & $runAuditToUi
            } catch {
                Write-HardslateLiteLog -Level ERROR -Message $_.Exception.Message -Sink $appendConsole
            }
        }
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
        $res = Export-HardslateLiteIntake -RigTag $RigTag -OutputPath $IntakeOutputPath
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

    # GUI or -ValidateUi require an STA thread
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
