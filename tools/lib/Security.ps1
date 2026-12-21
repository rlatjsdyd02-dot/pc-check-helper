# 보안 점검과 복원 지점

# Windows 11 버전별 지원 종료일 (Microsoft 수명 주기 기준, 참고용)
$Win11EndHomePro = @{ '21H2' = '2023-10-10'; '22H2' = '2024-10-08'; '23H2' = '2025-11-11'; '24H2' = '2026-10-13'; '25H2' = '2027-10-12' }
$Win11EndEntEdu  = @{ '21H2' = '2024-10-08'; '22H2' = '2025-10-14'; '23H2' = '2026-11-10'; '24H2' = '2027-10-12'; '25H2' = '2028-10-10' }

function Get-OsSupport {
    $os = Get-CimInstance Win32_OperatingSystem
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $build = [int]$os.BuildNumber; $rel = [string]$cv.DisplayVersion; $cap = [string]$os.Caption

    if ($cap -match 'LTSC|LTSB|Server') { return [pscustomobject]@{ Text = "$cap : 별도 지원 기간 (확인 필요)"; Level = '' } }
    if ($build -lt 22000) {
        return [pscustomobject]@{ Text = 'Windows 10은 2025년 10월 14일에 지원이 끝났습니다. 확장 보안 업데이트(ESU)에 가입하지 않았다면 보안 업데이트를 받지 못합니다 → Windows 11 업그레이드 권장'; Level = 'bad' }
    }
    $tbl = if ($cap -match 'Enterprise|Education') { $Win11EndEntEdu } else { $Win11EndHomePro }
    if ($tbl.ContainsKey($rel)) {
        $end = [datetime]$tbl[$rel]
        if ((Get-Date) -gt $end) { return [pscustomobject]@{ Text = "Windows 11 $rel : $($end.ToString('yyyy-MM-dd'))에 지원 종료 → 최신 버전으로 업데이트 필요"; Level = 'bad' } }
        if (($end - (Get-Date)).TotalDays -lt 180) { return [pscustomobject]@{ Text = "Windows 11 $rel : $($end.ToString('yyyy-MM-dd'))에 지원 종료 예정"; Level = 'warn' } }
        return [pscustomobject]@{ Text = "Windows 11 $rel : 지원 중 ($($end.ToString('yyyy-MM-dd'))까지)"; Level = 'ok' }
    }
    return [pscustomobject]@{ Text = "Windows 11 $rel : 지원 중 (최신 버전)"; Level = 'ok' }
}

function Get-SecurityInfo {
    # 백신 (Windows 보안 센터에 등록된 제품)
    $av = @()
    try { $av = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction Stop) } catch { }
    $avRows = @(foreach ($a in $av) {
        $s = [int]$a.productState
        $on  = (($s -band 0xF000) -eq 0x1000)
        $old = (($s -band 0xF0) -ne 0)
        [pscustomobject]@{
            Name = $a.displayName; On = if ($on) { '켜짐' } else { '꺼짐' }; Defs = if ($old) { '오래됨' } else { '최신' }
            IsOn = $on; IsOld = $old
            _Level = if ($on -and -not $old) { 'ok' } elseif ($on) { 'warn' } else { 'muted' }
        }
    })

    # Microsoft Defender 세부
    $def = $null
    try { $def = Get-MpComputerStatus -ErrorAction Stop } catch { }

    # 방화벽
    $fw = @()
    try {
        $fw = @(Get-NetFirewallProfile -ErrorAction Stop | ForEach-Object {
            [pscustomobject]@{ Profile = $_.Name; State = if ($_.Enabled) { '켜짐' } else { '꺼짐' }; _Level = if ($_.Enabled) { 'ok' } else { 'bad' } }
        })
    } catch { }

    # Windows 업데이트
    $lastFix = Get-HotFix -ErrorAction SilentlyContinue | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
    $rebootPending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
                     (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')

    # 정품 인증
    $licMap = @{ 0 = '인증 안 됨'; 1 = '정품 인증됨'; 2 = '유예 기간'; 3 = '유예 기간'; 4 = '비정품 유예 기간'; 5 = '알림 모드 (인증 필요)'; 6 = '연장 유예 기간' }
    $lic = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" -ErrorAction SilentlyContinue |
           Select-Object -First 1
    $licText = if ($lic) { $licMap[[int]$lic.LicenseStatus] } else { '확인 불가' }

    # BitLocker
    $bl = '확인 불가'
    try {
        $v = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
        $bl = if ([string]$v.ProtectionStatus -eq 'On') { '켜짐 (BIOS/하드웨어 작업 전 복구 키 필요)' } else { '꺼짐' }
    } catch { }

    [pscustomobject]@{
        AV            = $avRows
        AVOnCount     = @($avRows | Where-Object { $_.IsOn }).Count
        Defender      = $def
        Firewall      = $fw
        LastUpdate    = if ($lastFix) { $lastFix.InstalledOn } else { $null }
        LastUpdateId  = if ($lastFix) { $lastFix.HotFixID } else { '' }
        RebootPending = $rebootPending
        License       = $licText
        LicenseOk     = ($lic -and [int]$lic.LicenseStatus -eq 1)
        BitLocker     = $bl
        OsSupport     = Get-OsSupport
    }
}

# ---------------------------------------------------------------- 복원 지점
function New-RestorePoint {
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $desc = "PC 점검 도우미 작업 전 $((Get-Date).ToString('yyyy-MM-dd HH:mm'))"

    for ($try = 1; $try -le 2; $try++) {
        $start = Get-Date
        # Windows는 24시간에 한 번만 복원 지점을 만들게 막아 두므로 잠시 풀었다가 되돌립니다.
        $old = (Get-ItemProperty $key -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue).SystemRestorePointCreationFrequency
        try {
            Set-ItemProperty $key -Name SystemRestorePointCreationFrequency -Value 0 -Type DWord -ErrorAction SilentlyContinue
            Write-Host ' 복원 지점 만드는 중... (최대 1~2분)' -ForegroundColor Cyan
            Checkpoint-Computer -Description $desc -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningAction SilentlyContinue
        } catch {
            Write-Host " 오류: $($_.Exception.Message)" -ForegroundColor DarkGray
        } finally {
            if ($null -eq $old) { Remove-ItemProperty $key -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue }
            else { Set-ItemProperty $key -Name SystemRestorePointCreationFrequency -Value $old -Type DWord -ErrorAction SilentlyContinue }
        }

        $made = Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Where-Object {
            [Management.ManagementDateTimeConverter]::ToDateTime($_.CreationTime) -ge $start.AddMinutes(-1)
        }
        if ($made) {
            Write-Host " 복원 지점을 만들었습니다: $desc" -ForegroundColor Green
            Write-WorkLog "복원 지점 생성: $desc"
            return
        }
        if ($try -eq 1) {
            Write-Host ' 복원 지점이 만들어지지 않았습니다. 이 PC는 "시스템 보호"가 꺼져 있을 수 있습니다.' -ForegroundColor Yellow
            if (-not (Test-Yes (Read-Host " $env:SystemDrive 드라이브의 시스템 보호를 켜고 다시 시도할까요? (Y/N)"))) { return }
            try {
                Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
                Write-WorkLog "시스템 보호 켬: $env:SystemDrive"
            } catch { Write-Host " 시스템 보호를 켜지 못했습니다: $($_.Exception.Message)" -ForegroundColor Red; return }
        }
    }
    Write-Host ' 복원 지점을 만들지 못했습니다. 시스템 속성 > 시스템 보호에서 직접 확인하세요.' -ForegroundColor Red
}
