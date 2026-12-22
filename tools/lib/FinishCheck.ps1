# 설치 마무리 점검: 떠나기 전에 빠뜨린 것이 없는지 확인하고, 결과를 작업 확인서에 넣습니다. (PowerShell 2.0 호환)

function Get-FinishPath { Get-VisitPath '마무리점검' }

# 한 줄 = 프린터 <탭> 항목 <탭> 결과(확인/문제/해당 없음) <탭> 메모
function Get-FinishRows {
    $p = Get-FinishPath
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    $rows = New-Object System.Collections.ArrayList
    foreach ($l in (Get-Content -LiteralPath $p -Encoding UTF8)) {
        $x = ([string]$l).Split("`t")
        if ($x.Count -ge 4) { [void]$rows.Add((New-Obj @{ Printer = $x[0]; Item = $x[1]; Result = $x[2]; Memo = $x[3]; _Level = $(if ($x[2] -eq '문제') { 'warn' } elseif ($x[2] -eq '확인') { 'ok' } else { 'muted' }) })) }
    }
    return @($rows)
}

# 같은 프린터를 다시 점검하면 앞 결과를 바꿉니다.
function Save-FinishRows([string]$printer, $rows) {
    Initialize-Dir $LogDir
    $all = @(@(Get-FinishRows | Where-Object { $_.Printer -ne $printer }) + @($rows))
    $lines = @($all | Where-Object { $_ } | ForEach-Object { $o = $_; (@($o.Printer, $o.Item, $o.Result, $o.Memo) | ForEach-Object { ([string]$_) -replace '[\t\r\n]+', ' ' }) -join "`t" })
    Write-Utf8File (Get-FinishPath) (($lines -join "`r`n") + "`r`n")
}

function New-FinishRow([string]$printer, [string]$item, [string]$result, [string]$memo = '') {
    $color = switch ($result) { '확인' { 'Green' } '문제' { 'Yellow' } default { 'DarkGray' } }
    Write-Host ("     [{0}] {1}" -f $result, $item) -ForegroundColor $color
    New-Obj @{ Printer = $printer; Item = $item; Result = $result; Memo = $memo }
}

# Y = 확인, N = 문제(메모), 엔터 = 해당 없음
function Read-FinishAnswer([string]$printer, [string]$item, [string]$question, [string]$memo = '') {
    while ($true) {
        $a = ([string](Read-Host "  $question (Y/N, 엔터 = 해당 없음)")).Trim()
        if (-not $a) { return (New-FinishRow $printer $item '해당 없음' $memo) }
        if (Test-Yes $a) { return (New-FinishRow $printer $item '확인' $memo) }
        if ($a -match '^(n|no|아니|ㅜ)') {
            $why = ([string](Read-Host '     남은 일이나 이유 (작업 확인서에 들어갑니다, 엔터 = 없음)')).Trim()
            return (New-FinishRow $printer $item '문제' $(if ($why) { $why } else { $memo }))
        }
        Write-Host '     Y, N 또는 엔터로 답해 주세요.' -ForegroundColor Yellow
    }
}

