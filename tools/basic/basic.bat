@echo off
rem PC 점검 도우미 - 기본 모드 (PowerShell이 없는 PC용, 예: Windows XP 초기 상태)
title PC 점검 도우미 - 기본 모드
set "SPOOLDIR=%SystemRoot%\System32\spool\PRINTERS"

:menu
cls
echo ==================================================
echo        PC 점검 도우미 - 기본 모드
echo ==================================================
echo  이 PC에는 PowerShell이 없어 기본 기능만 쓸 수 있습니다.
echo  (Windows XP는 "Windows Management Framework 2.0"을
echo   설치하면 전체 기능을 쓸 수 있습니다.)
echo.
net session >nul 2>&1
if errorlevel 1 echo  [주의] 관리자 계정이 아니어서 일부 기능이 실패할 수 있습니다.
echo.
echo   1. 인쇄 막힘 해결 (스풀러 재시작 + 대기열 비우기)
echo   2. 설치된 프린터 목록
echo   3. Windows 프린터 추가 창 열기
echo   4. 프린터 폴더 열기
echo   5. 네트워크(IP) 정보 보기
echo   6. 임시 파일 정리 (로그인 사용자 TEMP)
echo   7. DNS 캐시 비우기 (사이트가 안 열릴 때)
echo   0. 종료
echo.
set "CH="
set /p CH=  번호를 고르세요: 
if "%CH%"=="1" goto spooler
if "%CH%"=="2" goto list
if "%CH%"=="3" goto add
if "%CH%"=="4" goto folder
if "%CH%"=="5" goto net
if "%CH%"=="6" goto temp
if "%CH%"=="7" goto dns
if "%CH%"=="0" goto :eof
goto menu

:spooler
echo.
echo  주의: 대기 중인 인쇄물은 모두 삭제됩니다.
set "YN="
set /p YN=  계속할까요? (Y/N): 
if /i not "%YN%"=="Y" goto done
net stop spooler
del /q /f "%SPOOLDIR%\*.*" >nul 2>&1
net start spooler
echo  완료: 테스트 인쇄를 해 보세요.
goto done

:list
echo.
if exist "%SystemRoot%\System32\prnmngr.vbs" (
  cscript //nologo "%SystemRoot%\System32\prnmngr.vbs" -l
) else (
  wmic printer get Name,PortName,DriverName,Default
)
goto done

:add
rundll32 printui.dll,PrintUIEntry /il
goto done

:folder
control printers
goto done

:net
ipconfig /all | more
goto done

:temp
echo.
echo  정리할 폴더: %TEMP%
set "YN="
set /p YN=  사용 중인 파일은 건너뜁니다. 정리할까요? (Y/N): 
if /i not "%YN%"=="Y" goto done
del /f /s /q "%TEMP%\*.*" >nul 2>&1
for /d %%D in ("%TEMP%\*") do rd /s /q "%%D" >nul 2>&1
echo  완료했습니다.
goto done

:dns
ipconfig /flushdns
goto done

:done
echo.
pause
goto menu
