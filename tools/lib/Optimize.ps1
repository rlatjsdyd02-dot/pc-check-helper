# Windows 최적화 (XP ~ 11)
# 바꾸기 전 원래 값을 고객 PC의 HKLM\SOFTWARE\PcCheckHelper\OptimizeBackup에 기록해 두고, "최적화 되돌리기"로 원래대로 돌립니다.
# 같은 설정을 여러 번 바꿔도 맨 처음 원래 값만 보관합니다.

$OptBackupKey  = 'HKEY_LOCAL_MACHINE\SOFTWARE\PcCheckHelper\OptimizeBackup'
$GuidPattern   = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
$PowerHigh     = '8c5e7fda-e8bf-4a96-9a85-cf48e1a66b5c'
$PowerBalanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
$PowerSaver    = 'a1841308-3541-4fab-bc81-f71556f20b4a'
$UsbSub        = '2a737441-1930-4402-8d77-b2bebba308a3'
$UsbSuspend    = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
$NetClassKey   = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Class\{4D36E972-E325-11CE-BFC1-08002BE10318}'

function Write-OptOk([string]$t)   { Write-Host "  [완료] $t" -ForegroundColor Green }
function Write-OptSkip([string]$t) { Write-Host "  [그대로] $t" -ForegroundColor DarkGray }
function Write-OptFail([string]$t) { Write-Host "  [실패] $t" -ForegroundColor Red }

# ---------------------------------------------------------------- 백업 / 되돌리기
function Get-RegRaw([string]$path, [string]$name) {
    $k = Open-RegKey $path
    if (-not $k) { return $null }
    try {
        $v = $k.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        if ($null -eq $v) { return $null }
        $kind = [string]$k.GetValueKind($name)
        $data = if ($kind -eq 'Binary') { (@($v | ForEach-Object { '{0:x2}' -f $_ }) -join ',') }
                elseif ($kind -eq 'MultiString') { (@($v) -join '|') }
                else { [string]$v }
        return (New-Obj @{ Kind = $kind; Data = $data; Value = $v })
    } finally { $k.Close() }
}

