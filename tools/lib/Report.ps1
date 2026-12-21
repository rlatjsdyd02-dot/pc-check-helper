# 작업 전 상태 저장과 전체 점검 보고서

function Get-StateSnapshot {
    $ram  = Get-RamUsage
    $drv  = Get-SystemDriveInfo
    $temp = (Measure-TempTargets (Get-TempTargets) | Measure-Object Bytes -Sum).Sum
    [pscustomobject]@{
        Time           = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        CpuPct         = Get-CpuLoad
        RamUsedPct     = $ram.Pct
        RamUsedGB      = [math]::Round($ram.Used / 1GB, 1)
        ProcCount      = @(Get-Process).Count
        StartupEnabled = @(Get-StartupItems | Where-Object { $_.Enabled }).Count
        SysFreeGB      = [math]::Round($drv.Free / 1GB, 1)
        TempGB         = [math]::Round([double]$temp / 1GB, 2)
    }
}

function Get-SnapshotPath { Join-Path $LogDir ('작업전상태_{0}_{1}.json' -f (Get-DayStamp), $env:COMPUTERNAME) }

function Save-BeforeSnapshot([switch]$Force) {
    $path = Get-SnapshotPath
    if ((Test-Path -LiteralPath $path) -and -not $Force) { return }
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
    Write-Host ' 작업 전 상태를 기록하는 중... (처음 한 번만)' -ForegroundColor Cyan
    $snap = Get-StateSnapshot
    [IO.File]::WriteAllText($path, ($snap | ConvertTo-Json), (New-Object System.Text.UTF8Encoding $true))
    Write-WorkLog "작업 전 상태 기록 (메모리 $($snap.RamUsedPct)%, 시작 프로그램 $($snap.StartupEnabled)개, $env:SystemDrive 여유 $($snap.SysFreeGB) GB)"
}

function Get-BeforeSnapshot {
    $path = Get-SnapshotPath
    if (Test-Path -LiteralPath $path) { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json) }
    return $null
}

function New-CompareRows($before, $now) {
    # 항목, 단위, 낮을수록 좋은가
    $defs = @(
        @{ Label = '메모리 사용률';        Prop = 'RamUsedPct';     Unit = '%';  LowerBetter = $true }
        @{ Label = '메모리 사용량';        Prop = 'RamUsedGB';      Unit = ' GB'; LowerBetter = $true }
        @{ Label = 'CPU 사용률 (순간)';     Prop = 'CpuPct';         Unit = '%';  LowerBetter = $true }
        @{ Label = '실행 중인 프로세스';   Prop = 'ProcCount';      Unit = '개'; LowerBetter = $true }
        @{ Label = '켜진 시작 프로그램';   Prop = 'StartupEnabled'; Unit = '개'; LowerBetter = $true }
        @{ Label = "$env:SystemDrive 여유 공간"; Prop = 'SysFreeGB'; Unit = ' GB'; LowerBetter = $false }
        @{ Label = '정리 가능한 임시 파일'; Prop = 'TempGB';         Unit = ' GB'; LowerBetter = $true }
    )
    foreach ($d in $defs) {
        $b = [double]$before.($d.Prop); $n = [double]$now.($d.Prop)
        $diff = [math]::Round($n - $b, 2)
        $better = if ($d.LowerBetter) { $diff -lt 0 } else { $diff -gt 0 }
        $sign = if ($diff -gt 0) { '+' } else { '' }
        [pscustomobject]@{
            Item   = $d.Label
            Before = "$b$($d.Unit)"
            Now    = "$n$($d.Unit)"
            Change = if ($diff -eq 0) { '변화 없음' } else { "$sign$diff$($d.Unit)" + $(if ($better) { ' (개선)' } else { '' }) }
            _Level = if ($diff -ne 0 -and $better) { 'ok' } else { '' }
        }
    }
}

