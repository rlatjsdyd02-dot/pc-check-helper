# SNMP로 프린터 정보 읽기 (모델, 시리얼, 총 인쇄 매수, 토너·잉크 잔량)
# 외부 프로그램 없이 UDP로 직접 요청합니다 (.NET 2.0 / PowerShell 2.0 호환).

function ConvertTo-BerLength([int]$n) {
    if ($n -lt 128) { return ,([byte[]]@($n)) }
    if ($n -lt 256) { return ,([byte[]]@(0x81, $n)) }
    return ,([byte[]]@(0x82, [math]::Floor($n / 256), ($n % 256)))
}

function New-Tlv([int]$tag, [byte[]]$content) {
    $ms = New-Object IO.MemoryStream
    $ms.WriteByte($tag)
    $len = ConvertTo-BerLength $content.Length
    $ms.Write($len, 0, $len.Length)
    if ($content.Length) { $ms.Write($content, 0, $content.Length) }
    return ,($ms.ToArray())
}

function ConvertTo-BerInt([long]$v) {
    $bytes = New-Object System.Collections.ArrayList
    do {
        [void]$bytes.Insert(0, [byte]($v -band 0xFF))
        $v = [math]::Floor($v / 256)
    } while ($v -ne 0 -and $v -ne -1)
    if (([byte]$bytes[0] -band 0x80) -and $v -eq 0) { [void]$bytes.Insert(0, [byte]0) }
    return ,([byte[]]$bytes.ToArray())
}

function ConvertTo-BerOid([string]$oid) {
    $parts = @($oid.Split('.') | ForEach-Object { [long]$_ })
    $ms = New-Object IO.MemoryStream
    $ms.WriteByte(40 * $parts[0] + $parts[1])
    for ($i = 2; $i -lt $parts.Count; $i++) {
        $n = $parts[$i]
        $stack = New-Object System.Collections.ArrayList
        [void]$stack.Add([byte]($n -band 0x7F))
        $n = [math]::Floor($n / 128)
        while ($n -gt 0) { [void]$stack.Insert(0, [byte](($n -band 0x7F) -bor 0x80)); $n = [math]::Floor($n / 128) }
        foreach ($b in $stack) { $ms.WriteByte($b) }
    }
    return ,($ms.ToArray())
}

function Join-Bytes($arrays) {
    $ms = New-Object IO.MemoryStream
    foreach ($a in $arrays) { $b = [byte[]]$a; if ($b.Length) { $ms.Write($b, 0, $b.Length) } }
    return ,($ms.ToArray())
}

function New-SnmpGetRequest([string[]]$oids, [string]$community, [int]$version, [int]$reqId, [int]$pduTag = 0xA0) {
    $vbs = New-Object System.Collections.ArrayList
    foreach ($o in $oids) {
        [void]$vbs.Add((New-Tlv 0x30 (Join-Bytes @((New-Tlv 0x06 (ConvertTo-BerOid $o)), (New-Tlv 0x05 (New-Object byte[] 0))))))
    }
    $pdu = New-Tlv $pduTag (Join-Bytes @(
        (New-Tlv 0x02 (ConvertTo-BerInt $reqId)),
        (New-Tlv 0x02 (ConvertTo-BerInt 0)),
        (New-Tlv 0x02 (ConvertTo-BerInt 0)),
        (New-Tlv 0x30 (Join-Bytes $vbs))))
    $comm = [Text.Encoding]::ASCII.GetBytes($community)
    return ,(New-Tlv 0x30 (Join-Bytes @((New-Tlv 0x02 (ConvertTo-BerInt $version)), (New-Tlv 0x04 $comm), $pdu)))
}

# TLV 하나 읽기: @(tag, 내용 시작 위치, 내용 길이, 다음 위치)
function Read-Tlv([byte[]]$buf, [int]$pos) {
    $tag = $buf[$pos]; $pos++
    $len = [int]$buf[$pos]; $pos++
    if ($len -band 0x80) {
        $n = $len -band 0x7F; $len = 0
        for ($i = 0; $i -lt $n; $i++) { $len = $len * 256 + $buf[$pos]; $pos++ }
    }
    return @($tag, $pos, $len, ($pos + $len))
}

