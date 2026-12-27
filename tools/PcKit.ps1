#requires -version 2.0
<#
  PC 점검 도우미 v7.0  (Windows XP ~ 11, 32/64비트, PowerShell 2.0 이상)
  - USB: "시작.bat"을 더블클릭 → 보고서와 기록은 USB에 저장
  - 인터넷: 명령어 한 줄(run.ps1) → 보고서와 기록은 고객 PC 바탕화면의 "PC점검도우미" 폴더에 저장
#>
param(
    [string]$DataRoot,     # 보고서·기록 저장 위치 (비우면 USB 최상위)
    [switch]$ReportOnly,   # 메뉴 없이 보고서만 만들기 (테스트용)
    [switch]$SelfTest,     # 읽기 전용 기능만 점검 (테스트용, 아무것도 바꾸지 않음)
    [switch]$NoOpen,       # 보고서를 브라우저로 열지 않기
    [switch]$SkipWU,       # Windows Update 드라이버 확인 건너뛰기
    [switch]$AllInOne,     # 켜자마자 올인원 점검부터 (올인원점검.bat)
    [switch]$NoElevate     # 관리자 권한 요청 안 함 (테스트용)
)

$ErrorActionPreference = 'Continue'
$KitVersion     = '7.0'
$OldDriverYears = 2

