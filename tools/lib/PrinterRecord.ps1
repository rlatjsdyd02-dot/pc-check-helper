# 프린터 설치 기록 카드 / 여러 PC에 같은 프린터 설치 (설정 저장 → 불러와서 설치)
# PowerShell 2.0 (XP) ~ 5.1 (Windows 11) 공통

function Get-ProfileDir { Join-Path $DataRoot '프린터설정' }
function Get-CardIndexPath { Join-Path $LogDir '설치기록_모음.txt' }

function ConvertTo-SafeFileName([string]$s) {
    $t = ($s -replace '[\\/:*?"<>|]', '_').Trim()
    if ($t.Length -gt 40) { $t = $t.Substring(0, 40) }
    return $t
}

# 프린터 이름 → IP (표준 TCP/IP 포트일 때만)
function Get-PrinterIp([string]$name) {
    $p = Get-PrinterWmi $name
    if (-not $p) { return $null }
    $map = Get-PrinterPortMap
    $port = [string]$p.PortName
    if ($map.ContainsKey($port)) { return $map[$port] }
    if ($port -match '(\d{1,3}(\.\d{1,3}){3})') { return $Matches[1] }
    return $null
}

# WSD로 연결된 프린터의 IP: 포트의 "Printer UUID"와 같은 장치의 PNPX IP 주소 속성 (Windows 8 이상)
function Get-WsdPrinterIp([string]$portName) {
    if (-not ([string]$portName).StartsWith('WSD')) { return $null }
    if (-not (Get-OsInfo).IsWin8Up) { return $null }
    try {
        $uuid = [string](Get-RegValue "HKLM\SYSTEM\CurrentControlSet\Control\Print\Monitors\WSD Port\Ports\$portName" 'Printer UUID')
        if (-not $uuid) { return $null }
        foreach ($d in @(Get-PnpDevice -ErrorAction Stop | Where-Object { ([string]$_.InstanceId).ToLower().Contains($uuid.ToLower()) })) {
            $v = Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName '{656A3BB3-ECC0-43FD-8477-4AE0404A96CD} 12297' -ErrorAction SilentlyContinue
            if ($v -and ([string]$v.Data) -match '^\d{1,3}(\.\d{1,3}){3}$') { return [string]$v.Data }
        }
    } catch { }
    return $null
}

function Test-LprPort([string]$portName) {
    $pt = @(Get-Wmi Win32_TCPIPPrinterPort | Where-Object { [string]$_.Name -eq $portName })
    return ($pt.Count -gt 0 -and [int]$pt[0].Protocol -eq 2)
}

# 같은 네트워크면 ARP 표에서 MAC 주소 (IP가 바뀌어도 이 프린터를 알아보는 데 씀)
function Get-MacFromArp([string]$ip) {
    try {
        [void](Test-Ping $ip 800)
        foreach ($l in @(& arp.exe -a $ip 2>$null)) {
            if ([string]$l -match ('^\s*' + [regex]::Escape($ip) + '\s+([0-9a-fA-F]{2}([-:][0-9a-fA-F]{2}){5})')) { return $Matches[1].ToUpper().Replace(':', '-') }
        }
    } catch { }
    return ''
}

function Get-DriverVersionText([string]$driver) {
    foreach ($d in @(Get-DriverData @())) { if ($d.Name -eq $driver) { return [string]$d.Ver } }
    return ''
}

# ---------------------------------------------------------------- 기본 인쇄 설정 (양면·컬러·용지, Windows 8 이상)
function Get-PrinterPrefs([string]$name) {
    $r = @{ Duplex = ''; Color = ''; Paper = '' }
    if (-not (Get-OsInfo).IsWin8Up) { return $r }
    try {
        $c = Get-PrintConfiguration -PrinterName $name -ErrorAction Stop
        $r.Duplex = [string]$c.DuplexingMode; $r.Color = [string]$c.Color; $r.Paper = [string]$c.PaperSize
    } catch { }
    return $r
}

function Format-PrinterPrefs($o) {
    $parts = New-Object System.Collections.ArrayList
    switch ([string]$o.Duplex) {
        'OneSided'          { [void]$parts.Add('단면') }
        'TwoSidedLongEdge'  { [void]$parts.Add('양면(긴 쪽)') }
        'TwoSidedShortEdge' { [void]$parts.Add('양면(짧은 쪽)') }
    }
    if ([string]$o.Color -eq 'True') { [void]$parts.Add('컬러') } elseif ([string]$o.Color -eq 'False') { [void]$parts.Add('흑백') }
    if ($o.Paper) { [void]$parts.Add([string]$o.Paper) }
    if ($parts.Count -eq 0) { return '' }
    return (@($parts) -join ' · ')
}

function Set-PrinterPrefs([string]$name, $prof) {
    if (-not ($prof.Duplex -or $prof.Color -or $prof.Paper)) { return }
    if (-not (Get-OsInfo).IsWin8Up) { Write-Host '    (이 Windows에서는 양면·컬러 기본값을 자동으로 맞출 수 없습니다. 필요하면 프린터 속성에서 직접 맞추세요.)' -ForegroundColor DarkGray; return }
    $a = @{ PrinterName = $name; ErrorAction = 'Stop' }
    if ($prof.Duplex) { $a.DuplexingMode = [string]$prof.Duplex }
    if ($prof.Color) { $a.Color = ([string]$prof.Color -eq 'True') }
    if ($prof.Paper) { $a.PaperSize = [string]$prof.Paper }
    try { Set-PrintConfiguration @a; Write-Host "    기본 인쇄 설정: $(Format-PrinterPrefs $prof)" -ForegroundColor Green }
    catch { Write-Host "    기본 인쇄 설정을 맞추지 못했습니다 (프린터 속성에서 직접): $($_.Exception.Message)" -ForegroundColor Yellow }
}

