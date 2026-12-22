# IP 충돌 확인: 프린터 IP를 두 기기가 같이 쓰는지, 넣으려는 IP가 비어 있는지 보고 빈 IP를 추천합니다. (PowerShell 2.0 호환)
# ping을 막아 둔 기기도 ARP(IP → MAC 주소 묻기)에는 답하므로 ARP로 확인합니다. 같은 네트워크 안에서만 됩니다.
# PC·공유기·프린터의 설정은 바꾸지 않습니다 (이 PC가 잠시 기억한 MAC 주소만 지우고 다시 묻습니다).

# IP → MAC. $static에는 직접 고정해 둔 항목이 들어갑니다 (지우면 안 됨).
function ConvertFrom-ArpText($lines, [hashtable]$static = @{}) {
    $t = @{}
    foreach ($l in @($lines)) {
        if ([string]$l -notmatch '^\s*(\d+\.\d+\.\d+\.\d+)\s+([0-9A-Fa-f]{2}(?:[-:][0-9A-Fa-f]{2}){5})\s*(\S*)') { continue }
        $ip = $Matches[1]; $mac = $Matches[2].ToUpper().Replace(':', '-'); $kind = $Matches[3]
        if ($mac -eq 'FF-FF-FF-FF-FF-FF' -or $mac -eq '00-00-00-00-00-00' -or $mac -like '01-00-5E*') { continue }
        $t[$ip] = $mac
        if ($kind -match '^(static|정적)') { $static[$ip] = $true }
    }
    return $t
}
function Get-ArpTable([string]$local, [hashtable]$static = @{}) { return (ConvertFrom-ArpText @(& arp.exe -a -N $local 2>$null) $static) }
function Clear-ArpEntry([string]$ip, [string]$local) { & arp.exe -d $ip $local 2>&1 | Out-Null }

# 1바이트를 보내면 Windows가 먼저 "이 IP 누구?"(ARP)를 묻습니다.
function Send-ArpProbe([string[]]$ips, [string]$local) {
    $u = $null
    try {
        $u = New-Object Net.Sockets.UdpClient (New-Object Net.IPEndPoint ([Net.IPAddress]::Parse($local)), 0)
        $b = [byte[]](0)
        foreach ($ip in $ips) { try { [void]$u.Send($b, 1, $ip, 9) } catch { } }
    } catch { } finally { if ($u) { $u.Close() } }
}

# 한 IP에 여러 번 물어 답한 MAC을 모두 모읍니다. 2개 이상이면 두 기기가 같은 IP를 쓰는 것입니다.
function Get-IpOwners([string]$ip, [string]$local, [int]$rounds = 6) {
    $macs = New-Object System.Collections.ArrayList; $static = @{}; $miss = 0
    [void](Get-ArpTable $local $static)
    $fixed = $static.ContainsKey($ip)
    for ($i = 0; $i -lt $rounds; $i++) {
        if (-not $fixed) { Clear-ArpEntry $ip $local }
        Send-ArpProbe @($ip) $local
        $got = $false
        for ($k = 0; $k -lt 10; $k++) {
            Start-Sleep -Milliseconds 120
            $m = (Get-ArpTable $local)[$ip]
            if ($m) {
                if (-not $macs.Contains($m)) { [void]$macs.Add($m) }
                if ($got) { break }      # 늦게 온 두 번째 답도 보려고 한 번 더 읽음
                $got = $true
            }
        }
        if (-not $got) { $miss++; if ($miss -ge 3 -and $macs.Count -eq 0) { break } }
        if ($macs.Count -ge 2) { break }
    }
    New-Obj @{ Macs = @($macs); Static = $fixed }
}

function Test-IpText([string]$ip) {
    if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { return $false }
    foreach ($x in $ip.Split('.')) { if ([int]$x -gt 255) { return $false } }
    return $true
}
function ConvertFrom-IpNumber([double]$n) {
    $p = @(); for ($i = 0; $i -lt 4; $i++) { $q = [math]::Floor($n / 256); $p = @([string][int]($n - $q * 256)) + $p; $n = $q }
    return ($p -join '.')
}

