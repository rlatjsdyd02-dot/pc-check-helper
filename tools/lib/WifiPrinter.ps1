# Wi-Fi 프린터 관리: 연결 상태 점검, IP가 바뀐 프린터 다시 연결, IP 고정 안내, 공유기 교체 안내 (PowerShell 2.0 호환)
# Wi-Fi 비밀번호는 읽지도 저장하지도 않습니다.

# ---------------------------------------------------------------- 정보 읽기
# 연결된 Wi-Fi 목록. Windows 11은 위치 서비스가 꺼져 있으면 이름을 알려 주지 않을 수 있습니다.
function Get-WifiLinks {
    return @(ConvertFrom-WlanText @(Read-NetshLines 'wlan show interfaces'))
}

function ConvertFrom-WlanText($lines) {
    $all = New-Object System.Collections.ArrayList; $cur = $null
    foreach ($l in $lines) {
        if ([string]$l -notmatch '^\s*(.+?)\s*:\s(.*)$') { continue }
        $k = $Matches[1].Trim(); $v = $Matches[2].Trim()
        if ($k -match '^(Name|이름)$') { $cur = @{ Name = $v; Mac = ''; Ssid = ''; Band = ''; Channel = 0; Signal = $null }; [void]$all.Add($cur); continue }
        if (-not $cur) { continue }
        if ($k -match '^(Physical address|물리적 주소|실제 주소)$') { $cur.Mac = $v.ToUpper().Replace(':', '-') }
        elseif ($k -eq 'SSID') { $cur.Ssid = $v }
        elseif ($k -match '^(Band|대역|밴드)$') { $cur.Band = $v }
        elseif ($k -match '^(Channel|채널)$' -and $v -match '^\d+') { $cur.Channel = [int]$Matches[0] }
        elseif ($k -match '^(Signal|신호)$' -and $v -match '^(\d+)') { $cur.Signal = [int]$Matches[1] }
    }
    foreach ($c in $all) {
        if (-not $c.Ssid -and $null -eq $c.Signal) { continue }      # 연결 안 됨
        if (-not $c.Band -and $c.Channel) { $c.Band = $(if ($c.Channel -le 14) { '2.4 GHz' } else { '5 GHz' }) }
        New-Obj $c
    }
}

function ConvertTo-IpNumber([string]$ip) { $n = [double]0; foreach ($x in $ip.Split('.')) { $n = $n * 256 + [int]$x }; return $n }
function Test-SameSubnet([string]$a, [string]$b, [string]$mask) {
    if (-not $mask) { return $false }
    $size = 4294967296 - (ConvertTo-IpNumber $mask)
    if ($size -le 0) { return $false }
    return ([math]::Floor((ConvertTo-IpNumber $a) / $size) -eq [math]::Floor((ConvertTo-IpNumber $b) / $size))
}

# 프린터로 가는 PC 쪽 연결 (유선/무선이 둘 다 있어도 실제로 쓰이는 쪽을 찾음). 데이터는 보내지 않습니다.
function Get-RouteToPrinter([string]$ip) {
    $src = ''
    $u = New-Object Net.Sockets.UdpClient
    try { $u.Connect($ip, 9); $src = [string]$u.Client.LocalEndPoint.Address } catch { } finally { $u.Close() }
    if (-not $src) { return $null }
    $wifi = @(Get-WifiLinks)
    foreach ($n in @(Get-NetworkInfo)) {
        $ips = @($n.IPs)
        for ($i = 0; $i -lt $ips.Count; $i++) {
            if ($ips[$i] -ne $src) { continue }
            $mac = ([string]$n.MAC).ToUpper().Replace(':', '-')
            $w = $wifi | Where-Object { $_.Mac -eq $mac } | Select-Object -First 1
            $isWifi = ($null -ne $w) -or ([string]$n.Adapter -match 'Wi-?Fi|Wireless|WLAN|802\.11|무선')
            return (New-Obj @{ Local = $src; Adapter = [string]$n.Adapter; Gateway = ([string]$n.Gateway).Split(',')[0].Trim(); Mask = [string]@($n.Masks)[$i]
                IsWifi = $isWifi; Wifi = $w; Same = (Test-SameSubnet $src $ip ([string]@($n.Masks)[$i])) })
        }
    }
    return $null
}

