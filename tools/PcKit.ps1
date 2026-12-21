#requires -version 2.0
<#
  PC 점검 도우미 v4.0  (Windows XP ~ 11, 32/64비트, PowerShell 2.0 이상)
  - USB: "시작.bat"을 더블클릭 → 보고서와 기록은 USB에 저장
  - 인터넷: 명령어 한 줄(run.ps1) → 보고서와 기록은 고객 PC 바탕화면의 "PC점검도우미" 폴더에 저장
#>
param(
    [string]$DataRoot,     # 보고서·기록 저장 위치 (비우면 USB 최상위)
    [switch]$ReportOnly,   # 메뉴 없이 보고서만 만들기 (테스트용)
    [switch]$SelfTest,     # 읽기 전용 기능만 점검 (테스트용, 아무것도 바꾸지 않음)
    [switch]$NoOpen,       # 보고서를 브라우저로 열지 않기
    [switch]$SkipWU,       # Windows Update 드라이버 확인 건너뛰기
    [switch]$NoElevate     # 관리자 권한 요청 안 함 (테스트용)
)

$ErrorActionPreference = 'Continue'
$KitVersion     = '4.0'
$OldDriverYears = 2

$ScriptPath = $MyInvocation.MyCommand.Path
$KitDir     = Split-Path -Parent $ScriptPath          # ...\tools
$KitRoot    = Split-Path -Parent $KitDir              # USB 최상위
if (-not $DataRoot) { $DataRoot = $KitRoot }
$DataRoot  = $DataRoot.TrimEnd('\')                   # "E:\" → "E:" (명령줄에서 \" 가 따옴표를 깨뜨리는 것 방지)
$ReportDir = Join-Path $DataRoot '보고서'
$LogDir    = Join-Path $DataRoot '기록'

foreach ($lib in 'Compat', 'Common', 'SystemInfo', 'Performance', 'Health', 'Security', 'Snmp', 'Printer', 'Customer', 'Optimize', 'Report') {
    . (Join-Path $KitDir "lib\$lib.ps1")
}

function Get-RelaunchArgs {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$ScriptPath`"", '-DataRoot', "`"$DataRoot`"")
    return $a
}

# 64비트 Windows에서 32비트 PowerShell로 실행되면 64비트로 다시 실행 (레지스트리·시스템 폴더가 다르게 보이는 문제 방지)
$os = Get-OsInfo
if ($os.Ps32On64) {
    $ps64 = "$env:SystemRoot\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
    if (Test-Path -LiteralPath $ps64) {
        $fwd = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ScriptPath, '-DataRoot', $DataRoot)
        foreach ($sw in 'ReportOnly', 'SelfTest', 'NoOpen', 'SkipWU', 'NoElevate') {
            if ((Get-Variable $sw -ValueOnly).IsPresent) { $fwd += "-$sw" }
        }
        & $ps64 @fwd      # 같은 창에서 64비트로 실행
        exit $LASTEXITCODE
    }
}

# ---------------------------------------------------------------- 테스트 모드
if ($SelfTest) {
    $u = Get-ConsoleUser
    Write-Host "OS: $($os.Caption) / $($os.Family) / $($os.Bits) / PS $($os.PSVersion) / 32on64=$($os.Ps32On64)"
    Write-Host "로그인 사용자: $($u.Name) / $($u.Profile) / TEMP=$(Get-UserTempDir)"
    Write-Host '--- 프로세스 상위 6'
    Get-ProcessGroups | Sort-Object MemBytes -Descending | Select-Object -First 6 Name, Count, Mem, CpuPct, Protect | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
    Write-Host '--- 시작 프로그램'
    Get-StartupItems | Select-Object State, Mode, Desc, Where, Protect | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
    Write-Host '--- 임시 파일'
    Measure-TempTargets (Get-TempTargets) | Select-Object Name, SizeText, FileCount, Blocked | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
    Write-Host '--- 최적화 상태'
    Get-OptimizeStatus | ForEach-Object { Write-Host ("  {0}: {1}" -f $_.K, $_.V) }
    Write-Host '--- 드라이버 폴더 INF'
    Find-DriverInfs | Select-Object -First 10 Model, Folder | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
    return
}

if ($ReportOnly) {
    Save-BeforeSnapshot
    [void](New-FullReport -CheckWU:(-not $SkipWU))
    return
}

# ---------------------------------------------------------------- 관리자 권한
# XP에는 UAC가 없어서 보통 관리자로 로그인합니다. Vista 이상만 권한 요청.
if (-not (Test-Admin) -and $os.IsVistaUp -and -not $NoElevate) {
    Write-Host ' 관리자 권한으로 다시 실행합니다. 확인 창에서 "예"를 눌러 주세요...' -ForegroundColor Yellow
    try {
        Start-Process powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList (Get-RelaunchArgs)
        exit
    } catch {
        Write-Host ' 관리자 권한을 받지 못했습니다. 일부 기능이 제한됩니다.' -ForegroundColor Red
        Start-Sleep -Seconds 2
    }
}

try { $Host.UI.RawUI.WindowTitle = "PC 점검 도우미 v$KitVersion" } catch { }

Save-BeforeSnapshot

