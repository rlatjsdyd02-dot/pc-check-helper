# 프린터 도구: 웹 관리 페이지, USB 프린터 설치, 프린터 공유, 안 쓰는 프린터·드라이버 정리
# PowerShell 2.0 (XP) ~ 5.1 (Windows 11) 공통. 바꾸는 작업은 모두 확인 후 진행합니다.

# ================================================================ 웹 관리 페이지
function Open-PrinterWebPage([string]$ip, [string]$model = '') {
    if (-not $ip) { return }
    $open = Find-OpenPorts @($ip) @(80, 443) 1500 10
    $ports = if ($open.ContainsKey($ip)) { @($open[$ip]) } else { @() }
    if ($ports -contains 80) { $url = "http://$ip/" } elseif ($ports -contains 443) { $url = "https://$ip/" }
    else { Write-Host "  $ip 프린터의 웹 관리 페이지(80/443)가 열려 있지 않습니다. 프린터 설정에서 웹 관리(HTTP)가 꺼져 있을 수 있습니다." -ForegroundColor Yellow; return }
    Write-Host "  웹 관리 페이지를 엽니다: $url" -ForegroundColor Green
    if ($url.StartsWith('https')) { Write-Host '  "안전하지 않음" 경고가 나오면 프린터 자체 인증서 때문입니다 - 고급 → 계속 진행.' -ForegroundColor DarkGray }
    Write-Host '  관리자 비밀번호는 프린터 본체 라벨(뒷면·옆면), 설명서, 회사 설치 기록에서 확인하세요.' -ForegroundColor DarkGray
    Write-Host '  초기 비밀번호를 그대로 쓰는 프린터는 고객과 상의해 바꾸고, 바꾼 값은 회사 규정에 맞게 보관하세요.' -ForegroundColor DarkGray
    Start-Process $url
    Write-WorkLog "프린터 웹 관리 페이지 열기: $ip $model"
}

# ================================================================ USB 프린터 설치
# USB 인쇄 장치 인터페이스: 포트 이름(USB001 등), 프린터가 알려 준 이름, 지금 연결돼 있는지
function Get-UsbPrintPorts {
    $base = 'HKLM\SYSTEM\CurrentControlSet\Control\DeviceClasses\{28d78fad-5a12-11d1-ae5b-0000f803a8c2}'
    $rows = New-Object System.Collections.ArrayList
    foreach ($sk in @(Get-RegSubKeyNames $base)) {
        foreach ($sub in @(Get-RegSubKeyNames "$base\$sk")) {
            if ($sub -ne '#') { continue }
            $dp = "$base\$sk\#\Device Parameters"
            $num = Get-RegValue $dp 'Port Number'
            if ($null -eq $num) { continue }
            $bn = [string](Get-RegValue $dp 'Base Name'); if (-not $bn) { $bn = 'USB' }
            $linked = Get-RegValue "$base\$sk\#\Control" 'Linked'
            [void]$rows.Add((New-Obj @{ Port = ('{0}{1:D3}' -f $bn, [int]$num); Desc = [string](Get-RegValue $dp 'Port Description'); Present = ($null -ne $linked -and [int]$linked -eq 1) }))
        }
    }
    return @($rows)
}