# ---------------------------------------------------------------- 공통 고르기
function Select-InstalledPrinter([string]$prompt) {
    $list = @(Get-PrinterData | Where-Object { $_.Type -ne '가상/소프트웨어' })
    if ($list.Count -eq 0) { Write-Host '  설치된 프린터가 없습니다.' -ForegroundColor Yellow; return $null }
    for ($i = 0; $i -lt $list.Count; $i++) {
        $x = $list[$i]
        $where = if ($x.Address) { ", $($x.Address)" } else { '' }
        Write-Host ('  {0}. {1}  [{2}{3}] {4}' -f ($i + 1), $x.Name, $x.Type, $where, $x.Default)
    }
    $a = ([string](Read-Host $prompt)).Trim()
    if ($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le $list.Count) { return [string]$list[[int]$a - 1].Name }
    return $null
}

function Read-PrinterIp {
    $ip = ([string](Read-Host '  프린터 IP (모르면 엔터 → 네트워크에서 찾기, 0 = 취소)')).Trim()
    if ($ip -eq '0') { return $null }
    if (-not $ip) {
        $found = @(Find-NetworkPrinters)
        if ($found.Count -eq 0) { Write-Host '  찾지 못했습니다. 프린터 설정 화면이나 네트워크 설정 인쇄물에서 IP를 확인하세요.' -ForegroundColor Yellow; return $null }
        $pick = Select-FromList @($found | ForEach-Object { "$($_.IP)  $($_.Model)" }) '  IP 번호'
        if (-not $pick) { return $null }
        $ip = $pick.Split(' ')[0]
    }
    if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { Write-Host '  IP 형식이 아닙니다.' -ForegroundColor Red; return $null }
    return $ip
}

