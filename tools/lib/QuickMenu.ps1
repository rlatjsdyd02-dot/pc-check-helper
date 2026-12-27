# 간단 화면(M)과 메뉴 찾기(처음 화면에 말로 입력). 메뉴 번호는 전체 화면과 똑같이 씁니다.

$FavDefault = '4-1,4-3,4-4,4-7,4-16,5,3-1,6-8'

# 메뉴마다 고객이나 기사가 쓸 만한 말. 메뉴를 새로 만들면 여기에도 넣으세요.
$MenuWords = @{
    'Invoke-VisitStart'       = '방문시작 도착'
    'Invoke-AllInOne'         = '올인원 점검 진단 한번에 전체진단'
    'Invoke-WrapUp'           = '방문마무리 떠나기 끝내기 서명'
    'Invoke-Practice'         = '연습 훈련 교육 배우기'
    'Invoke-FullReportMenu'   = '점검 보고서 사양 드라이버확인 디스크 배터리 블루스크린 백신'
    'Invoke-ProcessCleanup'   = '느려 느린 느림 버벅 렉 멈춤 속도 메모리 램 프로세스 프로그램종료 끄기'
    'Invoke-StartupManager'   = '느려 느림 부팅 켜지는 켤때 시작프로그램 자동실행'
    'Invoke-TempCleanup'      = '용량 임시 캐시 찌꺼기 청소 정리 공간'
    'Invoke-QuickOptimize'    = '느려 느린 느림 버벅 렉 속도 최적화 빠르게 전원 절전'
    'Invoke-OptimizeMenu'     = '최적화 조각모음 디스크 ssd'
    'Find-BigFolders'         = '용량 공간 부족 꽉 큰파일 큰폴더 디스크'
    'Invoke-SystemFileCheck'  = '블루스크린 파란화면 오류 손상 복구 시스템파일 sfc dism'
    'Invoke-ComponentCleanup' = '용량 공간 업데이트 찌꺼기'
    'Invoke-OptimizeUndo'     = '되돌리기 원래대로 취소'
    'Invoke-PrintDiagnosis'   = '인쇄 출력 안돼 안되 안됨 안나와 안나옴 오프라인 진단 프린터고장'
    'Invoke-TestPrint'        = '테스트 시험 인쇄 출력 확인'
    'Invoke-PrinterFinder'    = '프린터찾기 찾기 검색 아이피 ip 잔량 토너 잉크 웹관리 모델'
    'Invoke-PrinterInstall'   = '프린터설치 설치 추가 드라이버 새프린터 usb'
    'Invoke-PrinterProfileMenu' = '여러pc 같은프린터 설정저장 똑같이'
    'Invoke-PrinterPortChange'  = 'wsd 고정ip 포트 끊김 연결방식'
    'Repair-Spooler'          = '막힘 막혔 스풀러 대기열 대기문서 안지워 삭제중'
    'Invoke-InstallCardMenu'  = '기록카드 설치기록 시리얼 매수 카운터 방문이력'
    'Open-PrinterSettings'    = '프린터설정 제어판 장치및프린터'
    'Invoke-ScanFolderSetup'  = '스캔 스캐너 공유폴더 smb 스캔폴더'
    'Invoke-PrinterShareMenu' = '공유 공유프린터 다른pc'
    'Invoke-PrinterCleanup'   = '프린터삭제 안쓰는 드라이버삭제 포트삭제 정리'
    'Invoke-FinishCheck'      = '마무리점검 확인 빠뜨린'
    'Invoke-WifiPrinterMenu'  = '와이파이 wifi wi-fi 무선 끊김 끊겨 공유기 비밀번호 ip바뀜'
    'Invoke-IpConflictMenu'   = 'ip충돌 충돌 빈ip 아이피 겹침 고정ip'
    'Invoke-ErrorBook'        = '오류코드 에러 코드 오류 용지걸림 종이걸림 걸림'
    'Invoke-PrinterSwap'      = '교체 바꾸기 새프린터 헌프린터 설정옮기기 이전'
    'Invoke-NetworkDiagnosis' = '인터넷 네트워크 안돼 안됨 연결 dns 공유기 랜 와이파이'
    'Set-CustomerInfo'        = '고객정보 상호 담당자'
    'New-CustomerReport'      = '확인서 서명 작업확인서 고객보고서'
    'Invoke-DailySummary'     = '업무일지 하루 일지'
    'Invoke-NewVisit'         = '새방문 다른고객'
    'Open-EasyReport'         = '쉬운결과지 결과지 고객설명'
    'New-PrinterGuide'        = '안내문 사용법 설명서 사용안내'
    'Set-CompanyInfo'         = '회사정보 로고 전화번호 연락처'
    'Show-CompanyHistory'     = '이력 지난방문 고객사'
    'Invoke-TodoMenu'         = '할일 메모 다음방문'
    'Invoke-SupplyPlan'       = '소모품 토너 잉크 교체예정 떨어질 잔량'
    'Invoke-PrepList'         = '준비물 챙길 가져갈 나가기전 출발'
    'Invoke-MonthlyReport'    = '월간 한달 통계 실적'
    'New-RestorePoint'        = '복원지점 복원 되돌리기 백업'
    'Open-ReportFolder'       = '보고서폴더 폴더열기 문서'
    'Invoke-KitUpdate'        = '업데이트 새버전 최신'
    'Invoke-RecordBackup'     = '백업 기록백업'
    'Invoke-RecordRestore'    = '되살리기 복구 백업가져오기'
    'Invoke-DriverShelf'      = '드라이버폴더 드라이버점검 32비트 64비트 드라이버'
    'Invoke-Leftover'         = '남은기록 흔적 지우기 삭제 개인정보'
    'Invoke-SelfCheck'        = '자가점검 usb점검 손상 파일확인'
}

