#requires -version 5.1
<#
  PC 점검 도우미 v2.1
  - USB: "시작.bat"을 더블클릭 → 보고서와 기록은 USB에 저장
  - 인터넷: 명령어 한 줄(run.ps1) → 보고서와 기록은 고객 PC 바탕화면의 "PC점검도우미" 폴더에 저장
#>
param(
    [string]$DataRoot,     # 보고서·기록 저장 위치 (비우면 USB 최상위)
    [switch]$ReportOnly,   # 메뉴 없이 보고서만 만들기 (테스트용)
    [switch]$SelfTest,     # 읽기 전용 기능만 점검 (테스트용, 아무것도 바꾸지 않음)
    [switch]$NoOpen,       # 보고서를 브라우저로 열지 않기
    [switch]$SkipWU        # Windows Update 드라이버 확인 건너뛰기
)

$ErrorActionPreference = 'Continue'
$KitVersion     = '2.1'
$OldDriverYears = 2

if (-not $DataRoot) { $DataRoot = Split-Path $PSScriptRoot -Parent }
$DataRoot  = $DataRoot.TrimEnd('\')   # "E:\" → "E:" (명령줄에서 \" 가 따옴표를 깨뜨리는 것 방지)
$ReportDir = Join-Path $DataRoot '보고서'
$LogDir    = Join-Path $DataRoot '기록'

foreach ($lib in 'Common', 'SystemInfo', 'Performance', 'Health', 'Security', 'Printer', 'Report') {
    . (Join-Path $PSScriptRoot "lib\$lib.ps1")
}

# ---------------------------------------------------------------- 테스트 모드
if ($SelfTest) {
    $u = Get-ConsoleUser
    Write-Host "로그인 사용자: $($u.Name) / $($u.Profile)"
    Write-Host "--- 프로세스 상위 8"
    Get-ProcessGroups | Sort-Object MemBytes -Descending | Select-Object -First 8 Name, Count, Mem, CpuPct, Windows, Protect | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
    Write-Host "--- 시작 프로그램"
    Get-StartupItems | Select-Object State, Desc, Company, Where, Protect | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
    Write-Host "--- 임시 파일"
    Measure-TempTargets (Get-TempTargets) | Select-Object Name, SizeText, FileCount, Blocked | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
    return
}

if ($ReportOnly) {
    Save-BeforeSnapshot
    New-FullReport -CheckWU:(-not $SkipWU) | Out-Null
    return
}

# ---------------------------------------------------------------- 관리자 권한
if (-not (Test-Admin)) {
    Write-Host ' 관리자 권한으로 다시 실행합니다. 확인 창에서 "예"를 눌러 주세요...' -ForegroundColor Yellow
    try {
        Start-Process powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-DataRoot', "`"$DataRoot`"")
        exit
    } catch {
        Write-Host ' 관리자 권한을 받지 못했습니다. 일부 기능이 제한됩니다.' -ForegroundColor Red
        Start-Sleep -Seconds 2
    }
}

try { $Host.UI.RawUI.WindowTitle = "PC 점검 도우미 v$KitVersion" } catch { }

# 처음 실행할 때 작업 전 상태를 남겨 두어, 나중에 보고서에서 전후 비교를 합니다.
Save-BeforeSnapshot

function Show-Dashboard {
    $ram = Get-RamUsage; $drv = Get-SystemDriveInfo; $up = Get-UptimeInfo
    $ramColor = if ($ram.Pct -ge 85) { 'Red' } elseif ($ram.Pct -ge 70) { 'Yellow' } else { 'Green' }
    $drvColor = if ($drv.FreePct -lt 10) { 'Red' } elseif ($drv.FreePct -lt 20) { 'Yellow' } else { 'Green' }
    $upColor  = if ($up.Days -ge 7) { 'Yellow' } else { 'Green' }
    Write-Host '  메모리 ' -NoNewline; Write-Host ("{0}% ({1}/{2})" -f $ram.Pct, (Format-Size $ram.Used), (Format-Size $ram.Total)) -ForegroundColor $ramColor -NoNewline
    Write-Host "   $env:SystemDrive 여유 " -NoNewline; Write-Host ("{0} ({1}%)" -f (Format-Size $drv.Free), $drv.FreePct) -ForegroundColor $drvColor -NoNewline
    Write-Host '   켜진 지 ' -NoNewline; Write-Host $up.Text -ForegroundColor $upColor
    if ($up.Days -ge 7) { Write-Host '  → 오래 켜져 있었습니다. 가능하면 "다시 시작"으로 재부팅을 권합니다.' -ForegroundColor Yellow }
}

while ($true) {
    Clear-Host
    $admin = if (Test-Admin) { '예' } else { '아니요 (일부 기능 제한)' }
    Write-Host '==================================================' -ForegroundColor DarkCyan
    Write-Host "             PC 점검 도우미 v$KitVersion" -ForegroundColor White
    Write-Host '==================================================' -ForegroundColor DarkCyan
    Write-Host "  PC: $env:COMPUTERNAME    관리자 권한: $admin"
    Write-Host "  저장 위치: $DataRoot" -ForegroundColor DarkGray
    Show-Dashboard
    Write-Host ''
    Write-Host '  [점검]' -ForegroundColor Cyan
    Write-Host '   1. 전체 점검 보고서 (작업 전후 비교 포함)'
    Write-Host '  [속도 개선]' -ForegroundColor Cyan
    Write-Host '   2. 메모리 많이 쓰는 프로그램 종료'
    Write-Host '   3. 시작 프로그램 관리 (끄기 / 다시 켜기)'
    Write-Host '   4. 임시 파일 정리'
    Write-Host '  [프린터]' -ForegroundColor Cyan
    Write-Host '   5. 인쇄 막힘 해결 (스풀러 재시작 + 대기열 비우기)'
    Write-Host '   6. Windows 프린터 설정 열기'
    Write-Host '  [안전 / 기타]' -ForegroundColor Cyan
    Write-Host '   7. 복원 지점 만들기 (정리 작업 전 권장)'
    Write-Host '   8. 보고서 폴더 열기'
    Write-Host '   0. 종료'
    Write-Host ''
    $choice = Read-Host '  번호를 고르세요'
    $pause = $true

    switch ($choice.Trim()) {
        '1' {
            $wuAns = Read-Host ' Windows Update에서 드라이버 업데이트도 확인할까요? 인터넷 필요, 최대 2분 (Y/N)'
            New-FullReport -CheckWU:(Test-Yes $wuAns) | Out-Null
        }
        '2' { Invoke-ProcessCleanup }
        '3' { Invoke-StartupManager; $pause = $false }
        '4' { Invoke-TempCleanup }
        '5' { Repair-Spooler }
        '6' { Start-Process 'ms-settings:printers' }
        '7' { New-RestorePoint }
        '8' {
            if (-not (Test-Path -LiteralPath $ReportDir)) { New-Item -ItemType Directory -Path $ReportDir | Out-Null }
            Start-Process explorer.exe "`"$ReportDir`""
        }
        '0' { exit }
        default { Write-Host ' 잘못된 번호입니다.' -ForegroundColor Red }
    }
    if ($pause) {
        Write-Host ''
        Read-Host ' 엔터를 누르면 메뉴로 돌아갑니다' | Out-Null
    }
}