# 어떤 기기인지 짐작 (확실하지 않으므로 "보임"으로 표시)
function Get-DeviceHint([string]$ip, [string]$mac) {
    $o = Find-OpenPorts @($ip) @(9100, 515, 631, 445, 80) 900 20
    $p = if ($o.ContainsKey($ip)) { @($o[$ip]) } else { @() }
    if ($p -contains 9100 -or $p -contains 515 -or $p -contains 631) {
        $s = Get-PrinterSnmpInfo $ip
        return $(if ($s -and $s.Model) { "프린터: $($s.Model)" } else { '프린터로 보임' })
    }
    if ($p -contains 445) { return 'PC나 파일 서버로 보임' }
    if ($mac -match '^.[26AE]') { return '휴대폰이나 노트북으로 보임' }
    if ($p -contains 80) { return '설정 화면이 있는 기기 (CCTV, 공유기 등)' }
    return '종류를 알 수 없는 기기'
}

# State: free 비어 있음 / used 한 기기가 사용 / conflict 두 기기 이상 / self 이 PC / gateway 공유기 / edge 쓸 수 없는 주소 / other 다른 네트워크
function Test-IpUse([string]$ip, $route = $null, [int]$rounds = 6) {
    if (-not $route) { $route = Get-RouteToPrinter $ip }
    $o = @{ Ip = $ip; State = 'other'; Macs = @(); Route = $route }
    if ($route -and @(Get-NetworkInfo | ForEach-Object { $_.IPs }) -contains $ip) { $o.State = 'self'; return (New-Obj $o) }
    if (-not $route -or -not $route.Same) { return (New-Obj $o) }
    $size = 4294967296 - (ConvertTo-IpNumber $route.Mask)
    $host1 = (ConvertTo-IpNumber $ip) % $size
    if ($size -gt 2 -and ($host1 -eq 0 -or $host1 -eq ($size - 1))) { $o.State = 'edge'; return (New-Obj $o) }
    $w = Get-IpOwners $ip $route.Local $rounds
    $o.Macs = @($w.Macs)
    if ($o.Macs.Count -ge 2) { $o.State = 'conflict' }
    elseif ($ip -eq $route.Gateway) { $o.State = 'gateway' }
    elseif ($o.Macs.Count -eq 1 -or (Test-Ping $ip 1000)) { $o.State = 'used' }
    else { $o.State = 'free' }
    New-Obj $o
}

# 이 PC가 스스로 알아챈 충돌 (Windows 기록, 최근 7일)
function Get-PcIpConflicts([int]$days = 7) {
    try { return @(Get-EventLog -LogName System -Source Tcpip -After (Get-Date).AddDays(-$days) -ErrorAction Stop | Where-Object { @(4198, 4199) -contains ($_.InstanceId -band 0xFFFF) }) }
    catch { return @() }      # 기록이 하나도 없어도 오류로 옴
}

# ---------------------------------------------------------------- 빈 IP 추천
function Get-ScanNetworks {
    foreach ($n in @(Get-NetworkInfo | Where-Object { $_.Gateway -and $_.Adapter -notmatch $VirtualNicPattern })) {
        $gw = ([string]$n.Gateway).Split(',')[0].Trim(); $ips = @($n.IPs)
        for ($i = 0; $i -lt $ips.Count; $i++) {
            $mask = [string]@($n.Masks)[$i]
            if ($ips[$i] -notlike '169.254.*' -and (Test-IpText $gw) -and (Test-SameSubnet $ips[$i] $gw $mask)) { New-Obj @{ Local = $ips[$i]; Gateway = $gw; Mask = $mask; Adapter = $n.Adapter; Same = $true } }
        }
    }
}

# 확인할 주소. 큰 네트워크는 공유기가 있는 쪽 254개만 봅니다.
function Get-HostRange($net) {
    $size = 4294967296 - (ConvertTo-IpNumber $net.Mask)
    if ($size -gt 256) { $size = 256 }
    if ($size -lt 4) { return @() }
    $base = [math]::Floor((ConvertTo-IpNumber $net.Gateway) / $size) * $size
    return @(for ($i = 1; $i -lt ($size - 1); $i++) { ConvertFrom-IpNumber ($base + $i) })
}

