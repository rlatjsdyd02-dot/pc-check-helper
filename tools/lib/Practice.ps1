# 연습 모드 (처음 화면의 P): 가짜 고객과 가짜 고장으로 방문 시작(S)부터 마무리(F)까지 연습합니다.
#
# 안전하게 만드는 방법: Invoke-Practice 안에서 저장 위치를 '연습' 폴더로 바꾸고, PC와 프린터를 읽거나 바꾸는 함수를
# $PracticeFakes의 가짜로 덮습니다. 둘 다 Invoke-Practice가 끝나면 저절로 원래대로 돌아옵니다.
# 연습 중에 실제로 실행되는 메뉴는 S, F, 4-16, 6-1, 6-8, 6-9뿐이고, 나머지는 아래 $PracticeCases의 문답으로 대신합니다.

function New-PracticeStep([string]$say, [string]$ask, [string]$ok, [string]$hint) { New-Obj @{ Say = $say; Ask = $ask; Ok = $ok; Hint = $hint } }

$PracticeYes = '^(y|yes|예|네|ㅛ)$'
$PracticeCases = @(
    (New-Obj @{
        Id = '1'; Name = '인쇄가 안 나와요 (기본)'; Company = '연습상사'; Person = '김연습'; Place = '2층 사무실'; Purpose = '인쇄 안 됨'
        Call = '"어제부터 인쇄를 눌러도 아무것도 안 나와요. PC는 잠깐 꺼도 괜찮고, 카카오톡은 닫아도 돼요."'
        Reboot = '가능'; Menus = @('4-1'); Todo = '검정 토너 가져다주기'
        Printer = @{ Name = '연습 레이저 프린터'; Model = 'Practice Laser 100'; Driver = 'Practice Laser 100 PCL6'; Ip = '192.0.2.50'; Port = 'IP_192.0.2.50' }
        Bad = @("'오프라인으로 프린터 사용'이 켜져 있습니다", '막힌 문서 2개가 있습니다'); FixLabel = '오프라인 사용 끄기'
        Hint = '인쇄가 안 될 때 제일 먼저 쓰는 메뉴입니다. 4번(프린터)의 맨 처음에 있습니다.'
        Lesson = '인쇄가 안 된다고 하면 먼저 4-1로 원인을 찾습니다. 오프라인 설정과 막힌 문서가 가장 흔한 원인입니다.' }),
    (New-Obj @{
        Id = '2'; Name = '공유기를 바꾼 뒤 인쇄가 안 돼요'; Company = '연습의원'; Person = '이실장'; Place = '접수대'; Purpose = '공유기 교체 후 인쇄 안 됨'
        Call = '"공유기를 새로 바꿨는데 와이파이 프린터가 안 돼요. 진료 중이라 PC는 끄면 안 돼요."'
        Reboot = '불가'; Menus = @('4-14', '4-1'); Todo = 'A4 용지함 가이드 확인하기'
        Printer = @{ Name = '연습 잉크젯'; Model = 'Practice Ink Tank 20'; Driver = 'Practice Ink 20 series'; Ip = '192.0.2.50'; Port = 'IP_192.0.2.50' }
        Bad = @('프린터(192.0.2.50)가 응답하지 않습니다')
        Hint = '와이파이 프린터만 따로 모아 둔 메뉴가 4번 안에 있습니다. 메뉴 목록(L)에서 Wi-Fi를 찾아보세요.'
        Steps = @(
            (New-PracticeStep "   1. 연결 상태 점검`n   2. IP가 바뀐 프린터 다시 연결`n   3. 프린터 IP 고정하기 안내`n   4. 공유기나 Wi-Fi 비밀번호를 바꿨을 때" '  번호' '^[24]$' '프린터가 새 Wi-Fi에 붙어야 하고, IP도 바뀌었을 것입니다. 2번이나 4번이 맞습니다.'),
            (New-PracticeStep "  프린터 화면에서 새 Wi-Fi를 골라야 합니다. 비밀번호는 누가 입력하나요?`n   1. 고객에게 직접 입력해 달라고 한다`n   2. 비밀번호를 물어 받아 적어 둔다" '  번호' '^1$' 'Wi-Fi 비밀번호는 듣거나 적지 말고 고객이 직접 넣게 합니다.'),
            (New-PracticeStep '  시리얼이 같은 프린터를 찾았습니다: 192.0.2.50 → 192.0.2.87' '  새 IP로 연결할까요? (Y/N)' $PracticeYes '설치 기록 카드의 시리얼이 같으니 같은 프린터입니다. Y로 연결합니다.'))
        Work = '프린터 포트 변경: 연습 잉크젯 → 192.0.2.87'; NewIp = '192.0.2.87'
        Lesson = '공유기를 바꾸면 프린터 IP가 바뀌어 끊깁니다. 연결한 뒤 공유기에서 IP를 예약(4-14의 3번)해 두면 다시 끊기지 않습니다.' }),
    (New-Obj @{
        Id = '3'; Name = '새 프린터 설치'; Company = '연습건축사무소'; Person = '박대리'; Place = '설계실'; Purpose = '프린터 설치'
        Call = '"새 프린터를 샀는데 설치해 주세요. 랜선은 꽂아 뒀어요. PC는 다시 켜도 되고, 크롬은 닫아도 돼요."'
        Reboot = '가능'; Menus = @('4-3', '4-4'); Todo = ''; NoPrinter = $true
        Printer = @{ Name = '연습 복합기'; Model = 'Practice MFP 300'; Driver = 'Practice MFP 300 PCL6'; Ip = '192.0.2.60'; Port = 'IP_192.0.2.60' }
        Bad = @('설치된 프린터가 없습니다 - 메뉴 4-3(찾기) → 4-4(설치)')
        Hint = 'IP를 모르면 4-3(찾기), 알면 4-4(설치 마법사)입니다.'
        Steps = @(
            (New-PracticeStep "  네트워크에서 프린터를 찾았습니다: 1. 192.0.2.60  Practice MFP 300`n   1. 이 IP를 누가 또 쓰는지 확인하고 고정한 뒤 설치한다`n   2. 자동으로 받은 IP 그대로 바로 설치한다" '  어떻게 할까요? 번호' '^1$' '자동으로 받은 IP는 나중에 바뀔 수 있습니다. 먼저 고정하는 것이 좋습니다 (빈 IP 찾기 4-15).'),
            (New-PracticeStep "  드라이버 선택`n   1. USB `"드라이버`" 폴더에서 찾기 (제조사 드라이버)`n   2. 이 PC에 이미 설치된 드라이버 중에서 고르기`n   3. Windows 프린터 추가 창으로 직접 설치" '  번호' '^1$' '새 기종이라 이 PC에는 드라이버가 없습니다. 준비해 온 제조사 드라이버(1번)를 씁니다.'),
            (New-PracticeStep '  설치 완료: 연습 복합기 (IP_192.0.2.60)' '  기본 프린터로 지정할까요? (Y/N)' $PracticeYes '이 PC의 하나뿐인 프린터이니 기본 프린터로 지정합니다.'))
        Work = '프린터 설치: 연습 복합기 / 192.0.2.60 / Practice MFP 300 PCL6'
        Lesson = '설치 순서는 IP 고정 → 제조사 드라이버 → 기본 프린터 → 시험 인쇄 → 기록 카드입니다. 나가기 전에 드라이버를 USB에 넣어 두세요.' }),
    (New-Obj @{
        Id = '4'; Name = '프린터 화면에 숫자가 떠요'; Company = '연습학원'; Person = '최원장'; Place = '교무실'; Purpose = '오류 코드 1303'
        Call = '"Canon G6000 화면에 1303이라고 나오면서 멈췄어요. PC는 껐다 켜도 돼요."'
        Reboot = '가능'; Menus = @('4-16'); Todo = ''; ErrorCode = '1303'
        Printer = @{ Name = '연습 G6000'; Model = 'Canon G6000 series'; Driver = 'Canon G6000 series'; Ip = '192.0.2.70'; Port = 'IP_192.0.2.70' }
        Bad = @('프린터 상태: 용지 걸림')
        Hint = '숫자나 영문 코드의 뜻을 찾는 메모장이 4번 안에 있습니다.'
        Steps = @(
            (New-PracticeStep "  메모장에서 본 1303의 뜻은 무엇인가요?`n   1. 카세트에서 넣은 종이가 걸림`n   2. 잉크가 떨어짐`n   3. 프린터 헤드 고장" '  번호' '^1$' '메모장에서 1303을 다시 찾아보세요. 카세트 쪽 종이 걸림입니다.'),
            (New-PracticeStep "  걸린 종이를 어떻게 뺄까요?`n   1. 한 손으로 세게 당긴다`n   2. 두 손으로 천천히 빼고, 조각이 남았는지 본다`n   3. 프린터를 거꾸로 뒤집는다" '  번호' '^2$' '잉크탱크 프린터는 기울이거나 뒤집으면 잉크가 샙니다. 두 손으로 천천히 뺍니다.'))
        Work = '테스트 페이지 인쇄: 연습 G6000'
        Lesson = '오류 코드는 추측하지 말고 4-16에서 찾습니다. 현장에서 알게 된 해결 방법은 N으로 적어 두세요.' }),
    (New-Obj @{
        Id = '5'; Name = 'PC가 너무 느려요'; Company = '연습부동산'; Person = '정사장'; Place = '1층'; Purpose = 'PC 느림'
        Call = '"컴퓨터가 너무 느려요. 지금 계약서를 쓰고 있어서 다시 시작은 안 돼요. 크롬은 닫아도 돼요."'
        Reboot = '불가'; Menus = @('2-1', '2-2', '2-3', '3-1', '7'); Todo = ''; NoPrinter = $true; PcOnly = $true
        Bad = @('메모리 사용률 88% - 메뉴 2-1', '켜질 때 실행되는 시작 프로그램 14개 - 메뉴 2-2')
        Hint = '속도는 2번(속도 개선)과 3번(최적화)입니다. 바꾸기 전에 7(복원 지점)도 좋습니다.'
        Steps = @(
            (New-PracticeStep "  작업하기 전에 무엇을 먼저 할까요?`n   1. 복원 지점 만들기 (7)`n   2. 시스템 파일 검사 (3-4, 15~40분)`n   3. 바로 PC를 다시 시작하기" '  번호' '^1$' '고객이 다시 시작은 안 된다고 했고, 되돌릴 수 있게 복원 지점부터 만드는 것이 안전합니다.'),
            (New-PracticeStep "  메모리를 많이 쓰는 프로그램`n   1. 크롬 2.1 GB`n   2. 한글(계약서.hwp) 0.4 GB`n   3. 은행 보안 프로그램 0.2 GB" '  종료할 번호' '^1$' '고객이 닫아도 된다고 한 것은 크롬뿐입니다. 쓰고 있는 문서는 절대 닫지 않습니다.'),
            (New-PracticeStep '  시작 프로그램을 끄면 프로그램이 지워지나요?' '  (Y = 지워진다, N = 지워지지 않는다)' '^(n|no|아니|아니요|ㅜ)$' '자동으로 켜지지 않을 뿐 프로그램은 그대로 있습니다. 고객에게도 이렇게 설명하세요.'))
        Work = '프로그램 종료: 크롬 / 메모리 88% → 61%'
        Lesson = '느린 PC는 복원 지점 → 프로그램 종료 → 시작 프로그램 → 빠른 최적화 순서로 합니다. 닫을 프로그램은 꼭 고객에게 먼저 묻습니다.' })
)

# 연습하는 동안만 쓰는 가짜 (Invoke-Practice 안에서 점으로 불러옴)
$PracticeFakes = {
    function Get-MachineId { return 'aaaaaaaa' }
    function Test-Admin { return $true }
    function Test-MyPc { return $false }
    function Get-ReportCss { return ((& $PracticeCss) + "`n body:before{content:'연습용 문서입니다. 실제 기록이 아닙니다.';display:block;background:#333;color:#fff;padding:6px 12px;font-size:13px;margin-bottom:12px}") }
    function Get-StateSnapshot { New-Obj @{ Time = (Get-Date).ToString('yyyy-MM-dd HH:mm'); CpuPct = 20; RamUsedPct = $(if ($Case.PcOnly -and -not $State.Fixed) { 88 } else { 61 }); RamUsedGB = 5; ProcCount = 150; StartupEnabled = 14; SysFreeGB = 80; TempGB = 1.2 } }
    function Get-UptimeInfo { New-Obj @{ Days = 5; Text = '5일 3시간'; FastStartup = $true; Boot = (Get-Date).AddDays(-5) } }
    function Get-PcInfo { New-Obj @{ ComputerName = '연습PC'; OS = 'Windows 11'; Arch = '64비트' } }
    function Get-LocalSubnets { return @{ '192.0.2' = '192.0.2.10' } }

    function Test-PracticePrinter { return ($Case.Printer -and (-not $Case.NoPrinter -or $State.Fixed)) }
    function Get-PracticeIp { if ($State.Fixed -and $Case.NewIp) { return $Case.NewIp }; return $Case.Printer.Ip }
    function Get-PrinterData {
        if (-not (Test-PracticePrinter)) { return }
        New-Obj @{ Name = $Case.Printer.Name; Default = '★ 기본'; Status = $(if ($State.Fixed) { '대기' } else { '오프라인(설정됨)' }); Type = '네트워크(IP)'; Port = $Case.Printer.Port
            Address = (Get-PracticeIp); Ping = $(if ($State.Fixed -or -not $Case.NewIp) { '응답함' } else { '응답 없음' }); Driver = $Case.Printer.Driver; Queued = $(if ($State.Fixed) { 0 } else { 2 }); _Level = $(if ($State.Fixed) { '' } else { 'bad' }) }
    }
    function Get-PrinterWmi([string]$name) {
        if (-not (Test-PracticePrinter)) { return $null }
        $o = New-Obj @{ Name = $Case.Printer.Name; DriverName = $Case.Printer.Driver; PortName = $Case.Printer.Port; Default = $true; Network = $false; WorkOffline = $false; Shared = $false; PrinterStatus = 3 }
        $o | Add-Member ScriptMethod SetDefaultPrinter { $null }
        return $o
    }
    function Get-PrinterIp([string]$name) { return (Get-PracticeIp) }
    function Get-WsdPrinterIp([string]$portName) { return $null }
    function Get-MacFromArp([string]$ip) { return '02-00-00-00-00-01' }
    function Get-DriverVersionText([string]$driver) { return '1.0.0.0' }
    function Get-PrinterPrefs([string]$name) { return @{ Duplex = 'OneSided'; Color = 'False'; Paper = 'A4' } }
    function Get-PrinterSnmpInfo([string]$ip) {
        $sup = if ($Case.Printer.Model -match 'Ink|Canon') { 'Black Ink Tank' } else { 'Black Toner' }
        New-Obj @{ Model = $Case.Printer.Model; Name = 'PRACTICE'; Serial = 'PRACTICE-0001'; Pages = [double]12345; Supplies = @((New-Obj @{ Name = $sup; Percent = 18; Text = '18%'; _Level = 'warn' })) }
    }
    function Read-ScanState { return $null }
    function Send-PrinterTestPage([string]$name) {
        if (-not $State.Fixed) { Write-Host '    [연습] 아직 고치지 않아서 종이가 나오지 않습니다.' -ForegroundColor Yellow; Write-WorkLog "테스트 페이지 인쇄: $name - 대기열에 남음"; return $false }
        Write-Host '    [연습] 종이가 깨끗하게 나왔다고 생각하세요. 실제로 인쇄하지 않았습니다.' -ForegroundColor Green
        Write-WorkLog "테스트 페이지 인쇄: $name"
        return $true
    }

    function New-PracticeFix { return { param($a) $State.Fixed = $true; Write-Host '   [연습] 고쳤습니다. 이 PC의 설정은 바뀌지 않았습니다.' -ForegroundColor Green; $true } }
    function Get-PrintSystemFindings { New-Finding 'ok' '스풀러(인쇄 서비스): 실행 중' }
    function Get-PrinterFindings([string]$name) {
        if ($State.Fixed) { New-Finding 'ok' "프린터 응답: $(Get-PracticeIp)"; return }
        foreach ($b in $Case.Bad) { if ($Case.FixLabel -and $b -eq $Case.Bad[0]) { New-Finding 'bad' $b $Case.FixLabel (New-PracticeFix) } else { New-Finding 'bad' $b } }
    }
    function Get-AllInOne {
        Write-Host ''; Write-Host ' [연습] 진단하는 척합니다. 실제 PC는 살펴보지 않습니다.' -ForegroundColor DarkGray
        $f = @()
        $pc = if ($Case.PcOnly -and -not $State.Fixed) { @($Case.Bad | ForEach-Object { New-Finding 'bad' $_ }) } else { @(New-Finding 'ok' '성능·디스크·보안에서 문제를 찾지 못했습니다') }
        foreach ($x in $pc) { $f += New-AreaFinding 'PC' $x }
        $f += New-AreaFinding '네트워크' (New-Finding 'ok' '인터넷 연결: 정상')
        if (-not $Case.PcOnly) { foreach ($x in @(Get-PrinterFindings '')) { $x.Text = "[$($Case.Printer.Name)] $($x.Text)"; $f += New-AreaFinding '프린터' $x } }
        New-Obj @{ Time = Get-Date; Seconds = 1; Findings = $f; Report = '' }
    }
}

# 연습 기록만 지움. 이 프로그램이 만든 표시 파일이 있을 때만
function Reset-PracticeDir([string]$dir) {
    $mark = Join-Path $dir '연습폴더.txt'
    if (Test-Path -LiteralPath $dir) {
        if (-not (Test-Path -LiteralPath $mark)) { throw "'$dir' 폴더가 이미 있고 연습 모드가 만든 것이 아니어서 쓰지 않습니다. 폴더 이름을 바꾸고 다시 하세요." }
        foreach ($s in '기록', '보고서') { $p = Join-Path $dir $s; if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force } }
        foreach ($s in '설정.txt') { $p = Join-Path $dir $s; if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force } }
    }
    foreach ($s in $dir, (Join-Path $dir '기록'), (Join-Path $dir '보고서'), (Join-Path $dir '회사정보')) { if (-not (Test-Path -LiteralPath $s)) { [void][IO.Directory]::CreateDirectory($s) } }
    Write-Utf8File $mark "연습 모드(P)가 만든 폴더입니다. 안의 기록은 다시 연습할 때 지워집니다. 폴더째 지워도 됩니다.`r`n"
}

