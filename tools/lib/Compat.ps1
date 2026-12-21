# 호환 계층: Windows XP ~ 11, 32/64비트, PowerShell 2.0 ~ 5.1
# 규칙 (이 폴더의 모든 파일):
#  - PowerShell 2.0 문법만 사용: [pscustomobject], [ordered], -in, -shr, Get-CimInstance, ConvertTo-Json,
#    Invoke-WebRequest, Get-ChildItem -File/-Directory, Get-Content -Raw, 멤버 열거($list.Name) 금지
#  - .NET 2.0/3.5 API만 사용 (EnumerateFiles, IsNullOrWhiteSpace, SortedSet 금지)
#  - Windows 8 이상 전용 명령(Get-Printer 등)은 반드시 try/catch 또는 OS 확인 뒤에만 사용

function New-Obj([hashtable]$h) { New-Object PSObject -Property $h }

function Test-Blank($s) { return ($null -eq $s) -or ([string]$s).Trim().Length -eq 0 }

function Get-Wmi([string]$class, [string]$filter, [string]$ns = 'root\cimv2') {
    try {
        if ($filter) { return @(Get-WmiObject -Namespace $ns -Class $class -Filter $filter -ErrorAction Stop) }
        return @(Get-WmiObject -Namespace $ns -Class $class -ErrorAction Stop)
    } catch { return @() }
}

function ConvertFrom-WmiDate($s) {
    if (Test-Blank $s) { return $null }
    try { return [Management.ManagementDateTimeConverter]::ToDateTime([string]$s) } catch { return $null }
}

# ---------------------------------------------------------------- OS 정보
function Get-OsInfo {
    if ($script:OsInfoCache) { return $script:OsInfoCache }
    $os  = Get-Wmi Win32_OperatingSystem | Select-Object -First 1
    $ver = [Environment]::OSVersion.Version
    $build = $ver.Build
    $cv = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $release = Get-RegValue $cv 'DisplayVersion'
    if (-not $release) { $release = Get-RegValue $cv 'ReleaseId' }
    $ubr = Get-RegValue $cv 'UBR'

    # 64비트 OS 판단 (32비트 PowerShell에서 실행돼도 정확하게)
    $is64 = ($env:PROCESSOR_ARCHITECTURE -eq 'AMD64') -or ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') -or ($env:PROCESSOR_ARCHITEW6432)
    $isArm = ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') -or ($env:PROCESSOR_ARCHITEW6432 -eq 'ARM64')

    $family = if ($ver.Major -eq 5 -and $ver.Minor -ge 1) { 'XP' }
              elseif ($ver.Major -eq 6 -and $ver.Minor -eq 0) { 'Vista' }
              elseif ($ver.Major -eq 6 -and $ver.Minor -eq 1) { '7' }
              elseif ($ver.Major -eq 6 -and $ver.Minor -eq 2) { '8' }
              elseif ($ver.Major -eq 6 -and $ver.Minor -eq 3) { '8.1' }
              elseif ($ver.Major -eq 10 -and $build -ge 22000) { '11' }
              elseif ($ver.Major -eq 10) { '10' }
              else { "$($ver.Major).$($ver.Minor)" }

    $caption = if ($os) { ([string]$os.Caption).Trim() } else { "Windows $family" }
    $sp = if ($os -and $os.CSDVersion) { " $($os.CSDVersion)" } else { '' }

    $script:OsInfoCache = New-Obj @{
        Family     = $family
        Caption    = $caption + $sp
        Release    = $release
        Build      = $build
        BuildText  = if ($ubr) { "$build.$ubr" } else { "$build" }
        Is64       = [bool]$is64
        IsArm      = [bool]$isArm
        Bits       = if ($is64) { '64비트' } else { '32비트' }
        IsXP       = ($ver.Major -eq 5)
        IsVistaUp  = ($ver.Major -ge 6)
        IsWin8Up   = ($ver.Major -gt 6) -or ($ver.Major -eq 6 -and $ver.Minor -ge 2)
        IsServer   = ($caption -match 'Server')
        PSVersion  = $PSVersionTable.PSVersion.Major
        Ps32On64   = ([IntPtr]::Size -eq 4) -and [bool]$is64
    }
    return $script:OsInfoCache
}

