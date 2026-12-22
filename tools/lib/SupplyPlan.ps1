# 소모품 교체 예정 목록 (6-10): 설치 기록 카드에 남은 잔량으로 곧 떨어질 곳을 모아 봅니다. 기사용입니다.
# 프린터에 다시 물어보지 않고 기록만으로 계산하므로, 고객사에 가지 않고 내 PC에서 볼 수 있습니다.

# 소모품 한 줄씩. $ckey를 넣으면 그 고객사 것만
function Get-SupplyPlan([string]$ckey = '', $today = $null) {
    if (-not $today) { $today = Get-Date }
    $map = @{}
    foreach ($r in @(Get-InstallRecords)) {
        $ck = Get-CompanyKey $r.Company
        if (-not ($r.Serial -or $r.Mac -or $r.Ip)) { continue }      # USB 프린터는 잔량을 알 수 없음
        $k = Get-RecordKey (New-Obj @{ Serial = $r.Serial; Mac = $r.Mac; Ip = $r.Ip; Company = $ck })
        if (-not $map.ContainsKey($k)) { $map[$k] = New-Object System.Collections.ArrayList }
        [void]$map[$k].Add($r)
    }
    $items = New-Object System.Collections.ArrayList; $printers = 0; $unknown = New-Object System.Collections.ArrayList
    foreach ($k in $map.Keys) {
        $rs = @($map[$k]); $l = $rs[$rs.Count - 1]                   # 옮긴 프린터는 마지막 고객사로
        if ($ckey -and (Get-CompanyKey $l.Company) -ne $ckey) { continue }
        $printers++
        $pts = @($rs | Where-Object { $_.Supplies } | ForEach-Object { ConvertTo-UsagePoint $_ } | Where-Object { $_.Date })
        if (-not $pts.Count) { [void]$unknown.Add(("$($l.Company) $(if ($l.Model) { $l.Model } else { $l.Name })").Trim()); continue }
        $st = Get-UsageStats $pts
        $last = @($pts | Sort-Object Date)[-1].Date
        $name = if ($l.Model) { $l.Model } else { $l.Name }
        $tank = ((Get-PrinterKind "$($l.Model) $($l.Name)") -eq 'tank')
        foreach ($s in $st.Supplies) {
            if ($s.Pct -lt 0 -or $s.Pct -gt 100) { continue }
            $left = $null
            if ($s.When) { $left = [int][math]::Floor(($s.When.Date - $today.Date).TotalDays) }
            $low = if ($s.Waste) { 100 - $s.Pct } else { $s.Pct }    # 남은 여유 %
            $lv = 'ok'
            if (($null -ne $left -and $left -le 14) -or $low -le 10) { $lv = 'bad' } elseif (($null -ne $left -and $left -le 45) -or $low -le 20) { $lv = 'warn' }
            $note = @()
            if ($tank) { $note += '잉크탱크라 잔량이 부정확할 수 있음' }
            if ($null -eq $left) { $note += '사용 속도를 몰라 잔량만 봄' } elseif ($s.Days -lt 7) { $note += '비교한 기간이 짧아 부정확' }
            $age = [int][math]::Floor(($today.Date - $last.Date).TotalDays)
            if ($age -ge 180) { $note += "${age}일 전 기록이라 이미 바꿨을 수 있음" }
            [void]$items.Add((New-Obj @{
                _Level = $lv; Company = $(if ($l.Company) { $l.Company } else { '(고객사 없음)' }); CKey = (Get-CompanyKey $l.Company); Place = $l.Place; Printer = $name; Supply = $s.Name
                Now = $(if ($s.Waste) { "$($s.Pct)% 찼음" } else { "$($s.Pct)%" }); Low = $low; Left = $left; Sort = $(if ($null -eq $left) { 9999 } else { $left })
                When = $(if ($s.When) { $s.When.ToString('yyyy-MM-dd') } else { '' })
                LeftText = $(if ($null -eq $left) { '알 수 없음' } elseif ($left -lt 0) { '예상일 지남' } elseif ($left -eq 0) { '오늘쯤' } else { "약 ${left}일 뒤" })
                Last = $last.ToString('yyyy-MM-dd'); Note = ($note -join ', ')
            }))
        }
    }
    $rank = @{ bad = 0; warn = 1; ok = 2 }
    $sorted = @($items | Sort-Object @{ Expression = { $rank[$_._Level] } }, Sort, Low, Company, Printer, Supply)
    New-Obj @{ Items = $sorted; Printers = $printers; Unknown = @($unknown | Sort-Object) }
}

