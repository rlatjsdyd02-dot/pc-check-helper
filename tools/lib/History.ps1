# 고객사별 이력(6-8)과 할 일 메모(6-9). 기사용이며, 고객에게 주는 문서에는 들어가지 않습니다.

# ================================================================ 고객사 이름 맞춰 보기
# "(주)한빛 상사", "주식회사 한빛상사", "한빛상사"를 같은 곳으로 봅니다.
function Get-CompanyKey([string]$name) {
    $n = $name.Trim().ToLower()
    $k = $n -replace '\(\s*주\s*\)|㈜|주식회사|\(\s*유\s*\)|유한회사|\s', ''
    if ($k) { return $k }
    return $n
}

function Format-Day([string]$day) { if ($day -match '^(\d{4})(\d\d)(\d\d)$') { return "$($Matches[1])-$($Matches[2])-$($Matches[3])" } return $day }

function Test-MyPc {
    $s = Read-KeyValueFile (Get-SettingsPath)
    return [bool]($s -and $s.MyPcId -and $s.MyPcId -eq (Get-MachineId))
}

# 고객 정보가 있는 방문 목록 (최근 것 먼저)
function Get-CustomerVisits([string]$pcId = '') {
    $rows = New-Object System.Collections.ArrayList
    foreach ($f in (Get-FileItems $LogDir)) {
        if ($f.Name -notlike '고객정보_*.txt') { continue }
        $v = ConvertFrom-VisitKey ($f.BaseName.Substring('고객정보_'.Length))
        if (-not $v -or ($pcId -and $v.Id -ne $pcId)) { continue }
        $c = Read-KeyValueFile $f.FullName
        if (-not $c -or (Test-Blank $c.Company)) { continue }
        [void]$rows.Add((New-Obj @{ Key = $v.Key; Day = $v.Day; Time = [string]$c.Time; No = $v.No; Company = ([string]$c.Company).Trim(); CKey = (Get-CompanyKey $c.Company); Person = [string]$c.Person; Place = [string]$c.Place }))
    }
    return @($rows | Sort-Object Day, Time, No -Descending)
}

# 이 PC에서 마지막으로 작업한 고객 (이번 방문에 고객 정보를 아직 안 넣었을 때 알려 주는 용도)
function Get-PastCustomer {
    $key = Get-VisitKey
    if ($script:PastCustomerFor -eq $key) { return $script:PastCustomer }
    $script:PastCustomer = $null; $script:PastCustomerFor = $key
    if (-not (Test-MyPc)) {
        foreach ($v in @(Get-CustomerVisits (Get-MachineId))) { if ($v.Key -ne $key) { $script:PastCustomer = $v; break } }
    }
    return $script:PastCustomer
}

# 지금 방문의 고객사 (없으면 이 PC의 지난 고객사, 그것도 없으면 '')
function Get-CurrentCompany {
    $c = Get-CustomerInfo
    if ($c -and -not (Test-Blank $c.Company)) { return ([string]$c.Company).Trim() }
    $p = Get-PastCustomer
    if ($p) { return $p.Company }
    return ''
}

# ================================================================ 할 일 메모
# 기록\할일메모.txt : 쓴 날 / 고객사 / 할 일 / 끝낸 날 (탭으로 구분)
function Get-TodoPath { Join-Path $LogDir '할일메모.txt' }

function Get-Todos {
    $p = Get-TodoPath
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    $rows = New-Object System.Collections.ArrayList
    foreach ($l in (Get-Content -LiteralPath $p -Encoding UTF8)) {
        $x = ([string]$l).Split("`t")
        if ($x.Count -lt 4) { continue }
        [void]$rows.Add((New-Obj @{ Date = $x[0]; Company = $x[1]; Text = $x[2]; Done = $x[3]; CKey = (Get-CompanyKey $x[1]) }))
    }
    return @($rows)
}

