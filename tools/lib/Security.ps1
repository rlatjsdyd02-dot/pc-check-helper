# 보안 점검과 복원 지점 (XP ~ 11)

# Windows 11 버전별 지원 종료일 (Microsoft 수명 주기 기준, 참고용)
$Win11EndHomePro = @{ '21H2' = '2023-10-10'; '22H2' = '2024-10-08'; '23H2' = '2025-11-11'; '24H2' = '2026-10-13'; '25H2' = '2027-10-12' }
$Win11EndEntEdu  = @{ '21H2' = '2024-10-08'; '22H2' = '2025-10-14'; '23H2' = '2026-11-10'; '24H2' = '2027-10-12'; '25H2' = '2028-10-10' }
$OldWindowsEnd   = @{ 'XP' = '2014-04-08'; 'Vista' = '2017-04-11'; '7' = '2020-01-14'; '8' = '2016-01-12'; '8.1' = '2023-01-10'; '10' = '2025-10-14' }

function Get-OsSupport {
    $os = Get-OsInfo
    if ($os.Caption -match 'LTSC|LTSB|Server|Embedded|POSReady') { return New-Obj @{ Text = "$($os.Caption) : 별도 지원 기간 (확인 필요)"; Level = '' } }
    if ($OldWindowsEnd.ContainsKey($os.Family)) {
        $end = $OldWindowsEnd[$os.Family]
        $extra = if ($os.Family -eq '10') { ' 확장 보안 업데이트(ESU)에 가입하지 않았다면 보안 업데이트를 받지 못합니다.' } else { ' 보안 업데이트가 없어 인터넷 사용이 위험하고, 최신 프린터 드라이버가 없을 수 있습니다.' }
        return New-Obj @{ Text = "Windows $($os.Family)는 ${end}에 지원이 끝났습니다.$extra → Windows 11 업그레이드 또는 PC 교체 권장"; Level = 'bad' }
    }
    if ($os.Family -ne '11') { return New-Obj @{ Text = "$($os.Caption)"; Level = '' } }
    $tbl = if ($os.Caption -match 'Enterprise|Education') { $Win11EndEntEdu } else { $Win11EndHomePro }
    $rel = [string]$os.Release
    if ($tbl.ContainsKey($rel)) {
        $end = [datetime]$tbl[$rel]
        if ((Get-Date) -gt $end) { return New-Obj @{ Text = "Windows 11 $rel : $($end.ToString('yyyy-MM-dd'))에 지원 종료 → 최신 버전으로 업데이트 필요"; Level = 'bad' } }
        if (($end - (Get-Date)).TotalDays -lt 180) { return New-Obj @{ Text = "Windows 11 $rel : $($end.ToString('yyyy-MM-dd'))에 지원 종료 예정"; Level = 'warn' } }
        return New-Obj @{ Text = "Windows 11 $rel : 지원 중 ($($end.ToString('yyyy-MM-dd'))까지)"; Level = 'ok' }
    }
    return New-Obj @{ Text = "Windows 11 $rel : 지원 중 (최신 버전)"; Level = 'ok' }
}

function Get-AntivirusList {
    $rows = New-Object System.Collections.ArrayList
    # Vista SP1 이상
    foreach ($a in (Get-Wmi AntiVirusProduct '' 'root\SecurityCenter2')) {
        $s = [int]$a.productState
        $on  = (($s -band 0xF000) -eq 0x1000)
        $old = (($s -band 0xF0) -ne 0)
        [void]$rows.Add((New-Obj @{ Name = $a.displayName; IsOn = $on; IsOld = $old }))
    }
    # XP SP2/SP3
    if ($rows.Count -eq 0) {
        foreach ($a in (Get-Wmi AntiVirusProduct '' 'root\SecurityCenter')) {
            [void]$rows.Add((New-Obj @{ Name = $a.displayName; IsOn = [bool]$a.onAccessScanningEnabled; IsOld = -not [bool]$a.productUptoDate }))
        }
    }
    foreach ($r in $rows) {
        Add-Member -InputObject $r -MemberType NoteProperty -Name On -Value $(if ($r.IsOn) { '켜짐' } else { '꺼짐' })
        Add-Member -InputObject $r -MemberType NoteProperty -Name Defs -Value $(if ($r.IsOld) { '오래됨' } else { '최신' })
        $lv = 'muted'
        if ($r.IsOn -and -not $r.IsOld) { $lv = 'ok' } elseif ($r.IsOn) { $lv = 'warn' }
        Add-Member -InputObject $r -MemberType NoteProperty -Name _Level -Value $lv
    }
    return @($rows)
}

# 방화벽: 레지스트리로 확인 (XP SP2 ~ 11 공통, 언어와 무관)
function Get-FirewallState {
    $base = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy'
    $pol  = 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\WindowsFirewall'
    $names = @(@('DomainProfile', '도메인'), @('StandardProfile', '개인(사설)'), @('PublicProfile', '공용'))
    foreach ($n in $names) {
        $v = Get-RegValue "$pol\$($n[0])" 'EnableFirewall'
        if ($null -eq $v) { $v = Get-RegValue "$base\$($n[0])" 'EnableFirewall' }
        if ($null -eq $v) { continue }
        New-Obj @{ Profile = $n[1]; State = if ($v -eq 1) { '켜짐' } else { '꺼짐' }; _Level = if ($v -eq 1) { 'ok' } else { 'bad' } }
    }
}

