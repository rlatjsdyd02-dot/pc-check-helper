@echo off
rem Copy the PC check helper to a USB drive (ASCII only on purpose)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\MakeUsb.ps1"