# 처음 화면에 한 줄 (내 PC에서만. 실행하는 동안 한 번만 계산)
function Get-SupplyNotice {
    if (-not (Test-MyPc)) { return '' }
    if ($null -eq $script:SupplyNotice) {
        $script:SupplyNotice = ''
        try {
            $n = @((Get-SupplyPlan).Items | Where-Object { $_._Level -eq 'bad' } | ForEach-Object { "$($_.CKey)" } | Select-Object -Unique).Count
            if ($n) { $script:SupplyNotice = "소모품이 곧 떨어질 고객사 ${n}곳 → 6-10" }
        } catch { }
    }
    return $script:SupplyNotice
}

function Get-SupplyTodoText($x) { return "소모품 확인: $($x.Printer) - $($x.Supply)" }

function Save-SupplyPlanHtml($plan, $show) {
    # 고객사별 담당자 (마지막 방문)
    $person = @{}
    foreach ($v in @(Get-CustomerVisits)) { if ($v.Person -and -not $person.ContainsKey($v.CKey)) { $person[$v.CKey] = $v.Person } }
    foreach ($x in $show) { $x | Add-Member -MemberType NoteProperty -Name Person -Value ([string]$person[$x.CKey]) -Force }
    $day = Get-DayStamp
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>소모품 교체 예정 $day</title><style>$(Get-ReportCss) .btn{padding:8px 16px;font-size:14px;margin:8px 0}</style></head><body>" +
        "<div class='noprint'><button class='btn' onclick='window.print()'>인쇄 / PDF로 저장</button></div><h1>소모품 교체 예정 목록</h1><div class='meta'>$((Get-Date).ToString('yyyy-MM-dd HH:mm')) · 프린터 $($plan.Printers)대 기록 기준 · 기사용 (고객에게 주지 마세요)</div>" +
        '<p><span class="badge b-bad">14일 안 / 여유 10% 이하</span><span class="badge b-warn">45일 안 / 여유 20% 이하</span></p>' +
        (ConvertTo-HtmlTable $show @('고객사', '담당자', '장소', '프린터', '소모품', '마지막 잔량', '남은 기간', '예상일', '기록한 날', '참고') @('Company', 'Person', 'Place', 'Printer', 'Supply', 'Now', 'LeftText', 'When', 'Last', 'Note')) +
        $(if ($plan.Unknown.Count) { "<h2>잔량을 알려 주지 않는 프린터 (직접 확인)</h2><ul>" + ((@($plan.Unknown | ForEach-Object { "<li>$(Enc $_)</li>" })) -join '') + '</ul>' } else { '' }) +
        '<p class="note">지난 방문 때의 잔량과 사용 속도로 계산한 예상입니다. 그 뒤에 교체했거나 사용량이 달라졌으면 맞지 않으니, 가기 전에 고객에게 확인하세요.</p></body></html>'
    Initialize-Dir $ReportDir
    $path = Join-Path $ReportDir "소모품예정_$day.html"
    Write-Utf8File $path $html
    return $path
}