# 바로 실행할 수 있는 모든 메뉴를 한 줄로
function Get-MenuIndex {
    New-Obj @{ No = 'S'; Title = '방문 시작'; Action = 'Invoke-VisitStart'; Pause = $true }
    New-Obj @{ No = 'A'; Title = '올인원 점검'; Action = 'Invoke-AllInOne'; Pause = $true }
    New-Obj @{ No = 'F'; Title = '방문 마무리'; Action = 'Invoke-WrapUp'; Pause = $true }
    New-Obj @{ No = 'P'; Title = '연습 모드'; Action = 'Invoke-Practice'; Pause = $true }
    for ($i = 0; $i -lt @($MainMenu).Count; $i++) {
        $m = $MainMenu[$i]; $items = @($m.Items)
        if (-not $items.Count) { New-Obj @{ No = "$($i + 1)"; Title = $m.Title; Action = $m.Action; Pause = $true }; continue }
        for ($j = 0; $j -lt $items.Count; $j++) { New-Obj @{ No = "$($i + 1)-$($j + 1)"; Title = $items[$j].Title; Action = $items[$j].Action; Pause = $items[$j].Pause } }
    }
}

function Get-MenuKey([string]$s) { return ($s.ToLower() -replace '[\s\-_.,!?"''()/·]', '') }

# 메뉴 제목과 위의 말 가운데 겹치는 것이 많은 순서로
function Find-Menus([string]$query) {
    $q = Get-MenuKey $query
    if ($q.Length -lt 2) { return @() }
    $terms = @($query -split '\s+' | ForEach-Object { Get-MenuKey $_ } | Where-Object { $_.Length -ge 2 })
    $out = New-Object System.Collections.ArrayList; $n = 0
    foreach ($m in @(Get-MenuIndex)) {
        $n++; $score = 0
        $title = Get-MenuKey $m.Title
        $words = @(([string]$MenuWords[[string]$m.Action]) -split ' ' | ForEach-Object { Get-MenuKey $_ } | Where-Object { $_ })
        if ($title.Contains($q)) { $score += 10 + $q.Length }
        foreach ($t in $terms) {
            if ($title.Contains($t)) { $score += 2 * $t.Length }
            elseif (@($words | Where-Object { $_.Contains($t) }).Count) { $score += $t.Length }
        }
        foreach ($w in $words) { if ($w.Length -ge 2 -and $q.Contains($w)) { $score += 2 * $w.Length } }
        if ($score) { [void]$out.Add((New-Obj @{ Score = $score; Order = $n; Item = $m })) }
    }
    $sorted = @($out | Sort-Object @{ Expression = { $_.Score }; Descending = $true }, @{ Expression = { $_.Order }; Descending = $false })
    if (-not $sorted.Count) { return @() }
    $min = $sorted[0].Score / 4
    return @($sorted | Where-Object { $_.Score -ge $min } | Select-Object -First 8 | ForEach-Object { $_.Item })
}