# 지난 방문과 할 일을 미리 넣어 둠
function Initialize-PracticeData($case) {
    Save-KeyValueFile (Join-Path (Get-CompanyDir) '회사정보.txt') (New-Obj @{ Name = '연습 프린터 서비스'; Phone = '02-000-0000'; Hours = '평일 9시~18시'; Email = '' })
    if (-not $case.Todo) { return }
    $d = (Get-Date).AddDays(-30); $key = "$($d.ToString('yyyyMMdd'))_연습PC_bbbbbbbb_1"
    Save-KeyValueFile (Join-Path $LogDir "고객정보_$key.txt") (New-Obj @{ Tech = '연습 기사'; Company = $case.Company; Person = $case.Person; Place = $case.Place; Purpose = '정기 점검'; Time = $d.ToString('yyyy-MM-dd') + ' 10:00' })
    Write-Utf8File (Join-Path $LogDir "작업기록_$key.txt") "[10:00:00] 올인원 점검: PC 정상`r`n[10:30:00] 테스트 페이지 인쇄: $($case.Printer.Name)`r`n"
    Save-Todos @(New-Obj @{ Date = $d.ToString('yyyy-MM-dd'); Company = $case.Company; Text = $case.Todo; Done = '' })
}

function Show-PracticeMission($case) {
    Write-Host ''
    Write-Host " ===== 연습 $($case.Id): $($case.Name) =====" -ForegroundColor Magenta
    Write-Host "  고객사: $($case.Company)   담당자: $($case.Person)   장소: $($case.Place)   방문 목적: $($case.Purpose)"
    Write-Host "  고객이 한 말: $($case.Call)" -ForegroundColor Yellow
    if ($case.Todo) { Write-Host "  지난번에 못 한 일(오늘 가져왔습니다): $($case.Todo)" -ForegroundColor Yellow }
}

