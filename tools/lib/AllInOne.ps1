# 올인원 점검: PC → 네트워크 → 프린터를 한 번에 진단하고, 결과를 한 화면으로 보여 준 뒤 하나씩 고칩니다. (PowerShell 2.0 호환)
# 진단하는 동안에는 아무것도 바꾸지 않습니다. 고치는 것은 결과를 본 뒤 하나씩 물어보고 합니다.

$AreaNames = @('PC', '네트워크', '프린터')
$LevelText = @{ bad = '문제'; warn = '주의'; ok = '정상' }

function New-AreaFinding([string]$area, $x) { New-Obj @{ Area = $area; Level = $x.Level; Text = $x.Text; FixLabel = $x.FixLabel; Fix = $x.Fix; Arg = $x.Arg; IsMenu = $false } }

# "→ 메뉴 2-3" 안내를 바로 실행할 수 있는 메뉴로 바꿉니다.
function Get-MenuFromText([string]$text) {
    if ($text -notmatch '메뉴 (\d)-(\d+)') { return $null }
    $a = [int]$Matches[1]; $b = [int]$Matches[2]
    if (-not $MainMenu -or $a -gt @($MainMenu).Count) { return $null }
    $items = @($MainMenu[$a - 1].Items)
    if ($b -lt 1 -or $b -gt $items.Count) { return $null }
    New-Obj @{ No = "$a-$b"; Title = $items[$b - 1].Title; Action = $items[$b - 1].Action }
}

# 전체 점검 보고서의 요약 → PC 영역 (네트워크·프린터는 아래에서 더 자세히 보므로 뺌)
function ConvertTo-PcFindings($issues) {
    $out = New-Object System.Collections.ArrayList; $used = @{}
    foreach ($i in @($issues)) {
        if (-not $i -or $i.Level -eq 'ok') { continue }
        $area = 'PC'
        if ($i.Cat -eq '네트워크' -or $i.Cat -eq '장치') { continue }
        if ($i.Cat -eq '프린터') { if ($i.Text -notmatch '오래된 프린터 드라이버|Windows Update') { continue }; $area = '프린터' }
        $m = Get-MenuFromText $i.Text
        $o = New-Obj @{ Area = $area; Level = $i.Level; Text = "[$($i.Cat)] $($i.Text)"; FixLabel = ''; Fix = $null; Arg = $null; IsMenu = $false }
        if ($m -and -not $used.ContainsKey($m.No)) {
            $used[$m.No] = $true
            $o.FixLabel = "$($m.No) $($m.Title)"; $o.Arg = $m.Action; $o.IsMenu = $true
            $o.Fix = { param($a) & $a | Out-Host }
        }
        [void]$out.Add($o)
    }
    return @($out)
}

function Get-PrinterAreaFindings {
    $out = New-Object System.Collections.ArrayList
    foreach ($x in @(Get-PrintSystemFindings)) { if ($x.Text -notlike '이 PC가 네트워크에 연결되어 있지 않습니다*') { [void]$out.Add((New-AreaFinding '프린터' $x)) } }
    $real = @(Get-PrinterData | Where-Object { $_.Type -ne '가상/소프트웨어' -and $_.Driver -notmatch 'PDF|XPS|OneNote|Fax' })
    if ($real.Count -eq 0) { [void]$out.Add((New-AreaFinding '프린터' (New-Finding 'warn' '설치된 프린터가 없습니다 - 메뉴 4-3(찾기) → 4-4(설치)'))); return @($out) }
    foreach ($p in $real) {
        Write-Host "     $($p.Name)" -ForegroundColor DarkGray
        $list = @(Get-PrinterFindings $p.Name | Where-Object { -not ($_.Text -like "기본 프린터가 '*" -and $_.Text -notlike '*가상 프린터*') })
        # 네트워크 프린터는 연결 품질까지 (응답이 없으면 이미 위에서 문제로 나옴)
        $netBad = @($list | Where-Object { $_.Level -eq 'bad' -and $_.Text -match '응답하지|닫혀 있습니다' }).Count
        if ($p.Type -like '네트워크*' -and -not $netBad) {
            $ip = [string]$p.Address
            if (-not $ip) { $ip = [string](Get-WsdPrinterIp ([string]$p.Port)) }
            if ($ip) {
                $more = @(Get-WifiPrinterFindings $p.Name $ip)
                if (-not $p.Address) { $snmp = Get-PrinterSnmpInfo $ip; if ($snmp) { $more = @($more + @(Get-SupplyFindings $snmp)) } }   # WSD는 위 점검에서 소모품을 못 읽음
                $dupDrv = @($more | Where-Object { $_.Text -like 'WSD 연결 + Windows 범용*' }).Count
                $list = @(@($list | Where-Object { $_.Text -notlike 'WSD 방식으로*' -and -not ($dupDrv -and $_.Text -like 'Windows 범용 드라이버(*') }) + $more)
            }
        }
        foreach ($x in $list) { $x.Text = "[$($p.Name)] $($x.Text)"; [void]$out.Add((New-AreaFinding '프린터' $x)) }
    }
    return @($out)
}

