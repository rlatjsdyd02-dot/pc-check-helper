# 방문 전 준비물 목록(6-11)과 월간 정리(6-12). 기사용이며, 저장된 기록만 읽습니다.

# ================================================================ 준비물 목록
# 고객사 한 곳에 필요한 것. $shelf = 드라이버 폴더 내용 (여러 곳이면 한 번만 읽어서 넘김)
function Get-PrepInfo($co, $shelf) {
    $visits = @(Get-CustomerVisits | Where-Object { $_.CKey -eq $co.CKey })
    $last = if ($visits.Count) { $visits[0] } else { $null }
    $printers = @(Get-CompanyPrinters $co.CKey)
    $todos = @(Get-OpenTodos $co.Name)
    $plan = Get-SupplyPlan $co.CKey
    $supply = @($plan.Items | Where-Object { $_._Level -ne 'ok' })

    # 프린터마다 드라이버가 USB에 있는지
    foreach ($p in $printers) {
        $x64 = $false; $x86 = $false
        foreach ($s in @($shelf)) {
            if (@($s.X64.Keys | Where-Object { Test-ModelMatch $p.Name $_ }).Count) { $x64 = $true }
            if (@($s.X86.Keys | Where-Object { Test-ModelMatch $p.Name $_ }).Count) { $x86 = $true }
        }
        $t = if ($x64 -and $x86) { '있음 (64·32비트)' } elseif ($x64) { '있음 (64비트만)' } elseif ($x86) { '32비트만 있음' } else { '못 찾음' }
        $p | Add-Member NoteProperty DriverText $t -Force
        $p | Add-Member NoteProperty _Level $(if ($x64) { '' } else { 'warn' }) -Force
    }
    # 지난번 점검에서 문제였던 것
    $issues = @(); $day = ''
    foreach ($v in $visits) {
        $c = Get-VisitFindings $v.Key
        if ($c) { $day = Format-Day $v.Day; $issues = @($c.Findings | Where-Object { $_.Level -eq 'bad' }); break }
    }
    # 같은 기종의 내 오류 메모
    $memos = @(Get-MyErrors | Where-Object { $e = $_; @($printers | Where-Object { $e.Model -and (Test-ModelMatch $_.Name $e.Model) }).Count })

    $bring = New-Object System.Collections.ArrayList
    foreach ($t in $todos) { [void]$bring.Add($t.Text) }
    foreach ($s in $supply) { $x = "$($s.Printer) - $($s.Supply) (마지막 $($s.Now)$(if ($s.LeftText -ne '알 수 없음') { ", $($s.LeftText)" }))"; if (-not @($todos | Where-Object { $_.Text.StartsWith((Get-SupplyTodoText $s)) }).Count) { [void]$bring.Add($x) } }
    foreach ($p in $printers) { if ($p.DriverText -eq '못 찾음') { [void]$bring.Add("$($p.Name) 드라이버를 USB에 받아 두기") } }
    New-Obj @{ Name = $co.Name; Last = $last; Visits = $visits.Count; Printers = $printers; Bring = @($bring); Unknown = @($plan.Unknown); Issues = $issues; IssueDay = $day; Memos = $memos }
}

$PrepBasics = @('이 USB (9-6 자가 점검을 했는지)', '노트북과 충전기', '랜선 (긴 것 1개)', 'USB 프린터 케이블', '드라이버(십자·일자)와 멀티탭', '시험 인쇄할 A4 용지', '장갑과 물티슈 (토너·잉크)', '작업 확인서에 서명받을 펜')

