# 공통 함수 (PC 점검 도우미)

# 보안 프로그램(백신, 은행·공공기관 보안 모듈)은 종료/시작 해제 목록에서 보호합니다.
$SecurityNamePattern    = 'V3|ASDSvc|AhnLab|nosstarter|nossvc|npkcmsvc|nProtect|Veraport|INISAFE|IPinside|MagicLine|AnySign|TouchEn|Delfino|KSCertRelay|CrossEx|wizvera|AYAgent|AYRTSrv|ALYac|SecureSD|UniCRS|XecureWeb'
$SecurityCompanyPattern = 'AhnLab|INCA Internet|Wizvera|RaonSecure|Interezen|ESTsoft|SoftForum|Dreamsecurity|Initech|Kings Information|Hancom Secure|nProtect'

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Enc($s) {
    if ($null -eq $s) { return '' }
    [System.Net.WebUtility]::HtmlEncode([string]$s)
}

function Test-Yes($answer) { return ($answer -match '^\s*(y|yes|예|네|ㅛ)') }

function Test-Ping([string]$addr) {
    try {
        $r = (New-Object System.Net.NetworkInformation.Ping).Send($addr, 1000)
        return ($r.Status -eq 'Success')
    } catch { return $false }
}

function Format-Size([double]$bytes) {
    if ($bytes -ge 1GB) { return ('{0:N1} GB' -f ($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ('{0:N0} MB' -f ($bytes / 1MB)) }
    if ($bytes -ge 1KB) { return ('{0:N0} KB' -f ($bytes / 1KB)) }
    return ('{0:N0} B' -f $bytes)
}

# "1,3,5-7" 같은 입력을 번호 목록으로 바꿉니다.
function Read-Numbers([string]$text, [int]$max) {
    $set = New-Object 'System.Collections.Generic.SortedSet[int]'
    foreach ($part in ($text -split '[,\s]+')) {
        if ($part -match '^(\d+)-(\d+)$') {
            for ($i = [int]$Matches[1]; $i -le [int]$Matches[2]; $i++) { if ($i -ge 1 -and $i -le $max) { [void]$set.Add($i) } }
        } elseif ($part -match '^\d+$') {
            $i = [int]$part
            if ($i -ge 1 -and $i -le $max) { [void]$set.Add($i) }
        }
    }
    return @($set)
}

function Limit-Text([string]$s, [int]$n) {
    if (-not $s) { return '' }
    if ($s.Length -le $n) { return $s }
    return $s.Substring(0, $n - 1) + '…'
}

# 관리자 권한으로 실행하면 다른 계정(관리자)으로 돌 수 있어서,
# 실제로 화면에 로그인한 사용자(explorer.exe 주인)를 찾아 그 사용자의 설정을 봅니다.
function Get-ConsoleUser {
    if ($script:ConsoleUserCache) { return $script:ConsoleUserCache }
    $sess = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $ex = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction SilentlyContinue |
          Where-Object { $_.SessionId -eq $sess } | Select-Object -First 1
    $result = $null
    if ($ex) {
        try {
            $sid   = (Invoke-CimMethod -InputObject $ex -MethodName GetOwnerSid).Sid
            $owner = Invoke-CimMethod -InputObject $ex -MethodName GetOwner
            $prof  = Get-CimInstance Win32_UserProfile -Filter "SID='$sid'" -ErrorAction SilentlyContinue
            $result = [pscustomobject]@{ Sid = $sid; Name = "$($owner.Domain)\$($owner.User)"; Profile = $prof.LocalPath }
        } catch { }
    }
    if (-not $result) {
        $result = [pscustomobject]@{ Sid = $null; Name = "$env:USERDOMAIN\$env:USERNAME"; Profile = $env:USERPROFILE }
    }
    $script:ConsoleUserCache = $result
    return $result
}

# ---------------------------------------------------------------- 작업 기록
function Get-DayStamp { (Get-Date).ToString('yyyyMMdd') }

function Write-WorkLog([string]$text) {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
    $file = Join-Path $LogDir ('작업기록_{0}_{1}.txt' -f (Get-DayStamp), $env:COMPUTERNAME)
    $line = '[{0}] {1}' -f (Get-Date).ToString('HH:mm:ss'), $text
    [IO.File]::AppendAllText($file, $line + "`r`n", (New-Object System.Text.UTF8Encoding $true))
}

function Get-WorkLog {
    $file = Join-Path $LogDir ('작업기록_{0}_{1}.txt' -f (Get-DayStamp), $env:COMPUTERNAME)
    if (Test-Path -LiteralPath $file) { return @(Get-Content -LiteralPath $file -Encoding UTF8) }
    return @()
}

# ---------------------------------------------------------------- HTML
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
        if ($r.PSObject.Properties['_Level'] -and $r._Level) { $cls = " class='$($r._Level)'" }
        [void]$sb.Append("<tr$cls>")
        foreach ($p in $Props) { [void]$sb.Append("<td>$(Enc $r.$p)</td>") }
        [void]$sb.Append('</tr>')
    }
    [void]$sb.Append('</tbody></table>')
    $sb.ToString()
}

function ConvertTo-KvTable($pairs) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<table class='kv'><tbody>")
    foreach ($k in $pairs.Keys) { [void]$sb.Append("<tr><th>$(Enc $k)</th><td>$(Enc $pairs[$k])</td></tr>") }
    [void]$sb.Append('</tbody></table>')
    $sb.ToString()
}
