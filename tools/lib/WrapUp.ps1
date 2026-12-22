# 방문 마무리 (처음 화면의 F): 떠나기 전에 할 일을 차례대로 이어서 합니다.
# 단계마다 바로 저장되므로, 중간에 그만둬도 다시 F를 누르면 끝낸 단계는 건너뛸 수 있습니다.

$WrapTotal = 6

# 이번 방문에서 만든 문서 가운데 남아 있는 것
function Get-VisitDocs([string]$like = '*') {
    $list = Get-VisitPath '문서목록'
    if (-not (Test-Path -LiteralPath $list)) { return @() }
    return @(Get-Content -LiteralPath $list -Encoding UTF8 | Where-Object { $_ -like $like -and (Test-Path -LiteralPath (Join-Path $ReportDir $_)) } | Select-Object -Unique)
}

# 돌려주는 값: do / skip / quit.  $done이 있으면 엔터 = 건너뛰기, 없으면 엔터 = 하기
function Read-WrapStep([int]$no, [string]$title, [string]$done = '') {
    Write-Host ''
    Write-Host " [$no/$WrapTotal] $title" -ForegroundColor Cyan
    if ($done) { Write-Host "  이미 했습니다: $done" -ForegroundColor Green }
    $q = if ($done) { '  엔터 = 다음으로, Y = 다시 하기, Q = 그만' } else { '  엔터 = 하기, S = 건너뛰기, Q = 그만' }
    while ($true) {
        $a = ([string](Read-Host $q)).Trim()
        if (-not $a) { if ($done) { return 'skip' } else { return 'do' } }
        if ($a -match '^[Qqㅂ]$') { return 'quit' }
        if ($a -match '^[SsNnㄴㅜ]$') { return 'skip' }
        if (Test-Yes $a) { return 'do' }
        Write-Host '  엔터, Y, S, Q 가운데 하나를 입력하세요.' -ForegroundColor Yellow
    }
}

# 이번 방문의 마무리 점검에 나온 프린터 이름
function Get-WrapPrinters { return @(Get-FinishRows | ForEach-Object { [string]$_.Printer } | Where-Object { $_ } | Select-Object -Unique) }

# 이번 방문의 작업 기록에 "앞말: 프린터 이름"이 있는 프린터
function Get-LoggedPrinters([string]$head) {
    return @(Get-WorkLog | ForEach-Object { $_ -replace '^\[[0-9:]+\]\s*', '' } | Where-Object { $_.StartsWith("${head}: ") } | ForEach-Object { $_.Substring($head.Length + 2) } | Select-Object -Unique)
}

# 점검한 프린터마다 실행 (한 대면 바로, 여러 대면 물어보고, 점검한 것이 없으면 목록에서 고르기)
function Get-WrapTargets([string]$what, $already) {
    $names = @(Get-WrapPrinters | Where-Object { @($already) -notcontains $_ })
    if (-not $names.Count) {
        $n = Select-InstalledPrinter "  $what 만들 프린터 번호 (엔터 = 취소)"
        if ($n) { return @($n) }
        return @()
    }
    if ($names.Count -eq 1) { Write-Host "  프린터: $($names[0])"; return @($names) }
    return @(foreach ($n in $names) { if (Test-Yes (Read-Host "  '$n'의 $what 만들까요? (Y/N)")) { $n } })
}

# 확인서를 만든 뒤에 한 작업이 있으면 다시 만드는 것이 좋음
function Test-ReportOld([string]$name) {
    $log = Get-VisitPath '작업기록'
    if (-not $name -or -not (Test-Path -LiteralPath $log)) { return $false }
    return (((Get-Item -LiteralPath $log).LastWriteTime - (Get-Item -LiteralPath (Join-Path $ReportDir $name)).LastWriteTime).TotalSeconds -gt 10)
}

