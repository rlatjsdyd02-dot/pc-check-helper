# 방문 시작 (처음 화면의 S): 도착해서 할 일을 차례대로 이어서 합니다. 방문 마무리(F)와 짝입니다.

# ================================================================ 고객에게 먼저 물어볼 것 (재부팅, 꺼도 되는 프로그램)
function Get-AskPath { Get-VisitPath '방문확인' }
function Get-AskInfo { return (Read-KeyValueFile (Get-AskPath)) }

# 화면에 보여 줄 한 줄 (물어보지 않았으면 '')
function Get-AskText {
    $a = Get-AskInfo
    if (-not $a) { return '' }
    $t = "재부팅 $($a.Reboot)"
    if ($a.Close) { $t += ", 꺼도 되는 프로그램: $($a.Close)" }
    return $t
}

function Set-AskInfo {
    Write-Host '  고객에게 물어보세요. 답은 처음 화면과 프로그램 종료(2-1)에 표시됩니다.' -ForegroundColor DarkGray
    $re = ''
    while (-not $re) {
        $a = ([string](Read-Host '  작업 중에 PC를 다시 시작해도 되나요? (Y/N, 엔터 = 아직 모름)')).Trim()
        if (-not $a) { $re = '아직 모름' } elseif (Test-Yes $a) { $re = '가능' } elseif ($a -match '^(n|no|아니|ㅜ)') { $re = '불가' }
        else { Write-Host '  Y, N 또는 엔터로 답해 주세요.' -ForegroundColor Yellow }
    }
    $close = ([string](Read-Host '  꺼도 되는 프로그램이 있나요? (예: 카카오톡, 크롬 / 엔터 = 없음)')).Trim()
    Initialize-Dir $LogDir
    Save-KeyValueFile (Get-AskPath) (New-Obj @{ Reboot = $re; Close = $close })
    if ($re -eq '가능') {
        Write-Host '  다시 시작하기 전에 고객이 하던 문서를 저장했는지 꼭 확인하세요.' -ForegroundColor Yellow
        $up = Get-UptimeInfo
        if ($up.Days -ge 3) { Write-Host "  이 PC는 $($up.Text) 동안 켜져 있었습니다. 지금 '다시 시작'한 뒤 프로그램을 켜고 S를 누르면 이어서 할 수 있습니다." -ForegroundColor Yellow }
    } elseif ($re -eq '불가') {
        Write-Host '  다시 시작이 필요한 작업(네트워크 초기화, 시스템 파일 복구 등)은 미루거나 고객과 다시 상의하세요.' -ForegroundColor Yellow
    }
}

# 방문 목적에 나온 말로 다음에 쓸 메뉴를 알려 줌
function Get-NextHints([string]$purpose) {
    $h = @()
    if ($purpose -match '안\s*(됨|돼|되|나)|인쇄\s*(불가|오류)|막힘|걸림|줄|번짐') { if ($purpose -match '인쇄|출력|프린터|복합기') { $h += '4-1 인쇄 문제 자동 진단' } }
    if ($purpose -match '(?<!공유기\s*)설치|(프린터|복합기)\s*교체') { $h += '4-3 네트워크 프린터 찾기 → 4-4 프린터 설치 마법사' }
    if ($purpose -match '오류|에러|코드') { $h += '4-16 오류 코드 메모장' }
    if ($purpose -match '스캔') { $h += '4-10 스캔 폴더 설정' }
    if ($purpose -match '공유(?!기)') { $h += '4-11 프린터 공유' }
    if ($purpose -match '인터넷|네트워크') { $h += '5 네트워크 진단' }
    if ($purpose -match '와이파이|wi-?fi|무선|공유기') { $h += '4-14 Wi-Fi 프린터 관리' }
    if ($purpose -match '느림|느려|속도|버벅|최적화') { $h += '7 복원 지점 → 2 속도 개선 → 3-1 빠른 최적화' }
    return $h
}