# 세 영역 진단. 한 영역에서 오류가 나도 나머지는 계속합니다.
function Get-AllInOne {
    $NoOpen = $true      # 전체 보고서는 만들기만 하고 열지 않음 (결과 화면에서 링크)
    $all = New-Object System.Collections.ArrayList; $report = ''
    $t0 = Get-Date
    Write-Host ''
    Write-Host ' [1/3] PC 진단 (성능·디스크·보안)' -ForegroundColor White
    try {
        $report = [string]@(New-FullReport -Quiet)[-1]
        foreach ($x in @(ConvertTo-PcFindings @(Get-IssueSummary))) { [void]$all.Add($x) }
        if (-not @($all | Where-Object { $_.Area -eq 'PC' }).Count) { [void]$all.Add((New-AreaFinding 'PC' (New-Finding 'ok' '성능·디스크·보안에서 문제를 찾지 못했습니다'))) }
    } catch { [void]$all.Add((New-AreaFinding 'PC' (New-Finding 'warn' "PC 진단을 끝내지 못했습니다: $($_.Exception.Message)"))) }

    Write-Host ''
    Write-Host ' [2/3] 네트워크 진단 (랜카드 → 공유기 → 인터넷 → 웹)' -ForegroundColor White
    try { foreach ($x in @(Get-NetworkFindings)) { [void]$all.Add((New-AreaFinding '네트워크' $x)) } }
    catch { [void]$all.Add((New-AreaFinding '네트워크' (New-Finding 'warn' "네트워크 진단을 끝내지 못했습니다: $($_.Exception.Message)"))) }

    Write-Host ' [3/3] 프린터 진단 (스풀러 → 프린터마다 연결·드라이버·대기열)' -ForegroundColor White
    try { foreach ($x in @(Get-PrinterAreaFindings)) { [void]$all.Add($x) } }
    catch { [void]$all.Add((New-AreaFinding '프린터' (New-Finding 'warn' "프린터 진단을 끝내지 못했습니다: $($_.Exception.Message)"))) }

    New-Obj @{ Time = Get-Date; Seconds = [int]((Get-Date) - $t0).TotalSeconds; Findings = @($all); Report = $report }
}

function Get-AreaStatus($findings, [string]$area) {
    $f = @($findings | Where-Object { $_.Area -eq $area })
    $bad = @($f | Where-Object { $_.Level -eq 'bad' }).Count; $warn = @($f | Where-Object { $_.Level -eq 'warn' }).Count
    $lv = if ($bad) { 'bad' } elseif ($warn) { 'warn' } else { 'ok' }
    $t = if ($bad -and $warn) { "문제 $bad, 주의 $warn" } elseif ($bad) { "문제 $bad" } elseif ($warn) { "주의 $warn" } else { '정상' }
    New-Obj @{ Area = $area; Level = $lv; Bad = $bad; Warn = $warn; Ok = @($f | Where-Object { $_.Level -eq 'ok' }).Count; Text = $t }
}

function Get-Verdict($findings) {
    $bad = @($findings | Where-Object { $_.Level -eq 'bad' }); $warn = @($findings | Where-Object { $_.Level -eq 'warn' })
    if ($bad.Count) { return "먼저 해결할 문제가 $($bad.Count)건 있습니다" }
    if ($warn.Count) { return "급한 문제는 없고, 확인하면 좋은 것이 $($warn.Count)건 있습니다" }
    return '모두 정상입니다'
}