function Invoke-WrapTodo {
    $co = Get-CurrentCompany
    $open = @(if ($co) { Get-OpenTodos $co })
    if ($open.Count) {
        Write-Host "  '$co'에 남아 있는 할 일"
        for ($i = 0; $i -lt $open.Count; $i++) { Write-Host ('  {0,2}. {1}  ({2})' -f ($i + 1), $open[$i].Text, $open[$i].Date) }
        while ($true) {
            $a = ([string](Read-Host '  오늘 끝낸 번호 (예: 1 또는 1,3 / 엔터 = 없음)')).Trim()
            if (-not $a -or (Complete-Todos $open $a)) { break }
        }
    }
    # 마무리 점검에서 해결하지 못한 것
    $have = @(if ($co) { Get-OpenTodos $co } else { Get-Todos | Where-Object { -not $_.Company -and -not $_.Done } }) | ForEach-Object { $_.Text }
    $left = @(Get-FinishRows | Where-Object { $_.Result -eq '문제' } | ForEach-Object { "$($_.Printer): $($_.Item)$(if ($_.Memo) { " - $($_.Memo)" })" } | Where-Object { @($have) -notcontains $_ })
    if ($left.Count) {
        Write-Host "  마무리 점검에서 남은 일 $($left.Count)건" -ForegroundColor Yellow
        foreach ($l in $left) { Write-Host "   - $l" -ForegroundColor Yellow }
        if (Test-Yes (Read-Host '  다음 방문 때 할 일로 적어 둘까요? (Y/N)')) { foreach ($l in $left) { Add-Todo $co $l }; Write-Host "  $($left.Count)건을 적었습니다." -ForegroundColor Green }
    }
    while ($true) {
        $t = ([string](Read-Host '  다음에 할 일 (예: 검정 토너 가져가기 / 엔터 = 없음)')).Trim()
        if (-not $t) { break }
        Add-Todo $co $t
        Write-Host '  적었습니다.' -ForegroundColor Green
    }
}

