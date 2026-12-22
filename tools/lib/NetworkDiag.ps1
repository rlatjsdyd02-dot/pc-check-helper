# 네트워크 진단 ("인터넷이 안 돼요")
# 랜카드 → IP → 공유기 → 인터넷 → DNS → 웹 접속 → 프록시·hosts·Wi-Fi 순서로 보고, 고칠 수 있는 것은 하나씩 물어본 뒤 고칩니다.
# PowerShell 2.0 (XP) ~ 5.1 (Windows 11) 공통

$VirtualNicPattern = 'Virtual|VMware|Hyper-V|VirtualBox|VPN|Loopback|Bluetooth|TAP-|WAN Miniport|Teredo|isatap|Npcap|Wintun|WireGuard|ZeroTier|Tailscale'

function Get-PhysicalAdapters {
    return @(Get-Wmi Win32_NetworkAdapter 'NetConnectionStatus IS NOT NULL' | Where-Object { ([string]$_.Name) -notmatch $VirtualNicPattern })
}

function Test-HttpOk([string]$url, [string]$expect) {
    try {
        $req = [Net.WebRequest]::Create($url)
        $req.Timeout = 6000
        $resp = $req.GetResponse()
        try { $text = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd() } finally { $resp.Close() }
        return ($text.Contains($expect))
    } catch { return $false }
}

function Test-DnsOk([string]$name) {
    try { return (@([Net.Dns]::GetHostAddresses($name)).Count -gt 0) } catch { return $false }
}

# netsh 결과를 줄 단위로. Windows 버전에 따라 UTF-8 또는 한글(949)로 나오므로 직접 구분해 읽습니다.
function Read-NetshLines([string]$arguments) {
    try {
        $si = New-Object Diagnostics.ProcessStartInfo (Join-Path $env:SystemRoot 'System32\netsh.exe'), $arguments
        $si.UseShellExecute = $false; $si.RedirectStandardOutput = $true; $si.CreateNoWindow = $true
        $p = [Diagnostics.Process]::Start($si)
        $ms = New-Object IO.MemoryStream; $buf = New-Object byte[] 4096
        while (($n = $p.StandardOutput.BaseStream.Read($buf, 0, $buf.Length)) -gt 0) { $ms.Write($buf, 0, $n) }
        $p.WaitForExit()
        return @((ConvertFrom-ConsoleBytes $ms.ToArray()) -split "`r?`n")
    } catch { return @() }
}

function ConvertFrom-ConsoleBytes([byte[]]$bytes) {
    try { return (New-Object Text.UTF8Encoding $false, $true).GetString($bytes) }      # UTF-8이 아니면 오류
    catch { return [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage).GetString($bytes) }
}

function Get-WifiSignal {
    try {
        foreach ($l in @(Read-NetshLines 'wlan show interfaces')) {
            if ([string]$l -match '^\s*(Signal|신호)\s*:\s*(\d+)\s*%') { return [int]$Matches[2] }
        }
    } catch { }
    return $null
}