function Invoke-PrepList {
    Write-Host ''
    Write-Host ' ===== 방문 전 준비물 목록 =====' -ForegroundColor White
    Write-Host '  오늘 갈 고객사를 차례로 고르면 챙길 것을 한 장으로 만듭니다.' -ForegroundColor DarkGray
    $list = New-Object System.Collections.ArrayList
    while ($true) {
        $c = @(Select-Company)[-1]
        if ($c) {
            if (@($list | Where-Object { $_.CKey -eq $c.CKey }).Count) { Write-Host "  '$($c.Name)'은(는) 이미 넣었습니다." -ForegroundColor Yellow } else { [void]$list.Add($c); Write-Host "  넣었습니다: $($c.Name)" -ForegroundColor Green }
        }
        if (-not (Test-Yes (Read-Host "  다른 고객사도 넣을까요? 지금 $($list.Count)곳 (Y/N)"))) { break }
    }
    if (-not $list.Count) { Write-Host '  고른 고객사가 없습니다.'; return }
    Write-Host '  기록과 드라이버 폴더를 살펴보는 중...' -ForegroundColor Cyan
    $shelf = @(Get-DriverShelf)
    $sb = New-Object System.Text.StringBuilder
    foreach ($co in $list) {
        $x = Get-PrepInfo $co $shelf
        $who = if ($x.Last) { "담당자 $($x.Last.Person)   장소 $($x.Last.Place)   방문 $($x.Visits)번 (마지막 $(Format-Day $x.Last.Day))" } else { '방문 기록 없음' }
        Write-Host ''
        Write-Host "  ▶ $($x.Name)" -ForegroundColor Cyan
        Write-Host "    $who" -ForegroundColor DarkGray
        if ($x.Bring.Count) { foreach ($b in $x.Bring) { Write-Host "    [ ] $b" -ForegroundColor Yellow } } else { Write-Host '    따로 챙길 것이 기록에 없습니다.' }
        foreach ($u in $x.Unknown) { Write-Host "    [ ] 잔량을 모르는 프린터: $u - 전화로 물어보기" }
        foreach ($m in $x.Memos) { Write-Host "    메모: $(Format-ErrorTitle $m) → $($m.Fix)" -ForegroundColor DarkGray }

        [void]$sb.Append("<div class='co'><h2>$(Enc $x.Name)</h2><p class='muted'>$(Enc $who)</p><h3>챙길 것</h3>")
        $li = @(@($x.Bring) + @($x.Unknown | ForEach-Object { "잔량을 모르는 프린터: $_ - 전화로 물어보기" }) | Where-Object { $_ } | ForEach-Object { "<li>$(Enc $_)</li>" })
        if ($li.Count) { [void]$sb.Append("<ul class='chk'>$($li -join '')</ul>") } else { [void]$sb.Append("<p>따로 챙길 것이 기록에 없습니다.</p>") }
        [void]$sb.Append('<h3>설치된 프린터</h3>' + (ConvertTo-HtmlTable $x.Printers @('모델', '장소', 'IP', '시리얼', '마지막 기록', 'USB 드라이버') @('Name', 'Place', 'Ip', 'Serial', 'Date', 'DriverText') '설치 기록 카드가 없습니다.'))
        if ($x.Issues.Count) { [void]$sb.Append("<h3>지난 점검에서 문제였던 것 ($($x.IssueDay))</h3><ul>" + ((@($x.Issues | ForEach-Object { "<li>$(Enc $_.Text)</li>" })) -join '') + '</ul>') }
        if ($x.Memos.Count) { [void]$sb.Append('<h3>같은 기종의 내 오류 메모</h3><ul>' + ((@($x.Memos | ForEach-Object { "<li><b>$(Enc (Format-ErrorTitle $_))</b> $(Enc $_.Symptom) → $(Enc $_.Fix)</li>" })) -join '') + '</ul>') }
        [void]$sb.Append('</div>')
    }
    $day = Get-DayStamp
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>준비물 목록 $day</title><style>$(Get-ReportCss) body{max-width:900px} .btn{padding:8px 16px;font-size:14px;margin:8px 0} ul.chk{list-style:none;padding-left:0} ul.chk li{padding:4px 0} ul.chk li:before{content:'';display:inline-block;width:13px;height:13px;border:1px solid #333;margin-right:8px;vertical-align:-2px} .co{page-break-inside:avoid}</style></head><body>" +
        "<div class='noprint'><button class='btn' onclick='window.print()'>인쇄 / PDF로 저장</button></div><h1>방문 전 준비물 목록</h1><div class='meta'>$((Get-Date).ToString('yyyy-MM-dd HH:mm')) · 고객사 $($list.Count)곳 · 기사용 (고객에게 주지 마세요)</div>" +
        "<h2>늘 챙기는 것</h2><ul class='chk'>" + ((@($PrepBasics | ForEach-Object { "<li>$(Enc $_)</li>" })) -join '') + '</ul>' + $sb.ToString() +
        '<p class="note">지난 기록으로 만든 목록입니다. 가기 전에 고객에게 한 번 더 확인하세요. 드라이버는 모델 이름으로 찾은 것이라 "못 찾음"이어도 다른 이름으로 들어 있을 수 있습니다.</p></body></html>'
    Initialize-Dir $ReportDir
    $path = Join-Path $ReportDir "준비물_$day.html"
    Write-Utf8File $path $html
    Write-Host ''
    Write-Host "  저장: $path" -ForegroundColor Green
    if (-not $NoOpen) { Start-Process $path }
}

# ================================================================ 월간 정리
function Get-MonthlyData([string]$month) {
    $set = Read-KeyValueFile (Get-SettingsPath); $myId = if ($set) { [string]$set.MyPcId } else { '' }
    $keys = @{}
    foreach ($f in (Get-FileItems $LogDir)) { if ($f.Name -match "^(작업기록|고객정보)_(${month}\d\d_.+)\.txt$") { $keys[$Matches[2]] = $true } }
    $visits = @(foreach ($k in @($keys.Keys | Sort-Object)) {
        $v = Get-VisitRecord $k
        if (-not $v -or ($myId -and $v.Id -eq $myId -and -not $v.Company)) { continue }      # 내 PC에서 켠 것은 방문이 아님
        $v
    })
    $byCo = @{}; $prob = @{}; $install = 0; $mins = 0; $days = @{}; $pcs = @{}
    foreach ($v in $visits) {
        $n = @($v.Items | Where-Object { $_ -match "^(USB )?프린터 설치(\(저장된 설정|:)" }).Count
        $install += $n; $days[$v.Day] = $true; $pcs[$v.PcKey] = $true
        $m = if ($null -ne $v.Minutes) { $v.Minutes } else { 0 }; $mins += $m
        $ck = if ($v.Company) { Get-CompanyKey $v.Company } else { '' }
        if (-not $byCo.ContainsKey($ck)) { $byCo[$ck] = New-Obj @{ Name = $(if ($v.Company) { $v.Company } else { '(고객 정보 없음)' }); Visits = 0; Minutes = 0; Install = 0; Last = ''; Purposes = @{} } }
        $o = $byCo[$ck]; $o.Visits++; $o.Minutes += $m; $o.Install += $n
        if ([string]::CompareOrdinal($v.Day, $o.Last) -gt 0) { $o.Last = $v.Day }
        if ($v.Purpose) { $o.Purposes[$v.Purpose] = $true }
        # 같은 방문에서 같은 문제는 한 번만 셈
        $c = Get-VisitFindings $v.Key
        if ($c) { foreach ($e in @(Get-EasyItems $c.Findings)) { $k = "$($e.Area)|$($e.Title)"; $prob[$k] = 1 + [int]$prob[$k] } }
    }
    $mt = "$($month.Substring(0, 4))-$($month.Substring(4, 2))"
    $cards = @(Get-InstallRecords | Where-Object { ([string]$_.Date).StartsWith($mt) }).Count
    $todoDone = @(Get-Todos | Where-Object { ([string]$_.Done).StartsWith($mt) }).Count
    New-Obj @{ Visits = $visits.Count; Minutes = $mins; Days = $days.Count; Pcs = $pcs.Count; Install = $install; Cards = $cards; TodoDone = $todoDone
        Companies = @($byCo.Values | Sort-Object @{ Expression = { $_.Visits }; Descending = $true }, @{ Expression = { $_.Name }; Descending = $false } | ForEach-Object {
            New-Obj @{ Name = $_.Name; Visits = "$($_.Visits)번"; Time = (Format-Duration ([TimeSpan]::FromMinutes($_.Minutes))); Install = $(if ($_.Install) { "$($_.Install)대" } else { '' }); Last = (Format-Day $_.Last); Purposes = (Limit-Text (@($_.Purposes.Keys | Sort-Object) -join ', ') 120) } })
        Problems = @($prob.Keys | ForEach-Object { $p = $_.Split('|'); New-Obj @{ Area = $p[0]; Title = $p[1]; Count = $prob[$_] } } | Sort-Object @{ Expression = { $_.Count }; Descending = $true }, @{ Expression = { $_.Title }; Descending = $false }) }
}

function Invoke-MonthlyReport {
    Write-Host ''
    Write-Host ' ===== 월간 정리 =====' -ForegroundColor White
    if (-not (Test-MyPc)) {
        Write-Host '  모든 고객사 이름이 화면에 나옵니다. 고객이 화면을 볼 때는 쓰지 마세요.' -ForegroundColor Yellow
        if (-not (Test-Yes (Read-Host '  계속할까요? (Y/N)'))) { Write-Host '  취소했습니다.'; return }
    }
    $a = ([string](Read-Host '  달 (엔터 = 이번 달, P = 지난달, 예: 202612)')).Trim() -replace '[-.\s]', ''
    $first = (Get-Date).Date.AddDays(1 - (Get-Date).Day)
    $month = if (-not $a) { $first.ToString('yyyyMM') } elseif ($a -match '^[Ppㅔ]$') { $first.AddMonths(-1).ToString('yyyyMM') } elseif ($a -match '^20\d\d(0[1-9]|1[0-2])$') { $a } else { '' }
    if (-not $month) { Write-Host '  202612 처럼 6자리로 넣어 주세요.' -ForegroundColor Red; return }
    $title = "$($month.Substring(0, 4))년 $([int]$month.Substring(4, 2))월"
    Write-Host '  기록을 모으는 중...' -ForegroundColor DarkGray
    $d = Get-MonthlyData $month
    if (-not $d.Visits) { Write-Host "  $title 방문 기록이 없습니다." -ForegroundColor Yellow; return }
    $time = Format-Duration ([TimeSpan]::FromMinutes($d.Minutes))
    Write-Host ''
    Write-Host "  $title  방문 $($d.Visits)번 (일한 날 $($d.Days)일, PC $($d.Pcs)대), 작업 시간 $time" -ForegroundColor Cyan
    Write-Host "  프린터 설치 $($d.Install)대, 설치 기록 카드 $($d.Cards)장, 끝낸 할 일 $($d.TodoDone)건"
    Write-Host '  고객사' -ForegroundColor White
    foreach ($c in ($d.Companies | Select-Object -First 10)) { Write-Host "   - $($c.Name)  $($c.Visits), $($c.Time)" }
    if ($d.Companies.Count -gt 10) { Write-Host "   ... 외 $($d.Companies.Count - 10)곳" -ForegroundColor DarkGray }
    if ($d.Problems.Count) { Write-Host '  자주 나온 문제' -ForegroundColor White; foreach ($p in ($d.Problems | Select-Object -First 5)) { Write-Host "   - $($p.Title)  $($p.Count)번" } }
    $sum = @((KV '방문' "$($d.Visits)번 (일한 날 $($d.Days)일, PC $($d.Pcs)대)"), (KV '작업 시간 합계' $time), (KV '프린터 설치' "$($d.Install)대"), (KV '설치 기록 카드' "$($d.Cards)장"), (KV '끝낸 할 일' "$($d.TodoDone)건"))
    $prob = @($d.Problems | Select-Object -First 15 | ForEach-Object { New-Obj @{ Area = $_.Area; Title = $_.Title; Count = "$($_.Count)번" } })
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>월간 정리 $title</title><style>$(Get-ReportCss) body{max-width:900px} .btn{padding:8px 16px;font-size:14px;margin:8px 0}</style></head><body>" +
        "<div class='noprint'><button class='btn' onclick='window.print()'>인쇄 / PDF로 저장</button></div><h1>월간 정리 - $title</h1><div class='meta'>$((Get-Date).ToString('yyyy-MM-dd HH:mm'))에 만듦 · 기사용</div>" + (ConvertTo-KvTable $sum) +
        '<h2>고객사별</h2>' + (ConvertTo-HtmlTable $d.Companies @('고객사', '방문', '작업 시간', '프린터 설치', '마지막 방문', '방문 목적') @('Name', 'Visits', 'Time', 'Install', 'Last', 'Purposes')) +
        '<h2>자주 나온 문제</h2>' + (ConvertTo-HtmlTable $prob @('영역', '문제', '나온 방문') @('Area', 'Title', 'Count') '점검한 방문이 없습니다.') +
        '<p class="note">작업 시간은 프로그램을 처음 켠 때부터 마지막 작업을 기록한 때까지입니다. 이동 시간은 들어가지 않습니다. 설치 대수는 이 프로그램으로 설치한 것만 셉니다.</p></body></html>'
    Initialize-Dir $ReportDir
    $path = Join-Path $ReportDir "월간정리_$month.html"
    Write-Utf8File $path $html
    Write-Host "  저장: $path" -ForegroundColor Green
    if (-not $NoOpen) { Start-Process $path }
}