function Show-AllInOne($res) {
    Write-Host ''
    Write-Host ' ================ 올인원 점검 결과 ================' -ForegroundColor White
    foreach ($a in $AreaNames) {
        $s = Get-AreaStatus $res.Findings $a
        $bg = switch ($s.Level) { 'bad' { 'DarkRed' } 'warn' { 'DarkYellow' } default { 'DarkGreen' } }
        Write-Host '  ' -NoNewline
        Write-Host (" $($LevelText[$s.Level]) ") -NoNewline -ForegroundColor White -BackgroundColor $bg
        Write-Host ('  {0}  {1}' -f $a, $s.Text)
    }
    Write-Host "  결론: $(Get-Verdict $res.Findings)" -ForegroundColor Cyan
    foreach ($lv in 'bad', 'warn') {
        $list = @($res.Findings | Where-Object { $_.Level -eq $lv })
        if (-not $list.Count) { continue }
        Write-Host ''
        foreach ($x in $list) { Write-Host "  [$($LevelText[$lv])] $($x.Area): $($x.Text)" -ForegroundColor $(if ($lv -eq 'bad') { 'Red' } else { 'Yellow' }) }
    }
    Write-Host ''
    Write-Host "  정상 항목 $(@($res.Findings | Where-Object { $_.Level -eq 'ok' }).Count)개, 점검 시간 $($res.Seconds)초" -ForegroundColor DarkGray
}

# 전후 비교: 숫자만 달라진 같은 항목은 같은 것으로 봅니다.
function Get-FindingKey($x) { return $x.Area + '|' + (([string]$x.Text) -replace '[\d.,]+', '#') }
# 영역 + 프린터 이름
function Get-FindingScope($x) { $n = ''; if ($x.Area -eq '프린터' -and $x.Text -match '^\[(.+?)\] ') { $n = $Matches[1] }; return $x.Area + '|' + $n }
function Compare-AllInOne($first, $last) {
    $b = @($first.Findings | Where-Object { $_.Level -ne 'ok' }); $a = @($last.Findings | Where-Object { $_.Level -ne 'ok' })
    $bk = @($b | ForEach-Object { Get-FindingKey $_ }); $ak = @($a | ForEach-Object { Get-FindingKey $_ })
    $new = @($a | Where-Object { -not ($bk -contains (Get-FindingKey $_)) })
    # 새 문제가 생겼거나 진단을 못 끝낸 곳은 항목이 안 보여도 해결됐다고 할 수 없음 (예: 프린터가 꺼져서 확인을 건너뜀)
    $unsure = @($new | Where-Object { $_.Level -eq 'bad' -or $_.Text -like '*진단을 끝내지 못했습니다*' } | ForEach-Object { Get-FindingScope $_ })
    $gone = @($b | Where-Object { -not ($ak -contains (Get-FindingKey $_)) })
    New-Obj @{ Fixed = @($gone | Where-Object { -not ($unsure -contains (Get-FindingScope $_)) -and -not ($unsure -contains ($_.Area + '|')) }); New = $new; Left = $a.Count }
}