# 지금 꺼져 있어도 누군가 쓰기로 되어 있는 IP: 이 PC의 프린터 포트, 같은 고객사의 설치 기록
function Get-ReservedIps {
    $h = @{}
    $m = Get-PrinterPortMap
    foreach ($k in @($m.Keys)) { if (Test-IpText ([string]$m[$k])) { $h[[string]$m[$k]] = '이 PC의 프린터 포트' } }
    $c = Get-CustomerInfo
    if ($c -and $c.Company) {
        foreach ($x in @(Get-InstallRecords)) { if (([string]$x.Company).Trim() -eq ([string]$c.Company).Trim() -and (Test-IpText ([string]$x.Ip))) { $h[[string]$x.Ip] = "설치 기록: $($x.Name)" } }
    }
    return $h
}

function Find-FreeIps($net, [int]$want = 3) {
    $all = @(Get-HostRange $net); $seen = @{}
    Write-Host "  사용 중인 IP를 확인하는 중 (약 10초)..." -ForegroundColor DarkGray
    for ($i = 0; $i -lt 3; $i++) {      # 절전 중인 기기는 늦게 답하므로 세 번
        $rest = @($all | Where-Object { -not $seen.ContainsKey($_) })
        if ($rest.Count) { Send-ArpProbe $rest $net.Local }
        Start-Sleep -Milliseconds 2500
        $t = Get-ArpTable $net.Local
        foreach ($ip in @($t.Keys)) { $seen[$ip] = $t[$ip] }
    }
    $seen[$net.Local] = '이 PC'
    $res = Get-ReservedIps
    # 공유기는 보통 앞 번호부터 나눠 주므로 뒤쪽(250 이하)부터 고릅니다.
    $back = @($all); [array]::Reverse($back)
    $free = New-Object System.Collections.ArrayList
    foreach ($ip in $back) {
        if ($free.Count -ge $want) { break }
        if ([int]$ip.Split('.')[3] -gt 250 -or $ip -eq $net.Gateway -or $seen.ContainsKey($ip) -or $res.ContainsKey($ip)) { continue }
        if (Test-Ping $ip 500) { $seen[$ip] = ''; continue }
        [void]$free.Add($ip)
    }
    $used = @($all | Where-Object { $seen.ContainsKey($_) })
    # 한 기기가 거의 모든 주소에 대신 답하는 네트워크(프록시 ARP)는 구분할 수 없음
    $proxy = $false
    foreach ($g in @($used | Where-Object { $seen[$_] -like '*-*' } | Group-Object { $seen[$_] })) { if ($g.Count -gt ($all.Count * 0.6)) { $proxy = $true } }
    New-Obj @{ Free = @($free); Used = $used.Count; Total = $all.Count; Proxy = $proxy; Reserved = @($res.Keys | Where-Object { $all -contains $_ -and -not $seen.ContainsKey($_) }) }
}