function Invoke-UsbPrinterInstall {
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    Write-Host ''
    Write-Host ' ===== USB 프린터 설치 =====' -ForegroundColor White
    $found = @()
    while ($true) {
        Write-Host ' USB로 연결된 프린터를 찾는 중...' -ForegroundColor DarkGray
        $found = @(Get-UsbPrintPorts | Where-Object { $_.Present })
        if ($found.Count) { break }
        Write-Host ' USB 프린터가 보이지 않습니다.' -ForegroundColor Yellow
        Write-Host '  - 프린터 전원과 USB 케이블을 확인하세요 (허브 대신 PC 뒷면 포트 권장).' -ForegroundColor DarkGray
        Write-Host '  - 케이블을 꽂은 직후라면 10초쯤 기다렸다가 다시 찾으세요.' -ForegroundColor DarkGray
        if (-not (Test-Yes (Read-Host ' 다시 찾을까요? (Y/N)'))) { return }
    }
    $printers = @(Get-Wmi Win32_Printer)
    for ($i = 0; $i -lt $found.Count; $i++) {
        $u = $found[$i]
        $q = @($printers | Where-Object { [string]$_.PortName -eq $u.Port } | ForEach-Object { $_.Name })
        $state = if ($q.Count) { "설치됨: $($q -join ', ')" } else { '아직 설치 안 됨' }
        Write-Host ('  {0}. {1}  [{2}]  {3}' -f ($i + 1), $(if ($u.Desc) { $u.Desc } else { '(이름 모름)' }), $u.Port, $state)
    }
    $a = ([string](Read-Host ' 설치할 번호 (엔터 = 취소)')).Trim()
    if ($a -notmatch '^\d+$' -or [int]$a -lt 1 -or [int]$a -gt $found.Count) { Write-Host ' 취소했습니다.'; return }
    $u = $found[[int]$a - 1]
    $exist = @($printers | Where-Object { [string]$_.PortName -eq $u.Port })
    if ($exist.Count) {
        Write-Host " 이미 설치되어 있습니다: $($exist[0].Name)" -ForegroundColor Green
        if (-not (Test-Yes (Read-Host ' 그래도 다른 드라이버로 하나 더 설치할까요? (N = 테스트 페이지만) (Y/N)'))) {
            if (Test-Yes (Read-Host ' 테스트 페이지를 인쇄할까요? (Y/N)')) { [void](Send-PrinterTestPage ([string]$exist[0].Name)) }
            return
        }
    }

    $driver = Select-InstallDriver $u.Desc
    if (-not $driver) { return }
    $defName = Get-UniquePrinterName $driver
    $name = Read-Host "  3) 프린터 이름 (엔터 = $defName)"
    if (Test-Blank $name) { $name = $defName } else { $name = Get-UniquePrinterName $name.Trim() }
    try {
        Write-Host ' 4) 설치 중...' -ForegroundColor Cyan
        New-PrinterQueue $name $driver $u.Port
        Start-Sleep -Seconds 1
        $p = Get-PrinterWmi $name
        if (-not $p) { throw '프린터가 만들어지지 않았습니다.' }
        Write-Host "    설치 완료: $name ($($u.Port))" -ForegroundColor Green
        Write-WorkLog "USB 프린터 설치: $name / $($u.Port) / $driver"
    } catch { Write-Host "    설치 실패: $($_.Exception.Message)" -ForegroundColor Red; return }
    if (Test-Yes (Read-Host ' 5) 기본 프린터로 지정할까요? (Y/N)')) {
        try { [void]$p.SetDefaultPrinter(); Write-Host '    기본 프린터로 지정했습니다.' -ForegroundColor Green; Write-WorkLog "기본 프린터 지정: $name" } catch { Write-Host "    실패: $($_.Exception.Message)" -ForegroundColor Red }
    }
    $testRes = '안 함'
    if (Test-Yes (Read-Host ' 6) 테스트 페이지를 인쇄할까요? (Y/N)')) { $testRes = if (Send-PrinterTestPage $name) { '완료' } else { '확인 필요' } }
    Write-Host ' 7) 설치 기록 카드' -ForegroundColor White
    [void](New-InstallCard $name $testRes)
    Write-Host ' 참고: USB 프린터를 다른 PC에서도 쓰려면 메뉴 4-11 "프린터 공유"를 쓰세요.' -ForegroundColor DarkGray
}

# ================================================================ 프린터 공유
function Get-ShareablePrinters {
    return @(Get-PrinterData | Where-Object { $_.Type -ne '가상/소프트웨어' -and $_.Type -ne '공유(서버)' })
}

