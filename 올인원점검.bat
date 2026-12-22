@echo off
rem PC check helper - all-in-one check launcher (ASCII only on purpose). Windows XP ~ 11, 32/64-bit.
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" goto basic
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\PcKit.ps1" -AllInOne
if errorlevel 1 pause
goto :eof

:basic
call "%~dp0tools\basic\basic.bat"