# 프린터가 무선인지 유선인지 (SNMP). 무선인데 "유선"이라고 알리는 기종이 있어 속도로도 봅니다: 유선은 10/100/1000M뿐.
function Get-PrinterLink([string]$ip) {
    $idx = ''
    $byIp = Get-SnmpColumn $ip '1.3.6.1.2.1.4.20.1.2'
    if ($byIp.ContainsKey($ip)) { $idx = [string]$byIp[$ip] }
    $type = Get-SnmpColumn $ip '1.3.6.1.2.1.2.2.1.3'
    if ($type.Count -eq 0) { return $null }
    $oper = Get-SnmpColumn $ip '1.3.6.1.2.1.2.2.1.8'
    if (-not $idx -or -not $type.ContainsKey($idx)) {
        $on = @($type.Keys | Where-Object { [int]$type[$_] -ne 24 -and [string]$oper[$_] -eq '1' })
        if ($on.Count -ne 1) { return $null }
        $idx = $on[0]
    }
    $o = "1.3.6.1.2.1.2.2.1"
    $v = Get-SnmpValues $ip @("$o.2.$idx", "$o.5.$idx")
    $name = ''; $speed = [double]0
    if ($v) { $name = [string]$v["$o.2.$idx"]; $speed = [double]$v["$o.5.$idx"] }
    return (ConvertTo-PrinterLink ([int]$type[$idx]) $name $speed)
}

function ConvertTo-PrinterLink([int]$type, [string]$name, [double]$bps) {
    $m = [math]::Round($bps / 1000000, 1)
    $kind = '유선'
    if ($type -eq 71 -or $name -match 'wlan|wi-?fi|wireless|802\.11|^ath\d|^ra\d') { $kind = '무선' }
    elseif ($m -gt 0 -and -not (@(10, 100, 1000, 2500, 5000, 10000) -contains $m)) { $kind = '무선' }
    New-Obj @{ Kind = $kind; Mbps = $m }
}

# 연속 확인: 손실률과 응답 시간. 첫 번째는 절전에서 깨어나는 시간이라 뺍니다.
function Measure-Link([string]$ip, [int]$count = 25) {
    $p = New-Object Net.NetworkInformation.Ping
    try { [void]$p.Send($ip, 1500) } catch { }
    $ok = New-Object System.Collections.ArrayList; $sent = 0
    for ($i = 0; $i -lt $count; $i++) {
        $sent++
        try { $x = $p.Send($ip, 1000); if ($x.Status -eq 'Success') { [void]$ok.Add([double]$x.RoundtripTime) } } catch { }
        if ($sent -eq 5 -and $ok.Count -eq 0) { break }        # 아예 응답이 없으면 그만
        Start-Sleep -Milliseconds 80
    }
    $avg = 0; $max = 0
    if ($ok.Count) { $s = $ok | Measure-Object -Average -Maximum; $avg = [int]$s.Average; $max = [int]$s.Maximum }
    $loss = [int][math]::Round(($sent - $ok.Count) / $sent * 100)
    $lv = if ($ok.Count -eq 0 -or $loss -ge 15) { 'bad' } elseif ($loss -ge 4 -or $avg -ge 100) { 'warn' } else { 'ok' }
    New-Obj @{ Alive = ($ok.Count -gt 0); Loss = $loss; Avg = $avg; Max = $max; Level = $lv }
}

# 이 PC에서 만든 설치 기록 카드 중 같은 프린터의 마지막 기록 (시리얼·MAC으로 찾는 데 씀)
function Get-PrinterRecord([string]$name) {
    $c = Get-CustomerInfo
    $co = if ($c) { ([string]$c.Company).Trim() } else { '' }
    $rs = @(Get-InstallRecords | Where-Object { $_.Name -eq $name -and $_.Pc -eq $env:COMPUTERNAME -and ($_.Serial -or $_.Mac) -and (-not $co -or -not $_.Company -or ([string]$_.Company).Trim() -eq $co) })
    if ($rs.Count) { return $rs[$rs.Count - 1] }
    return $null
}

