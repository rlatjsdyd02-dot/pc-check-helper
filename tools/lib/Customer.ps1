# 고객 정보 입력과 고객용 1장 보고서

function Get-SettingsPath { Join-Path $DataRoot '설정.txt' }
function Get-CustomerPath { Join-Path $LogDir ('고객정보_{0}_{1}.txt' -f (Get-DayStamp), $env:COMPUTERNAME) }
function Get-IssuesPath   { Join-Path $LogDir ('점검요약_{0}_{1}.txt' -f (Get-DayStamp), $env:COMPUTERNAME) }

function Get-CustomerInfo { return (Read-KeyValueFile (Get-CustomerPath)) }

function Set-CustomerInfo {
    Initialize-Dir $LogDir
    $settings = Read-KeyValueFile (Get-SettingsPath)
    $old = Get-CustomerInfo
    function Ask($label, $current) {
        $hint = if ($current) { " (엔터 = $current)" } else { '' }
        $v = Read-Host "  $label$hint"
        if (Test-Blank $v) { return [string]$current }
        return $v.Trim()
    }
    Write-Host ''
    Write-Host ' 고객 정보 (보고서에 들어갑니다. 모르는 칸은 엔터로 넘기세요)' -ForegroundColor White
    $tech = Ask '담당 기사 이름' $(if ($settings) { $settings.Tech } else { '' })
    $company = Ask '고객사(상호)' $(if ($old) { $old.Company } else { '' })
    $person = Ask '고객 담당자' $(if ($old) { $old.Person } else { '' })
    $place = Ask '설치 장소 (예: 2층 사무실)' $(if ($old) { $old.Place } else { '' })
    $purpose = Ask '방문 목적 (예: 복합기 설치, 인쇄 안 됨)' $(if ($old) { $old.Purpose } else { '' })

    $info = New-Obj @{ Tech = $tech; Company = $company; Person = $person; Place = $place; Purpose = $purpose; Time = (Get-Date).ToString('yyyy-MM-dd HH:mm') }
    Save-KeyValueFile (Get-CustomerPath) $info
    if ($tech) { Initialize-Dir $DataRoot; Save-KeyValueFile (Get-SettingsPath) (New-Obj @{ Tech = $tech }) }
    Write-Host ' 저장했습니다.' -ForegroundColor Green
    Write-WorkLog "고객 정보 입력: $company"
}

function Save-IssueSummary($issues) {
    Initialize-Dir $LogDir
    $lines = @($issues | ForEach-Object { "$($_.Level)|$($_.Cat)|$($_.Text)" })
    Write-Utf8File (Get-IssuesPath) (($lines -join "`r`n") + "`r`n")
}

function Get-IssueSummary {
    $p = Get-IssuesPath
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    $rows = New-Object System.Collections.ArrayList
    foreach ($l in (Get-Content -LiteralPath $p -Encoding UTF8)) {
        $parts = $l.Split('|')
        if ($parts.Count -ge 3) { [void]$rows.Add((New-Obj @{ Level = $parts[0]; Cat = $parts[1]; Text = ($parts[2..($parts.Count - 1)] -join '|') })) }
    }
    return @($rows)
}

# 작업 기록을 고객이 읽기 쉬운 문장으로
function Get-CustomerWorkItems {
    $items = New-Object System.Collections.ArrayList
    foreach ($l in (Get-WorkLog)) {
        $t = $l -replace '^\[[0-9:]+\]\s*', ''
        if ($t -match '^(작업 전 상태 기록|점검 보고서 생성|고객 정보 입력|고객용 보고서)') { continue }
        [void]$items.Add($t)
    }
    return @($items)
}