function Show-PracticeMenuList([int]$cat = 0) {
    for ($i = 0; $i -lt @($MainMenu).Count; $i++) {
        if ($cat -and $cat -ne ($i + 1)) { continue }
        $m = $MainMenu[$i]
        Write-Host "  $($i + 1). $($m.Title)" -ForegroundColor White
        $items = @($m.Items)
        if ($cat -and -not $items.Count) { Write-Host '     (하위 메뉴 없음)' -ForegroundColor DarkGray }
        for ($j = 0; $j -lt $items.Count; $j++) { Write-Host "     $($i + 1)-$($j + 1) $($items[$j].Title)" -ForegroundColor DarkGray }
    }
}

# 맞는 메뉴를 고른 뒤의 문답. 끝까지 하면 $true
function Invoke-PracticeSteps($case) {
    foreach ($s in $case.Steps) {
        Write-Host ''
        foreach ($l in ($s.Say -split "`n")) { Write-Host $l }
        $try = 0
        while ($true) {
            $a = ([string](Read-Host "$($s.Ask) [Q = 그만]")).Trim()
            if ($a -match '^[Qqㅂ]$') { return $false }
            if ($a -match $s.Ok) { Write-Host '  맞습니다.' -ForegroundColor Green; break }
            $try++; $State.Wrong++
            Write-Host "  다시 생각해 보세요. $($s.Hint)" -ForegroundColor Yellow
        }
    }
    return $true
}