# -Only: 끝의 문서 질문을 하지 않음 (방문 마무리에서 사용)
function Invoke-FinishCheck([switch]$Only) {
    Write-Host ''
    Write-Host ' ===== 설치 마무리 점검 =====' -ForegroundColor White
    $name = Select-InstalledPrinter '  점검할 프린터 번호 (엔터 = 취소)'
    if (-not $name) { Write-Host '  취소했습니다.'; return }
    $x = Get-PrinterData | Where-Object { $_.Name -eq $name } | Select-Object -First 1
    $rows = New-Object System.Collections.ArrayList
    Write-Host ''
    Write-Host "  [$name]" -ForegroundColor Cyan

    # 1. 상태 (자동)
    $bad = @()
    if ($x.Ping -eq '응답 없음') { $bad += "네트워크 응답 없음($($x.Address))" }
    if ($x.Status -like '오프라인*' -or $x.Status -eq '중지됨') { $bad += [string]$x.Status }
    if ($x.Queued) { $bad += "대기 문서 $($x.Queued)개" }
    [void]$rows.Add((New-FinishRow $name '프린터 상태' $(if ($bad.Count) { '문제' } else { '확인' }) $(if ($bad.Count) { $bad -join ', ' } else { [string]$x.Status })))
    if ($bad.Count) { Write-Host "       $($bad -join ', ') → 4-1 자동 진단으로 확인하세요." -ForegroundColor Yellow }

    # 2. 연결 방식
    if ([string]$x.Port -like 'WSD*') {
        [void]$rows.Add((New-FinishRow $name '고정 IP 연결' '문제' 'WSD 연결'))
        Write-Host '       WSD 연결은 나중에 끊길 수 있습니다 → 4-6으로 IP 연결로 바꾸세요 (Windows 범용 드라이버면 제조사 드라이버로 4-4에서 새로 설치).' -ForegroundColor Yellow
    } elseif ($x.Address) {
        [void]$rows.Add((Read-FinishAnswer $name '고정 IP 연결' "프린터 IP($($x.Address))가 바뀌지 않게 해 두었나요? (프린터 고정 IP 또는 공유기 예약)" ([string]$x.Address)))
    } else {
        [void]$rows.Add((New-FinishRow $name '고정 IP 연결' '해당 없음' "$($x.Type)"))
    }

    # 3. 기본 프린터
    if ($x.Default) { [void]$rows.Add((New-FinishRow $name '기본 프린터' '확인' '기본 프린터로 지정됨')) }
    elseif (Test-Yes (Read-Host '  기본 프린터가 아닙니다. 기본 프린터로 지정할까요? (Y/N)')) {
        try {
            $r = (Get-PrinterWmi $name).SetDefaultPrinter()
            if ($r -and $r.ReturnValue -ne 0) { throw "오류 코드 $($r.ReturnValue)" }
            Write-WorkLog "기본 프린터 지정: $name"
            [void]$rows.Add((New-FinishRow $name '기본 프린터' '확인' '기본 프린터로 지정함'))
        } catch { [void]$rows.Add((New-FinishRow $name '기본 프린터' '문제' "지정 실패: $($_.Exception.Message)")) }
    } else { [void]$rows.Add((New-FinishRow $name '기본 프린터' '해당 없음' '기본 프린터로 쓰지 않음')) }

    # 4. 테스트 인쇄
    if (Test-Yes (Read-Host '  테스트 페이지를 인쇄할까요? 이미 했으면 N (Y/N)')) { [void](Send-PrinterTestPage $name) }
    [void]$rows.Add((Read-FinishAnswer $name '테스트 인쇄' '종이가 깨끗하게 나왔나요? (줄·번짐·글자 깨짐 없음)'))

    # 5. 인쇄 설정
    $prefs = Format-PrinterPrefs (Get-PrinterPrefs $name)
    $q = if ($prefs) { "지금 기본 설정은 '$prefs'입니다. 고객이 원하는 설정인가요?" } else { '양면·컬러·용지 설정이 고객이 원하는 대로인가요?' }
    [void]$rows.Add((Read-FinishAnswer $name '양면·컬러·용지 설정' $q $prefs))

    # 6. 나머지 (직접 확인)
    $st = Read-ScanState
    $scanQ = if ($st) { "복합기에서 스캔해서 PC 폴더($($st.Folder))에 들어오는지 확인했나요?" } else { '스캔을 쓰는 고객이면, 스캔이 되는 것을 확인했나요?' }
    [void]$rows.Add((Read-FinishAnswer $name '스캔' $scanQ))
    [void]$rows.Add((Read-FinishAnswer $name '고객 프로그램에서 인쇄' '고객이 실제로 쓰는 프로그램(한글·엑셀 등)에서도 인쇄해 봤나요?'))
    [void]$rows.Add((Read-FinishAnswer $name '사용 방법 설명' '용지 넣기, 용지 걸림, 토너 교체, 연락처를 고객에게 설명했나요?'))
    [void]$rows.Add((Read-FinishAnswer $name '자리 정리' '포장재와 옛 토너를 치우고 케이블을 정리했나요?'))

    Save-FinishRows $name @($rows)
    $left = @($rows | Where-Object { $_.Result -eq '문제' })
    Write-Host ''
    if ($left.Count) {
        Write-Host "  남은 일 $($left.Count)건:" -ForegroundColor Yellow
        foreach ($l in $left) { Write-Host "   - $($l.Item)$(if ($l.Memo) { ": $($l.Memo)" })" -ForegroundColor Yellow }
        Write-Host '  해결한 뒤 다시 점검하면 결과가 새로 바뀝니다.' -ForegroundColor DarkGray
    } else { Write-Host '  모두 확인했습니다.' -ForegroundColor Green }
    Write-WorkLog "설치 마무리 점검: $name (확인 $(@($rows | Where-Object { $_.Result -eq '확인' }).Count), 남은 일 $($left.Count))"
    if ($Only) { return }
    if (Test-Yes (Read-Host '  이 결과를 넣어 작업 확인서(6-2)를 지금 만들까요? (Y/N)')) { New-CustomerReport }
    if (Test-Yes (Read-Host '  고객에게 드릴 프린터 사용 안내문을 만들까요? (Y/N)')) { New-PrinterGuide $name }
}

# 작업 확인서에 넣을 부분 (점검하지 않았으면 빈 문자열)
function Get-FinishHtml {
    $rows = @(Get-FinishRows)
    if ($rows.Count -eq 0) { return '' }
    $rows = @(Convert-FinishEasy $rows)
    return '<h2>설치 마무리 점검</h2>' + (ConvertTo-HtmlTable $rows @('프린터', '항목', '결과', '메모') @('Printer', 'Item', 'Result', 'Memo'))
}