function New-CustomerReport {
    $c = Get-CustomerInfo
    if (-not $c) {
        Write-Host ' 고객 정보가 없습니다. 먼저 입력합니다.' -ForegroundColor Yellow
        Set-CustomerInfo
        $c = Get-CustomerInfo
    }
    Write-Host ' 고객용 보고서를 만드는 중...' -ForegroundColor Cyan
    $pc = Get-PcInfo
    $before = Get-BeforeSnapshot
    $nowSnap = Get-StateSnapshot
    $compare = if ($before) { @(New-CompareRows $before $nowSnap | Where-Object { $_.Item -notmatch 'CPU|프로세스' }) } else { @() }
    $issues = Get-IssueSummary
    $work = Get-CustomerWorkItems

    $workHtml = if ($work.Count) { '<ol>' + ((@($work | ForEach-Object { "<li>$(Enc $_)</li>" })) -join '') + '</ol>' } else { "<p class='muted'>기록된 작업이 없습니다.</p>" }
    $cmpHtml = if ($compare.Count) { ConvertTo-HtmlTable $compare @('항목', '작업 전', '작업 후', '변화') @('Item', 'Before', 'Now', 'Change') } else { "<p class='muted'>작업 전 기록이 없습니다.</p>" }
    $recHtml = "<p class='muted'>전체 점검(메뉴 1)을 먼저 실행하면 권장 사항이 표시됩니다.</p>"
    if ($issues) {
        $rec = @($issues | Where-Object { $_.Level -eq 'bad' -or $_.Level -eq 'warn' })
        if ($rec.Count) {
            $menuPattern = '\s*→\s*메뉴.*$|\s*\(메뉴 [\d-]+번?\)'
            $li = @($rec | ForEach-Object {
                $txt = Enc ($_.Text -replace $menuPattern, '')
                "<li class='" + $_.Level + "'><b>[" + (Enc $_.Cat) + "]</b> " + $txt + '</li>'
            })
            $recHtml = "<ul class='sum'>" + ($li -join '') + '</ul>'
        } else { $recHtml = "<ul class='sum'><li class='ok'>점검 결과 특별한 문제가 없습니다.</li></ul>" }
    }

    $infoPairs = @(
        (KV '고객사' $c.Company), (KV '담당자' $c.Person), (KV '설치 장소' $c.Place), (KV '방문 목적' $c.Purpose),
        (KV '작업 일시' (Get-Date).ToString('yyyy-MM-dd HH:mm')), (KV '작업 시간' (Get-WorkTimeText)), (KV '담당 기사' $c.Tech),
        (KV 'PC' "$($pc.ComputerName) · $($pc.OS) ($($pc.Arch))")
    )
    $stamp = Get-Date
    $html = @"
<!DOCTYPE html>
<html lang="ko"><head><meta http-equiv="Content-Type" content="text/html; charset=utf-8">
<title>작업 확인서 - $(Enc $c.Company)</title>
<style>$(Get-ReportCss)
 body{max-width:820px} .sign{margin-top:40px;width:100%} .sign td{border:none;padding:20px 8px 4px;width:50%} .line{border-bottom:1px solid #333;height:28px}
 .btn{padding:8px 16px;font-size:14px;margin:8px 0}
</style></head><body>
<div class="noprint"><button class="btn" onclick="window.print()">인쇄 / PDF로 저장</button></div>
<h1>PC·프린터 작업 확인서</h1>
<div class="meta">$($stamp.ToString('yyyy년 M월 d일'))</div>
<h2>작업 정보</h2>
$(ConvertTo-KvTable $infoPairs)
<h2>작업 내용</h2>
$workHtml
<h2>작업 전후 비교</h2>
$cmpHtml
<h2>점검 결과 및 권장 사항</h2>
$recHtml
<table class="sign"><tr><td>고객 확인<div class="line"></div></td><td>담당 기사 $(Enc $c.Tech)<div class="line"></div></td></tr></table>
</body></html>
"@
    Initialize-Dir $ReportDir
    $safe = ([string]$c.Company) -replace '[\\/:*?"<>|]', '_'
    if (-not $safe) { $safe = $env:COMPUTERNAME }
    $path = Join-Path $ReportDir ('작업확인서_{0}_{1}.html' -f $stamp.ToString('yyyyMMdd_HHmm'), $safe)
    Write-Utf8File $path $html
    Write-Host " 저장: $path" -ForegroundColor Green
    Write-Host ' 브라우저에서 "인쇄 / PDF로 저장" 버튼을 누르면 인쇄하거나 PDF로 저장할 수 있습니다.' -ForegroundColor DarkGray
    Write-WorkLog '고객용 보고서(작업 확인서) 생성'
    if (-not $NoOpen) { Start-Process $path }
}

# ---------------------------------------------------------------- 작업 시간 (그날 이 PC에서 처음 실행한 시각 ~ 지금)
function Get-WorkStartPath([string]$day = '', [string]$pc = '') {
    if (-not $day) { $day = Get-DayStamp }
    if (-not $pc) { $pc = $env:COMPUTERNAME }
    Join-Path $LogDir ('작업시간_{0}_{1}.txt' -f $day, $pc)
}

function Save-WorkStart {
    $p = Get-WorkStartPath
    if (Test-Path -LiteralPath $p) { return }
    Initialize-Dir $LogDir
    Save-KeyValueFile $p (New-Obj @{ Start = (Get-Date).ToString('yyyy-MM-dd HH:mm') })
}

function Format-Duration([TimeSpan]$d) {
    $m = [int][math]::Floor($d.TotalMinutes)
    if ($m -lt 60) { return "${m}분" }
    return ('{0}시간 {1}분' -f [int][math]::Floor($m / 60), ($m % 60))
}

function Get-WorkTimeText {
    $s = Read-KeyValueFile (Get-WorkStartPath)
    if (-not $s -or -not $s.Start) { return '' }
    try { $start = [datetime]::ParseExact([string]$s.Start, 'yyyy-MM-dd HH:mm', $null) } catch { return '' }
    $now = Get-Date
    return ('{0} ~ {1} ({2})' -f $start.ToString('HH:mm'), $now.ToString('HH:mm'), (Format-Duration ($now - $start)))
}

# ---------------------------------------------------------------- 하루 작업 모아 보기 (업무 일지)
function Invoke-DailySummary {
    $ans = ([string](Read-Host '  날짜 (엔터 = 오늘, 예: 20261222, Y = 어제)')).Trim()
    $day = if (-not $ans) { Get-DayStamp } elseif ($ans -match '^[Yyㅛ]$') { (Get-Date).AddDays(-1).ToString('yyyyMMdd') } elseif ($ans -match '^\d{8}$') { $ans } else { $null }
    if (-not $day) { Write-Host '  20261222 처럼 8자리로 넣어 주세요.' -ForegroundColor Red; return }
    $logs = @(Get-FileItems $LogDir | Where-Object { $_.Name -like "작업기록_${day}_*.txt" })
    if ($logs.Count -eq 0) { Write-Host "  $day 작업 기록이 없습니다." -ForegroundColor Yellow; return }

    $visits = New-Object System.Collections.ArrayList
    foreach ($lf in $logs) {
        $pc = $lf.BaseName.Substring(("작업기록_${day}_").Length)
        $lines = @(Get-Content -LiteralPath $lf.FullName -Encoding UTF8 | Where-Object { $_ })
        $items = @($lines | ForEach-Object { $_ -replace '^\[[0-9:]+\]\s*', '' } | Where-Object { $_ -notmatch '^(작업 전 상태 기록|점검 보고서 생성|고객 정보 입력|고객용 보고서)' })
        $firstT = if ($lines.Count -and $lines[0] -match '^\[(\d\d:\d\d)') { $Matches[1] } else { '' }
        $lastT = if ($lines.Count -and $lines[$lines.Count - 1] -match '^\[(\d\d:\d\d)') { $Matches[1] } else { '' }
        $ws = Read-KeyValueFile (Get-WorkStartPath $day $pc)
        if ($ws -and $ws.Start -match ' (\d\d:\d\d)$') { $firstT = $Matches[1] }
        $mins = $null
        if ($firstT -and $lastT) { $mins = ([datetime]::ParseExact($lastT, 'HH:mm', $null) - [datetime]::ParseExact($firstT, 'HH:mm', $null)).TotalMinutes }
        $c = Read-KeyValueFile (Join-Path $LogDir ('고객정보_{0}_{1}.txt' -f $day, $pc))
        $docs = @(Get-FileItems $ReportDir | Where-Object { $_.Extension -eq '.html' -and $_.Name -like "*${day}_*" -and $_.Name.Contains($pc) } | ForEach-Object { $_.Name })
        [void]$visits.Add((New-Obj @{
            Pc = $pc; Start = $firstT; End = $lastT; Minutes = $mins; Items = $items; Docs = $docs
            Company = $(if ($c) { [string]$c.Company } else { '' }); Person = $(if ($c) { [string]$c.Person } else { '' })
            Place = $(if ($c) { [string]$c.Place } else { '' }); Purpose = $(if ($c) { [string]$c.Purpose } else { '' }); Tech = $(if ($c) { [string]$c.Tech } else { '' })
        }))
    }
    $visits = @($visits | Sort-Object Start)
    $other = @(Get-FileItems $ReportDir | Where-Object { $_.Extension -eq '.html' -and $_.Name -like "*${day}_*" -and $_.Name -notlike '업무일지_*' } | ForEach-Object { $_.Name } | Where-Object { $n = $_; -not (@($visits | Where-Object { $_.Docs -contains $n }).Count) })
    $total = 0; foreach ($v in $visits) { if ($v.Minutes) { $total += $v.Minutes } }
    $dayText = [datetime]::ParseExact($day, 'yyyyMMdd', $null).ToString('yyyy년 M월 d일 (ddd)')

    # 화면
    Write-Host ''
    Write-Host " ===== $dayText 작업 모아 보기 =====" -ForegroundColor White
    foreach ($v in $visits) {
        $who = if ($v.Company) { $v.Company } else { '(고객 정보 없음)' }
        $tm = if ($v.Start) { "$($v.Start) ~ $($v.End)" + $(if ($null -ne $v.Minutes) { " ($(Format-Duration ([TimeSpan]::FromMinutes($v.Minutes))))" } else { '' }) } else { '' }
        Write-Host ("  ▶ {0}  PC {1}  {2}" -f $who, $v.Pc, $tm) -ForegroundColor Cyan
        foreach ($it in ($v.Items | Select-Object -First 8)) { Write-Host "     - $it" }
        if ($v.Items.Count -gt 8) { Write-Host "     ... 외 $($v.Items.Count - 8)건" -ForegroundColor DarkGray }
    }
    Write-Host (" 방문 PC {0}대, 작업 시간 합계 {1}" -f $visits.Count, (Format-Duration ([TimeSpan]::FromMinutes($total)))) -ForegroundColor White

    # HTML (보고서 폴더에, 같은 폴더의 문서로 링크)
    $sb = New-Object System.Text.StringBuilder
    foreach ($v in $visits) {
        $tm = if ($v.Start) { "$($v.Start) ~ $($v.End)" + $(if ($null -ne $v.Minutes) { " ($(Format-Duration ([TimeSpan]::FromMinutes($v.Minutes))))" } else { '' }) } else { '' }
        $pairs = @((KV '고객사' $v.Company), (KV '담당자' $v.Person), (KV '장소' $v.Place), (KV '방문 목적' $v.Purpose), (KV 'PC' $v.Pc), (KV '작업 시간' $tm), (KV '담당 기사' $v.Tech))
        [void]$sb.Append("<h2>$(Enc $(if ($v.Company) { $v.Company } else { $v.Pc }))</h2>")
        [void]$sb.Append((ConvertTo-KvTable $pairs))
        if ($v.Items.Count) { [void]$sb.Append('<h3>작업 내용</h3><ol>' + ((@($v.Items | ForEach-Object { "<li>$(Enc $_)</li>" })) -join '') + '</ol>') }
        if ($v.Docs.Count) { [void]$sb.Append('<h3>문서</h3><ul>' + ((@($v.Docs | ForEach-Object { "<li><a href='$([Uri]::EscapeDataString($_))'>$(Enc $_)</a></li>" })) -join '') + '</ul>') }
    }
    if ($other.Count) { [void]$sb.Append('<h2>그 밖에 만든 문서</h2><ul>' + ((@($other | ForEach-Object { "<li><a href='$([Uri]::EscapeDataString($_))'>$(Enc $_)</a></li>" })) -join '') + '</ul>') }
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>업무 일지 $day</title><style>$(Get-ReportCss) body{max-width:900px} .btn{padding:8px 16px;font-size:14px;margin:8px 0}</style></head><body>" +
            "<div class='noprint'><button class='btn' onclick='window.print()'>인쇄 / PDF로 저장</button></div>" +
            "<h1>업무 일지 - $(Enc $dayText)</h1><div class='meta'>방문 PC $($visits.Count)대 · 작업 시간 합계 $(Format-Duration ([TimeSpan]::FromMinutes($total)))</div>" +
            $sb.ToString() + '</body></html>'
    Initialize-Dir $ReportDir
    $path = Join-Path $ReportDir "업무일지_$day.html"
    Write-Utf8File $path $html
    Write-Host " 저장: $path" -ForegroundColor Green
    if (-not $NoOpen) { Start-Process $path }
}