function Invoke-PrinterShareMenu {
    Write-Host ''
    Write-Host ' ===== 프린터 공유 =====' -ForegroundColor White
    Write-Host '  1. 이 PC의 프린터를 공유하기 (USB 프린터를 다른 PC에서도 쓰게)'
    Write-Host '  2. 다른 PC의 공유 프린터 연결하기'
    Write-Host '  3. 이 PC의 프린터 공유 끄기'
    $a = ([string](Read-Host '  번호 (엔터 = 취소)')).Trim()
    if (@('1', '2', '3') -notcontains $a) { return }
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    switch ($a) { '1' { Enable-PrinterShare } '2' { Connect-SharedPrinter } '3' { Disable-PrinterShare } }
}

function Enable-PrinterShare {
    $list = @(Get-ShareablePrinters)
    if ($list.Count -eq 0) { Write-Host '  공유할 수 있는 프린터가 없습니다.' -ForegroundColor Yellow; return }
    for ($i = 0; $i -lt $list.Count; $i++) {
        $w = Get-PrinterWmi $list[$i].Name
        $sh = if ($w -and $w.Shared) { "  (이미 공유: $($w.ShareName))" } else { '' }
        Write-Host ('  {0}. {1}  [{2}]{3}' -f ($i + 1), $list[$i].Name, $list[$i].Type, $sh)
    }
    $n = ([string](Read-Host '  공유할 프린터 번호 (엔터 = 취소)')).Trim()
    if ($n -notmatch '^\d+$' -or [int]$n -lt 1 -or [int]$n -gt $list.Count) { Write-Host '  취소했습니다.'; return }
    $name = [string]$list[[int]$n - 1].Name
    $def = (($name -replace '[\\/,!"]', '') -replace '\s+', '')
    if ($def.Length -gt 30) { $def = $def.Substring(0, 30) }
    $share = ([string](Read-Host "  공유 이름 (엔터 = $def, 띄어쓰기 없이)")).Trim()
    if (-not $share) { $share = $def }
    if ($share -match '[\\/,!"\s]') { Write-Host '  공유 이름에는 띄어쓰기와 \ / , ! " 를 쓸 수 없습니다.' -ForegroundColor Red; return }

    $fw = Get-FileSharingFirewall
    $srv = @(Get-Wmi Win32_Service "Name='LanmanServer'")
    $startSrv = -not ($srv.Count -and $srv[0].State -eq 'Running')
    Write-Host ''
    Write-Host ' 아래대로 설정합니다:' -ForegroundColor White
    Write-Host "  - '$name' 공유 켜기 → 주소 \\$env:COMPUTERNAME\$share"
    if ($startSrv) { Write-Host '  - 파일 공유 서비스(Server) 시작' }
    if ($fw -eq 'off') { Write-Host '  - 방화벽에서 파일 및 프린터 공유 허용' }
    if (-not (Test-Yes (Read-Host ' 진행할까요? (Y/N)'))) { Write-Host ' 취소했습니다.'; return }
    try {
        if ($startSrv) { & sc.exe config LanmanServer start= auto | Out-Null; & net.exe start LanmanServer 2>&1 | Out-Null }
        if ((Get-OsInfo).IsWin8Up) { Set-Printer -Name $name -Shared $true -ShareName $share -ErrorAction Stop }
        else { $w = Get-PrinterWmi $name; $w.Shared = $true; $w.ShareName = $share; [void]$w.Put() }
        if ($fw -eq 'off') { Enable-FileSharingFirewall }
    } catch {
        if (([string]$_.FullyQualifiedErrorId + [string]$_.Exception.Message) -match '0x80070bce|3022') { Write-Host '  [실패] 이 프린터는 드라이버 종류상 공유할 수 없습니다 (PDF·XPS 같은 가상 프린터 등). 제조사 드라이버를 쓰는 프린터를 공유하세요.' -ForegroundColor Red }
        else { Write-Host "  [실패] $($_.Exception.Message)" -ForegroundColor Red }
        return
    }
    $w = Get-PrinterWmi $name
    if ($w -and $w.Shared) {
        Write-Host "  [완료] 공유했습니다: \\$env:COMPUTERNAME\$($w.ShareName)" -ForegroundColor Green
        $ips = @(Get-NetworkInfo | Where-Object { $_.Gateway } | ForEach-Object { $_.IPs } | Where-Object { $_ })
        if ($ips.Count) { Write-Host "         (이름으로 안 되면 \\$($ips[0])\$($w.ShareName))" -ForegroundColor Green }
        Write-Host '  다른 PC에서는 이 도구의 4-11 → 2번에 위 주소를 넣으면 연결됩니다.' -ForegroundColor White
        Write-Host '  이 PC가 꺼져 있으면 다른 PC에서 인쇄할 수 없습니다. 공용 네트워크면 공유가 막힐 수 있습니다 (4-10 상태 점검 참고).' -ForegroundColor DarkGray
        Write-WorkLog "프린터 공유: $name → \\$env:COMPUTERNAME\$($w.ShareName)"
    } else { Write-Host '  [실패] 공유가 켜지지 않았습니다.' -ForegroundColor Red }
}