function Add-OptBackup([string]$id, [string]$label, [string]$kind, [bool]$existed, [string]$type, [string]$data) {
    if ($null -ne (Get-RegValue $OptBackupKey $id)) { return }
    $ex = if ($existed) { '1' } else { '0' }
    $v = @($label, $kind, $ex, $type, $data, (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')) -join "`t"
    Set-RegValue $OptBackupKey $id $v 'String'
}

function Get-OptBackupEntries {
    $list = New-Object System.Collections.ArrayList
    foreach ($n in (Get-RegValueNames $OptBackupKey)) {
        $f = ([string](Get-RegValue $OptBackupKey $n)).Split("`t")
        if ($f.Count -lt 6) { continue }
        [void]$list.Add((New-Obj @{ Id = $n; Label = $f[0]; Kind = $f[1]; Existed = ($f[2] -eq '1'); Type = $f[3]; Data = $f[4]; Time = $f[5] }))
    }
    return @($list | Sort-Object Time)
}

# 레지스트리 값을 바꾸기 전에 원래 값을 기록
function Set-OptReg([string]$path, [string]$name, $value, [string]$kind, [string]$label) {
    $old = Get-RegRaw $path $name
    $id = "reg|$path|$name"
    if ($old) { Add-OptBackup $id $label 'reg' $true $old.Kind $old.Data }
    else { Add-OptBackup $id $label 'reg' $false '' '' }
    Set-RegValue $path $name $value $kind
}

function Restore-OptEntry($e) {
    if ($e.Kind -eq 'reg') {
        $p = $e.Id.Split('|')
        $path = $p[1]; $name = $p[2]
        if (-not $e.Existed) { Remove-RegValue $path $name }
        else {
            $val = $e.Data
            if ($e.Type -eq 'Binary') { $val = [byte[]]@($e.Data.Split(',') | ForEach-Object { [Convert]::ToByte($_, 16) }) }
            elseif ($e.Type -eq 'DWord') { $val = [int]$e.Data }
            elseif ($e.Type -eq 'QWord') { $val = [long]$e.Data }
            elseif ($e.Type -eq 'MultiString') { $val = [string[]]$e.Data.Split('|') }
            Set-RegValue $path $name $val $e.Type
        }
    } elseif ($e.Kind -eq 'power') {
        & powercfg.exe /setactive $e.Data | Out-Null
    } elseif ($e.Kind -eq 'powerval') {
        $f = $e.Data.Split('|')   # 구성표|그룹|설정|AC|DC
        if ($f[3] -ne '') { & powercfg.exe /setacvalueindex $f[0] $f[1] $f[2] $f[3] | Out-Null }
        if ($f[4] -ne '') { & powercfg.exe /setdcvalueindex $f[0] $f[1] $f[2] $f[4] | Out-Null }
        & powercfg.exe /setactive SCHEME_CURRENT | Out-Null
    }
    Remove-RegValue $OptBackupKey $e.Id
}

# ---------------------------------------------------------------- 전원
function Test-Desktop { return (@(Get-Wmi Win32_Battery).Count -eq 0) }

function Get-ActivePowerScheme {
    if (-not (Get-OsInfo).IsVistaUp) { return $null }
    $out = (@(& powercfg.exe /getactivescheme 2>$null)) -join ' '
    $m = [regex]::Match($out, "($GuidPattern)\s*\((.+?)\)")
    if ($m.Success) { return (New-Obj @{ Guid = $m.Groups[1].Value.ToLower(); Name = $m.Groups[2].Value.Trim() }) }
    return $null
}

function Get-PowerSchemeGuids {
    $t = (@(& powercfg.exe /list 2>$null)) -join "`n"
    return @([regex]::Matches($t, $GuidPattern) | ForEach-Object { $_.Value.ToLower() })
}

# 현재 AC/DC 값 (출력의 마지막 두 0x 값)
function Get-PowerValue([string]$scheme, [string]$sub, [string]$setting) {
    $t = (@(& powercfg.exe /query $scheme $sub $setting 2>$null)) -join "`n"
    $hex = @([regex]::Matches($t, '0x([0-9a-fA-F]{8})') | ForEach-Object { [Convert]::ToInt32($_.Groups[1].Value, 16) })
    if ($hex.Count -ge 2) { return (New-Obj @{ AC = $hex[$hex.Count - 2]; DC = $hex[$hex.Count - 1] }) }
    return $null
}

function Optimize-PowerPlan {
    if (-not (Get-OsInfo).IsVistaUp) { Write-OptSkip '전원 옵션: XP는 자동으로 바꾸지 않습니다 (제어판 → 전원 옵션에서 "항상 켜기").'; return }
    $cur = Get-ActivePowerScheme
    if (-not $cur) { Write-OptFail '전원 옵션: 현재 설정을 읽지 못했습니다.'; return }
    $target = $null
    if (Test-Desktop) {
        $target = $PowerHigh
        if (-not ((Get-PowerSchemeGuids) -contains $PowerHigh)) {
            $m = [regex]::Match(((@(& powercfg.exe -duplicatescheme $PowerHigh 2>$null)) -join ' '), $GuidPattern)
            $target = if ($m.Success) { $m.Value.ToLower() } else { $null }
        }
        if (-not $target) { Write-OptSkip "전원 옵션: 이 PC는 고성능 모드를 쓸 수 없어 '$($cur.Name)' 그대로 둡니다."; return }
    } else {
        if ($cur.Guid -ne $PowerSaver) { Write-OptSkip "전원 옵션: 노트북이라 배터리를 위해 '$($cur.Name)' 그대로 둡니다."; return }
        $target = $PowerBalanced
    }
    if ($cur.Guid -eq $target) { Write-OptSkip "전원 옵션: 이미 '$($cur.Name)'입니다."; return }
    Add-OptBackup 'power|scheme' '전원 옵션' 'power' $true '' $cur.Guid
    & powercfg.exe /setactive $target | Out-Null
    $now = Get-ActivePowerScheme
    if ($now -and $now.Guid -eq $target) {
        Write-OptOk "전원 옵션: '$($cur.Name)' → '$($now.Name)'"
        Write-WorkLog "최적화: 전원 옵션 '$($cur.Name)' → '$($now.Name)'"
    } else { Write-OptFail '전원 옵션을 바꾸지 못했습니다.' }
}

# ---------------------------------------------------------------- USB / 네트워크 카드 절전
function Get-NetAdapterClassKeys {
    $result = New-Object System.Collections.ArrayList
    $subs = @(Get-RegSubKeyNames $NetClassKey | Where-Object { $_ -match '^\d{4}$' })
    foreach ($ad in (Get-Wmi Win32_NetworkAdapter)) {
        if ([string]$ad.PNPDeviceID -notmatch '^(PCI|USB)\\') { continue }   # 실제 장치만 (가상 어댑터 제외)
        $desc = [string]$ad.Description
        $key = $null
        $guess = '{0:D4}' -f [int]$ad.Index
        if (($subs -contains $guess) -and ([string](Get-RegValue "$NetClassKey\$guess" 'DriverDesc') -eq $desc)) { $key = "$NetClassKey\$guess" }
        else { foreach ($s in $subs) { if ([string](Get-RegValue "$NetClassKey\$s" 'DriverDesc') -eq $desc) { $key = "$NetClassKey\$s"; break } } }
        if ($key) { [void]$result.Add((New-Obj @{ Name = $desc; Key = $key })) }
    }
    return @($result)
}

function Optimize-DevicePower {
    # USB 선택적 절전 (Vista 이상)
    $cur = Get-ActivePowerScheme
    if ($cur) {
        $v = Get-PowerValue $cur.Guid $UsbSub $UsbSuspend
        $desk = Test-Desktop
        if (-not $v) { Write-OptSkip 'USB 절전: 이 PC에는 해당 설정이 없습니다.' }
        elseif ($v.AC -eq 0 -and (-not $desk -or $v.DC -eq 0)) { Write-OptSkip 'USB 절전: 이미 꺼져 있습니다.' }
        else {
            Add-OptBackup "powerval|$($cur.Guid)|usb" 'USB 절전 끄기' 'powerval' $true '' ('{0}|{1}|{2}|{3}|{4}' -f $cur.Guid, $UsbSub, $UsbSuspend, $v.AC, $v.DC)
            & powercfg.exe /setacvalueindex $cur.Guid $UsbSub $UsbSuspend 0 | Out-Null
            if ($desk) { & powercfg.exe /setdcvalueindex $cur.Guid $UsbSub $UsbSuspend 0 | Out-Null }
            & powercfg.exe /setactive $cur.Guid | Out-Null
            $note = if ($desk) { '' } else { ' (노트북: 전원 연결 시에만)' }
            Write-OptOk "USB 절전 끄기$note - USB 프린터·장치 끊김 방지"
            Write-WorkLog "최적화: USB 절전 끄기$note"
        }
    }
    # 네트워크 카드 "전원 절약을 위해 이 장치를 끌 수 있음" 해제 (XP ~ 11)
    $changed = New-Object System.Collections.ArrayList
    foreach ($a in (Get-NetAdapterClassKeys)) {
        $old = Get-RegValue $a.Key 'PnPCapabilities'
        $new = if ($null -eq $old) { 24 } else { ([int]$old) -bor 24 }
        if ($null -ne $old -and [int]$old -eq $new) { continue }
        try { Set-OptReg $a.Key 'PnPCapabilities' $new 'DWord' '네트워크 카드 절전 끄기'; [void]$changed.Add($a.Name) } catch { Write-OptFail "네트워크 카드 절전: $($a.Name) ($($_.Exception.Message))" }
    }
    if ($changed.Count) {
        Write-OptOk "네트워크 카드 절전 끄기: $(@($changed) -join ', ') (재부팅 후 적용)"
        Write-WorkLog "최적화: 네트워크 카드 절전 끄기 ($(@($changed) -join ', '))"
    } else { Write-OptSkip '네트워크 카드 절전: 이미 꺼져 있거나 해당 장치가 없습니다.' }
}

# ---------------------------------------------------------------- 시각 효과
function Optimize-VisualEffects {
    $h = Get-UserHive
    $desk = "$h\Control Panel\Desktop"
    $adv  = "$h\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
    $label = '시각 효과 줄이기'
    try {
        Set-OptReg "$h\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" 'VisualFXSetting' 3 'DWord' $label
        Set-OptReg "$desk\WindowMetrics" 'MinAnimate' '0' 'String' $label          # 창 최소화·최대화 애니메이션
        Set-OptReg $adv 'TaskbarAnimations' 0 'DWord' $label                       # 작업 표시줄 애니메이션
        Set-OptReg $adv 'ListviewAlphaSelect' 0 'DWord' $label                     # 반투명 선택 사각형
        if ((Get-OsInfo).IsVistaUp) { Set-OptReg "$h\Software\Microsoft\Windows\DWM" 'EnableAeroPeek' 0 'DWord' $label }
        $mask = Get-RegRaw $desk 'UserPreferencesMask'
        if ($mask -and $mask.Kind -eq 'Binary' -and @($mask.Value).Count -ge 5) {
            $b = [byte[]]$mask.Value.Clone()
            $b[0] = $b[0] -band 0xF1   # 메뉴·콤보 상자 애니메이션, 목록 부드럽게 스크롤
            $b[1] = $b[1] -band 0xF3   # 선택·도구 설명 페이드
            $b[2] = $b[2] -band 0xFB
            $b[4] = $b[4] -band 0xFD
            Set-OptReg $desk 'UserPreferencesMask' $b 'Binary' $label
        }
        Set-OptReg $desk 'FontSmoothing' '2' 'String' $label                        # 글꼴 다듬기는 켜 둠 (글씨가 깨져 보이지 않게)
        Write-OptOk '시각 효과 줄이기 (글꼴 다듬기는 유지) - 로그아웃하거나 재부팅하면 완전히 적용'
        Write-WorkLog '최적화: 시각 효과 줄이기 (애니메이션 끄기, 글꼴 다듬기 유지)'
    } catch { Write-OptFail "시각 효과: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------- 디스크 최적화
function Get-SystemDiskMedia {
    if (-not (Get-OsInfo).IsWin8Up) { return '' }
    $idx = Get-SystemDiskIndex
    try {
        foreach ($p in @(Get-PhysicalDisk -ErrorAction Stop)) {
            if ([string]$p.DeviceId -eq [string]$idx) {
                $m = [string]$p.MediaType
                if ($m -eq 'SSD' -or $m -eq 'HDD') { return $m }
            }
        }
    } catch { }
    return ''
}

function Optimize-Disk([switch]$Quick) {
    $os = Get-OsInfo
    $drive = $env:SystemDrive
    $media = Get-SystemDiskMedia
    if (-not $media -and -not $Quick) {
        $a = Read-Host "  $drive 드라이브가 SSD인가요? (Y = SSD, N = 하드디스크, 엔터 = 건너뛰기)"
        if (Test-Yes $a) { $media = 'SSD' } elseif ($a -match '^\s*[Nnㅜ]') { $media = 'HDD' }
    }
    if (-not $media) { Write-OptSkip "디스크 최적화: $drive 디스크 종류를 알 수 없어 건너뜁니다 (메뉴 3-2에서 직접 고를 수 있음)."; return }

    if ($media -eq 'SSD') {
        if ($os.IsWin8Up) {
            try {
                Optimize-Volume -DriveLetter $drive.TrimEnd(':') -ReTrim -ErrorAction Stop
                Write-OptOk "SSD 최적화(TRIM): $drive"
                Write-WorkLog "최적화: SSD 최적화(TRIM) $drive"
            } catch { Write-OptFail "SSD 최적화: $($_.Exception.Message)" }
        } elseif ($os.IsXP) {
            Write-OptSkip 'SSD: Windows XP는 TRIM을 지원하지 않습니다. SSD는 조각 모음하지 않습니다.'
        } else {
            $t = (@(& fsutil.exe behavior query DisableDeleteNotify 2>$null)) -join ' '
            if ($t -match '=\s*1') {
                Set-OptReg 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\FileSystem' 'DisableDeleteNotification' 0 'DWord' 'SSD TRIM 켜기'
                Write-OptOk 'SSD TRIM 켜기 (꺼져 있었음)'
                Write-WorkLog '최적화: SSD TRIM 켜기'
            } else { Write-OptSkip 'SSD: TRIM이 켜져 있어 Windows가 자동으로 관리합니다. SSD는 조각 모음하지 않습니다.' }
        }
        return
    }

    if ($Quick) { Write-OptSkip '하드디스크 조각 모음은 오래 걸려서 빠른 최적화에서 뺐습니다 (메뉴 3-2에서 실행).'; return }
    Write-Host "  하드디스크 조각 모음은 30분~몇 시간 걸릴 수 있습니다. 그동안 PC를 써도 되지만 느릴 수 있습니다." -ForegroundColor Yellow
    if (-not (Test-Yes (Read-Host '  시작할까요? (Y/N)'))) { Write-OptSkip '조각 모음 취소'; return }
    $t0 = Get-Date
    try {
        if ($os.IsWin8Up) { Optimize-Volume -DriveLetter $drive.TrimEnd(':') -Defrag -Verbose -ErrorAction Stop }
        else {
            $argList = if ($os.Family -eq '7') { "$drive /U /V" } else { "$drive -v" }
            [void](Start-Process defrag.exe -ArgumentList $argList -NoNewWindow -Wait -PassThru)
        }
        $min = [int]((Get-Date) - $t0).TotalMinutes
        Write-OptOk "하드디스크 조각 모음: $drive (${min}분)"
        Write-WorkLog "최적화: 하드디스크 조각 모음 $drive"
    } catch { Write-OptFail "조각 모음: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------- 네트워크 / 광고 / 배달 최적화
function Clear-DnsCache {
    & ipconfig.exe /flushdns | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-OptOk 'DNS 캐시 비우기'; Write-WorkLog '최적화: DNS 캐시 비우기' }
    else { Write-OptFail 'DNS 캐시 비우기' }
}

function Test-Win10Up { $f = (Get-OsInfo).Family; return ($f -eq '10' -or $f -eq '11') }

function Disable-WindowsAds {
    if (-not (Test-Win10Up)) { Write-OptSkip '광고·추천 끄기: Windows 10/11에만 해당합니다.'; return }
    $h = Get-UserHive
    $label = '광고·추천 끄기'
    try {
        $cdm = "$h\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
        foreach ($n in 'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-310093Enabled',
                       'SubscribedContent-338393Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled',
                       'SystemPaneSuggestionsEnabled', 'SilentInstalledAppsEnabled', 'SoftLandingEnabled', 'RotatingLockScreenOverlayEnabled') {
            Set-OptReg $cdm $n 0 'DWord' $label
        }
        Set-OptReg "$h\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement" 'ScoobeSystemSettingEnabled' 0 'DWord' $label
        Set-OptReg "$h\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'ShowSyncProviderNotifications' 0 'DWord' $label
        if ((Get-OsInfo).Family -eq '11') { Set-OptReg "$h\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'Start_IrisRecommendations' 0 'DWord' $label }
        Set-OptReg "$h\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" 'Enabled' 0 'DWord' $label
        Write-OptOk '광고·추천 끄기 (시작 메뉴 추천 앱, 팁, 잠금 화면 광고, 자동 설치 앱, 광고 ID)'
        Write-WorkLog '최적화: Windows 광고·추천 끄기'
    } catch { Write-OptFail "광고·추천 끄기: $($_.Exception.Message)" }
}

$DoSettingsKey = 'HKEY_USERS\S-1-5-20\Software\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Settings'
function Disable-DeliveryUpload {
    if (-not (Test-Win10Up)) { Write-OptSkip '배달 최적화: Windows 10/11에만 해당합니다.'; return }
    if (-not (@(Get-RegSubKeyNames 'HKEY_USERS') -contains 'S-1-5-20')) { Write-OptSkip '배달 최적화: 설정을 찾지 못했습니다.'; return }
    $cur = Get-RegValue $DoSettingsKey 'DownloadMode'
    if ($null -ne $cur -and [int]$cur -eq 0) { Write-OptSkip '배달 최적화: 이미 꺼져 있습니다.'; return }
    try {
        Set-OptReg $DoSettingsKey 'DownloadMode' 0 'DWord' '배달 최적화 끄기'
        Write-OptOk '배달 최적화 끄기 (다른 PC에 업데이트 올려 주기 중지 → 인터넷 절약)'
        Write-WorkLog '최적화: 배달 최적화(업데이트 공유) 끄기'
    } catch { Write-OptFail "배달 최적화: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------- 현재 상태 (메뉴·보고서용)
function Get-OptimizeStatus {
    $os = Get-OsInfo
    $rows = New-Object System.Collections.ArrayList
    $kind = if (Test-Desktop) { '데스크톱' } else { '노트북' }
    $pw = Get-ActivePowerScheme
    $pwText = if ($pw) { "$($pw.Name) ($kind)" } else { "확인 불가 ($kind)" }
    if ($pw -and $kind -eq '데스크톱' -and $pw.Guid -eq $PowerSaver) { $pwText += ' - 절전 모드라 느릴 수 있음' }
    [void]$rows.Add((KV '전원 옵션' $pwText))
    if ($pw) {
        $u = Get-PowerValue $pw.Guid $UsbSub $UsbSuspend
        if ($u) { [void]$rows.Add((KV 'USB 절전 (전원 연결 시)' $(if ($u.AC -eq 0) { '꺼짐 (권장)' } else { '켜짐' }))) }
    }
    $nics = @(Get-NetAdapterClassKeys)
    $nicOn = @($nics | Where-Object { $v = Get-RegValue $_.Key 'PnPCapabilities'; $null -eq $v -or ([int]$v -band 24) -ne 24 }).Count
    [void]$rows.Add((KV '네트워크 카드 절전' $(if ($nics.Count -eq 0) { '확인 불가' } elseif ($nicOn) { "켜짐 (${nicOn}개)" } else { '꺼짐 (권장)' })))
    $h = Get-UserHive
    $fx = Get-RegValue "$h\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" 'VisualFXSetting'
    $anim = Get-RegValue "$h\Control Panel\Desktop\WindowMetrics" 'MinAnimate'
    [void]$rows.Add((KV '시각 효과 (애니메이션)' $(if ([string]$anim -eq '0' -or $fx -eq 2) { '줄임' } else { '기본 (켜짐)' })))
    if (Test-Win10Up) {
        $ads = Get-RegValue "$h\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" 'SubscribedContent-338388Enabled'
        [void]$rows.Add((KV '광고·추천' $(if ($null -ne $ads -and [int]$ads -eq 0) { '꺼짐' } else { '켜짐 (기본)' })))
        $do = Get-RegValue $DoSettingsKey 'DownloadMode'
        [void]$rows.Add((KV '배달 최적화 (업데이트 공유)' $(if ($null -ne $do -and [int]$do -eq 0) { '꺼짐' } elseif ($do -eq 1) { '같은 네트워크만' } elseif ($do -eq 3) { '인터넷의 PC와도 공유' } else { '기본' })))
    }
    $groups = @(Get-OptBackupEntries | ForEach-Object { $_.Label } | Sort-Object -Unique)
    [void]$rows.Add((KV '되돌릴 수 있는 최적화' $(if ($groups.Count) { $groups -join ', ' } else { '없음' })))
    return @($rows)
}

# ---------------------------------------------------------------- 메뉴: 빠른 최적화 / 골라서 하기 / 되돌리기
function Test-AdminOrWarn {
    if (Test-Admin) { return $true }
    Write-Host ' 관리자 권한이 필요합니다. 프로그램을 다시 실행해서 권한을 허용하세요.' -ForegroundColor Red
    return $false
}

function Invoke-QuickOptimize {
    if (-not (Test-AdminOrWarn)) { return }
    $win10 = Test-Win10Up
    Write-Host ''
    Write-Host ' 빠른 최적화 - 아래 항목을 한 번에 적용합니다 (모두 되돌리기 가능, 메뉴 3-6)' -ForegroundColor White
    Write-Host '   - 전원 옵션: 데스크톱은 고성능 (노트북은 절전 모드일 때만 균형 조정으로)'
    Write-Host '   - USB·네트워크 카드 절전 끄기 (프린터·인터넷 끊김 방지)'
    Write-Host '   - 시각 효과 줄이기 (글꼴 다듬기는 유지)'
    Write-Host '   - SSD 최적화(TRIM) (하드디스크 조각 모음은 오래 걸려서 제외)'
    Write-Host '   - DNS 캐시 비우기'
    if ($win10) {
        Write-Host '   - 광고·추천 끄기'
        Write-Host '   - 배달 최적화(업데이트 공유) 끄기'
    }
    Write-Host ''
    if (Test-Yes (Read-Host ' 먼저 복원 지점을 만들까요? 더 안전합니다 (Y/N)')) { New-RestorePoint; Write-Host '' }
    if (-not (Test-Yes (Read-Host ' 최적화를 시작할까요? (Y/N)'))) { Write-Host ' 취소했습니다.'; return }
    Write-Host ''
    Optimize-PowerPlan
    Optimize-DevicePower
    Optimize-VisualEffects
    Optimize-Disk -Quick
    Clear-DnsCache
    if ($win10) { Disable-WindowsAds; Disable-DeliveryUpload }
    Write-Host ''
    Write-Host ' 끝났습니다. 일부는 로그아웃하거나 재부팅하면 완전히 적용됩니다.' -ForegroundColor Green
    Write-Host ' 원래대로 돌리려면 메뉴 3-6 "최적화 되돌리기"를 쓰세요.' -ForegroundColor DarkGray
}

function Invoke-OptimizeMenu {
    if (-not (Test-AdminOrWarn)) { return }
    Write-Host ''
    Write-Host ' 현재 상태' -ForegroundColor White
    foreach ($r in (Get-OptimizeStatus)) { Write-Host ('   {0}: {1}' -f $r.K, $r.V) -ForegroundColor DarkGray }
    Write-Host ''
    $items = @(
        @('전원 옵션 최적화', 'Optimize-PowerPlan'),
        @('USB·네트워크 카드 절전 끄기', 'Optimize-DevicePower'),
        @('시각 효과 줄이기', 'Optimize-VisualEffects'),
        @('디스크 최적화 (SSD TRIM / 하드디스크 조각 모음)', 'Optimize-Disk'),
        @('DNS 캐시 비우기', 'Clear-DnsCache'),
        @('광고·추천 끄기 (Windows 10/11)', 'Disable-WindowsAds'),
        @('배달 최적화 끄기 (Windows 10/11)', 'Disable-DeliveryUpload')
    )
    for ($i = 0; $i -lt $items.Count; $i++) { Write-Host ('  {0}. {1}' -f ($i + 1), $items[$i][0]) }
    $nums = @(Read-Numbers (Read-Host ' 할 번호 (예: 1,3,5 / 엔터 = 취소)') $items.Count)
    if ($nums.Count -eq 0) { Write-Host ' 취소했습니다.'; return }
    Write-Host ''
    foreach ($n in $nums) { & $items[$n - 1][1] }
    Write-Host ''
    Write-Host ' 원래대로 돌리려면 메뉴 3-6 "최적화 되돌리기"를 쓰세요.' -ForegroundColor DarkGray
}

function Invoke-OptimizeUndo {
    if (-not (Test-AdminOrWarn)) { return }
    $entries = @(Get-OptBackupEntries)
    if ($entries.Count -eq 0) { Write-Host ' 되돌릴 최적화 기록이 없습니다.' -ForegroundColor Yellow; return }
    $groups = @($entries | Group-Object Label)
    Write-Host ''
    Write-Host ' 이 PC에서 바꾼 최적화' -ForegroundColor White
    for ($i = 0; $i -lt $groups.Count; $i++) {
        $g = $groups[$i]
        $first = @($g.Group)[0].Time
        Write-Host ('  {0}. {1}  ({2}개 설정, {3})' -f ($i + 1), $g.Name, $g.Count, $first)
    }
    $a = Read-Host ' 되돌릴 번호 (예: 1,3 / A = 전부 / 엔터 = 취소)'
    $pick = if ($a -match '^\s*[Aaㅁ]\s*$') { @(1..$groups.Count) } else { @(Read-Numbers $a $groups.Count) }
    if ($pick.Count -eq 0) { Write-Host ' 취소했습니다.'; return }
    $done = New-Object System.Collections.ArrayList
    foreach ($n in $pick) {
        $g = $groups[$n - 1]
        $fail = 0
        foreach ($e in @($g.Group)) { try { Restore-OptEntry $e } catch { $fail++ } }
        if ($fail) { Write-OptFail "$($g.Name): ${fail}개 설정을 되돌리지 못했습니다." }
        else { Write-OptOk "$($g.Name) 되돌림"; [void]$done.Add($g.Name) }
    }
    if ($done.Count) { Write-WorkLog "최적화 되돌리기: $(@($done) -join ', ')" }
    Write-Host ' 로그아웃하거나 재부팅하면 완전히 원래대로 돌아갑니다.' -ForegroundColor DarkGray
}

# ---------------------------------------------------------------- 시스템 파일 검사
function Invoke-SystemFileCheck {
    if (-not (Test-AdminOrWarn)) { return }
    $os = Get-OsInfo
    if ($os.IsXP) { Write-Host ' Windows XP는 설치 CD가 있어야 검사할 수 있어 지원하지 않습니다.' -ForegroundColor Yellow; return }
    Write-Host ''
    Write-Host ' 손상된 Windows 시스템 파일을 찾아 고칩니다. 15~40분 걸리고, 그동안 PC를 써도 됩니다.' -ForegroundColor White
    Write-Host ' 블루스크린, 프로그램이 이유 없이 꺼짐, 업데이트 실패가 있는 PC에 좋습니다.' -ForegroundColor DarkGray
    if ($os.IsWin8Up) { Write-Host ' 1단계(DISM)는 인터넷에서 원본 파일을 받습니다. 인터넷이 없으면 2단계만 의미가 있습니다.' -ForegroundColor DarkGray }
    if (-not (Test-Yes (Read-Host ' 시작할까요? (Y/N)'))) { Write-Host ' 취소했습니다.'; return }
    $t0 = Get-Date
    $dismText = ''
    if ($os.IsWin8Up) {
        Write-Host ''
        Write-Host ' [1/2] Windows 이미지 복구 (DISM)...' -ForegroundColor Cyan
        $p = Start-Process dism.exe -ArgumentList '/Online /Cleanup-Image /RestoreHealth' -NoNewWindow -Wait -PassThru
        $dismText = if ($p.ExitCode -eq 0) { 'DISM 정상' } else { "DISM 오류 코드 $($p.ExitCode)" }
    }
    Write-Host ''
    Write-Host ' [2/2] 시스템 파일 검사 (SFC)...' -ForegroundColor Cyan
    [void](Start-Process sfc.exe -ArgumentList '/scannow' -NoNewWindow -Wait -PassThru)

    # 결과: CBS.log에서 이번 검사 기록만 읽기
    $since = $t0.ToString('yyyy-MM-dd HH:mm:ss')
    $lines = @(& findstr.exe /c:"[SR]" "$env:SystemRoot\Logs\CBS\CBS.log" 2>$null | Where-Object { $_.Length -ge 19 -and $_.Substring(0, 19).CompareTo($since) -ge 0 })
    $cannot = @($lines | Where-Object { $_ -match 'Cannot repair' }).Count
    $fixed  = @($lines | Where-Object { $_ -match 'Repairing corrupted file|Repaired file' }).Count
    $min = [int]((Get-Date) - $t0).TotalMinutes
    Write-Host ''
    if ($lines.Count -eq 0) { $result = '결과 기록을 읽지 못함 (위 화면 메시지 확인)'; $color = 'Yellow' }
    elseif ($cannot) { $result = "고칠 수 없는 손상 파일 ${cannot}개 - Windows 재설치나 전문 점검 권장"; $color = 'Red' }
    elseif ($fixed) { $result = "손상된 파일 ${fixed}개를 고쳤습니다 - 재부팅 권장"; $color = 'Green' }
    else { $result = '손상된 시스템 파일이 없습니다'; $color = 'Green' }
    Write-Host " 결과: $result (${min}분)" -ForegroundColor $color
    $logText = "시스템 파일 검사: $result"
    if ($dismText) { $logText += " / $dismText" }
    Write-WorkLog $logText
}

# ---------------------------------------------------------------- Windows 업데이트 찌꺼기 정리
function Invoke-ComponentCleanup {
    if (-not (Test-AdminOrWarn)) { return }
    $os = Get-OsInfo
    if ($os.IsXP) { Write-Host ' Windows XP는 지원하지 않습니다. 메뉴 2-3 임시 파일 정리를 쓰세요.' -ForegroundColor Yellow; return }
    Write-Host ''
    Write-Host ' 설치가 끝난 오래된 Windows 업데이트 파일을 정리합니다. 보통 1~10GB가 확보되고 10~30분 걸립니다.' -ForegroundColor White
    Write-Host ' 주의: 정리 뒤에는 이미 설치된 업데이트를 제거(되돌리기)할 수 없게 될 수 있습니다.' -ForegroundColor Yellow
    if (-not (Test-Yes (Read-Host ' 시작할까요? (Y/N)'))) { Write-Host ' 취소했습니다.'; return }
    $before = (Get-SystemDriveInfo).Free
    $t0 = Get-Date
    if ($os.IsWin8Up) {
        $p = Start-Process dism.exe -ArgumentList '/Online /Cleanup-Image /StartComponentCleanup' -NoNewWindow -Wait -PassThru
        $ok = ($p.ExitCode -eq 0)
    } else {
        # Windows Vista / 7: 디스크 정리의 "Windows 업데이트 정리", "서비스 팩 백업 파일" 항목만 실행
        $vc = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
        $targets = @(Get-RegSubKeyNames $vc | Where-Object { $_ -eq 'Update Cleanup' -or $_ -eq 'Service Pack Cleanup' })
        if ($targets.Count -eq 0) { Write-Host ' 이 PC의 디스크 정리에는 업데이트 정리 항목이 없습니다 (Windows 7 SP1 업데이트 필요).' -ForegroundColor Yellow; return }
        foreach ($t in $targets) { Set-RegValue "$vc\$t" 'StateFlags0077' 2 'DWord' }
        Write-Host ' 디스크 정리 창이 잠깐 뜰 수 있습니다...' -ForegroundColor DarkGray
        $p = Start-Process cleanmgr.exe -ArgumentList '/sagerun:77' -Wait -PassThru
        foreach ($t in $targets) { Remove-RegValue "$vc\$t" 'StateFlags0077' }
        $ok = $true
    }
    $freed = (Get-SystemDriveInfo).Free - $before
    if ($freed -lt 0) { $freed = 0 }
    $min = [int]((Get-Date) - $t0).TotalMinutes
    if ($ok) {
        Write-OptOk "Windows 업데이트 찌꺼기 정리: $(Format-Size $freed) 확보 (${min}분)"
        if ($os.Family -eq '7' -or $os.Family -eq 'Vista') { Write-Host ' Windows 7은 재부팅할 때 나머지 정리가 진행될 수 있습니다.' -ForegroundColor DarkGray }
        Write-WorkLog "Windows 업데이트 찌꺼기 정리: $(Format-Size $freed) 확보"
    } else { Write-OptFail "정리 실패 (오류 코드 $($p.ExitCode))" }
}

# ---------------------------------------------------------------- 큰 폴더·파일 찾기 (보여 주기만, 삭제 안 함)
function Get-FolderNote([string]$path) {
    $rest = $path.Substring(3)
    if ($rest -match '^(Windows|ProgramData|System Volume Information|Recovery)(\\|$)') { return '시스템 - 직접 지우지 마세요' }
    if ($rest -match '^Program Files( \(x86\))?(\\|$)') { return '설치된 프로그램 - 안 쓰면 고객이 프로그램 제거' }
    if ($rest -match '^\$Recycle\.Bin') { return '휴지통 - 고객 확인 후 비우기' }
    if ($rest -match '\\(AppData\\Local|Local Settings)\\Temp$') { return '임시 파일 - 메뉴 2-3으로 정리' }
    if ($rest -match '\\(AppData|Application Data|Local Settings)(\\|$)') { return '프로그램 데이터 (캐시 등) - 프로그램 설정에서 정리' }
    if ($rest -match '\\(Downloads|Desktop|Documents|Videos|Pictures|Music|My Documents|바탕 화면|다운로드)(\\|$)') { return '고객 파일 - 고객 확인 후 정리' }
    return ''
}

function Find-BigFolders {
    $drives = @(Get-Wmi Win32_LogicalDisk 'DriveType=3' | Sort-Object DeviceID)
    Write-Host ''
    foreach ($d in $drives) {
        $pct = if ([double]$d.Size -gt 0) { [int]([double]$d.FreeSpace / [double]$d.Size * 100) } else { 0 }
        $c = if ($pct -lt 10) { 'Red' } elseif ($pct -lt 20) { 'Yellow' } else { 'Gray' }
        Write-Host ("   {0}  여유 {1} / 전체 {2} ({3}%)" -f $d.DeviceID, (Format-Size $d.FreeSpace), (Format-Size $d.Size), $pct) -ForegroundColor $c
    }
    $a = (Read-Host " 살펴볼 드라이브 (엔터 = $env:SystemDrive)").Trim().TrimEnd('\').ToUpper()
    if (-not $a) { $a = $env:SystemDrive }
    if ($a -match '^[A-Z]$') { $a += ':' }
    if (-not (Test-Path -LiteralPath "$a\")) { Write-Host ' 그런 드라이브가 없습니다.' -ForegroundColor Red; return }
    $root = "$a\"

    Write-Host " $root 를 살펴보는 중 (몇 분 걸릴 수 있음, 아무것도 지우지 않습니다)" -ForegroundColor Cyan
    $sizes = @{}; $depthOf = @{}
    $bigFiles = New-Object System.Collections.ArrayList
    $denied = 0; $dirs = 0
    $stack = New-Object System.Collections.Stack
    $stack.Push(@($root, 0, @()))
    while ($stack.Count -gt 0) {
        $item = $stack.Pop()
        $path = [string]$item[0]; $depth = [int]$item[1]; $chain = @($item[2])
        $di = New-Object IO.DirectoryInfo $path
        $sum = [double]0
        try {
            foreach ($f in $di.GetFiles()) {
                $sum += $f.Length
                if ($f.Length -ge 1GB) { [void]$bigFiles.Add((New-Obj @{ Path = $f.FullName; Bytes = [double]$f.Length })) }
            }
        } catch { $denied++ }
        foreach ($k in $chain) { $sizes[$k] = [double]$sizes[$k] + $sum }
        try {
            foreach ($s in $di.GetDirectories()) {
                if (($s.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                $nd = $depth + 1
                $nc = $chain
                # 3단계까지, 사용자 AppData 아래는 5단계까지 (AppData\Local\프로그램 수준으로 보이게)
                if ($nd -le 3 -or ($nd -le 5 -and $s.FullName -match '^[A-Za-z]:\\(Users|Documents and Settings)\\[^\\]+\\(AppData|Local Settings|Application Data)\\')) { $nc = @($chain) + @($s.FullName); $depthOf[$s.FullName] = $nd }
                $stack.Push(@($s.FullName, $nd, $nc))
            }
        } catch { }
        $dirs++
        if ($dirs % 3000 -eq 0) { Write-Host '.' -NoNewline }
    }
    Write-Host ''

    $top1 = @($sizes.Keys | Where-Object { $depthOf[$_] -eq 1 } | Sort-Object { $sizes[$_] } -Descending | Select-Object -First 8)
    $appRe = '^[A-Za-z]:\\(Users|Documents and Settings)\\[^\\]+\\(AppData|Local Settings|Application Data)(\\|$)'
    $leafRe = '^[A-Za-z]:\\Users\\[^\\]+\\AppData\\[^\\]+\\[^\\]+$|^[A-Za-z]:\\Documents and Settings\\[^\\]+\\(Application Data\\[^\\]+|Local Settings\\[^\\]+\\[^\\]+)$'
    $deep = @($sizes.Keys | Where-Object { ($depthOf[$_] -eq 3 -and $_ -notmatch $appRe) -or ($_ -match $leafRe) } | Sort-Object { $sizes[$_] } -Descending | Select-Object -First 15)
    $files = @($bigFiles | Sort-Object Bytes -Descending | Select-Object -First 10)

    $rows1 = @($top1 | ForEach-Object { New-Obj @{ Path = $_; Size = Format-Size $sizes[$_]; Note = (Get-FolderNote $_) } })
    $rows3 = @($deep | ForEach-Object { New-Obj @{ Path = $_; Size = Format-Size $sizes[$_]; Note = (Get-FolderNote $_) } })
    $rowsF = @($files | ForEach-Object {
        $n = Get-FolderNote $_.Path
        if ($_.Path -match '\\(pagefile|hiberfil|swapfile)\.sys$') { $n = '가상 메모리 / 최대 절전 파일 (시스템)' }
        New-Obj @{ Path = $_.Path; Size = Format-Size $_.Bytes; Note = $n }
    })

    Write-Host ''
    Write-Host ' [큰 폴더 - 첫 단계]' -ForegroundColor White
    foreach ($r in $rows1) { Write-Host ('  {0,10}  {1}  {2}' -f $r.Size, $r.Path, $r.Note) }
    Write-Host ''
    Write-Host ' [큰 폴더 - 자세히]' -ForegroundColor White
    foreach ($r in $rows3) { Write-Host ('  {0,10}  {1}  {2}' -f $r.Size, $r.Path, $r.Note) }
    if ($rowsF.Count) {
        Write-Host ''
        Write-Host ' [1GB 넘는 파일]' -ForegroundColor White
        foreach ($r in $rowsF) { Write-Host ('  {0,10}  {1}  {2}' -f $r.Size, $r.Path, $r.Note) }
    }
    if ($denied) { Write-Host " (접근할 수 없는 폴더 ${denied}개는 빼고 계산했습니다)" -ForegroundColor DarkGray }
    Write-Host ' 이 기능은 보여 주기만 합니다. 지울지는 고객과 상의하세요.' -ForegroundColor Yellow

    Initialize-Dir $ReportDir
    $stamp = Get-Date
    $hd = @('폴더', '크기', '참고'); $pr = @('Path', 'Size', 'Note')
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>큰 폴더</title><style>$(Get-ReportCss)</style></head><body>" +
            "<h1>$(Enc $root) 큰 폴더·파일</h1><div class='meta'>PC: $(Enc $env:COMPUTERNAME) · $($stamp.ToString('yyyy-MM-dd HH:mm'))</div>" +
            '<h2>큰 폴더 (첫 단계)</h2>' + (ConvertTo-HtmlTable $rows1 $hd $pr) +
            '<h2>큰 폴더 (자세히)</h2>' + (ConvertTo-HtmlTable $rows3 $hd $pr) +
            '<h2>1GB 넘는 파일</h2>' + (ConvertTo-HtmlTable $rowsF @('파일', '크기', '참고') $pr '없음') +
            "<p class='note'>보여 주기만 하는 목록입니다. 시스템 폴더는 직접 지우지 마세요.</p></body></html>"
    $path = Join-Path $ReportDir ('큰폴더_{0}_{1}.html' -f $stamp.ToString('yyyyMMdd_HHmm'), $a.TrimEnd(':'))
    Write-Utf8File $path $html
    Add-VisitDoc $path
    Write-Host " 저장: $path" -ForegroundColor Green
    Write-WorkLog "큰 폴더·파일 찾기: $a (보여 주기만, 삭제 안 함)"
}