function Get-LastWindowsUpdate {
    try {
        $s = New-Object -ComObject Microsoft.Update.Session
        $searcher = $s.CreateUpdateSearcher()
        $n = $searcher.GetTotalHistoryCount()
        if ($n -gt 0) {
            foreach ($h in @($searcher.QueryHistory(0, [math]::Min($n, 50)))) {
                if ($h.ResultCode -eq 2 -and $h.Operation -eq 1) { return New-Obj @{ Date = ([datetime]$h.Date).ToLocalTime(); Title = $h.Title } }
            }
        }
    } catch { }
    try {
        $fix = Get-HotFix -ErrorAction Stop | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
        if ($fix) { return New-Obj @{ Date = [datetime]$fix.InstalledOn; Title = $fix.HotFixID } }
    } catch { }
    return $null
}

function Get-LicenseState {
    $map = @{ 0 = '인증 안 됨'; 1 = '정품 인증됨'; 2 = '유예 기간'; 3 = '유예 기간'; 4 = '비정품 유예 기간'; 5 = '알림 모드 (인증 필요)'; 6 = '연장 유예 기간' }
    $lic = Get-Wmi SoftwareLicensingProduct "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" | Select-Object -First 1
    if ($lic) { return New-Obj @{ Text = $map[[int]$lic.LicenseStatus]; Ok = ([int]$lic.LicenseStatus -eq 1) } }
    $xp = Get-Wmi Win32_WindowsProductActivation | Select-Object -First 1   # XP
    if ($xp) {
        if ($xp.ActivationRequired -eq 0) { return New-Obj @{ Text = '정품 인증됨'; Ok = $true } }
        return New-Obj @{ Text = "인증 필요 (남은 기간 $($xp.RemainingGracePeriod)일)"; Ok = $false }
    }
    return New-Obj @{ Text = '확인 불가'; Ok = $true }
}

function Get-BitLockerState {
    $v = Get-Wmi Win32_EncryptableVolume "DriveLetter='$env:SystemDrive'" 'root\cimv2\Security\MicrosoftVolumeEncryption' | Select-Object -First 1
    if (-not $v) { return '해당 없음 / 확인 불가' }
    if ([int]$v.ProtectionStatus -eq 1) { return '켜짐 (BIOS/하드웨어 작업 전 복구 키 필요)' }
    return '꺼짐'
}

function Get-SecurityInfo {
    $av = Get-AntivirusList
    $def = $null
    if ((Get-OsInfo).IsWin8Up) { try { $def = Get-MpComputerStatus -ErrorAction Stop } catch { } }
    $last = Get-LastWindowsUpdate
    $rebootPending = [bool](Open-RegKey 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
                     [bool](Open-RegKey 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
    $lic = Get-LicenseState
    New-Obj @{
        AV = $av; AVOnCount = @($av | Where-Object { $_.IsOn }).Count; Defender = $def
        Firewall = @(Get-FirewallState)
        LastUpdate = if ($last) { $last.Date } else { $null }
        LastUpdateTitle = if ($last) { $last.Title } else { '' }
        RebootPending = $rebootPending
        License = $lic.Text; LicenseOk = $lic.Ok
        BitLocker = Get-BitLockerState
        OsSupport = Get-OsSupport
    }
}

# ---------------------------------------------------------------- 복원 지점
function New-RestorePoint {
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    if ((Get-OsInfo).IsServer) { Write-Host ' 서버 Windows에는 복원 지점 기능이 없습니다.' -ForegroundColor Yellow; return }
    if (-not (Get-Command Checkpoint-Computer -ErrorAction SilentlyContinue)) { Write-Host ' 이 PC에서는 복원 지점을 만들 수 없습니다.' -ForegroundColor Yellow; return }
    $key = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $desc = "PC 점검 도우미 작업 전 $((Get-Date).ToString('yyyy-MM-dd HH:mm'))"

    for ($try = 1; $try -le 2; $try++) {
        $start = Get-Date
        # Windows 8 이상은 24시간에 한 번만 복원 지점을 만들게 막혀 있어 잠시 풀었다가 되돌립니다.
        $old = Get-RegValue $key 'SystemRestorePointCreationFrequency'
        try {
            Set-RegValue $key 'SystemRestorePointCreationFrequency' 0 'DWord'
            Write-Host ' 복원 지점 만드는 중... (최대 1~2분)' -ForegroundColor Cyan
            Checkpoint-Computer -Description $desc -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningAction SilentlyContinue
        } catch {
            Write-Host " 오류: $($_.Exception.Message)" -ForegroundColor DarkGray
        } finally {
            if ($null -eq $old) { Remove-RegValue $key 'SystemRestorePointCreationFrequency' }
            else { Set-RegValue $key 'SystemRestorePointCreationFrequency' $old 'DWord' }
        }

        $made = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Where-Object {
            $t = ConvertFrom-WmiDate $_.CreationTime
            $t -and $t -ge $start.AddMinutes(-1)
        })
        if ($made.Count -gt 0) {
            Write-Host " 복원 지점을 만들었습니다: $desc" -ForegroundColor Green
            Write-WorkLog "복원 지점 생성: $desc"
            return
        }
        if ($try -eq 1) {
            Write-Host ' 복원 지점이 만들어지지 않았습니다. "시스템 보호"가 꺼져 있을 수 있습니다.' -ForegroundColor Yellow
            if (-not (Test-Yes (Read-Host " $env:SystemDrive 드라이브의 시스템 보호를 켜고 다시 시도할까요? (Y/N)"))) { return }
            try {
                Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
                Write-WorkLog "시스템 보호 켬: $env:SystemDrive"
            } catch { Write-Host " 시스템 보호를 켜지 못했습니다: $($_.Exception.Message)" -ForegroundColor Red; return }
        }
    }
    Write-Host ' 복원 지점을 만들지 못했습니다. 시스템 속성 > 시스템 보호에서 직접 확인하세요.' -ForegroundColor Red
}
