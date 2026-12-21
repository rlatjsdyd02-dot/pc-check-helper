# 공통 함수 (PowerShell 2.0 호환)

# 보안 프로그램(백신, 은행·공공기관 보안 모듈)은 종료/시작 해제 목록에서 보호합니다.
$SecurityNamePattern    = 'V3|ASDSvc|AhnLab|nosstarter|nossvc|npkcmsvc|nProtect|Veraport|INISAFE|IPinside|MagicLine|AnySign|TouchEn|Delfino|KSCertRelay|CrossEx|wizvera|AYAgent|AYRTSrv|ALYac|SecureSD|UniCRS|XecureWeb'
$SecurityCompanyPattern = 'AhnLab|INCA Internet|Wizvera|RaonSecure|Interezen|ESTsoft|SoftForum|Dreamsecurity|Initech|Kings Information|Hancom Secure|nProtect'

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Enc($s) {
    if ($null -eq $s) { return '' }
    # 구형 IE(XP)도 읽을 수 있게 &apos; 없이 직접 바꿉니다.
    return ([string]$s).Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;')
}

function Test-Yes($answer) { return ([string]$answer -match '^\s*(y|yes|예|네|ㅛ)') }

function Test-Ping([string]$addr, [int]$timeout = 1000) {
    try {
        $r = (New-Object System.Net.NetworkInformation.Ping).Send($addr, $timeout)
        return ($r.Status -eq 'Success')
    } catch { return $false }
}

function Format-Size($bytes) {
    $b = [double]$bytes
    if ($b -ge 1GB) { return ('{0:N1} GB' -f ($b / 1GB)) }
    if ($b -ge 1MB) { return ('{0:N0} MB' -f ($b / 1MB)) }
    if ($b -ge 1KB) { return ('{0:N0} KB' -f ($b / 1KB)) }
    return ('{0:N0} B' -f $b)
}

# "1,3,5-7" 같은 입력을 번호 목록으로 바꿉니다.
function Read-Numbers([string]$text, [int]$max) {
    $seen = @{}
    foreach ($part in ($text -split '[,\s]+')) {
        if ($part -match '^(\d+)-(\d+)$') {
            for ($i = [int]$Matches[1]; $i -le [int]$Matches[2]; $i++) { if ($i -ge 1 -and $i -le $max) { $seen[$i] = $true } }
        } elseif ($part -match '^\d+$') {
            $i = [int]$part
            if ($i -ge 1 -and $i -le $max) { $seen[$i] = $true }
        }
    }
    return @($seen.Keys | Sort-Object)
}

function Limit-Text([string]$s, [int]$n) {
    if (-not $s) { return '' }
    if ($s.Length -le $n) { return $s }
    return $s.Substring(0, $n - 1) + '…'
}

function Join-Names($items, [string]$prop) {
    return (@($items | ForEach-Object { $_.$prop }) -join ', ')
}

# 실제로 화면에 로그인한 사용자(explorer.exe 주인)를 찾습니다.
# 관리자 권한으로 다른 계정이 실행해도 고객 계정의 설정·폴더를 보게 하기 위함입니다.
function Get-ConsoleUser {
    if ($script:ConsoleUserCache) { return $script:ConsoleUserCache }
    $sess = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $result = $null
    foreach ($ex in (Get-Wmi Win32_Process "Name='explorer.exe'")) {
        if ($ex.SessionId -ne $sess) { continue }
        try {
            $sid   = $ex.GetOwnerSid().Sid
            $owner = $ex.GetOwner()
            $prof  = Get-RegValue "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" 'ProfileImagePath'
            if ($prof) { $prof = [Environment]::ExpandEnvironmentVariables($prof) }
            $result = New-Obj @{ Sid = $sid; Name = "$($owner.Domain)\$($owner.User)"; Profile = $prof }
            break
        } catch { }
    }
    if (-not $result) {
        $result = New-Obj @{ Sid = $null; Name = "$env:USERDOMAIN\$env:USERNAME"; Profile = $env:USERPROFILE }
    }
    $script:ConsoleUserCache = $result
    return $result
}

# 로그인 사용자 레지스트리 루트 (HKEY_USERS\SID, 없으면 HKCU)
function Get-UserHive {
    $u = Get-ConsoleUser
    if ($u.Sid -and (Open-RegKey "HKEY_USERS\$($u.Sid)")) { return "HKEY_USERS\$($u.Sid)" }
    return 'HKEY_CURRENT_USER'
}

# 로그인 사용자의 특수 폴더 (XP: Documents and Settings, Vista+: Users 모두 대응)
function Expand-UserPath([string]$p) {
    if (-not $p) { return $null }
    $u = Get-ConsoleUser
    $p = $p -replace '(?i)%USERPROFILE%', [string]$u.Profile
    return [Environment]::ExpandEnvironmentVariables($p)
}

function Get-UserShellFolder([string]$name) {
    $hive = Get-UserHive
    $p = Get-RegValue "$hive\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" $name -Raw
    if (-not $p) { $p = Get-RegValue "$hive\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders" $name -Raw }
    return (Expand-UserPath ([string]$p))
}