function Get-HostsEntries {
    $f = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    if (-not (Test-Path -LiteralPath $f)) { return @() }
    return @(Get-Content -LiteralPath $f -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\s*\d' -and $_ -notmatch '^\s*(127\.0\.0\.1|::1)\s+localhost\s*$' })
}

function Get-NetworkFindings {
    $f = New-Object System.Collections.ArrayList
    $os = Get-OsInfo

    # 1. 랜카드
    $nics = @(Get-PhysicalAdapters)
    $up = @($nics | Where-Object { [int]$_.NetConnectionStatus -eq 2 })
    foreach ($n in @($nics | Where-Object { [int]$_.NetConnectionStatus -eq 0 })) {
        $fix = $null
        if ($os.IsVistaUp) { $fix = { param($id) $a = @(Get-Wmi Win32_NetworkAdapter "DeviceID='$id'"); if (-not $a.Count) { return $false }; $r = $a[0].Enable(); Start-Sleep -Seconds 5; return ([int]$r.ReturnValue -eq 0) } }
        [void]$f.Add((New-Finding $(if ($up.Count) { 'warn' } else { 'bad' }) "'$($n.NetConnectionID)' ($($n.Name)) 이(가) 꺼져(사용 안 함) 있습니다" '이 네트워크 어댑터 켜기' $fix ([string]$n.DeviceID)))
    }
    foreach ($n in @($nics | Where-Object { [int]$_.NetConnectionStatus -eq 7 })) {
        $lvl = if ($up.Count) { 'info' } else { 'bad' }
        if ($lvl -ne 'info') { [void]$f.Add((New-Finding 'bad' "'$($n.NetConnectionID)': 케이블이 연결되지 않았습니다 - 랜선 양쪽(PC·공유기/벽 단자)과 공유기 전원을 확인하세요")) }
    }
    if ($up.Count -eq 0) {
        [void]$f.Add((New-Finding 'bad' '연결된 네트워크가 없습니다 (유선 케이블 또는 Wi-Fi 연결 확인)'))
        return @($f)
    }
    [void]$f.Add((New-Finding 'ok' ("연결됨: " + ((@($up | ForEach-Object { $_.NetConnectionID })) -join ', '))))

    # 2. IP / 게이트웨이
    $cfg = @(Get-NetworkInfo)
    $apipa = @($cfg | Where-Object { $_.IP -match '(^|, )169\.254\.' })
    $gwList = @($cfg | Where-Object { $_.Gateway } | ForEach-Object { ([string]$_.Gateway).Split(',')[0].Trim() })
    $renew = { param($x) & ipconfig.exe /release 2>&1 | Out-Null; & ipconfig.exe /renew 2>&1 | Out-Null; Start-Sleep -Seconds 3; return $true }
    if ($apipa.Count) { [void]$f.Add((New-Finding 'bad' 'IP를 받지 못했습니다 (169.254.x.x) - 공유기의 자동 IP(DHCP)가 응답하지 않습니다' 'IP 다시 받기 (몇 초간 인터넷 끊김)' $renew $null)) }
    if ($gwList.Count -eq 0) {
        if (-not $apipa.Count) { [void]$f.Add((New-Finding 'bad' '공유기(게이트웨이) 주소가 없습니다' 'IP 다시 받기 (몇 초간 인터넷 끊김)' $renew $null)) }
        return @($f)
    }
    $static = @($cfg | Where-Object { $_.Gateway -and $_.DHCP -like '수동*' })
    [void]$f.Add((New-Finding 'ok' ("IP: " + ((@($cfg | Where-Object { $_.Gateway } | ForEach-Object { "$($_.IP) ($($_.DHCP))" })) -join ', '))))

    $ev = @(Get-PcIpConflicts)
    if ($ev.Count) { [void]$f.Add((New-Finding 'warn' "IP 충돌: 이 PC의 IP가 최근 7일 동안 다른 기기와 $($ev.Count)번 겹쳤습니다 (마지막 $($ev[0].TimeGenerated.ToString('M/d HH:mm'))) - IP를 수동으로 넣은 기기가 있는지 확인하세요")) }

    # 3. 공유기
    $gwOk = $false
    foreach ($g in $gwList) { if (Test-Ping $g 1500) { $gwOk = $true } }
    if ($gwOk) { [void]$f.Add((New-Finding 'ok' "공유기 응답함 ($($gwList -join ', '))")) }
    else {
        $hint = if ($static.Count) { ' - IP를 수동(고정)으로 넣어 두었다면 공유기가 바뀌었는지 확인하세요' } else { ' (공유기가 ping을 막아 두었을 수도 있음)' }
        [void]$f.Add((New-Finding 'bad' "공유기($($gwList -join ', '))가 응답하지 않습니다$hint" 'IP 다시 받기 (몇 초간 인터넷 끊김)' $renew $null))
    }

    # 4. 인터넷 (IP로)
    $netOk = (Test-Ping '8.8.8.8' 2000) -or (Test-Ping '1.1.1.1' 2000)
    # 5. DNS
    $dnsOk = (Test-DnsOk 'www.naver.com') -or (Test-DnsOk 'www.microsoft.com')
    # 6. 웹 접속 (Windows가 인터넷 연결 확인에 쓰는 주소)
    $httpOk = Test-HttpOk 'http://www.msftconnecttest.com/connecttest.txt' 'Microsoft Connect Test'

    $flush = { param($x) & ipconfig.exe /flushdns 2>&1 | Out-Null; return $true }
    $winsock = { param($x) & netsh.exe winsock reset 2>&1 | Out-Null; & netsh.exe int ip reset 2>&1 | Out-Null; Write-Host '   재부팅해야 적용됩니다 (고객에게 확인 후 "다시 시작").' -ForegroundColor Yellow; return $true }
    if ($netOk) { [void]$f.Add((New-Finding 'ok' '인터넷 연결됨 (외부 주소 응답)')) }
    elseif ($httpOk) { [void]$f.Add((New-Finding 'ok' '인터넷 연결됨 (ping은 막혀 있지만 웹 접속은 됨)')) }
    else {
        if ($gwOk) { [void]$f.Add((New-Finding 'bad' '공유기까지는 되는데 인터넷이 안 됩니다 - 공유기/모뎀 문제이거나 인터넷 회선 장애일 수 있습니다 (공유기·모뎀 전원을 껐다 켜 보세요)' '네트워크 설정 초기화 (Winsock, 재부팅 필요)' $winsock $null)) }
    }
    if (($netOk -or $httpOk) -and -not $dnsOk) {
        $dnsList = ((@($cfg | Where-Object { $_.Gateway } | ForEach-Object { $_.DNS })) -join ', ')
        [void]$f.Add((New-Finding 'bad' "인터넷은 되는데 사이트 이름을 찾지 못합니다 (DNS 문제, 지금 DNS: $dnsList)" 'DNS 캐시 비우기' $flush $null))
        if ($static.Count) { [void]$f.Add((New-Finding 'warn' 'DNS를 수동으로 넣어 두었습니다 - 회사에서 정한 값이 아니라면 자동으로 바꾸거나 공유기 주소를 넣어 보세요')) }
    } elseif ($dnsOk) { [void]$f.Add((New-Finding 'ok' 'DNS(사이트 이름 찾기) 정상')) }
    if ($netOk -and $dnsOk -and -not $httpOk) {
        [void]$f.Add((New-Finding 'warn' '인터넷·DNS는 되는데 웹 접속 확인이 안 됩니다 - 프록시, 회사 방화벽, 보안 프로그램이 막고 있을 수 있습니다'))
    } elseif ($httpOk) { [void]$f.Add((New-Finding 'ok' '웹 접속 정상')) }

    # 7. 프록시 (로그인 사용자 기준)
    $isKey = (Get-UserHive) + '\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    $pe = Get-RegValue $isKey 'ProxyEnable'
    if ($null -ne $pe -and [int]$pe -eq 1) {
        $ps = [string](Get-RegValue $isKey 'ProxyServer')
        $fix = { param($k) Set-OptReg $k 'ProxyEnable' 0 'DWord' '프록시 끄기'; return $true }
        [void]$f.Add((New-Finding 'warn' "프록시가 켜져 있습니다 ($ps) - 회사에서 쓰는 것이 아니라면 인터넷이 안 되는 원인일 수 있습니다" '프록시 끄기 (메뉴 3-6으로 되돌리기 가능)' $fix $isKey))
    }
    $pac = [string](Get-RegValue $isKey 'AutoConfigURL')
    if ($pac) { [void]$f.Add((New-Finding 'warn' "자동 프록시 설정 스크립트가 있습니다 ($pac) - 회사 설정이 아니라면 '설정 → 네트워크 → 프록시'에서 확인하세요")) }

    # 8. hosts 파일
    $hosts = @(Get-HostsEntries)
    if ($hosts.Count) { [void]$f.Add((New-Finding 'warn' ("hosts 파일에 직접 넣은 주소가 {0}개 있습니다 (예: {1}) - 특정 사이트만 안 될 때 원인일 수 있습니다" -f $hosts.Count, (($hosts | Select-Object -First 2) -join ' / ').Trim()))) }

    # 9. Wi-Fi 신호
    $sig = Get-WifiSignal
    if ($null -ne $sig) {
        if ($sig -lt 40) { [void]$f.Add((New-Finding 'warn' "Wi-Fi 신호가 약합니다 ($sig%) - 공유기와 가까운 곳이나 유선 연결을 권장합니다")) }
        else { [void]$f.Add((New-Finding 'ok' "Wi-Fi 신호 $sig%")) }
    }
    return @($f)
}

function Invoke-NetworkDiagnosis {
    Write-Host ''
    Write-Host ' ===== 네트워크 진단 ("인터넷이 안 돼요") =====' -ForegroundColor White
    Write-Host ' 랜카드 → IP → 공유기 → 인터넷 → DNS → 웹 접속 순서로 확인합니다 (10~30초)...' -ForegroundColor Cyan
    $findings = @(Get-NetworkFindings)
    Write-Host ''
    Write-Host ' ----- 진단 결과 -----' -ForegroundColor White
    Write-Findings $findings
    $bad = @($findings | Where-Object { $_.Level -eq 'bad' }).Count
    $warn = @($findings | Where-Object { $_.Level -eq 'warn' }).Count
    Write-WorkLog "네트워크 진단: 문제 $bad, 주의 $warn"
    $fixes = @(@($findings | Where-Object { $_.Fix -and $_.Level -eq 'bad' }) + @($findings | Where-Object { $_.Fix -and $_.Level -ne 'bad' }))
    if ($fixes.Count) {
        Write-Host ''
        if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 없어 자동으로 고칠 수 없습니다.' -ForegroundColor Red }
        else {
            Write-Host " 바로 고칠 수 있는 항목 $($fixes.Count)개 - 하나씩 물어봅니다." -ForegroundColor White
            foreach ($x in $fixes) {
                Write-Host ''
                Write-Host "  $($x.Text)" -ForegroundColor $(if ($x.Level -eq 'bad') { 'Red' } else { 'Yellow' })
                if (-not (Test-Yes (Read-Host "   → $($x.FixLabel)? (Y/N)"))) { continue }
                try {
                    $r = & $x.Fix $x.Arg
                    if (@($r) -contains $false) { Write-Host '   하지 않았습니다.' -ForegroundColor DarkGray }
                    else { Write-Host '   [완료]' -ForegroundColor Green; Write-WorkLog "네트워크 진단 조치: $($x.FixLabel)" }
                } catch { Write-Host "   [실패] $($_.Exception.Message)" -ForegroundColor Red }
            }
            Write-Host ''
            if (Test-Yes (Read-Host ' 고친 뒤 다시 진단할까요? (Y/N)')) { Write-Host ''; Write-Findings @(Get-NetworkFindings) }
        }
    } elseif ($bad -eq 0 -and $warn -eq 0) {
        Write-Host ''
        Write-Host ' PC 쪽 네트워크는 정상입니다. 특정 사이트·프로그램만 안 되면 그 서비스나 보안 프로그램을 확인하세요.' -ForegroundColor Green
    }
}