function Get-PracticeScore($case) {
    $c = Get-CustomerInfo; $ask = Get-AskInfo
    function Add-Row($ok, $text, $tip) { New-Obj @{ Ok = [bool]$ok; Text = $text; Tip = $tip } }
    Add-Row ($c -and (Get-CompanyKey ([string]$c.Company)) -eq (Get-CompanyKey $case.Company)) '고객 정보 입력' "고객사에 '$($case.Company)'을(를) 넣습니다 (S 1단계)"
    Add-Row ($ask -and $ask.Reboot -eq $case.Reboot) '재부팅해도 되는지 확인' "이 고객은 재부팅 '$($case.Reboot)'입니다 (S 3단계)"
    Add-Row (Test-Path -LiteralPath (Get-AllInOnePath)) '올인원 점검' '도착하면 S나 A로 점검부터 합니다'
    Add-Row $State.Fixed '고객의 문제 해결' "맞는 메뉴는 $($case.Menus -join ', ')입니다"
    Add-Row ($State.Fixed -and $State.Wrong -eq 0) '헤매지 않고 해결' "틀린 선택 $($State.Wrong)번"
    if ($case.Todo) { Add-Row (@(Get-Todos | Where-Object { $_.Done }).Count) '지난번에 남긴 일 끝내기' 'F의 마지막 단계에서 끝낸 번호를 넣습니다' }
    if ($case.Printer) {
        Add-Row (@(Get-FinishRows).Count) '마무리 점검' 'F의 2단계입니다'
        Add-Row (@(Get-LoggedPrinters '설치 기록 카드').Count) '설치 기록 카드' 'F의 3단계입니다. 다음 방문 때 큰 도움이 됩니다'
    }
    Add-Row (@(Get-VisitDocs '작업확인서_*').Count) '작업 확인서' 'F의 5단계입니다. 고객 서명을 받습니다'
}