# 고른 메뉴를 돌려줌 (취소하거나 못 찾으면 $null)
function Select-MenuBySearch([string]$query) {
    $hits = @(Find-Menus $query)
    Write-Host ''
    if (-not $hits.Count) {
        Write-Host "  '$query'(으)로 찾은 메뉴가 없습니다. 다른 말로 찾아 보세요 (예: 스캔, 느려요, 와이파이)." -ForegroundColor Yellow
        [void](Read-Host '  엔터를 누르면 처음 메뉴로 돌아갑니다')
        return $null
    }
    Write-Host "  '$query'(으)로 찾은 메뉴" -ForegroundColor White
    for ($i = 0; $i -lt $hits.Count; $i++) { Write-Host ('  {0}. {1}  ({2})' -f ($i + 1), $hits[$i].Title, $hits[$i].No) }
    while ($true) {
        $a = ([string](Read-Host '  실행할 줄 번호 (엔터 = 취소)')).Trim()
        if (-not $a) { return $null }
        if ($a -match '^\d$' -and [int]$a -ge 1 -and [int]$a -le $hits.Count) { return $hits[[int]$a - 1] }
        Write-Host "  1~$($hits.Count) 가운데 입력하세요." -ForegroundColor Yellow
    }
}

# ---------------------------------------------------------------- 간단 화면
function Test-SimpleMenu {
    $s = Read-KeyValueFile (Get-SettingsPath)
    return [bool]($s -and $s.SimpleMenu -eq 'Y')
}
function Switch-SimpleMenu {
    $on = -not (Test-SimpleMenu)
    Save-Settings @{ SimpleMenu = $(if ($on) { 'Y' } else { 'N' }) }
}

# 저장해 둔 번호 가운데 지금 있는 메뉴만
function Get-FavMenus {
    $s = Read-KeyValueFile (Get-SettingsPath)
    $txt = if ($s -and $s.FavMenu) { [string]$s.FavMenu } else { $FavDefault }
    $all = @(Get-MenuIndex)
    foreach ($n in ($txt -split ',')) { foreach ($m in $all) { if ($m.No -eq $n.Trim()) { $m; break } } }
}

function Show-SimpleMenu {
    Write-Host '  [간단 화면]' -ForegroundColor Cyan
    foreach ($m in @(Get-FavMenus)) { Write-Host '  ' -NoNewline; Write-Host (Format-Pad $m.No 6) -NoNewline -ForegroundColor White; Write-Host $m.Title }
    Write-Host '  E. 이 목록 바꾸기' -ForegroundColor DarkGray
}

function Edit-FavMenus {
    Write-Host ''
    Write-Host ' ===== 간단 화면 목록 바꾸기 =====' -ForegroundColor White
    foreach ($m in @(Get-MenuIndex | Where-Object { $_.No -match '^\d' })) { Write-Host ('  {0,-5} {1}' -f $m.No, $m.Title) }
    Write-Host "  지금: $((@(Get-FavMenus) | ForEach-Object { $_.No }) -join ', ')" -ForegroundColor Cyan
    while ($true) {
        $a = ([string](Read-Host '  보여 줄 번호를 순서대로 (예: 4-1,4-4,5 / R = 처음 목록으로 / 엔터 = 그대로)')).Trim()
        if (-not $a) { return }
        if ($a -match '^[Rrㄱ]$') { Save-Settings @{ FavMenu = $FavDefault }; Write-Host '  처음 목록으로 되돌렸습니다.' -ForegroundColor Green; return }
        $nos = @(Get-MenuIndex | ForEach-Object { $_.No } | Where-Object { $_ -match '^\d' })
        $want = @($a -split '[,\s]+' | Where-Object { $_ } | Select-Object -Unique)
        $bad = @($want | Where-Object { $nos -notcontains $_ })
        if ($bad.Count) { Write-Host "  없는 번호입니다: $($bad -join ', ')" -ForegroundColor Red; continue }
        if ($want.Count -gt 12) { Write-Host '  12개까지만 넣을 수 있습니다.' -ForegroundColor Red; continue }
        Save-Settings @{ FavMenu = ($want -join ',') }
        Write-Host '  저장했습니다.' -ForegroundColor Green
        return
    }
}