# ---------------------------------------------------------------- 화면
function Write-IpUse($u, [bool]$isPrinter = $false) {
    switch ($u.State) {
        'conflict' {
            Write-Host "  [문제] $($u.Ip) 를 두 기기가 같이 쓰고 있습니다 (IP 충돌)" -ForegroundColor Red
            foreach ($m in $u.Macs) { Write-Host "     - MAC $m" -ForegroundColor Red }
            Write-Host '     인쇄가 되다 안 되다 하는 원인입니다. 프린터의 MAC을 프린터 화면(네트워크 정보)에서 확인하고,' -ForegroundColor Yellow
            Write-Host '     프린터에 비어 있는 IP를 새로 주세요 (이 메뉴의 3번).' -ForegroundColor Yellow
        }
        'used' {
            $m = if ($u.Macs.Count) { $u.Macs[0] } else { '알 수 없음' }
            if ($isPrinter) { Write-Host "  [정상] $($u.Ip) 에는 한 기기만 응답했습니다 (MAC $m)" -ForegroundColor Green }
            else { Write-Host "  [사용 중] $($u.Ip) 는 다른 기기가 쓰고 있습니다 - $(Get-DeviceHint $u.Ip $m) (MAC $m)" -ForegroundColor Yellow }
        }
        'free'    { if ($isPrinter) { Write-Host "  [확인 못 함] $($u.Ip) 에서 응답이 없습니다. 프린터를 켜고 다시 확인하세요." -ForegroundColor Yellow } else { Write-Host "  [비어 있음] $($u.Ip) 는 지금 응답하는 기기가 없습니다" -ForegroundColor Green; $w = (Get-ReservedIps)[$u.Ip]; if ($w) { Write-Host "     단, 꺼져 있는 기기의 주소일 수 있습니다 ($w)" -ForegroundColor Yellow } } }
        'self'    { Write-Host "  [사용 중] $($u.Ip) 는 이 PC의 주소입니다" -ForegroundColor Yellow }
        'gateway' { Write-Host "  [사용 불가] $($u.Ip) 는 공유기 주소입니다" -ForegroundColor Red }
        'edge'    { Write-Host "  [사용 불가] $($u.Ip) 는 기기에 줄 수 없는 주소입니다" -ForegroundColor Red }
        default   { Write-Host "  [확인 못 함] $($u.Ip) 는 이 PC와 다른 네트워크라서 확인할 수 없습니다" -ForegroundColor Yellow }
    }
}
$IpStateText = @{ conflict = '충돌'; used = '사용 중'; free = '응답 없음'; self = '이 PC'; gateway = '공유기'; edge = '사용 불가'; other = '다른 네트워크' }

function Invoke-IpConflictPrinters {
    $n = 0; $bad = 0
    foreach ($p in @(Get-PrinterData | Where-Object { $_.Type -like '네트워크*' })) {
        $ip = [string]$p.Address
        if (-not $ip) { $ip = [string](Get-WsdPrinterIp ([string]$p.Port)) }
        Write-Host ''
        Write-Host "  $($p.Name)" -ForegroundColor White
        if (-not (Test-IpText $ip)) { Write-Host '  [확인 못 함] 프린터 IP를 찾지 못했습니다' -ForegroundColor Yellow; continue }
        $u = Test-IpUse $ip $null 10
        Write-IpUse $u $true
        $n++; if ($u.State -eq 'conflict') { $bad++ }
        Write-WorkLog "IP 충돌 확인: $($p.Name) $ip - $(if ($u.State -eq 'used') { '충돌 없음' } else { $IpStateText[$u.State] })"
    }
    if (-not $n) { Write-Host '  확인할 네트워크 프린터가 없습니다. 2번에서 IP를 직접 넣어 보세요.' -ForegroundColor Yellow }
    elseif (-not $bad) { Write-Host ''; Write-Host '  지금 켜져 있는 기기 중에서만 확인한 결과입니다. 가끔 생기는 문제라면 그때 다시 확인하세요.' -ForegroundColor DarkGray }
    $ev = @(Get-PcIpConflicts)
    if ($ev.Count) { Write-Host "  [문제] 이 PC의 IP도 최근 7일 동안 다른 기기와 $($ev.Count)번 충돌했습니다 (마지막 $($ev[0].TimeGenerated.ToString('M/d HH:mm')))" -ForegroundColor Red }
}

function Invoke-IpCheckOne {
    $ip = ([string](Read-Host '  확인할 IP (엔터 = 취소)')).Trim()
    if (-not $ip) { return }
    if (-not (Test-IpText $ip)) { Write-Host '  IP 형식이 아닙니다 (예: 192.168.0.200)' -ForegroundColor Red; return }
    Write-Host '  확인 중...' -ForegroundColor DarkGray
    $u = Test-IpUse $ip $null 8
    Write-IpUse $u
    if ($u.State -eq 'free') { Write-Host '  꺼져 있는 기기는 알 수 없으니, 공유기에서 이 주소를 예약해 두는 것이 안전합니다.' -ForegroundColor DarkGray }
    Write-WorkLog "IP 충돌 확인: $ip - $($IpStateText[$u.State])"
}