# 로그인 사용자의 TEMP 폴더 (XP: Local Settings\Temp, Vista+: AppData\Local\Temp)
function Get-UserTempDir {
    $t = Expand-UserPath ([string](Get-RegValue "$(Get-UserHive)\Environment" 'TEMP' -Raw))
    if ($t -and (Test-Path -LiteralPath $t)) { return $t }
    $u = Get-ConsoleUser
    foreach ($c in "$($u.Profile)\AppData\Local\Temp", "$($u.Profile)\Local Settings\Temp") { if (Test-Path -LiteralPath $c) { return $c } }
    return $env:TEMP
}

function Get-CommonShellFolder([string]$name) {
    $p = Get-RegValue 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders' $name
    if ($p) { return [Environment]::ExpandEnvironmentVariables([string]$p) }
    return $null
}

# ---------------------------------------------------------------- 작업 기록
function Get-DayStamp { (Get-Date).ToString('yyyyMMdd') }

function Initialize-Dir([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { New-Item -ItemType Directory -Path $path | Out-Null }
}

function Write-WorkLog([string]$text) {
    Initialize-Dir $LogDir
    $file = Join-Path $LogDir ('작업기록_{0}_{1}.txt' -f (Get-DayStamp), $env:COMPUTERNAME)
    $line = '[{0}] {1}' -f (Get-Date).ToString('HH:mm:ss'), $text
    [IO.File]::AppendAllText($file, $line + "`r`n", (New-Object System.Text.UTF8Encoding $true))
}

function Get-WorkLog {
    $file = Join-Path $LogDir ('작업기록_{0}_{1}.txt' -f (Get-DayStamp), $env:COMPUTERNAME)
    if (Test-Path -LiteralPath $file) { return @(Get-Content -LiteralPath $file -Encoding UTF8) }
    return @()
}

# key=value 텍스트 파일 (JSON 대신: PowerShell 2.0 호환)
function Save-KeyValueFile([string]$path, $obj) {
    $lines = @($obj.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" })
    Write-Utf8File $path (($lines -join "`r`n") + "`r`n")
}

function Read-KeyValueFile([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $h = @{}
    foreach ($line in (Get-Content -LiteralPath $path -Encoding UTF8)) {
        $i = $line.IndexOf('=')
        if ($i -gt 0) { $h[$line.Substring(0, $i)] = $line.Substring($i + 1) }
    }
    return (New-Obj $h)
}

# ---------------------------------------------------------------- HTML
function KV($k, $v) { New-Obj @{ K = $k; V = $v } }

function ConvertTo-HtmlTable {
    param($Rows, [string[]]$Headers, [string[]]$Props, [string]$Empty = '항목 없음')
    $list = @($Rows | Where-Object { $_ })
    if ($list.Count -eq 0) { return "<p class='muted'>$(Enc $Empty)</p>" }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<table><thead><tr>')
    foreach ($h in $Headers) { [void]$sb.Append("<th>$(Enc $h)</th>") }
    [void]$sb.Append('</tr></thead><tbody>')
    foreach ($r in $list) {
        $cls = ''
        $lv = $r.PSObject.Properties['_Level']
        if ($lv -and $lv.Value) { $cls = " class='$($lv.Value)'" }
        [void]$sb.Append("<tr$cls>")
        foreach ($p in $Props) { [void]$sb.Append("<td>$(Enc $r.$p)</td>") }
        [void]$sb.Append('</tr>')
    }
    [void]$sb.Append('</tbody></table>')
    return $sb.ToString()
}

function ConvertTo-KvTable($pairs) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<table class='kv'><tbody>")
    foreach ($p in @($pairs)) { [void]$sb.Append("<tr><th>$(Enc $p.K)</th><td>$(Enc $p.V)</td></tr>") }
    [void]$sb.Append('</tbody></table>')
    return $sb.ToString()
}

function Get-ReportCss {
@"
 body{font-family:'Malgun Gothic','Gulim',sans-serif;margin:24px auto;max-width:1200px;color:#222;padding:0 16px}
 h1{font-size:22px;margin:0 0 4px} h2{font-size:17px;margin:30px 0 8px;border-bottom:2px solid #333;padding-bottom:4px}
 h3{font-size:14px;margin:16px 0 6px}
 .meta{color:#666;font-size:13px}
 .badge{display:inline-block;padding:4px 10px;margin-right:6px;font-size:13px;font-weight:bold}
 .b-bad{background:#fde2e2;color:#a11} .b-warn{background:#fff4d6;color:#8a6200}
 .nav{font-size:13px;margin:12px 0} .nav a{margin-right:10px;color:#245}
 table{border-collapse:collapse;width:100%;font-size:13px} th,td{border:1px solid #ccc;padding:6px 8px;text-align:left;vertical-align:top}
 thead th{background:#f0f0f0} table.kv th{background:#f7f7f7;width:220px}
 tr.bad td{background:#fde2e2} tr.warn td{background:#fff4d6} tr.ok td{background:#e6f6e6} tr.muted td{color:#999}
 ul.sum{padding-left:0;list-style:none} ul.sum li{padding:8px 12px;margin:4px 0}
 li.bad{background:#fde2e2;border-left:5px solid #d33} li.warn{background:#fff4d6;border-left:5px solid #e0a000} li.ok{background:#e6f6e6;border-left:5px solid #2a2}
 ul.log{font-family:Consolas,monospace;font-size:12px}
 .muted{color:#888} .note{font-size:12px;color:#666}
 @media print{body{margin:0} .nav,.noprint{display:none}}
"@
}