function New-FullReport([switch]$CheckWU) {
    $steps = 12; $n = 0
    function Step($text) { $script:__n++; Write-Host (" [{0}/{1}] {2}" -f $script:__n, $steps, $text) -ForegroundColor Cyan }
    $script:__n = 0

    Write-Host ''
    Step 'PC 정보';                 $pc       = Get-PcInfo
    Step '성능 (CPU·메모리)';       $cpu      = Get-CpuLoad; $ram = Get-RamUsage; $up = Get-UptimeInfo; $drives = @(Get-DriveUsage)
    Step '실행 중인 프로그램';      $procs    = @(Get-ProcessGroups | Sort-Object MemBytes -Descending | Select-Object -First 12)
    Step '시작 프로그램';           $startup  = @(Get-StartupItems)
    Step '임시 파일 (조금 걸림)';   $temps    = @(Measure-TempTargets (Get-TempTargets))
    Step '디스크 건강';             $disks    = @(Get-DiskHealth)
    Step '메모리·배터리';           $raminfo  = Get-RamInfo; $battery = @(Get-BatteryInfo)
    Step '비정상 종료 기록';        $crash    = Get-CrashEvents 30
    Step '보안 (조금 걸림)';        $sec      = Get-SecurityInfo
    Step '네트워크';                $net      = @(Get-NetworkInfo)
    Step '프린터·드라이버';         $printers = @(Get-PrinterData); $drivers = @(Get-DriverData $printers); $spooler = Get-SpoolerInfo; $problems = @(Get-ProblemDevices)
    $wu = [pscustomobject]@{ Checked = $false; Ok = $false; Items = @(); Message = '확인하지 않음' }
    if ($CheckWU) { Step 'Windows Update 드라이버 (최대 2분)'; $wu = Get-WUDriverUpdates } else { Step 'Windows Update 확인 건너뜀' }

    # 작업 전후 비교
    $before = Get-BeforeSnapshot
    $nowSnap = [pscustomobject]@{
        CpuPct = $cpu; RamUsedPct = $ram.Pct; RamUsedGB = [math]::Round($ram.Used / 1GB, 1); ProcCount = @(Get-Process).Count
        StartupEnabled = @($startup | Where-Object { $_.Enabled }).Count
        SysFreeGB = [math]::Round((Get-SystemDriveInfo).Free / 1GB, 1)
        TempGB = [math]::Round([double](($temps | Measure-Object Bytes -Sum).Sum) / 1GB, 2)
    }
    $compare = if ($before) { @(New-CompareRows $before $nowSnap) } else { @() }

    # ---------------- 요약
    $issues = New-Object System.Collections.Generic.List[object]
    function Add-Issue($lv, $cat, $txt) { $issues.Add([pscustomobject]@{ Level = $lv; Cat = $cat; Text = $txt }) }

    if (-not $pc.IsAdmin) { Add-Issue 'warn' '기타' '관리자 권한 없이 실행됨: 일부 정보가 빠졌을 수 있습니다.' }

    # 속도
    if ($up.Days -ge 7) {
        $tip = if ($up.FastStartup) { ' ("시스템 종료"가 아니라 "다시 시작"을 해야 초기화됩니다)' } else { '' }
        Add-Issue 'warn' '속도' "PC를 $($up.Text) 동안 재부팅하지 않았습니다 → 재부팅 권장$tip"
    }
    if ($ram.Pct -ge 85) { Add-Issue 'bad' '속도' "메모리 사용률 $($ram.Pct)% → 메뉴 2번으로 안 쓰는 프로그램 종료" }
    elseif ($ram.Pct -ge 70) { Add-Issue 'warn' '속도' "메모리 사용률 $($ram.Pct)%" }
    if ($cpu -ge 80) { Add-Issue 'warn' '속도' "CPU 사용률이 높습니다 ($cpu%). 아래 '실행 중인 프로그램'에서 원인 확인" }
    $onStart = @($startup | Where-Object { $_.Enabled }).Count
    if ($onStart -ge 10) { Add-Issue 'warn' '속도' "켜진 시작 프로그램 ${onStart}개 → 메뉴 3번으로 줄이면 부팅이 빨라집니다" }
    $tempTotal = ($temps | Measure-Object Bytes -Sum).Sum
    if ($tempTotal -ge 1GB) { Add-Issue 'warn' '속도' "정리 가능한 임시 파일 $(Format-Size $tempTotal) → 메뉴 4번" }
    foreach ($d in $drives | Where-Object { $_._Level }) { Add-Issue $d._Level '디스크' "$($d.Drive) 드라이브 여유 공간 부족 ($($d.Free), $($d.FreePct))" }

    # 하드웨어
    foreach ($d in $disks | Where-Object { $_._Level -in 'bad', 'warn' }) { Add-Issue $d._Level '하드웨어' "디스크 '$($d.Name)': $($d.Judge)" }
    if ($raminfo.Total -and $raminfo.Total -le 8GB) {
        $slotTip = if ($raminfo.FreeSlots) { " (빈 슬롯 $($raminfo.FreeSlots)개)" } else { '' }
        Add-Issue 'warn' '하드웨어' "메모리 $($raminfo.TotalText) → 16GB 이상으로 늘리면 여러 프로그램을 쓸 때 빨라집니다$slotTip"
    }
    foreach ($b in $battery | Where-Object { $_._Level -in 'bad', 'warn' }) { Add-Issue $b._Level '하드웨어' "배터리 수명 $($b.Health) ($($b.Judge))" }
    if ($crash.BSOD) { Add-Issue 'bad' '하드웨어' "최근 $($crash.Days)일 동안 블루스크린 $($crash.BSOD)번" }
    if ($crash.Power) { Add-Issue 'warn' '하드웨어' "최근 $($crash.Days)일 동안 비정상 종료 $($crash.Power)번" }

    # 보안
    if ($sec.OsSupport.Level -in 'bad', 'warn') { Add-Issue $sec.OsSupport.Level '보안' $sec.OsSupport.Text }
    if ($sec.AV.Count -and $sec.AVOnCount -eq 0) { Add-Issue 'bad' '보안' '켜진 백신이 없습니다.' }
    if ($sec.AVOnCount -ge 2) { Add-Issue 'warn' '보안' "백신이 $($sec.AVOnCount)개 켜져 있습니다 → 서로 충돌해 느려질 수 있습니다 ($((($sec.AV | Where-Object { $_.IsOn }).Name) -join ', '))" }
    foreach ($a in $sec.AV | Where-Object { $_.IsOn -and $_.IsOld }) { Add-Issue 'warn' '보안' "백신 '$($a.Name)'의 업데이트가 오래되었습니다." }
    foreach ($f in $sec.Firewall | Where-Object { $_._Level -eq 'bad' }) { Add-Issue 'bad' '보안' "방화벽 꺼짐: $($f.Profile) 프로필" }
    if ($sec.LastUpdate -and ((Get-Date) - $sec.LastUpdate).TotalDays -gt 60) { Add-Issue 'warn' '보안' "마지막 Windows 업데이트가 $($sec.LastUpdate.ToString('yyyy-MM-dd'))입니다 (60일 이상 지남)." }
    if ($sec.RebootPending) { Add-Issue 'warn' '보안' '업데이트를 마치려면 재부팅이 필요합니다.' }
    if (-not $sec.LicenseOk -and $sec.License -ne '확인 불가') { Add-Issue 'warn' '보안' "Windows 정품 인증: $($sec.License)" }

    # 네트워크
    if (-not ($net | Where-Object { $_.Gateway })) { Add-Issue 'bad' '네트워크' '기본 게이트웨이가 있는 네트워크가 없습니다 (네트워크 연결 확인).' }

    # 프린터
    if ($spooler.Status -ne 'Running') { Add-Issue 'bad' '프린터' "인쇄 스풀러가 실행 중이 아닙니다 (상태: $($spooler.Status)) → 메뉴 5번" }
    if ($spooler.SpoolFiles -gt 0) { Add-Issue 'warn' '프린터' "스풀 폴더에 대기 파일 $($spooler.SpoolFiles)개: 인쇄가 막혀 있으면 메뉴 5번" }
    foreach ($p in $printers | Where-Object { $_.Ping -eq '응답 없음' }) { Add-Issue 'bad' '프린터' "'$($p.Name)' ($($p.Address))가 네트워크에서 응답하지 않습니다." }
    foreach ($p in $printers | Where-Object { $_.Status -like '오프라인*' -or $_.Status -eq '중지됨' }) { Add-Issue 'bad' '프린터' "'$($p.Name)' 상태: $($p.Status)" }
    $old = @($drivers | Where-Object { $_._Level -eq 'bad' })
    if ($old.Count) { Add-Issue 'bad' '프린터' "오래된 프린터 드라이버 $($old.Count)개: $(($old.Name) -join ', ')" }
    $generic = @($drivers | Where-Object { $_._Level -eq 'warn' -and ($_.Judge -like 'Windows 내장*' -or $_.Judge -like 'Windows 범용*') })
    if ($generic.Count) { Add-Issue 'warn' '프린터' "범용/내장 드라이버 사용: $(($generic.UsedBy) -join ', ') → 제조사 드라이버 권장" }
    $wsd = @($printers | Where-Object { $_.Type -eq '네트워크(WSD)' })
    if ($wsd.Count) { Add-Issue 'warn' '프린터' "WSD 연결: $(($wsd.Name) -join ', ') → 고정 IP + 표준 TCP/IP 포트 권장" }
    if (@($problems | Where-Object { $_._Level -eq 'bad' }).Count) { Add-Issue 'bad' '장치' "프린터/USB 관련 문제 장치가 있습니다 (아래 '문제 있는 장치')" }
    if ($wu.Ok -and $wu.Items.Count) { Add-Issue 'warn' '프린터' "Windows Update에 드라이버 업데이트 $($wu.Items.Count)개" }

    if ($issues.Count -eq 0) { Add-Issue 'ok' '전체' '발견된 문제가 없습니다.' }
    $order = @{ bad = 0; warn = 1; ok = 2 }
    $issues = @($issues | Sort-Object { $order[$_.Level] })
    $badCount  = @($issues | Where-Object { $_.Level -eq 'bad' }).Count
    $warnCount = @($issues | Where-Object { $_.Level -eq 'warn' }).Count
    $summaryHtml = ($issues | ForEach-Object { "<li class='$($_.Level)'><b>[$(Enc $_.Cat)]</b> $(Enc $_.Text)</li>" }) -join ''

    # ---------------- 표 데이터
    $pcPairs = [ordered]@{
        'PC 이름'          = $pc.ComputerName
        'Windows'          = "$($pc.OS) $($pc.Release) (빌드 $($pc.Build))"
        '지원 상태'        = $sec.OsSupport.Text
        '비트 / 필요한 드라이버' = "$($pc.Arch) / $($pc.DriverNeed)"
        '제조사/모델'      = $pc.Maker
        '도메인/작업 그룹' = $pc.Domain
        '로그인 사용자'    = $pc.User
        '관리자 권한 실행' = if ($pc.IsAdmin) { '예' } else { '아니요' }
    }
    $perfPairs = [ordered]@{
        'CPU 사용률 (순간)' = "$cpu%"
        '메모리'           = "{0} / {1} 사용 ({2}%)" -f (Format-Size $ram.Used), (Format-Size $ram.Total), $ram.Pct
        '켜진 지 (마지막 재부팅 후)' = $up.Text + $(if ($up.FastStartup) { ' · 빠른 시작 켜짐 ("다시 시작"으로 재부팅해야 초기화)' } else { '' })
        '실행 중인 프로세스' = "$(@(Get-Process).Count)개"
        '켜진 시작 프로그램' = "${onStart}개"
    }
    $procRows = $procs | ForEach-Object {
        [pscustomobject]@{ Desc = $_.Desc; Name = $_.Name; Count = $_.Count; Mem = $_.Mem; Cpu = "$($_.CpuPct)%"; Protect = if ($_.Protect) { $_.Protect } else { '종료 가능' }
                           _Level = if ($_.Protect) { 'muted' } else { '' } }
    }
    $tempRows = $temps | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Size = $_.SizeText; Count = ('{0:N0}' -f $_.FileCount); Note = $_.Blocked } }
    $ramPairs = [ordered]@{
        '총 용량' = $raminfo.TotalText
        '슬롯'    = if ($raminfo.Slots) { "$($raminfo.Slots)개 중 $($raminfo.Modules.Count)개 사용 (빈 슬롯 $($raminfo.FreeSlots)개, 참고용)" } else { "$($raminfo.Modules.Count)개 사용" }
    }
    $def = $sec.Defender
    $secPairs = [ordered]@{
        '방화벽'                 = (($sec.Firewall | ForEach-Object { "$($_.Profile): $($_.State)" }) -join ' / ')
        'Defender 실시간 보호'   = if ($def) { if ($def.RealTimeProtectionEnabled) { '켜짐' } else { '꺼짐 (다른 백신 사용 중일 수 있음)' } } else { '확인 불가' }
        'Defender 정의 업데이트' = if ($def -and $def.AntivirusSignatureLastUpdated) { $def.AntivirusSignatureLastUpdated.ToString('yyyy-MM-dd HH:mm') } else { '' }
        '마지막 Windows 업데이트' = if ($sec.LastUpdate) { "$($sec.LastUpdate.ToString('yyyy-MM-dd')) ($($sec.LastUpdateId))" } else { '확인 불가' }
        '재부팅 대기 중인 업데이트' = if ($sec.RebootPending) { '있음' } else { '없음' }
        '정품 인증'              = $sec.License
        'BitLocker (시스템 드라이브)' = $sec.BitLocker
    }
    $spPairs = [ordered]@{
        '스풀러 상태'    = $spooler.Status
        '시작 유형'      = $spooler.StartType
        '스풀 대기 파일' = if ($null -eq $spooler.SpoolFiles) { '확인 불가 (관리자 권한 필요)' } else { "$($spooler.SpoolFiles)개" }
    }
    $logLines = @(Get-WorkLog)
    $logHtml = if ($logLines.Count) { '<ul class="log">' + (($logLines | ForEach-Object { "<li>$(Enc $_)</li>" }) -join '') + '</ul>' } else { "<p class='muted'>오늘 기록된 작업이 없습니다.</p>" }
    $compareHtml = if ($compare.Count) {
        "<p class='note'>작업 전 기록: $(Enc $before.Time) → 지금</p>" + (ConvertTo-HtmlTable $compare @('항목', '작업 전', '지금', '변화') @('Item', 'Before', 'Now', 'Change'))
    } else { "<p class='muted'>작업 전 기록이 없습니다.</p>" }

    $stamp = Get-Date
    $html = @"