# ---------------------------------------------------------------- 레지스트리 (.NET 직접 사용: PS2 / 32·64비트 모두 안전)
function Split-RegPath([string]$path) {
    # "HKEY_LOCAL_MACHINE\SOFTWARE\..." 또는 "HKLM\..." → (hive, subkey)
    $p = $path -replace '^Registry::', ''
    $parts = $p.Split('\', 2)
    $hive = switch -regex ($parts[0]) {
        '^(HKEY_LOCAL_MACHINE|HKLM:?)$' { [Microsoft.Win32.Registry]::LocalMachine }
        '^(HKEY_CURRENT_USER|HKCU:?)$'  { [Microsoft.Win32.Registry]::CurrentUser }
        '^(HKEY_USERS|HKU:?)$'          { [Microsoft.Win32.Registry]::Users }
        default { $null }
    }
    $sub = if ($parts.Count -gt 1) { $parts[1] } else { '' }
    return @($hive, $sub)
}

function Open-RegKey([string]$path, [bool]$write = $false) {
    $hs = Split-RegPath $path
    if (-not $hs[0]) { return $null }
    try { return $hs[0].OpenSubKey($hs[1], $write) } catch { return $null }
}

# -Raw: %USERPROFILE% 같은 변수를 풀지 않고 그대로 읽기 (다른 계정으로 실행 중일 때 필요)
function Get-RegValue([string]$path, [string]$name, [switch]$Raw) {
    $k = Open-RegKey $path
    if (-not $k) { return $null }
    try {
        if ($Raw) { return $k.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) }
        return $k.GetValue($name)
    } finally { $k.Close() }
}

function Get-RegValueNames([string]$path) {
    $k = Open-RegKey $path
    if (-not $k) { return @() }
    try { return @($k.GetValueNames()) } finally { $k.Close() }
}

function Get-RegSubKeyNames([string]$path) {
    $k = Open-RegKey $path
    if (-not $k) { return @() }
    try { return @($k.GetSubKeyNames()) } finally { $k.Close() }
}

function Set-RegValue([string]$path, [string]$name, $value, [string]$kind = 'String') {
    $hs = Split-RegPath $path
    $k = $hs[0].CreateSubKey($hs[1])
    try { $k.SetValue($name, $value, [Microsoft.Win32.RegistryValueKind]$kind) } finally { $k.Close() }
}

function Remove-RegValue([string]$path, [string]$name) {
    $k = Open-RegKey $path $true
    if (-not $k) { return }
    try { $k.DeleteValue($name, $false) } finally { $k.Close() }
}

# ---------------------------------------------------------------- 파일
function Read-TextFile([string]$path) {
    try { return [IO.File]::ReadAllText($path) } catch { return $null }   # BOM 자동 인식 (UTF-8/UTF-16)
}

function Write-Utf8File([string]$path, [string]$text) {
    [IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding $true))
}

function Get-FileItems([string]$dir) {
    if (-not (Test-Path -LiteralPath $dir)) { return @() }
    return @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })
}

function Get-DirItems([string]$dir) {
    if (-not (Test-Path -LiteralPath $dir)) { return @() }
    return @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Where-Object { $_.PSIsContainer })
}

# 바로가기(junction)를 따라가지 않고 파일만 찾습니다.
function Get-FilesSafe($roots) {
    $stack = New-Object System.Collections.Stack
    foreach ($r in @($roots)) { if ($r -and (Test-Path -LiteralPath $r)) { $stack.Push([string]$r) } }
    while ($stack.Count -gt 0) {
        $dir = New-Object IO.DirectoryInfo ([string]$stack.Pop())
        try { foreach ($f in $dir.GetFiles()) { $f } } catch { }
        try {
            foreach ($s in $dir.GetDirectories()) {
                if (($s.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) { $stack.Push($s.FullName) }
            }
        } catch { }
    }
}

# ---------------------------------------------------------------- 인터넷 / 압축
function Enable-Tls12 {
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 } catch {
        try { [Net.ServicePointManager]::SecurityProtocol = 3072 } catch { }
    }
}

function Save-WebFile([string]$url, [string]$path) {
    Enable-Tls12
    $wc = New-Object Net.WebClient
    $wc.DownloadFile($url, $path)
}

function Expand-ZipFile([string]$zip, [string]$dest) {
    if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Path $dest | Out-Null }
    if (Get-Command Expand-Archive -ErrorAction SilentlyContinue) {
        Expand-Archive -LiteralPath $zip -DestinationPath $dest -Force
        return
    }
    $shell = New-Object -ComObject Shell.Application
    $src = $shell.NameSpace($zip)
    $dst = $shell.NameSpace($dest)
    if (-not $src -or -not $dst) { throw '압축을 풀 수 없습니다.' }
    $dst.CopyHere($src.Items(), 0x14)   # 0x04 진행 창 숨김 + 0x10 모두 예
    # CopyHere는 기다려 주지 않으므로, 파일 수가 더 늘지 않을 때까지 기다립니다 (최대 3분).
    $last = -1; $same = 0
    for ($i = 0; $i -lt 180 -and $same -lt 3; $i++) {
        Start-Sleep -Seconds 1
        $n = @(Get-FilesSafe @($dest)).Count
        if ($n -gt 0 -and $n -eq $last) { $same++ } else { $same = 0 }
        $last = $n
    }
}