function Save-AllInOneReport($first, $last, $cmp) {
    $c = Get-CustomerInfo
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<div class='cards'>")
    foreach ($n in $AreaNames) {
        $s = Get-AreaStatus $last.Findings $n
        $was = if ($cmp) { "<div class='was'>처음: $(Enc (Get-AreaStatus $first.Findings $n).Text)</div>" } else { '' }
        [void]$sb.Append("<a class='card $($s.Level)' href='#a$([array]::IndexOf($AreaNames, $n))'><div class='st'>$($LevelText[$s.Level])</div><div class='nm'>$(Enc $n)</div><div>$(Enc $s.Text)</div>$was</a>")
    }
    [void]$sb.Append("</div><p class='verdict'>$(Enc (Get-Verdict $last.Findings))</p>")
    if ($cmp) {
        [void]$sb.Append('<h2>점검 후 달라진 것</h2><ul class="sum">')
        foreach ($x in $cmp.Fixed) { [void]$sb.Append("<li class='ok'><b>해결</b> $(Enc $x.Area): $(Enc $x.Text)</li>") }
        foreach ($x in $cmp.New) { [void]$sb.Append("<li class='$($x.Level)'><b>새로 나옴</b> $(Enc $x.Area): $(Enc $x.Text)</li>") }
        if (-not ($cmp.Fixed.Count + $cmp.New.Count)) { [void]$sb.Append("<li>달라진 항목이 없습니다.</li>") }
        [void]$sb.Append('</ul>')
    }
    for ($i = 0; $i -lt $AreaNames.Count; $i++) {
        [void]$sb.Append("<h2 id='a$i'>$(Enc $AreaNames[$i])</h2><ul class='sum'>")
        foreach ($lv in 'bad', 'warn', 'ok') {
            foreach ($x in @($last.Findings | Where-Object { $_.Area -eq $AreaNames[$i] -and $_.Level -eq $lv })) { [void]$sb.Append("<li class='$lv'><b>$($LevelText[$lv])</b> $(Enc $x.Text)</li>") }
        }
        [void]$sb.Append('</ul>')
    }
    if ($last.Report) { $rn = [IO.Path]::GetFileName($last.Report); [void]$sb.Append("<p><a href='$([Uri]::EscapeDataString($rn))'>PC 상세 보고서 보기 (사양·디스크·시작 프로그램·드라이버)</a></p>") }
    $who = if ($c -and $c.Company) { "고객: $(Enc $c.Company) · " } else { '' }
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>올인원 점검 결과</title><style>$(Get-ReportCss) body{max-width:900px} .btn{padding:8px 16px;font-size:14px;margin:8px 0}" +
            " .cards{margin:16px 0;overflow:hidden} .card{float:left;width:29%;margin-right:2%;padding:14px 1%;color:#222;text-decoration:none;border-top:6px solid #999;background:#f7f7f7} .card.bad{border-color:#d33;background:#fde2e2} .card.warn{border-color:#e0a000;background:#fff4d6} .card.ok{border-color:#2a2;background:#e6f6e6}" +
            " .st{font-size:22px;font-weight:bold} .nm{font-weight:bold;margin:4px 0} .was{font-size:12px;color:#666;margin-top:4px} .verdict{font-size:16px;font-weight:bold}</style></head><body>" +
            "<div class='noprint'><button class='btn' onclick='window.print()'>인쇄 / PDF로 저장</button></div><h1>올인원 점검 결과</h1>" +
            "<div class='meta'>${who}PC: $(Enc $env:COMPUTERNAME) · $($last.Time.ToString('yyyy-MM-dd HH:mm')) · PC 점검 도우미 v$KitVersion</div>" + $sb.ToString() + '</body></html>'
    Initialize-Dir $ReportDir
    $path = Join-Path $ReportDir ('올인원점검_{0}_{1}{2}.html' -f $last.Time.ToString('yyyyMMdd_HHmmss'), (ConvertTo-SafeFileName $env:COMPUTERNAME), $(if ($cmp) { '_재점검' } else { '' }))
    Write-Utf8File $path $html
    Add-VisitDoc $path
    return $path
}

# 작업 확인서용: 이 방문의 처음 점검과 마지막 점검 결과
function Get-AllInOnePath { Get-VisitPath '올인원점검' }
function Get-AllInOneItemsPath { Get-VisitPath '올인원항목' }
function Save-AllInOneState($res) {
    $old = Read-KeyValueFile (Get-AllInOnePath)
    $h = @{ LastTime = $res.Time.ToString('HH:mm') }
    $h.FirstTime = if ($old -and $old.FirstTime) { [string]$old.FirstTime } else { $h.LastTime }
    for ($i = 0; $i -lt $AreaNames.Count; $i++) {
        $s = Get-AreaStatus $res.Findings $AreaNames[$i]
        $h["Last$i"] = "$($s.Level)|$($s.Text)"
        $h["First$i"] = if ($old -and $old."First$i") { [string]$old."First$i" } else { $h["Last$i"] }
    }
    Initialize-Dir $LogDir
    Save-KeyValueFile (Get-AllInOnePath) (New-Obj $h)
    $lines = @($res.Findings | ForEach-Object { "$($_.Level)|$($_.Area)|$((([string]$_.Text) -replace '[\r\n]+', ' '))" })
    Write-Utf8File (Get-AllInOneItemsPath) (($lines -join "`r`n") + "`r`n")
}
function Get-AllInOneHtml {
    $o = Read-KeyValueFile (Get-AllInOnePath)
    if (-not $o) { return '' }
    $rows = @(for ($i = 0; $i -lt $AreaNames.Count; $i++) {
        $f = ([string]$o."First$i").Split('|'); $l = ([string]$o."Last$i").Split('|')
        New-Obj @{ Area = $EasyArea[$AreaNames[$i]]; First = ($f[$f.Count - 1] -replace '문제', '확인 필요' -replace '주의', '알아 둘 것'); Last = ($l[$l.Count - 1] -replace '문제', '확인 필요' -replace '주의', '알아 둘 것'); _Level = $l[0] }
    })
    return '<h2>진단 결과</h2>' + (ConvertTo-HtmlTable $rows @('영역', "처음 점검 ($($o.FirstTime))", "마지막 점검 ($($o.LastTime))") @('Area', 'First', 'Last'))
}

