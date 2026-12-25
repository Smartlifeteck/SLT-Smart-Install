# ==============================================================================
# SLT Smart Install v2.14.0-dev - SLT Smart PC Assistant (Install/Uninstall)
# Q5 fixes 2026-12-20: async runner+timeout, source pin, catalog-flag/licence/consent enforcement.
# LOCAL DEV ONLY - not released; workstation test + Shahzad approval required.
# Powered by Smart Life Teck | Developed by Shahzad Khan | smartlifeteck.com
# v2.3: final logo, themes, maximized, loading scan, installed-lock, smart stall timeout, Tools Hub app-mode.
# v2.7: Tools Hub 437 tools inside same window (WebView2 embedded, no external browser), famous themes (Fluent/Dracula/Nord/Catppuccin/OneDark/Discord/Spotify/macOS), category bar scroll fix.
# v2.6: 100+ software + 400+ Tools Hub inside window, install popup progress, grouped buttons, search suggestions, branding/social footer, System/Emerald/Royal/Sunset themes. Catalog 118.
# v2.4: CENTURY catalog 100 (19 multi candidates UNVERIFIED WinGet IDs + Wireshark official-only + 5 OS browse-only, no checkbox). No customer release until parent Dell winget show verification.
# Engine: Official Microsoft WinGet | Pure PowerShell 5.1 + WPF (Zero SDK)
# ==============================================================================
param(
    [string]$LaunchArg = ''
)