function Show-Dashboard {
    $ram = Get-RamUsage; $drv = Get-SystemDriveInfo; $up = Get-UptimeInfo
    $ramColor = if ($ram.Pct -ge 85) { 'Red' } elseif ($ram.Pct -ge 70) { 'Yellow' } else { 'Green' }
    $drvColor = if ($drv.FreePct -lt 10) { 'Red' } elseif ($drv.FreePct -lt 20) { 'Yellow' } else { 'Green' }
    $upColor  = if ($up.Days -ge 7) { 'Yellow' } else { 'Green' }
    Write-Host '  메모리 ' -NoNewline; Write-Host ('{0}% ({1}/{2})' -f $ram.Pct, (Format-Size $ram.Used), (Format-Size $ram.Total)) -ForegroundColor $ramColor -NoNewline
    Write-Host "   $env:SystemDrive 여유 " -NoNewline; Write-Host ('{0} ({1}%)' -f (Format-Size $drv.Free), $drv.FreePct) -ForegroundColor $drvColor -NoNewline
    Write-Host '   켜진 지 ' -NoNewline; Write-Host $up.Text -ForegroundColor $upColor
    if ($up.Days -ge 7) { Write-Host '  → 오래 켜져 있었습니다. 가능하면 "다시 시작"으로 재부팅을 권합니다.' -ForegroundColor Yellow }
    $c = Get-CustomerInfo
    if ($c -and $c.Company) { Write-Host "  고객: $($c.Company) $($c.Person)" -ForegroundColor DarkGray }
}

while ($true) {
    Clear-Host
    $admin = if (Test-Admin) { '예' } else { '아니요 (일부 기능 제한)' }
    Write-Host '==================================================' -ForegroundColor DarkCyan
    Write-Host "             PC 점검 도우미 v$KitVersion" -ForegroundColor White
    Write-Host '==================================================' -ForegroundColor DarkCyan
    Write-Host "  PC: $env:COMPUTERNAME  ($($os.Caption), $($os.Bits))  관리자: $admin"
    Write-Host "  저장 위치: $DataRoot" -ForegroundColor DarkGray
    Show-Dashboard
    Write-Host ''
    Write-Host '  [점검]' -ForegroundColor Cyan
    Write-Host '    1. 전체 점검 보고서 (작업 전후 비교 포함)'
    Write-Host '  [속도 개선]' -ForegroundColor Cyan
    Write-Host '    2. 메모리 많이 쓰는 프로그램 종료'
    Write-Host '    3. 시작 프로그램 관리 (끄기 / 다시 켜기)'
    Write-Host '    4. 임시 파일 정리'
    Write-Host '  [프린터]' -ForegroundColor Cyan
    Write-Host '    5. 프린터 설치 마법사 (IP로 설치 + 테스트 인쇄)'
    Write-Host '    6. 네트워크 프린터 찾기 (모델·토너 잔량)'
    Write-Host '    7. 프린터 연결 방식 바꾸기 (WSD → 고정 IP)'
    Write-Host '    8. 인쇄 막힘 해결 (스풀러 재시작 + 대기열 비우기)'
    Write-Host '    9. Windows 프린터 설정 열기'
    Write-Host '   20. 테스트 페이지 인쇄 (결과 확인)'
    Write-Host '   21. 인쇄 문제 자동 진단 ("인쇄가 안 돼요")'
    Write-Host '  [고객]' -ForegroundColor Cyan
    Write-Host '   10. 고객 정보 입력'
    Write-Host '   11. 고객용 작업 확인서 만들기 (인쇄 / PDF)'
    Write-Host '  [안전 / 기타]' -ForegroundColor Cyan
    Write-Host '   12. 복원 지점 만들기 (정리 작업 전 권장)'
    Write-Host '   13. 보고서 폴더 열기'
    Write-Host '  [최적화] (모두 되돌리기 가능)' -ForegroundColor Cyan
    Write-Host '   14. 빠른 최적화 (한 번에)'
    Write-Host '   15. 최적화 골라서 하기 (조각 모음 포함)'
    Write-Host '   16. 큰 폴더·파일 찾기 (보여 주기만)'
    Write-Host '   17. 시스템 파일 검사·복구 (15~40분)'
    Write-Host '   18. Windows 업데이트 찌꺼기 정리'
    Write-Host '   19. 최적화 되돌리기'
    Write-Host '    0. 종료'
    Write-Host ''
    $choice = ([string](Read-Host '  번호를 고르세요')).Trim()
    $pause = $true

    switch ($choice) {
        '1'  { $wuAns = Read-Host ' Windows Update에서 드라이버 업데이트도 확인할까요? 인터넷 필요, 최대 2분 (Y/N)'; [void](New-FullReport -CheckWU:(Test-Yes $wuAns)) }
        '2'  { Invoke-ProcessCleanup }
        '3'  { Invoke-StartupManager; $pause = $false }
        '4'  { Invoke-TempCleanup }
        '5'  { Invoke-PrinterInstall }
        '6'  { Invoke-PrinterFinder }
        '7'  { Invoke-PrinterPortChange }
        '8'  { Repair-Spooler }
        '9'  { Open-PrinterSettings }
        '10' { Set-CustomerInfo }
        '11' { New-CustomerReport }
        '12' { New-RestorePoint }
        '13' { Initialize-Dir $ReportDir; Start-Process explorer.exe "`"$ReportDir`"" }
        '14' { Invoke-QuickOptimize }
        '15' { Invoke-OptimizeMenu }
        '16' { Find-BigFolders }
        '17' { Invoke-SystemFileCheck }
        '18' { Invoke-ComponentCleanup }
        '19' { Invoke-OptimizeUndo }
        '20' { Invoke-TestPrint }
        '21' { Invoke-PrintDiagnosis }
        '0'  { exit }
        default { Write-Host ' 잘못된 번호입니다.' -ForegroundColor Red }
    }
    if ($pause) {
        Write-Host ''
        [void](Read-Host ' 엔터를 누르면 메뉴로 돌아갑니다')
    }
}