function Invoke-VisitStart {
    $WrapTotal = 4       # Read-WrapStep이 이 값으로 [1/4]를 표시합니다 (이 함수 안에서만 바뀜).
    $skipped = New-Object System.Collections.ArrayList
    $quit = $false
    Write-Host ''
    Write-Host ' ===== 방문 시작 =====' -ForegroundColor White
    Write-Host '  고객 정보 → 지난 이력 → 고객에게 물어볼 것 → 올인원 점검 순서로 진행합니다.' -ForegroundColor DarkGray

    for ($no = 1; $no -le $WrapTotal; $no++) {
        $title = ''; $done = ''; $co = Get-CustomerInfo
        $name = if ($co -and -not (Test-Blank $co.Company)) { ([string]$co.Company).Trim() } else { '' }
        switch ($no) {
            1 { $title = '고객 정보와 남겨 둔 할 일'; if ($name) { $done = "$name $($co.Person)".Trim() + ' (다른 고객이면 Y로 다시 입력)' } }
            2 { $title = '이 고객사의 지난 이력' }
            3 { $title = '고객에게 물어볼 것 (재부팅, 꺼도 되는 프로그램)'; $done = Get-AskText }
            4 { $title = '올인원 점검 (PC·네트워크·프린터, 30초~2분)'; $o = Read-KeyValueFile (Get-AllInOnePath); if ($o) { $done = "$($o.LastTime)에 점검함" } }
        }
        if ($no -eq 2) {
            # 지난 방문이 없으면 묻지 않고 넘어감
            $k = Get-CompanyKey $name; $now = Get-VisitKey
            $past = @(if ($name) { Get-CustomerVisits | Where-Object { $_.CKey -eq $k -and $_.Key -ne $now } })
            if (-not $past.Count) {
                Write-Host ''; Write-Host " [$no/$WrapTotal] $title" -ForegroundColor Cyan
                Write-Host "  $(if ($name) { "'$name'의 지난 방문 기록이 없습니다. 다음 단계로 넘어갑니다." } else { '고객사를 넣지 않아 건너뜁니다.' })" -ForegroundColor DarkGray
                continue
            }
        }
        $a = Read-WrapStep $no $title $done
        $short = ($title -split ' \(')[0]
        if ($a -eq 'quit') { $quit = $true; Write-Host ''; Write-Host '  여기까지 저장했습니다. 다시 S를 누르면 이어서 할 수 있습니다.' -ForegroundColor Yellow; break }
        if ($a -eq 'skip') {
            if (-not $done) { [void]$skipped.Add($short) }
            if ($no -eq 1 -and $name) { Show-CompanyReminder $name }     # 이미 입력한 고객이어도 할 일은 알려 줌
            continue
        }
        try {
            switch ($no) {
                1 { Set-CustomerInfo }
                2 { $NoOpen = $true; try { Show-CompanyHistory $name } finally { Remove-Variable NoOpen -Scope 0 } }   # 화면에만 보여 줌
                3 { Set-AskInfo }
                4 { Invoke-AllInOne }
            }
        } catch { Write-Host "  이 단계에서 오류가 났습니다: $($_.Exception.Message)" -ForegroundColor Red; Write-Host '  다음 단계로 넘어갑니다. 끝난 뒤 이 단계만 다시 해 보세요.' -ForegroundColor Yellow; [void]$skipped.Add("$short(오류)") }
    }
    if ($quit) { return }

    # 정리
    $c = Get-CustomerInfo
    Write-Host ''
    Write-Host ' ----- 준비 끝 -----' -ForegroundColor White
    if ($skipped.Count) { Write-Host "  하지 않은 단계: $(@($skipped) -join ', ')" -ForegroundColor Yellow }
    $ask = Get-AskText
    if ($ask) { Write-Host "  $ask" }
    if ($c -and -not (Test-Blank $c.Company)) { foreach ($t in @(Get-OpenTodos $c.Company)) { Write-Host "  ★ 할 일: $($t.Text)" -ForegroundColor Yellow } }
    $hints = @(if ($c) { Get-NextHints ([string]$c.Purpose) })
    if ($hints.Count) { Write-Host "  방문 목적($($c.Purpose))에 맞는 메뉴"; foreach ($x in $hints) { Write-Host "   → $x" -ForegroundColor Cyan } }
    Write-Host '  작업이 끝나면 처음 화면에서 F(방문 마무리)를 누르세요.' -ForegroundColor DarkGray
}