function Invoke-WrapUp {
    $openDocs = -not $NoOpen
    $NoOpen = $true      # 이 함수 안에서 만드는 문서는 바로 열지 않고, 끝에 한꺼번에 엽니다.
    $startDocs = @(Get-VisitDocs)
    $skipped = New-Object System.Collections.ArrayList
    Write-Host ''
    Write-Host ' ===== 방문 마무리 =====' -ForegroundColor White
    Write-Host '  고객 정보 → 마무리 점검 → 설치 기록 카드 → 사용 안내문 → 작업 확인서 → 할 일 순서로 진행합니다.' -ForegroundColor DarkGray
    Write-Host '  필요 없는 단계는 건너뛰세요. 문서는 마지막에 한꺼번에 엽니다.' -ForegroundColor DarkGray

    for ($no = 1; $no -le $WrapTotal; $no++) {
        $title = ''; $done = ''
        switch ($no) {
            1 { $title = '고객 정보'; $c = Get-CustomerInfo
                if ($c -and -not (Test-Blank $c.Company)) { $done = "$($c.Company) $($c.Person)".Trim() + " / 방문 목적: $(if ($c.Purpose) { $c.Purpose } else { '없음' })" } }
            2 { $title = '설치 마무리 점검 (프린터 작업이 없었으면 건너뛰기)'
                $n = @(Get-WrapPrinters); if ($n.Count) { $done = ($n -join ', ') + " (남은 일 $(@(Get-FinishRows | Where-Object { $_.Result -eq '문제' }).Count)건)" } }
            3 { $title = '설치 기록 카드 (다음 방문 때 모델·IP·시리얼을 찾아볼 수 있음)'
                $n = @(Get-LoggedPrinters '설치 기록 카드'); if ($n.Count -and -not @(Get-WrapPrinters | Where-Object { $n -notcontains $_ }).Count) { $done = $n -join ', ' } }
            4 { $title = '프린터 사용 안내문 (고객에게 드리는 한 장)'
                $n = @(Get-LoggedPrinters '프린터 사용 안내문'); if ($n.Count -and -not @(Get-WrapPrinters | Where-Object { $n -notcontains $_ }).Count) { $done = $n -join ', ' } }
            5 { $title = '작업 확인서 (고객 서명용)'; $n = @(Get-VisitDocs '작업확인서_*')
                if ($n.Count) {
                    if (Test-ReportOld $n[$n.Count - 1]) { $title += ' - 앞에서 만든 뒤에 한 작업이 있어 다시 만드는 것이 좋습니다' } else { $done = $n[$n.Count - 1] }
                } }
            6 { $title = '할 일 정리 (끝낸 일, 다음에 할 일)' }
        }
        $a = Read-WrapStep $no $title $done
        $short = ($title -split ' \(| - ')[0]
        if ($a -eq 'quit') { Write-Host ''; Write-Host '  여기까지 저장했습니다. 다시 F를 누르면 이어서 할 수 있습니다.' -ForegroundColor Yellow; break }
        if ($a -eq 'skip') { if (-not $done) { [void]$skipped.Add($short) }; continue }
        try {
            switch ($no) {
                1 { Set-CustomerInfo }
                2 { while ($true) { Invoke-FinishCheck -Only; if (-not (Test-Yes (Read-Host '  다른 프린터도 점검할까요? (Y/N)'))) { break } } }
                3 {
                    foreach ($p in @(Get-WrapTargets '설치 기록 카드를' $(if ($done) { @() } else { @(Get-LoggedPrinters '설치 기록 카드') }))) {
                        $t = @(Get-FinishRows | Where-Object { $_.Printer -eq $p -and $_.Item -eq '테스트 인쇄' } | Select-Object -First 1)
                        [void](New-InstallCard $p $(if ($t.Count) { "$($t[0].Result) $($t[0].Memo)".Trim() } else { '(기록만 함)' }))
                    }
                }
                4 { foreach ($p in @(Get-WrapTargets '사용 안내문을' $(if ($done) { @() } else { @(Get-LoggedPrinters '프린터 사용 안내문') }))) { New-PrinterGuide $p } }
                5 { New-CustomerReport }
                6 { Invoke-WrapTodo }
            }
        } catch { Write-Host "  이 단계에서 오류가 났습니다: $($_.Exception.Message)" -ForegroundColor Red; Write-Host '  다음 단계로 넘어갑니다. 끝난 뒤 이 단계만 다시 해 보세요.' -ForegroundColor Yellow; [void]$skipped.Add("$short(오류)") }
    }

    # 정리
    $docs = @(Get-VisitDocs)
    $print = @($docs | Where-Object { $_ -like '사용안내문_*' -or $_ -like '작업확인서_*' -or $_ -like '고객결과지_*' })
    Write-Host ''
    Write-Host ' ----- 정리 -----' -ForegroundColor White
    $tm = Get-WorkTimeText
    if ($tm) { Write-Host "  작업 시간: $tm" }
    if ($skipped.Count) { Write-Host "  하지 않은 단계: $(@($skipped) -join ', ')" -ForegroundColor Yellow }
    if ($print.Count) { Write-Host '  고객에게 드릴 수 있는 문서'; foreach ($d in $print) { Write-Host "   - $d" } }
    $co = Get-CurrentCompany
    if ($co) { $n = @(Get-OpenTodos $co).Count; if ($n) { Write-Host "  '$co'에 남은 할 일: ${n}건 (다시 방문하면 알려 드립니다)" -ForegroundColor Yellow } }
    Write-Host '  떠나기 전: 공구·케이블·포장재를 챙기고, USB는 프로그램을 닫은 뒤 "하드웨어 안전하게 제거"로 빼세요.' -ForegroundColor DarkGray

    $new = @($docs | Where-Object { $startDocs -notcontains $_ -and ($_ -like '사용안내문_*' -or $_ -like '작업확인서_*') })
    if ($new.Count -and (Test-Yes (Read-Host "  새로 만든 고객용 문서 $($new.Count)개를 열까요? (Y/N)"))) {
        foreach ($d in $new) { if ($openDocs) { Start-Process (Join-Path $ReportDir $d) } }
    }
}