$ErrorActionPreference = 'Stop'
# v2.9: per-monitor DPI awareness BEFORE WPF load (fixes maximised overflow on scaled displays; lesson from Installer v2.0.2 Dell proof)
try { Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class SltDpi { [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr v); [DllImport("shcore.dll")] public static extern int SetProcessDpiAwareness(int v); [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }' -ErrorAction Stop
  if (-not [SltDpi]::SetProcessDpiAwarenessContext([IntPtr](-4))) { if ([SltDpi]::SetProcessDpiAwareness(2) -ne 0) { [void][SltDpi]::SetProcessDPIAware() } }
} catch {}
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing, System.Windows.Forms
# v2.14: single-instance guard (2026-12-24 Dell proof ran twice and left two windows open;
# two copies could run install/uninstall batches at the same time). Named mutex is held
# for the whole process lifetime; a second launch only shows a friendly notice.
$script:SingleInstanceMutex = $null
try {
  $createdNew = $false
  $script:SingleInstanceMutex = New-Object System.Threading.Mutex($true, 'Local\SmartLifeTeck.SltSmartInstall', [ref]$createdNew)
  if (-not $createdNew) {
    [System.Windows.MessageBox]::Show("SLT Smart Install is already open.`n`nPlease use the open window - running two copies at the same time could install or uninstall the same apps twice.", "SLT Smart Install", "OK", "Information") | Out-Null
    exit 0
  }
} catch { $script:SingleInstanceMutex = $null }
# v2.13: dual-purpose mode buttons, one-row top toolbar, splash scan, UAC notice, completion sound/toast.
# v2.12 crash guard: log every unexpected error, show friendly message, keep app open.
$script:CrashLogDir = Join-Path $env:LOCALAPPDATA 'SmartLifeTeck\SmartInstall'
function Write-CrashLog([string]$Where,[string]$Msg){ try{ if(-not (Test-Path $script:CrashLogDir)){ New-Item -ItemType Directory -Path $script:CrashLogDir -Force|Out-Null }; Add-Content -LiteralPath (Join-Path $script:CrashLogDir 'crash.log') -Value ("{0} [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Where,$Msg) -Encoding UTF8 }catch{} }
try { [Windows.Threading.Dispatcher]::CurrentDispatcher.add_UnhandledException({ param($s3,$e3) try{ Write-CrashLog 'Dispatcher' ([string]$e3.Exception); [System.Windows.MessageBox]::Show("Something went wrong, but SLT Smart Install is still open.`n`nPlease try again. If it happens again, press Rescan Installed first.","SLT Smart Install","OK","Warning")|Out-Null }catch{}; $e3.Handled=$true }) } catch {}
$script:BatchRunning = $false
try { Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class SltIo { [StructLayout(LayoutKind.Sequential)] public struct IO_COUNTERS { public ulong ReadOperationCount; public ulong WriteOperationCount; public ulong OtherOperationCount; public ulong ReadTransferCount; public ulong WriteTransferCount; public ulong OtherTransferCount; } [DllImport("kernel32.dll")] public static extern bool GetProcessIoCounters(IntPtr h, out IO_COUNTERS c); public static ulong TotalBytes(IntPtr h){ IO_COUNTERS c; return GetProcessIoCounters(h,out c) ? c.ReadTransferCount + c.WriteTransferCount : 0; } }' } catch {}

$AppRoot     = Split-Path -Parent $MyInvocation.MyCommand.Path
if ([string]::IsNullOrWhiteSpace($AppRoot)) { $AppRoot = (Get-Location).Path }
$CatalogPath = Join-Path $AppRoot 'Data\approved-catalog.json'
$LogoPath    = Join-Path $AppRoot 'Assets\slt-logo.png'

if (-not (Test-Path -LiteralPath $CatalogPath)) {
    [System.Windows.MessageBox]::Show("Missing Data\approved-catalog.json", "SLT Smart Installer", "OK", "Error") | Out-Null
    exit 1
}

# v2.9: catalog integrity fail-closed (UniGetUI/catalog lesson: never run a tampered catalog)
foreach ($catFile in @('approved-catalog.json','tools-hub-catalog.json')) {
  $catPath = Join-Path $AppRoot "Data\$catFile"; $hashPath = "$catPath.sha256"
  if (-not (Test-Path -LiteralPath $hashPath)) { [System.Windows.MessageBox]::Show("Missing integrity file Data\$catFile.sha256 - please reinstall SLT Smart Install from smartlifeteck.com","SLT Smart Install","OK","Error")|Out-Null; exit 1 }
  $expected = ((Get-Content -LiteralPath $hashPath -Raw).Trim() -split '\s+')[0].ToLowerInvariant()
  $actual = (Get-FileHash -LiteralPath $catPath -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne $expected) { [System.Windows.MessageBox]::Show("Catalog integrity check failed for ${catFile}. The file was changed or damaged, so nothing will be installed. Please download a fresh copy from smartlifeteck.com","SLT Smart Install","OK","Error")|Out-Null; exit 1 }
}
$CatalogDoc = Get-Content -LiteralPath $CatalogPath -Raw -Encoding UTF8 | ConvertFrom-Json
$script:ToolsHubTools = @()
try { $thDoc = Get-Content -LiteralPath (Join-Path $AppRoot 'Data\tools-hub-catalog.json') -Raw -Encoding UTF8 | ConvertFrom-Json; $script:ToolsHubTools = @($thDoc.tools | Sort-Object @{e='popularity';Descending=$true}, name) } catch {}
$script:THCategory = 'All Tools'
$script:WebViewReady = $false
$ApprovedById = @{}
foreach ($p in $CatalogDoc.packages) {
    if ($p.id -match '^[A-Za-z0-9][A-Za-z0-9.\-+_]{1,99}$') {
        $ApprovedById[$p.id.ToLowerInvariant()] = $p
    }
}

function Parse-IncomingPackageIds {
    param([string]$ArgText)
    $valid = New-Object System.Collections.Generic.List[string]
    $rejected = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($ArgText)) { return @{ Valid = $valid; Rejected = $rejected } }

    $rawIds = @()
    if ($ArgText -match '^sltsmartinstaller://') {
        try {
            $uri = [Uri]$ArgText
            $q = $uri.Query.TrimStart('?')
            foreach ($pair in ($q -split '&')) {
                $kv = $pair -split '=', 2
                if ($kv.Count -eq 2 -and $kv[0] -ieq 'ids') {
                    $rawIds = ([Uri]::UnescapeDataString($kv[1])) -split ','
                    break
                }
            }
        } catch {}
    } elseif (Test-Path -LiteralPath $ArgText -PathType Leaf) {
        try {
            $plan = Get-Content -LiteralPath $ArgText -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($plan.packages) {
                foreach ($item in $plan.packages) {
                    if ($item.packageId) { $rawIds += [string]$item.packageId }
                }
            }
        } catch {}
    }

    $seen = @{}
    foreach ($rid in $rawIds) {
        $id = ([string]$rid).Trim()
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        $key = $id.ToLowerInvariant()
        if (($id -match '^[A-Za-z0-9][A-Za-z0-9.\-+_]{1,99}$') -and $ApprovedById.ContainsKey($key)) {
            if (-not $seen.ContainsKey($key)) {
                $seen[$key] = $true
                $valid.Add($ApprovedById[$key].id)
            }
        } else {
            $rejected.Add($id)
        }
    }
    return @{ Valid = $valid; Rejected = $rejected }
}

[xml]$Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="SLT Smart Install v2.14.0-dev - Smart Life Teck" WindowState="Maximized"
        Height="780" Width="1220" MinHeight="640" MinWidth="960"
        WindowStartupLocation="CenterScreen" Background="#F4F7F6">
  <Window.Resources>
    <Style x:Key="SltActionBtn" TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Padding" Value="12,8"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bdr" Background="{TemplateBinding Background}" CornerRadius="10" Padding="{TemplateBinding Padding}" RenderTransformOrigin="0.5,0.5"><Border.Effect><DropShadowEffect BlurRadius="10" ShadowDepth="3" Opacity="0.35"/></Border.Effect><Border.RenderTransform><ScaleTransform x:Name="BtnScale" ScaleX="1" ScaleY="1"/></Border.RenderTransform>
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bdr" Property="Opacity" Value="0.94"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bdr" Property="Opacity" Value="0.85"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Bdr" Property="Opacity" Value="0.48"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SltPillBtn" TargetType="Button">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="Foreground" Value="#334155"/>
      <Setter Property="BorderBrush" Value="#CBD5E1"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Padding" Value="13,7"/>
      <Setter Property="Margin" Value="0,0,7,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bdr" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="16" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bdr" Property="BorderBrush" Value="#0D9488"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SltSideBtn" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="#334155"/>
      <Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Padding" Value="14,10"/>
      <Setter Property="Margin" Value="0,0,0,7"/>
      <Setter Property="HorizontalAlignment" Value="Stretch"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bdr" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="12" Padding="{TemplateBinding Padding}">
              <Border.Effect><DropShadowEffect BlurRadius="8" ShadowDepth="3" Opacity="0.38"/></Border.Effect>
              <ContentPresenter HorizontalAlignment="Left" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bdr" Property="Opacity" Value="0.88"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bdr" Property="Opacity" Value="0.75"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Top Brand Header (Light Clean Store Style) -->
    <Border Name="HeaderBar" Grid.Row="0" Background="#0F172A" Padding="22,14">
      <DockPanel LastChildFill="True">
        <StackPanel Orientation="Horizontal" DockPanel.Dock="Left" VerticalAlignment="Center">
          <Border Background="#FFFFFF" CornerRadius="10" Padding="4" Width="44" Height="44" Margin="0,0,14,0">
            <Image Name="ImgBrandLogo" Stretch="Uniform"/>
          </Border>
          <StackPanel VerticalAlignment="Center">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="SLT Smart Installer" Foreground="White" FontSize="20" FontWeight="Bold"/>
              <Border Background="#0D9488" CornerRadius="10" Padding="8,2" Margin="10,0,0,0" VerticalAlignment="Center">
                <TextBlock Text="v2.14.0-dev" Foreground="White" FontSize="11" FontWeight="Bold"/>
              </Border>
            </StackPanel>
            <TextBlock Text="Smart Life Teck  •  100+ software  •  400+ web tools" Foreground="#A7F3D0" FontSize="12" Margin="0,2,0,0" Width="330" TextTrimming="CharacterEllipsis"/>
          </StackPanel>
        </StackPanel>

        <StackPanel Orientation="Horizontal" DockPanel.Dock="Right" VerticalAlignment="Center" HorizontalAlignment="Right">
          <TextBox Name="TxtSearch" Width="300" Margin="24,0,0,0" Height="36" VerticalContentAlignment="Center" Padding="12,0"
                   Text="🔍 Search apps..." Background="#FFFFFF" Foreground="#64748B" BorderThickness="0" FontSize="13" ToolTip="Search apps — suggestions appear as you type"/><Popup Name="SearchPopup" PlacementTarget="{Binding ElementName=TxtSearch}" Placement="Bottom" StaysOpen="False" AllowsTransparency="True"><Border Background="White" BorderBrush="#CBD5E1" BorderThickness="1" CornerRadius="10" Padding="6" Width="300"><ListBox Name="LstSuggest" BorderThickness="0" FontSize="13" MaxHeight="260"/></Border></Popup>
          <ComboBox Name="CmbTheme" Width="205" Height="36" Margin="10,0,0,0" VerticalContentAlignment="Center" FontSize="12.5" ToolTip="Theme - famous styles">
            <ComboBoxItem Content="System (Default)" Tag="System" IsSelected="True"/>
            <ComboBoxItem Content="SLT Emerald Glass" Tag="Emerald"/>
            <ComboBoxItem Content="Windows 11 Fluent" Tag="Fluent"/>
            <ComboBoxItem Content="macOS Light" Tag="MacLight"/>
            <ComboBoxItem Content="Dracula" Tag="Dracula"/>
            <ComboBoxItem Content="Nord" Tag="Nord"/>
            <ComboBoxItem Content="Catppuccin Mocha" Tag="Catppuccin"/>
            <ComboBoxItem Content="One Dark" Tag="OneDark"/>
            <ComboBoxItem Content="Discord Blurple" Tag="Discord"/>
            <ComboBoxItem Content="Spotify Green" Tag="Spotify"/>
          </ComboBox>
        </StackPanel>
      </DockPanel>
    </Border>

    <!-- Body: left sidebar (mode + categories) + main area, like SLT Smart PC Boost -->
    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="252"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Border Name="SideBar" Grid.Column="0" Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="0,0,1,0" Padding="14,12">
        <DockPanel LastChildFill="True">
          <StackPanel DockPanel.Dock="Top">
            <TextBlock Name="LblMode" Text="MODE" FontSize="11" FontWeight="Bold" Foreground="#64748B" Margin="2,0,0,6"/>
            <Button Name="BtnModeInstall" Content="INSTALL MODE" Style="{StaticResource SltSideBtn}" FontSize="15" FontWeight="Bold" Padding="14,13" Margin="0,0,0,8" ToolTip="Tick new apps and install them together"/>
            <Button Name="BtnModeUninstall" Content="UNINSTALL MODE" Style="{StaticResource SltSideBtn}" FontSize="15" FontWeight="Bold" Padding="14,13" Margin="0,0,0,8" ToolTip="Tick already-installed apps to update or uninstall them"/>
            <TextBlock Name="TxtModeHint" Text="Tick new apps, then click INSTALL MODE again to start installing." FontSize="11.5" Foreground="#64748B" TextWrapping="Wrap" Margin="2,2,0,12"/>
            <TextBlock Name="LblCats" Text="CATEGORIES" FontSize="11" FontWeight="Bold" Foreground="#64748B" Margin="2,0,0,6"/>
          </StackPanel>
          <StackPanel DockPanel.Dock="Bottom">
            <TextBlock Name="LblPack" Text="QUICK PACKS" FontSize="11" FontWeight="Bold" Foreground="#64748B" Margin="2,10,0,6"/>
            <ComboBox Name="CmbQuickPack" Height="34" VerticalContentAlignment="Center" FontSize="12" HorizontalAlignment="Stretch">
              <ComboBoxItem Content="-- Choose Optional Pack --" Tag="" IsSelected="True"/>
              <ComboBoxItem Content="⭐ SLT Essential Tools (20)" Tag="essential"/>
              <ComboBoxItem Content="Office &amp; Study Pack (6)" Tag="office"/>
              <ComboBoxItem Content="Creator &amp; Media Pack (7)" Tag="creator"/>
              <ComboBoxItem Content="Developer Pack (8)" Tag="dev"/>
            </ComboBox>
            <TextBlock Name="TxtHwSummary" Text="" FontSize="11" Foreground="#64748B" TextWrapping="Wrap" Margin="2,10,0,0" ToolTip="This computer (scanned at startup)"/>
            <ComboBox Name="CmbCategory" Visibility="Collapsed"/>
          </StackPanel>
          <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
            <StackPanel Name="PanelCategories" Orientation="Vertical"/>
          </ScrollViewer>
        </DockPanel>
      </Border>
      <Grid Grid.Column="1">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="0"/>
        </Grid.RowDefinitions>
    <!-- Hero: SLT Essential + Tools Hub -->
    <Border Name="HeroBar" Grid.Row="0" Background="#ECFDF5" BorderBrush="#A7F3D0" BorderThickness="0,0,0,1" Padding="22,10">
      <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0" VerticalAlignment="Center">
          <TextBlock Name="HeroTitle" TextWrapping="Wrap" Text="💎 100+ Best Software — One Selection, Install Together in One Click" FontSize="15" FontWeight="Bold" Foreground="#065F46"/>
          <TextBlock Name="HeroSub" TextWrapping="Wrap" Text="Smart Life Teck multiple-install software + SLT Tools Hub 400+ web tools — all inside this one window. Tick, review size &amp; time, press Start." FontSize="12" Foreground="#334155" Margin="0,2,0,0"/>
        </StackPanel>
        <Border Grid.Column="1" Background="#0D9488" CornerRadius="14" Padding="14,7" VerticalAlignment="Center" Margin="12,0,0,0"><TextBlock Name="TxtSelBadge" Text="Install Mode • 0 selected • ~0 MB" Foreground="White" FontWeight="Bold" FontSize="13"/></Border>
      </Grid>
    </Border>

    <!-- TOP ACTION TOOLBAR v2.13: ONE row, wider buttons (Install/Uninstall start from mode buttons) -->
    <Border Name="ActionBar" Grid.Row="1" Background="#0B1220" BorderBrush="#1E293B" BorderThickness="0,0,0,1" Padding="14,12">
      <UniformGrid Columns="6">
        <Button Name="BtnUpgrade" Background="#0284C7" Style="{StaticResource SltActionBtn}" FontSize="13.5" Padding="6,12" Margin="0,0,10,0" ToolTip="Update ticked installed apps (Uninstall Mode)"><TextBlock Text="Update Selected" TextWrapping="Wrap" TextAlignment="Center"/></Button>
        <Button Name="BtnToolsHub" Background="#0369A1" Style="{StaticResource SltActionBtn}" FontSize="13.5" Padding="6,12" Margin="0,0,10,0"><TextBlock Text="Tools Hub 400+" TextWrapping="Wrap" TextAlignment="Center"/></Button>
        <Button Name="BtnToolsHubDesktop" Background="#334155" Style="{StaticResource SltActionBtn}" FontSize="13.5" Padding="6,12" Margin="0,0,10,0"><TextBlock Text="Tools Hub App" TextWrapping="Wrap" TextAlignment="Center"/></Button>
        <Button Name="BtnRescan" Background="#047857" Style="{StaticResource SltActionBtn}" FontSize="13.5" Padding="6,12" Margin="0,0,10,0" ToolTip="Scan this computer again and update Installed badges"><TextBlock Text="Rescan Installed" TextWrapping="Wrap" TextAlignment="Center"/></Button>
        <Button Name="BtnClearAll" Background="#475569" Style="{StaticResource SltActionBtn}" FontSize="13.5" Padding="6,12" Margin="0,0,10,0"><TextBlock Text="Clear Selection" TextWrapping="Wrap" TextAlignment="Center"/></Button>
        <Button Name="BtnCheckUpdate" Background="#7C3AED" Style="{StaticResource SltActionBtn}" FontSize="13.5" Padding="6,12" ToolTip="Check for a newer SLT Smart Install version"><TextBlock Text="Check Update" TextWrapping="Wrap" TextAlignment="Center"/></Button>
      </UniformGrid>
    </Border>

    <Border Name="THBar" Grid.Row="2" Background="#EFF6FF" BorderBrush="#BFDBFE" BorderThickness="0,0,0,1" Padding="22,8" Visibility="Collapsed">
      <DockPanel LastChildFill="True">
        <StackPanel Orientation="Horizontal" DockPanel.Dock="Right" VerticalAlignment="Center">
          <Button Name="BtnTHMobile" Content="📱 Download Mobile App" Background="#059669" Style="{StaticResource SltActionBtn}" Padding="13,8" Margin="0,0,8,0"/>
          <Button Name="BtnTHComputer" Content="🖥 Install on Computer" Background="#0369A1" Style="{StaticResource SltActionBtn}" Padding="13,8"/>
        </StackPanel>
        <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled" VerticalAlignment="Center"><StackPanel Name="PanelTHCats" Orientation="Horizontal" VerticalAlignment="Center"/></ScrollViewer>
      </DockPanel>
    </Border>
    <!-- Store Card Grid Workspace -->
    <ScrollViewer Name="CardsScroll" Grid.Row="3" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="14,12,4,12">
      <WrapPanel Name="WrapCards" Orientation="Horizontal"/>
    </ScrollViewer>

    <!-- Compact Live Console & Progress Strip -->
    <Border Grid.Row="4" Visibility="Collapsed" Background="#0F172A" Margin="22,0,22,10" CornerRadius="12" Padding="14,10">
      <DockPanel>
        <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
          <TextBlock Name="TxtProgStatus" Text="Ready - tick apps, then click INSTALL MODE again to start." Foreground="#6EE7B7" FontWeight="SemiBold" FontSize="12.5"/>
          <ProgressBar Name="PrgBar" DockPanel.Dock="Right" Width="280" Height="10" Minimum="0" Maximum="100" Foreground="#10B981" Background="#1E293B"/>
        </DockPanel>
        <TextBox Name="TxtLog" IsReadOnly="True" VerticalScrollBarVisibility="Auto" TextWrapping="Wrap"
                 Background="Transparent" Foreground="#E2E8F0" BorderThickness="0" FontFamily="Consolas" FontSize="11.5"/>
      </DockPanel>
    </Border>

      </Grid>
    </Grid>

    <!-- Grouped Action + Branding Footer -->
    <Border Name="FooterBar" Grid.Row="2" Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="0,1,0,0" Padding="22,10">
      <StackPanel>
        <DockPanel Margin="0,8,0,0">
          <WrapPanel DockPanel.Dock="Left" VerticalAlignment="Center">
            <TextBlock Text="Powered by Smart Life Teck  |  Developed by Shahzad Khan" Foreground="#475569" FontSize="11.5" FontWeight="Bold" VerticalAlignment="Center" Margin="0,0,14,0"/>
            <Button Name="BtnWeb" Content="🌐 smartlifeteck.com" Background="#F1F5F9" Foreground="#0369A1" Style="{StaticResource SltPillBtn}"/>
            <Button Name="BtnMail" Content="✉ info@smartlifeteck.com" Background="#F1F5F9" Foreground="#334155" Style="{StaticResource SltPillBtn}"/>
            <Button Name="BtnWhats" Content="💬 WhatsApp +966 55 376 0854" Background="#DCFCE7" Foreground="#166534" Style="{StaticResource SltPillBtn}"/>
            <Button Name="BtnYT" Content="▶ YouTube" Background="#FEE2E2" Foreground="#991B1B" Style="{StaticResource SltPillBtn}"/>
            <Button Name="BtnIG" Content="📷 Instagram" Background="#FCE7F3" Foreground="#9D174D" Style="{StaticResource SltPillBtn}"/>
            <Button Name="BtnFB" Content="f Facebook" Background="#DBEAFE" Foreground="#1E40AF" Style="{StaticResource SltPillBtn}"/>
            <Button Name="BtnTT" Content="♪ TikTok" Background="#E2E8F0" Foreground="#0F172A" Style="{StaticResource SltPillBtn}"/>
          </WrapPanel>
        </DockPanel>
      </StackPanel>
    </Border>

    <Border Name="ToolViewer" Grid.Row="0" Grid.RowSpan="3" Background="#0F172A" Visibility="Collapsed">
      <DockPanel>
        <Border DockPanel.Dock="Top" Background="#111827" Padding="16,10">
          <DockPanel LastChildFill="True">
            <StackPanel Orientation="Horizontal" DockPanel.Dock="Left" VerticalAlignment="Center">
              <Button Name="BtnToolBack" Content="⬅ Back to Tools" Background="#0D9488" Style="{StaticResource SltActionBtn}" Padding="14,8" Margin="0,0,12,0"/>
              <StackPanel VerticalAlignment="Center"><TextBlock Name="TxtToolName" Text="Tool" Foreground="White" FontWeight="Bold" FontSize="16"/><TextBlock Name="TxtToolUrl" Text="" Foreground="#94A3B8" FontSize="11"/></StackPanel>
            </StackPanel>
            <StackPanel Orientation="Horizontal" DockPanel.Dock="Right" VerticalAlignment="Center">
              <Button Name="BtnToolMobile" Content="📱 Mobile App" Background="#059669" Style="{StaticResource SltActionBtn}" Padding="12,8" Margin="0,0,8,0"/>
              <Button Name="BtnToolComputer" Content="🖥 Computer App" Background="#0369A1" Style="{StaticResource SltActionBtn}" Padding="12,8"/>
            </StackPanel>
          </DockPanel>
        </Border>
        <Border Name="ToolHost" Background="White"/>
      </DockPanel>
    </Border>
    <Border Name="LoadingOverlay" Grid.Row="0" Grid.RowSpan="3" Background="#B30F2A24" Visibility="Visible" ToolTip="Click to skip the waiting part (scan still finishes)">
      <Border HorizontalAlignment="Center" VerticalAlignment="Center" Width="580" MaxWidth="580" Background="#07221B" CornerRadius="22" Padding="34,28" BorderBrush="#10B981" BorderThickness="2">
        <StackPanel>
          <Image Name="ImgLoadingLogo" Width="96" Height="96" Stretch="Uniform" HorizontalAlignment="Center"/>
          <TextBlock Text="SLT Smart Install" Foreground="White" FontSize="28" FontWeight="Bold" HorizontalAlignment="Center" Margin="0,10,0,2"/>
          <TextBlock Text="100+ Best Software - 400+ Web Tools - Multi Install &amp; Uninstall in One Click - Smart Life Teck" Foreground="#A7F3D0" FontSize="13.5" FontWeight="SemiBold" HorizontalAlignment="Center" TextWrapping="Wrap" TextAlignment="Center"/>
          <TextBlock Name="TxtLoading" Text="Starting scan..." Foreground="White" FontSize="13" HorizontalAlignment="Center" TextWrapping="Wrap" TextAlignment="Center" Margin="0,18,0,0"/>
          <ProgressBar Name="SplashBar" Height="18" Minimum="0" Maximum="100" Value="2" Foreground="#10B981" Background="#134E4A" Margin="0,10,0,4"/>
          <TextBlock Name="TxtSplashPct" Text="2%" Foreground="#A7F3D0" FontSize="12" FontWeight="Bold" HorizontalAlignment="Center"/>
          <TextBlock Name="TxtSplashHw" Text="" Foreground="#CBD5E1" FontSize="11.5" HorizontalAlignment="Center" TextWrapping="Wrap" TextAlignment="Center" Margin="0,8,0,0"/>
          <TextBlock Text="Scanning this computer for real - click anywhere to skip waiting.  Powered by Smart Life Teck  |  Developed by Shahzad Khan" Foreground="#94A3B8" FontSize="11" HorizontalAlignment="Center" TextWrapping="Wrap" TextAlignment="Center" Margin="0,14,0,0"/>
        </StackPanel>
      </Border>
    </Border>
  </Grid>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader $Xaml
$Win = [Windows.Markup.XamlReader]::Load($reader)

$ImgBrandLogo    = $Win.FindName('ImgBrandLogo')
$PanelCategories = $Win.FindName('PanelCategories')
$CmbQuickPack    = $Win.FindName('CmbQuickPack')
$WrapCards       = $Win.FindName('WrapCards')
$TxtSearch       = $Win.FindName('TxtSearch')
$TxtLog          = $Win.FindName('TxtLog')
$TxtProgStatus   = $Win.FindName('TxtProgStatus')
$PrgBar          = $Win.FindName('PrgBar')
$TxtSelBadge     = $Win.FindName('TxtSelBadge')
$BtnUpgrade      = $Win.FindName('BtnUpgrade')

if (Test-Path -LiteralPath $LogoPath) {
    try {
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit()
        $bmp.UriSource = New-Object System.Uri($LogoPath)
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bmp.EndInit()
        $ImgBrandLogo.Source = $bmp
    } catch {}
}

try { $Win.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object System.Uri((Join-Path $AppRoot 'Assets\slt-logo.ico')))) } catch {}
try { $Win.FindName('ImgLoadingLogo').Source = $ImgBrandLogo.Source } catch {}
$BrushConv = [Windows.Media.BrushConverter]::new()
function Br([string]$Hex) { return $BrushConv.ConvertFromString($Hex) }

$script:ActiveCategory = 'All'
$script:ManageMode = $false
$script:ThemeName = 'System'
$script:Themes = @{
  'Emerald'    = @{ Win='#EAF7F1'; Card='#FFFFFF'; CardSel='#D1FAE5'; Text='#07221B'; Sub='#0D9488'; Desc='#33544A'; Border='#A7F3D0'; Bar='#FFFFFF'; Hero='#D1FAE5'; Header='#07221B'; Accent='#0D9488' }
  'Fluent'     = @{ Win='#F3F3F3'; Card='#FFFFFF'; CardSel='#E5F1FB'; Text='#1B1B1B'; Sub='#605E5C'; Desc='#323130'; Border='#E1DFDD'; Bar='#FFFFFF'; Hero='#EAF4FF'; Header='#0F2A44'; Accent='#0067C0' }
  'MacLight'   = @{ Win='#F5F5F7'; Card='#FFFFFF'; CardSel='#E8F0FE'; Text='#1D1D1F'; Sub='#6E6E73'; Desc='#424245'; Border='#D2D2D7'; Bar='#FBFBFD'; Hero='#EEF4FF'; Header='#1D1D1F'; Accent='#0071E3' }
  'Dracula'    = @{ Win='#282A36'; Card='#343746'; CardSel='#44475A'; Text='#F8F8F2'; Sub='#BD93F9'; Desc='#E6E6E6'; Border='#44475A'; Bar='#21222C'; Hero='#343746'; Header='#191A21'; Accent='#FF79C6' }
  'Nord'       = @{ Win='#2E3440'; Card='#3B4252'; CardSel='#434C5E'; Text='#ECEFF4'; Sub='#88C0D0'; Desc='#D8DEE9'; Border='#4C566A'; Bar='#242933'; Hero='#3B4252'; Header='#242933'; Accent='#88C0D0' }
  'Catppuccin' = @{ Win='#1E1E2E'; Card='#313244'; CardSel='#45475A'; Text='#CDD6F4'; Sub='#CBA6F7'; Desc='#BAC2DE'; Border='#45475A'; Bar='#181825'; Hero='#313244'; Header='#11111B'; Accent='#CBA6F7' }
  'OneDark'    = @{ Win='#282C34'; Card='#21252B'; CardSel='#2C313A'; Text='#ABB2BF'; Sub='#61AFEF'; Desc='#9DA5B4'; Border='#3E4451'; Bar='#21252B'; Hero='#2C313A'; Header='#1B1E24'; Accent='#61AFEF' }
  'Discord'    = @{ Win='#313338'; Card='#2B2D31'; CardSel='#3F4147'; Text='#F2F3F5'; Sub='#B5BAC1'; Desc='#DBDEE1'; Border='#1E1F22'; Bar='#2B2D31'; Hero='#383A40'; Header='#1E1F22'; Accent='#5865F2' }
  'Spotify'    = @{ Win='#121212'; Card='#181818'; CardSel='#232323'; Text='#FFFFFF'; Sub='#1DB954'; Desc='#B3B3B3'; Border='#282828'; Bar='#000000'; Hero='#1A2E1F'; Header='#000000'; Accent='#1DB954' }
  'Light'      = @{ Win='#F4F7F6'; Card='#FFFFFF'; CardSel='#F0FDFA'; Text='#0F172A'; Sub='#64748B'; Desc='#475569'; Border='#E2E8F0'; Bar='#FFFFFF'; Hero='#ECFDF5'; Header='#07221B'; Accent='#0D9488' }
  'Dark'       = @{ Win='#111827'; Card='#1F2937'; CardSel='#134E4A'; Text='#F9FAFB'; Sub='#9CA3AF'; Desc='#D1D5DB'; Border='#374151'; Bar='#1F2937'; Hero='#064E3B'; Header='#030712'; Accent='#10B981' }
}
function Resolve-ThemeName { if ($script:ThemeName -eq 'System') { try { $v=(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme; if ($v -eq 0) { return 'OneDark' } } catch {}; return 'Fluent' }; return $script:ThemeName }
function Th([string]$Key) { return Br $script:Themes[(Resolve-ThemeName)][$Key] }
function Apply-Theme {
    $Win.Background = Th 'Win'
    foreach ($n in @('SideBar','FooterBar')) { $el = $Win.FindName($n); if ($el) { $el.Background = Th 'Bar' } }
    $hero = $Win.FindName('HeroBar'); if ($hero) { $hero.Background = Th 'Hero' }
    $hdr = $Win.FindName('HeaderBar'); if ($hdr) { $hdr.Background = Th 'Header' }
    foreach ($n in @('HeroTitle')) { $el=$Win.FindName($n); if($el){$el.Foreground=Th 'Text'} }
    foreach ($n in @('HeroSub')) { $el=$Win.FindName($n); if($el){$el.Foreground=Th 'Desc'} }
    $thb=$Win.FindName('THBar'); if($thb){$thb.Background=Th 'Hero'}
    foreach ($n in @('LblMode','LblCats','LblPack','TxtModeHint','TxtHwSummary')) { $el=$Win.FindName($n); if($el){$el.Foreground=Th 'Sub'} }
    Render-Categories
    Update-ModeButtons
    Render-Cards
}
$script:SelectedMap    = @{}
$script:StatusMap      = @{}
$script:Packages       = @($CatalogDoc.packages | Sort-Object category, name)

$script:InstalledMap = @{}
foreach ($p in $script:Packages) {
    $script:SelectedMap[$p.id] = $false
    $script:StatusMap[$p.id]   = if ($p.browse_only) { 'Official Site' } elseif ($p.winget_verification -eq 'candidate_unverified') { 'Candidate ID' } else { 'Ready' }
    $script:InstalledMap[$p.id] = $false
}
function Get-WingetListText {
    param([string]$Id='')
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName='winget.exe'
        $psi.Arguments = if ($Id) { "list --id $Id --exact --accept-source-agreements --disable-interactivity" } else { 'list --accept-source-agreements --disable-interactivity' }
        $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
        $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
        $proc=[System.Diagnostics.Process]::Start($psi)
        $o=$proc.StandardOutput.ReadToEndAsync(); $e=$proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit(120000)) { try{$proc.Kill()}catch{}; return '' }
        return ($o.Result + $e.Result)
    } catch { Write-CrashLog 'WingetList' ([string]$_.Exception.Message); return '' }
}
function Update-InstalledDetection {
    # One winget list call at startup; parse exact IDs (column text match).
    try {
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) { return }
        $out = Get-WingetListText
        foreach ($p in $script:Packages) {
            if ($p.special_action -eq 'tools_hub_shortcut') {
                $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'SLT Tools Hub.lnk'
                $url = Join-Path ([Environment]::GetFolderPath('Desktop')) 'SLT Tools Hub.url'
                $script:InstalledMap[$p.id] = (Test-Path -LiteralPath $lnk) -or (Test-Path -LiteralPath $url)
                if ($script:InstalledMap[$p.id]) { $script:StatusMap[$p.id] = 'Installed' }
                continue
            }
            if ($p.browse_only) { continue }
            $hit = $out -match ('(?m)\s' + [Regex]::Escape($p.id) + '(\.EXE)?\s')
            $script:InstalledMap[$p.id] = [bool]$hit
            if ($hit) { $script:StatusMap[$p.id] = 'Installed' }
        }
    } catch {}
}