function Invoke-SupplyPlan {
    Write-Host ''
    Write-Host ' ===== 소모품 교체 예정 목록 =====' -ForegroundColor White
    $all = Test-MyPc
    $cur = ''
    if (-not $all) {
        # 고객 PC에서는 그 고객사 것만 (다른 고객사 이름이 보이지 않게)
        $cur = Get-CurrentCompany
        $hint = if ($cur) { "엔터 = $cur 것만" } else { '엔터 = 취소' }
        Write-Host '  모든 고객사 목록은 고객이 화면을 보지 않을 때만 여세요.' -ForegroundColor DarkGray
        $a = ([string](Read-Host "  A = 모든 고객사, $hint")).Trim()
        if ($a -match '^[Aaㅁ]$') { $all = $true } elseif ($a -or -not $cur) { Write-Host '  취소했습니다.'; return }
    }
    $plan = Get-SupplyPlan $(if ($all) { '' } else { Get-CompanyKey $cur })
    if (-not $plan.Printers) {
        Write-Host '  네트워크 프린터의 설치 기록 카드가 없습니다. 방문할 때마다 4-8이나 방문 마무리(F)에서 카드를 남기면 쌓입니다.' -ForegroundColor Yellow
        return
    }
    $show = @($plan.Items | Where-Object { $_._Level -ne 'ok' })
    $rest = @($plan.Items).Count - $show.Count
    Write-Host "  프린터 $($plan.Printers)대: 곧 바꿀 소모품 $($show.Count)개, 여유 있는 소모품 ${rest}개" -ForegroundColor DarkGray
    if ($plan.Unknown.Count) {
        Write-Host "  잔량을 알려 주지 않는 프린터 $($plan.Unknown.Count)대 (이 목록으로 알 수 없으니 직접 확인):" -ForegroundColor Yellow
        foreach ($u in ($plan.Unknown | Select-Object -First 10)) { Write-Host "   - $u" }
        if ($plan.Unknown.Count -gt 10) { Write-Host "   ... 외 $($plan.Unknown.Count - 10)대" -ForegroundColor DarkGray }
    }
    if (-not @($plan.Items).Count) { Write-Host '  잔량을 아는 프린터가 없어 예상할 수 없습니다.' -ForegroundColor Yellow; return }
    if (-not $show.Count) { Write-Host '  잔량을 아는 프린터 가운데 45일 안에 떨어질 것으로 보이는 소모품은 없습니다.' -ForegroundColor Green; return }
    Write-Host ''
    $max = 30
    for ($i = 0; $i -lt $show.Count -and $i -lt $max; $i++) {
        $x = $show[$i]
        Write-Host ('  {0,2}. {1} {2}  {3}' -f ($i + 1), $x.Company, $x.Place, $x.Printer) -ForegroundColor $(if ($x._Level -eq 'bad') { 'Red' } else { 'Yellow' })
        Write-Host "      $($x.Supply): $($x.Now) ($($x.Last)) → $($x.LeftText)$(if ($x.When) { " ($($x.When)쯤)" })"
        if ($x.Note) { Write-Host "      ※ $($x.Note)" -ForegroundColor DarkGray }
    }
    if ($show.Count -gt $max) { Write-Host "  ... 외 $($show.Count - $max)개는 저장한 문서에 있습니다." -ForegroundColor DarkGray }
    if ($all) {
        $path = Save-SupplyPlanHtml $plan $show
        Write-Host ''
        Write-Host "  저장: $path" -ForegroundColor Green
        if (-not $NoOpen) { Start-Process $path }
    }
    Write-Host '  지난 기록으로 계산한 예상입니다. 가기 전에 고객에게 확인하세요.' -ForegroundColor DarkGray

    while ($true) {
        $a = ([string](Read-Host '  할 일 메모(6-9)에 넣을 번호 (예: 1,3 / 엔터 = 끝)')).Trim()
        if (-not $a) { return }
        $top = [math]::Min($show.Count, $max)
        $nums = @([regex]::Matches($a, '\d+') | ForEach-Object { $_.Value } | Select-Object -Unique)
        if ($a -notmatch '^\d+([\s,]+\d+)*$' -or @($nums | Where-Object { $_.Length -gt 4 -or [int]$_ -lt 1 -or [int]$_ -gt $top }).Count) { Write-Host "  1~$top 가운데 번호를 입력하세요." -ForegroundColor Red; continue }
        foreach ($n in $nums) {
            $x = $show[[int]$n - 1]; $t = Get-SupplyTodoText $x
            $co = if ($x.CKey) { $x.Company } else { '' }
            if (@(Get-Todos | Where-Object { -not $_.Done -and $_.CKey -eq $x.CKey -and $_.Text.StartsWith($t) }).Count) { Write-Host "  이미 적혀 있습니다: $($x.Company) $($x.Supply)" -ForegroundColor DarkGray; continue }
            Add-Todo $co ($t + $(if ($x.When) { " (예상 $($x.When))" } else { " ($($x.Last)에 $($x.Now))" }))
            Write-Host "  적었습니다: $($x.Company) $($x.Supply)" -ForegroundColor Green
        }
        return
    }
}
