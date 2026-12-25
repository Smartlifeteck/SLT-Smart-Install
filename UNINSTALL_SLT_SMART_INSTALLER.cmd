@echo off
setlocal
title Uninstall SLT Smart Installer
reg delete "HKCU\Software\Classes\sltsmartinstaller" /f >nul 2>&1
del /F /Q "%USERPROFILE%\Desktop\SLT Smart Installer.lnk" >nul 2>&1
echo Uninstalled protocol handler and Desktop shortcut.
pause
