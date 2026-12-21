# 프린터 관련 기능 (1차 버전에서 옮겨 옴)

function Convert-DriverVersion($v) {
    try {
        $n = [uint64]$v
        if ($n -eq 0) { return $null }
        '{0}.{1}.{2}.{3}' -f (($n -shr 48) -band 0xFFFF), (($n -shr 32) -band 0xFFFF), (($n -shr 16) -band 0xFFFF), ($n -band 0xFFFF)
    } catch { return $null }
}

# INF 파일의 "DriverVer=날짜,버전" 줄을 읽습니다.
function Get-InfDriverVer([string]$infPath) {
    if (-not $infPath -or -not (Test-Path -LiteralPath $infPath)) { return $null }
    $m = Select-String -LiteralPath $infPath -Pattern '^\s*DriverVer\s*=\s*([0-9/]+)\s*,\s*([0-9.]+)' -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $m) { return $null }
    $date = $null
    try {
        $date = [datetime]::ParseExact($m.Matches[0].Groups[1].Value, [string[]]@('MM/dd/yyyy', 'M/d/yyyy', 'MM/d/yyyy', 'M/dd/yyyy'),
                [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None)
    } catch { }
    [pscustomobject]@{ Date = $date; Version = $m.Matches[0].Groups[2].Value }
}

function Get-PrinterData {
    # 포트 이름 -> 프린터 IP
    $ports = @{}
    try {
        Get-PrinterPort -ErrorAction Stop | ForEach-Object { if ($_.PrinterHostAddress) { $ports[$_.Name] = $_.PrinterHostAddress } }
    } catch {
        Get-CimInstance Win32_TCPIPPrinterPort -ErrorAction SilentlyContinue | ForEach-Object { $ports[$_.Name] = $_.HostAddress }
    }

    # 프린터별 대기 중인 문서 수
    $jobs = @{}
    Get-CimInstance Win32_PrintJob -ErrorAction SilentlyContinue | ForEach-Object {
        $pn = ($_.Name -split ',')[0]
        $jobs[$pn] = 1 + [int]$jobs[$pn]
    }

    $statusMap = @{ 1 = '기타'; 2 = '알 수 없음'; 3 = '대기'; 4 = '인쇄 중'; 5 = '예열 중'; 6 = '중지됨'; 7 = '오프라인' }

    foreach ($p in Get-CimInstance Win32_Printer) {
        $addr = $null
        if ($p.PortName -and $ports.ContainsKey($p.PortName)) { $addr = $ports[$p.PortName] }
        if (-not $addr -and $p.PortName -match '(\d{1,3}(\.\d{1,3}){3})') { $addr = $Matches[1] }

        $type = if ($p.Network -or $p.Name -like '\\*') { '공유(서버)' }
                elseif ($addr) { '네트워크(IP)' }
                elseif ($p.PortName -like 'USB*' -or $p.PortName -like 'DOT4*') { 'USB' }
                elseif ($p.PortName -like 'WSD*') { '네트워크(WSD)' }
                elseif ($p.PortName -like 'LPT*') { '병렬(LPT)' }
                elseif ($p.PortName -match '^(PORTPROMPT:|nul:|FILE:|XPS|SHRFAX:|PDF)' -or $p.DriverName -like 'Microsoft*') { '가상/소프트웨어' }
                else { '기타' }

        $status = if ($p.WorkOffline) { '오프라인(설정됨)' } elseif ($statusMap.ContainsKey([int]$p.PrinterStatus)) { $statusMap[[int]$p.PrinterStatus] } else { '알 수 없음' }

        $ping = ''
        if ($addr -and $type -eq '네트워크(IP)') {
            $ping = if (Test-Ping $addr) { '응답함' } else { '응답 없음' }
        }

        $queued = [int]$jobs[$p.Name]
        $level = ''
        if ($ping -eq '응답 없음' -or $p.WorkOffline -or [int]$p.PrinterStatus -in 6, 7) { $level = 'bad' }
        elseif ($queued -gt 0) { $level = 'warn' }

        [pscustomobject]@{
            Name    = $p.Name
            Default = if ($p.Default) { '★ 기본' } else { '' }
            Status  = $status
            Type    = $type
            Port    = $p.PortName
            Address = $addr
            Ping    = $ping
            Driver  = $p.DriverName
            Queued  = $queued
            _Level  = $level
        }
    }
}