$script:HwSummary = ''
function Get-HardwareSummary {
    # Fast CIM reads only, each guarded; never blocks splash for long.
    $parts = @()
    try { $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop; if ($cs.Model) { $parts += ([string]$cs.Model).Trim() }
          if ($cs.TotalPhysicalMemory) { $parts += ('{0} GB RAM' -f [math]::Round($cs.TotalPhysicalMemory/1GB)) } } catch {}
    try { $cpu = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1; if ($cpu.Name) { $parts += (([string]$cpu.Name).Trim() -replace '\s+',' ') } } catch {}
    try { $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction Stop
          if ($disk.Size) { $parts += ('C: {0} GB free of {1} GB' -f [math]::Round($disk.FreeSpace/1GB),[math]::Round($disk.Size/1GB)) } } catch {}
    if ($parts.Count -eq 0) { return 'This computer' }
    return ($parts -join '  •  ')
}
$CatColors = @{
    'Browsers'        = @('#E0F2FE', '#0369A1')
    'Office & PDF'    = @('#FEF3C7', '#B45309')
    'Communication'   = @('#EDE9FE', '#6D28D9')
    'Multimedia'      = @('#FCE7F3', '#BE185D')
    'Utilities'       = @('#D1FAE5', '#047857')
    'Security'        = @('#FEE2E2', '#B91C1C')
    'Developer Tools' = @('#E2E8F0', '#1E293B')
    'Study'           = @('#FEF9C3', '#854D0E')
    'Remote Support (Consent)' = @('#FEE2E2', '#991B1B')
    'Official Website Only'    = @('#F1F5F9', '#475569')
    'Operating Systems'        = @('#E0E7FF', '#3730A3')
    'Web Tools (Online)'       = @('#CCFBF1', '#0F766E')
    'SLT Essential Tools'      = @('#D1FAE5', '#065F46')
}

function Write-UiLog {
    param([string]$Msg)
    $ts = Get-Date -Format 'HH:mm:ss'
    $TxtLog.AppendText("[$ts] $Msg`r`n")
    $TxtLog.ScrollToEnd()
    [System.Windows.Forms.Application]::DoEvents()
}

function Get-SelectedCount { return @($script:Packages | Where-Object { $script:SelectedMap[$_.id] }).Count }
function Update-SelBadge {
    $sel = @($script:Packages | Where-Object { $script:SelectedMap[$_.id] })
    $c = $sel.Count
    $mb = 0; foreach ($x in $sel) { if ($x.size_mb_approx) { $mb += [int]$x.size_mb_approx } }
    $sizeTxt = if ($mb -ge 1024) { '~{0:N1} GB' -f ($mb/1024) } else { "~$mb MB" }
    $modeTxt = if ($script:ManageMode) { 'Uninstall Mode' } else { 'Install Mode' }
    $TxtSelBadge.Text = if ($c -eq 1) { "$modeTxt • 1 selected • $sizeTxt" } else { "$modeTxt • $c selected • $sizeTxt" }
    Update-ModeButtons
    $hint2 = $Win.FindName('TxtModeHint')
    if ($hint2 -and -not $script:BatchRunning) {
        if ($c -gt 0 -and $script:ManageMode) { $hint2.Text = "$c app(s) ticked. Click UNINSTALL MODE again (above) to start uninstalling, or Update Selected (top) to update." }
        elseif ($c -gt 0) { $hint2.Text = "$c app(s) ticked. Click INSTALL MODE again (above) to start installing them together." }
        elseif ($script:ManageMode) { $hint2.Text = 'Tick installed apps, then click UNINSTALL MODE again to start uninstalling.' }
        else { $hint2.Text = 'Tick new apps, then click INSTALL MODE again to start installing.' }
    }
}

function Render-Categories {
    $PanelCategories.Children.Clear()
    $cmb = $Win.FindName('CmbCategory')
    if ($cmb -and $cmb.Items.Count -eq 0) {
        foreach ($c0 in @('All','SLT Essential Tools','SLT Tools Hub (400+)') + @($script:Packages | Where-Object { $_.category -ne 'SLT Essential Tools' } | Select-Object -ExpandProperty category -Unique | Sort-Object) + @('Web Tools (Online)')) {
            $it = New-Object Windows.Controls.ComboBoxItem; $it.Content = $c0; $it.Tag = $c0; [void]$cmb.Items.Add($it)
        }
        $cmb.SelectedIndex = 0
    }
    if ($cmb) { foreach ($it in $cmb.Items) { if ([string]$it.Tag -eq $script:ActiveCategory) { $cmb.SelectedItem = $it; break } } }
    $cats = @('All','SLT Essential Tools','SLT Tools Hub (400+)') + @($script:Packages | Where-Object { $_.category -ne 'SLT Essential Tools' } | Select-Object -ExpandProperty category -Unique | Sort-Object) + @('Web Tools (Online)')
    $catBtnColors = @{
        'All'=@('#059669','#ECFDF5'); 'SLT Essential Tools'=@('#0D9488','#F0FDFA'); 'SLT Tools Hub (400+)'=@('#0369A1','#EFF6FF')
        'Browsers'=@('#0284C7','#F0F9FF'); 'Communication'=@('#7C3AED','#F5F3FF'); 'Developer Tools'=@('#334155','#F1F5F9')
        'Multimedia'=@('#DB2777','#FDF2F8'); 'Office & PDF'=@('#D97706','#FFFBEB'); 'Official Website Only'=@('#475569','#F8FAFC')
        'Operating Systems'=@('#4F46E5','#EEF2FF'); 'Remote Support (Consent)'=@('#DC2626','#FEF2F2'); 'Security'=@('#B91C1C','#FEF2F2')
        'Study'=@('#CA8A04','#FEFCE8'); 'Utilities'=@('#047857','#ECFDF5'); 'Web Tools (Online)'=@('#0F766E','#F0FDFA')
    }
    foreach ($cat in $cats) {
        $btn = New-Object Windows.Controls.Button
        $label = switch($cat){'SLT Tools Hub (400+)'{'Tools Hub 400+'}'SLT Essential Tools'{'Essential'}'Remote Support (Consent)'{'Remote Support'}'Official Website Only'{'Official Sites'}'All'{'All Software'}default{$cat}}
        $n = if ($cat -eq 'All') { $script:Packages.Count } elseif ($cat -eq 'SLT Essential Tools') { @($script:Packages | Where-Object { $_.slt_essential }).Count } elseif ($cat -eq 'SLT Tools Hub (400+)') { $script:ToolsHubTools.Count } elseif ($cat -eq 'Web Tools (Online)') { @($CatalogDoc.web_tools).Count } else { @($script:Packages | Where-Object { $_.category -eq $cat }).Count }
        $btn.Content = "$label   ($n)"
        $btn.Style = $Win.FindResource('SltSideBtn')
        $btn.Tag = $cat
        $cc = if ($catBtnColors.ContainsKey($cat)) { $catBtnColors[$cat] } else { @('#0D9488','#F0FDFA') }
        if ($cat -eq $script:ActiveCategory) {
            $btn.Background  = Br $cc[0]
            $btn.Foreground  = Br '#FFFFFF'
            $btn.BorderBrush = Br $cc[0]
            $btn.BorderThickness = [Windows.Thickness]::new(2)
        } else {
            $btn.Background  = Br $cc[1]
            $btn.Foreground  = Br $cc[0]
            $btn.BorderBrush = Br $cc[0]
            $btn.BorderThickness = [Windows.Thickness]::new(1.2)
        }
        $btn.Add_Click({
            param($s, $e)
            if ($script:BatchRunning) { return }
            $script:ActiveCategory = [string]$s.Tag
            Render-Categories
            Render-Cards
        })
        [void]$PanelCategories.Children.Add($btn)
    }
}


