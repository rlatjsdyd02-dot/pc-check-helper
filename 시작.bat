@echo off
rem PC check helper - launcher (ASCII only on purpose)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\PcKit.ps1"
if errorlevel 1 pause