function Disable-PrinterShare {
    $list = @(Get-Wmi Win32_Printer | Where-Object { $_.Shared -and -not $_.Network })
    if ($list.Count -eq 0) { Write-Host '  공유 중인 프린터가 없습니다.' -ForegroundColor Yellow; return }
    for ($i = 0; $i -lt $list.Count; $i++) { Write-Host ('  {0}. {1}  (\\{2}\{3})' -f ($i + 1), $list[$i].Name, $env:COMPUTERNAME, $list[$i].ShareName) }
    $n = ([string](Read-Host '  공유를 끌 프린터 번호 (엔터 = 취소)')).Trim()
    if ($n -notmatch '^\d+$' -or [int]$n -lt 1 -or [int]$n -gt $list.Count) { Write-Host '  취소했습니다.'; return }
    $name = [string]$list[[int]$n - 1].Name
    if (-not (Test-Yes (Read-Host "  '$name' 공유를 끌까요? 이 프린터를 공유로 쓰던 다른 PC는 인쇄할 수 없게 됩니다 (Y/N)"))) { Write-Host '  취소했습니다.'; return }
    try {
        if ((Get-OsInfo).IsWin8Up) { Set-Printer -Name $name -Shared $false -ErrorAction Stop }
        else { $w = Get-PrinterWmi $name; $w.Shared = $false; [void]$w.Put() }
        Write-Host '  [완료] 공유를 껐습니다.' -ForegroundColor Green
        Write-WorkLog "프린터 공유 끔: $name"
    } catch { Write-Host "  [실패] $($_.Exception.Message)" -ForegroundColor Red }
}