# ================================================================ 1. 설치 기록 카드
function New-InstallCard([string]$name, [string]$testResult = '', $memo = $null) {
    $p = Get-PrinterWmi $name
    if (-not $p) { Write-Host "    '$name' 프린터를 찾지 못했습니다." -ForegroundColor Red; return $null }
    if ($null -eq $memo) { $memo = ([string](Read-Host '    메모 (설치 위치·특이사항 등, 엔터 = 없음)')).Trim() }
    Write-Host '    설치 기록 카드를 만드는 중...' -ForegroundColor Cyan

    $port = [string]$p.PortName
    $portIp = Get-PrinterIp $name
    $ip = if ($portIp) { $portIp } else { Get-WsdPrinterIp $port }
    $snmp = $null; $mac = ''
    if ($ip) { $snmp = Get-PrinterSnmpInfo $ip; $mac = Get-MacFromArp $ip }
    $drv = [string]$p.DriverName
    $ver = Get-DriverVersionText $drv
    $prefs = Format-PrinterPrefs (Get-PrinterPrefs $name)
    $os = Get-OsInfo
    $c = Get-CustomerInfo
    $settings = Read-KeyValueFile (Get-SettingsPath)
    $tech = if ($c -and $c.Tech) { [string]$c.Tech } elseif ($settings) { [string]$settings.Tech } else { '' }
    $company = if ($c) { [string]$c.Company } else { '' }
    $place = if ($c) { [string]$c.Place } else { '' }
    $model = if ($snmp -and $snmp.Model) { [string]$snmp.Model } else { '' }
    $serial = if ($snmp) { [string]$snmp.Serial } else { '' }
    $pages = if ($snmp -and $null -ne $snmp.Pages) { '{0:N0}' -f $snmp.Pages } else { '' }
    $stamp = Get-Date
    $pagesRaw = if ($snmp -and $null -ne $snmp.Pages) { [string][long]$snmp.Pages } else { '' }
    $supText = if ($snmp) { ConvertTo-SupplyText $snmp.Supplies } else { '' }

    # 같은 프린터의 지난 기록이 있으면 매수·소모품 비교
    $histHtml = ''
    if ($snmp) {
        $key = Get-RecordKey (New-Obj @{ Serial = $serial; Mac = $mac; Ip = $ip; Company = $company })
        $prev = @(Get-InstallRecords | Where-Object { (Get-RecordKey $_) -eq $key -and ($_.Pages -or $_.Supplies) })
        if ($prev.Count) {
            $pts = @(@($prev | ForEach-Object { ConvertTo-UsagePoint $_ }) + @(New-UsagePoint $stamp $pagesRaw $supText '이번'))
            $st = Get-UsageStats $pts
            $histHtml = '<h2>지난 방문 대비</h2>' + (ConvertTo-HtmlTable $st.Rows @('날짜', '총 인쇄 매수', '늘어난 매수', '기간', '하루 평균') @('Date', 'Pages', 'Inc', 'Span', 'Avg'))
            if ($null -ne $st.PerDay) { $histHtml += "<p>하루 평균 약 $('{0:N0}' -f $st.PerDay)장, 한 달(30일) 약 $('{0:N0}' -f ($st.PerDay * 30))장</p>" }
            if (@($st.Supplies).Count) { $histHtml += "<ul class='sum'>" + ((@($st.Supplies | ForEach-Object { "<li class='$($_.Level)'>$(Enc $_.Text)</li>" })) -join '') + '</ul>' }
        }
    }

    $printerPairs = @(
        (KV '프린터 이름' $name),
        (KV '모델' $(if ($model) { $model } else { '(프린터가 알려 주지 않음)' })),
        (KV '시리얼 번호' $serial),
        (KV 'IP 주소' $(if ($ip) { $ip } else { '(IP 연결 아님)' })),
        (KV 'MAC 주소' $mac),
        (KV '연결 방식' ("$(Get-PrinterType $p $portIp) / 포트 $port")),
        (KV '드라이버' $(if ($ver) { "$drv (버전 $ver)" } else { $drv })),
        (KV '기본 인쇄 설정' $prefs),
        (KV '기본 프린터' $(if ($p.Default) { '예' } else { '아니요' })),
        (KV '설치 시점 총 인쇄 매수' $pages),
        (KV '테스트 인쇄' $testResult)
    )
    $pcPairs = @(
        (KV 'PC 이름' $env:COMPUTERNAME),
        (KV 'Windows' "$($os.Caption) ($($os.Bits))"),
        (KV 'PC IP' (@((Get-LocalSubnets).Values) -join ', '))
    )
    $infoPairs = @(
        (KV '고객사' $company), (KV '설치 장소' $place),
        (KV '설치 일시' $stamp.ToString('yyyy-MM-dd HH:mm')), (KV '담당 기사' $tech)
    )
    $supHtml = ''
    if ($snmp -and @($snmp.Supplies).Count) {
        $supHtml = '<h2>소모품 (설치 시점)</h2>' + (ConvertTo-HtmlTable $snmp.Supplies @('소모품', '잔량') @('Name', 'Text'))
    }
    $memoHtml = if ($memo) { "<h2>메모</h2><p>$(Enc $memo)</p>" } else { '' }

    $html = @"
<!DOCTYPE html>
<html lang="ko"><head><meta http-equiv="Content-Type" content="text/html; charset=utf-8">
<title>설치 기록 - $(Enc $name)</title>
<style>$(Get-ReportCss)
 body{max-width:820px} .btn{padding:8px 16px;font-size:14px;margin:8px 0}
</style></head><body>
<div class="noprint"><button class="btn" onclick="window.print()">인쇄 / PDF로 저장</button></div>
<h1>프린터 설치 기록</h1>
<div class="meta">$(Enc $company) · $($stamp.ToString('yyyy년 M월 d일 HH:mm'))</div>
<h2>설치 정보</h2>
$(ConvertTo-KvTable $infoPairs)
<h2>프린터</h2>
$(ConvertTo-KvTable $printerPairs)
$supHtml
$histHtml
<h2>연결한 PC</h2>
$(ConvertTo-KvTable $pcPairs)
$memoHtml
<p class="note">다음 방문 때: IP가 바뀌었으면 MAC 주소로 같은 프린터인지 확인할 수 있습니다. 인쇄 매수로 그동안 얼마나 썼는지 알 수 있습니다.</p>
</body></html>
"@
    Initialize-Dir $ReportDir
    $who = if ($company) { $company } else { $env:COMPUTERNAME }
    $file = '설치기록_{0}_{1}_{2}.html' -f $stamp.ToString('yyyyMMdd_HHmmss'), (ConvertTo-SafeFileName $who), (ConvertTo-SafeFileName $name)
    $path = Join-Path $ReportDir $file
    Write-Utf8File $path $html
    Add-VisitDoc $path

    # 찾아보기용 목록 (탭으로 구분, 한 줄에 한 건)
    Initialize-Dir $LogDir
    $fields = @($stamp.ToString('yyyy-MM-dd HH:mm'), $company, $place, $name, $model, $ip, $serial, $env:COMPUTERNAME, $file, $mac, $pagesRaw, $supText) | ForEach-Object { ([string]$_) -replace '[\t\r\n]+', ' ' }
    [IO.File]::AppendAllText((Get-CardIndexPath), ((@($fields) -join "`t") + "`r`n"), (New-Object System.Text.UTF8Encoding $true))
    Write-WorkLog "설치 기록 카드: $name"
    Write-Host "    저장: $path" -ForegroundColor Green
    return $path
}

function Get-InstallRecords {
    $f = Get-CardIndexPath
    if (-not (Test-Path -LiteralPath $f)) { return @() }
    $rows = New-Object System.Collections.ArrayList
    foreach ($l in (Get-Content -LiteralPath $f -Encoding UTF8)) {
        $x = ([string]$l).Split("`t")
        if ($x.Count -lt 9) { continue }
        [void]$rows.Add((New-Obj @{ Date = $x[0]; Company = $x[1]; Place = $x[2]; Name = $x[3]; Model = $x[4]; Ip = $x[5]; Serial = $x[6]; Pc = $x[7]; File = $x[8]; Mac = $(if ($x.Count -gt 9) { $x[9] } else { '' }); Pages = $(if ($x.Count -gt 10) { $x[10] } else { '' }); Supplies = $(if ($x.Count -gt 11) { $x[11] } else { '' }) }))
    }
    return @($rows)
}