function ConvertFrom-BerOid([byte[]]$buf, [int]$start, [int]$len) {
    $first = $buf[$start]
    $parts = New-Object System.Collections.ArrayList
    [void]$parts.Add([math]::Floor($first / 40)); [void]$parts.Add($first % 40)
    $n = 0
    for ($i = $start + 1; $i -lt $start + $len; $i++) {
        $n = $n * 128 + ($buf[$i] -band 0x7F)
        if (($buf[$i] -band 0x80) -eq 0) { [void]$parts.Add($n); $n = 0 }
    }
    return ($parts -join '.')
}

function ConvertFrom-SnmpValue([byte[]]$buf, [int]$tag, [int]$start, [int]$len) {
    switch ($tag) {
        0x02 {  # INTEGER (부호 있음)
            if ($len -eq 0) { return 0 }
            [long]$u = 0
            for ($i = 0; $i -lt $len; $i++) { $u = $u * 256 + $buf[$start + $i] }
            if ($buf[$start] -band 0x80) { $u = $u - [long][math]::Pow(256, $len) }
            return $u
        }
        { $_ -eq 0x41 -or $_ -eq 0x42 -or $_ -eq 0x43 -or $_ -eq 0x46 } {  # Counter / Gauge / TimeTicks
            [double]$u = 0
            for ($i = 0; $i -lt $len; $i++) { $u = $u * 256 + $buf[$start + $i] }
            return $u
        }
        0x04 {  # OCTET STRING
            if ($len -eq 0) { return '' }
            $bytes = New-Object byte[] $len
            [Array]::Copy($buf, $start, $bytes, 0, $len)
            $s = [Text.Encoding]::UTF8.GetString($bytes)
            if ($s.Contains([char]0xFFFD)) { $s = [Text.Encoding]::Default.GetString($bytes) }
            return $s.Trim([char]0, ' ')
        }
        0x06 { return (ConvertFrom-BerOid $buf $start $len) }
        0x40 { if ($len -eq 4) { return ('{0}.{1}.{2}.{3}' -f $buf[$start], $buf[$start + 1], $buf[$start + 2], $buf[$start + 3]) } }
        default { return $null }   # NULL, noSuchObject(0x80), noSuchInstance(0x81), endOfMib(0x82)
    }
}

# 결과: @{ oid = 값 } (없는 항목은 빠짐). 응답이 없으면 $null
function Invoke-SnmpGet([string]$ip, [string[]]$oids, [string]$community = 'public', [int]$version = 1, [int]$timeout = 1500, [int]$pduTag = 0xA0) {
    $udp = New-Object Net.Sockets.UdpClient
    try {
        $udp.Client.ReceiveTimeout = $timeout
        $udp.Connect($ip, 161)
        $reqId = Get-Random -Minimum 1000 -Maximum 2000000000
        $req = New-SnmpGetRequest $oids $community $version $reqId $pduTag
        [void]$udp.Send($req, $req.Length)
        $ep = New-Object Net.IPEndPoint ([Net.IPAddress]::Any), 0
        $buf = $udp.Receive([ref]$ep)
    } catch { return $null } finally { $udp.Close() }

    try {
        $msg = Read-Tlv $buf 0                                   # SEQUENCE
        $t = Read-Tlv $buf $msg[1]                               # version
        $t = Read-Tlv $buf $t[3]                                 # community
        $pdu = Read-Tlv $buf $t[3]                               # GetResponse (0xA2)
        $t = Read-Tlv $buf $pdu[1]                               # request id
        $t = Read-Tlv $buf $t[3]                                 # error status
        $errStatus = ConvertFrom-SnmpValue $buf $t[0] $t[1] $t[2]
        $t = Read-Tlv $buf $t[3]                                 # error index
        $list = Read-Tlv $buf $t[3]                              # varbind list
        $result = @{}
        if ($errStatus -ne 0) { return $result }                 # v1: 하나라도 없으면 오류
        $pos = $list[1]
        while ($pos -lt $list[3]) {
            $vb = Read-Tlv $buf $pos
            $o = Read-Tlv $buf $vb[1]
            $v = Read-Tlv $buf $o[3]
            $oid = ConvertFrom-BerOid $buf $o[1] $o[2]
            $val = ConvertFrom-SnmpValue $buf $v[0] $v[1] $v[2]
            if ($null -ne $val) { $result[$oid] = $val }
            $pos = $vb[3]
        }
        return $result
    } catch { return @{} }
}