function Connect-SharedPrinter {
    $path = ([string](Read-Host '  공유 프린터 주소 (예: \\사무실PC\Canon 또는 \\192.168.0.10\Canon)')).Trim().TrimEnd('\')
    if (-not $path) { Write-Host '  취소했습니다.'; return }
    if (-not $path.StartsWith('\\')) { $path = '\\' + $path.TrimStart('\') }
    $parts = $path.TrimStart('\').Split('\')
    if ($parts.Count -lt 2 -or -not $parts[1]) { Write-Host '  \\PC이름\공유이름 형식으로 넣어 주세요.' -ForegroundColor Red; return }
    $server = $parts[0]
    if (-not (Test-Ping $server)) { Write-Host "  '$server' PC가 응답하지 않습니다 (꺼져 있거나 다른 네트워크, 또는 ping이 막혀 있음). 그래도 연결을 시도합니다." -ForegroundColor Yellow }
    Write-Host '  연결 중 (드라이버를 받아 오느라 30초쯤 걸릴 수 있음)...' -ForegroundColor DarkGray
    $ok = $false; $err = ''
    try {
        if ((Get-OsInfo).IsWin8Up) { Add-Printer -ConnectionName $path -ErrorAction Stop }
        else { (New-Object -ComObject WScript.Network).AddWindowsPrinterConnection($path) }
        $ok = $true
    } catch { $err = $_.Exception.Message }
    if (-not $ok) {
        Write-Host "  [실패] $err" -ForegroundColor Red
        Write-Host '  확인할 것: 공유 PC가 켜져 있는지, 공유 이름이 맞는지, 같은 네트워크인지,' -ForegroundColor DarkGray
        Write-Host "  공유 PC에 계정 비밀번호가 필요하면 탐색기 주소창에 \\$server 를 열어 한 번 로그인한 뒤 다시 하세요." -ForegroundColor DarkGray
        return
    }
    Write-Host "  [완료] 연결했습니다: $path" -ForegroundColor Green
    Write-WorkLog "공유 프린터 연결: $path"
    # 관리자 계정으로 실행 중이면 지금 로그인한 사용자에게는 안 보일 수 있어, 이 PC의 모든 사용자에게도 추가
    $cu = Get-ConsoleUser
    if ($cu -and $cu.Name -and $cu.Name -ne "$env:USERDOMAIN\$env:USERNAME") {
        Start-Process rundll32.exe -ArgumentList @('printui.dll,PrintUIEntry', '/ga', "/n`"$path`"") -Wait
        Write-Host "  다른 계정($env:USERNAME)으로 실행 중이라 이 PC의 모든 사용자에게도 추가했습니다. 로그인한 사용자($($cu.Name))는 다시 로그인하면 보입니다." -ForegroundColor Yellow
    }
    $p = Get-PrinterWmi $path
    if ($p -and (Test-Yes (Read-Host '  기본 프린터로 지정할까요? (Y/N)'))) {
        try { [void]$p.SetDefaultPrinter(); Write-Host '  기본 프린터로 지정했습니다.' -ForegroundColor Green; Write-WorkLog "기본 프린터 지정: $path" } catch { Write-Host "  실패: $($_.Exception.Message)" -ForegroundColor Red }
    }
    if ($p -and (Test-Yes (Read-Host '  테스트 페이지를 인쇄할까요? (Y/N)'))) { [void](Send-PrinterTestPage $path) }
}

# ================================================================ 안 쓰는 프린터·드라이버·포트 정리
$WindowsBuiltinPrinters = '^(Microsoft Print to PDF|Microsoft XPS Document Writer|OneNote.*|Fax|팩스)$'

function Remove-PrinterByName([string]$name) {
    if ((Get-OsInfo).IsWin8Up) { Remove-Printer -Name $name -ErrorAction Stop; return }
    $p = Get-PrinterWmi $name
    if (-not $p) { throw '프린터를 찾지 못했습니다.' }
    $p.Delete()
}

function Invoke-PrinterCleanup {
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    Write-Host ''
    Write-Host ' ===== 안 쓰는 프린터·드라이버 정리 =====' -ForegroundColor White
    Write-Host ' 예전 프린터가 남아 엉뚱한 곳으로 인쇄되거나, 드라이버가 꼬여 설치가 안 될 때 씁니다. 고른 것만 지웁니다.' -ForegroundColor DarkGray

    # 1. 프린터
    Write-Host ''
    Write-Host ' [1/3] 프린터 목록 (응답 확인 중...)' -ForegroundColor Cyan
    $list = @(Get-PrinterData)
    for ($i = 0; $i -lt $list.Count; $i++) {
        $x = $list[$i]
        $note = @()
        if ($x.Name -match $WindowsBuiltinPrinters) { $note += 'Windows 기본 - 보통 그대로 둠' }
        if ($x.Ping -eq '응답 없음') { $note += 'IP 응답 없음' }
        if ($x.Status -like '오프라인*' -or $x.Status -eq '중지됨') { $note += $x.Status }
        if ($x.Default) { $note += '기본 프린터' }
        $c = if ($note -contains 'IP 응답 없음' -or ($note | Where-Object { $_ -like '오프라인*' })) { 'Yellow' } else { 'Gray' }
        Write-Host ('  {0}. {1}  [{2}{3}]{4}' -f ($i + 1), $x.Name, $x.Type, $(if ($x.Address) { ", $($x.Address)" } else { '' }), $(if ($note.Count) { '  ← ' + ($note -join ', ') } else { '' })) -ForegroundColor $c
    }
    $nums = @(Read-Numbers ([string](Read-Host ' 지울 프린터 번호 (여러 개: 1,3 / 엔터 = 건너뛰기)')) $list.Count)
    if ($nums.Count) {
        $sel = @($nums | ForEach-Object { $list[$_ - 1] })
        Write-Host ' 지울 프린터:' -ForegroundColor White
        foreach ($x in $sel) { Write-Host "  - $($x.Name)  (포트 $($x.Port), 드라이버 $($x.Driver))$(if ($x.Default) { '  ※ 기본 프린터' })$(if ($x.Queued) { "  ※ 대기 문서 $($x.Queued)개도 지워짐" })" }
        if (Test-Yes (Read-Host ' 지울까요? (Y/N)')) {
            foreach ($x in $sel) {
                try {
                    Remove-PrinterByName $x.Name
                    Write-Host "  [완료] $($x.Name)" -ForegroundColor Green
                    Write-WorkLog "프린터 삭제: $($x.Name) (포트 $($x.Port), 드라이버 $($x.Driver))"
                } catch { Write-Host "  [실패] $($x.Name): $($_.Exception.Message)" -ForegroundColor Red }
            }
        } else { Write-Host ' 프린터는 지우지 않았습니다.' }
    }

    # 2. 드라이버 (어떤 프린터도 안 쓰는 제조사 드라이버만)
    Write-Host ''
    Write-Host ' [2/3] 안 쓰는 드라이버 찾는 중...' -ForegroundColor Cyan
    $drv = @(Get-DriverData @(Get-PrinterData) | Where-Object { $_.UsedBy -eq '(사용 안 함)' -and ([string]$_.Judge) -notlike 'Windows*' -and $_.Name -notmatch '^Microsoft ' })
    if ($drv.Count -eq 0) { Write-Host '  안 쓰는 제조사 드라이버가 없습니다.' -ForegroundColor Green }
    else {
        for ($i = 0; $i -lt $drv.Count; $i++) { Write-Host ('  {0}. {1}  ({2}, 버전 {3}, {4})' -f ($i + 1), $drv[$i].Name, $drv[$i].Kind, $drv[$i].Ver, $drv[$i].Date) }
        $nums = @(Read-Numbers ([string](Read-Host ' 지울 드라이버 번호 (여러 개: 1,2 / 엔터 = 건너뛰기)')) $drv.Count)
        if ($nums.Count -and (Test-Yes (Read-Host " 드라이버 $($nums.Count)개를 지울까요? 다시 필요하면 다시 설치하면 됩니다 (Y/N)"))) {
            foreach ($i in $nums) {
                $d = $drv[$i - 1]
                $env1 = ([string]$d.Kind) -replace '^.*/\s*', ''
                try {
                    if ((Get-OsInfo).IsWin8Up) {
                        if ($env1) { Remove-PrinterDriver -Name $d.Name -PrinterEnvironment $env1 -ErrorAction Stop } else { Remove-PrinterDriver -Name $d.Name -ErrorAction Stop }
                    } else {
                        $pr = Start-Process rundll32.exe -ArgumentList @('printui.dll,PrintUIEntry', '/dd', '/m', "`"$($d.Name)`"", '/q') -Wait -PassThru
                        Start-Sleep -Seconds 1
                        if ((Get-InstalledDriverNames) -contains $d.Name) { throw '지워지지 않았습니다' }
                    }
                    Write-Host "  [완료] $($d.Name)" -ForegroundColor Green
                    Write-WorkLog "프린터 드라이버 삭제: $($d.Name) ($($d.Kind), 버전 $($d.Ver))"
                } catch { Write-Host "  [실패] $($d.Name): $($_.Exception.Message) - 인쇄 막힘 해결(4-7)로 스풀러를 다시 시작한 뒤 해 보세요." -ForegroundColor Red }
            }
        }
    }

    # 3. 안 쓰는 IP 포트
    Write-Host ''
    Write-Host ' [3/3] 안 쓰는 IP 포트 찾는 중...' -ForegroundColor Cyan
    $used = @{}
    foreach ($p in (Get-Wmi Win32_Printer)) { $used[[string]$p.PortName] = $true }
    $ports = @(Get-Wmi Win32_TCPIPPrinterPort | Where-Object { -not $used.ContainsKey([string]$_.Name) })
    if ($ports.Count -eq 0) { Write-Host '  안 쓰는 IP 포트가 없습니다.' -ForegroundColor Green; return }
    for ($i = 0; $i -lt $ports.Count; $i++) { Write-Host ('  {0}. {1}  ({2})' -f ($i + 1), $ports[$i].Name, $ports[$i].HostAddress) }
    $ansP = ([string](Read-Host ' 지울 포트 번호 (여러 개: 1,2 / A = 전부 / 엔터 = 건너뛰기)')).Trim()
    $nums = if ($ansP -match '^[Aaㅁ]$') { @(1..$ports.Count) } else { @(Read-Numbers $ansP $ports.Count) }
    if ($nums.Count -eq 0) { return }
    if (-not (Test-Yes (Read-Host " 포트 $($nums.Count)개를 지울까요? (Y/N)"))) { return }
    # 방금 지운 프린터의 포트는 스풀러가 다시 시작될 때까지 "사용 중"으로 남을 수 있어, 실패하면 스풀러 재시작 후 한 번 더
    $failed = New-Object System.Collections.ArrayList
    foreach ($pass in 1, 2) {
        $todo = if ($pass -eq 1) { @($nums | ForEach-Object { $ports[$_ - 1] }) } else { @($failed) }
        if ($pass -eq 2) {
            if ($failed.Count -eq 0) { break }
            $jobs = @(Get-Wmi Win32_PrintJob).Count
            Write-Host "  포트 $($failed.Count)개가 '사용 중'으로 남아 있습니다. 인쇄 스풀러를 다시 시작하면 지울 수 있습니다." -ForegroundColor Yellow
            if ($jobs) { Write-Host "  지금 인쇄 대기 중인 문서가 ${jobs}개 있습니다 - 다시 시작해도 대기 문서는 보통 남지만, 인쇄 중인 문서는 끊길 수 있습니다." -ForegroundColor Yellow }
            if (-not (Test-Yes (Read-Host '  스풀러를 다시 시작하고 한 번 더 지울까요? (Y/N)'))) { break }
            try { Restart-Service Spooler -Force -ErrorAction Stop; Start-Sleep -Seconds 2 } catch { Write-Host "  스풀러 재시작 실패: $($_.Exception.Message)" -ForegroundColor Red; break }
            $failed = New-Object System.Collections.ArrayList
        }
        foreach ($pt in $todo) {
            try {
                if ((Get-OsInfo).IsWin8Up) { Remove-PrinterPort -Name ([string]$pt.Name) -ErrorAction Stop }
                else { $pt.PSBase.Scope.Options.EnablePrivileges = $true; $pt.Delete() }
                Write-Host "  [완료] $($pt.Name)" -ForegroundColor Green
                Write-WorkLog "프린터 포트 삭제: $($pt.Name) ($($pt.HostAddress))"
            } catch {
                if ($pass -eq 1) { [void]$failed.Add($pt) }
                Write-Host "  [실패] $($pt.Name): $($_.Exception.Message)" -ForegroundColor Red
            }
        }
    }
}