function Find-InstallRecords {
    $all = @(Get-InstallRecords)
    if ($all.Count -eq 0) { Write-Host '  저장된 설치 기록이 없습니다. 설치 마법사(4-4)나 저장된 설정으로 설치(4-5)를 쓰면 자동으로 쌓입니다.' -ForegroundColor Yellow; return }
    $kw = ([string](Read-Host '  찾을 말 (고객사·IP·모델·시리얼·MAC 일부, 엔터 = 최근 20건)')).Trim()
    $hits = @($all)
    if ($kw) {
        $k = $kw.ToLower()
        $hits = @($all | Where-Object { ("$($_.Company) $($_.Place) $($_.Name) $($_.Model) $($_.Ip) $($_.Serial) $($_.Pc) $($_.Mac)").ToLower().Contains($k) })
    }
    if ($hits.Count -eq 0) { Write-Host "  '$kw'(으)로 찾은 기록이 없습니다." -ForegroundColor Yellow; return }
    $hits = @($hits[($hits.Count - 1)..0] | Select-Object -First 20)   # 최근 것 먼저
    for ($i = 0; $i -lt $hits.Count; $i++) {
        $h = $hits[$i]
        Write-Host ('  {0,2}. {1}  {2}  {3}' -f ($i + 1), $h.Date, $h.Company, $h.Name) -ForegroundColor White
        Write-Host ('      IP {0}  {1}  시리얼 {2}  PC {3}' -f $h.Ip, $h.Model, $h.Serial, $h.Pc) -ForegroundColor DarkGray
    }
    $a = ([string](Read-Host '  열어 볼 번호 (엔터 = 끝)')).Trim()
    if ($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le $hits.Count) {
        $path = Join-Path $ReportDir $hits[[int]$a - 1].File
        if (Test-Path -LiteralPath $path) { Start-Process $path }
        else { Write-Host '  카드 파일이 없습니다 (지웠거나 다른 USB에서 만든 기록입니다).' -ForegroundColor Yellow }
    }
}

function Invoke-InstallCardMenu {
    Write-Host ''
    Write-Host ' ===== 설치 기록 카드 =====' -ForegroundColor White
    Write-Host ' 프린터 모델·IP·MAC·시리얼·드라이버·인쇄 매수를 한 장으로 저장합니다. 다음 방문 때 찾아볼 수 있습니다.' -ForegroundColor DarkGray
    Write-Host '  1. 이 PC의 프린터로 기록 카드 만들기'
    Write-Host '  2. 지난 설치 기록 찾기'
    Write-Host '  3. 소모품·인쇄 매수 비교 (방문 이력, 교체 시기 예상)'
    $a = ([string](Read-Host '  번호 (엔터 = 취소)')).Trim()
    if ($a -eq '1') {
        $name = Select-InstalledPrinter '  기록할 프린터 번호 (엔터 = 취소)'
        if (-not $name) { Write-Host '  취소했습니다.'; return }
        $path = New-InstallCard $name '(기록만 함)'
        if ($path -and -not $NoOpen) { Start-Process $path }
    } elseif ($a -eq '2') { Find-InstallRecords }
    elseif ($a -eq '3') { Invoke-PrinterHistory }
}

# ================================================================ 2. 여러 PC에 같은 프린터 (설정 저장 / 불러와서 설치)
function Get-PrinterProfiles {
    $rows = New-Object System.Collections.ArrayList
    foreach ($f in @(Get-FileItems (Get-ProfileDir) | Where-Object { $_.Extension -eq '.txt' } | Sort-Object Name)) {
        $o = Read-KeyValueFile $f.FullName
        if ($o -and $o.Ip -and $o.Driver) { $o | Add-Member NoteProperty File $f.FullName; [void]$rows.Add($o) }
    }
    return @($rows)
}