# 표를 차례로 읽기 (GETNEXT). 결과: @{ 마지막 번호 = 값 }. 응답이 없으면 빈 표
function Get-SnmpColumn([string]$ip, [string]$oid, [int]$max = 12, [int]$timeout = 1000) {
    $rows = @{}
    $cur = $oid
    for ($i = 0; $i -lt $max; $i++) {
        $r = Invoke-SnmpGet $ip @($cur) 'public' 1 $timeout 0xA1
        if ($null -eq $r) { $r = Invoke-SnmpGet $ip @($cur) 'public' 0 $timeout 0xA1 }
        if ($null -eq $r -or $r.Count -eq 0) { break }
        $next = [string]@($r.Keys)[0]
        if (-not $next.StartsWith("$oid.") -or $next -eq $cur) { break }
        $rows[$next.Substring($oid.Length + 1)] = $r[$next]
        $cur = $next
    }
    return $rows
}

# v2c로 한 번에 묻고, 응답이 없으면 v1로 하나씩 묻습니다.
function Get-SnmpValues([string]$ip, [string[]]$oids, [int]$timeout = 1500) {
    $r = Invoke-SnmpGet $ip $oids 'public' 1 $timeout
    if ($null -ne $r -and $r.Count -gt 0) { return $r }
    $all = @{}
    $answered = $false
    foreach ($o in $oids) {
        $one = Invoke-SnmpGet $ip @($o) 'public' 0 $timeout
        if ($null -eq $one) { if (-not $answered) { return $null } else { continue } }
        $answered = $true
        foreach ($k in $one.Keys) { $all[$k] = $one[$k] }
    }
    return $all
}

$SnmpOid = @{
    SysDescr = '1.3.6.1.2.1.1.1.0'
    SysName  = '1.3.6.1.2.1.1.5.0'
    Model    = '1.3.6.1.2.1.25.3.2.1.3.1'
    Serial   = '1.3.6.1.2.1.43.5.1.1.17.1'
    Pages    = '1.3.6.1.2.1.43.10.2.1.4.1.1'
}

function Get-PrinterSnmpInfo([string]$ip) {
    $base = Get-SnmpValues $ip @($SnmpOid.SysDescr, $SnmpOid.SysName, $SnmpOid.Model, $SnmpOid.Serial, $SnmpOid.Pages)
    if ($null -eq $base) { return $null }

    $supplies = New-Object System.Collections.ArrayList
    for ($i = 1; $i -le 12; $i++) {
        $d = "1.3.6.1.2.1.43.11.1.1.6.1.$i"; $m = "1.3.6.1.2.1.43.11.1.1.8.1.$i"; $l = "1.3.6.1.2.1.43.11.1.1.9.1.$i"
        $c = "1.3.6.1.2.1.43.11.1.1.4.1.$i"   # supplyClass: 3 = 소모품(줄어듦), 4 = 수거통(차오름: 폐토너·폐잉크)
        $r = Get-SnmpValues $ip @($d, $m, $l, $c) 1000
        if ($null -eq $r -or -not $r.ContainsKey($d)) { break }
        $max = if ($r.ContainsKey($m)) { [long]$r[$m] } else { -2 }
        $lvl = if ($r.ContainsKey($l)) { [long]$r[$l] } else { -2 }
        $isWaste = ($r.ContainsKey($c) -and [long]$r[$c] -eq 4)
        $pct = $null; $text = ''; $lv = ''
        if ($lvl -ge 0 -and $max -gt 0) {
            $pct = [int][math]::Round($lvl / $max * 100)
            if ($isWaste) {
                $text = "$pct% 찼음"
                if ($pct -ge 90) { $lv = 'bad' } elseif ($pct -ge 75) { $lv = 'warn' } else { $lv = 'ok' }
            } else {
                $text = "$pct%"
                if ($pct -le 10) { $lv = 'bad' } elseif ($pct -le 25) { $lv = 'warn' } else { $lv = 'ok' }
            }
        }
        elseif ($lvl -eq -3) { $text = if ($isWaste) { '여유 있음' } else { '남아 있음' } }
        else { $text = '알 수 없음' }
        [void]$supplies.Add((New-Obj @{ Name = [string]$r[$d]; Percent = $pct; Text = $text; _Level = $lv }))
    }

    $model = [string]$base[$SnmpOid.Model]
    if (-not $model) { $model = ([string]$base[$SnmpOid.SysDescr]).Split([char]13, [char]10)[0] }
    New-Obj @{
        Model    = $model
        Name     = [string]$base[$SnmpOid.SysName]
        Serial   = [string]$base[$SnmpOid.Serial]
        Pages    = if ($base.ContainsKey($SnmpOid.Pages)) { [double]$base[$SnmpOid.Pages] } else { $null }
        Supplies = @($supplies)
    }
}