function Get-PracticeResults([string]$dir) {
    $h = @{}; $p = Join-Path $dir '연습결과.txt'
    if (Test-Path -LiteralPath $p) { foreach ($l in (Get-Content -LiteralPath $p -Encoding UTF8)) { $x = ([string]$l).Split("`t"); if ($x.Count -ge 3) { $h[$x[1]] = "$($x[2]) ($($x[0]))" } } }
    return $h
}

function Invoke-PracticeCase($Case, [string]$dir) {
    # 여기서 정한 값은 이 함수가 부르는 모든 함수에만 보입니다.
    $PracticeCss = ${function:Get-ReportCss}
    $State = @{ Fixed = $false; Wrong = 0 }
    $DataRoot = $dir; $LogDir = Join-Path $dir '기록'; $ReportDir = Join-Path $dir '보고서'
    . $PracticeFakes
    $keepKey = $script:VisitKey
    try {
        Reset-PracticeDir $dir
        $script:VisitKey = "$(Get-DayStamp)_연습PC_aaaaaaaa_1"; $script:PastCustomerFor = $null
        Initialize-PracticeData $Case
        Save-WorkStart
        Save-BeforeSnapshot
        Show-PracticeMission $Case
        Write-Host '  먼저 S를 눌러 방문을 시작하세요.' -ForegroundColor Cyan
        while ($true) {
            Write-Host ''
            Write-Host "  [연습 중]$(if ($State.Fixed) { ' 문제를 해결했습니다. F로 마무리하세요.' })" -ForegroundColor Magenta
            Write-Host '  S 방문 시작 · 메뉴 번호(예: 4-1) · F 방문 마무리 · L 메뉴 목록 · H 힌트 · M 고객이 한 말 다시 보기 · 0 끝내고 채점' -ForegroundColor DarkGray
            $a = ([string](Read-Host '  무엇을 할까요?')).Trim()
            if ($a -eq '0') { break }
            if (-not $a) { continue }
            if ($a -match '^(s|ㄴ)$') { Invoke-VisitStart | Out-Host; continue }
            if ($a -match '^(a|ㅁ)$') { Invoke-AllInOne | Out-Host; continue }
            if ($a -match '^(f|ㄹ)$') { Invoke-WrapUp | Out-Host; Write-Host ''; Write-Host '  다 했으면 0을 눌러 채점하세요.' -ForegroundColor Cyan; continue }
            if ($a -match '^(l|ㅣ)$') { Show-PracticeMenuList; continue }
            if ($a -match '^(h|ㅗ)$') { Write-Host "  힌트: $($Case.Hint)" -ForegroundColor Cyan; continue }
            if ($a -match '^(m|ㅡ)$') { Show-PracticeMission $Case; continue }
            if ($a -match '^(\d)\s*[-. ]?\s*(\d+)$') { $a = "$($Matches[1])-$($Matches[2])" }
            $m = $null; foreach ($x in @(Get-MenuIndex)) { if ($x.No -eq $a) { $m = $x } }
            if (-not $m) {
                if ($a -match '^\d$' -and [int]$a -le @($MainMenu).Count) { Show-PracticeMenuList ([int]$a) } else { Write-Host '  없는 메뉴입니다. L을 누르면 목록이 나옵니다.' -ForegroundColor Red }
                continue
            }
            Write-Host ''; Write-Host "  [$($m.No) $($m.Title)]" -ForegroundColor Cyan
            if ($Case.Menus -contains $m.No) {
                if ($State.Fixed) { Write-Host '  이미 해결했습니다. F로 마무리하세요.' -ForegroundColor Green; continue }
                if ($Case.FixLabel) { Invoke-PrintDiagnosis | Out-Host }
                else {
                    if ($Case.ErrorCode) { Write-Host "  고객이 말한 코드($($Case.ErrorCode))를 찾아보세요. 다 보면 엔터로 나옵니다." -ForegroundColor DarkGray; Invoke-ErrorBook | Out-Host }
                    if (@(Invoke-PracticeSteps $Case)[-1]) { $State.Fixed = $true; Write-WorkLog $Case.Work }
                }
                if ($State.Fixed) { Write-Host ''; Write-Host '  문제를 해결했습니다. 이제 F로 마무리하세요.' -ForegroundColor Green }
                continue
            }
            if (@('4-16', '6-1', '6-8', '6-9') -contains $m.No) { & $m.Action | Out-Host; continue }      # 연습 폴더의 기록만 쓰는 메뉴
            Write-Host '  연습에서는 이 메뉴를 실행하지 않습니다.' -ForegroundColor DarkGray
            if (-not $State.Fixed -and $m.No -notmatch '^[1689]') { $State.Wrong++; Write-Host '  이번 문제에는 더 맞는 메뉴가 있습니다. 모르겠으면 H(힌트)를 누르세요.' -ForegroundColor Yellow }
        }

        # 채점
        $rows = @(Get-PracticeScore $Case); $ok = @($rows | Where-Object { $_.Ok }).Count
        Write-Host ''
        Write-Host " ===== 연습 결과: $($rows.Count)가지 가운데 ${ok}가지 =====" -ForegroundColor White
        foreach ($r in $rows) { if ($r.Ok) { Write-Host "  [잘함] $($r.Text)" -ForegroundColor Green } else { Write-Host "  [다음에] $($r.Text) - $($r.Tip)" -ForegroundColor Yellow } }
        Write-Host "  기억할 것: $($Case.Lesson)" -ForegroundColor Cyan
        [IO.File]::AppendAllText((Join-Path $dir '연습결과.txt'), "$((Get-Date).ToString('yyyy-MM-dd'))`t$($Case.Id)`t$ok/$($rows.Count)`r`n", (New-Object System.Text.UTF8Encoding $true))
    } finally { $script:VisitKey = $keepKey; $script:PastCustomerFor = $null; $script:PastCustomer = $null }
}

function Invoke-Practice {
    $dir = Join-Path "$DataRoot\" '연습'
    while ($true) {
        Write-Host ''
        Write-Host ' ===== 연습 모드 =====' -ForegroundColor White
        Write-Host '  가짜 고객, 가짜 고장입니다. 이 PC의 설정은 바꾸지 않고, 기록도 "연습" 폴더에 따로 저장합니다.' -ForegroundColor DarkGray
        $done = Get-PracticeResults $dir
        foreach ($c in $PracticeCases) { Write-Host "  $($c.Id). $($c.Name)$(if ($done.ContainsKey($c.Id)) { "   지난 결과 $($done[$c.Id])" })" }
        $a = ([string](Read-Host '  연습할 번호 (엔터 = 끝)')).Trim()
        if (-not $a) { return }
        $pick = @($PracticeCases | Where-Object { $_.Id -eq $a })
        if (-not $pick.Count) { Write-Host "  1~$($PracticeCases.Count) 가운데 고르세요." -ForegroundColor Yellow; continue }
        try { Invoke-PracticeCase $pick[0] $dir } catch { Write-Host "  연습을 계속할 수 없습니다: $($_.Exception.Message)" -ForegroundColor Red }
    }
}