# USB 드라이버 폴더에서 이 드라이버가 든 INF의 제조사 폴더 이름 (다른 PC에서 같은 폴더를 먼저 찾음)
function Find-DriverFolderFor([string]$driver) {
    foreach ($x in @(Find-DriverInfs)) {
        if ($x.Model -ne $driver) { continue }
        foreach ($d in (Get-DriverFolders)) {
            if ($x.Inf.StartsWith($d + '\', [StringComparison]::OrdinalIgnoreCase)) { return $x.Inf.Substring($d.Length + 1).Split('\')[0] }
        }
    }
    return ''
}

function Save-PrinterProfile([string]$name) {
    $p = Get-PrinterWmi $name
    if (-not $p) { Write-Host "  '$name' 프린터를 찾지 못했습니다." -ForegroundColor Red; return $null }
    $ip = Get-PrinterIp $name
    $lpr = $false
    if ($ip) { $lpr = Test-LprPort ([string]$p.PortName) }
    else { $ip = Get-WsdPrinterIp ([string]$p.PortName); if ($ip) { Write-Host "  WSD로 연결된 프린터라서 Windows가 알고 있는 IP($ip)로 저장합니다. 다른 PC에는 고정 IP로 설치됩니다." -ForegroundColor DarkGray } }
    if (-not $ip) {
        Write-Host "  '$name'은(는) IP로 연결된 프린터가 아니라서(포트: $($p.PortName)) 프린터 IP가 필요합니다." -ForegroundColor Yellow
        $ip = Read-PrinterIp
        if (-not $ip) { Write-Host '  취소했습니다.'; return $null }
    }
    $title = ([string](Read-Host "  설정 이름 (예: 2층 복합기, 엔터 = $name)")).Trim()
    if (-not $title) { $title = $name }
    $setDef = Test-Yes (Read-Host '  다른 PC에서도 기본 프린터로 지정할까요? (Y/N)')

    Write-Host '  설정을 모으는 중 (드라이버 폴더 검색 포함)...' -ForegroundColor DarkGray
    $prefs = Get-PrinterPrefs $name
    $folder = Find-DriverFolderFor ([string]$p.DriverName)
    $snmp = Get-PrinterSnmpInfo $ip
    $c = Get-CustomerInfo

    $obj = New-Obj @{
        Title = $title; PrinterName = $name; Ip = $ip; Lpr = [string]$lpr; Driver = [string]$p.DriverName; DriverFolder = $folder
        Model = $(if ($snmp) { [string]$snmp.Model } else { '' }); SetDefault = [string]$setDef
        Duplex = $prefs.Duplex; Color = $prefs.Color; Paper = $prefs.Paper
        Company = $(if ($c) { [string]$c.Company } else { '' }); Saved = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    }
    $dir = Get-ProfileDir
    Initialize-Dir $dir
    $path = Join-Path $dir ((ConvertTo-SafeFileName $title) + '.txt')
    if ((Test-Path -LiteralPath $path) -and -not (Test-Yes (Read-Host "  '$title' 설정이 이미 있습니다. 바꿔 쓸까요? (Y/N)"))) { Write-Host '  취소했습니다.'; return $null }
    Save-KeyValueFile $path $obj
    Write-Host "  저장했습니다: $path" -ForegroundColor Green
    Write-Host "  다른 PC에서는 메뉴 4-5에서 '$title'을(를) 고르면 됩니다." -ForegroundColor Green
    if (-not $folder) {
        Write-Host "  주의: USB '드라이버' 폴더에 '$($p.DriverName)' 드라이버가 없습니다." -ForegroundColor Yellow
        Write-Host '        다른 PC에 이 드라이버가 없으면 설치할 수 없으니, 제조사 드라이버를 드라이버 폴더에 넣어 두세요.' -ForegroundColor Yellow
        Write-Host '        (32비트 PC가 있으면 32비트 드라이버도 함께)' -ForegroundColor Yellow
    }
    Write-WorkLog "프린터 설정 저장: $title ($ip, $($p.DriverName))"
    return $path
}

function Install-PrinterProfile($prof) {
    Write-Host ''
    Write-Host " [$($prof.Title)]  $($prof.Ip)  $($prof.Driver)" -ForegroundColor White
    $fail = { param($why) Write-Host "    실패: $why" -ForegroundColor Red; return (New-Obj @{ Name = ''; Ok = $false; Note = $why }) }
    $ip = [string]$prof.Ip

    # 0. 이미 설치돼 있으면 건너뜀
    $exist = @(Get-Wmi Win32_Printer | Where-Object { [string]$_.PortName -eq "IP_$ip" -and [string]$_.DriverName -eq [string]$prof.Driver })
    if ($exist.Count) {
        Write-Host "    이미 설치되어 있습니다: $($exist[0].Name) - 건너뜁니다." -ForegroundColor Green
        return (New-Obj @{ Name = [string]$exist[0].Name; Ok = $false; Note = '이미 설치됨' })
    }

    # 1. 연결 확인
    $open = Find-OpenPorts @($ip) @(9100, 515, 631) 1500 10
    $ports = if ($open.ContainsKey($ip)) { @($open[$ip]) } else { @() }
    $useLpr = ([string]$prof.Lpr -eq 'True')
    if ($ports -contains 9100) { $useLpr = ($useLpr -and ($ports -contains 515)) }
    elseif ($ports -contains 515) { $useLpr = $true }
    else {
        Write-Host "    프린터($ip)가 응답하지 않습니다. 전원이 꺼졌거나 IP가 바뀌었을 수 있습니다." -ForegroundColor Yellow
        if (-not (Test-Yes (Read-Host '    그래도 설치할까요? (Y/N)'))) { return (& $fail '프린터 응답 없음') }
    }

    # 2. 드라이버
    $drv = [string]$prof.Driver
    if (-not ((Get-InstalledDriverNames) -contains $drv)) {
        Write-Host '    이 PC에 드라이버가 없어서 USB 드라이버 폴더에서 찾습니다...' -ForegroundColor DarkGray
        $cands = @(Find-DriverInfs | Where-Object { $_.Model -eq $drv })
        if ($prof.DriverFolder) {
            $pref = '*\' + [string]$prof.DriverFolder + '\*'
            $cands = @(@($cands | Where-Object { $_.Inf -like $pref }) + @($cands | Where-Object { $_.Inf -notlike $pref }))
        }
        if ($cands.Count -eq 0) {
            Write-Host "    '$drv' 드라이버를 찾지 못했습니다. 이 PC는 $((Get-OsInfo).Bits)입니다 - 맞는 제조사 드라이버를 USB 드라이버 폴더에 넣어 주세요." -ForegroundColor Yellow
            return (& $fail '드라이버 없음')
        }
        if (-not (Install-DriverFromInf $cands[0].Inf $drv)) { return (& $fail '드라이버 설치 실패') }
        Write-WorkLog "드라이버 설치: $drv"
    }

    # 3. 포트 + 프린터
    $name = Get-UniquePrinterName ([string]$prof.PrinterName)
    try {
        $port = New-TcpIpPort $ip $useLpr
        New-PrinterQueue $name $drv $port
        Start-Sleep -Seconds 1
        $p = Get-PrinterWmi $name
        if (-not $p) { throw '프린터가 만들어지지 않았습니다.' }
    } catch { return (& $fail $_.Exception.Message) }
    Write-Host "    설치 완료: $name ($port)" -ForegroundColor Green
    Write-WorkLog "프린터 설치(저장된 설정 '$($prof.Title)'): $name / $ip / $drv"

    # 4. 기본 인쇄 설정, 기본 프린터
    Set-PrinterPrefs $name $prof
    if ([string]$prof.SetDefault -eq 'True') {
        try { [void]$p.SetDefaultPrinter(); Write-Host '    기본 프린터로 지정했습니다.' -ForegroundColor Green; Write-WorkLog "기본 프린터 지정: $name" }
        catch { Write-Host "    기본 프린터 지정 실패: $($_.Exception.Message)" -ForegroundColor Yellow }
    }
    return (New-Obj @{ Name = $name; Ok = $true; Note = '' })
}

function Invoke-PrinterProfileMenu {
    Write-Host ''
    Write-Host ' ===== 저장된 설정으로 설치 (여러 PC에 같은 프린터) =====' -ForegroundColor White
    Write-Host ' 첫 PC에서 프린터 설정을 USB에 저장(S)해 두고, 다른 PC에서는 번호만 골라 설치합니다.' -ForegroundColor DarkGray
    $profs = @(Get-PrinterProfiles)
    if ($profs.Count) {
        for ($i = 0; $i -lt $profs.Count; $i++) {
            $x = $profs[$i]
            $extra = @()
            if ([string]$x.SetDefault -eq 'True') { $extra += '기본 프린터' }
            $pf = Format-PrinterPrefs $x
            if ($pf) { $extra += $pf }
            Write-Host ('  {0}. {1}   {2}  {3}' -f ($i + 1), $x.Title, $x.Ip, $x.Driver) -ForegroundColor White
            Write-Host ('      {0}저장 {1} {2}' -f $(if ($extra.Count) { (@($extra) -join ' · ') + ' / ' } else { '' }), $x.Saved, $x.Company) -ForegroundColor DarkGray
        }
    } else { Write-Host '  저장된 설정이 없습니다. 먼저 S로 이 PC의 프린터를 저장하세요.' -ForegroundColor Yellow }
    Write-Host ''
    Write-Host '  S. 이 PC에 설치된 프린터를 설정으로 저장'
    Write-Host '  O. 설정 폴더 열기'
    $a = ([string](Read-Host '  번호 (여러 개: 1,2 / 엔터 = 취소)')).Trim()
    if ($a -match '^[Ssㄴ]$') {
        $name = Select-InstalledPrinter '  저장할 프린터 번호 (엔터 = 취소)'
        if ($name) { [void](Save-PrinterProfile $name) } else { Write-Host '  취소했습니다.' }
        return
    }
    if ($a -match '^[Ooㅐ]$') { $d = Get-ProfileDir; Initialize-Dir $d; Start-Process explorer.exe "`"$d`""; return }
    $nums = @(Read-Numbers $a $profs.Count)
    if ($nums.Count -eq 0) { Write-Host '  취소했습니다.'; return }
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다.' -ForegroundColor Red; return }

    $sel = @($nums | ForEach-Object { $profs[$_ - 1] })
    Write-Host ''
    Write-Host ' 이 PC에 아래 프린터를 설치합니다:' -ForegroundColor White
    foreach ($x in $sel) {
        $what = "$($x.Ip) / $($x.Driver)"
        if ([string]$x.SetDefault -eq 'True') { $what += ' / 기본 프린터로 지정' }
        $pf = Format-PrinterPrefs $x
        if ($pf) { $what += " / $pf" }
        Write-Host "  - $($x.Title): $what"
    }
    if (-not (Test-Yes (Read-Host ' 설치할까요? (Y/N)'))) { Write-Host ' 취소했습니다.'; return }

    $results = @($sel | ForEach-Object { Install-PrinterProfile $_ } | Where-Object { $_ -and $_.PSObject.Properties['Ok'] })
    $ok = @($results | Where-Object { $_.Ok })
    Write-Host ''
    if ($ok.Count) {
        $test = @{}
        if (Test-Yes (Read-Host ' 테스트 페이지를 인쇄할까요? (Y/N)')) {
            foreach ($r in $ok) { $test[$r.Name] = $(if (Send-PrinterTestPage $r.Name) { '완료' } else { '확인 필요' }) }
        }
        Write-Host ' 설치 기록 카드를 남깁니다.' -ForegroundColor White
        foreach ($r in $ok) {
            $t = if ($test.ContainsKey($r.Name)) { $test[$r.Name] } else { '안 함' }
            [void](New-InstallCard $r.Name $t '저장된 설정으로 설치')
        }
    }
    $skip = @($results | Where-Object { $_.Note -eq '이미 설치됨' }).Count
    $bad = $results.Count - $ok.Count - $skip
    $col = if ($bad) { 'Yellow' } else { 'Green' }
    Write-Host ''
    Write-Host (' 결과: 설치 {0}대, 이미 있음 {1}대, 실패 {2}대' -f $ok.Count, $skip, $bad) -ForegroundColor $col
}

# ================================================================ 3. 소모품·인쇄 매수 방문 이력
# 같은 프린터 = 시리얼 > MAC > (고객사 + IP) 순으로 같으면. 192.168.0.x 같은 IP는 고객사마다 겹치므로 고객사도 봅니다.
function Get-RecordKey($r) {
    if ($r.Serial) { return 'S:' + [string]$r.Serial }
    if ($r.Mac) { return 'M:' + [string]$r.Mac }
    return 'I:' + ([string]$r.Company).Trim().ToLower() + '|' + [string]$r.Ip
}

# 소모품 목록 → "S|이름|%;W|이름|%" (S = 줄어드는 소모품, W = 차오르는 폐토너·폐잉크 통)
function ConvertTo-SupplyText($supplies) {
    $parts = @($supplies | Where-Object { $null -ne $_.Percent } | ForEach-Object {
        $kind = if (([string]$_.Text) -like '*찼음*') { 'W' } else { 'S' }
        '{0}|{1}|{2}' -f $kind, (([string]$_.Name) -replace '[|;\t\r\n]', ' '), [int]$_.Percent
    })
    return ($parts -join ';')
}

function New-UsagePoint($date, [string]$pages, [string]$sup, [string]$label) {
    $list = New-Object System.Collections.ArrayList
    foreach ($s in ([string]$sup).Split(';')) {
        $f = $s.Split('|')
        if ($f.Count -eq 3 -and $f[2] -match '^-?\d+$') { [void]$list.Add((New-Obj @{ Waste = ($f[0] -eq 'W'); Name = $f[1]; Pct = [int]$f[2] })) }
    }
    New-Obj @{ Date = $date; Pages = $(if ($pages -match '^\d+$') { [double]$pages } else { $null }); Supplies = @($list); Label = $label }
}

function ConvertTo-UsagePoint($r) {
    $d = $null
    try { $d = [datetime]::ParseExact([string]$r.Date, 'yyyy-MM-dd HH:mm', $null) } catch { }
    return (New-UsagePoint $d ([string]$r.Pages) ([string]$r.Supplies) '')
}

function Get-UsageStats($points) {
    $pts = @($points | Where-Object { $_.Date } | Sort-Object Date)
    $rows = New-Object System.Collections.ArrayList
    $prev = $null
    foreach ($p in $pts) {
        $inc = ''; $span = ''; $avg = ''
        if ($prev -and $null -ne $p.Pages -and $null -ne $prev.Pages) {
            $days = ($p.Date - $prev.Date).TotalDays
            $d = $p.Pages - $prev.Pages
            $inc = '{0:N0}' -f $d
            $span = '{0:N0}일' -f $days
            if ($days -ge 1 -and $d -ge 0) { $avg = '{0:N0}장' -f ($d / $days) }
        }
        $label = if ($p.Label) { " ($($p.Label))" } else { '' }
        [void]$rows.Add((New-Obj @{ Date = $p.Date.ToString('yyyy-MM-dd') + $label; Pages = $(if ($null -ne $p.Pages) { '{0:N0}' -f $p.Pages } else { '' }); Inc = $inc; Span = $span; Avg = $avg }))
        $prev = $p
    }

    $perDay = $null
    $wp = @($pts | Where-Object { $null -ne $_.Pages })
    if ($wp.Count -ge 2) {
        $days = ($wp[$wp.Count - 1].Date - $wp[0].Date).TotalDays
        $d = $wp[$wp.Count - 1].Pages - $wp[0].Pages
        if ($days -ge 1 -and $d -ge 0) { $perDay = $d / $days }
    }

    # 소모품: 마지막 값에서 거꾸로 가며 "교체 전"까지의 변화로 하루 사용량과 교체 시기 계산
    $lines = New-Object System.Collections.ArrayList
    if ($pts.Count) {
        $last = $pts[$pts.Count - 1]
        foreach ($s in @($last.Supplies)) {
            $start = $s; $startDate = $last.Date
            for ($i = $pts.Count - 2; $i -ge 0; $i--) {
                $o = @($pts[$i].Supplies | Where-Object { $_.Name -eq $s.Name })
                if ($o.Count -eq 0) { break }
                $o = $o[0]
                if ($s.Waste) { if ($o.Pct -gt $start.Pct) { break } } elseif ($o.Pct -lt $start.Pct) { break }
                $start = $o; $startDate = $pts[$i].Date
            }
            $days = ($last.Date - $startDate).TotalDays
            $nowText = if ($s.Waste) { '{0}% 찼음' -f $s.Pct } else { '{0}%' -f $s.Pct }
            $lv = ''; $due = $null
            if ($days -lt 1) { $txt = '{0}: 지금 {1} (비교할 지난 값이 없거나 그 사이 교체됨)' -f $s.Name, $nowText }
            else {
                $used = if ($s.Waste) { $s.Pct - $start.Pct } else { $start.Pct - $s.Pct }
                if ($used -le 0) { $txt = '{0}: 지금 {1} - {2:N0}일 동안 변화 없음' -f $s.Name, $nowText, $days }
                else {
                    $rate = $used / $days
                    $left = if ($s.Waste) { (100 - $s.Pct) / $rate } else { $s.Pct / $rate }
                    $due = $last.Date.AddDays([math]::Min([double]$left, [double]3650))
                    $when = $due.ToString('yyyy-MM-dd')
                    $verb = if ($s.Waste) { '참' } else { '사용' }
                    $act = if ($s.Waste) { '통 교체' } else { '교체' }
                    $txt = '{0}: 지금 {1}, 하루 약 {2:N1}% {3} → 약 {4:N0}일 뒤({5}쯤) {6} 예상' -f $s.Name, $nowText, $rate, $verb, $left, $when, $act
                    if ($left -le 14) { $lv = 'bad' } elseif ($left -le 45) { $lv = 'warn' }
                }
            }
            [void]$lines.Add((New-Obj @{ Text = $txt; Level = $lv; Name = $s.Name; Waste = $s.Waste; Pct = $s.Pct; When = $due; Days = $days }))
        }
    }
    New-Obj @{ Rows = @($rows); PerDay = $perDay; Supplies = @($lines) }
}

function Invoke-PrinterHistory {
    $all = @(Get-InstallRecords | Where-Object { $_.Pages -or $_.Supplies })
    if ($all.Count -eq 0) {
        Write-Host '  비교할 기록이 없습니다. 설치 기록 카드를 만들 때 프린터가 알려 준 매수·잔량이 쌓입니다.' -ForegroundColor Yellow
        Write-Host '  (네트워크 프린터이고 SNMP가 켜져 있어야 합니다. 방문할 때마다 4-8 → 1번으로 카드를 남기세요.)' -ForegroundColor DarkGray
        return
    }
    $keys = New-Object System.Collections.ArrayList; $map = @{}
    foreach ($r in $all) {
        $k = Get-RecordKey $r
        if (-not $map.ContainsKey($k)) { $map[$k] = New-Object System.Collections.ArrayList; [void]$keys.Add($k) }
        [void]$map[$k].Add($r)
    }
    for ($i = 0; $i -lt $keys.Count; $i++) {
        $rs = @($map[$keys[$i]]); $l = $rs[$rs.Count - 1]
        $m = if ($l.Model) { $l.Model } else { $l.Name }
        Write-Host ('  {0}. {1}  {2}  IP {3}' -f ($i + 1), $m, $l.Company, $l.Ip) -ForegroundColor White
        Write-Host ('      기록 {0}건, 마지막 {1}' -f $rs.Count, $l.Date) -ForegroundColor DarkGray
    }
    $a = ([string](Read-Host '  볼 프린터 번호 (엔터 = 취소)')).Trim()
    if ($a -notmatch '^\d+$' -or [int]$a -lt 1 -or [int]$a -gt $keys.Count) { Write-Host '  취소했습니다.'; return }
    $rs = @($map[$keys[[int]$a - 1]])
    $l = $rs[$rs.Count - 1]
    $pts = New-Object System.Collections.ArrayList
    foreach ($r in $rs) { [void]$pts.Add((ConvertTo-UsagePoint $r)) }

    if ($l.Ip) {
        Write-Host "  지금 값을 읽는 중 ($($l.Ip))..." -ForegroundColor DarkGray
        $snmp = Get-PrinterSnmpInfo $l.Ip
        if ($snmp -and (-not $l.Serial -or [string]$snmp.Serial -eq [string]$l.Serial)) {
            $pr = if ($null -ne $snmp.Pages) { [string][long]$snmp.Pages } else { '' }
            [void]$pts.Add((New-UsagePoint (Get-Date) $pr (ConvertTo-SupplyText $snmp.Supplies) '지금'))
        } elseif ($snmp) { Write-Host '  이 IP에 다른 프린터가 있습니다 (시리얼이 다름). 지금 값은 빼고 비교합니다.' -ForegroundColor Yellow }
        else { Write-Host '  지금 값을 읽지 못했습니다 (프린터가 꺼졌거나 다른 네트워크). 기록만으로 비교합니다.' -ForegroundColor DarkGray }
    }
    if ($pts.Count -lt 2) { Write-Host '  비교하려면 값이 2번 이상 필요합니다. 다음 방문 때 같은 프린터로 기록 카드를 만들면 비교됩니다.' -ForegroundColor Yellow; return }

    $st = Get-UsageStats @($pts)
    Write-Host ''
    Write-Host ("  {0}  ({1}, 시리얼 {2})" -f $(if ($l.Model) { $l.Model } else { $l.Name }), $l.Company, $l.Serial) -ForegroundColor White
    foreach ($row in $st.Rows) {
        $extra = if ($row.Inc) { "  +$($row.Inc)장 / $($row.Span)" + $(if ($row.Avg) { " (하루 $($row.Avg))" } else { '' }) } else { '' }
        Write-Host ('   {0,-18} 총 {1}{2}' -f $row.Date, $row.Pages, $extra)
    }
    if ($null -ne $st.PerDay) { Write-Host ('  → 하루 평균 약 {0:N0}장, 한 달(30일) 약 {1:N0}장' -f $st.PerDay, ($st.PerDay * 30)) -ForegroundColor Cyan }
    if (@($st.Supplies).Count) {
        Write-Host '  소모품:' -ForegroundColor White
        foreach ($s in $st.Supplies) {
            $c = switch ($s.Level) { 'bad' { 'Red' } 'warn' { 'Yellow' } default { 'Gray' } }
            Write-Host "   - $($s.Text)" -ForegroundColor $c
        }
        Write-Host '  ※ 잔량은 프린터가 알려 주는 값으로 계산한 예상입니다. 무한잉크(잉크탱크) 프린터는 맞지 않을 수 있습니다.' -ForegroundColor DarkGray
    }
    Write-WorkLog "소모품·매수 이력 확인: $($l.Model) ($($l.Ip))"
}