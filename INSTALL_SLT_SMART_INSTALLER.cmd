@echo off
setlocal
title SLT Smart Installer v2.0.0 - Setup
echo ============================================================
echo   SMART LIFE TECK - SLT SMART INSTALLER v2.0.0 SETUP
echo ============================================================
echo.
set "SRC=%~dp0"
set "DST=%LOCALAPPDATA%\SmartLifeTeck\SmartInstaller"
if not exist "%DST%\Data" mkdir "%DST%\Data"
if not exist "%DST%\Assets" mkdir "%DST%\Assets"
copy /Y "%SRC%SLT-Smart-Installer.ps1" "%DST%\SLT-Smart-Installer.ps1" >nul
copy /Y "%SRC%RUN_SLT_SMART_INSTALLER.cmd" "%DST%\RUN_SLT_SMART_INSTALLER.cmd" >nul
copy /Y "%SRC%UNINSTALL_SLT_SMART_INSTALLER.cmd" "%DST%\UNINSTALL_SLT_SMART_INSTALLER.cmd" >nul
copy /Y "%SRC%Data\approved-catalog.json" "%DST%\Data\approved-catalog.json" >nul
copy /Y "%SRC%Assets\slt-logo.png" "%DST%\Assets\slt-logo.png" >nul
echo [1/3] Installed files to %DST%
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$dst = Join-Path $env:LOCALAPPDATA 'SmartLifeTeck\SmartInstaller'; $ps1 = Join-Path $dst 'SLT-Smart-Installer.ps1'; New-Item -Path 'HKCU:\Software\Classes\sltsmartinstaller\shell\open\command' -Force | Out-Null; Set-ItemProperty -Path 'HKCU:\Software\Classes\sltsmartinstaller' -Name '(Default)' -Value 'URL:SLT Smart Installer Protocol'; Set-ItemProperty -Path 'HKCU:\Software\Classes\sltsmartinstaller' -Name 'URL Protocol' -Value ''; $launchCmd = 'powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File \"' + $ps1 + '\" \"%1\"'; Set-ItemProperty -Path 'HKCU:\Software\Classes\sltsmartinstaller\shell\open\command' -Name '(Default)' -Value $launchCmd; $wsh = New-Object -ComObject WScript.Shell; $lnk = $wsh.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'SLT Smart Installer.lnk')); $lnk.TargetPath = 'powershell.exe'; $lnk.Arguments = '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $ps1 + '"'; $lnk.WorkingDirectory = $dst; $lnk.Description = 'Smart Life Teck - 1-Click Windows Bulk Installer'; $lnk.Save()"
if errorlevel 1 (
  echo [ERROR] Registration failed.
  pause
  exit /b 1
)
echo [2/3] Registered sltsmartinstaller:// protocol for smartlifeteck.com
echo [3/3] Created Desktop shortcut: SLT Smart Installer
echo.
echo Setup complete! Launching SLT Smart Installer v2.0.0...
start "" powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%DST%\SLT-Smart-Installer.ps1"
timeout /t 2 >nul