# ---------------------------------------------------------------- 1. 연결 상태 점검
function Get-WifiPrinterFindings([string]$name, [string]$ip) {
    $f = New-Object System.Collections.ArrayList
    $p = Get-PrinterWmi $name
    $port = [string]$p.PortName; $drv = [string]$p.DriverName
    $route = Get-RouteToPrinter $ip
    $relink = { param($n) return (Invoke-WifiRelink $n) }

    # PC 쪽 연결
    $net = ''
    if (-not $route) { [void]$f.Add((New-Finding 'bad' "이 PC에서 프린터($ip)로 가는 네트워크가 없습니다 - PC의 Wi-Fi나 랜선이 연결됐는지 확인하세요")) }
    else {
        if ($route.IsWifi) {
            $net = if ($route.Wifi -and $route.Wifi.Ssid) { "Wi-Fi '$($route.Wifi.Ssid)'" } else { 'Wi-Fi' }
            $band = if ($route.Wifi -and $route.Wifi.Band) { ", $($route.Wifi.Band)" } else { '' }
            $sig = if ($route.Wifi -and $null -ne $route.Wifi.Signal) { ", 신호 $($route.Wifi.Signal)%" } else { '' }
            $weak = ($route.Wifi -and $null -ne $route.Wifi.Signal -and $route.Wifi.Signal -lt 40)
            [void]$f.Add((New-Finding $(if ($weak) { 'warn' } else { 'ok' }) "PC 연결: $net$band$sig$(if ($weak) { ' - PC 쪽 신호가 약합니다' })"))
            if ($route.Wifi -and $route.Wifi.Ssid -like 'DIRECT-*') { [void]$f.Add((New-Finding 'warn' '프린터에 직접 연결(Wi-Fi Direct)된 상태입니다 - 인터넷이 안 되거나 자주 끊기므로 공유기를 거쳐 연결하세요')) }
        } else { $net = '유선 네트워크'; [void]$f.Add((New-Finding 'ok' "PC 연결: 유선 ($($route.Local))")) }
        if ($route.Same) {
            [void]$f.Add((New-Finding 'ok' "PC와 프린터가 같은 네트워크에 있음 (PC $($route.Local), 프린터 $ip)"))
            $others = @(Get-NetworkInfo | Where-Object { $_.Gateway -and $_.Adapter -notmatch $VirtualNicPattern -and -not (@($_.IPs) -contains $route.Local) })
            if ($others.Count) { [void]$f.Add((New-Finding 'warn' "PC가 네트워크 2곳에 연결되어 있고, 프린터는 $net 쪽에 있습니다 - 이 연결을 끄거나 바꾸면 인쇄가 안 됩니다 (고객에게 알려 주세요)")) }
        } else { [void]$f.Add((New-Finding 'bad' "PC($($route.Local))와 프린터($ip)가 서로 다른 네트워크입니다 - PC와 프린터를 같은 공유기의 같은 Wi-Fi에 연결하세요 (손님용 Wi-Fi는 안 됨)")) }
    }

    # IP 충돌: 두 기기가 같은 IP에 답하는지
    if ($route -and $route.Same) {
        $use = Test-IpUse $ip $route 5
        if ($use.State -eq 'conflict') { [void]$f.Add((New-Finding 'bad' "IP 충돌: 프린터 IP($ip)를 두 기기가 같이 쓰고 있습니다 (MAC $($use.Macs -join ', ')) - 프린터에 빈 IP를 주세요 (메뉴 4-15)")) }
    }

    # 응답과 안정성: 공유기와 비교하면 어느 쪽이 문제인지 알 수 있습니다.
    Write-Host '  연결 안정성을 재는 중 (약 10초)...' -ForegroundColor DarkGray
    $m = Measure-Link $ip
    $link = $null
    if (-not $m.Alive) {
        $open = Find-OpenPorts @($ip) @(9100, 515, 631) 1500 10
        if ($open.ContainsKey($ip)) { [void]$f.Add((New-Finding 'ok' "프린터 응답함 (ping은 막혀 있지만 인쇄 포트가 열려 있음 - 안정성은 잴 수 없음)")); $m.Alive = $true }
        else { [void]$f.Add((New-Finding 'bad' "프린터($ip)가 응답하지 않습니다 - 전원이 꺼졌거나, Wi-Fi가 끊겼거나, IP가 바뀌었습니다" '네트워크에서 이 프린터를 찾아 다시 연결 (30초)' $relink $name)) }
    } else {
        $txt = "프린터 응답: 손실 $($m.Loss)%, 평균 $($m.Avg)ms, 최대 $($m.Max)ms"
        if ($m.Level -eq 'ok') { [void]$f.Add((New-Finding 'ok' "$txt - 안정적")) }
        else {
            $why = '프린터 쪽 Wi-Fi가 약합니다. 프린터를 공유기 가까이 옮기거나, 사이의 금속·벽·전자레인지를 피하세요'
            if ($route -and $route.Gateway -and $route.Gateway -ne $ip) {
                $g = Measure-Link $route.Gateway 15
                if ($g.Alive -and $g.Level -ne 'ok') { $why = "공유기 응답도 불안정합니다 (손실 $($g.Loss)%, 평균 $($g.Avg)ms). PC 쪽 신호나 공유기를 먼저 확인하세요" }
            }
            [void]$f.Add((New-Finding $m.Level "$txt - $why"))
        }
    }

    # 프린터 쪽 연결
    if ($m.Alive) {
        $link = Get-PrinterLink $ip
        if (-not $link) { [void]$f.Add((New-Finding 'ok' '프린터가 유선인지 무선인지는 알려 주지 않는 기종입니다')) }
        elseif ($link.Kind -eq '무선') {
            $slow = ($link.Mbps -gt 0 -and $link.Mbps -lt 12)
            $sp = if ($link.Mbps -gt 0) { ", 연결 속도 $($link.Mbps)Mbps" } else { '' }
            [void]$f.Add((New-Finding $(if ($slow) { 'warn' } else { 'ok' }) "프린터 연결: Wi-Fi$sp$(if ($slow) { ' - 신호가 약할 수 있습니다. 공유기와 가깝게 두세요' })"))
        } else { [void]$f.Add((New-Finding 'ok' "프린터 연결: 유선 랜으로 보임$(if ($link.Mbps -gt 0) { " ($($link.Mbps)Mbps)" })")) }
    }

    # 연결 방식
    if ($port -like 'WSD*') {
        if (Test-ClassDriver $drv) { [void]$f.Add((New-Finding 'warn' "WSD 연결 + Windows 범용 드라이버입니다 - 자주 끊기면 제조사 드라이버를 받아 4-4에서 IP($ip)로 새로 설치하세요")) }
        elseif ($m.Alive) {
            $fix = { param($a) return (Switch-PrinterToIp $a.Name $a.Ip $false) }
            [void]$f.Add((New-Finding 'warn' 'WSD 방식으로 연결되어 있습니다 - Wi-Fi 프린터에서 자주 끊기는 방식입니다' "IP($ip) 연결로 바꾸기" $fix (New-Obj @{ Name = $name; Ip = $ip })))
        }
    }
    return @($f)
}