function Save-Todos($rows) {
    Initialize-Dir $LogDir
    $lines = @($rows | Where-Object { $_ } | ForEach-Object { (@($_.Date, $_.Company, $_.Text, $_.Done) | ForEach-Object { ([string]$_) -replace '[\t\r\n]+', ' ' }) -join "`t" })
    Write-Utf8File (Get-TodoPath) (($lines -join "`r`n") + "`r`n")
}

function Get-OpenTodos([string]$company = '') {
    $k = Get-CompanyKey $company
    return @(Get-Todos | Where-Object { -not $_.Done -and (-not $k -or $_.CKey -eq $k) })
}

function Add-Todo([string]$company, [string]$text) {
    $new = New-Obj @{ Date = (Get-Date).ToString('yyyy-MM-dd'); Company = $company.Trim(); Text = $text.Trim(); Done = '' }
    Save-Todos (@(Get-Todos) + @($new))
}

# "1,3"처럼 고른 번호를 완료로 바꿈. 잘못된 번호가 있으면 아무것도 바꾸지 않고 $false
function Complete-Todos($list, [string]$answer) {
    $list = @($list)
    if ($answer -notmatch '^\d+([\s,]+\d+)*$') { Write-Host '  번호를 입력하세요 (예: 1 또는 1,3).' -ForegroundColor Red; return $false }
    $pick = @([regex]::Matches($answer, '\d+') | ForEach-Object { $_.Value } | Select-Object -Unique)
    $bad = @($pick | Where-Object { $_.Length -gt 4 -or [int]$_ -lt 1 -or [int]$_ -gt $list.Count })
    if ($bad.Count) { Write-Host "  없는 번호입니다: $($bad -join ', ')" -ForegroundColor Red; return $false }
    $rows = @(Get-Todos)
    foreach ($n in $pick) {
        $t = $list[[int]$n - 1]
        foreach ($r in $rows) {
            if (-not $r.Done -and $r.Date -eq $t.Date -and $r.Company -eq $t.Company -and $r.Text -eq $t.Text) { $r.Done = (Get-Date).ToString('yyyy-MM-dd'); Write-Host "  완료: $($r.Text)" -ForegroundColor Green; break }
        }
    }
    Save-Todos $rows
    return $true
}
# 고객사를 입력한 직후: 남겨 둔 할 일을 알려 줍니다.
function Show-CompanyReminder([string]$company) {
    if (Test-Blank $company) { return }
    $todo = @(Get-OpenTodos $company)
    if ($todo.Count) {
        Write-Host ''
        Write-Host "  ★ '$company'에 남겨 둔 할 일 $($todo.Count)건" -ForegroundColor Yellow
        foreach ($t in $todo) { Write-Host "     - $($t.Text)  ($($t.Date))" -ForegroundColor Yellow }
        Write-Host '     끝냈으면 6-9에서 완료로 바꾸세요.' -ForegroundColor DarkGray
    }
    $k = Get-CompanyKey $company; $now = Get-VisitKey
    $past = @(Get-CustomerVisits | Where-Object { $_.CKey -eq $k -and $_.Key -ne $now })
    if ($past.Count) { Write-Host "  지난 방문 $($past.Count)번 (마지막 $(Format-Day $past[0].Day)) → 6-8에서 이력을 볼 수 있습니다." -ForegroundColor Cyan }
}

# 처음 화면에 한 줄로 (없으면 '')
function Get-TodoNotice {
    if (Test-MyPc) {
        $n = @(Get-OpenTodos).Count
        if ($n) { return "남은 할 일 ${n}건 → 6-9 (나가기 전에 확인하세요)" }
        return ''
    }
    $c = Get-CustomerInfo
    if ($c -and -not (Test-Blank $c.Company)) {
        $n = @(Get-OpenTodos $c.Company).Count
        if ($n) { return "★ 이 고객사에 남겨 둔 할 일 ${n}건 → 6-9" }
        return ''
    }
    $p = Get-PastCustomer
    if (-not $p) { return '' }
    $n = @(Get-OpenTodos $p.Company).Count
    $more = if ($n) { ", 남겨 둔 할 일 ${n}건" } else { '' }
    return "전에 방문한 PC입니다: $($p.Company) ($(Format-Day $p.Day))$more → 6-1에서 고객 정보를 넣으세요"
}

