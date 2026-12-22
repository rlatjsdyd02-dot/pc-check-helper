# 스캔 폴더 설정 도우미 (복합기 "PC로 스캔" = SMB 공유 폴더)
# 모든 변경은 요약을 보여 주고 확인을 받은 뒤 합니다. 이 도구로 만든 것은 "설정 지우기"로 되돌릴 수 있습니다.

$ScanStateKey = 'HKLM\SOFTWARE\PcCheckHelper\ScanSetup'
$FileShareGroup = '@FirewallAPI.dll,-28502'   # "파일 및 프린터 공유" 방화벽 규칙 그룹 (언어와 무관)
$HideUserKey = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts\UserList'

# ---------------------------------------------------------------- 상태 점검
function Get-FileSharingFirewall {
    # 반환: 'on' / 'off' / 'fw-off'(방화벽 꺼짐) / 'unknown'
    try {
        if ((Get-OsInfo).IsXP) {
            $prof = (New-Object -ComObject HNetCfg.FwMgr).LocalPolicy.CurrentProfile
            if (-not $prof.FirewallEnabled) { return 'fw-off' }
            foreach ($s in $prof.Services) { if ([int]$s.Type -eq 0) { if ($s.Enabled) { return 'on' } else { return 'off' } } }
            return 'unknown'
        }
        $fw = New-Object -ComObject HNetCfg.FwPolicy2
        $cur = [int]$fw.CurrentProfileTypes
        $anyOn = $false
        foreach ($bit in 1, 2, 4) { if (($cur -band $bit) -and $fw.FirewallEnabled($bit)) { $anyOn = $true } }
        if (-not $anyOn) { return 'fw-off' }
        if ($fw.IsRuleGroupCurrentlyEnabled($FileShareGroup)) { return 'on' }
        return 'off'
    } catch { return 'unknown' }
}

function Enable-FileSharingFirewall {
    if ((Get-OsInfo).IsXP) {
        $prof = (New-Object -ComObject HNetCfg.FwMgr).LocalPolicy.CurrentProfile
        foreach ($s in $prof.Services) { if ([int]$s.Type -eq 0) { $s.Enabled = $true } }
        return
    }
    $fw = New-Object -ComObject HNetCfg.FwPolicy2
    $fw.EnableRuleGroup([int]$fw.CurrentProfileTypes, $FileShareGroup, $true)
}

function Get-PublicNetworks {
    if (-not (Get-OsInfo).IsWin8Up) { return @() }
    try { return @(Get-NetConnectionProfile -ErrorAction Stop | Where-Object { [string]$_.NetworkCategory -eq 'Public' }) } catch { return @() }
}

function Get-Smb1State {
    $os = Get-OsInfo
    if ($os.IsXP) { return '켜짐 (XP는 SMB1만 지원)' }
    if ($os.IsWin8Up) {
        try { if ((Get-SmbServerConfiguration -ErrorAction Stop).EnableSMB1Protocol) { return '켜짐' } else { return '꺼짐' } } catch { return '알 수 없음' }
    }
    $v = Get-RegValue 'HKLM\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' 'SMB1'
    if ($null -ne $v -and [int]$v -eq 0) { return '꺼짐' }
    return '켜짐'
}

function Get-UserShares {
    return @(Get-Wmi Win32_Share | Where-Object { [long]$_.Type -eq 0 -and -not ([string]$_.Name).EndsWith('$') })
}