function Invoke-FreeIpFinder {
    $nets = @(Get-ScanNetworks)
    if (-not $nets.Count) { Write-Host '  연결된 네트워크가 없습니다.' -ForegroundColor Red; return }
    $net = $nets[0]
    if ($nets.Count -gt 1) {
        Write-Host '  이 PC는 네트워크 여러 곳에 연결되어 있습니다. 프린터가 있는 쪽을 고르세요.' -ForegroundColor White
        for ($i = 0; $i -lt $nets.Count; $i++) { Write-Host "   $($i + 1). $($nets[$i].Local) (공유기 $($nets[$i].Gateway)) $($nets[$i].Adapter)" }
        $a = ([string](Read-Host '  번호 (엔터 = 취소)')).Trim()
        if ($a -notmatch '^\d{1,2}$' -or [int]$a -lt 1 -or [int]$a -gt $nets.Count) { Write-Host '  취소했습니다.'; return }
        $net = $nets[[int]$a - 1]
    }
    $f = Find-FreeIps $net
    Write-Host "  주소 $($f.Total)개 중 $($f.Used)개가 사용 중입니다." -ForegroundColor DarkGray
    if ($f.Proxy) { Write-Host '  이 네트워크는 공유기가 모든 주소에 대신 답해서 빈 IP를 구분할 수 없습니다. 공유기 관리 페이지에서 확인하세요.' -ForegroundColor Yellow; return }
    if (-not $f.Free.Count) { Write-Host '  추천할 빈 IP가 없습니다. 공유기 관리 페이지에서 확인하세요.' -ForegroundColor Yellow; return }
    Write-Host ''
    Write-Host '  [추천하는 빈 IP]' -ForegroundColor White
    foreach ($ip in $f.Free) { Write-Host "   $ip" -ForegroundColor Green }
    Write-Host ''
    Write-Host '  [프린터에 넣을 값]' -ForegroundColor White
    Write-Host "   IP 주소         $($f.Free[0])"
    Write-Host "   서브넷 마스크   $($net.Mask)"
    Write-Host "   게이트웨이      $($net.Gateway)"
    if ($f.Reserved.Count) { Write-Host "   (지금은 꺼져 있지만 프린터용으로 기록된 $($f.Reserved -join ', ') 는 뺐습니다)" -ForegroundColor DarkGray }
    Write-Host ''
    Write-Host '  지금 응답이 없는 주소일 뿐, 꺼져 있는 기기나 공유기가 나중에 나눠 줄 주소인지는 알 수 없습니다.' -ForegroundColor Yellow
    Write-Host '  공유기 관리 페이지에서 이 주소를 프린터에 예약하면 겹치지 않습니다 (방법: 4-14의 3번).' -ForegroundColor Yellow
    Write-Host '  프린터 IP를 바꾼 뒤에는 4-14의 2번으로 이 PC의 연결도 새 IP로 바꿔야 인쇄됩니다.' -ForegroundColor DarkGray
    Write-WorkLog "빈 IP 찾기: $($f.Free -join ', ')"
}

function Invoke-IpConflictMenu {
    Write-Host ''
    Write-Host ' ===== IP 충돌 확인 =====' -ForegroundColor White
    Write-Host '  확인만 하고 PC·프린터·공유기 설정은 바꾸지 않습니다.' -ForegroundColor DarkGray
    if (-not (Test-Admin)) { Write-Host '  관리자 권한이 없어 충돌을 정확히 확인하지 못할 수 있습니다.' -ForegroundColor Yellow }
    while ($true) {
        Write-Host ''
        Write-Host '   1. 설치된 프린터의 IP가 겹치는지 확인'
        Write-Host '   2. 넣으려는 IP가 비어 있는지 확인'
        Write-Host '   3. 빈 IP 추천받기'
        $a = ([string](Read-Host '  번호 (엔터 = 끝내기)')).Trim()
        switch ($a) { '1' { Invoke-IpConflictPrinters } '2' { Invoke-IpCheckOne } '3' { Invoke-FreeIpFinder } default { return } }
    }
}