function Invoke-TodoMenu {
    $all = Test-MyPc          # 내 PC에서는 전부, 고객 PC에서는 그 고객사 것만 보여 줍니다.
    while ($true) {
        $cur = Get-CurrentCompany
        Write-Host ''
        Write-Host ' ===== 할 일 메모 =====' -ForegroundColor White
        if ($all) { $list = @(Get-OpenTodos | Sort-Object Company, Date); Write-Host '  모든 고객사의 남은 할 일' -ForegroundColor DarkGray }
        elseif ($cur) { $list = @(Get-OpenTodos $cur); Write-Host "  '$cur'에 남은 할 일" -ForegroundColor DarkGray }
        else { $list = @(); Write-Host '  지금 고객사를 모릅니다. 6-1에서 고객 정보를 넣으면 그 고객사의 할 일이 나옵니다.' -ForegroundColor DarkGray }
        if (-not $list.Count) { Write-Host '  남은 할 일이 없습니다.' }
        for ($i = 0; $i -lt $list.Count; $i++) {
            $who = if (-not $all) { '' } elseif ($list[$i].Company) { "[$($list[$i].Company)] " } else { '[고객사 없음] ' }
            Write-Host ('  {0,2}. {1}{2}  ({3})' -f ($i + 1), $who, $list[$i].Text, $list[$i].Date)
        }
        Write-Host ''
        Write-Host '   N. 새 할 일 적기'
        if ($list.Count) { Write-Host '   번호. 끝낸 일을 완료로 바꾸기 (예: 1 또는 1,3)' }
        if (-not $all) { Write-Host '   A. 모든 고객사 보기 (다른 고객사 이름이 나옵니다. 고객이 화면을 볼 때는 쓰지 마세요)' }
        $a = ([string](Read-Host '  선택 (엔터 = 끝)')).Trim()
        if (-not $a) { return }
        if ($a -match '^[Aaㅁ]$' -and -not $all) { $all = $true; continue }
        if ($a -match '^[Nnㅜ]$') {
            $hint = if ($cur) { "엔터 = $cur" } else { '엔터 = 고객사 없이' }
            $co = ([string](Read-Host "  어느 고객사인가요? ($hint)")).Trim()
            if (-not $co) { $co = $cur }
            $tx = ([string](Read-Host '  할 일 (예: 다음 방문 때 검정 토너 가져가기, 엔터 = 취소)')).Trim()
            if (-not $tx) { Write-Host '  취소했습니다.'; continue }
            Add-Todo $co $tx
            if ($co) { Write-Host "  적었습니다. '$co'를 다시 방문해 6-1에 고객사를 넣으면 알려 드립니다." -ForegroundColor Green } else { Write-Host '  적었습니다.' -ForegroundColor Green }
            continue
        }
        [void](Complete-Todos $list $a)
    }
}

# ================================================================ 고객사별 이력
# 방문·설치 기록·할 일에 나오는 고객사 목록 (최근 것 먼저)
function Get-CompanyIndex {
    $h = @{}
    $src = @(Get-CustomerVisits | ForEach-Object { New-Obj @{ CKey = $_.CKey; Name = $_.Company; Last = (Format-Day $_.Day); Visit = 1 } }) +
           @(Get-InstallRecords | Where-Object { $_.Company } | ForEach-Object { New-Obj @{ CKey = (Get-CompanyKey $_.Company); Name = $_.Company; Last = ([string]$_.Date).Split(' ')[0]; Visit = 0 } }) +
           @(Get-Todos | Where-Object { $_.Company } | ForEach-Object { New-Obj @{ CKey = $_.CKey; Name = $_.Company; Last = $_.Date; Visit = 0 } })
    foreach ($x in $src) {
        if (-not $x) { continue }
        if (-not $h.ContainsKey($x.CKey)) { $h[$x.CKey] = New-Obj @{ CKey = $x.CKey; Name = $x.Name; Last = $x.Last; Visits = 0 } }
        $o = $h[$x.CKey]; $o.Visits += $x.Visit
        if ([string]::CompareOrdinal($x.Last, $o.Last) -gt 0) { $o.Last = $x.Last; $o.Name = $x.Name }
    }
    return @($h.Values | Sort-Object @{ Expression = { $_.Last }; Descending = $true }, @{ Expression = { $_.Name }; Descending = $false })
}