function Set-ModeButtonText {
    param($Btn,[string]$Text,[string]$Fg)
    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $Text; $tb.TextWrapping = 'Wrap'; $tb.Foreground = Br $Fg; $tb.FontWeight = 'Bold'
    $Btn.Content = $tb
}
function Update-ModeButtons {
    $bi = $Win.FindName('BtnModeInstall'); $bu = $Win.FindName('BtnModeUninstall')
    if (-not $bi -or -not $bu) { return }
    $selCount = Get-SelectedCount
    if ($script:ManageMode) {
        $bu.Background = Br '#B91C1C'; $bu.Foreground = Br '#FFFFFF'; $bu.BorderBrush = Br '#FCA5A5'; $bu.BorderThickness=[Windows.Thickness]::new(2.5); $bu.FontSize=15; $bu.Opacity=1
        if ($selCount -gt 0) { Set-ModeButtonText $bu "UNINSTALL MODE - Click to Uninstall ($selCount)" '#FFFFFF'; $bu.ToolTip = "Click again to start uninstalling $selCount ticked app(s)" }
        else { Set-ModeButtonText $bu 'UNINSTALL MODE  (Active)' '#FFFFFF'; $bu.ToolTip = 'Tick installed apps, then click this button again to uninstall' }
        $bi.Background = Br '#ECFDF5'; $bi.Foreground = Br '#047857'; $bi.BorderBrush = Br '#059669'; $bi.BorderThickness=[Windows.Thickness]::new(1.2); $bi.FontSize=15; $bi.Opacity=0.8
        Set-ModeButtonText $bi 'INSTALL MODE' '#047857'; $bi.ToolTip = 'Switch to Install Mode'
    } else {
        $bi.Background = Br '#059669'; $bi.Foreground = Br '#FFFFFF'; $bi.BorderBrush = Br '#6EE7B7'; $bi.BorderThickness=[Windows.Thickness]::new(2.5); $bi.FontSize=15; $bi.Opacity=1
        if ($selCount -gt 0) { Set-ModeButtonText $bi "INSTALL MODE - Click to Install ($selCount)" '#FFFFFF'; $bi.ToolTip = "Click again to start installing $selCount ticked app(s)" }
        else { Set-ModeButtonText $bi 'INSTALL MODE  (Active)' '#FFFFFF'; $bi.ToolTip = 'Tick new apps, then click this button again to install' }
        $bu.Background = Br '#FEF2F2'; $bu.Foreground = Br '#B91C1C'; $bu.BorderBrush = Br '#B91C1C'; $bu.BorderThickness=[Windows.Thickness]::new(1.2); $bu.FontSize=15; $bu.Opacity=0.8
        Set-ModeButtonText $bu 'UNINSTALL MODE' '#B91C1C'; $bu.ToolTip = 'Switch to Uninstall Mode'
    }
}
function Set-Mode {
    param([bool]$Uninstall)
    if ($script:BatchRunning) { return }
    $script:ManageMode = $Uninstall
    foreach ($k in @($script:SelectedMap.Keys)) { $script:SelectedMap[$k] = $false }
    $installedCount = @($script:InstalledMap.Values | Where-Object { $_ }).Count
    $hint = $Win.FindName('TxtModeHint')
    $hero = $Win.FindName('HeroBar')
    if ($Uninstall) {
        if ($hint) { $hint.Text = "UNINSTALL MODE is ON: $installedCount installed app(s) found. Tick installed apps, then click UNINSTALL MODE again to uninstall (or Update Selected on top)." }
        $TxtProgStatus.Text = 'Uninstall Mode: tick installed apps to Update or Uninstall.'
        $Win.FindName('HeroTitle').Text = 'UNINSTALL MODE - Tick Installed Apps, Remove Together in One Click'
        if ($hero) { $hero.Background = Br '#FEE2E2' }
    } else {
        if ($hint) { $hint.Text = 'INSTALL MODE is ON: tick new apps, then click INSTALL MODE again to install. Already-installed apps are locked here.' }
        $TxtProgStatus.Text = 'Install Mode: tick new apps, then click INSTALL MODE again to start.'
        $Win.FindName('HeroTitle').Text = '100+ Best Software - One Selection, Install Together in One Click'
        if ($hero) { $hero.Background = Th 'Hero' }
    }
    $BtnUpgrade.IsEnabled = $Uninstall
    Update-SelBadge
    if ($hint) { $hint.Text = if ($Uninstall) { "UNINSTALL MODE is ON: $installedCount installed app(s) found. Tick installed apps, then click UNINSTALL MODE again to uninstall (or Update Selected on top)." } else { 'INSTALL MODE is ON: tick new apps, then click INSTALL MODE again to install. Already-installed apps are locked here.' } }
    Render-Cards
}
function Render-THCats {
    $panel=$Win.FindName('PanelTHCats'); if(-not $panel){return}; $panel.Children.Clear()
    $cats=@('All Tools')+@($script:ToolsHubTools | Select-Object -ExpandProperty category -Unique | Sort-Object)
    foreach($cat in $cats){
        $n=if($cat -eq 'All Tools'){$script:ToolsHubTools.Count}else{@($script:ToolsHubTools|Where-Object{$_.category -eq $cat}).Count}
        $btn=New-Object Windows.Controls.Button; $btn.Content="$cat ($n)"; $btn.Style=$Win.FindResource('SltPillBtn'); $btn.Tag=$cat
        if($cat -eq $script:THCategory){$btn.Background=Th 'Accent';$btn.Foreground=Br '#FFFFFF';$btn.BorderBrush=Th 'Accent'}
        $btn.Add_Click({param($s2,$e2) $script:THCategory=[string]$s2.Tag; Render-THCats; Render-Cards})
        [void]$panel.Children.Add($btn)
    }
}
function Download-ToolsHubMobile {
    $url='https://smartlifeteck.com/wp-content/plugins/slt-tools-hub/assets/pwa/SLT-Tools.apk'
    $dst=Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads\SLT-Tools.apk'
    try{
        $wc=New-Object System.Net.WebClient
        $wc.DownloadFileAsync([Uri]$url,$dst)
        $wc.Add_DownloadFileCompleted({ [System.Windows.MessageBox]::Show("SLT Tools Hub mobile app downloaded to Downloads folder.`nSend SLT-Tools.apk to your phone and install it.","SLT Smart Install","OK","Information")|Out-Null })
        [System.Windows.MessageBox]::Show("Downloading SLT Tools Hub mobile app (APK) to your Downloads folder...","SLT Smart Install","OK","Information")|Out-Null
    }catch{ [System.Windows.MessageBox]::Show("Download failed: $($_.Exception.Message)","SLT Smart Install","OK","Warning")|Out-Null }
}
$script:ToolWebView=$null
function Open-ToolInside {
    param([string]$Name,[string]$Url)
    $viewer=$Win.FindName('ToolViewer'); $host_=$Win.FindName('ToolHost')
    $Win.FindName('TxtToolName').Text=$Name; $Win.FindName('TxtToolUrl').Text=$Url
    $viewer.Visibility='Visible'
    try{
        if(-not $script:ToolWebView){
            $wvDir=Join-Path $AppRoot 'Assets\webview2'
            [void][Reflection.Assembly]::LoadFrom((Join-Path $wvDir 'Microsoft.Web.WebView2.Core.dll'))
            [void][Reflection.Assembly]::LoadFrom((Join-Path $wvDir 'Microsoft.Web.WebView2.Wpf.dll'))
            $script:ToolWebView=New-Object Microsoft.Web.WebView2.Wpf.WebView2
            $host_.Child=$script:ToolWebView
            $udf=Join-Path $env:LOCALAPPDATA 'SmartLifeTeck\SmartInstallWebView2'
            $envTask=[Microsoft.Web.WebView2.Core.CoreWebView2Environment]::CreateAsync($null,$udf,$null)
            $script:ToolWebView.EnsureCoreWebView2Async($envTask.Result) | Out-Null
        }
        $script:ToolWebView.Source=[Uri]$Url
    }catch{
        # Fallback: WPF WebBrowser still inside same window (never external browser)
        try{ $wb=New-Object Windows.Controls.WebBrowser; $host_.Child=$wb; $wb.Navigate($Url) }catch{ Write-UiLog "Tool viewer failed: $($_.Exception.Message)" }
    }
}