function Get-DriverData($printers) {
    $usedBy = @{}
    $realUse = @{}   # 실제 프린터(가상 프린터 제외)가 쓰는 드라이버
    foreach ($p in $printers) {
        if (-not $p.Driver) { continue }
        if (-not $usedBy.ContainsKey($p.Driver)) { $usedBy[$p.Driver] = New-Object System.Collections.Generic.List[string] }
        $usedBy[$p.Driver].Add($p.Name)
        if ($p.Type -ne '가상/소프트웨어' -and $p.Driver -notmatch 'PDF|XPS|OneNote|Fax') { $realUse[$p.Driver] = $true }
    }

    $raw = @()
    try {
        $raw = Get-PrinterDriver -ErrorAction Stop | ForEach-Object {
            [pscustomobject]@{ Name = $_.Name; Maker = $_.Manufacturer; Env = $_.PrinterEnvironment; Major = $_.MajorVersion; Inf = $_.InfPath; Ver = (Convert-DriverVersion $_.DriverVersion) }
        }
    } catch {
        $raw = Get-CimInstance Win32_PrinterDriver -ErrorAction SilentlyContinue | ForEach-Object {
            $parts = $_.Name -split ','
            [pscustomobject]@{ Name = $parts[0]; Maker = ''; Env = $parts[2]; Major = $parts[1]; Inf = $_.InfName; Ver = $null }
        }
    }

    $now = Get-Date
    foreach ($d in $raw) {
        $inf  = Get-InfDriverVer $d.Inf
        $ver  = if ($d.Ver) { $d.Ver } elseif ($inf) { $inf.Version } else { '' }
        $date = if ($inf) { $inf.Date } else { $null }
        $inbox = ($d.Inf -match '\\(ntprint|prnms\d*|printqueue)\.inf') -or ($d.Maker -match '^Microsoft')

        $isReal = $realUse.ContainsKey($d.Name)
        $judge = ''; $level = ''
        if ($d.Maker -match '^Microsoft' -and $isReal) { $judge = 'Windows 범용 드라이버 사용 중 (제조사 드라이버 권장: 스캔·잉크 잔량 등 기능 제한)'; $level = 'warn' }
        elseif ($d.Maker -match '^Microsoft') { $judge = 'Windows 기본 드라이버' }
        elseif ($inbox) { $judge = 'Windows 내장 드라이버 (제조사 드라이버 권장)'; if ($isReal) { $level = 'warn' } }
        elseif (-not $date) { $judge = '날짜 확인 불가'; if ($isReal) { $level = 'warn' } }
        else {
            $years = [math]::Round((($now - $date).TotalDays / 365.25), 1)
            if ($years -ge $OldDriverYears) { $judge = "오래됨 ($years 년 전) - 제조사 사이트 확인"; $level = 'bad' }
            else { $judge = "양호 ($years 년 전)"; $level = 'ok' }
        }

        $users = if ($usedBy.ContainsKey($d.Name)) { $usedBy[$d.Name] -join ', ' } else { '(사용 안 함)' }

        [pscustomobject]@{
            Name   = $d.Name
            Maker  = $d.Maker
            Ver    = $ver
            Date   = if ($date) { $date.ToString('yyyy-MM-dd') } else { '' }
            Kind   = "Type $($d.Major) / $($d.Env)"
            UsedBy = $users
            Judge  = $judge
            _Level = $level
        }
    }
}

