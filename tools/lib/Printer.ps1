# 프린터: 점검, 설치 마법사, 네트워크 프린터 찾기, 연결 방식 바꾸기, 인쇄 막힘 해결 (XP ~ 11)

# ---------------------------------------------------------------- 공통
function Get-WmiClassWithPrivileges([string]$name) {
    $c = [wmiclass]$name
    $c.PSBase.Scope.Options.EnablePrivileges = $true
    return $c
}

function Convert-DriverVersion($v) {
    try {
        $d = [decimal][uint64]$v
        if ($d -eq 0) { return $null }
        $a = [math]::Floor($d / 281474976710656); $d = $d - $a * 281474976710656
        $b = [math]::Floor($d / 4294967296);      $d = $d - $b * 4294967296
        $c = [math]::Floor($d / 65536);           $e = $d - $c * 65536
        return ('{0}.{1}.{2}.{3}' -f $a, $b, $c, $e)
    } catch { return $null }
}

# INF 파일의 "DriverVer=날짜,버전"
function Get-InfDriverVer([string]$infPath) {
    if (-not $infPath -or -not (Test-Path -LiteralPath $infPath)) { return $null }
    $text = Read-TextFile $infPath
    if (-not $text) { return $null }
    $m = [regex]::Match($text, '(?im)^\s*DriverVer\s*=\s*([0-9/]+)\s*,\s*([0-9.]+)')
    if (-not $m.Success) { return $null }
    $date = $null
    try {
        $date = [datetime]::ParseExact($m.Groups[1].Value, [string[]]@('MM/dd/yyyy', 'M/d/yyyy', 'MM/d/yyyy', 'M/dd/yyyy'),
                [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None)
    } catch { }
    return (New-Obj @{ Date = $date; Version = $m.Groups[2].Value })
}

function Get-PrinterPortMap {
    $map = @{}
    foreach ($p in (Get-Wmi Win32_TCPIPPrinterPort)) { $map[[string]$p.Name] = [string]$p.HostAddress }
    return $map
}

function Get-PrinterType($p, [string]$addr) {
    if ($p.Network -or ([string]$p.Name).StartsWith('\\')) { return '공유(서버)' }
    if ($addr) { return '네트워크(IP)' }
    $port = [string]$p.PortName
    if ($port -like 'USB*' -or $port -like 'DOT4*') { return 'USB' }
    if ($port -like 'WSD*') { return '네트워크(WSD)' }
    if ($port -like 'LPT*') { return '병렬(LPT)' }
    if ($port -match '^(PORTPROMPT:|nul:|FILE:|XPS|SHRFAX:|PDF)' -or ([string]$p.DriverName) -like 'Microsoft*') { return '가상/소프트웨어' }
    return '기타'
}

# ---------------------------------------------------------------- 점검
function Get-PrinterData {
    $ports = Get-PrinterPortMap
    $jobs = @{}
    foreach ($j in (Get-Wmi Win32_PrintJob)) {
        $pn = ([string]$j.Name).Split(',')[0]
        $jobs[$pn] = 1 + [int]$jobs[$pn]
    }
    $statusMap = @{ 1 = '기타'; 2 = '알 수 없음'; 3 = '대기'; 4 = '인쇄 중'; 5 = '예열 중'; 6 = '중지됨'; 7 = '오프라인' }

    foreach ($p in (Get-Wmi Win32_Printer)) {
        $addr = $null
        $pname = [string]$p.PortName
        if ($pname -and $ports.ContainsKey($pname)) { $addr = $ports[$pname] }
        if (-not $addr -and $pname -match '(\d{1,3}(\.\d{1,3}){3})') { $addr = $Matches[1] }
        $type = Get-PrinterType $p $addr

        $st = [int]$p.PrinterStatus
        $status = if ($p.WorkOffline) { '오프라인(설정됨)' } elseif ($statusMap.ContainsKey($st)) { $statusMap[$st] } else { '알 수 없음' }
        $ping = ''
        if ($addr -and $type -eq '네트워크(IP)') { $ping = if (Test-Ping $addr) { '응답함' } else { '응답 없음' } }
        $queued = [int]$jobs[[string]$p.Name]
        $level = ''
        if ($ping -eq '응답 없음' -or $p.WorkOffline -or $st -eq 6 -or $st -eq 7) { $level = 'bad' } elseif ($queued -gt 0) { $level = 'warn' }

        New-Obj @{
            Name = $p.Name; Default = if ($p.Default) { '★ 기본' } else { '' }; Status = $status; Type = $type
            Port = $pname; Address = $addr; Ping = $ping; Driver = $p.DriverName; Queued = $queued; _Level = $level
        }
    }
}

function Get-DriverData($printers) {
    $usedBy = @{}; $realUse = @{}
    foreach ($p in @($printers)) {
        if (-not $p.Driver) { continue }
        if (-not $usedBy.ContainsKey($p.Driver)) { $usedBy[$p.Driver] = New-Object System.Collections.ArrayList }
        [void]$usedBy[$p.Driver].Add($p.Name)
        if ($p.Type -ne '가상/소프트웨어' -and $p.Driver -notmatch 'PDF|XPS|OneNote|Fax') { $realUse[$p.Driver] = $true }
    }

    $raw = New-Object System.Collections.ArrayList
    $done = $false
    if ((Get-OsInfo).IsWin8Up) {
        try {
            foreach ($d in @(Get-PrinterDriver -ErrorAction Stop)) {
                [void]$raw.Add((New-Obj @{ Name = $d.Name; Maker = $d.Manufacturer; Env = $d.PrinterEnvironment; Major = $d.MajorVersion; Inf = $d.InfPath; Ver = (Convert-DriverVersion $d.DriverVersion); File = $d.DriverPath }))
            }
            $done = $true
        } catch { }
    }
    if (-not $done) {
        foreach ($d in (Get-Wmi Win32_PrinterDriver)) {
            $parts = ([string]$d.Name).Split(',')
            $inf = [string]$d.InfName
            if ($inf -and -not [IO.Path]::IsPathRooted($inf)) { $inf = Join-Path "$env:SystemRoot\inf" $inf }
            [void]$raw.Add((New-Obj @{ Name = $parts[0]; Maker = ''; Env = $(if ($parts.Count -gt 2) { $parts[2] } else { '' }); Major = $(if ($parts.Count -gt 1) { $parts[1] } else { '' }); Inf = $inf; Ver = $null; File = $d.DriverPath }))
        }
    }

    $now = Get-Date
    foreach ($d in $raw) {
        $inf = Get-InfDriverVer $d.Inf
        $ver = if ($d.Ver) { $d.Ver } elseif ($inf) { $inf.Version } else { '' }
        $date = $null; $dateNote = ''
        if ($inf -and $inf.Date) { $date = $inf.Date }
        elseif ($d.File -and (Test-Path -LiteralPath $d.File)) {
            $date = (Get-Item -LiteralPath $d.File).LastWriteTime; $dateNote = ' (파일 날짜)'
            if (-not $ver) { try { $ver = (Get-Item -LiteralPath $d.File).VersionInfo.FileVersion } catch { } }
        }
        $maker = [string]$d.Maker
        $isMs = ($maker -match '^Microsoft') -or ($d.Name -match '^Microsoft ')
        $inbox = ($d.Inf -match '\\(ntprint|prnms\d*|printqueue)\.inf$') -or $isMs
        $isReal = $realUse.ContainsKey($d.Name)

        $judge = ''; $level = ''
        if ($isMs -and $isReal) { $judge = 'Windows 범용 드라이버 사용 중 (제조사 드라이버 권장: 스캔·잉크 잔량 등 기능 제한)'; $level = 'warn' }
        elseif ($isMs) { $judge = 'Windows 기본 드라이버' }
        elseif ($inbox) { $judge = 'Windows 내장 드라이버 (제조사 드라이버 권장)'; if ($isReal) { $level = 'warn' } }
        elseif (-not $date) { $judge = '날짜 확인 불가'; if ($isReal) { $level = 'warn' } }
        else {
            $years = [math]::Round((($now - $date).TotalDays / 365.25), 1)
            if ($years -ge $OldDriverYears) { $judge = "오래됨 ($years 년 전) - 제조사 사이트 확인"; $level = 'bad' }
            else { $judge = "양호 ($years 년 전)"; $level = 'ok' }
        }
        New-Obj @{
            Name = $d.Name; Maker = $maker; Ver = $ver
            Date = if ($date) { $date.ToString('yyyy-MM-dd') + $dateNote } else { '' }
            Kind = "Type $($d.Major) / $($d.Env)"
            UsedBy = if ($usedBy.ContainsKey($d.Name)) { @($usedBy[$d.Name]) -join ', ' } else { '(사용 안 함)' }
            Judge = $judge; _Level = $level
        }
    }
}

function Get-SpoolerInfo {
    $svc = Get-Wmi Win32_Service "Name='Spooler'" | Select-Object -First 1
    $spool = Join-Path $env:SystemRoot 'System32\spool\PRINTERS'
    $files = $null
    if (Test-Admin) { $files = @(Get-FileItems $spool).Count }
    New-Obj @{
        Status = if ($svc) { [string]$svc.State } else { '없음' }
        StartType = if ($svc) { [string]$svc.StartMode } else { '' }
        Running = ($svc -and $svc.State -eq 'Running')
        SpoolFiles = $files
    }
}

function Get-ProblemDevices {
    $codes = @{
        1 = '장치 구성 오류'; 3 = '드라이버 손상 또는 리소스 부족'; 10 = '장치를 시작할 수 없음'
        14 = '재부팅 필요'; 18 = '드라이버 재설치 필요'; 19 = '레지스트리 오류'; 21 = '장치 제거 중'
        22 = '사용 안 함으로 설정됨'; 24 = '장치가 없거나 정상 작동 안 함'; 28 = '드라이버가 설치되지 않음'
        31 = '드라이버를 불러올 수 없음'; 39 = '드라이버 손상 또는 누락'; 43 = '장치가 문제를 보고해 중지됨'; 52 = '드라이버 서명 확인 실패'
    }
    foreach ($d in (Get-Wmi Win32_PnPEntity 'ConfigManagerErrorCode <> 0')) {
        $c = [int]$d.ConfigManagerErrorCode
        if ($c -eq 45) { continue }
        $cls = [string]$d.PNPClass
        if (-not $cls) { $cls = [string]$d.Service }
        $isPrint = ($cls -match 'Print|USB') -or ([string]$d.Name -match 'print|프린터|복합기|scan|스캐너|MFP')
        New-Obj @{
            Name = if ($d.Name) { $d.Name } else { $d.DeviceID }; Class = $cls; Code = $c
            Reason = if ($codes.ContainsKey($c)) { $codes[$c] } else { "오류 코드 $c" }
            _Level = if ($c -eq 22) { 'warn' } elseif ($isPrint) { 'bad' } else { 'warn' }
        }
    }
}

# Windows Update에 설치 안 된 드라이버 업데이트 (최대 2분)
function Get-WUDriverUpdates {
    $out = New-Obj @{ Checked = $true; Ok = $false; Items = @(); Message = '' }
    try {
        $job = Start-Job -ScriptBlock {
            $session  = New-Object -ComObject Microsoft.Update.Session
            $searcher = $session.CreateUpdateSearcher()
            $result   = $searcher.Search("IsInstalled=0 and Type='Driver'")
            foreach ($u in $result.Updates) {
                $date = ''
                try { if ($u.DriverVerDate) { $date = ([datetime]$u.DriverVerDate).ToString('yyyy-MM-dd') } } catch { }
                New-Object PSObject -Property @{ Title = $u.Title; Maker = $u.DriverManufacturer; Class = $u.DriverClass; Date = $date }
            }
        }
    } catch { $out.Message = "확인 실패: $($_.Exception.Message)"; return $out }
    $done = Wait-Job $job -Timeout 120
    if (-not $done) {
        Stop-Job $job
        $out.Message = '시간 초과 (2분). 인터넷 연결이나 Windows Update 상태를 확인하세요.'
    } elseif ($job.State -eq 'Failed' -or $job.ChildJobs[0].Error.Count -gt 0) {
        $err = $job.ChildJobs[0].Error | Select-Object -First 1
        if (-not $err) { $err = $job.ChildJobs[0].JobStateInfo.Reason }
        $out.Message = "확인 실패: $err"
    } else {
        $out.Items = @(Receive-Job $job | Select-Object Title, Maker, Class, Date)
        $out.Ok = $true
        $out.Message = "설치 가능한 드라이버 업데이트 $($out.Items.Count)개"
    }
    Remove-Job $job -Force
    return $out
}

# ---------------------------------------------------------------- 인쇄 막힘 해결
function Repair-Spooler {
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다. 프로그램을 다시 실행해서 권한을 허용하세요.' -ForegroundColor Red; return }
    $info  = Get-SpoolerInfo
    $spool = Join-Path $env:SystemRoot 'System32\spool\PRINTERS'
    $files = @(Get-FileItems $spool)

    Write-Host ''
    Write-Host " 스풀러 상태: $($info.Status) / 시작 유형: $($info.StartType)"
    Write-Host " 대기 중인 인쇄 파일: $($files.Count)개"
    Write-Host ' 주의: 대기 중인 인쇄물은 모두 삭제됩니다. 고객에게 먼저 알려 주세요.' -ForegroundColor Yellow
    if (-not (Test-Yes (Read-Host ' 스풀러를 재시작하고 대기열을 비울까요? (Y/N)'))) { Write-Host ' 취소했습니다.'; return }

    if ($info.StartType -eq 'Disabled') {
        Write-Host ' 스풀러가 "사용 안 함"으로 설정되어 있습니다.' -ForegroundColor Yellow
        if (Test-Yes (Read-Host ' 자동 시작으로 바꿀까요? (Y/N)')) { Set-Service Spooler -StartupType Automatic; Write-WorkLog '스풀러 시작 유형: 자동으로 변경'; Write-Host ' 자동 시작으로 바꿨습니다.' }
        else { Write-Host ' 시작 유형을 바꾸지 않으면 스풀러를 켤 수 없습니다. 중단합니다.'; return }
    }
    try {
        Write-Host ' 스풀러 중지 중...'
        Stop-Service Spooler -Force -ErrorAction Stop
        (Get-Service Spooler).WaitForStatus('Stopped', [TimeSpan]::FromSeconds(20))
        $files = @(Get-FileItems $spool)
        foreach ($f in $files) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
        $left = @(Get-FileItems $spool).Count
        Write-Host " 대기 파일 $($files.Count - $left)개 삭제" -ForegroundColor Green
        if ($left) { Write-Host " 지우지 못한 파일 ${left}개가 남았습니다. 재부팅 뒤 다시 시도하세요." -ForegroundColor Yellow }
        Write-Host ' 스풀러 시작 중...'
        Start-Service Spooler -ErrorAction Stop
        (Get-Service Spooler).WaitForStatus('Running', [TimeSpan]::FromSeconds(20))
        Write-Host ' 완료: 인쇄 스풀러가 다시 실행 중입니다. 테스트 인쇄를 해 보세요.' -ForegroundColor Green
        Write-WorkLog "인쇄 막힘 해결: 스풀러 재시작, 대기 파일 $($files.Count - $left)개 삭제"
    } catch {
        Write-Host " 실패: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host ' 서비스 관리(services.msc)에서 "Print Spooler"를 직접 확인하세요.'
    }
}

function Open-PrinterSettings {
    if ((Get-OsInfo).Family -eq '10' -or (Get-OsInfo).Family -eq '11') { Start-Process 'ms-settings:printers' }
    else { Start-Process 'control.exe' 'printers' }
}

# ---------------------------------------------------------------- 네트워크 프린터 찾기
function Get-LocalSubnets {
    $subs = @{}
    foreach ($n in (Get-NetworkInfo)) {
        if (-not $n.Gateway) { continue }
        foreach ($ip in @($n.IPs)) {
            if ($ip -match '^(127|169\.254)\.') { continue }
            $p = $ip.Split('.')
            $subs["$($p[0]).$($p[1]).$($p[2])"] = $ip
        }
    }
    return $subs
}

function Find-OpenPorts([string[]]$ips, [int[]]$ports, [int]$waitMs = 900, [int]$batchSize = 120) {
    $open = @{}
    $list = New-Object System.Collections.ArrayList
    foreach ($ip in $ips) { foreach ($port in $ports) { [void]$list.Add(@($ip, $port)) } }
    $jobs = $list.ToArray()
    for ($i = 0; $i -lt $jobs.Length; $i += $batchSize) {
        $batch = New-Object System.Collections.ArrayList
        $end = [math]::Min($i + $batchSize, $jobs.Length) - 1
        for ($k = $i; $k -le $end; $k++) {
            $j = $jobs[$k]
            $c = New-Object Net.Sockets.TcpClient
            try { $ar = $c.BeginConnect($j[0], $j[1], $null, $null); [void]$batch.Add(@($c, $ar, $j[0], $j[1])) } catch { $c.Close() }
        }
        Start-Sleep -Milliseconds $waitMs
        foreach ($b in $batch) {
            try { if ($b[1].IsCompleted -and $b[0].Connected) { if (-not $open.ContainsKey($b[2])) { $open[$b[2]] = New-Object System.Collections.ArrayList }; [void]$open[$b[2]].Add($b[3]) } } catch { }
            try { $b[0].Close() } catch { }
        }
        Write-Host '.' -NoNewline
    }
    Write-Host ''
    return $open
}

function Find-NetworkPrinters {
    $subs = Get-LocalSubnets
    if ($subs.Count -eq 0) { Write-Host ' 연결된 네트워크를 찾지 못했습니다.' -ForegroundColor Red; return @() }
    $ips = New-Object System.Collections.ArrayList
    foreach ($s in $subs.Keys) { for ($i = 1; $i -le 254; $i++) { $ip = "$s.$i"; if ($ip -ne $subs[$s]) { [void]$ips.Add($ip) } } }
    Write-Host (" 네트워크 {0} 에서 프린터를 찾는 중 (20~40초)" -f (@($subs.Keys | ForEach-Object { "$_.x" }) -join ', ')) -ForegroundColor Cyan
    $open = Find-OpenPorts @($ips) @(9100, 515, 631)

    $installed = @{}
    $portMap = Get-PrinterPortMap
    $allPrinters = @(Get-Wmi Win32_Printer)
    foreach ($p in $allPrinters) {
        $h = $portMap[[string]$p.PortName]
        if ($h) { if (-not $installed.ContainsKey($h)) { $installed[$h] = New-Object System.Collections.ArrayList }; [void]$installed[$h].Add($p.Name) }
    }

    $result = New-Object System.Collections.ArrayList
    $sorted = @($open.Keys | Sort-Object { $p = $_.Split('.'); [int]$p[3] })
    foreach ($ip in $sorted) {
        Write-Host "  $ip 정보 읽는 중..." -ForegroundColor DarkGray
        $snmp = Get-PrinterSnmpInfo $ip
        $supText = ''; $low = $false
        if ($snmp) {
            $supText = (@($snmp.Supplies | ForEach-Object { "$($_.Name) $($_.Text)" }) -join ' / ')
            $low = @($snmp.Supplies | Where-Object { $_._Level -eq 'bad' }).Count -gt 0
        }
        $inst = if ($installed.ContainsKey($ip)) { @($installed[$ip]) -join ', ' } else { '' }
        if (-not $inst -and $snmp -and $snmp.Model) {
            # IP 포트가 아닌 방식(WSD 등)으로 설치된 경우: 모델 이름으로 추정
            $mk = (($snmp.Model -replace '\s+[\d.]+$', '') -replace '[^A-Za-z0-9]', '').ToLower()
            $guess = @($allPrinters | Where-Object {
                $n = (([string]$_.Name) -replace '[^A-Za-z0-9]', '').ToLower()
                $mk.Length -ge 4 -and $n.Length -ge 4 -and ($n.Contains($mk) -or $mk.Contains($n))
            } | ForEach-Object { "$($_.Name) [$($_.PortName)]" })
            if ($guess.Count) { $inst = (($guess -join ', ') + ' (모델명으로 추정)') }
        }
        [void]$result.Add((New-Obj @{
            IP = $ip; Ports = (@($open[$ip]) -join ','); Raw = (@($open[$ip]) -contains 9100); Lpr = (@($open[$ip]) -contains 515)
            Model = if ($snmp) { $snmp.Model } else { '(SNMP 응답 없음)' }
            Serial = if ($snmp) { $snmp.Serial } else { '' }
            Pages = if ($snmp -and $null -ne $snmp.Pages) { '{0:N0}' -f $snmp.Pages } else { '' }
            Supplies = $supText; SupplyList = if ($snmp) { $snmp.Supplies } else { @() }
            Installed = $inst
            _Level = if ($low) { 'warn' } else { '' }
        }))
    }
    return @($result)
}

function Save-PrinterStatusReport($printers) {
    Initialize-Dir $ReportDir
    $rows = ConvertTo-HtmlTable $printers @('IP', '모델', '시리얼', '총 인쇄 매수', '소모품 잔량', '이 PC에 설치된 이름') @('IP', 'Model', 'Serial', 'Pages', 'Supplies', 'Installed') '찾은 프린터 없음'
    $stamp = Get-Date
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>프린터 현황</title><style>$(Get-ReportCss)</style></head><body>" +
            "<h1>네트워크 프린터 현황</h1><div class='meta'>점검 PC: $(Enc $env:COMPUTERNAME) · $($stamp.ToString('yyyy-MM-dd HH:mm'))</div>$rows" +
            "<p class='note'>소모품 잔량은 프린터가 알려 주는 값입니다. 일부 프린터는 '남아 있음'처럼 대략적인 값만 알려 주고, 무한잉크(잉크탱크) 프린터는 실제 탱크 눈금과 다를 수 있습니다. '찼음'은 폐토너·폐잉크 통이 찬 정도입니다.</p></body></html>"
    $path = Join-Path $ReportDir ('프린터현황_{0}.html' -f $stamp.ToString('yyyyMMdd_HHmm'))
    Write-Utf8File $path $html
    Add-VisitDoc $path
    return $path
}

function Invoke-PrinterFinder {
    Write-Host ''
    $list = @(Find-NetworkPrinters)
    Write-Host ''
    if ($list.Count -eq 0) {
        Write-Host ' 네트워크에서 프린터를 찾지 못했습니다.' -ForegroundColor Yellow
        Write-Host ' 프린터 전원, 네트워크 케이블(또는 Wi-Fi 연결), 같은 공유기에 연결됐는지 확인하세요.' -ForegroundColor DarkGray
        return
    }
    for ($i = 0; $i -lt $list.Count; $i++) {
        $p = $list[$i]
        $color = if ($p._Level) { 'Yellow' } else { 'White' }
        Write-Host ('  {0,2}. {1,-15} {2}' -f ($i + 1), $p.IP, $p.Model) -ForegroundColor $color
        if ($p.Serial -or $p.Pages) { Write-Host ("      시리얼: {0}   총 인쇄: {1}" -f $p.Serial, $p.Pages) -ForegroundColor DarkGray }
        foreach ($s in @($p.SupplyList)) {
            $c = switch ($s._Level) { 'bad' { 'Red' } 'warn' { 'Yellow' } default { 'DarkGray' } }
            Write-Host ("      - {0}: {1}" -f $s.Name, $s.Text) -ForegroundColor $c
        }
        if ($p.Installed) { Write-Host "      이 PC에 설치됨: $($p.Installed)" -ForegroundColor Green }
        else { Write-Host "      이 PC에 설치 안 됨 (포트: $($p.Ports))" -ForegroundColor DarkGray }
    }
    Write-Host '  ※ 잉크 잔량은 프린터가 알려 주는 값입니다. 무한잉크(잉크탱크) 프린터는 실제 탱크 눈금과 다를 수 있으니 눈으로도 확인하세요.' -ForegroundColor DarkGray
    $path = Save-PrinterStatusReport $list
    Write-Host ''
    Write-Host " 프린터 현황 저장: $path" -ForegroundColor Green
    Write-WorkLog "네트워크 프린터 찾기: $($list.Count)대 ($(Join-Names $list 'IP'))"
    $ans = Read-Host ' 설치할 프린터 번호 (엔터 = 끝내기, H = 현황 보고서 열기, W번호 = 웹 관리 페이지 예: W1)'
    if ($ans -match '^\s*[Hhㅗ]\s*$') { Start-Process $path; return }
    if ($ans -match '^\s*[Wwㅈ]\s*(\d+)\s*$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $list.Count) {
        $sel = $list[[int]$Matches[1] - 1]
        Open-PrinterWebPage $sel.IP $sel.Model
        return
    }
    if ($ans -match '^\d+$' -and [int]$ans -ge 1 -and [int]$ans -le $list.Count) {
        $sel = $list[[int]$ans - 1]
        Invoke-PrinterInstall -Ip $sel.IP -Model $sel.Model
    }
}

# ---------------------------------------------------------------- 드라이버 (USB 드라이버 폴더 / INF)
function Get-DriverFolders {
    $dirs = New-Object System.Collections.ArrayList
    foreach ($d in @((Join-Path $DataRoot '드라이버'), (Join-Path $KitRoot '드라이버'))) { if ((Test-Path -LiteralPath $d) -and -not ($dirs -contains $d)) { [void]$dirs.Add($d) } }
    foreach ($ld in (Get-Wmi Win32_LogicalDisk 'DriveType=2')) {
        $d = "$($ld.DeviceID)\드라이버"
        if ((Test-Path -LiteralPath $d) -and -not ($dirs -contains $d)) { [void]$dirs.Add($d) }
    }
    return @($dirs)
}

function Get-InfSections([string]$text) {
    $sections = @{}
    $cur = $null
    foreach ($line in ($text -split "`r?`n")) {
        $l = $line.Trim()
        if ($l.StartsWith(';') -or $l.Length -eq 0) { continue }
        if ($l -match '^\[(.+)\]$') { $cur = $Matches[1].Trim().ToLower(); if (-not $sections.ContainsKey($cur)) { $sections[$cur] = New-Object System.Collections.ArrayList }; continue }
        if ($cur) { [void]$sections[$cur].Add($l) }
    }
    return $sections
}

function Resolve-InfString([string]$s, $strings) {
    $s = $s.Trim()
    if ($s -match '^%(.+)%$') { $k = $Matches[1].ToLower(); if ($strings.ContainsKey($k)) { return $strings[$k] } }
    return $s.Trim('"')
}

# 프린터 INF 하나를 읽음 (프린터용이 아니면 $null)
function Read-PrinterInf([string]$infPath) {
    $text = Read-TextFile $infPath
    if (-not $text) { return $null }
    if ($text -notmatch '(?im)^\s*Class\s*=\s*Printer' -and $text -notmatch '(?i)4D36E979-E325-11CE-BFC1-08002BE10318') { return $null }
    $sec = Get-InfSections $text
    $strings = @{}
    foreach ($name in @('strings.0412', 'strings')) {
        if ($sec.ContainsKey($name)) {
            foreach ($l in $sec[$name]) { if ($l -match '^([^=]+?)\s*=\s*"?(.*?)"?\s*$') { $k = $Matches[1].Trim().ToLower(); if (-not $strings.ContainsKey($k)) { $strings[$k] = $Matches[2] } } }
        }
    }
    return (New-Obj @{ Sec = $sec; Strings = $strings })
}

# 제조사 줄에 NTx86/NTamd64 같은 구분 표시가 있는지
function Test-InfDecorated($inf) {
    if (-not $inf.Sec.ContainsKey('manufacturer')) { return $false }
    return (@($inf.Sec['manufacturer'] | Where-Object { $_ -match '=.*,\s*nt(x86|amd64|arm64|ia64)' }).Count -gt 0)
}

# INF 하나에서 이 PC(32/64비트)에 맞는 프린터 모델 이름 목록
function Get-InfPrinterModels([string]$infPath) {
    $inf = Read-PrinterInf $infPath
    if (-not $inf) { return @() }
    $os = Get-OsInfo
    $arch = if ($os.IsArm) { 'ntarm64' } elseif ($os.Is64) { 'ntamd64' } else { 'ntx86' }
    return @(Get-InfArchModels $inf $arch ([bool]$os.Is64))
}

function Get-InfArchModels($inf, [string]$arch, [bool]$is64) {
    $sec = $inf.Sec; $strings = $inf.Strings
    $models = New-Object System.Collections.ArrayList
    if (-not $sec.ContainsKey('manufacturer')) { return @() }
    foreach ($l in $sec['manufacturer']) {
        if ($l -notmatch '=') { continue }
        $right = $l.Substring($l.IndexOf('=') + 1).Split(',')
        $base = $right[0].Trim().ToLower()
        $decos = @($right | Select-Object -Skip 1 | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
        $candidates = New-Object System.Collections.ArrayList
        foreach ($d in $decos) { if ($d.StartsWith($arch)) { [void]$candidates.Add("$base.$d") } }
        if ($candidates.Count -eq 0 -and -not $is64) { [void]$candidates.Add($base) }        # 32비트 옛날 INF
        if ($candidates.Count -eq 0 -and $decos.Count -eq 0) { [void]$candidates.Add($base) }   # 장식 없는 INF
        foreach ($c in $candidates) {
            if (-not $sec.ContainsKey($c)) { continue }
            foreach ($ml in $sec[$c]) {
                if ($ml -notmatch '^(.+?)\s*=') { continue }
                $name = Resolve-InfString $Matches[1] $strings
                if ($name -match '^\{[0-9A-Fa-f-]+\}$') { continue }   # 모델이 아니라 내부 GUID
                if ($name -and -not ($models -contains $name)) { [void]$models.Add($name) }
            }
        }
    }
    return @($models)
}

function Find-DriverInfs {
    $result = New-Object System.Collections.ArrayList
    foreach ($dir in (Get-DriverFolders)) {
        Write-Host "  $dir 검색 중..." -ForegroundColor DarkGray
        foreach ($f in @(Get-FilesSafe @($dir) | Where-Object { $_.Extension -eq '.inf' })) {
            foreach ($m in (Get-InfPrinterModels $f.FullName)) {
                [void]$result.Add((New-Obj @{ Model = $m; Inf = $f.FullName; Folder = $f.Directory.Name }))
            }
        }
    }
    return @($result)
}

function Get-InstalledDriverNames {
    $os = Get-OsInfo
    $envPattern = if ($os.Is64) { 'x64' } else { 'x86|Intel' }
    $names = New-Object System.Collections.ArrayList
    foreach ($d in (Get-Wmi Win32_PrinterDriver)) {
        $parts = ([string]$d.Name).Split(',')
        if ($parts.Count -gt 2 -and $parts[2] -notmatch $envPattern) { continue }
        if (-not ($names -contains $parts[0])) { [void]$names.Add($parts[0]) }
    }
    return @($names | Sort-Object)
}

function Install-DriverFromInf([string]$inf, [string]$model) {
    Write-Host " 드라이버 설치 중: $model" -ForegroundColor Cyan
    $os = Get-OsInfo
    if ($os.IsWin8Up) {
        try {
            & pnputil.exe /add-driver "$inf" 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) { & pnputil.exe -a "$inf" 2>&1 | Out-Null }
            Add-PrinterDriver -Name $model -ErrorAction Stop
            return $true
        } catch { Write-Host "  (기본 방식 실패, 다른 방식으로 다시 시도: $($_.Exception.Message))" -ForegroundColor DarkGray }
    }
    # XP ~ 11 공통: printui
    $p = Start-Process rundll32.exe -ArgumentList @('printui.dll,PrintUIEntry', '/ia', '/m', "`"$model`"", '/f', "`"$inf`"") -Wait -PassThru
    Start-Sleep -Seconds 2
    return ((Get-InstalledDriverNames) -contains $model)
}

# ---------------------------------------------------------------- 포트 / 프린터 만들기
function New-TcpIpPort([string]$ip, [bool]$useLpr = $false) {
    $name = "IP_$ip"
    $exists = @(Get-Wmi Win32_TCPIPPrinterPort "Name='$name'").Count -gt 0
    if ($exists) { return $name }
    if ((Get-OsInfo).IsWin8Up -and -not $useLpr) {
        try { Add-PrinterPort -Name $name -PrinterHostAddress $ip -ErrorAction Stop; return $name } catch { }
    }
    $c = Get-WmiClassWithPrivileges 'Win32_TCPIPPrinterPort'
    $port = $c.CreateInstance()
    $port.Name = $name
    $port.HostAddress = $ip
    if ($useLpr) { $port.Protocol = 2; $port.Queue = 'lp'; $port.PortNumber = 515 } else { $port.Protocol = 1; $port.PortNumber = 9100 }
    $port.SNMPEnabled = $false
    [void]$port.Put()
    return $name
}

function New-PrinterQueue([string]$name, [string]$driver, [string]$port) {
    if ((Get-OsInfo).IsWin8Up) {
        try { Add-Printer -Name $name -DriverName $driver -PortName $port -ErrorAction Stop; return } catch { }
    }
    $c = Get-WmiClassWithPrivileges 'Win32_Printer'
    $p = $c.CreateInstance()
    $p.DriverName = $driver
    $p.PortName = $port
    $p.DeviceID = $name
    $p.Network = $false
    $p.Shared = $false
    [void]$p.Put()
}

function Get-PrinterWmi([string]$name) {
    $n = $name.Replace('\', '\\').Replace("'", "\'")
    $p = Get-Wmi Win32_Printer "Name='$n'" | Select-Object -First 1
    if ($p) { $p.PSBase.Scope.Options.EnablePrivileges = $true }
    return $p
}

function Get-UniquePrinterName([string]$base) {
    $names = @(Get-Wmi Win32_Printer | ForEach-Object { [string]$_.Name })
    if (-not ($names -contains $base)) { return $base }
    for ($i = 2; $i -lt 50; $i++) { $n = "$base ($i)"; if (-not ($names -contains $n)) { return $n } }
    return "$base $(Get-Random)"
}

function Select-FromList($items, [string]$prompt) {
    $arr = @($items)
    for ($i = 0; $i -lt $arr.Count; $i++) { Write-Host ('  {0,3}. {1}' -f ($i + 1), $arr[$i]) }
    $a = Read-Host $prompt
    if ($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le $arr.Count) { return $arr[[int]$a - 1] }
    return $null
}

# 드라이버 고르기 (설치 마법사, USB 프린터 설치 공통). 취소하면 $null
function Select-InstallDriver([string]$Model) {
    Write-Host ''
    Write-Host ' 2) 드라이버 선택' -ForegroundColor White
    Write-Host '    1. USB "드라이버" 폴더에서 찾기 (제조사 드라이버, 권장)'
    Write-Host '    2. 이 PC에 이미 설치된 드라이버 중에서 고르기'
    Write-Host '    3. Windows 프린터 추가 창으로 직접 설치'
    $how = Read-Host '    번호'
    $driver = $null
    if ($how -eq '1') {
        $infs = @(Find-DriverInfs)
        if ($infs.Count -eq 0) {
            Write-Host '    드라이버를 찾지 못했습니다. USB 최상위에 "드라이버" 폴더를 만들고, 제조사 드라이버 압축을 풀어 넣어 주세요.' -ForegroundColor Yellow
            return
        }
        # 모델 이름이 비슷한 것을 위로
        $key = if ($Model) { ($Model -replace '[^A-Za-z0-9]', '').ToLower() } else { '' }
        $scored = @($infs | Sort-Object @{ Expression = { $m = ($_.Model -replace '[^A-Za-z0-9]', '').ToLower(); if ($key -and ($key.Contains($m) -or $m.Contains($key))) { 0 } else { 1 } } }, Model)
        $shown = @($scored | Select-Object -First 40)
        $labels = @($shown | ForEach-Object { "$($_.Model)   [$($_.Folder)]" })
        $pick = Select-FromList $labels '    설치할 모델 번호'
        if (-not $pick) { Write-Host '    취소했습니다.'; return }
        $chosen = $shown[[array]::IndexOf($labels, $pick)]
        if (-not (Install-DriverFromInf $chosen.Inf $chosen.Model)) { Write-Host '    드라이버 설치에 실패했습니다. 32/64비트가 맞는 드라이버인지 확인하세요.' -ForegroundColor Red; return }
        $driver = $chosen.Model
        Write-WorkLog "드라이버 설치: $driver"
    } elseif ($how -eq '2') {
        $names = @(Get-InstalledDriverNames)
        $driver = Select-FromList $names '    드라이버 번호'
        if (-not $driver) { Write-Host '    취소했습니다.'; return }
    } elseif ($how -eq '3') {
        Start-Process rundll32.exe 'printui.dll,PrintUIEntry /il'; return
    } else { Write-Host '    취소했습니다.'; return }
    return $driver
}

function Invoke-PrinterInstall([string]$Ip, [string]$Model) {
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    Write-Host ''
    Write-Host ' ===== 프린터 설치 마법사 =====' -ForegroundColor White
    Write-Host ' (네트워크 프린터를 IP로 설치합니다. USB 프린터는 케이블을 꽂으면 Windows가 자동으로 잡거나, 아래 "Windows 프린터 추가 창"을 쓰세요.)' -ForegroundColor DarkGray

    # 1. IP
    if (-not $Ip) {
        $Ip = (Read-Host ' 1) 프린터 IP (예: 192.168.0.50, U = USB 프린터, W = Windows 프린터 추가 창 열기)').Trim()
        if ($Ip -match '^[Uuㅕ]$') { Invoke-UsbPrinterInstall; return }
        if ($Ip -match '^[Wwㅈ]$') { Start-Process rundll32.exe 'printui.dll,PrintUIEntry /il'; return }
    } else { Write-Host " 1) 프린터 IP: $Ip" }
    if ($Ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { Write-Host ' IP 형식이 아닙니다.' -ForegroundColor Red; return }

    Write-Host '    연결 확인 중...' -ForegroundColor DarkGray
    $open = Find-OpenPorts @($Ip) @(9100, 515, 631) 1500 10
    $ports = if ($open.ContainsKey($Ip)) { @($open[$Ip]) } else { @() }
    $useLpr = $false
    if ($ports -contains 9100) { Write-Host '    RAW(9100) 포트로 연결합니다.' -ForegroundColor Green }
    elseif ($ports -contains 515) { Write-Host '    LPR(515) 포트로 연결합니다.' -ForegroundColor Green; $useLpr = $true }
    elseif ($ports.Count -gt 0) {
        Write-Host '    이 프린터는 IPP(631)만 열려 있습니다. Windows 프린터 추가 창에서 "IP 주소로 추가"를 쓰세요.' -ForegroundColor Yellow
        Start-Process rundll32.exe 'printui.dll,PrintUIEntry /il'; return
    } else {
        $ping = Test-Ping $Ip
        Write-Host ("    프린터가 응답하지 않습니다 (ping: {0}). 전원·케이블·IP를 확인하세요." -f $(if ($ping) { '응답함' } else { '응답 없음' })) -ForegroundColor Yellow
        $use = Test-IpUse $Ip $null 3
        if ($use.State -eq 'used' -or $use.State -eq 'conflict') { Write-Host '    [주의] 이 IP는 다른 기기가 쓰고 있을 수 있습니다. 프린터 화면에서 IP를 다시 확인하세요 (빈 IP 찾기: 4-15).' -ForegroundColor Yellow }
        if (-not (Test-Yes (Read-Host '    그래도 RAW(9100)로 설치를 계속할까요? (Y/N)'))) { return }
    }
    if ($ports.Count) {
        if ((Test-IpUse $Ip $null 5).State -eq 'conflict') {
            Write-Host "    [문제] $Ip 를 두 기기가 같이 쓰고 있습니다 (IP 충돌). 이대로 설치하면 인쇄가 되다 안 되다 합니다." -ForegroundColor Red
            Write-Host '    프린터에 비어 있는 IP를 준 뒤 설치하는 것이 좋습니다 (빈 IP 찾기: 4-15).' -ForegroundColor Yellow
            if (-not (Test-Yes (Read-Host '    그래도 이 IP로 설치할까요? (Y/N)'))) { return }
        }
    }
    if (-not $Model) {
        $snmp = Get-PrinterSnmpInfo $Ip
        if ($snmp -and $snmp.Model) { $Model = $snmp.Model; Write-Host "    프린터 모델: $Model" -ForegroundColor Green }
    }

    # 2. 드라이버
    $driver = Select-InstallDriver $Model
    if (-not $driver) { return }

    # 3. 이름
    $defName = Get-UniquePrinterName $driver
    $name = Read-Host "  3) 프린터 이름 (엔터 = $defName)"
    if (Test-Blank $name) { $name = $defName } else { $name = Get-UniquePrinterName $name.Trim() }

    # 4. 설치
    try {
        Write-Host ' 4) 설치 중...' -ForegroundColor Cyan
        $port = New-TcpIpPort $Ip $useLpr
        New-PrinterQueue $name $driver $port
        Start-Sleep -Seconds 1
        $p = Get-PrinterWmi $name
        if (-not $p) { throw '프린터가 만들어지지 않았습니다.' }
        Write-Host "    설치 완료: $name ($port)" -ForegroundColor Green
        Write-WorkLog "프린터 설치: $name / $Ip / $driver"
    } catch {
        Write-Host "    설치 실패: $($_.Exception.Message)" -ForegroundColor Red
        return
    }

    # 5. 기본 프린터 / 테스트 페이지
    if (Test-Yes (Read-Host ' 5) 기본 프린터로 지정할까요? (Y/N)')) {
        try { [void]$p.SetDefaultPrinter(); Write-Host '    기본 프린터로 지정했습니다.' -ForegroundColor Green; Write-WorkLog "기본 프린터 지정: $name" } catch { Write-Host "    실패: $($_.Exception.Message)" -ForegroundColor Red }
    }
    $testRes = '안 함'
    if (Test-Yes (Read-Host ' 6) 테스트 페이지를 인쇄할까요? (Y/N)')) {
        $testRes = if (Send-PrinterTestPage $name) { '완료' } else { '확인 필요' }
    }

    # 7. 설치 기록 카드 (USB에 저장만 함), 8. 다른 PC용 설정 저장
    Write-Host ' 7) 설치 기록 카드' -ForegroundColor White
    [void](New-InstallCard $name $testRes)
    if (Test-Yes (Read-Host ' 8) 다른 PC에도 같은 프린터를 설치하나요? 설정을 USB에 저장하면 메뉴 4-5로 바로 설치됩니다 (Y/N)')) { [void](Save-PrinterProfile $name) }
    Write-Host ' 떠나기 전에 메뉴 4-13(설치 마무리 점검)으로 빠뜨린 것이 없는지 확인하세요.' -ForegroundColor DarkGray
}

# ---------------------------------------------------------------- 연결 방식 바꾸기 (WSD 등 → 고정 IP 포트)
function Invoke-PrinterPortChange {
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    $list = @(Get-PrinterData | Where-Object { $_.Type -ne '가상/소프트웨어' -and $_.Type -ne '공유(서버)' })
    if ($list.Count -eq 0) { Write-Host ' 바꿀 수 있는 프린터가 없습니다.' -ForegroundColor Yellow; return }
    Write-Host ''
    Write-Host ' 프린터를 고정 IP(표준 TCP/IP) 포트로 바꿉니다. WSD 연결이 자주 끊길 때 효과가 좋습니다.' -ForegroundColor DarkGray
    for ($i = 0; $i -lt $list.Count; $i++) { Write-Host ('  {0}. {1}  [{2}, {3}]' -f ($i + 1), $list[$i].Name, $list[$i].Type, $list[$i].Port) }
    $a = Read-Host ' 바꿀 프린터 번호'
    if ($a -notmatch '^\d+$' -or [int]$a -lt 1 -or [int]$a -gt $list.Count) { Write-Host ' 취소했습니다.'; return }
    $target = $list[[int]$a - 1]
    $ip = (Read-Host ' 프린터 IP (모르면 엔터 → 네트워크에서 찾기)').Trim()
    if (-not $ip) {
        $found = @(Find-NetworkPrinters)
        if ($found.Count -eq 0) { Write-Host ' 찾지 못했습니다. 프린터 설정 화면이나 네트워크 설정 인쇄물에서 IP를 확인하세요.' -ForegroundColor Yellow; return }
        $ip = Select-FromList @($found | ForEach-Object { "$($_.IP)  $($_.Model)" }) ' IP 번호'
        if (-not $ip) { return }
        $ip = $ip.Split(' ')[0]
    }
    if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { Write-Host ' IP 형식이 아닙니다.' -ForegroundColor Red; return }
    Write-Host ' 참고: 공유기가 프린터 IP를 바꾸지 않도록, 프린터나 공유기에서 IP를 고정해 두는 것이 좋습니다.' -ForegroundColor Yellow
    try {
        if (-not (Switch-PrinterToIp $target.Name $ip)) { Write-Host ' 바꾸지 않았습니다.' }
    } catch { Write-Host " 실패: $($_.Exception.Message)" -ForegroundColor Red }
}

# ---------------------------------------------------------------- 테스트 페이지 인쇄 (XP ~ 11)
function Get-PrinterJobs([string]$name) {
    $prefix = "$name,"
    return @(Get-Wmi Win32_PrintJob | Where-Object { ([string]$_.Name).StartsWith($prefix) })
}

# Windows 표준 테스트 페이지를 보내고, 대기열을 30초 동안 지켜보며 결과를 알려 줍니다.
function Send-PrinterTestPage([string]$name) {
    $p = Get-PrinterWmi $name
    if (-not $p) { Write-Host "    '$name' 프린터를 찾지 못했습니다." -ForegroundColor Red; return $false }

    if ($p.WorkOffline) {
        Write-Host '    이 프린터는 "오프라인으로 프린터 사용"이 켜져 있어 인쇄물이 대기열에 쌓이기만 합니다.' -ForegroundColor Yellow
        if (Test-Yes (Read-Host '    오프라인 사용을 끄고 인쇄할까요? (Y/N)')) {
            try { $p.WorkOffline = $false; [void]$p.Put(); $p = Get-PrinterWmi $name; Write-Host '    오프라인 사용을 껐습니다.' -ForegroundColor Green; Write-WorkLog "프린터 오프라인 사용 해제: $name" }
            catch { Write-Host "    오프라인 사용을 끄지 못했습니다: $($_.Exception.Message)" -ForegroundColor Red }
        }
    }

    $before = @{}
    foreach ($j in (Get-PrinterJobs $name)) { $before[[string]$j.JobId] = $true }
    if ($before.Count) { Write-Host "    참고: 이 프린터 대기열에 이미 문서 $($before.Count)개가 있습니다. 앞 문서가 막혀 있으면 테스트 페이지도 안 나옵니다 (메뉴 4-7)." -ForegroundColor Yellow }

    try { $r = $p.PrintTestPage() } catch { Write-Host "    보내지 못했습니다: $($_.Exception.Message)" -ForegroundColor Red; return $false }
    if ($r -and $r.ReturnValue -ne 0) { Write-Host "    보내지 못했습니다 (오류 코드 $($r.ReturnValue))." -ForegroundColor Red; return $false }
    if ([string]$p.DriverName -match 'PDF|XPS|OneNote') { Write-Host '    가상 프린터입니다. 저장 창이 뜨면 파일로 저장됩니다.' -ForegroundColor DarkGray }
    Write-Host '    테스트 페이지를 보냈습니다. 인쇄 상태를 확인하는 중 (최대 30초)' -NoNewline -ForegroundColor Cyan

    $seen = $false; $problem = ''; $waiting = $false
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Seconds 1
        Write-Host '.' -NoNewline
        $jobs = @(Get-PrinterJobs $name | Where-Object { -not $before.ContainsKey([string]$_.JobId) })
        if ($jobs.Count) {
            $seen = $true
            $st = [string]$jobs[0].JobStatus
            if ($st -match 'Error|Offline|Paper|Blocked|Intervention|Paused|Deleting|오류|오프라인|용지|일시') { $problem = $st; break }
            if ($i -eq 29) { $waiting = $true }
        } elseif ($seen -or $i -ge 2) { break }   # 대기열에서 빠짐 = 프린터로 넘어감
    }
    Write-Host ''

    $ps = Get-PrinterWmi $name
    $pst = if ($ps) { [int]$ps.PrinterStatus } else { 0 }
    if ($problem) {
        Write-Host "    [문제] 인쇄 대기열 상태: $problem" -ForegroundColor Red
        Write-Host '    프린터 전원, 용지·잉크, 케이블/네트워크를 확인하세요. 계속 막히면 메뉴 4-7(인쇄 막힘 해결).' -ForegroundColor Yellow
        Write-WorkLog "테스트 페이지 인쇄: $name - 문제 ($problem)"
        return $false
    }
    if ($waiting) {
        Write-Host '    [대기 중] 30초가 지나도 대기열에 남아 있습니다.' -ForegroundColor Yellow
        Write-Host '    프린터가 꺼져 있거나 연결이 끊겼을 수 있습니다. 확인 뒤에도 안 나오면 메뉴 4-7(인쇄 막힘 해결).' -ForegroundColor Yellow
        Write-WorkLog "테스트 페이지 인쇄: $name - 대기열에 남음"
        return $false
    }
    if ($pst -eq 7 -or ($ps -and $ps.WorkOffline)) {
        Write-Host '    [확인 필요] 보냈지만 프린터가 오프라인으로 표시됩니다. 전원과 연결을 확인하세요.' -ForegroundColor Yellow
        Write-WorkLog "테스트 페이지 인쇄: $name - 보냄 (프린터 오프라인 표시)"
        return $false
    }
    Write-Host '    [완료] 프린터로 넘어갔습니다. 종이가 나오는지 확인하세요.' -ForegroundColor Green
    Write-WorkLog "테스트 페이지 인쇄: $name"
    return $true
}

function Invoke-TestPrint {
    $list = @(Get-PrinterData)
    if ($list.Count -eq 0) { Write-Host ' 설치된 프린터가 없습니다. 메뉴 4-4로 설치하세요.' -ForegroundColor Yellow; return }
    Write-Host ''
    for ($i = 0; $i -lt $list.Count; $i++) {
        $x = $list[$i]
        $extra = @()
        if ($x.Default) { $extra += '기본' }
        if ($x.Address) { $extra += "$($x.Address) $($x.Ping)" }
        if ($x.Queued) { $extra += "대기 문서 $($x.Queued)개" }
        $color = if ($x._Level -eq 'bad') { 'Red' } elseif ($x._Level -eq 'warn') { 'Yellow' } else { 'White' }
        Write-Host ('  {0}. {1}  [{2}, {3}{4}]' -f ($i + 1), $x.Name, $x.Type, $x.Status, $(if ($extra.Count) { ', ' + ($extra -join ', ') } else { '' })) -ForegroundColor $color
    }
    $a = Read-Host ' 인쇄할 프린터 번호 (예: 1 또는 1,3 / 엔터 = 기본 프린터 / 0 = 취소)'
    $targets = @()
    if (Test-Blank $a) {
        $targets = @($list | Where-Object { $_.Default })
        if ($targets.Count -eq 0) { Write-Host ' 기본 프린터가 없습니다. 번호를 고르세요.' -ForegroundColor Yellow; return }
    } else {
        foreach ($n in (Read-Numbers $a $list.Count)) { $targets += $list[$n - 1] }
    }
    if ($targets.Count -eq 0) { Write-Host ' 취소했습니다.'; return }
    foreach ($x in $targets) {
        Write-Host ''
        Write-Host " [$($x.Name)]" -ForegroundColor White
        if ($x.Ping -eq '응답 없음') {
            Write-Host "    프린터($($x.Address))가 네트워크에서 응답하지 않습니다. 전원·케이블·IP를 확인하세요." -ForegroundColor Yellow
            if (-not (Test-Yes (Read-Host '    그래도 보낼까요? (Y/N)'))) { continue }
        }
        [void](Send-PrinterTestPage $x.Name)
    }
}
# ---------------------------------------------------------------- 인쇄 문제 자동 진단 (XP ~ 11)
# 원인을 찾아 보여 주고, 고칠 수 있는 것은 하나씩 물어본 뒤에만 고칩니다.

$PrinterErrorText = @{ 3 = '용지 부족'; 4 = '용지 없음'; 5 = '토너/잉크 부족'; 6 = '토너/잉크 없음'; 7 = '덮개 열림'; 8 = '용지 걸림'; 9 = '오프라인'; 10 = '서비스(점검) 필요'; 11 = '출력함 가득 참' }

function New-Finding([string]$level, [string]$text, [string]$fixLabel = '', $fix = $null, $arg = $null) {
    New-Obj @{ Level = $level; Text = $text; FixLabel = $fixLabel; Fix = $fix; Arg = $arg }
}

# 모델 번호(G6000, M404 등)가 겹치면 같은 기종으로 봅니다.
function Get-ModelTokens([string]$s) {
    return @([regex]::Matches(([string]$s).ToLower(), '[a-z]*\d+[a-z0-9]*') | ForEach-Object { $_.Value } |
             Where-Object { ($_.Length -ge 3 -and $_ -match '[a-z]') -or $_.Length -ge 4 })
}
function Test-ModelMatch([string]$a, [string]$b) {
    foreach ($x in (Get-ModelTokens $a)) { foreach ($y in (Get-ModelTokens $b)) { if ($x.StartsWith($y) -or $y.StartsWith($x)) { return $true } } }
    return $false
}

function Set-PrinterPortName([string]$name, [string]$port) {
    if ((Get-OsInfo).IsWin8Up) {
        try { Set-Printer -Name $name -PortName $port -ErrorAction Stop; return } catch { }
    }
    $p = Get-PrinterWmi $name
    $p.PortName = $port
    [void]$p.Put()
}

# Windows 범용 드라이버는 WSD/IPP 연결용이라, IP(9100) 포트로 바꾸면 인쇄가 깨지거나 안 나올 수 있습니다.
function Test-ClassDriver([string]$driver) { return ($driver -match 'Class Driver') }

# 프린터를 IP 포트로 바꾸기. 테스트 인쇄가 이상하면 원래 포트로 되돌립니다. 반환: 바꿨으면 $true
function Switch-PrinterToIp([string]$name, [string]$ip, [bool]$useLpr = $false, [bool]$askTest = $true) {
    $p = Get-PrinterWmi $name
    $old = [string]$p.PortName
    if (Test-ClassDriver ([string]$p.DriverName)) {
        Write-Host "    [주의] 이 프린터는 Windows 범용 드라이버($($p.DriverName))를 씁니다. IP 포트로 바꾸면 인쇄가 깨지거나 안 나올 수 있습니다." -ForegroundColor Yellow
        Write-Host '    제조사 드라이버를 받아 메뉴 4-4에서 IP로 새로 설치하는 것이 안전합니다.' -ForegroundColor Yellow
        if (-not (Test-Yes (Read-Host '    그래도 바꿀까요? (Y/N)'))) { return $false }
    }
    $port = New-TcpIpPort $ip $useLpr
    Set-PrinterPortName $name $port
    Write-Host "    완료: '$name' → $port (전: $old)" -ForegroundColor Green
    Write-WorkLog "프린터 포트 변경: $name $old → $port"
    Write-Host '    공유기나 프린터에서 IP를 고정해 두면 다시 바뀌지 않습니다 (4-14의 3번).' -ForegroundColor Yellow
    if ($askTest -and (Test-Yes (Read-Host '    테스트 페이지를 인쇄할까요? (Y/N)'))) {
        [void](Send-PrinterTestPage $name)
        if ($old -ne $port -and ([string](Read-Host '    종이가 제대로 나왔나요? N이면 원래 연결로 되돌립니다 (Y/N)')) -match '^\s*(n|no|아니|ㅜ)') {
            Set-PrinterPortName $name $old
            Write-Host "    원래 연결($old)로 되돌렸습니다." -ForegroundColor Yellow
            Write-WorkLog "프린터 포트 되돌림: $name → $old"
            return $false
        }
    }
    return $true
}

function Test-VirtualPrinter($p) {
    return ([string]$p.DriverName -match 'PDF|XPS|OneNote|Fax') -or ([string]$p.PortName -match '^(PORTPROMPT:|nul:|SHRFAX:|XPS|PDF)')
}

# 네트워크에서 같은 기종을 찾아 새 IP로 연결 (IP가 바뀐 프린터, WSD 프린터용)
# 조치 블록은 클로저 대신 인자($a)를 받습니다 (GetNewClosure는 이 프로그램의 함수를 못 봄)
$RelinkFix = {
        param($a)
        $name = $a.Name; $drv = $a.Driver
        $found = @(Find-NetworkPrinters)
        $hits = @($found | Where-Object { (Test-ModelMatch ([string]$_.Model) $name) -or (Test-ModelMatch ([string]$_.Model) $drv) })
        $pick = $null
        if ($hits.Count -eq 1) { $pick = $hits[0]; Write-Host "    찾았습니다: $($pick.IP) ($($pick.Model))" -ForegroundColor Green }
        elseif ($hits.Count -gt 1) {
            Write-Host '    같은 기종이 여러 대 있습니다.' -ForegroundColor Yellow
            $label = Select-FromList @($hits | ForEach-Object { "$($_.IP)  $($_.Model)  시리얼 $($_.Serial)" }) '    연결할 번호'
            if ($label) { $pick = $hits | Where-Object { $label.StartsWith($_.IP + ' ') } | Select-Object -First 1 }
        } elseif ($found.Count) {
            Write-Host '    같은 기종을 찾지 못했습니다. 찾은 프린터:' -ForegroundColor Yellow
            $label = Select-FromList @($found | ForEach-Object { "$($_.IP)  $($_.Model)" }) '    그래도 연결할 번호 (엔터 = 취소)'
            if ($label) { $pick = $found | Where-Object { $label.StartsWith($_.IP + ' ') } | Select-Object -First 1 }
        } else {
            Write-Host '    네트워크에서 프린터를 찾지 못했습니다. 프린터 전원과 네트워크 연결(케이블·Wi-Fi)을 확인하세요.' -ForegroundColor Yellow
        }
        if (-not $pick) { return $false }
        if (-not (Test-Yes (Read-Host "    '$name'을(를) $($pick.IP)로 연결할까요? (Y/N)"))) { return $false }
        return (Switch-PrinterToIp $name $pick.IP ((-not $pick.Raw) -and $pick.Lpr) $false)
}

# PC 전체(스풀러, 네트워크, 기본 프린터 설정) 점검
function Get-PrintSystemFindings {
    $f = New-Object System.Collections.ArrayList
    $sp = Get-SpoolerInfo
    if (-not $sp.Running) {
        $fix = {
            if ((Get-SpoolerInfo).StartType -eq 'Disabled') { Set-Service Spooler -StartupType Automatic }
            Start-Service Spooler -ErrorAction Stop
            return $true
        }
        [void]$f.Add((New-Finding 'bad' "인쇄 스풀러(인쇄 서비스)가 멈춰 있습니다 (상태: $($sp.Status), 시작 유형: $($sp.StartType)) - 모든 인쇄가 안 됩니다" '스풀러 시작 (사용 안 함이면 자동으로 변경)' $fix))
    } else {
        [void]$f.Add((New-Finding 'ok' '인쇄 스풀러: 실행 중'))
        $allJobs = @(Get-Wmi Win32_PrintJob).Count
        if ($sp.SpoolFiles -gt 0 -and $allJobs -eq 0) {
            [void]$f.Add((New-Finding 'warn' "스풀 폴더에 주인 없는 파일 $($sp.SpoolFiles)개가 남아 있습니다 (인쇄 막힘 원인일 수 있음)" '인쇄 막힘 해결 실행 (메뉴 4-7과 같음)' { Repair-Spooler; return $true }))
        }
    }
    if (@(Get-NetworkInfo | Where-Object { $_.Gateway }).Count -eq 0) {
        [void]$f.Add((New-Finding 'bad' '이 PC가 네트워크에 연결되어 있지 않습니다 - 네트워크 프린터는 인쇄할 수 없습니다'))
    }
    if (Test-Win10Up) {
        $h = Get-UserHive
        $key = "$h\Software\Microsoft\Windows NT\CurrentVersion\Windows"
        $v = Get-RegValue $key 'LegacyDefaultPrinterMode'
        if ($null -eq $v -or [int]$v -ne 1) {
            $fix = { param($k) Set-OptReg $k 'LegacyDefaultPrinterMode' 1 'DWord' '기본 프린터 자동 변경 끄기'; return $true }
            [void]$f.Add((New-Finding 'warn' 'Windows가 기본 프린터를 자동으로 바꾸는 기능이 켜져 있습니다 (마지막에 쓴 프린터가 기본이 되어 엉뚱한 곳으로 인쇄될 수 있음)' '자동 변경 끄기 (메뉴 3-6으로 되돌리기 가능)' $fix $key))
        }
    }
    $bad = @(Get-ProblemDevices | Where-Object { $_._Level -eq 'bad' })
    if ($bad.Count) { [void]$f.Add((New-Finding 'bad' "문제 있는 프린터/USB 장치: $(Join-Names $bad 'Name') ($(Join-Names $bad 'Reason')) - 드라이버를 다시 설치해야 할 수 있습니다")) }
    return @($f)
}

function Get-SupplyFindings($snmp) {
    foreach ($s in @($snmp.Supplies | Where-Object { $_._Level -eq 'bad' -or $_._Level -eq 'warn' })) {
        $lv = $s._Level
        $note = ''
        if ($s.Name -match 'Ink Tank|잉크 ?탱크') { $lv = 'warn'; $note = ' (무한잉크는 실제 탱크 눈금을 확인하세요)' }
        New-Finding $lv "소모품: $($s.Name) $($s.Text)$note"
    }
}

# 프린터 한 대 점검
function Get-PrinterFindings([string]$name) {
    $f = New-Object System.Collections.ArrayList
    $p = Get-PrinterWmi $name
    if (-not $p) { [void]$f.Add((New-Finding 'bad' "'$name' 정보를 읽지 못했습니다.")); return @($f) }
    $drv = [string]$p.DriverName
    $virtual = Test-VirtualPrinter $p

    # 1. 프린터 상태 (Windows가 보는 상태)
    $stateBad = $false
    if ($p.WorkOffline) {
        $fix = { param($n) $x = Get-PrinterWmi $n; $x.WorkOffline = $false; [void]$x.Put(); return $true }
        [void]$f.Add((New-Finding 'bad' '"오프라인으로 프린터 사용"이 켜져 있습니다 - 인쇄물이 대기열에 쌓이기만 합니다' '오프라인 사용 끄기' $fix $name)); $stateBad = $true
    }
    $ext = [int]$p.ExtendedPrinterStatus
    if ($ext -eq 8) {
        $fix = { param($n) $x = Get-PrinterWmi $n; [void]$x.Resume(); return $true }
        [void]$f.Add((New-Finding 'bad' '프린터가 "일시 중지" 상태입니다' '인쇄 다시 시작' $fix $name)); $stateBad = $true
    } elseif ($ext -eq 7 -and -not $p.WorkOffline) {
        [void]$f.Add((New-Finding 'bad' 'Windows가 프린터를 "오프라인"으로 보고 있습니다 - 프린터 전원과 연결을 확인하세요')); $stateBad = $true
    } elseif ($ext -eq 9 -or $ext -eq 6) {
        [void]$f.Add((New-Finding 'bad' '프린터가 오류/중지 상태입니다 - 프린터 화면의 오류 메시지를 확인하세요')); $stateBad = $true
    }
    $des = [int]$p.DetectedErrorState
    if ($PrinterErrorText.ContainsKey($des)) {
        $lv = if ($des -eq 3 -or $des -eq 5) { 'warn' } else { 'bad' }
        [void]$f.Add((New-Finding $lv "프린터가 알린 문제: $($PrinterErrorText[$des])")); $stateBad = $true
    }
    if (-not $stateBad) { [void]$f.Add((New-Finding 'ok' '프린터 상태: 이상 없음 (Windows 기준)')) }
    if ($virtual) { [void]$f.Add((New-Finding 'warn' "가상 프린터입니다 ($drv) - 종이로 인쇄되지 않고 파일로 저장됩니다")) }

    # 2. 연결
    $port = [string]$p.PortName
    $esc = $port.Replace('\', '\\').Replace("'", "\'")
    $tcp = Get-Wmi Win32_TCPIPPrinterPort "Name='$esc'" | Select-Object -First 1
    if ($tcp) {
        $ip = [string]$tcp.HostAddress
        $pn = [int]$tcp.PortNumber
        if (-not $pn) { $pn = if ([int]$tcp.Protocol -eq 2) { 515 } else { 9100 } }
        Write-Host "  $ip 연결 확인 중..." -ForegroundColor DarkGray
        $open = Find-OpenPorts @($ip) @($pn) 1500 10
        if ($open.ContainsKey($ip)) {
            [void]$f.Add((New-Finding 'ok' "네트워크 연결: $ip 응답함 (인쇄 포트 $pn 열림)"))
            $snmp = Get-PrinterSnmpInfo $ip
            if ($snmp) {
                if ($snmp.Model -and @(Get-ModelTokens $snmp.Model).Count -and @(Get-ModelTokens "$name $drv").Count -and
                    -not (Test-ModelMatch $snmp.Model $name) -and -not (Test-ModelMatch $snmp.Model $drv)) {
                    [void]$f.Add((New-Finding 'warn' "이 IP($ip)의 기기는 '$($snmp.Model)'입니다 - 설치된 프린터와 기종이 달라 보입니다 (IP가 다른 기기로 바뀌었을 수 있음)" '네트워크에서 원래 프린터를 찾아 다시 연결 (30초)' $RelinkFix (New-Obj @{ Name = $name; Driver = $drv })))
                }
                $hs = Get-SnmpValues $ip @('1.3.6.1.2.1.25.3.2.1.5.1')
                if ($hs -and $hs.ContainsKey('1.3.6.1.2.1.25.3.2.1.5.1')) {
                    $d = [int]$hs['1.3.6.1.2.1.25.3.2.1.5.1']
                    if ($d -eq 5) { [void]$f.Add((New-Finding 'bad' '프린터가 스스로 "작동 불가(down)" 상태라고 알립니다 - 프린터 화면의 오류를 확인하세요')) }
                    elseif ($d -eq 3) { [void]$f.Add((New-Finding 'warn' '프린터가 "경고" 상태라고 알립니다 (소모품 부족 등) - 프린터 화면을 확인하세요')) }
                }
                foreach ($x in @(Get-SupplyFindings $snmp)) { [void]$f.Add($x) }
            }
        } else {
            $ping = Test-Ping $ip
            $sub = ($ip.Split('.')[0..2]) -join '.'
            $other = if (-not (Get-LocalSubnets).ContainsKey($sub)) { ' (이 PC와 다른 네트워크 대역입니다)' } else { '' }
            if ($ping) {
                [void]$f.Add((New-Finding 'bad' "$ip 는 응답하지만 인쇄 포트($pn)가 닫혀 있습니다 - 이 IP를 다른 기기가 쓰고 있을 수 있습니다$other" '네트워크에서 프린터를 찾아 다시 연결 (30초)' $RelinkFix (New-Obj @{ Name = $name; Driver = $drv })))
            } else {
                [void]$f.Add((New-Finding 'bad' "프린터($ip)가 응답하지 않습니다$other - 프린터가 꺼졌거나 IP가 바뀌었을 수 있습니다" '네트워크에서 프린터를 찾아 새 IP로 연결 (30초)' $RelinkFix (New-Obj @{ Name = $name; Driver = $drv })))
            }
        }
    } elseif ($port -like 'WSD*') {
        [void]$f.Add((New-Finding 'warn' 'WSD 방식으로 연결되어 있습니다 - 자주 끊기는 방식이라 고정 IP 연결을 권장합니다' '네트워크에서 찾아 고정 IP로 바꾸기 (30초)' $RelinkFix (New-Obj @{ Name = $name; Driver = $drv })))
    } elseif ($port -match '^(USB|DOT4)') {
        $usb = @(Get-Wmi Win32_PnPEntity "DeviceID LIKE 'USBPRINT%'")
        if ($usb.Count -eq 0) {
            [void]$f.Add((New-Finding 'bad' 'USB로 연결된 프린터가 감지되지 않습니다 - 케이블, 프린터 전원, 다른 USB 포트를 확인하세요'))
        } else {
            $mine = @($usb | Where-Object { (Test-ModelMatch ([string]$_.Name) $name) -or (Test-ModelMatch ([string]$_.Name) $drv) })
            if ($mine.Count) { [void]$f.Add((New-Finding 'ok' "USB 연결 감지: $(Join-Names $mine 'Name')")) }
            else { [void]$f.Add((New-Finding 'warn' "USB 프린터($(Join-Names $usb 'Name'))는 연결돼 있지만 이 프린터인지 확실하지 않습니다")) }
        }
    } elseif ($name.StartsWith('\\')) {
        $server = $name.TrimStart('\').Split('\')[0]
        if (Test-Ping $server) { [void]$f.Add((New-Finding 'ok' "프린터를 공유한 PC($server) 응답함")) }
        else { [void]$f.Add((New-Finding 'bad' "프린터를 공유한 PC($server)가 응답하지 않습니다 - 그 PC가 켜져 있는지 확인하세요")) }
    }

    # 3. 드라이버
    if ($drv -match '^Microsoft (IPP|PCL6|PS|XPS) Class|Class Driver') {
        [void]$f.Add((New-Finding 'warn' "Windows 범용 드라이버($drv) 사용 중 - 제조사 드라이버로 바꾸면 안정적입니다 (메뉴 4-4)"))
    } elseif (-not $virtual) { [void]$f.Add((New-Finding 'ok' "드라이버: $drv")) }

    # 4. 대기열
    $jobs = @(Get-PrinterJobs $name)
    if ($jobs.Count) {
        $now = Get-Date
        $ages = @($jobs | ForEach-Object { $t = ConvertFrom-WmiDate $_.TimeSubmitted; if ($t) { ($now - $t).TotalMinutes } })
        $oldest = if ($ages.Count) { [int](($ages | Measure-Object -Maximum).Maximum) } else { 0 }
        $err = @($jobs | Where-Object { [string]$_.JobStatus -match 'Error|Offline|Paper|Blocked|Intervention|Deleting|오류|오프라인|용지' })
        $docs = Limit-Text (Join-Names $jobs 'Document') 80
        if ($err.Count -or $oldest -ge 5) {
            $st = if ($err.Count) { ", 상태: $([string]$err[0].JobStatus)" } else { '' }
            $fix = { param($n) foreach ($j in (Get-PrinterJobs $n)) { $j.PSBase.Scope.Options.EnablePrivileges = $true; [void]$j.Delete() }; return $true }
            [void]$f.Add((New-Finding 'bad' "대기열에 막힌 문서 $($jobs.Count)개 (가장 오래된 것 ${oldest}분 전$st): $docs" '이 프린터의 대기 문서 취소 (고객에게 먼저 알리기)' $fix $name))
        } else {
            [void]$f.Add((New-Finding 'warn' "대기 중인 문서 $($jobs.Count)개 (지금 인쇄 중일 수 있음): $docs"))
        }
    } else { [void]$f.Add((New-Finding 'ok' '대기열: 비어 있음')) }

    # 5. 기본 프린터
    if ($p.Default) { [void]$f.Add((New-Finding 'ok' '기본 프린터로 지정되어 있음')) }
    elseif (-not $virtual) {
        $def = Get-Wmi Win32_Printer 'Default=TRUE' | Select-Object -First 1
        $fix = { param($n) $x = Get-PrinterWmi $n; [void]$x.SetDefaultPrinter(); return $true }
        if ($def -and (Test-VirtualPrinter $def)) {
            [void]$f.Add((New-Finding 'warn' "기본 프린터가 '$($def.Name)'(가상 프린터)입니다 - 그냥 인쇄하면 종이 대신 파일 저장 창이 뜹니다" "'$name'을(를) 기본 프린터로" $fix $name))
        } elseif ($def) {
            [void]$f.Add((New-Finding 'warn' "기본 프린터가 '$($def.Name)'입니다 - 프로그램에서 프린터를 고르지 않으면 그쪽으로 인쇄됩니다" "'$name'을(를) 기본 프린터로" $fix $name))
        } else {
            [void]$f.Add((New-Finding 'warn' '기본 프린터가 없습니다' "'$name'을(를) 기본 프린터로" $fix $name))
        }
    }
    return @($f)
}

function Write-Findings($findings) {
    foreach ($lv in 'ok', 'warn', 'bad') {
        foreach ($x in @($findings | Where-Object { $_.Level -eq $lv })) {
            $tag = switch ($lv) { 'ok' { '[정상]' } 'warn' { '[주의]' } default { '[문제]' } }
            $c = switch ($lv) { 'ok' { 'Green' } 'warn' { 'Yellow' } default { 'Red' } }
            Write-Host "  $tag $($x.Text)" -ForegroundColor $c
        }
    }
}

function Invoke-PrintDiagnosis {
    Write-Host ''
    Write-Host ' ===== 인쇄 문제 자동 진단 =====' -ForegroundColor White
    $list = @(Get-PrinterData)
    $target = $null
    if ($list.Count) {
        for ($i = 0; $i -lt $list.Count; $i++) {
            $x = $list[$i]
            $mark = if ($x.Default) { ' ★기본' } else { '' }
            Write-Host ('  {0}. {1}  [{2}, {3}]{4}' -f ($i + 1), $x.Name, $x.Type, $x.Status, $mark)
        }
        $a = Read-Host ' 인쇄가 안 되는 프린터 번호 (엔터 = 기본 프린터)'
        if (Test-Blank $a) {
            $target = $list | Where-Object { $_.Default } | Select-Object -First 1
            $real = @($list | Where-Object { $_.Type -ne '가상/소프트웨어' })
            if ((-not $target -or $target.Type -eq '가상/소프트웨어') -and $real.Count -eq 1) { $target = $real[0] }
        } elseif ($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le $list.Count) { $target = $list[[int]$a - 1] }
        if (-not $target) { Write-Host ' 취소했습니다.'; return }
    }

    Write-Host ''
    Write-Host ' PC 점검 중...' -ForegroundColor Cyan
    $findings = New-Object System.Collections.ArrayList
    foreach ($x in (Get-PrintSystemFindings)) { [void]$findings.Add($x) }
    if (-not $target) {
        [void]$findings.Add((New-Finding 'bad' '설치된 프린터가 없습니다 - 메뉴 4-3(찾기) → 4-4(설치)'))
    } else {
        Write-Host " '$($target.Name)' 점검 중..." -ForegroundColor Cyan
        foreach ($x in (Get-PrinterFindings $target.Name)) { [void]$findings.Add($x) }
    }

    Write-Host ''
    Write-Host ' ----- 진단 결과 -----' -ForegroundColor White
    Write-Findings $findings
    $bad = @($findings | Where-Object { $_.Level -eq 'bad' }).Count
    $warn = @($findings | Where-Object { $_.Level -eq 'warn' }).Count
    $tname = if ($target) { $target.Name } else { '(프린터 없음)' }
    Write-WorkLog "인쇄 문제 진단: $tname - 문제 $bad, 주의 $warn"

    $fixes = @(@($findings | Where-Object { $_.Fix -and $_.Level -eq 'bad' }) + @($findings | Where-Object { $_.Fix -and $_.Level -ne 'bad' }))   # 찾은 순서대로, 문제 먼저
    if ($fixes.Count) {
        Write-Host ''
        if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 없어 자동으로 고칠 수 없습니다. 프로그램을 다시 실행해서 권한을 허용하세요.' -ForegroundColor Red }
        else {
            Write-Host " 바로 고칠 수 있는 항목 $($fixes.Count)개 - 하나씩 물어봅니다." -ForegroundColor White
            foreach ($x in $fixes) {
                Write-Host ''
                Write-Host "  $($x.Text)" -ForegroundColor $(if ($x.Level -eq 'bad') { 'Red' } else { 'Yellow' })
                if (-not (Test-Yes (Read-Host "   → $($x.FixLabel)? (Y/N)"))) { continue }
                try {
                    $r = & $x.Fix $x.Arg
                    if (@($r) -contains $false) { Write-Host '   하지 않았습니다.' -ForegroundColor DarkGray }
                    else { Write-Host '   [완료]' -ForegroundColor Green; Write-WorkLog "인쇄 진단 조치: $($x.FixLabel) ($tname)" }
                } catch { Write-Host "   [실패] $($_.Exception.Message)" -ForegroundColor Red }
            }
        }
    } elseif ($bad -eq 0 -and $warn -eq 0) {
        Write-Host ''
        Write-Host ' PC 쪽에서는 문제를 찾지 못했습니다. 프린터 화면의 오류, 용지, 토너를 직접 확인하세요.' -ForegroundColor Green
    }
    if ($bad -gt 0 -and @($findings | Where-Object { $_.Level -eq 'bad' -and -not $_.Fix }).Count) {
        Write-Host ''
        Write-Host ' 자동으로 고칠 수 없는 [문제]는 위 안내대로 직접 확인하세요.' -ForegroundColor Yellow
    }
    if ($target -and $target.Type -ne '가상/소프트웨어') {
        Write-Host ''
        if (Test-Yes (Read-Host ' 테스트 페이지로 확인할까요? (Y/N)')) { [void](Send-PrinterTestPage $target.Name) }
    }
}