$ScriptPath = $MyInvocation.MyCommand.Path
$KitDir     = Split-Path -Parent $ScriptPath          # ...\tools
$KitRoot    = Split-Path -Parent $KitDir              # USB 최상위
if (-not $DataRoot) { $DataRoot = $KitRoot }
$DataRoot  = $DataRoot.TrimEnd('\')                   # "E:\" → "E:" (명령줄에서 \" 가 따옴표를 깨뜨리는 것 방지)
$ReportDir = Join-Path $DataRoot '보고서'
$LogDir    = Join-Path $DataRoot '기록'

foreach ($lib in 'Compat', 'Common', 'SystemInfo', 'Performance', 'Health', 'Security', 'Snmp', 'Printer', 'Customer', 'PrinterRecord', 'ScanFolder', 'PrinterTools', 'NetworkDiag', 'WifiPrinter', 'IpCheck', 'Optimize', 'Report', 'FinishCheck', 'UsbTools', 'AllInOne', 'EasyText', 'Guide', 'History', 'WrapUp', 'VisitStart', 'ErrorBook', 'SupplyPlan', 'QuickMenu', 'Practice', 'PrinterSwap', 'DriverShelf', 'Planner', 'MemoShare', 'Leftover', 'SelfCheck') {
    . (Join-Path $KitDir "lib\$lib.ps1")
}

function Get-RelaunchArgs {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$ScriptPath`"", '-DataRoot', "`"$DataRoot`"")
    if ($AllInOne) { $a += '-AllInOne' }
    return $a
}

# 64비트 Windows에서 32비트 PowerShell로 실행되면 64비트로 다시 실행 (레지스트리·시스템 폴더가 다르게 보이는 문제 방지)
$os = Get-OsInfo
if ($os.Ps32On64) {
    $ps64 = "$env:SystemRoot\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
    if (Test-Path -LiteralPath $ps64) {
        $fwd = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ScriptPath, '-DataRoot', $DataRoot)
        foreach ($sw in 'ReportOnly', 'SelfTest', 'NoOpen', 'SkipWU', 'NoElevate', 'AllInOne') {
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

Resume-Visit
Save-BeforeSnapshot
Save-WorkStart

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
    if ($c -and $c.Company) { Write-Host "  고객: $($c.Company) $($c.Person)  (다른 고객이면 6-1에서 바꾸세요)" -ForegroundColor DarkGray }
    $ask = Get-AskText
    if ($ask) { Write-Host "  고객 확인: $ask" -ForegroundColor $(if ($ask -like '재부팅 불가*') { 'Yellow' } else { 'DarkGray' }) }
    $tn = Get-TodoNotice
    if ($tn) { Write-Host "  $tn" -ForegroundColor Yellow }
    $sn = Get-SupplyNotice
    if ($sn) { Write-Host "  $sn" -ForegroundColor Yellow }
    $bn = Get-BackupNotice
    if ($bn) { Write-Host "  $bn" -ForegroundColor Yellow }
}

# ---------------------------------------------------------------- 메뉴
# 분류(큰 메뉴) → 하위 메뉴. "4-1" 또는 "41"처럼 입력하면 하위 메뉴를 건너뛰고 바로 실행합니다.
function Invoke-FullReportMenu {
    $wuAns = Read-Host ' Windows Update에서 드라이버 업데이트도 확인할까요? 인터넷 필요, 최대 2분 (Y/N)'
    [void](New-FullReport -CheckWU:(Test-Yes $wuAns))
}
function Open-ReportFolder { Initialize-Dir $ReportDir; Start-Process explorer.exe "`"$ReportDir`"" }

function New-MenuItem([string]$title, [string]$action, [bool]$pause = $true) { New-Obj @{ Title = $title; Action = $action; Pause = $pause } }

$MainMenu = @(
    (New-Obj @{ Title = '전체 점검 보고서';   Hint = '작업 전후 비교 포함';                                Action = 'Invoke-FullReportMenu'; Items = @() }),
    (New-Obj @{ Title = '속도 개선';          Hint = '프로그램 종료 · 시작 프로그램 · 임시 파일';            Action = ''; Items = @(
        (New-MenuItem '메모리 많이 쓰는 프로그램 종료' 'Invoke-ProcessCleanup'),
        (New-MenuItem '시작 프로그램 관리 (끄기 / 다시 켜기)' 'Invoke-StartupManager' $false),
        (New-MenuItem '임시 파일 정리' 'Invoke-TempCleanup')) }),
    (New-Obj @{ Title = '최적화';             Hint = '빠른 최적화 · 큰 폴더 · 시스템 파일 검사 · 되돌리기';  Action = ''; Items = @(
        (New-MenuItem '빠른 최적화 (한 번에, 되돌리기 가능)' 'Invoke-QuickOptimize'),
        (New-MenuItem '최적화 골라서 하기 (조각 모음 포함)' 'Invoke-OptimizeMenu'),
        (New-MenuItem '큰 폴더·파일 찾기 (보여 주기만)' 'Find-BigFolders'),
        (New-MenuItem '시스템 파일 검사·복구 (15~40분)' 'Invoke-SystemFileCheck'),
        (New-MenuItem 'Windows 업데이트 찌꺼기 정리' 'Invoke-ComponentCleanup'),
        (New-MenuItem '최적화 되돌리기' 'Invoke-OptimizeUndo')) }),
    (New-Obj @{ Title = '프린터';             Hint = '진단 · 설치 · 여러 PC · 기록 카드 · 스캔 폴더 · 공유 · 마무리 점검 · 오류 코드 · 교체';    Action = ''; Items = @(
        (New-MenuItem '인쇄 문제 자동 진단 ("인쇄가 안 돼요")' 'Invoke-PrintDiagnosis'),
        (New-MenuItem '테스트 페이지 인쇄 (결과 확인)' 'Invoke-TestPrint'),
        (New-MenuItem '네트워크 프린터 찾기 (모델·잔량·웹 관리 페이지)' 'Invoke-PrinterFinder'),
        (New-MenuItem '프린터 설치 마법사 (IP / USB + 드라이버)' 'Invoke-PrinterInstall'),
        (New-MenuItem '저장된 설정으로 설치 (여러 PC에 같은 프린터)' 'Invoke-PrinterProfileMenu'),
        (New-MenuItem '연결 방식 바꾸기 (WSD → 고정 IP)' 'Invoke-PrinterPortChange'),
        (New-MenuItem '인쇄 막힘 해결 (스풀러 재시작 + 대기열 비우기)' 'Repair-Spooler'),
        (New-MenuItem '설치 기록 카드 (만들기 / 지난 기록 / 방문 이력)' 'Invoke-InstallCardMenu'),
        (New-MenuItem 'Windows 프린터 설정 열기' 'Open-PrinterSettings'),
        (New-MenuItem '스캔 폴더 설정 (복합기 → PC로 스캔)' 'Invoke-ScanFolderSetup'),
        (New-MenuItem '프린터 공유 (공유하기 / 공유 프린터 연결)' 'Invoke-PrinterShareMenu'),
        (New-MenuItem '안 쓰는 프린터·드라이버·포트 정리' 'Invoke-PrinterCleanup'),
        (New-MenuItem '설치 마무리 점검 (떠나기 전 확인)' 'Invoke-FinishCheck'),
        (New-MenuItem 'Wi-Fi 프린터 관리 (끊김·IP 바뀜·공유기 교체)' 'Invoke-WifiPrinterMenu'),
        (New-MenuItem 'IP 충돌 확인 (겹치는 IP · 빈 IP 추천)' 'Invoke-IpConflictMenu'),
        (New-MenuItem '오류 코드 메모장 (찾기 / 적기 / 동료와 나누기)' 'Invoke-ErrorBook'),
        (New-MenuItem '프린터 교체 도우미 (헌 프린터 설정을 새 프린터로)' 'Invoke-PrinterSwap')) }),
    (New-Obj @{ Title = '네트워크 진단';      Hint = '"인터넷이 안 돼요" - 원인 찾기 + 해결';                 Action = 'Invoke-NetworkDiagnosis'; Items = @() }),
    (New-Obj @{ Title = '고객 · 업무 일지';   Hint = '고객 정보 · 작업 확인서 · 쉬운 결과지 · 사용 안내문 · 업무 일지 · 고객사 이력 · 할 일 · 소모품 예정 · 준비물 · 월간';         Action = ''; Items = @(
        (New-MenuItem '고객 정보 입력' 'Set-CustomerInfo'),
        (New-MenuItem '고객용 작업 확인서 만들기 (인쇄 / PDF)' 'New-CustomerReport'),
        (New-MenuItem '하루 작업 모아 보기 (업무 일지)' 'Invoke-DailySummary'),
        (New-MenuItem '새 방문 시작 (같은 PC에서 기록을 따로)' 'Invoke-NewVisit'),
        (New-MenuItem '고객용 쉬운 결과지 열기' 'Open-EasyReport'),
        (New-MenuItem '프린터 사용 안내문 만들기 (고객에게 드리는 한 장)' 'New-PrinterGuide'),
        (New-MenuItem '회사 정보 넣기 (문서에 이름·로고·연락처)' 'Set-CompanyInfo'),
        (New-MenuItem '고객사별 이력 (상호로 찾기: 지난 방문·프린터·점검·문서)' 'Show-CompanyHistory'),
        (New-MenuItem '할 일 메모 (다시 방문하면 알려 줌)' 'Invoke-TodoMenu'),
        (New-MenuItem '소모품 교체 예정 목록 (곧 떨어질 고객사)' 'Invoke-SupplyPlan'),
        (New-MenuItem '방문 전 준비물 목록 (오늘 갈 고객사)' 'Invoke-PrepList'),
        (New-MenuItem '월간 정리 (한 달 방문·설치·자주 나온 문제)' 'Invoke-MonthlyReport')) }),
    (New-Obj @{ Title = '복원 지점 만들기';   Hint = '정리 작업 전 권장';                                    Action = 'New-RestorePoint'; Items = @() }),
    (New-Obj @{ Title = '보고서 폴더 열기';   Hint = '';                                                     Action = 'Open-ReportFolder'; Items = @() }),
    (New-Obj @{ Title = 'USB 관리';           Hint = '업데이트 · 기록 백업 · 되살리기 · 드라이버 폴더 · 남은 기록 · 자가 점검';                      Action = ''; Items = @(
        (New-MenuItem 'USB 업데이트 (GitHub 최신 버전)' 'Invoke-KitUpdate'),
        (New-MenuItem '기록 백업 (USB → 내 PC, 고객 PC에서는 금지)' 'Invoke-RecordBackup'),
        (New-MenuItem '백업에서 기록 되살리기 (내 PC → 새 USB)' 'Invoke-RecordRestore'),
        (New-MenuItem '드라이버 폴더 점검 (빠진 것 · 오래된 것)' 'Invoke-DriverShelf'),
        (New-MenuItem '이 PC에 남은 기록 정리 (한 줄 명령어로 쓴 뒤)' 'Invoke-Leftover'),
        (New-MenuItem 'USB 자가 점검 (나가기 전 확인)' 'Invoke-SelfCheck')) })
)

# 한글은 화면에서 두 칸을 차지하므로 칸 수를 직접 세어 줄을 맞춥니다.
function Get-DisplayWidth([string]$s) {
    $w = 0
    foreach ($ch in $s.ToCharArray()) { if ([int]$ch -ge 0x1100) { $w += 2 } else { $w += 1 } }
    return $w
}
function Format-Pad([string]$s, [int]$width) { return $s + (' ' * [math]::Max(1, $width - (Get-DisplayWidth $s))) }

function Show-Header {
    Clear-Host
    $admin = if (Test-Admin) { '예' } else { '아니요 (일부 기능 제한)' }
    Write-Host '==================================================' -ForegroundColor DarkCyan
    Write-Host "             PC 점검 도우미 v$KitVersion" -ForegroundColor White
    Write-Host '==================================================' -ForegroundColor DarkCyan
    Write-Host "  PC: $env:COMPUTERNAME  ($($os.Caption), $($os.Bits))  관리자: $admin"
    Write-Host "  저장 위치: $DataRoot" -ForegroundColor DarkGray
    Show-Dashboard
    Write-Host ''
}

function Invoke-MenuAction($item) {
    if (-not (Get-Command $item.Action -ErrorAction SilentlyContinue)) { Write-Host " 기능을 찾지 못했습니다: $($item.Action)" -ForegroundColor Red; return $true }
    & $item.Action | Out-Host      # 기능이 내보낸 값은 화면에만 (아래 반환값과 섞이지 않게)
    $p = $true
    if ($null -ne $item.PSObject.Properties['Pause']) { $p = [bool]$item.Pause }
    return $p
}

function Wait-Enter([string]$where) {
    Write-Host ''
    [void](Read-Host " 엔터를 누르면 $where 돌아갑니다")
}

function Show-SubMenu([int]$catNo, $cat) {
    while ($true) {
        Show-Header
        Write-Host "  [$catNo. $($cat.Title)]" -ForegroundColor Cyan
        $items = @($cat.Items)
        for ($i = 0; $i -lt $items.Count; $i++) { Write-Host ('   {0,2}. {1}' -f ($i + 1), $items[$i].Title) }
        Write-Host '    0. 처음 메뉴로' -ForegroundColor DarkGray
        Write-Host ''
        $c = ([string](Read-Host '  번호를 고르세요')).Trim()
        if ($c -eq '0' -or $c -eq '') { return }
        if ($c -match '^\d+$' -and [int]$c -ge 1 -and [int]$c -le $items.Count) {
            Write-Host ''
            if (Invoke-MenuAction $items[[int]$c - 1]) { Wait-Enter "'$($cat.Title)' 메뉴로" }
        } else { Write-Host ' 잘못된 번호입니다.' -ForegroundColor Red; Start-Sleep -Milliseconds 800 }
    }
}

if ($AllInOne) {
    $AllInOne = $false      # 업데이트 뒤 다시 시작할 때는 메뉴부터
    Show-Header
    Invoke-AllInOne | Out-Host
    Wait-Enter '처음 메뉴로'
}

while ($true) {
    Show-Header
    Write-Host '  S. ' -NoNewline -ForegroundColor Cyan
    Write-Host (Format-Pad '방문 시작' 18) -NoNewline -ForegroundColor Cyan
    Write-Host '★ 도착하면: 고객 정보 · 남겨 둔 할 일 · 올인원 점검을 차례대로' -ForegroundColor Cyan
    Write-Host '  A. ' -NoNewline -ForegroundColor Cyan
    Write-Host (Format-Pad '올인원 점검' 18) -NoNewline -ForegroundColor Cyan
    Write-Host '★ PC·네트워크·프린터를 한 번에 진단하고 결과 보기' -ForegroundColor Cyan
    $simple = Test-SimpleMenu
    if ($simple) { Show-SimpleMenu }
    for ($i = 0; $i -lt $MainMenu.Count -and -not $simple; $i++) {
        $m = $MainMenu[$i]
        $arrow = if (@($m.Items).Count) { '▶ ' } else { '   ' }   # ▶는 한글 콘솔에서 두 칸
        Write-Host ('  {0}. ' -f ($i + 1)) -NoNewline
        Write-Host (Format-Pad $m.Title 18) -NoNewline -ForegroundColor White
        Write-Host "$arrow$($m.Hint)" -ForegroundColor DarkGray
    }
    Write-Host '  F. ' -NoNewline -ForegroundColor Cyan
    Write-Host (Format-Pad '방문 마무리' 18) -NoNewline -ForegroundColor Cyan
    Write-Host '★ 떠나기 전: 마무리 점검 · 안내문 · 작업 확인서 · 할 일을 차례대로' -ForegroundColor Cyan
    Write-Host "  P. 연습 모드    M. $(if ($simple) { '전체 화면으로' } else { '간단 화면으로' })    0. 종료"
    Write-Host ''
    Write-Host '  바로가기: "4-1"처럼 입력하거나, "스캔", "느려요"처럼 말로 입력하면 메뉴를 찾아 줍니다' -ForegroundColor DarkGray
    $choice = ([string](Read-Host '  번호를 고르세요')).Trim()
    if ($choice -eq '0') { exit }
    if ($choice -match '^(a|ㅁ|올인원)$') { Invoke-AllInOne | Out-Host; Wait-Enter '처음 메뉴로'; continue }
    if ($choice -match '^(s|ㄴ|시작)$') { Invoke-VisitStart | Out-Host; Wait-Enter '처음 메뉴로'; continue }
    if ($choice -match '^(f|ㄹ|마무리)$') { Invoke-WrapUp | Out-Host; Wait-Enter '처음 메뉴로'; continue }

    if ($choice -match '^(p|ㅔ|연습)$') { Invoke-Practice | Out-Host; continue }
    if ($choice -match '^(m|ㅡ)$') { Switch-SimpleMenu; continue }
    if ($choice -match '^(e|ㄷ)$' -and $simple) { Edit-FavMenus; continue }

    if ($choice -match '^(\d)\s*[-. ]?\s*(\d+)$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $MainMenu.Count) {
        # 바로가기 (4-1, 41)
        $cat = $MainMenu[[int]$Matches[1] - 1]; $n = [int]$Matches[2]
        $items = @($cat.Items)
        if ($n -ge 1 -and $n -le $items.Count) {
            Write-Host ''
            Write-Host " [$($cat.Title) > $($items[$n - 1].Title)]" -ForegroundColor Cyan
            if (Invoke-MenuAction $items[$n - 1]) { Wait-Enter '처음 메뉴로' }
            continue
        }
    }
    if ($choice -match '^\d$' -and [int]$choice -ge 1 -and [int]$choice -le $MainMenu.Count) {
        $m = $MainMenu[[int]$choice - 1]
        if (@($m.Items).Count) { Show-SubMenu ([int]$choice) $m }
        else { Write-Host ''; if (Invoke-MenuAction $m) { Wait-Enter '처음 메뉴로' } }
        continue
    }
    if ($choice -match '[A-Za-z가-힣]' -and $choice.Length -ge 2) {
        $m = @(Select-MenuBySearch $choice)[-1]
        if ($m) { Write-Host ''; Write-Host " [$($m.No) $($m.Title)]" -ForegroundColor Cyan; if (Invoke-MenuAction $m) { Wait-Enter '처음 메뉴로' } }
        continue
    }
    Write-Host ' 잘못된 번호입니다.' -ForegroundColor Red
    Start-Sleep -Milliseconds 800
}