function Test-LocalUser([string]$name) {
    return (@(Get-Wmi Win32_UserAccount "LocalAccount=TRUE AND Name='$($name.Replace("'", "\'"))'").Count -gt 0)
}

function Read-PlainPassword([string]$prompt) {
    $s = Read-Host $prompt -AsSecureString
    if ($s -is [System.Security.SecureString]) {
        $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
        try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
    }
    return [string]$s
}

function Write-ScanCheck([string]$level, [string]$text) {
    $tag = switch ($level) { 'ok' { '[정상]' } 'warn' { '[주의]' } 'bad' { '[문제]' } default { '[참고]' } }
    $c = switch ($level) { 'ok' { 'Green' } 'warn' { 'Yellow' } 'bad' { 'Red' } default { 'Gray' } }
    Write-Host "  $tag $text" -ForegroundColor $c
}

function Show-ScanStatus {
    $nets = @(Get-NetworkInfo | Where-Object { $_.Gateway })
    $ips = @($nets | ForEach-Object { $_.IPs } | Where-Object { $_ })
    Write-ScanCheck 'info' ("PC 이름: {0}   IP: {1}" -f $env:COMPUTERNAME, $(if ($ips.Count) { $ips -join ', ' } else { '(없음)' }))
    if (@($nets | Where-Object { $_.DHCP -like '자동*' }).Count) {
        Write-ScanCheck 'warn' 'PC IP가 자동(DHCP)입니다 - 공유기가 IP를 바꾸면 스캔이 끊깁니다. 복합기에 PC 이름을 쓰거나, 공유기에서 이 PC IP를 고정하세요.'
    }
    $srv = @(Get-Wmi Win32_Service "Name='LanmanServer'")
    if ($srv.Count -and $srv[0].State -eq 'Running') { Write-ScanCheck 'ok' '파일 공유 서비스(Server): 실행 중' }
    else { Write-ScanCheck 'bad' '파일 공유 서비스(Server)가 멈춰 있습니다 - 설정할 때 시작합니다' }
    switch (Get-FileSharingFirewall) {
        'on'     { Write-ScanCheck 'ok' '방화벽: 파일 및 프린터 공유 허용됨' }
        'off'    { Write-ScanCheck 'warn' '방화벽: 파일 및 프린터 공유가 막혀 있습니다 - 설정할 때 허용합니다' }
        'fw-off' { Write-ScanCheck 'info' 'Windows 방화벽이 꺼져 있습니다 (다른 백신 방화벽이 막을 수 있음)' }
        default  { Write-ScanCheck 'info' '방화벽 상태를 확인하지 못했습니다' }
    }
    $pub = @(Get-PublicNetworks)
    if ($pub.Count) { Write-ScanCheck 'warn' ("네트워크가 '공용'으로 되어 있습니다 ({0}) - 공용이면 공유 폴더가 막힙니다" -f ((@($pub | ForEach-Object { $_.Name })) -join ', ')) }
    $smb1 = Get-Smb1State
    if ($smb1 -eq '꺼짐') { Write-ScanCheck 'info' 'SMB1: 꺼짐 (안전). 아주 오래된 복합기가 SMB1만 지원하면 스캔이 안 될 수 있습니다' }
    else { Write-ScanCheck 'info' "SMB1: $smb1" }
    $shares = @(Get-UserShares)
    if ($shares.Count) { Write-ScanCheck 'info' ('지금 있는 공유 폴더: ' + ((@($shares | ForEach-Object { "$($_.Name) ($($_.Path))" })) -join ', ')) }
    $st = Read-ScanState
    if ($st) { Write-ScanCheck 'info' "이 도구로 만든 스캔 설정: \\$env:COMPUTERNAME\$($st.Share) ($($st.Folder), 계정 $($st.User), $($st.Time))" }
}

# ---------------------------------------------------------------- 상태 저장 (되돌리기용)
function Save-ScanState($o) {
    foreach ($n in 'Share', 'Folder', 'User', 'UserCreated', 'Time') { Set-RegValue $ScanStateKey $n ([string]$o.$n) 'String' }
}
function Read-ScanState {
    $share = Get-RegValue $ScanStateKey 'Share'
    if (-not $share) { return $null }
    New-Obj @{ Share = $share; Folder = Get-RegValue $ScanStateKey 'Folder'; User = Get-RegValue $ScanStateKey 'User'; UserCreated = (Get-RegValue $ScanStateKey 'UserCreated'); Time = Get-RegValue $ScanStateKey 'Time' }
}
function Clear-ScanState { foreach ($n in 'Share', 'Folder', 'User', 'UserCreated', 'Time') { Remove-RegValue $ScanStateKey $n } }

# ---------------------------------------------------------------- 실제 작업
function New-ScanUser([string]$user, [string]$pw, [bool]$exists) {
    if ($exists) {
        $u = [ADSI]"WinNT://$env:COMPUTERNAME/$user,user"
        $u.SetPassword($pw); $u.SetInfo()
        return
    }
    $comp = [ADSI]"WinNT://$env:COMPUTERNAME,computer"
    $u = $comp.Create('User', $user)
    $u.SetPassword($pw)
    $u.SetInfo()
    $u.Put('Description', '복합기 스캔 전용 (PC 점검 도우미)')
    $u.Put('UserFlags', ([int]$u.Get('UserFlags') -bor 0x10000 -bor 0x40))   # 비밀번호 만료 안 함, 사용자가 못 바꿈
    $u.SetInfo()
    Set-RegValue $HideUserKey $user 0 'DWord'   # 로그인 화면에 안 보이게
}

function New-ScanShare([string]$share, [string]$folder, [string]$user) {
    $os = Get-OsInfo
    $acct = "$env:COMPUTERNAME\$user"
    if ($os.IsXP) {
        $r = ([wmiclass]'Win32_Share').Create($folder, $share, 0, $null, '복합기 스캔')
        if ([int]$r.ReturnValue -ne 0) { throw "공유 만들기 실패 (코드 $($r.ReturnValue))" }
        & cacls.exe "$folder" /E /G "${user}:C" | Out-Null
    } else {
        $out = & net.exe share "$share=$folder" "/GRANT:$acct,FULL" "/REMARK:복합기 스캔" 2>&1
        if ($LASTEXITCODE -ne 0) { throw ("공유 만들기 실패: " + ((@($out) | Where-Object { $_ }) -join ' ')) }
        $out = & icacls.exe "$folder" /grant "${acct}:(OI)(CI)M" 2>&1
        if ($LASTEXITCODE -ne 0) { throw ("폴더 권한 실패: " + ((@($out) | Where-Object { $_ }) -join ' ')) }
    }
}

function Save-ScanCard([string]$share, [string]$folder, [string]$user) {
    $ips = @(Get-NetworkInfo | Where-Object { $_.Gateway } | ForEach-Object { $_.IPs } | Where-Object { $_ })
    $dhcp = @(Get-NetworkInfo | Where-Object { $_.Gateway -and $_.DHCP -like '자동*' }).Count -gt 0
    $c = Get-CustomerInfo
    $ip1 = if ($ips.Count) { $ips[0] } else { $env:COMPUTERNAME }
    $pairs = @(
        (KV '방식' 'SMB (Windows 공유 폴더)'),
        (KV '호스트(서버) 주소' ("$ip1   (또는 PC 이름 $env:COMPUTERNAME)")),
        (KV '경로' ("\\$ip1\$share   (호스트를 따로 넣는 복합기는 경로에 $share)")),
        (KV '사용자 이름' ("$user   (안 되면 $env:COMPUTERNAME\$user)")),
        (KV '비밀번호' '설정할 때 정한 비밀번호 (보안상 이 문서에는 적지 않습니다)'),
        (KV '포트' '445 (안 되면 139)'),
        (KV 'PC 폴더' $folder)
    )
    $notes = New-Object System.Collections.ArrayList
    if ($dhcp) { [void]$notes.Add('PC IP가 자동(DHCP)이라 바뀔 수 있습니다. 공유기에서 이 PC IP를 고정하거나 복합기에 PC 이름을 쓰세요.') }
    [void]$notes.Add('스캔이 안 되면: 복합기의 SMB 버전 설정(SMB2/3 사용), 사용자 이름 형식(PC이름\사용자), 방화벽·백신의 파일 공유 차단을 확인하세요.')
    $stamp = Get-Date
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>스캔 설정</title><style>$(Get-ReportCss) body{max-width:820px} .btn{padding:8px 16px;font-size:14px;margin:8px 0}</style></head><body>" +
            "<div class='noprint'><button class='btn' onclick='window.print()'>인쇄 / PDF로 저장</button></div>" +
            "<h1>복합기 스캔 설정 (PC로 스캔)</h1><div class='meta'>$(Enc $(if ($c) { $c.Company } else { '' })) · $($stamp.ToString('yyyy-MM-dd HH:mm'))</div>" +
            "<h2>복합기에 입력할 값</h2>$(ConvertTo-KvTable $pairs)<h2>참고</h2><ul>" + ((@($notes | ForEach-Object { "<li>$(Enc $_)</li>" })) -join '') + '</ul></body></html>'
    Initialize-Dir $ReportDir
    $who = if ($c -and $c.Company) { [string]$c.Company } else { $env:COMPUTERNAME }
    $path = Join-Path $ReportDir ('스캔설정_{0}_{1}.html' -f $stamp.ToString('yyyyMMdd_HHmm'), (($who -replace '[\\/:*?"<>|]', '_').Trim()))
    Write-Utf8File $path $html
    Add-VisitDoc $path
    return $path
}

# 복합기와 같은 방법으로 확인: 스캔 계정으로 공유에 접속해 파일을 써 봄
function Test-ScanAccess([string]$share, [string]$user, [string]$pw) {
    $unc = "\\127.0.0.1\$share"
    & net.exe use $unc $pw "/user:$env:COMPUTERNAME\$user" /persistent:no 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { return $false }
    $ok = $false
    try {
        $tf = Join-Path $unc '_스캔폴더_확인.txt'
        Write-Utf8File $tf 'test'
        Remove-Item -LiteralPath $tf -Force
        $ok = $true
    } catch { }
    finally { & net.exe use $unc /delete /y 2>&1 | Out-Null }
    return $ok
}

# ---------------------------------------------------------------- 메뉴
function Invoke-ScanFolderSetup {
    Write-Host ''
    Write-Host ' ===== 스캔 폴더 설정 (복합기 → PC로 스캔) =====' -ForegroundColor White
    Write-Host ' 지금 상태:' -ForegroundColor Cyan
    Show-ScanStatus
    Write-Host ''
    Write-Host '  1. 스캔 폴더 새로 설정하기'
    Write-Host '  2. 스캔 설정 지우기 (이 도구로 만든 것만, 폴더와 스캔 파일은 남김)'
    $a = ([string](Read-Host '  번호 (엔터 = 끝)')).Trim()
    if ($a -eq '1') { New-ScanSetup }
    elseif ($a -eq '2') { Remove-ScanSetup }
}

function New-ScanSetup {
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    # 1. 폴더
    $folder = ([string](Read-Host '  1) 스캔 파일이 저장될 폴더 (엔터 = C:\Scan)')).Trim().Trim('"')
    if (-not $folder) { $folder = 'C:\Scan' }
    if ($folder -notmatch '^[A-Za-z]:\\') { Write-Host '  C:\Scan 처럼 드라이브부터 적어 주세요.' -ForegroundColor Red; return }
    $folder = $folder.TrimEnd('\')
    $makeFolder = -not (Test-Path -LiteralPath $folder)

    # 2. 공유 이름
    $existing = @(Get-UserShares | Where-Object { ([string]$_.Path).TrimEnd('\') -eq $folder })
    $share = ''; $makeShare = $true
    if ($existing.Count) {
        $share = [string]$existing[0].Name
        Write-Host "  이 폴더는 이미 '$share'(으)로 공유되어 있습니다. 권한만 추가합니다." -ForegroundColor DarkGray
        $makeShare = $false
    } else {
        $share = ([string](Read-Host '  2) 공유 이름 (엔터 = Scan, 영문·숫자 권장)')).Trim()
        if (-not $share) { $share = 'Scan' }
        if (@(Get-Wmi Win32_Share | Where-Object { [string]$_.Name -eq $share }).Count) { Write-Host "  '$share' 이름의 공유가 이미 다른 폴더에 있습니다. 다른 이름을 쓰세요." -ForegroundColor Red; return }
    }

    # 3. 계정
    Write-Host '  3) 복합기가 쓸 계정'
    Write-Host '     1. 스캔 전용 계정 만들기 (권장 - 로그인 화면에는 안 보임)'
    Write-Host '     2. 이미 있는 Windows 계정 쓰기 (그 계정의 비밀번호를 알아야 함)'
    $how = ([string](Read-Host '     번호')).Trim()
    $user = ''; $setPw = $false; $userExists = $false
    if ($how -eq '1') {
        $user = ([string](Read-Host '     계정 이름 (엔터 = scan)')).Trim()
        if (-not $user) { $user = 'scan' }
        $userExists = Test-LocalUser $user
        $setPw = $true
        if ($userExists) {
            Write-Host "     '$user' 계정이 이미 있습니다." -ForegroundColor Yellow
            $setPw = Test-Yes (Read-Host '     비밀번호를 새로 정할까요? (N = 지금 비밀번호 그대로 사용) (Y/N)')
        }
    } elseif ($how -eq '2') {
        $users = @(Get-Wmi Win32_UserAccount 'LocalAccount=TRUE AND Disabled=FALSE' | ForEach-Object { [string]$_.Name })
        $user = Select-FromList $users '     계정 번호'
        if (-not $user) { Write-Host '  취소했습니다.'; return }
        $userExists = $true
        Write-Host '     비밀번호가 없는 계정은 복합기에서 쓸 수 없습니다.' -ForegroundColor DarkGray
    } else { Write-Host '  취소했습니다.'; return }

    $pw = ''
    if ($setPw) {
        $pw = Read-PlainPassword '     비밀번호 (화면에 안 보임)'
        $pw2 = Read-PlainPassword '     비밀번호 한 번 더'
        if (-not $pw) { Write-Host '  비밀번호가 비어 있으면 복합기에서 접속할 수 없습니다.' -ForegroundColor Red; return }
        if ($pw -ne $pw2) { Write-Host '  두 비밀번호가 다릅니다.' -ForegroundColor Red; return }
    }

    $fwState = Get-FileSharingFirewall
    $pub = @(Get-PublicNetworks)
    $srv = @(Get-Wmi Win32_Service "Name='LanmanServer'")
    $startSrv = -not ($srv.Count -and $srv[0].State -eq 'Running')

    # 4. 요약 + 확인
    Write-Host ''
    Write-Host ' 아래대로 설정합니다:' -ForegroundColor White
    if ($makeFolder) { Write-Host "  - 폴더 만들기: $folder" }
    if ($how -eq '1' -and -not $userExists) { Write-Host "  - 스캔 전용 계정 만들기: $user (비밀번호 만료 없음, 로그인 화면에 안 보임)" }
    elseif ($setPw) { Write-Host "  - '$user' 계정 비밀번호 바꾸기" -ForegroundColor Yellow }
    if ($makeShare) { Write-Host "  - 공유 만들기: \\$env:COMPUTERNAME\$share ($user 만 접근)" }
    Write-Host "  - 폴더 권한: $user 에게 쓰기 권한"
    if ($startSrv) { Write-Host '  - 파일 공유 서비스(Server) 시작' }
    if ($fwState -eq 'off') { Write-Host '  - 방화벽에서 파일 및 프린터 공유 허용' }
    if (-not (Test-Yes (Read-Host ' 진행할까요? (Y/N)'))) { Write-Host ' 취소했습니다.'; return }

    $created = $false
    try {
        if ($makeFolder) { New-Item -ItemType Directory -Path $folder -Force | Out-Null; Write-Host "  [완료] 폴더 $folder" -ForegroundColor Green }
        if ($startSrv) {
            & sc.exe config LanmanServer start= auto | Out-Null
            & net.exe start LanmanServer 2>&1 | Out-Null
            Write-Host '  [완료] 파일 공유 서비스 시작' -ForegroundColor Green
        }
        if ($setPw) {
            New-ScanUser $user $pw $userExists
            $created = -not $userExists
            Write-Host $(if ($created) { "  [완료] 계정 $user 만듦" } else { "  [완료] $user 비밀번호 변경" }) -ForegroundColor Green
        }
        if ($makeShare) { New-ScanShare $share $folder $user; Write-Host "  [완료] 공유 \\$env:COMPUTERNAME\$share" -ForegroundColor Green }
        else {
            if ((Get-OsInfo).IsXP) { & cacls.exe "$folder" /E /G "${user}:C" | Out-Null }
            else { & icacls.exe "$folder" /grant "$env:COMPUTERNAME\${user}:(OI)(CI)M" | Out-Null }
            Write-Host '  [참고] 기존 공유를 쓰므로 공유 권한에 이 계정이 들어 있는지 확인하세요 (폴더 속성 → 공유 → 고급 공유 → 권한).' -ForegroundColor Yellow
            Write-Host "  [완료] 폴더 권한 ($user)" -ForegroundColor Green
        }
        if ($fwState -eq 'off') { Enable-FileSharingFirewall; Write-Host '  [완료] 방화벽 파일 및 프린터 공유 허용' -ForegroundColor Green }
    } catch {
        Write-Host "  [실패] $($_.Exception.Message)" -ForegroundColor Red
        if ($created -or $makeShare) { Save-ScanState (New-Obj @{ Share = $share; Folder = $folder; User = $user; UserCreated = [string]$created; Time = (Get-Date).ToString('yyyy-MM-dd HH:mm') }) }
        Write-Host '  만들어진 것은 "스캔 설정 지우기"로 지울 수 있습니다.' -ForegroundColor DarkGray
        $pw = $null; $pw2 = $null
        return
    }
    $pw2 = $null

    if ($makeShare) { Save-ScanState (New-Obj @{ Share = $share; Folder = $folder; User = $user; UserCreated = [string]$created; Time = (Get-Date).ToString('yyyy-MM-dd HH:mm') }) }
    Write-WorkLog ("스캔 폴더 설정: \\{0}\{1} ({2}, 계정 {3}{4})" -f $env:COMPUTERNAME, $share, $folder, $user, $(if ($created) { ' 새로 만듦' } else { '' }))

    # 공용 네트워크 (따로 확인)
    if ($pub.Count) {
        Write-Host ''
        Write-Host ("  네트워크가 '공용'이라 복합기가 이 PC에 접속하지 못할 수 있습니다 ({0})." -f ((@($pub | ForEach-Object { $_.Name })) -join ', ')) -ForegroundColor Yellow
        if (Test-Yes (Read-Host "  '개인' 네트워크로 바꿀까요? (회사·집 네트워크일 때만, Y/N)")) {
            foreach ($n in $pub) {
                try { Set-NetConnectionProfile -InterfaceIndex $n.InterfaceIndex -NetworkCategory Private -ErrorAction Stop; Write-Host "  [완료] $($n.Name) → 개인" -ForegroundColor Green; Write-WorkLog "네트워크 프로필 변경: $($n.Name) 공용 → 개인" }
                catch { Write-Host "  [실패] $($_.Exception.Message)" -ForegroundColor Red }
            }
        }
    } elseif (-not (Get-OsInfo).IsWin8Up) {
        Write-Host '  참고: 네트워크 위치가 "공용"이면 공유가 막힙니다. 네트워크 및 공유 센터에서 "회사/홈"인지 확인하세요.' -ForegroundColor DarkGray
    }

    # 확인
    Write-Host ''
    Write-Host ' 확인 중...' -ForegroundColor Cyan
    $okShare = @(Get-Wmi Win32_Share | Where-Object { [string]$_.Name -eq $share }).Count -gt 0
    Write-ScanCheck $(if ($okShare) { 'ok' } else { 'bad' }) "공유 \\$env:COMPUTERNAME\$share 만들어짐: $(if ($okShare) { '예' } else { '아니요' })"
    if ($pw) {
        $okAcc = Test-ScanAccess $share $user $pw
        if ($okAcc) { Write-ScanCheck 'ok' "복합기처럼 $user 계정으로 접속해 파일 쓰기: 됨" }
        else { Write-ScanCheck 'bad' "$user 계정으로 공유에 접속해 파일 쓰기: 안 됨 (계정·권한·서비스를 확인하세요)" }
    } else { Write-ScanCheck 'info' '기존 비밀번호를 쓰므로 접속 시험은 건너뜁니다. 복합기에서 스캔해 보세요.' }
    $pw = $null

    $card = Save-ScanCard $share $folder $user
    Write-Host ''
    Write-Host " 복합기에 입력할 값을 저장했습니다: $card" -ForegroundColor Green
    $ips = @(Get-NetworkInfo | Where-Object { $_.Gateway } | ForEach-Object { $_.IPs } | Where-Object { $_ })
    Write-Host ("   호스트 {0} / 경로 \\{0}\{1} / 사용자 {2} / 포트 445" -f $(if ($ips.Count) { $ips[0] } else { $env:COMPUTERNAME }), $share, $user) -ForegroundColor White
    if ((Get-Smb1State) -eq '꺼짐') { Write-Host '   오래된 복합기에서 안 되면: 복합기 설정에서 SMB2/3을 켜거나 펌웨어를 업데이트하세요 (SMB1을 켜는 것은 보안상 비권장).' -ForegroundColor DarkGray }
    if (-not $NoOpen -and (Test-Yes (Read-Host ' 저장한 설정표를 열까요? (Y/N)'))) { Start-Process $card }
}

function Remove-ScanSetup {
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 필요합니다.' -ForegroundColor Red; return }
    $st = Read-ScanState
    if (-not $st) { Write-Host '  이 도구로 만든 스캔 설정이 없습니다. (다른 방법으로 만든 공유는 건드리지 않습니다.)' -ForegroundColor Yellow; return }
    Write-Host ''
    Write-Host ' 아래를 지웁니다 (폴더와 그 안의 스캔 파일은 남깁니다):' -ForegroundColor White
    Write-Host "  - 공유 \\$env:COMPUTERNAME\$($st.Share)"
    $delUser = ($st.UserCreated -eq 'True') -and (Test-LocalUser $st.User)
    if ($delUser) { Write-Host "  - 이 도구가 만든 스캔 계정 $($st.User)" }
    if (-not (Test-Yes (Read-Host ' 지울까요? (Y/N)'))) { Write-Host ' 취소했습니다.'; return }
    $sh = @(Get-Wmi Win32_Share | Where-Object { [string]$_.Name -eq [string]$st.Share })
    if ($sh.Count) {
        $r = $sh[0].Delete()
        if ([int]$r.ReturnValue -eq 0) { Write-Host '  [완료] 공유 삭제' -ForegroundColor Green } else { Write-Host "  [실패] 공유 삭제 (코드 $($r.ReturnValue))" -ForegroundColor Red }
    } else { Write-Host '  공유가 이미 없습니다.' -ForegroundColor DarkGray }
    if ($delUser) {
        try { ([ADSI]"WinNT://$env:COMPUTERNAME,computer").Delete('User', [string]$st.User); Remove-RegValue $HideUserKey $st.User; Write-Host "  [완료] 계정 $($st.User) 삭제" -ForegroundColor Green }
        catch { Write-Host "  [실패] 계정 삭제: $($_.Exception.Message)" -ForegroundColor Red }
    }
    Clear-ScanState
    Write-WorkLog "스캔 설정 지움: \\$env:COMPUTERNAME\$($st.Share)"
}