$script:CardRefs = @{}
$script:IconCache = @{}
function Update-CardSelectionVisual {
    param([string]$Id)
    $card = $script:CardRefs[$Id]
    if (-not $card) { return }
    $sel = [bool]$script:SelectedMap[$Id]
    if ($sel -and $script:ManageMode) { $card.BorderBrush = Br '#B91C1C'; $card.Background = Br '#FEE2E2'; $card.BorderThickness=[Windows.Thickness]::new(2.5) }
    elseif ($sel) { $card.BorderBrush = Br '#059669'; $card.Background = Th 'CardSel'; $card.BorderThickness=[Windows.Thickness]::new(2.5) }
    else { $card.BorderBrush = Th 'Border'; $card.Background = Th 'Card'; $card.BorderThickness=[Windows.Thickness]::new(1.5) }
}
$script:LastCardWidth = 0
function Get-CardWidth {
    # Responsive: cards stretch to fill the whole window width - no empty right column.
    $avail = $WrapCards.ActualWidth
    if ($avail -lt 200) { $avail = [math]::Max(320, $Win.ActualWidth - 252 - 40) }
    $cols = [math]::Max(1, [math]::Floor(($avail + 10) / 232))
    return [math]::Floor(($avail - ($cols * 10)) / $cols)
}
function Render-Cards {
    if ($TxtSearch.Text -eq '🔍 Search apps...') { $script:SearchQ = '' } else { $script:SearchQ = $TxtSearch.Text.Trim() }
    $script:CardW = Get-CardWidth
    $script:LastCardWidth = $script:CardW
    $WrapCards.Children.Clear(); $script:CardRefs = @{}
    $q = $script:SearchQ
    $thBar=$Win.FindName('THBar'); if($thBar){$thBar.Visibility=if($script:ActiveCategory -eq 'SLT Tools Hub (400+)'){'Visible'}else{'Collapsed'}}
    if ($script:ActiveCategory -eq 'SLT Tools Hub (400+)') {
        Render-THCats
        # Download options card first
        $dl=New-Object Windows.Controls.Border; $dl.Width=$script:CardW; $dl.Margin=[Windows.Thickness]::new(0,0,10,10); $dl.Padding=[Windows.Thickness]::new(12); $dl.CornerRadius=[Windows.CornerRadius]::new(14); $dl.BorderThickness=[Windows.Thickness]::new(2); $dl.Background=Th 'CardSel'; $dl.BorderBrush=Th 'Accent'
        $dst2=New-Object Windows.Controls.StackPanel
        $dn=New-Object Windows.Controls.TextBlock; $dn.Text='⬇ Get SLT Tools Hub App'; $dn.FontWeight='Bold'; $dn.FontSize=16; $dn.Foreground=Th 'Text'
        $dd2=New-Object Windows.Controls.TextBlock; $dd2.Text='437 free web tools. Download for mobile (Android) or install on this computer - both from here, inside this window.'; $dd2.TextWrapping='Wrap'; $dd2.FontSize=12; $dd2.Foreground=Th 'Desc'; $dd2.Margin=[Windows.Thickness]::new(0,8,0,10)
        $b1=New-Object Windows.Controls.Button; $b1.Content='📱 Download Mobile App (APK)'; $b1.Background=Br '#059669'; $b1.Style=$Win.FindResource('SltActionBtn'); $b1.Margin=[Windows.Thickness]::new(0,0,0,8); $b1.Add_Click({Download-ToolsHubMobile})
        $b2=New-Object Windows.Controls.Button; $b2.Content='🖥 Install on Computer'; $b2.Background=Br '#0369A1'; $b2.Style=$Win.FindResource('SltActionBtn'); $b2.Add_Click({ if(Install-ToolsHubShortcut){[System.Windows.MessageBox]::Show('SLT Tools Hub app installed on Desktop + Start Menu.','SLT Smart Install','OK','Information')|Out-Null} })
        [void]$dst2.Children.Add($dn);[void]$dst2.Children.Add($dd2);[void]$dst2.Children.Add($b1);[void]$dst2.Children.Add($b2); $dl.Child=$dst2; [void]$WrapCards.Children.Add($dl)
        foreach ($tool in $script:ToolsHubTools) {
            if ($script:THCategory -ne 'All Tools' -and $tool.category -ne $script:THCategory) { continue }
            if (-not [string]::IsNullOrWhiteSpace($q)) { $hay="$($tool.name) $($tool.category) $($tool.description) $($tool.aliases -join ' ')"; if ($hay -notlike "*$q*") { continue } }
            $card = New-Object Windows.Controls.Border
            $card.Width=$script:CardW; $card.Margin=[Windows.Thickness]::new(0,0,10,10); $card.Padding=[Windows.Thickness]::new(12)
            $card.CornerRadius=[Windows.CornerRadius]::new(14); $card.BorderThickness=[Windows.Thickness]::new(1.5)
            $card.Background=Th 'Card'; $card.BorderBrush=Th 'Border'; $card.Cursor=[Windows.Input.Cursors]::Hand
            $card.Tag=@([string]$tool.name,[string]$tool.url)
            $st=New-Object Windows.Controls.StackPanel
            $n=New-Object Windows.Controls.TextBlock; $n.Text=$tool.name; $n.FontWeight='Bold'; $n.FontSize=15; $n.Foreground=Th 'Text'; $n.TextWrapping='Wrap'
            $c=New-Object Windows.Controls.TextBlock; $c.Text="🧰 $($tool.category) • SLT Tools Hub"; $c.FontSize=11; $c.Foreground=Th 'Accent'; $c.Margin=[Windows.Thickness]::new(0,3,0,0)
            $dd=New-Object Windows.Controls.TextBlock; $dd.Text=$tool.description; $dd.TextWrapping='Wrap'; $dd.FontSize=12; $dd.Foreground=Th 'Desc'; $dd.Margin=[Windows.Thickness]::new(0,8,0,10); $dd.Height=36
            $b=New-Object Windows.Controls.TextBlock; $b.Text='Open Inside This Window ➜'; $b.FontWeight='Bold'; $b.Foreground=Th 'Accent'; $b.FontSize=13
            [void]$st.Children.Add($n); [void]$st.Children.Add($c); [void]$st.Children.Add($dd); [void]$st.Children.Add($b)
            $card.Child=$st
            $card.Add_MouseLeftButtonUp({ param($s2,$e2) Open-ToolInside -Name $s2.Tag[0] -Url $s2.Tag[1] })
            [void]$WrapCards.Children.Add($card)
        }
        return
    }
    $pkgList = if ($script:ManageMode) { @($script:Packages | Sort-Object @{e={ -not $script:InstalledMap[$_.id] }}, category, name) } else { $script:Packages }
    foreach ($pkg in $pkgList) {
        if ($script:ActiveCategory -eq 'SLT Essential Tools') { if (-not $pkg.slt_essential) { continue } } elseif ($script:ActiveCategory -ne 'All' -and $pkg.category -ne $script:ActiveCategory) { continue }
        if (-not [string]::IsNullOrWhiteSpace($q)) {
            $hay = "$($pkg.name) $($pkg.category) $($pkg.publisher) $($pkg.summary) $($pkg.id)"
            if ($hay -notlike "*$q*") { continue }
        }

        $isSel  = [bool]$script:SelectedMap[$pkg.id]
        $status = [string]$script:StatusMap[$pkg.id]
        $pal    = if ($CatColors.ContainsKey($pkg.category)) { $CatColors[$pkg.category] } else { @('#ECFDF5', '#0F766E') }

        $card = New-Object Windows.Controls.Border
        $card.Width = $script:CardW
        $card.Margin = [Windows.Thickness]::new(0, 0, 10, 10)
        $card.Padding = [Windows.Thickness]::new(11)
        $card.CornerRadius = [Windows.CornerRadius]::new(12)
        $card.BorderThickness = [Windows.Thickness]::new(1.5)
        $card.Background = if ($isSel) { Th 'CardSel' } else { Th 'Card' }
        $card.BorderBrush = if ($isSel) { Br '#0D9488' } else { Th 'Border' }
        $card.RenderTransformOrigin = [Windows.Point]::new(0.5,0.5)
        $card.RenderTransform = New-Object Windows.Media.ScaleTransform(1,1)
        $card.Add_MouseEnter({ param($s2,$e2) $s2.RenderTransform.ScaleX=1.025; $s2.RenderTransform.ScaleY=1.025; if ($s2.Effect) { $s2.Effect.Opacity=0.22; $s2.Effect.BlurRadius=18 } })
        $card.Add_MouseLeave({ param($s2,$e2) $s2.RenderTransform.ScaleX=1; $s2.RenderTransform.ScaleY=1; if ($s2.Effect) { $s2.Effect.Opacity=0.06; $s2.Effect.BlurRadius=10 } })
        $card.Cursor = [Windows.Input.Cursors]::Hand
        $card.Tag = $pkg.id
        $script:CardRefs[$pkg.id] = $card

        $sh = New-Object Windows.Media.Effects.DropShadowEffect
        $sh.BlurRadius = 10; $sh.ShadowDepth = 1.5; $sh.Opacity = 0.06
        $card.Effect = $sh

        $stack = New-Object Windows.Controls.StackPanel

        # Top Row: Icon + Name + Checkbox
        $top = New-Object Windows.Controls.DockPanel
        $ico = New-Object Windows.Controls.Border
        $ico.Width = 36; $ico.Height = 36; $ico.CornerRadius = [Windows.CornerRadius]::new(10)
        $ico.Background = Br $pal[0]; $ico.Margin = [Windows.Thickness]::new(0, 0, 10, 0)
        [Windows.Controls.DockPanel]::SetDock($ico, 'Left')
        $icoTxt = New-Object Windows.Controls.TextBlock
        $parts = ($pkg.name -split '\s+')
        $icoTxt.Text = if ($parts.Count -ge 2) { ($parts[0].Substring(0,1) + $parts[1].Substring(0,1)).ToUpper() } else { $pkg.name.Substring(0, [Math]::Min(2, $pkg.name.Length)).ToUpper() }
        $icoTxt.Foreground = Br $pal[1]; $icoTxt.FontWeight = 'Bold'; $icoTxt.FontSize = 13
        $icoTxt.HorizontalAlignment = 'Center'; $icoTxt.VerticalAlignment = 'Center'
        $iconPath = Join-Path $AppRoot ("Assets\icons\" + $pkg.id + ".png")
        if (Test-Path -LiteralPath $iconPath) {
            $img = New-Object Windows.Controls.Image
            if ($script:IconCache.ContainsKey($pkg.id)) { $bmp = $script:IconCache[$pkg.id] }
            else { $bmp = New-Object Windows.Media.Imaging.BitmapImage; $bmp.BeginInit(); $bmp.UriSource = [Uri]$iconPath; $bmp.CacheOption = 'OnLoad'; $bmp.DecodePixelWidth = 72; $bmp.EndInit(); try{$bmp.Freeze()}catch{}; $script:IconCache[$pkg.id] = $bmp }
            $img.Source = $bmp; $img.Stretch = 'Uniform'; $img.Margin = [Windows.Thickness]::new(4)
            $ico.Background = Br '#FFFFFF'; $ico.Child = $img
        } else { $ico.Child = $icoTxt }
        [void]$top.Children.Add($ico)

        $chk = New-Object Windows.Controls.CheckBox
        $chk.IsChecked = $isSel
        # Checkbox ONLY where multi-install is supported. Browse-only and
        # already-installed-for-install cards cannot be ticked for install;
        # installed apps stay tickable so Uninstall/Update still work.
        $chk.IsEnabled = if ($script:ManageMode) { [bool]($script:InstalledMap[$pkg.id] -and $pkg.uninstall_supported -ne $false) } else { [bool](($pkg.multi_install -or $pkg.consent_only) -and -not $script:InstalledMap[$pkg.id]) }
        if ($pkg.browse_only) { $chk.Visibility = 'Collapsed' }  # browse-only (incl. Operating Systems): NO checkbox at all
        $chk.ToolTip = if ($pkg.category -eq 'Operating Systems') { 'Operating system - official website only, no checkbox, no multi-install' } elseif ($pkg.browse_only) { 'Official website only - no multi-install' } elseif ($script:InstalledMap[$pkg.id] -and -not $script:ManageMode) { 'Already Installed - locked in Install Mode. Switch to Uninstall Mode (left sidebar) to Update/Uninstall.' } elseif ($script:InstalledMap[$pkg.id]) { 'Installed - tick to Update or Uninstall' } elseif ($pkg.winget_verification -eq 'candidate_unverified') { 'Candidate WinGet ID - pending Dell winget show verification (dev only, not customer release)' } else { 'Tick to install together with other apps' }
        $chk.VerticalAlignment = 'Center'; $chk.LayoutTransform = New-Object Windows.Media.ScaleTransform(1.5,1.5); $chk.Margin = [Windows.Thickness]::new(8,0,4,0)
        $chk.Tag = $pkg.id
        [Windows.Controls.DockPanel]::SetDock($chk, 'Right')
        $chkHandler = {
            param($s, $e)
            if ($script:BatchRunning) { return }
            $pid2 = [string]$s.Tag
            $script:SelectedMap[$pid2] = [bool]$s.IsChecked
            Update-CardSelectionVisual -Id $pid2
            Update-SelBadge
        }
        $chk.Add_Checked($chkHandler)
        $chk.Add_Unchecked($chkHandler)
        [void]$top.Children.Add($chk)

        $card.Tag = @{ Id=$pkg.id; Chk=$chk }
        $titleBox = New-Object Windows.Controls.StackPanel
        $tName = New-Object Windows.Controls.TextBlock
        $tName.Text = $pkg.name; $tName.FontWeight = 'Bold'; $tName.FontSize = 13; $tName.Foreground = Th 'Text'
        $tName.TextTrimming = 'CharacterEllipsis'
        $tPub = New-Object Windows.Controls.TextBlock
        $tPub.Text = "$($pkg.publisher) | $($pkg.category)"; $tPub.FontSize = 11; $tPub.Foreground = Th 'Sub'
        $tPub.TextTrimming = 'CharacterEllipsis'
        [void]$titleBox.Children.Add($tName)
        [void]$titleBox.Children.Add($tPub)
        [void]$top.Children.Add($titleBox)
        [void]$stack.Children.Add($top)

        # Description
        $desc = New-Object Windows.Controls.TextBlock
        $desc.Text = $pkg.summary
        $desc.TextWrapping = 'Wrap'
        $desc.FontSize = 12
        $desc.Foreground = Th 'Desc'
        $desc.Height = 32
        $desc.Margin = [Windows.Thickness]::new(0, 8, 0, 8)
        [void]$stack.Children.Add($desc)

        # Footer Row: License + Live Status Pill
        $foot = New-Object Windows.Controls.DockPanel; $foot.LastChildFill = $false
        $lic = New-Object Windows.Controls.TextBlock
        $lic.Text = $(if ($pkg.slt_essential) { '⭐ ' } else { '' }) + $(if ($pkg.size_mb_approx) { "~$($pkg.size_mb_approx) MB" } else { $pkg.category }); $lic.ToolTip = $pkg.license; $lic.FontSize = 10.5; $lic.Foreground = Br '#64748B'; $lic.VerticalAlignment = 'Center'
        [Windows.Controls.DockPanel]::SetDock($lic, 'Left')
        [void]$foot.Children.Add($lic)

        $stBdr = New-Object Windows.Controls.Border
        $stBdr.CornerRadius = [Windows.CornerRadius]::new(9); $stBdr.Padding = [Windows.Thickness]::new(8, 2, 8, 2)
        [Windows.Controls.DockPanel]::SetDock($stBdr, 'Right')
        $stTxt = New-Object Windows.Controls.TextBlock
        $stTxt.Text = $status; $stTxt.FontSize = 10.5; $stTxt.FontWeight = 'Bold'
        $status = if ($script:InstalledMap[$pkg.id] -and $status -eq 'Ready') { 'Installed' } else { $status }
        if ($status -eq 'Installed' -or $status -like 'Verified*' -or $status -like 'Uninstalled*') {
            $stBdr.Background = Br '#DCFCE7'; $stTxt.Foreground = Br '#166534'
        } elseif ($status -like 'Failed*') {
            $stBdr.Background = Br '#FEE2E2'; $stTxt.Foreground = Br '#991B1B'
        } elseif ($status -like 'Running*') {
            $stBdr.Background = Br '#FEF3C7'; $stTxt.Foreground = Br '#92400E'
        } else {
            $stBdr.Background = Br '#F1F5F9'; $stTxt.Foreground = Br '#475569'
        }
        $stBdr.Child = $stTxt
        [void]$foot.Children.Add($stBdr)
        [void]$stack.Children.Add($foot)

        $card.Child = $stack
        if ($script:ManageMode -and -not $script:InstalledMap[$pkg.id]) { $card.Opacity = 0.5 }
        if ($script:ManageMode -and $isSel) { $card.BorderBrush = Br '#B91C1C'; $card.Background = Br '#FEE2E2' }
        $card.Add_MouseLeftButtonUp({
            param($s, $e)
            if ($e.OriginalSource -is [Windows.Controls.CheckBox]) { return }
            $src = $e.OriginalSource
            while ($src -and -not ($src -is [Windows.Controls.CheckBox])) { $src = [Windows.Media.VisualTreeHelper]::GetParent($src) }
            if ($src) { return }
            $pid2 = if ($s.Tag -is [hashtable]) { [string]$s.Tag.Id } else { [string]$s.Tag }
            $pkg2 = $script:Packages | Where-Object { $_.id -eq $pid2 } | Select-Object -First 1
            if ($pkg2.browse_only) {
                Write-UiLog "Opening official website: $($pkg2.name)"
                Start-Process $pkg2.url
                return
            }
            if ($script:InstalledMap[$pid2] -and -not $script:ManageMode) { Write-UiLog "$($pkg2.name) is already Installed - locked for Install. Switch to Uninstall Mode (left sidebar) to Update/Uninstall."; return }
            if ($script:ManageMode -and -not $script:InstalledMap[$pid2]) { Write-UiLog "$($pkg2.name) is not installed - switch to Install Mode (left sidebar) to tick it."; return }
            if ($script:BatchRunning) { return }
            if (-not ($pkg2.multi_install -or $pkg2.consent_only)) { return }
            $script:SelectedMap[$pid2] = (-not [bool]$script:SelectedMap[$pid2])
            $cr = $script:CardRefs[$pid2]
            if ($cr -and $cr.Tag -is [hashtable] -and $cr.Tag.Chk) { $cr.Tag.Chk.IsChecked = [bool]$script:SelectedMap[$pid2] }
            Update-CardSelectionVisual -Id $pid2
            Update-SelBadge
        })
        [void]$WrapCards.Children.Add($card)
    }
    # Web Tools (Online): no install, no checkbox - click opens browser.
    if ($script:ActiveCategory -eq 'All' -or $script:ActiveCategory -eq 'Web Tools (Online)') {
        foreach ($wt in @($CatalogDoc.web_tools)) {
            if (-not [string]::IsNullOrWhiteSpace($q) -and "$($wt.name) $($wt.summary)" -notlike "*$q*") { continue }
            $wcard = New-Object Windows.Controls.Border
            $wcard.Width = $script:CardW; $wcard.Margin = [Windows.Thickness]::new(0,0,10,10)
            $wcard.Padding = [Windows.Thickness]::new(11); $wcard.CornerRadius = [Windows.CornerRadius]::new(12)
            $wcard.BorderThickness = [Windows.Thickness]::new(1.5); $wcard.Background = Br '#F0FDFA'
            $wcard.BorderBrush = Br '#99F6E4'; $wcard.Cursor = [Windows.Input.Cursors]::Hand; $wcard.Tag = $wt.url
            $wstack = New-Object Windows.Controls.StackPanel
            $wname = New-Object Windows.Controls.TextBlock
            $wname.Text = $wt.name; $wname.FontWeight = 'Bold'; $wname.FontSize = 13.5; $wname.Foreground = Br '#0F172A'; $wname.TextWrapping = 'Wrap'
            $wcat = New-Object Windows.Controls.TextBlock
            $wcat.Text = 'Web Tools (Online) - No Install'; $wcat.FontSize = 11; $wcat.Foreground = Br '#0F766E'
            $wdesc = New-Object Windows.Controls.TextBlock
            $wdesc.Text = $wt.summary; $wdesc.TextWrapping = 'Wrap'; $wdesc.FontSize = 11.5; $wdesc.Foreground = Br '#475569'; $wdesc.Margin = [Windows.Thickness]::new(0,8,0,0)
            [void]$wstack.Children.Add($wname); [void]$wstack.Children.Add($wcat); [void]$wstack.Children.Add($wdesc)
            $wcard.Child = $wstack
            $wcard.Add_MouseLeftButtonUp({ param($s,$e) Start-Process ([string]$s.Tag) })
            [void]$WrapCards.Children.Add($wcard)
        }
    }
}

function Apply-IncomingArg {
    param([string]$ArgVal)
    $parsed = Parse-IncomingPackageIds -ArgText $ArgVal
    if ($parsed.Valid.Count -gt 0) {
        foreach ($k in @($script:SelectedMap.Keys)) { $script:SelectedMap[$k] = $false }
        foreach ($id in $parsed.Valid) { $pp = $ApprovedById[$id.ToLowerInvariant()]; if ($pp.multi_install -or $pp.consent_only) { $script:SelectedMap[$id] = $true } }
        Update-SelBadge
        Render-Cards
        Write-UiLog "Loaded $($parsed.Valid.Count) verified app(s) from smartlifeteck.com. Review cards, then click INSTALL MODE again to start."
    }
    if ($parsed.Rejected.Count -gt 0) {
        $rej = ($parsed.Rejected -join ', ')
        Write-UiLog "Ignored $($parsed.Rejected.Count) app ID(s) not in the SLT approved catalog: $rej"
        [System.Windows.MessageBox]::Show(
            "These app IDs are not in the SLT approved catalog and were ignored:`n$rej",
            "SLT Smart Installer", "OK", "Warning") | Out-Null
    }
}


function Test-IsElevated {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Get-FriendlyExitReason {
    param([int]$Code)
    # 0x8A15007D: WinGet refuses user-scope/portable packages from an admin context.
    if ($Code -eq -1978335107) { return 'needs normal (non-admin) mode - close this app and run it normally, not as administrator' }
    if ($Code -eq -1978335212) { return 'not found in the WinGet catalog - catalog update needed, please tell Smart Life Teck' }
    return ''
}

function Install-ToolsHubShortcut {
    # Complete app experience: Edge/Chrome --app window (no address bar/tabs),
    # final SLT logo icon, Desktop + Start Menu. Falls back to .url only if no Chromium browser.
    $desktop = [Environment]::GetFolderPath('Desktop')
    $startMenu = Join-Path ([Environment]::GetFolderPath('Programs')) 'SLT Tools Hub.lnk'
    $lnk = Join-Path $desktop 'SLT Tools Hub.lnk'
    $appDir = Join-Path $env:LOCALAPPDATA 'SmartLifeTeck\ToolsHubApp'
    if (-not (Test-Path $appDir)) { New-Item -ItemType Directory -Path $appDir -Force | Out-Null }
    $icoDst = Join-Path $appDir 'slt-tools-hub.ico'
    Copy-Item -LiteralPath (Join-Path $AppRoot 'Assets\slt-tools-hub.ico') -Destination $icoDst -Force
    $browser = $null
    foreach ($cand in @("$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe","${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe","$env:ProgramFiles\Google\Chrome\Application\chrome.exe","${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe")) {
        if (Test-Path -LiteralPath $cand) { $browser = $cand; break }
    }
    if ($browser) {
        $shell = New-Object -ComObject WScript.Shell
        foreach ($target in @($lnk, $startMenu)) {
            $sc = $shell.CreateShortcut($target)
            $sc.TargetPath = $browser
            $sc.Arguments = "--app=https://smartlifeteck.com/tools-hub/ --user-data-dir=`"$appDir\Profile`""
            $sc.IconLocation = "$icoDst,0"
            $sc.Description = 'SLT Tools Hub - 437 free web tools by Smart Life Teck'
            $sc.WorkingDirectory = $appDir
            $sc.Save()
        }
        $old = Join-Path $desktop 'SLT Tools Hub.url'
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
        return (Test-Path -LiteralPath $lnk)
    }
    $content = "[InternetShortcut]`r`nURL=https://smartlifeteck.com/tools-hub/`r`nIconFile=$icoDst`r`nIconIndex=0`r`n"
    Set-Content -LiteralPath (Join-Path $desktop 'SLT Tools Hub.url') -Value $content -Encoding ASCII
    return $true
}
function Remove-ToolsHubApp {
    foreach ($f in @((Join-Path ([Environment]::GetFolderPath('Desktop')) 'SLT Tools Hub.lnk'),
                     (Join-Path ([Environment]::GetFolderPath('Desktop')) 'SLT Tools Hub.url'),
                     (Join-Path ([Environment]::GetFolderPath('Programs')) 'SLT Tools Hub.lnk'))) {
        if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force }
    }
}

# ---- Beautiful branded action popup: review -> Start -> overall + per-app % ----
$script:ProgWin=$null; $script:ProgRows=@{}; $script:ProgOverall=$null; $script:ProgOverallTxt=$null; $script:ProgTitle=$null
function Format-SizeMB([int]$Mb){ if($Mb -ge 1024){ return ('~{0:N1} GB' -f ($Mb/1024)) }; return "~$Mb MB" }
function Show-ActionPopup {
    param([string]$Action,$Pkgs,[string]$LicenceNote)
    $mb=0; foreach($x in $Pkgs){ if($x.size_mb_approx){$mb+=[int]$x.size_mb_approx} }
    $estMin=[math]::Max(1,[math]::Ceiling(($mb/6.0 + $Pkgs.Count*25)/60))
    $verb=switch($Action){'install'{'Install'}'upgrade'{'Update'}default{'Uninstall'}}
    # v2.13 popup follows selected theme + colourful action accent
    $thWin=$script:Themes[(Resolve-ThemeName)]['Win']; $thCard=$script:Themes[(Resolve-ThemeName)]['Card']
    $thText=$script:Themes[(Resolve-ThemeName)]['Text']; $thDesc=$script:Themes[(Resolve-ThemeName)]['Desc']
    $thBorder=$script:Themes[(Resolve-ThemeName)]['Border']; $thHeader=$script:Themes[(Resolve-ThemeName)]['Header']
    $thAccent=$script:Themes[(Resolve-ThemeName)]['Accent']
    $actColor=switch($Action){'install'{'#059669'}'upgrade'{'#0284C7'}default{'#DC2626'}}
    [xml]$px=@"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
 Title="SLT Smart Install - $verb" Width="820" Height="680" WindowStartupLocation="CenterOwner" ResizeMode="NoResize" Background="$thWin">
 <Grid><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <Border Grid.Row="0" Background="$thHeader" BorderBrush="$actColor" BorderThickness="0,0,0,5" Padding="20,14"><StackPanel>
    <TextBlock Name="PopTitle" Text="💎 SLT Smart Install — $verb $($Pkgs.Count) app(s)" Foreground="White" FontSize="18" FontWeight="Bold"/>
    <TextBlock Text="100+ software • 400+ web tools • Smart Life Teck" Foreground="#A7F3D0" FontSize="12" Margin="0,3,0,0"/>
    <TextBlock Name="PopSummary" Foreground="White" FontSize="13" FontWeight="SemiBold" Margin="0,8,0,0"/>
  </StackPanel></Border>
  <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="14,10"><StackPanel Name="PopRows"/></ScrollViewer>
  <Border Grid.Row="2" Padding="18,10" Background="$thCard"><StackPanel>
    <TextBlock Name="PopOverallTxt" Text="Ready — press Start" FontWeight="Bold" FontSize="13" Foreground="$thText"/>
    <ProgressBar Name="PopOverall" Height="16" Minimum="0" Maximum="100" Value="0" Foreground="$actColor" Background="$thBorder" Margin="0,6,0,0"/>
    <TextBlock Name="PopNote" TextWrapping="Wrap" FontSize="12" FontWeight="SemiBold" Foreground="$thDesc" Margin="0,8,0,0"/>
  </StackPanel></Border>
  <Border Grid.Row="3" Background="$thHeader" Padding="18,12"><DockPanel>
    <StackPanel DockPanel.Dock="Left" VerticalAlignment="Center">
      <TextBlock Text="Powered by Smart Life Teck | Developed by Shahzad Khan" Foreground="White" FontSize="11" FontWeight="Bold"/>
      <TextBlock Text="smartlifeteck.com • info@smartlifeteck.com • WhatsApp +966 55 376 0854" Foreground="#A7F3D0" FontSize="11"/>
    </StackPanel>
    <StackPanel Orientation="Horizontal" DockPanel.Dock="Right">
      <Button Name="PopCancel" Content="Cancel" Width="110" Height="42" Margin="0,0,10,0" FontWeight="Bold"/>
      <Button Name="PopStart" Content="▶ Start $verb" Width="170" Height="44" Background="$actColor" Foreground="White" FontWeight="Bold" FontSize="14"/>
    </StackPanel>
  </DockPanel></Border>
 </Grid></Window>
"@
    $w=[Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $px))
    $w.Owner=$Win
    $w.FindName('PopSummary').Text="Selected: $($Pkgs.Count) app(s)  •  Total size: $(Format-SizeMB $mb)  •  Estimated time: ~$estMin minute(s)"
    $w.FindName('PopNote').Text=("⚠ Windows permission popup will appear during $Action - please press Yes. It may appear behind other windows; this window stays on top and flashes to guide you. " + $LicenceNote)
    $rows=$w.FindName('PopRows'); $script:ProgRows=@{}
    # Compact rows: 8-10 apps visible in one window, no scrolling (2 columns when many)
    $cols=if($Pkgs.Count -gt 5){2}else{1}
    $grid=New-Object Windows.Controls.Primitives.UniformGrid; $grid.Columns=$cols
    [void]$rows.Children.Add($grid)
    foreach($pkg in $Pkgs){
        $card=New-Object Windows.Controls.Border; $card.Background=Th 'Card'; $card.CornerRadius=[Windows.CornerRadius]::new(10); $card.Padding=[Windows.Thickness]::new(10,7,10,7); $card.Margin=[Windows.Thickness]::new(0,0,8,7); $card.BorderBrush=Br $actColor; $card.BorderThickness=[Windows.Thickness]::new(1.4)
        $sp=New-Object Windows.Controls.StackPanel
        $top=New-Object Windows.Controls.DockPanel
        $st=New-Object Windows.Controls.TextBlock; $st.Text='Waiting • 0%'; $st.FontSize=11; $st.Foreground=Th 'Sub'; $st.HorizontalAlignment='Right'
        [Windows.Controls.DockPanel]::SetDock($st,'Right'); [void]$top.Children.Add($st)
        $t=New-Object Windows.Controls.TextBlock; $t.Text="$($pkg.name)  •  ~$($pkg.size_mb_approx) MB"; $t.FontWeight='SemiBold'; $t.FontSize=12.5; $t.Foreground=Th 'Text'; $t.TextTrimming='CharacterEllipsis'
        [void]$top.Children.Add($t)
        $bar=New-Object Windows.Controls.ProgressBar; $bar.Height=7; $bar.Minimum=0; $bar.Maximum=100; $bar.Value=0; $bar.Foreground=Br $actColor; $bar.Background=Th 'Border'; $bar.Margin=[Windows.Thickness]::new(0,4,0,0)
        [void]$sp.Children.Add($top); [void]$sp.Children.Add($bar); $card.Child=$sp; [void]$grid.Children.Add($card)
        $script:ProgRows[$pkg.id]=@{Bar=$bar;Txt=$st;Name=$pkg.name;Card=$card}
    }
    $script:ProgWin=$w; $script:ProgOverall=$w.FindName('PopOverall'); $script:ProgOverallTxt=$w.FindName('PopOverallTxt')
    # v2.9 FIX: keep ONE modeless Topmost popup open review -> Start -> live progress -> Done.
    # (v2.7 set DialogResult which CLOSED the window; re-Show() on a closed WPF window fails,
    #  so Shahzad saw no status window - only a black blink.)
    $script:PopupAccepted=$false; $script:PopupCancelled=$false; $script:BatchCancelRequested=$false
    $w.Topmost=$true; $w.ShowInTaskbar=$true
    $w.FindName('PopStart').Add_Click({ $script:PopupAccepted=$true; $script:ProgWin.FindName('PopStart').IsEnabled=$false; $script:ProgWin.FindName('PopStart').Content='Working...'; $script:ProgWin.FindName('PopCancel').Content='Cancel Batch'; $script:ProgOverallTxt.Text='Starting... please watch this window'; [System.Windows.Forms.Application]::DoEvents() })
    $w.FindName('PopCancel').Add_Click({ if(-not $script:PopupAccepted){ $script:PopupCancelled=$true; $script:ProgWin.Close() } elseif(-not $script:PopupDone){ $script:BatchCancelRequested=$true; $script:ProgWin.FindName('PopCancel').IsEnabled=$false; $script:ProgWin.FindName('PopCancel').Content='Cancelling...'; $script:ProgOverallTxt.Text='Cancelling - current app will stop, remaining apps will be Skipped' } })
    $w.Add_Closing({ param($s3,$e3) if($script:PopupAccepted -and -not $script:PopupDone){ $e3.Cancel=$true } })
    $script:PopupDone=$false
    $Win.IsEnabled=$false
    try {
      $w.Show(); $w.Activate(); [System.Windows.Forms.Application]::DoEvents()
      while(-not $script:PopupAccepted -and -not $script:PopupCancelled){ [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 120 }
    } finally { $Win.IsEnabled=$true }
    if(-not $script:PopupAccepted){ $script:ProgWin=$null; return $false }
    $w.Activate(); [System.Windows.Forms.Application]::DoEvents()
    return $true
}
function Update-ActionProgress {
    param([string]$Id,[int]$Pct,[string]$Status,[int]$Done,[int]$Total)
    if(-not $script:ProgWin){ return }
    try{
        if($script:ProgRows.ContainsKey($Id)){ $r=$script:ProgRows[$Id]; $r.Bar.Value=[math]::Min(100,[math]::Max(0,$Pct)); $r.Txt.Text="$Status • $Pct%"
            if($Status -match 'Verified|Uninstalled'){ $r.Txt.Foreground=Br '#059669'; $r.Bar.Foreground=Br '#059669'; if($r.Card){$r.Card.BorderBrush=Br '#059669'} }
            elseif($Status -match 'Failed|Cancelled'){ $r.Txt.Foreground=Br '#DC2626'; $r.Bar.Foreground=Br '#DC2626'; if($r.Card){$r.Card.BorderBrush=Br '#DC2626'} }
            elseif($Status -match 'Skipped'){ $r.Txt.Foreground=Br '#D97706'; $r.Bar.Foreground=Br '#D97706' } }
        $overall=if($Total -gt 0){ [math]::Round((($Done + ($Pct/100.0))*100.0)/$Total) } else {0}
        if($Status -match 'Verified|Uninstalled|Failed'){ $overall=[math]::Round((($Done+1)*100.0)/$Total) }
        $script:ProgOverall.Value=[math]::Min(100,$overall)
        $doneShown=if($Status -match 'Verified|Uninstalled|Failed|Skipped|Cancelled'){$Done+1}else{$Done}; $script:ProgOverallTxt.Text="Overall: $doneShown/$Total done • $overall%"
        [System.Windows.Forms.Application]::DoEvents()
    }catch{}
}
function Close-ActionPopup {
    param([string]$FinalText,[string]$Action='install',[int]$Ok=0,[int]$Fail=0,[int]$Skip=0)
    $verbDone=switch($Action){'install'{'Installed'}'upgrade'{'Updated'}default{'Uninstalled'}}
    $thanks="Successfully $verbDone - Thank you for choosing Smart Life Teck - Developed by Shahzad Khan"
    if($script:ProgWin){ try{
        $script:PopupDone=$true; $script:ProgWin.Topmost=$true; $script:ProgWin.Activate(); Invoke-TaskbarFlash $script:ProgWin
        $script:ProgOverall.Value=100; $script:ProgOverallTxt.Text=$FinalText
        if($Ok -gt 0 -and $Fail -eq 0){
            $script:ProgWin.FindName('PopTitle').Text='🎉 Congratulations!'
            $script:ProgWin.FindName('PopSummary').Text="$Ok software successfully $($verbDone.ToLower()) ✔  •  $Ok OK • $Fail Failed • $Skip Skipped  •  List refreshed automatically"
        } elseif($Ok -gt 0){
            $script:ProgWin.FindName('PopTitle').Text='✅ Finished — some apps need attention'
            $script:ProgWin.FindName('PopSummary').Text="$Ok OK • $Fail Failed • $Skip Skipped — failed apps stay ticked, press Rescan Installed to re-check"
        } else {
            $script:ProgWin.FindName('PopTitle').Text='Finished — nothing completed'
            $script:ProgWin.FindName('PopSummary').Text="$Ok OK • $Fail Failed • $Skip Skipped — press Rescan Installed to see the true list, then try again"
        }
        $script:ProgWin.FindName('PopNote').Text="$thanks  •  smartlifeteck.com"
        $start=$script:ProgWin.FindName('PopStart'); $start.Content='🎉 Thank You'; $start.IsEnabled=$false
        $b=$script:ProgWin.FindName('PopCancel'); $b.Content='✓ Done - Close'; $b.IsEnabled=$true; $b.Add_Click({ $script:ProgWin.Close() })
        [System.Windows.Forms.Application]::DoEvents()
    }catch{} }
    try { if ($Fail -eq 0 -and $Ok -gt 0) { [System.Media.SystemSounds]::Asterisk.Play() } else { [System.Media.SystemSounds]::Exclamation.Play() } } catch {}
    Show-CompletionToast -Title $(if($Ok -gt 0 -and $Fail -eq 0){'🎉 Congratulations! SLT Smart Install'}else{'SLT Smart Install - Finished'}) -Text "$thanks  ($Ok OK, $Fail Failed, $Skip Skipped)"
}

try { Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class SltFlash { [StructLayout(LayoutKind.Sequential)] public struct FLASHWINFO { public uint cbSize; public IntPtr hwnd; public uint dwFlags; public uint uCount; public uint dwTimeout; } [DllImport("user32.dll")] public static extern bool FlashWindowEx(ref FLASHWINFO pwfi); public static void Flash(IntPtr h){ FLASHWINFO f=new FLASHWINFO(); f.cbSize=(uint)Marshal.SizeOf(f); f.hwnd=h; f.dwFlags=3; f.uCount=6; f.dwTimeout=0; FlashWindowEx(ref f); } }' } catch {}
function Invoke-TaskbarFlash { param($Window) try { $h=(New-Object Windows.Interop.WindowInteropHelper($Window)).Handle; [SltFlash]::Flash($h) } catch {} }
function Show-UacNotice {
    # Honest limit: UAC runs on the Windows secure desktop. No app can move it,
    # bring it forward, or press Yes. We only warn clearly, stay topmost, flash.
    param([string]$Action)
    if (Test-IsElevated) { return }
    if (-not $script:ProgWin) { return }
    try {
        $script:ProgWin.Topmost=$true; $script:ProgWin.Activate(); Invoke-TaskbarFlash $script:ProgWin
        for ($n=3; $n -ge 1; $n--) {
            if ($script:BatchCancelRequested) { break }
            $script:ProgOverallTxt.Text = "⚠ Windows permission popup will appear - please press Yes  (starting in $n...)"
            $script:ProgWin.FindName('PopNote').Text = 'If a Windows permission (UAC) popup appears, press Yes. Windows shows it on a secure screen, so this app cannot move it or press Yes for you. If you do not see it, check the taskbar - it may be waiting there.'
            [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 700
        }
        $script:ProgOverallTxt.Text = 'Working... if Windows asks permission, please press Yes'
        [System.Windows.Forms.Application]::DoEvents()
    } catch {}
}
$script:TrayIcon=$null
function Show-CompletionToast {
    param([string]$Title,[string]$Text)
    try {
        if (-not $script:TrayIcon) {
            $script:TrayIcon = New-Object System.Windows.Forms.NotifyIcon
            $icoPath = Join-Path $AppRoot 'Assets\slt-logo.ico'
            if (Test-Path -LiteralPath $icoPath) { $script:TrayIcon.Icon = New-Object System.Drawing.Icon($icoPath) } else { $script:TrayIcon.Icon = [System.Drawing.SystemIcons]::Information }
            $script:TrayIcon.Text = 'SLT Smart Install - Smart Life Teck'; $script:TrayIcon.Visible = $true
        }
        $script:TrayIcon.ShowBalloonTip(6000, $Title, $Text, [System.Windows.Forms.ToolTipIcon]::Info)
    } catch {}
}
function Run-WingetBatch {
    param([ValidateSet('install','upgrade','uninstall')][string]$Action)
    if ($script:BatchRunning) { return }
    $script:BatchRunning = $true
    try { Run-WingetBatchCore -Action $Action }
    catch {
        Write-CrashLog "Batch-$Action" ([string]$_.Exception)
        try { Write-UiLog "Batch error ($Action): $($_.Exception.Message)" } catch {}
        try { if ($script:ProgWin) { $script:PopupDone=$true; $script:ProgWin.Close(); $script:ProgWin=$null } } catch {}
        [System.Windows.MessageBox]::Show("The $Action could not finish, but SLT Smart Install is still open.`n`nPress Rescan Installed to see the true installed list, then try again.","SLT Smart Install","OK","Warning") | Out-Null
        try { Update-InstalledDetection; Render-Cards; Update-SelBadge } catch {}
    }
    finally {
        $script:BatchRunning = $false
try { Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class SltIo { [StructLayout(LayoutKind.Sequential)] public struct IO_COUNTERS { public ulong ReadOperationCount; public ulong WriteOperationCount; public ulong OtherOperationCount; public ulong ReadTransferCount; public ulong WriteTransferCount; public ulong OtherTransferCount; } [DllImport("kernel32.dll")] public static extern bool GetProcessIoCounters(IntPtr h, out IO_COUNTERS c); public static ulong TotalBytes(IntPtr h){ IO_COUNTERS c; return GetProcessIoCounters(h,out c) ? c.ReadTransferCount + c.WriteTransferCount : 0; } }' } catch {}
        $BtnUpgrade.IsEnabled = $script:ManageMode
    }
}
function Run-WingetBatchCore {
    param([ValidateSet('install','upgrade','uninstall')][string]$Action)
    $selPkgs = @($script:Packages | Where-Object { $script:SelectedMap[$_.id] -eq $true -and -not $_.browse_only })
    $specialPkgs = @($selPkgs | Where-Object { $_.special_action -eq 'tools_hub_shortcut' })
    if ($specialPkgs.Count -gt 0 -and $Action -eq 'install') {
        if (Install-ToolsHubShortcut) { $script:StatusMap['SLT.ToolsHubDesktop']='Verified Installed'; $script:InstalledMap['SLT.ToolsHubDesktop']=$true; Write-UiLog 'SLT Tools Hub App installed (own window, final logo). Desktop + Start Menu.' }
        $selPkgs = @($selPkgs | Where-Object { $_.special_action -ne 'tools_hub_shortcut' }); Render-Cards
        if ($selPkgs.Count -eq 0) { $TxtProgStatus.Text='SLT Tools Hub App is ready on Desktop and Start Menu.'; return }
    }
    if ($specialPkgs.Count -gt 0 -and $Action -eq 'uninstall') {
        Remove-ToolsHubApp; $script:StatusMap['SLT.ToolsHubDesktop']='Uninstalled'; $script:InstalledMap['SLT.ToolsHubDesktop']=$false
        $selPkgs = @($selPkgs | Where-Object { $_.special_action -ne 'tools_hub_shortcut' }); Render-Cards
        if ($selPkgs.Count -eq 0) { return }
    }
    if ($Action -eq 'install') {
        $already = @($selPkgs | Where-Object { $script:InstalledMap[$_.id] })
        if ($already.Count -gt 0) {
            Write-UiLog "Already installed, skipped: $(($already | ForEach-Object { $_.name }) -join ', ')"
            $selPkgs = @($selPkgs | Where-Object { -not $script:InstalledMap[$_.id] })
        }
    }
    if ($selPkgs.Count -eq 0) {
        [System.Windows.MessageBox]::Show($(if ($Action -eq 'uninstall') { "Please tick at least one installed app first (Uninstall Mode, left sidebar)." } else { "Please tick at least one app first, then click INSTALL MODE again (already-installed apps are skipped on Install)." }), "SLT Smart Installer", "OK", "Information") | Out-Null
        return
    }
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
        [System.Windows.MessageBox]::Show("Microsoft WinGet (winget.exe) was not found. Update App Installer from Microsoft Store.", "WinGet Missing", "OK", "Error") | Out-Null
        return
    }
    # Enforce catalog flags: uninstall_supported=false is never sent to WinGet.
    if ($Action -eq 'uninstall') {
        $blocked = @($selPkgs | Where-Object { $_.uninstall_supported -eq $false })
        if ($blocked.Count -gt 0) {
            $names = ($blocked | ForEach-Object { $_.name }) -join ', '
            [System.Windows.MessageBox]::Show(
                "Uninstall is not supported for: $names`nThese apps will be skipped.",
                "SLT Smart Installer", "OK", "Warning") | Out-Null
            Write-UiLog "Skipped uninstall (uninstall_supported=false): $names"
            $selPkgs = @($selPkgs | Where-Object { $_.uninstall_supported -ne $false })
            if ($selPkgs.Count -eq 0) { return }
        }
    }

    # Portable/user-scope apps (e.g. Rufus) fail under admin with WinGet 0x8A15007D.
    # Never send them elevated: skip with a clear instruction instead of a raw code.
    if ($Action -ne 'uninstall' -and (Test-IsElevated)) {
        $userScope = @($selPkgs | Where-Object { $_.install_scope -eq 'user' })
        if ($userScope.Count -gt 0) {
            $names = ($userScope | ForEach-Object { $_.name }) -join ', '
            [System.Windows.MessageBox]::Show(
                "$names must install in normal mode, not as administrator.`nThese apps will be skipped now. Close this app, run it normally (without Run as administrator), and install them again.",
                "SLT Smart Installer", "OK", "Warning") | Out-Null
            Write-UiLog "Skipped user-scope app(s) in admin mode (would fail 0x8A15007D): $names"
            $selPkgs = @($selPkgs | Where-Object { $_.install_scope -ne 'user' })
            if ($selPkgs.Count -eq 0) { return }
        }
    }
    # Remote-access apps are explicit opt-in only, never a default pack member.
    if ($Action -ne 'uninstall') {
        $consentPkgs = @($selPkgs | Where-Object { $_.consent_only -eq $true })
        if ($consentPkgs.Count -gt 0) {
            $names = ($consentPkgs | ForEach-Object { $_.name }) -join ', '
            $consent = [System.Windows.MessageBox]::Show(
                "$names allows remote access to this laptop.`nInstall only if you agree to remote support. Continue?",
                "Remote Access Consent", "YesNo", "Warning")
            if ($consent -ne 'Yes') {
                Write-UiLog "Remote-access consent declined; skipped: $names"
                $selPkgs = @($selPkgs | Where-Object { $_.consent_only -ne $true })
                if ($selPkgs.Count -eq 0) { return }
            }
        }
    }
    $nameList = ($selPkgs | ForEach-Object { " - $($_.name)" }) -join "`n"
    $licencePkgs = @($selPkgs | Where-Object { $_.commercial_use -and $_.commercial_use -ne 'Allowed' })
    $licenceNote = ''
    if ($licencePkgs.Count -gt 0) {
        $licenceNote = "`n`nLicence check needed (business use may need a paid licence):`n" +
            (($licencePkgs | ForEach-Object { " - $($_.name): $($_.commercial_use)" }) -join "`n")
    }
    $popupOk = $false
    try { $popupOk = Show-ActionPopup -Action $Action -Pkgs $selPkgs -LicenceNote $licenceNote }
    catch { Write-CrashLog 'ActionPopup' ([string]$_.Exception); [System.Windows.MessageBox]::Show("The review window could not open, so nothing was started.`n`nPlease press Rescan Installed and try again.","SLT Smart Install","OK","Warning")|Out-Null; return }
    if (-not $popupOk) { return }
    Show-UacNotice -Action $Action

    $BtnUpgrade.IsEnabled = $false
    $PrgBar.Value = 0
    $results = @()
    try {
        $idx = 0
        foreach ($pkg in $selPkgs) {
            $idx++
            if ($script:BatchCancelRequested) {
                $st='Skipped (Cancelled)'; $script:StatusMap[$pkg.id]=$st
                $results += [PSCustomObject]@{ PackageId=$pkg.id; Name=$pkg.name; Action=$Action; ExitCode=$null; TimedOut=$false; Status=$st }
                Update-ActionProgress -Id $pkg.id -Pct 100 -Status $st -Done ($idx-1) -Total $selPkgs.Count; continue
            }
            $script:StatusMap[$pkg.id] = "Running $Action..."
            Update-ActionProgress -Id $pkg.id -Pct 2 -Status "Running $Action" -Done ($idx-1) -Total $selPkgs.Count
            $TxtProgStatus.Text = "($idx/$($selPkgs.Count)) Running $Action for $($pkg.name)..."
            Render-Cards
            Write-UiLog "[$($pkg.name)] Executing winget $Action ($($pkg.id))..."

            $argList = @($Action, '--id', $pkg.id, '--exact', '--silent', '--disable-interactivity',
                         '--source', 'winget', '--accept-source-agreements')
            if ($Action -ne 'uninstall') {
                $argList += @('--accept-package-agreements')
            }
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = 'winget.exe'
            $psi.Arguments = ($argList -join ' ')
            $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $true
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError = $true

            $proc = [System.Diagnostics.Process]::Start($psi)
            # Read both streams asynchronously from the start: polling HasExited
            # without reading deadlocks when WinGet fills a pipe buffer.
            $outTask = $proc.StandardOutput.ReadToEndAsync()
            $errTask = $proc.StandardError.ReadToEndAsync()
            $timedOut = $false; $cancelled = $false
            # Smart timeout (Shahzad rule): 100s with NO progress = server/stall, skip to next.
            # Large apps keep going while WinGet is actively working (CPU moving),
            # up to a hard cap (catalog timeout_seconds, default 600, large 1200).
            $stallLimit = 100
            $hardCap = if ($pkg.timeout_seconds) { [int]$pkg.timeout_seconds } elseif ($pkg.large_app) { 1200 } else { 600 }
            $started = Get-Date; $lastProgress = Get-Date; $lastCpu = 0; $lastIo = [uint64]0
            while (-not $proc.HasExited) {
                $now = Get-Date
                try { $cpu = $proc.TotalProcessorTime.TotalSeconds } catch { $cpu = $lastCpu }
                if ($cpu -gt ($lastCpu + 0.05)) { $lastCpu = $cpu; $lastProgress = $now }
                try { $io = [SltIo]::TotalBytes($proc.Handle); if ($io -gt ($lastIo + 65536)) { $lastIo = $io; $lastProgress = $now } } catch {}
                $elapsed = [int]($now - $started).TotalSeconds
                $TxtProgStatus.Text = "($idx/$($selPkgs.Count)) $Action $($pkg.name)... ${elapsed}s (skips if stuck 100s)"
                $expSec=[math]::Max(20,([int]$pkg.size_mb_approx/6)+25); $pct=[math]::Min(95,[math]::Max(3,[int](($elapsed*100)/$expSec)))
                Update-ActionProgress -Id $pkg.id -Pct $pct -Status "$Action... ${elapsed}s" -Done ($idx-1) -Total $selPkgs.Count
                if ($script:BatchCancelRequested) { $cancelled=$true; Write-UiLog "[$($pkg.name)] Cancelled by user; stopping current app."; try{$proc.Kill()}catch{}; break }
                if ((($now - $lastProgress).TotalSeconds -gt $stallLimit -and $elapsed -gt $stallLimit) -or $elapsed -gt $hardCap) {
                    $timedOut = $true
                    Write-UiLog "[$($pkg.name)] No progress / timeout after ${elapsed}s; skipping to next app."
                    try { $proc.Kill() } catch {}
                    break
                }
                [System.Windows.Forms.Application]::DoEvents()
                Start-Sleep -Milliseconds 250
            }
            $proc.WaitForExit()
            $exitCode = if ($timedOut -or $cancelled) { -1 } else { $proc.ExitCode }
            $procOut = ''
            try { $procOut = $outTask.Result + $errTask.Result } catch {}
            if ($procOut) { Write-UiLog $procOut.Trim() }
            $verifyOut = Get-WingetListText -Id $pkg.id
            $isPresent = ($verifyOut -match [Regex]::Escape($pkg.id))

            if ($cancelled) {
                $st = 'Cancelled'
            } elseif ($timedOut) {
                $st = 'Failed (Timeout)'
            } elseif ($Action -eq 'uninstall') {
                $st = if (-not $isPresent) { 'Uninstalled' } else { "Failed ($exitCode)" }
            } elseif ($exitCode -eq 3010 -or $exitCode -eq 1641) {
                $st = if ($isPresent) { 'Verified (Reboot)' } else { "Failed ($exitCode)" }
            } elseif ($exitCode -eq -1978335189 -and $isPresent) {
                # WinGet 0x8A15002B: already installed / no applicable update - verified present.
                $st = 'Verified Installed'
            } elseif ($exitCode -ne 0) {
                # A failed install/upgrade is Failed even if an old copy is present.
                $reason = Get-FriendlyExitReason -Code $exitCode
                $st = if ($reason) { "Failed - $reason" } else { "Failed ($exitCode)" }
            } elseif ($isPresent) {
                $st = 'Verified Installed'
            } else {
                $st = "Failed - not verified, press Rescan"
            }
            $script:StatusMap[$pkg.id] = $st
            Write-UiLog "[$($pkg.name)] $st"
            $results += [PSCustomObject]@{ PackageId = $pkg.id; Name = $pkg.name; Action = $Action; ExitCode = $exitCode; TimedOut = $timedOut; Status = $st }
            $PrgBar.Value = [math]::Round(($idx * 100.0) / $selPkgs.Count, 0)
            Update-ActionProgress -Id $pkg.id -Pct 100 -Status $st -Done ($idx-1) -Total $selPkgs.Count
            Render-Cards
        }
        $repDir = Join-Path $env:LOCALAPPDATA 'SmartLifeTeck\SmartInstaller\Reports'
        if (-not (Test-Path $repDir)) { New-Item -ItemType Directory -Path $repDir -Force | Out-Null }
        $repFile = Join-Path $repDir ("SLT-Report-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".json")
        $results | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $repFile -Encoding UTF8
        # Auto-rescan: badges refresh, successful apps untick themselves (Shahzad feedback)
        Update-InstalledDetection
        foreach($r in $results){ if($r.Status -match 'Verified|Uninstalled'){ $script:SelectedMap[$r.PackageId]=$false; if($Action -eq 'uninstall'){$script:StatusMap[$r.PackageId]='Ready'}else{$script:StatusMap[$r.PackageId]='Installed'} } }
        Render-Cards; Update-SelBadge; $TxtProgStatus.Text = "Completed $Action for $($selPkgs.Count) app(s). Installed list refreshed. Report saved."
        $okCount=@($results|Where-Object{$_.Status -match 'Verified|Uninstalled'}).Count; $failCount=@($results|Where-Object{$_.Status -match '^Failed'}).Count; $skipCount=@($results|Where-Object{$_.Status -match 'Skipped|Cancelled'}).Count
        Close-ActionPopup -FinalText "Done ${Action}: $okCount OK • $failCount Failed • $skipCount Skipped/Cancelled (of $($selPkgs.Count))" -Action $Action -Ok $okCount -Fail $failCount -Skip $skipCount
        Write-UiLog "Saved report: $repFile"
    } finally {
        $BtnUpgrade.IsEnabled = $script:ManageMode
    }
}


$TxtSearch.Add_GotFocus({ if ($TxtSearch.Text -eq '🔍 Search apps...') { $TxtSearch.Text=''; $TxtSearch.Foreground=Br '#0F172A' } })
$TxtSearch.Add_LostFocus({ if ([string]::IsNullOrWhiteSpace($TxtSearch.Text)) { $TxtSearch.Text='🔍 Search apps...'; $TxtSearch.Foreground=Br '#64748B' } })
$script:SearchTimer = New-Object Windows.Threading.DispatcherTimer
$script:SearchTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$script:SearchTimer.Add_Tick({ $script:SearchTimer.Stop(); Render-Cards })
$TxtSearch.Add_TextChanged({
    $script:SearchTimer.Stop(); $script:SearchTimer.Start()
    $q=if ($TxtSearch.Text -eq '🔍 Search apps...') { '' } else { $TxtSearch.Text.Trim() }; $lst=$Win.FindName('LstSuggest'); $pop=$Win.FindName('SearchPopup')
    $lst.Items.Clear()
    if($q.Length -ge 1){
        $hits=@($script:Packages | Where-Object { $_.name -like "*$q*" -or $_.category -like "*$q*" } | Select-Object -First 8)
        foreach($h in $hits){ [void]$lst.Items.Add("$($h.name)  —  $($h.category)") }
        $pop.IsOpen=($hits.Count -gt 0)
    } else { $pop.IsOpen=$false }
})
$Win.FindName('LstSuggest').Add_SelectionChanged({ param($s2,$e2) if($s2.SelectedItem){ $TxtSearch.Text=([string]$s2.SelectedItem -split '  —  ')[0]; $Win.FindName('SearchPopup').IsOpen=$false; Render-Cards } })
foreach($pair in @(@('BtnWeb','https://smartlifeteck.com'),@('BtnMail','mailto:info@smartlifeteck.com'),@('BtnWhats','https://wa.me/966553760854'),@('BtnYT','https://www.youtube.com/@smartlifeteck'),@('BtnIG','https://www.instagram.com/smartlifeteck'),@('BtnFB','https://www.facebook.com/SmartLifeTeckLaptops'),@('BtnTT','https://www.tiktok.com/@smartlifeteck'))){
    $btn=$Win.FindName($pair[0]); $url=$pair[1]
    if($btn){ $btn.Tag=$url; $btn.Add_Click({ param($s3,$e3) Start-Process ([string]$s3.Tag) }) }
}



$Win.FindName('CmbTheme').Add_SelectionChanged({ param($s,$e) $it=$s.SelectedItem; if ($it) { $script:ThemeName=[string]$it.Tag; Apply-Theme; Write-UiLog "Theme: $($script:ThemeName)" } })
$Win.FindName('CmbCategory').Add_SelectionChanged({ param($s,$e) $it=$s.SelectedItem; if ($it -and [string]$it.Tag -ne $script:ActiveCategory) { $script:ActiveCategory=[string]$it.Tag; Render-Categories; Render-Cards } })
# v2.13 dual-purpose: 1st click activates mode; clicking SAME active mode with a selection starts the batch.
$Win.FindName('BtnModeInstall').Add_Click({
    if ($script:BatchRunning) { return }
    if ($script:ManageMode) { Set-Mode -Uninstall $false }
    elseif ((Get-SelectedCount) -gt 0) { Run-WingetBatch -Action 'install' }
    else { Update-SelBadge }
})
$Win.FindName('BtnModeUninstall').Add_Click({
    if ($script:BatchRunning) { return }
    if (-not $script:ManageMode) { Set-Mode -Uninstall $true }
    elseif ((Get-SelectedCount) -gt 0) { Run-WingetBatch -Action 'uninstall' }
    else { Update-SelBadge }
})
$CmbQuickPack.Add_SelectionChanged({
    $item = $CmbQuickPack.SelectedItem
    if ($null -eq $item) { return }
    $tag = [string]$item.Tag
    if ([string]::IsNullOrWhiteSpace($tag)) { return }
    if ($script:ManageMode) { Set-Mode -Uninstall $false }
    foreach ($p in $script:Packages) {
        $script:SelectedMap[$p.id] = ((@($p.presets) -contains $tag) -and $p.multi_install -and -not $script:InstalledMap[$p.id])
    }
    Update-SelBadge
    Render-Cards
    Write-UiLog "Applied Quick Pack: $($item.Content)"
})
$Win.FindName('BtnClearAll').Add_Click({
    foreach ($k in @($script:SelectedMap.Keys)) { $script:SelectedMap[$k] = $false }
    $CmbQuickPack.SelectedIndex = 0
    Update-SelBadge
    Render-Cards
})
$Win.FindName('BtnRescan').Add_Click({
    $btn=$Win.FindName('BtnRescan'); $btn.IsEnabled=$false; $btn.Content='Scanning...'
    [System.Windows.Forms.Application]::DoEvents()
    Update-InstalledDetection
    if(-not $script:ManageMode){ foreach($p in $script:Packages){ if($script:InstalledMap[$p.id]){ $script:SelectedMap[$p.id]=$false } } }
    Render-Cards; Update-SelBadge
    $found=@($script:InstalledMap.Values|Where-Object{$_}).Count
    $TxtProgStatus.Text="Rescan complete: $found installed app(s) marked Installed."
    Write-UiLog "Rescan complete: $found installed app(s) detected."
    $rtb=New-Object Windows.Controls.TextBlock; $rtb.Text='Rescan Installed'; $rtb.TextWrapping='Wrap'; $rtb.TextAlignment='Center'; $btn.Content=$rtb; $btn.IsEnabled=$true
})

$Win.FindName('BtnTHMobile').Add_Click({ Download-ToolsHubMobile })
$Win.FindName('BtnToolMobile').Add_Click({ Download-ToolsHubMobile })
$Win.FindName('BtnTHComputer').Add_Click({ if(Install-ToolsHubShortcut){[System.Windows.MessageBox]::Show('SLT Tools Hub app installed on Desktop + Start Menu.','SLT Smart Install','OK','Information')|Out-Null} })
$Win.FindName('BtnToolComputer').Add_Click({ if(Install-ToolsHubShortcut){[System.Windows.MessageBox]::Show('SLT Tools Hub app installed on Desktop + Start Menu.','SLT Smart Install','OK','Information')|Out-Null} })
$Win.FindName('BtnToolBack').Add_Click({ $Win.FindName('ToolViewer').Visibility='Collapsed' })
$Win.FindName('BtnToolsHub').Add_Click({ $script:ActiveCategory='SLT Tools Hub (400+)'; Render-Categories; Render-Cards; Write-UiLog 'SLT Tools Hub categories inside this window (400+ web tools).' })
$Win.FindName('BtnToolsHubDesktop').Add_Click({
    if (Install-ToolsHubShortcut) {
        $script:StatusMap['SLT.ToolsHubDesktop'] = 'Verified Installed'; $script:InstalledMap['SLT.ToolsHubDesktop'] = $true
        Write-UiLog 'SLT Tools Hub added to Desktop. Double-click the shortcut to open 437 web tools.'
        [System.Windows.MessageBox]::Show("SLT Tools Hub is now on your Desktop.`nDouble-click it anytime to open 437 free web tools.", "SLT Smart Install", "OK", "Information") | Out-Null
        Render-Cards
    }
})

$Win.FindName('BtnCheckUpdate').Add_Click({
    # Future auto-update: signed release manifest on smartlifeteck.com + GitHub Releases.
    # Today: honest version check only, no silent download/install.
    $current='2.14.0-dev'
    try{
        $m=Invoke-RestMethod -Uri 'https://smartlifeteck.com/wp-content/uploads/slt-smart-install-version.json' -TimeoutSec 8
        if($m.version -and $m.version -ne $current){
            $r=[System.Windows.MessageBox]::Show("New version $($m.version) is available (you have $current).`nOpen download page?","SLT Smart Install Update","YesNo","Information")
            if($r -eq 'Yes' -and $m.download_url){ Start-Process $m.download_url }
        } else { [System.Windows.MessageBox]::Show("You are on the latest version ($current).","SLT Smart Install Update","OK","Information") | Out-Null }
    }catch{
        [System.Windows.MessageBox]::Show("Current version: $current`nAuto-update service is being prepared (signed GitHub / Microsoft Store release). Please check smartlifeteck.com for the latest version.","SLT Smart Install Update","OK","Information") | Out-Null
    }
})
$BtnUpgrade.Add_Click({ if (-not $script:ManageMode) { Set-Mode -Uninstall $true; [System.Windows.MessageBox]::Show('Switched to Uninstall Mode. Tick installed apps, then Update Selected.','SLT Smart Install','OK','Information')|Out-Null } else { Run-WingetBatch -Action 'upgrade' } })

foreach ($item in $CmbQuickPack.Items) {
    $tag = [string]$item.Tag
    if (-not [string]::IsNullOrWhiteSpace($tag)) {
        $count = @($script:Packages | Where-Object { @($_.presets) -contains $tag }).Count
        $item.Content = ([string]$item.Content) -replace '\(\d+\)$', "($count)"
    }
}

$script:ScanDone = $false
$WrapCards.Add_SizeChanged({
    if ($WrapCards.Children.Count -eq 0) { return }
    $w = Get-CardWidth
    if ([math]::Abs($w - $script:LastCardWidth) -ge 12) { Render-Cards }
})
$script:SkipSplash = $false
$Win.FindName('LoadingOverlay').Add_MouseLeftButtonUp({ $script:SkipSplash = $true })
function Set-SplashStage { param([int]$Pct,[string]$Text)
    try { $Win.FindName('SplashBar').Value = $Pct; $Win.FindName('TxtSplashPct').Text = "$Pct%"; $Win.FindName('TxtLoading').Text = $Text } catch {}
    [System.Windows.Forms.Application]::DoEvents()
}
$Win.Add_ContentRendered({
    if ($script:ScanDone) { return }; $script:ScanDone = $true
    $overlay = $Win.FindName('LoadingOverlay')
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Set-SplashStage 8 'Checking this computer (model, processor, memory, disk)...'
    $script:HwSummary = Get-HardwareSummary
    try { $Win.FindName('TxtSplashHw').Text = $script:HwSummary; $hwEl=$Win.FindName('TxtHwSummary'); if($hwEl){ $hwEl.Text = "This PC: $($script:HwSummary)"; $hwEl.ToolTip = $script:HwSummary } } catch {}
    Set-SplashStage 25 "Catalog ready: $($script:Packages.Count) software + $($script:ToolsHubTools.Count) web tools. Scanning installed apps..."
    Update-InstalledDetection
    $found = @($script:InstalledMap.Values | Where-Object { $_ }).Count
    Set-SplashStage 88 "Scan complete: $found already-installed app(s) found and marked Installed. Preparing your window..."
    Apply-Theme
    Set-Mode -Uninstall $false
    Set-SplashStage 100 'Ready!'
    if (-not $script:SkipSplash) { Start-Sleep -Milliseconds 180 }
    $overlay.Visibility = 'Collapsed'
    [System.Windows.Forms.Application]::DoEvents()
    Render-Cards
    Write-UiLog "Startup scan finished in $([math]::Round($sw.Elapsed.TotalSeconds,1))s. $($script:HwSummary)"
if (-not [string]::IsNullOrWhiteSpace($LaunchArg)) {
    Apply-IncomingArg -ArgVal $LaunchArg
} else {
    Write-UiLog "SLT Smart Install v2.14.0-dev ready: $($script:Packages.Count) catalog apps, $(@($script:InstalledMap.Values | Where-Object { $_ }).Count) already installed detected, $(@($CatalogDoc.web_tools).Count) web tools online. Tick apps, then click INSTALL MODE again to start."
}

})
[void]$Win.ShowDialog()