# 하나씩 물어보고 고치기. 반환: 실제로 진행한 개수
function Invoke-AllInOneFixes($findings) {
    $fixes = @(@($findings | Where-Object { $_.Fix -and $_.Level -eq 'bad' }) + @($findings | Where-Object { $_.Fix -and $_.Level -eq 'warn' }))
    if ($fixes.Count -eq 0) { Write-Host '  여기서 바로 고칠 수 있는 항목은 없습니다.' -ForegroundColor DarkGray; return 0 }
    if (-not (Test-Admin)) { Write-Host '  관리자 권한이 없어 고칠 수 없습니다. 다시 실행해서 권한을 허용하세요.' -ForegroundColor Red; return 0 }
    Write-Host "  바로 고칠 수 있는 항목이 $($fixes.Count)개 있습니다." -ForegroundColor White
    if (-not (Test-Yes (Read-Host '  하나씩 보면서 고칠까요? (Y/N)'))) { return 0 }
    $done = 0; $n = 0
    foreach ($x in $fixes) {
        $n++
        Write-Host ''
        Write-Host "  ($n/$($fixes.Count)) $($x.Area): $($x.Text)" -ForegroundColor $(if ($x.Level -eq 'bad') { 'Red' } else { 'Yellow' })
        $a = ([string](Read-Host "   → $($x.FixLabel)? (Y = 하기, 엔터 = 건너뛰기, 0 = 그만)")).Trim()
        if ($a -eq '0') { break }
        if (-not (Test-Yes $a)) { continue }
        try {
            if ($x.IsMenu) { & $x.Fix $x.Arg; $done++; continue }
            $r = & $x.Fix $x.Arg
            if (@($r) -contains $false) { Write-Host '   하지 않았습니다.' -ForegroundColor DarkGray }
            else { $done++; Write-Host '   [완료]' -ForegroundColor Green; Write-WorkLog "올인원 조치: $($x.FixLabel)" }
        } catch { Write-Host "   [실패] $($_.Exception.Message)" -ForegroundColor Red }
    }
    return $done
}

function Invoke-AllInOne {
    Write-Host ''
    Write-Host ' ===== 올인원 점검 (PC → 네트워크 → 프린터) =====' -ForegroundColor White
    Write-Host ' 30초~2분 걸립니다. 점검하는 동안에는 아무것도 바꾸지 않습니다.' -ForegroundColor DarkGray
    $first = Get-AllInOne
    Save-AllInOneState $first
    Show-AllInOne $first
    $path = Save-AllInOneReport $first $first $null
    Write-Host "  결과 저장: $path" -ForegroundColor Green
    Write-WorkLog "올인원 점검: $((@($AreaNames | ForEach-Object { "$_ $((Get-AreaStatus $first.Findings $_).Text)" })) -join ' / ')"
    if (-not $NoOpen) { Start-Process $path }
    Write-Host ''
    $done = [int]@(Invoke-AllInOneFixes $first.Findings)[-1]
    $res = $first; $fixed = @(); $stale = ($done -gt 0)
    if ($done -gt 0) {
        Write-Host ''
        if (Test-Yes (Read-Host '  다시 점검해서 전후를 비교할까요? 30초~2분 (Y/N)')) {
            $last = Get-AllInOne
            Save-AllInOneState $last
            $cmp = Compare-AllInOne $first $last
            $res = $last; $fixed = $cmp.Fixed; $stale = $false
            Show-AllInOne $last
            Write-Host "  해결 $($cmp.Fixed.Count)건, 새로 나옴 $($cmp.New.Count)건, 남은 것 $($cmp.Left)건" -ForegroundColor Cyan
            foreach ($x in $cmp.Fixed) { Write-Host "   [해결] $($x.Area): $($x.Text)" -ForegroundColor Green }
            $path = Save-AllInOneReport $first $last $cmp
            Write-Host "  결과 저장: $path" -ForegroundColor Green
            Write-WorkLog "올인원 재점검: 해결 $($cmp.Fixed.Count), 남은 것 $($cmp.Left)"
            if (-not $NoOpen) { Start-Process $path }
        }
    }
    Write-Host ''
    $easy = Save-EasyReport $res $fixed $stale
    Write-Host "  고객용 쉬운 결과지 저장: $easy" -ForegroundColor Green
    if (Test-Yes (Read-Host '  고객에게 보여 줄 쉬운 결과지를 열까요? (Y/N)')) { if (-not $NoOpen) { Start-Process $easy } }
    Write-Host '  결과지는 6-5에서 다시 열 수 있고, 점검 결과는 작업 확인서(6-2)에도 들어갑니다.' -ForegroundColor DarkGray
}