<!DOCTYPE html>
<html lang="ko"><head><meta charset="utf-8">
<title>PC 점검 보고서 - $(Enc $pc.ComputerName)</title>
<style>
 body{font-family:'Malgun Gothic',sans-serif;margin:24px auto;max-width:1200px;color:#222;padding:0 16px}
 h1{font-size:22px;margin:0 0 4px} h2{font-size:17px;margin:30px 0 8px;border-bottom:2px solid #333;padding-bottom:4px}
 h3{font-size:14px;margin:16px 0 6px}
 .meta{color:#666;font-size:13px}
 .badges span{display:inline-block;padding:4px 10px;border-radius:12px;margin-right:6px;font-size:13px;font-weight:bold}
 .b-bad{background:#fde2e2;color:#a11} .b-warn{background:#fff4d6;color:#8a6200}
 nav{font-size:13px;margin:12px 0} nav a{margin-right:10px;color:#245}
 table{border-collapse:collapse;width:100%;font-size:13px} th,td{border:1px solid #ccc;padding:6px 8px;text-align:left;vertical-align:top}
 thead th{background:#f0f0f0} table.kv th{background:#f7f7f7;width:220px}
 tr.bad td{background:#fde2e2} tr.warn td{background:#fff4d6} tr.ok td{background:#e6f6e6} tr.muted td{color:#999}
 ul.sum{padding-left:0;list-style:none} ul.sum li{padding:8px 12px;margin:4px 0;border-radius:4px}
 li.bad{background:#fde2e2;border-left:5px solid #d33} li.warn{background:#fff4d6;border-left:5px solid #e0a000} li.ok{background:#e6f6e6;border-left:5px solid #2a2}
 ul.log{font-family:Consolas,monospace;font-size:12px}
 .muted{color:#888} .note{font-size:12px;color:#666}
 @media print{body{margin:0} nav{display:none}}
</style></head><body>
<h1>PC 점검 보고서</h1>
<div class="meta">PC: $(Enc $pc.ComputerName) · 점검 시각: $($stamp.ToString('yyyy-MM-dd HH:mm')) · PC 점검 도우미 v$KitVersion</div>
<div class="badges" style="margin-top:8px"><span class="b-bad">문제 $badCount</span><span class="b-warn">권장 $warnCount</span></div>
<nav><a href="#sum">요약</a><a href="#cmp">작업 전후</a><a href="#perf">성능</a><a href="#hw">하드웨어</a><a href="#sec">보안</a><a href="#net">네트워크</a><a href="#prn">프린터</a><a href="#log">작업 기록</a></nav>

<h2 id="sum">요약</h2>
<ul class="sum">$summaryHtml</ul>

<h2 id="cmp">작업 전후 비교</h2>
$compareHtml

<h2>PC 정보</h2>
$(ConvertTo-KvTable $pcPairs)

<h2 id="perf">성능</h2>
$(ConvertTo-KvTable $perfPairs)
<h3>드라이브</h3>
$(ConvertTo-HtmlTable $drives @('드라이브','이름','전체','여유','여유 %') @('Drive','Label','Size','Free','FreePct'))
<h3>메모리를 많이 쓰는 프로그램</h3>
$(ConvertTo-HtmlTable $procRows @('프로그램','프로세스','개수','메모리','CPU','구분') @('Desc','Name','Count','Mem','Cpu','Protect'))
<h3>시작 프로그램</h3>
$(ConvertTo-HtmlTable $startup @('상태','프로그램','게시자','위치') @('State','Desc','Company','Where') '시작 프로그램 없음')
<h3>정리 가능한 임시 파일</h3>
$(ConvertTo-HtmlTable $tempRows @('항목','크기','파일 수','비고') @('Name','Size','Count','Note'))

<h2 id="hw">하드웨어</h2>
<h3>디스크 건강</h3>
$(ConvertTo-HtmlTable $disks @('디스크','종류','연결','용량','Windows','온도','수명 사용','사용 시간','판정') @('Name','Media','Bus','Size','System','Temp','Wear','Hours','Judge') '디스크 정보를 읽지 못했습니다 (관리자 권한 필요)')
<h3>메모리 (RAM)</h3>
$(ConvertTo-KvTable $ramPairs)
$(ConvertTo-HtmlTable $raminfo.Modules @('슬롯','용량','속도','제조사','부품 번호') @('Slot','Size','Speed','Maker','Part'))
<h3>배터리</h3>
$(ConvertTo-HtmlTable $battery @('배터리','설계 용량','현재 최대 용량','수명','충전 횟수','판정') @('Name','Design','Full','Health','Cycles','Judge') '배터리 없음 (데스크톱)')
<h3>최근 $($crash.Days)일 비정상 종료 기록</h3>
$(ConvertTo-HtmlTable $crash.Rows @('종류','횟수','마지막','참고') @('Kind','Count','Last','Hint'))

<h2 id="sec">보안</h2>
$(ConvertTo-KvTable $secPairs)
<h3>백신</h3>
$(ConvertTo-HtmlTable $sec.AV @('백신','상태','정의 업데이트') @('Name','On','Defs') '백신 정보를 읽지 못했습니다')

<h2 id="net">네트워크</h2>
$(ConvertTo-HtmlTable $net @('어댑터','IP','서브넷','게이트웨이','DNS','IP 방식','MAC') @('Adapter','IP','Mask','Gateway','DNS','DHCP','MAC') '연결된 네트워크 없음')

<h2 id="prn">프린터</h2>
$(ConvertTo-HtmlTable $printers @('이름','기본','상태','연결 방식','포트','프린터 IP','응답','드라이버','대기 문서') @('Name','Default','Status','Type','Port','Address','Ping','Driver','Queued') '설치된 프린터 없음')
<h3>프린터 드라이버</h3>
$(ConvertTo-HtmlTable $drivers @('드라이버','제조사','버전','날짜','종류','사용 중인 프린터','판정') @('Name','Maker','Ver','Date','Kind','UsedBy','Judge') '설치된 드라이버 없음')
<p class="note">드라이버 날짜가 $OldDriverYears 년 이상 지났으면 '오래됨'. 정확한 최신 버전은 제조사 사이트에서 모델명으로 확인하세요.</p>
<h3>인쇄 스풀러</h3>
$(ConvertTo-KvTable $spPairs)
<h3>문제 있는 장치</h3>
$(ConvertTo-HtmlTable $problems @('장치','분류','코드','원인') @('Name','Class','Code','Reason') '문제 있는 장치 없음')
<h3>Windows Update 드라이버 업데이트</h3>
<p>$(Enc $wu.Message)</p>
$(if ($wu.Ok) { ConvertTo-HtmlTable $wu.Items @('업데이트','제조사','분류','날짜') @('Title','Maker','Class','Date') '설치할 드라이버 업데이트 없음' })

<h2 id="log">오늘 작업 기록</h2>
$logHtml
</body></html>
"@

    if (-not (Test-Path -LiteralPath $ReportDir)) { New-Item -ItemType Directory -Path $ReportDir | Out-Null }
    $safeName = $pc.ComputerName -replace '[\\/:*?"<>|]', '_'
    $path = Join-Path $ReportDir ('{0}_{1}.html' -f $stamp.ToString('yyyyMMdd_HHmm'), $safeName)
    [IO.File]::WriteAllText($path, $html, (New-Object System.Text.UTF8Encoding $true))

    Write-Host ''
    Write-Host " ---- 요약 (문제 $badCount / 권장 $warnCount) ----" -ForegroundColor White
    foreach ($i in $issues) {
        $color = switch ($i.Level) { 'bad' { 'Red' } 'warn' { 'Yellow' } default { 'Green' } }
        Write-Host "  - [$($i.Cat)] $($i.Text)" -ForegroundColor $color
    }
    Write-Host ''
    Write-Host " 보고서 저장: $path" -ForegroundColor Green
    Write-WorkLog "점검 보고서 생성 (문제 $badCount, 권장 $warnCount)"
    if (-not $NoOpen) { Start-Process $path }
    return $path
}