function Get-SpoolerInfo {
    $svc = Get-Service Spooler -ErrorAction SilentlyContinue
    $spool = Join-Path $env:SystemRoot 'System32\spool\PRINTERS'
    $files = $null
    try { $files = @(Get-ChildItem -LiteralPath $spool -File -ErrorAction Stop).Count } catch { }
    [pscustomobject]@{
        Status    = if ($svc) { [string]$svc.Status } else { '없음' }
        StartType = if ($svc) { [string]$svc.StartType } else { '' }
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
    Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' -ErrorAction SilentlyContinue |
        Where-Object { $_.ConfigManagerErrorCode -ne 45 } | ForEach-Object {
            $c = [int]$_.ConfigManagerErrorCode
            $isPrint = ($_.PNPClass -match 'Print|USB') -or ($_.Name -match 'print|프린터|복합기|scan|스캐너|MFP')
            [pscustomobject]@{
                Name   = if ($_.Name) { $_.Name } else { $_.DeviceID }
                Class  = $_.PNPClass
                Code   = $c
                Reason = if ($codes.ContainsKey($c)) { $codes[$c] } else { "오류 코드 $c" }
                _Level = if ($c -eq 22) { 'warn' } elseif ($isPrint) { 'bad' } else { 'warn' }
            }
        }
}

# Windows Update에 설치 안 된 드라이버 업데이트가 있는지 확인 (최대 2분)
function Get-WUDriverUpdates {
    $job = Start-Job -ScriptBlock {
        $session  = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        $result   = $searcher.Search("IsInstalled=0 and Type='Driver'")
        foreach ($u in $result.Updates) {
            [pscustomobject]@{
                Title = $u.Title; Maker = $u.DriverManufacturer; Class = $u.DriverClass
                Date  = if ($u.DriverVerDate) { ([datetime]$u.DriverVerDate).ToString('yyyy-MM-dd') } else { '' }
            }
        }
    }
    $done = Wait-Job $job -Timeout 120
    $out = [pscustomobject]@{ Checked = $true; Ok = $false; Items = @(); Message = '' }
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
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다. 시작.bat을 다시 실행해서 권한을 허용하세요.' -ForegroundColor Red; return }

    $svc   = Get-Service Spooler
    $spool = Join-Path $env:SystemRoot 'System32\spool\PRINTERS'
    $files = @(Get-ChildItem -LiteralPath $spool -File -ErrorAction SilentlyContinue)

    Write-Host ''
    Write-Host " 스풀러 상태: $($svc.Status) / 시작 유형: $($svc.StartType)"
    Write-Host " 대기 중인 인쇄 파일: $($files.Count)개"
    Write-Host ' 주의: 대기 중인 인쇄물은 모두 삭제됩니다. 고객에게 먼저 알려 주세요.' -ForegroundColor Yellow
    if (-not (Test-Yes (Read-Host ' 스풀러를 재시작하고 대기열을 비울까요? (Y/N)')) ) { Write-Host ' 취소했습니다.'; return }

    if ([string]$svc.StartType -eq 'Disabled') {
        Write-Host ' 스풀러가 "사용 안 함"으로 설정되어 있습니다.' -ForegroundColor Yellow
        if (Test-Yes (Read-Host ' 자동 시작으로 바꿀까요? (Y/N)')) { Set-Service Spooler -StartupType Automatic; Write-Host ' 자동 시작으로 바꿨습니다.' }
        else { Write-Host ' 시작 유형을 바꾸지 않으면 스풀러를 켤 수 없습니다. 중단합니다.'; return }
    }

    try {
        Write-Host ' 스풀러 중지 중...'
        Stop-Service Spooler -Force -ErrorAction Stop
        (Get-Service Spooler).WaitForStatus('Stopped', [TimeSpan]::FromSeconds(20))

        $files = @(Get-ChildItem -LiteralPath $spool -File -ErrorAction SilentlyContinue)
        $files | Remove-Item -Force -ErrorAction SilentlyContinue
        $left = @(Get-ChildItem -LiteralPath $spool -File -ErrorAction SilentlyContinue).Count
        Write-Host " 대기 파일 $($files.Count - $left)개 삭제" -ForegroundColor Green
        if ($left) { Write-Host " 지우지 못한 파일 $left 개가 남았습니다. PC를 재부팅한 뒤 다시 시도하세요." -ForegroundColor Yellow }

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