function Invoke-WifiPrinterCheck {
    $name = Select-InstalledPrinter '  점검할 프린터 번호 (엔터 = 취소)'
    if (-not $name) { Write-Host '  취소했습니다.'; return }
    $ip = Resolve-PrinterIp $name
    if (-not $ip) { return }
    Write-Host ''
    Write-Host "  '$name' ($ip) 확인 중..." -ForegroundColor Cyan
    $f = @(Get-WifiPrinterFindings $name $ip)
    Write-Host ''
    Write-Findings $f
    Write-Host "  [참고] 공유기가 프린터 IP($ip)를 바꾸면 인쇄가 끊길 수 있습니다. 아직 고정하지 않았다면 이 메뉴의 3번을 보세요." -ForegroundColor DarkGray
    if (-not (Get-PrinterRecord $name)) { Write-Host '  [참고] 설치 기록 카드(4-8)를 만들어 두면 IP가 바뀌어도 시리얼 번호로 정확히 찾습니다.' -ForegroundColor DarkGray }
    $bad = @($f | Where-Object { $_.Level -eq 'bad' }).Count
    Write-WorkLog "Wi-Fi 프린터 점검: $name ($ip) - 문제 $bad, 주의 $(@($f | Where-Object { $_.Level -eq 'warn' }).Count)"
    foreach ($x in @($f | Where-Object { $_.Fix })) {
        Write-Host ''
        if (-not (Test-Admin)) { Write-Host '  관리자 권한이 없어 고칠 수 없습니다.' -ForegroundColor Red; return }
        if (-not (Test-Yes (Read-Host "  → $($x.FixLabel)? (Y/N)"))) { continue }
        try { $r = & $x.Fix $x.Arg; if (@($r) -contains $false) { Write-Host '  하지 않았습니다.' -ForegroundColor DarkGray } }
        catch { Write-Host "  [실패] $($_.Exception.Message)" -ForegroundColor Red }
    }
}