# 다른 방문의 점검 결과 읽기 (방문 이름표를 잠깐 바꿨다가 반드시 되돌림)
function Get-VisitFindings([string]$key) {
    $keep = Get-VisitKey
    try { $script:VisitKey = $key; $r = Get-CheckFindings } finally { $script:VisitKey = $keep }
    return $r
}

# 설치 기록을 프린터마다 하나로 (마지막 기록 + 기록 횟수)
function Get-CompanyPrinters([string]$ckey) {
    $h = @{}; $order = New-Object System.Collections.ArrayList
    foreach ($r in @(Get-InstallRecords | Where-Object { (Get-CompanyKey $_.Company) -eq $ckey })) {
        $id = if ($r.Serial -or $r.Mac -or $r.Ip) { Get-RecordKey (New-Obj @{ Serial = $r.Serial; Mac = $r.Mac; Ip = $r.Ip; Company = $ckey }) } else { "N:$($r.Pc)|$($r.Name)" }   # USB 프린터
        if ($h.ContainsKey($id)) { $h[$id].Last = $r; $h[$id].Count++ } else { $h[$id] = New-Obj @{ Last = $r; Count = 1 }; [void]$order.Add($id) }
    }
    return @($order | ForEach-Object { $l = $h[$_].Last
        New-Obj @{ Name = $(if ($l.Model) { $l.Model } else { $l.Name }); Place = $l.Place; Ip = $l.Ip; Serial = $l.Serial; Pc = $l.Pc; Date = $l.Date
            Pages = $(if ($l.Pages -match '^\d+$') { '{0:N0}' -f [long]$l.Pages } else { '' }); Count = "$($h[$_].Count)번"; File = $l.File } } | Sort-Object Date -Descending)
}

function Select-Company {
    $cur = Get-CurrentCompany
    $mine = Test-MyPc
    $hint = if ($cur) { "엔터 = $cur" } elseif ($mine) { '엔터 = 최근 20곳' } else { '엔터 = 취소' }
    $kw = ([string](Read-Host "  찾을 상호 일부 ($hint)")).Trim()
    if (-not $kw -and $cur) { return (New-Obj @{ CKey = (Get-CompanyKey $cur); Name = $cur }) }
    if (-not $kw -and -not $mine) { Write-Host '  취소했습니다.'; return $null }
    $k = Get-CompanyKey $kw
    $hits = @(Get-CompanyIndex | Where-Object { -not $kw -or $_.CKey.Contains($k) } | Select-Object -First 20)
    if (-not $hits.Count) {
        if ($kw) { Write-Host "  '$kw'(으)로 찾은 고객사가 없습니다. 6-1에서 고객사를 넣고 작업한 방문만 나옵니다." -ForegroundColor Yellow }
        else { Write-Host '  고객사가 적힌 기록이 아직 없습니다.' -ForegroundColor Yellow }
        return $null
    }
    if ($hits.Count -eq 1) { return $hits[0] }
    for ($i = 0; $i -lt $hits.Count; $i++) { Write-Host ('  {0,2}. {1}  (방문 {2}번, 마지막 {3})' -f ($i + 1), $hits[$i].Name, $hits[$i].Visits, $hits[$i].Last) }
    $a = ([string](Read-Host '  번호 (엔터 = 취소)')).Trim()
    if ($a -match '^\d{1,3}$' -and [int]$a -ge 1 -and [int]$a -le $hits.Count) { return $hits[[int]$a - 1] }
    Write-Host '  취소했습니다.'
    return $null
}