function Resolve-PrinterIp([string]$name) {
    $p = Get-PrinterWmi $name
    $ip = Get-PrinterIp $name
    if (-not $ip -and $p) { $ip = Get-WsdPrinterIp ([string]$p.PortName) }
    if ($ip) { return $ip }
    if ($p -and [string]$p.PortName -match '^(USB|DOT4)') { Write-Host '  USB로 연결된 프린터입니다. Wi-Fi로 쓰려면 프린터를 Wi-Fi에 연결한 뒤 4-4에서 IP로 새로 설치하세요.' -ForegroundColor Yellow; return $null }
    Write-Host '  프린터 IP를 알아내지 못했습니다.' -ForegroundColor Yellow
    return (Read-PrinterIp)
}

# ---------------------------------------------------------------- 2. IP가 바뀐 프린터 다시 연결
# 시리얼 > MAC > 모델 순으로 같은 프린터를 찾습니다. 반환: 연결했으면 $true
function Invoke-WifiRelink([string]$name) {
    $p = Get-PrinterWmi $name
    if (-not $p) { Write-Host "  '$name' 프린터를 찾지 못했습니다." -ForegroundColor Red; return $false }
    $drv = [string]$p.DriverName
    $old = Get-PrinterIp $name
    $rec = Get-PrinterRecord $name
    $found = @(Find-NetworkPrinters)
    if ($found.Count -eq 0) { Write-WifiNotFound; return $false }
    $hit = $null; $how = ''
    if ($rec) {
        if ($rec.Serial) { $hit = $found | Where-Object { $_.Serial -and $_.Serial -eq $rec.Serial } | Select-Object -First 1; $how = "시리얼 $($rec.Serial) 일치" }
        if (-not $hit -and $rec.Mac) { foreach ($x in $found) { if ((Get-MacFromArp $x.IP) -eq $rec.Mac) { $hit = $x; $how = "MAC $($rec.Mac) 일치"; break } } }
    }
    if (-not $hit) {
        $same = @($found | Where-Object { (Test-ModelMatch ([string]$_.Model) $name) -or (Test-ModelMatch ([string]$_.Model) $drv) })
        if ($same.Count -eq 1) { $hit = $same[0]; $how = '모델 이름이 같음 (시리얼 기록 없음 - 맞는 프린터인지 확인하세요)' }
        else {
            $list = if ($same.Count) { $same } else { $found }
            Write-Host "  어느 프린터인지 정확히 알 수 없습니다. 프린터 화면이나 네트워크 설정 인쇄물의 IP와 비교해 고르세요." -ForegroundColor Yellow
            $label = Select-FromList @($list | ForEach-Object { "$($_.IP)  $($_.Model)  시리얼 $($_.Serial)" }) '  연결할 번호 (엔터 = 취소)'
            if ($label) { $hit = $list | Where-Object { $label.StartsWith($_.IP + ' ') } | Select-Object -First 1; $how = '직접 고름' }
        }
    }
    if (-not $hit) { return $false }
    Write-Host "  찾았습니다: $($hit.IP)  $($hit.Model)  - $how" -ForegroundColor Green
    if ($old -eq $hit.IP) { Write-Host '  IP는 그대로입니다. 다시 연결할 필요가 없습니다. 인쇄가 안 되면 4-1(자동 진단)을 하세요.' -ForegroundColor Green; return $false }
    if (-not $old -and [string]$p.PortName -like 'WSD*' -and (Test-ClassDriver $drv)) {
        Write-Host "  WSD + Windows 범용 드라이버라서 IP가 바뀌어도 보통 스스로 다시 찾습니다. 계속 안 되면 제조사 드라이버로 4-4에서 $($hit.IP)에 새로 설치하세요." -ForegroundColor Yellow
        return $false
    }
    if (-not (Test-Yes (Read-Host "  '$name'을(를) $(if ($old) { "$old → " })$($hit.IP)로 연결할까요? (Y/N)"))) { return $false }
    return (Switch-PrinterToIp $name $hit.IP ((-not $hit.Raw) -and $hit.Lpr))
}

function Write-WifiNotFound {
    Write-Host '  네트워크에서 프린터를 찾지 못했습니다. 차례로 확인하세요.' -ForegroundColor Yellow
    Write-Host '   1) 프린터 전원과 Wi-Fi 표시등(깜빡이면 연결 안 됨)'
    Write-Host '   2) PC와 프린터가 같은 공유기에 있는지 (손님용 Wi-Fi, 다른 층 공유기는 안 됨)'
    Write-Host '   3) 공유기나 Wi-Fi 비밀번호를 바꿨다면 이 메뉴의 4번'
    Write-Host '   4) 그래도 안 되면 공유기 설정의 "무선 격리(AP Isolation)"가 켜져 있는지'
}

function Invoke-WifiRelinkMenu {
    if (-not (Test-Admin)) { Write-Host '  관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    $name = Select-InstalledPrinter '  다시 연결할 프린터 번호 (엔터 = 취소)'
    if (-not $name) { Write-Host '  취소했습니다.'; return }
    [void](Invoke-WifiRelink $name)
}

# ---------------------------------------------------------------- 3. IP 고정 안내
function Show-IpFixGuide {
    $name = Select-InstalledPrinter '  IP를 고정할 프린터 번호 (엔터 = 취소)'
    if (-not $name) { Write-Host '  취소했습니다.'; return }
    $ip = Resolve-PrinterIp $name
    if (-not $ip) { return }
    $route = Get-RouteToPrinter $ip
    $mac = Get-MacFromArp $ip
    $gw = if ($route -and $route.Same) { $route.Gateway } else { '' }
    Write-Host ''
    Write-Host '  [적을 값]' -ForegroundColor White
    Write-Host "   프린터 IP       $ip"
    Write-Host "   프린터 MAC 주소 $(if ($mac) { $mac } else { '(읽지 못함 - 프린터의 네트워크 설정 화면에서 확인)' })"
    if ($gw) { Write-Host "   공유기 주소     $gw"; Write-Host "   서브넷 마스크   $($route.Mask)" }
    Write-Host ''
    Write-Host '  [방법 1 - 권장] 공유기에서 예약' -ForegroundColor White
    Write-Host '   공유기 관리 페이지 → DHCP 서버(또는 내부 네트워크) → "수동 할당 / 고정 할당 / IP 예약"'
    Write-Host '   → 위 MAC 주소에 위 IP를 넣고 저장. 공유기 비밀번호는 고객에게 직접 입력해 달라고 하세요.'
    Write-Host '  [방법 2] 프린터에서 고정' -ForegroundColor White
    Write-Host '   프린터 화면이나 웹 관리 페이지 → 네트워크 → Wi-Fi → IPv4 → 수동'
    Write-Host '   → 다른 기기와 겹치지 않는 IP를 써야 하며(빈 IP 찾기: 4-15), 공유기를 바꾸면 다시 설정해야 합니다.'
    Write-Host ''
    Write-Host "   1. 공유기 관리 페이지 열기$(if ($gw) { " (http://$gw)" } else { ' (주소를 몰라 열 수 없음)' })"
    Write-Host "   2. 프린터 웹 관리 페이지 열기 (http://$ip)"
    $a = ([string](Read-Host '  번호 (엔터 = 닫기)')).Trim()
    if ($a -eq '1' -and $gw) { Start-Process "http://$gw/" } elseif ($a -eq '2') { Open-PrinterWebPage $ip $name }
}

# ---------------------------------------------------------------- 4. 공유기·비밀번호를 바꿨을 때
function Invoke-WifiReconnect {
    if (-not (Test-Admin)) { Write-Host '  관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    $name = Select-InstalledPrinter '  다시 연결할 프린터 번호 (엔터 = 취소)'
    if (-not $name) { Write-Host '  취소했습니다.'; return }
    $w = @(Get-WifiLinks) | Select-Object -First 1
    Write-Host ''
    Write-Host '  [1단계] PC가 쓰는 Wi-Fi 확인' -ForegroundColor White
    if ($w) {
        Write-Host "   지금 PC의 Wi-Fi: $(if ($w.Ssid) { $w.Ssid } else { '(이름을 읽지 못함)' })  $($w.Band)"
        if ($w.Band -match '^(5|6)') { Write-Host '   PC는 5GHz/6GHz에 연결되어 있습니다. 많은 프린터는 2.4GHz만 되므로, 프린터에는 같은 공유기의 2.4GHz 이름을 고르세요.' -ForegroundColor Yellow }
    } else { Write-Host '   PC는 Wi-Fi를 쓰지 않습니다. 프린터는 이 PC와 같은 공유기의 Wi-Fi에 연결하세요.' }
    Write-Host ''
    Write-Host '  [2단계] 프린터를 새 Wi-Fi에 연결 (프린터에서 직접)' -ForegroundColor White
    Write-Host '   화면이 있는 기종: 설정(메뉴) → 네트워크/무선 LAN → 무선 설정 마법사 → Wi-Fi 이름 → 비밀번호'
    Write-Host '   화면이 없는 기종: 공유기의 WPS 버튼을 누르고 2분 안에 프린터의 Wi-Fi(WPS) 버튼을 길게 누르기'
    Write-Host '                     안 되면 휴대폰의 제조사 앱 (Canon PRINT, HP Smart, Epson Smart Panel, Brother Mobile Connect 등)'
    Write-Host '   * 비밀번호는 고객에게 직접 입력해 달라고 하세요. 대소문자와 특수문자를 자주 틀립니다.' -ForegroundColor DarkGray
    Write-Host '   * WPA3 전용이거나 이름 숨김(SSID 숨김)인 공유기는 옛 프린터가 못 붙습니다. WPA2 또는 WPA2/WPA3 혼합으로 맞추세요.' -ForegroundColor DarkGray
    Write-Host ''
    if (([string](Read-Host '  [3단계] 프린터가 Wi-Fi에 연결됐으면 Y → 찾아서 다시 연결 (엔터 = 나중에)')) -notmatch '^\s*[Yyㅛ예네]') { Write-Host '  연결한 뒤 이 메뉴의 2번을 하면 됩니다.'; return }
    if (Invoke-WifiRelink $name) { Write-Host '  공유기가 바뀌었으니 IP 고정(3번)도 다시 하세요.' -ForegroundColor Yellow }
}

function Invoke-WifiPrinterMenu {
    while ($true) {
        Write-Host ''
        Write-Host '  ===== Wi-Fi 프린터 관리 =====' -ForegroundColor White
        Write-Host '   1. 연결 상태 점검 (신호·끊김·같은 네트워크인지)'
        Write-Host '   2. IP가 바뀐 프린터 다시 연결'
        Write-Host '   3. 프린터 IP 고정하기 안내'
        Write-Host '   4. 공유기나 Wi-Fi 비밀번호를 바꿨을 때'
        Write-Host '   0. 돌아가기' -ForegroundColor DarkGray
        $a = ([string](Read-Host '  번호')).Trim()
        switch ($a) {
            '1' { Invoke-WifiPrinterCheck }
            '2' { Invoke-WifiRelinkMenu }
            '3' { Show-IpFixGuide }
            '4' { Invoke-WifiReconnect }
            default { return }
        }
    }
}