function Get-VisitTimeText($v) {
    if (-not $v.Start) { return '' }
    $t = "$($v.Start) ~ $($v.End)"
    if ($null -ne $v.Minutes) { $t += " ($(Format-Duration ([TimeSpan]::FromMinutes($v.Minutes))))" }
    return $t
}

function Get-DocLinks($names) {
    return '<ul>' + ((@($names | ForEach-Object { "<li><a href='$([Uri]::EscapeDataString($_))'>$(Enc $_)</a></li>" })) -join '') + '</ul>'
}

function Show-CompanyHistory([string]$company = '') {
    Write-Host ''
    Write-Host ' ===== 고객사별 이력 =====' -ForegroundColor White
    $co = if ($company) { New-Obj @{ CKey = (Get-CompanyKey $company); Name = $company } } else { Select-Company }
    if (-not $co) { return }
    Write-Host '  기록을 모으는 중...' -ForegroundColor DarkGray
    $visits = @(Get-CustomerVisits | Where-Object { $_.CKey -eq $co.CKey } | ForEach-Object { Get-VisitRecord $_.Key })
    $printers = @(Get-CompanyPrinters $co.CKey)
    $todos = @(Get-Todos | Where-Object { $_.CKey -eq $co.CKey })
    $open = @($todos | Where-Object { -not $_.Done })
    if (-not $visits.Count -and -not $printers.Count -and -not $todos.Count) { Write-Host "  '$($co.Name)'의 기록이 아직 없습니다." -ForegroundColor Yellow; return }

    # 가장 최근에 점검한 방문의 결과
    $check = $null; $checkDay = ''
    foreach ($v in $visits) { $check = Get-VisitFindings $v.Key; if ($check) { $checkDay = Format-Day $v.Day; break } }
    $issues = @(if ($check) { $check.Findings | Where-Object { $_.Level -eq 'bad' -or $_.Level -eq 'warn' } | Sort-Object Level })

    # 화면
    $lastText = if ($visits.Count) { ", 마지막 $(Format-Day $visits[0].Day)" } else { '' }
    Write-Host ''
    Write-Host "  ▶ $($co.Name)  방문 $($visits.Count)번$lastText" -ForegroundColor Cyan
    if ($visits.Count -and ($visits[0].Person -or $visits[0].Place)) { Write-Host "    담당자 $($visits[0].Person)  장소 $($visits[0].Place)" }
    if ($open.Count) { Write-Host "    남은 할 일 $($open.Count)건" -ForegroundColor Yellow; foreach ($t in $open) { Write-Host "     - $($t.Text)  ($($t.Date))" -ForegroundColor Yellow } }
    if ($printers.Count) { Write-Host '    프린터' -ForegroundColor White; foreach ($p in ($printers | Select-Object -First 8)) { Write-Host "     - $($p.Name)  $($p.Place)  IP $($p.Ip)  시리얼 $($p.Serial)  (마지막 기록 $($p.Date))" } }
    if ($check) {
        Write-Host "    마지막 점검 결과 ($checkDay)" -ForegroundColor White
        if (-not $issues.Count) { Write-Host '     - 특별한 문제 없음' }
        foreach ($i in ($issues | Select-Object -First 6)) { $col = if ($i.Level -eq 'bad') { 'Red' } else { 'Yellow' }; Write-Host "     - $($i.Text)" -ForegroundColor $col }
        if ($issues.Count -gt 6) { Write-Host "     ... 외 $($issues.Count - 6)건" -ForegroundColor DarkGray }
    }
    foreach ($v in ($visits | Select-Object -First 3)) {
        Write-Host "    $(Format-Day $v.Day)  $($v.Purpose)" -ForegroundColor White
        foreach ($it in ($v.Items | Select-Object -First 5)) { Write-Host "     - $it" }
        if ($v.Items.Count -gt 5) { Write-Host "     ... 외 $($v.Items.Count - 5)건" -ForegroundColor DarkGray }
    }

    # HTML (고객사마다 파일 하나, 다시 만들면 새 내용으로 바뀜)
    $sb = New-Object System.Text.StringBuilder
    if ($open.Count) { [void]$sb.Append("<h2>남은 할 일</h2><ul class='sum'>" + ((@($open | ForEach-Object { "<li class='warn'>$(Enc $_.Text) <span class='muted'>$(Enc $_.Date)</span></li>" })) -join '') + '</ul>') }
    [void]$sb.Append('<h2>프린터</h2>' + (ConvertTo-HtmlTable $printers @('모델', '장소', 'IP', '시리얼', '연결한 PC', '마지막 기록', '총 인쇄 매수', '기록') @('Name', 'Place', 'Ip', 'Serial', 'Pc', 'Date', 'Pages', 'Count') '설치 기록 카드가 없습니다. 4-4로 설치하거나 4-8에서 기록 카드를 만들면 나옵니다.'))
    if ($check) {
        [void]$sb.Append("<h2>마지막 점검 결과 ($checkDay)</h2><ul class='sum'>")
        if ($issues.Count) { foreach ($i in $issues) { [void]$sb.Append("<li class='$($i.Level)'>$(Enc $i.Text)</li>") } } else { [void]$sb.Append("<li class='ok'>특별한 문제가 없었습니다.</li>") }
        [void]$sb.Append("</ul><p class='note'>점검한 때의 내용입니다. 그 뒤에 고친 것은 방문 기록의 작업 내용에 있습니다.</p>")
    }
    [void]$sb.Append('<h2>방문 기록</h2>')
    if (-not $visits.Count) { [void]$sb.Append("<p class='muted'>방문 기록이 없습니다.</p>") }
    foreach ($v in $visits) {
        [void]$sb.Append("<h3>$(Enc "$(Format-Day $v.Day)  $($v.Purpose)")</h3>")
        [void]$sb.Append((ConvertTo-KvTable @((KV '담당자' $v.Person), (KV '장소' $v.Place), (KV 'PC' $v.Pc), (KV '작업 시간' (Get-VisitTimeText $v)), (KV '담당 기사' $v.Tech))))
        if ($v.Items.Count) { [void]$sb.Append('<ol>' + ((@($v.Items | ForEach-Object { "<li>$(Enc $_)</li>" })) -join '') + '</ol>') }
        if ($v.Docs.Count) { [void]$sb.Append((Get-DocLinks $v.Docs)) }
    }
    $done = @($todos | Where-Object { $_.Done } | Sort-Object Done -Descending)
    if ($done.Count) { [void]$sb.Append('<h2>끝낸 할 일</h2>' + (ConvertTo-HtmlTable $done @('할 일', '적은 날', '끝낸 날') @('Text', 'Date', 'Done'))) }
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>고객사 이력 - $(Enc $co.Name)</title><style>$(Get-ReportCss) body{max-width:900px}</style></head><body>" +
            "<h1>고객사 이력 - $(Enc $co.Name)</h1><div class='meta'>방문 $($visits.Count)번$lastText · $((Get-Date).ToString('yyyy-MM-dd HH:mm'))에 만듦 · 기사용</div>" + $sb.ToString() + '</body></html>'
    Initialize-Dir $ReportDir
    $path = Join-Path $ReportDir ('고객사이력_{0}.html' -f (ConvertTo-SafeFileName $co.Name))
    Write-Utf8File $path $html
    Write-Host ''
    Write-Host "  저장: $path" -ForegroundColor Green
    if (-not $NoOpen) { Start-Process $path }
}
