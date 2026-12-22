# USB 업데이트, 기록 백업·되살리기 (PowerShell 2.0 호환). MakeUsb.ps1도 이 파일의 함수를 씁니다.

$KitRepo      = 'rlatjsdyd02-dot/pc-check-helper'
$KitBranch    = 'main'
$KitCopyItems = @('시작.bat', '올인원점검.bat', '사용법.txt', 'tools')
$BackupItems  = @('기록', '보고서', '프린터설정', '회사정보')

# ================================================================ 1. 업데이트
function Get-KitFolderVersion([string]$root) {
    $m = [regex]::Match([string](Read-TextFile (Join-Path $root 'tools\PcKit.ps1')), "KitVersion\s*=\s*'([^']+)'")
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

# 프로그램 폴더로 쓸 수 있는지 확인 (받다가 끊긴 파일로 덮어쓰지 않도록)
function Assert-KitFolder([string]$root) {
    foreach ($i in $KitCopyItems) { if (-not (Test-Path -LiteralPath (Join-Path $root $i))) { throw "받은 파일에 '$i'이(가) 없습니다." } }
    if (-not (Get-KitFolderVersion $root)) { throw '받은 파일의 버전을 읽지 못했습니다.' }
    $main = [string](Read-TextFile (Join-Path $root 'tools\PcKit.ps1'))
    $m = [regex]::Match($main, 'foreach \(\$lib in ([^)]+)\)')
    if (-not $m.Success) { throw '받은 파일이 올바르지 않습니다.' }
    foreach ($x in [regex]::Matches($m.Groups[1].Value, "'([^']+)'")) {
        $f = Join-Path $root ('tools\lib\{0}.ps1' -f $x.Groups[1].Value)
        if (-not (Test-Path -LiteralPath $f)) { throw "받은 파일에 $($x.Groups[1].Value).ps1이 없습니다." }
    }
    foreach ($f in (Get-FilesSafe @((Join-Path $root 'tools')))) {
        if ($f.Extension -ne '.ps1') { continue }
        $errs = $null
        [void][System.Management.Automation.PSParser]::Tokenize([string](Read-TextFile $f.FullName), [ref]$errs)
        if ($errs -and $errs.Count) { throw "받은 파일이 손상되었습니다: $($f.Name)" }
    }
}

# GitHub 최신 버전을 임시 폴더에 받습니다. 다 쓰면 Remove-KitDownload로 지웁니다.
function Get-LatestKit {
    $tmp = Join-Path $env:TEMP ('PcKitNew_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        Save-WebFile "https://github.com/$KitRepo/archive/refs/heads/$KitBranch.zip" "$tmp.zip"
        Expand-ZipFile "$tmp.zip" $tmp
        $top = Get-DirItems $tmp | Select-Object -First 1
        if (-not $top) { throw '압축을 풀지 못했습니다.' }
        Assert-KitFolder $top.FullName
        return (New-Obj @{ Root = $top.FullName; Tmp = $tmp; Version = (Get-KitFolderVersion $top.FullName) })
    } catch {
        Remove-KitDownload $tmp
        throw
    }
}

function Remove-KitDownload([string]$tmp) {
    if (-not $tmp) { return }
    Remove-Item -LiteralPath "$tmp.zip" -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

# $source의 프로그램 파일을 $target에 설치. 새 tools를 옆에 다 복사한 뒤 이름을 바꾸므로, 중간에 실패하면 옛 버전이 그대로 남습니다.
# 기록·보고서·드라이버·프린터설정·설정.txt는 건드리지 않습니다.
function Install-KitFiles([string]$source, [string]$target) {
    $ErrorActionPreference = 'Stop'
    Assert-KitFolder $source
    $tools = Join-Path $target 'tools'; $new = Join-Path $target 'tools_new'; $old = Join-Path $target 'tools_old'
    # 지난번에 중간에 끊겼으면 정리
    if ((Test-Path -LiteralPath $old) -and -not (Test-Path -LiteralPath $tools)) { Rename-Item -LiteralPath $old -NewName 'tools' }
    foreach ($d in $new, $old) { if (Test-Path -LiteralPath (Join-Path $d 'PcKit.ps1')) { Remove-Item -LiteralPath $d -Recurse -Force } elseif (Test-Path -LiteralPath $d) { throw "$d 폴더가 이미 있어 멈췄습니다. 확인 후 지우고 다시 하세요." } }

    $swapped = $false
    try {
        Copy-Item -LiteralPath (Join-Path $source 'tools') -Destination $new -Recurse -Force
        $a = @(Get-FilesSafe @((Join-Path $source 'tools'))); $b = @(Get-FilesSafe @($new))
        $sizeA = 0; foreach ($f in $a) { $sizeA += $f.Length }
        $sizeB = 0; foreach ($f in $b) { $sizeB += $f.Length }
        if ($a.Count -ne $b.Count -or $sizeA -ne $sizeB) { throw '복사한 파일이 원본과 다릅니다.' }
        if (Test-Path -LiteralPath $tools) { Rename-Item -LiteralPath $tools -NewName 'tools_old' }
        $swapped = $true
        Rename-Item -LiteralPath $new -NewName 'tools'
    } catch {
        if ($swapped -and -not (Test-Path -LiteralPath $tools) -and (Test-Path -LiteralPath $old)) { Rename-Item -LiteralPath $old -NewName 'tools' }
        if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force -ErrorAction SilentlyContinue }
        throw
    }
    foreach ($i in '시작.bat', '올인원점검.bat', '사용법.txt') {
        $s = Join-Path $source $i; $d = Join-Path $target $i
        # 실행 중인 시작.bat을 쓸데없이 바꾸지 않도록 내용이 다를 때만
        if ((Test-Path -LiteralPath $d) -and [string](Read-TextFile $s) -ceq [string](Read-TextFile $d)) { continue }
        Copy-Item -LiteralPath $s -Destination $d -Force
    }
    if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction SilentlyContinue }

    $drvDir = Join-Path $target '드라이버'
    if (-not (Test-Path -LiteralPath $drvDir)) {
        New-Item -ItemType Directory -Path $drvDir | Out-Null
        Write-Utf8File (Join-Path $drvDir '여기에_드라이버_넣기.txt') "이 폴더에 제조사 프린터 드라이버를 압축 풀어서 넣어 두세요.`r`n(.inf 파일이 들어 있는 폴더째로 넣으면 됩니다. 32비트/64비트 둘 다 넣어 두면 좋습니다.)`r`n메뉴 4-4 '프린터 설치 마법사'가 여기서 드라이버를 찾습니다.`r`n"
    }
}

function Invoke-KitUpdate {
    if (Test-Path -LiteralPath (Join-Path $KitRoot '.git')) { Write-Host '  개발용 폴더에서 실행 중이라 업데이트하지 않습니다. USB에서 실행하세요.' -ForegroundColor Yellow; return }
    if ($KitRoot.TrimEnd('\') -ne $DataRoot.TrimEnd('\')) { Write-Host '  인터넷(한 줄 명령어)으로 실행 중입니다. 항상 최신 버전이라 업데이트가 필요 없습니다.' -ForegroundColor Green; return }
    Write-Host "  지금 버전: v$KitVersion   위치: $KitRoot"
    Write-Host '  GitHub에서 최신 버전을 확인하는 중...' -ForegroundColor Cyan
    try { $n = Get-LatestKit } catch {
        Write-Host "  최신 버전을 받지 못했습니다: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host '  인터넷이 되는 Windows 10/11 PC에서 다시 해 보세요 (XP와 일부 7에서는 안 됩니다). 지금 버전은 그대로입니다.' -ForegroundColor Yellow
        return
    }
    $restart = $false
    try {
        $cmp = ([version]$n.Version).CompareTo([version]$KitVersion)
        if ($cmp -lt 0) { Write-Host "  지금 버전(v$KitVersion)이 GitHub(v$($n.Version))보다 새 버전입니다. 바꾸지 않습니다." -ForegroundColor Yellow; return }
        if ($cmp -eq 0) {
            Write-Host "  이미 최신 버전입니다 (v$KitVersion)." -ForegroundColor Green
            $q = '  프로그램 파일을 다시 설치할까요? 파일이 깨졌을 때만 필요합니다 (Y/N)'
        } else {
            Write-Host "  새 버전이 있습니다: v$KitVersion → v$($n.Version)" -ForegroundColor White
            $q = '  업데이트할까요? 기록·보고서·드라이버·프린터설정은 그대로 둡니다 (Y/N)'
        }
        if (-not (Test-Yes (Read-Host $q))) { Write-Host '  바꾸지 않았습니다.'; return }
        Write-Host '  설치하는 중... USB를 빼지 마세요.' -ForegroundColor Cyan
        Install-KitFiles $n.Root (Join-Path $KitRoot '')
        Write-Host "  [완료] v$($n.Version) 설치. 기록과 드라이버는 그대로입니다." -ForegroundColor Green
        $restart = $true
    } catch {
        Write-Host "  [실패] $($_.Exception.Message)" -ForegroundColor Red
        Write-Host '  USB 쓰기 금지 스위치와 남은 공간을 확인하세요. USB만들기.bat으로 다시 설치할 수도 있습니다.' -ForegroundColor Yellow
    } finally { Remove-KitDownload $n.Tmp }
    if ($restart) {
        [void](Read-Host '  엔터를 누르면 새 버전으로 다시 시작합니다')
        Restart-Kit
    }
}

function Restart-Kit { Start-Process powershell.exe -ArgumentList (Get-RelaunchArgs); exit }

# ================================================================ 2. 기록 백업
function Get-DefaultBackupDir { return (Join-Path ([string](Get-ConsoleUser).Profile) 'PC점검도우미_백업') }

# 기준 폴더에서 백업 대상 파일 목록 (상대 경로)
function Get-BackupFiles([string]$root) {
    $root = $root.TrimEnd('\')
    foreach ($i in $BackupItems) {
        $p = Join-Path "$root\" $i
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $it = Get-Item -LiteralPath $p -Force
        $files = if ($it.PSIsContainer) { @(Get-FilesSafe @($p)) } else { @($it) }
        # '이전_날짜' 보관본은 백업 폴더에만 둡니다 (되살리면 업무 일지에 같은 방문이 두 번 나옴)
        foreach ($f in @($files | Where-Object { $_.Name -notmatch '\.이전_\d{8}_\d{6}' })) { New-Obj @{ Rel = $f.FullName.Substring($root.Length).TrimStart('\'); File = $f } }
    }
}

# 복사할 파일 고르기. OnlyMissing = 받는 쪽에 없는 것만 (되살리기)
function Get-CopyPlan([string]$from, [string]$to, [bool]$onlyMissing) {
    $new = New-Object System.Collections.ArrayList; $changed = New-Object System.Collections.ArrayList; $same = 0; $bytes = 0
    foreach ($x in @(Get-BackupFiles $from)) {
        $dst = Join-Path "$($to.TrimEnd('\'))\" $x.Rel
        if (-not (Test-Path -LiteralPath $dst)) { [void]$new.Add($x); $bytes += $x.File.Length; continue }
        $d = Get-Item -LiteralPath $dst -Force
        # FAT32는 시각을 2초 단위로 저장하므로 3초까지는 같은 것으로 봅니다.
        $diff = ($d.Length -ne $x.File.Length) -or ([math]::Abs(($d.LastWriteTimeUtc - $x.File.LastWriteTimeUtc).TotalSeconds) -gt 3)
        if ($diff -and -not $onlyMissing) { [void]$changed.Add($x); $bytes += $x.File.Length } else { $same++ }
    }
    New-Obj @{ New = @($new); Changed = @($changed); Same = $same; Bytes = $bytes }
}

function Copy-PlanFiles($plan, [string]$to) {
    $ok = 0; $kept = 0; $fails = New-Object System.Collections.ArrayList
    foreach ($x in @(@($plan.New) + @($plan.Changed))) {
        if (-not $x) { continue }
        $dst = Join-Path "$($to.TrimEnd('\'))\" $x.Rel
        try {
            Initialize-TreeDir (Split-Path -Parent $dst)
            if (Test-Path -LiteralPath $dst) {
                # 새 파일이 더 작으면 내용이 없어졌을 수 있으므로, 앞서 백업한 것도 남깁니다.
                $d = Get-Item -LiteralPath $dst -Force
                if ($d.Length -gt $x.File.Length) {
                    $name = '{0}.이전_{1}{2}' -f $d.BaseName, $d.LastWriteTime.ToString('yyyyMMdd_HHmmss'), $d.Extension
                    Copy-Item -LiteralPath $dst -Destination (Join-Path (Split-Path -Parent $dst) $name) -Force -ErrorAction Stop
                    $kept++
                }
            }
            Copy-Item -LiteralPath $x.File.FullName -Destination $dst -Force -ErrorAction Stop
            if ((Get-Item -LiteralPath $dst -Force).Length -ne $x.File.Length) { throw '크기가 다릅니다' }
            $ok++
        } catch { [void]$fails.Add("$($x.Rel): $($_.Exception.Message)") }
    }
    New-Obj @{ Ok = $ok; Kept = $kept; Fails = @($fails) }
}

function Initialize-TreeDir([string]$path) { if (-not (Test-Path -LiteralPath $path)) { [void][IO.Directory]::CreateDirectory($path) } }

function Write-CopyResult($res, [string]$what) {
    if ($res.Fails.Count) {
        Write-Host "  [일부 실패] $what $($res.Ok)개, 실패 $($res.Fails.Count)개" -ForegroundColor Red
        foreach ($f in @($res.Fails | Select-Object -First 5)) { Write-Host "     - $f" -ForegroundColor Yellow }
    } else { Write-Host "  [완료] $what $($res.Ok)개" -ForegroundColor Green }
    if ($res.Kept) { Write-Host "  내용이 줄어든 파일 $($res.Kept)개는 앞서 백업한 것도 '이전_날짜' 이름으로 남겼습니다." -ForegroundColor DarkGray }
}

# 고객 기록이 다른 고객의 PC에 복사되지 않도록, 등록된 "내 PC"에서만 진행합니다.
function Confirm-MyPc {
    $s = Read-KeyValueFile (Get-SettingsPath)
    if ($s -and $s.MyPcId -eq (Get-MachineId)) { return $true }
    Write-Host ''
    Write-Host '  [주의] 이 기능은 모든 고객의 기록을 다룹니다. 고객 PC에서는 절대 하지 마세요.' -ForegroundColor Red
    if ($s -and $s.MyPcName) { Write-Host "  등록된 내 PC는 '$($s.MyPcName)'인데, 지금은 다른 PC($env:COMPUTERNAME)입니다." -ForegroundColor Yellow }
    $a = ([string](Read-Host "  지금 이 PC($env:COMPUTERNAME)가 본인 PC가 맞으면 '내 PC'라고 입력하세요 (엔터 = 취소)")) -replace '\s', ''
    if ($a -ne '내PC') { Write-Host '  취소했습니다.'; return $false }
    Save-Settings @{ MyPcId = (Get-MachineId); MyPcName = $env:COMPUTERNAME; BackupDir = ''; LastBackup = '' }
    return $true
}

function Read-BackupDir {
    $s = Read-KeyValueFile (Get-SettingsPath)
    $def = if ($s -and $s.BackupDir) { [string]$s.BackupDir } else { Get-DefaultBackupDir }
    $dir = ([string](Read-Host "  백업 폴더 (엔터 = $def)")).Trim().Trim('"')
    if (-not $dir) { $dir = $def }
    if ($dir -notmatch '^[A-Za-z]:\\.+' -and $dir -notmatch '^\\\\[^\\]+\\[^\\]+') { Write-Host '  C:\폴더 처럼 전체 경로로 넣어 주세요.' -ForegroundColor Red; return $null }
    if (("$dir\").ToLower().StartsWith("$($DataRoot.TrimEnd('\'))\".ToLower())) { Write-Host '  백업 폴더가 원본과 같은 곳입니다. 내 PC의 폴더를 고르세요.' -ForegroundColor Red; return $null }
    return $dir.TrimEnd('\')
}

function Invoke-RecordBackup {
    if (-not (Confirm-MyPc)) { return }
    $dir = Read-BackupDir
    if (-not $dir) { return }
    if ($dir -match 'OneDrive') { Write-Host '  이 폴더는 OneDrive로 인터넷에 올라갈 수 있습니다. 고객 정보가 들어 있으니 회사 규정을 확인하세요.' -ForegroundColor Yellow }
    Write-Host '  비교하는 중...' -ForegroundColor Cyan
    $plan = Get-CopyPlan $DataRoot $dir $false
    Write-Host "  $DataRoot → $dir"
    Write-Host "  새 파일 $($plan.New.Count)개, 바뀐 파일 $($plan.Changed.Count)개 ($(Format-Size $plan.Bytes)), 이미 백업됨 $($plan.Same)개"
    if (($plan.New.Count + $plan.Changed.Count) -eq 0) {
        if ($plan.Same -eq 0) { Write-Host '  백업할 기록이 아직 없습니다.' -ForegroundColor Yellow; return }
        Save-Settings @{ BackupDir = $dir; LastBackup = (Get-Date).ToString('yyyy-MM-dd HH:mm') }
        Write-Host '  새로 백업할 것이 없습니다.' -ForegroundColor Green
        return
    }
    if (-not (Test-Yes (Read-Host '  백업할까요? USB의 기록은 그대로 둡니다 (Y/N)'))) { Write-Host '  취소했습니다.'; return }
    $res = Copy-PlanFiles $plan $dir
    Write-CopyResult $res '백업'
    if ($res.Fails.Count -eq 0) { Save-Settings @{ BackupDir = $dir; LastBackup = (Get-Date).ToString('yyyy-MM-dd HH:mm') } }
    Write-Host "  위치: $dir" -ForegroundColor DarkGray
    Write-Host '  프린터 드라이버 폴더는 크기가 커서 백업하지 않습니다.' -ForegroundColor DarkGray
}

# USB를 잃어버려 새로 만들었을 때: 백업에서 USB에 없는 파일만 가져옵니다.
function Invoke-RecordRestore {
    if (-not (Confirm-MyPc)) { return }
    $dir = Read-BackupDir
    if (-not $dir) { return }
    if (-not (Test-Path -LiteralPath $dir)) { Write-Host "  백업 폴더가 없습니다: $dir" -ForegroundColor Yellow; return }
    $plan = Get-CopyPlan $dir $DataRoot $true
    Write-Host "  $dir → $DataRoot"
    Write-Host "  가져올 파일 $($plan.New.Count)개 ($(Format-Size $plan.Bytes)), 이미 있어서 건너뜀 $($plan.Same)개"
    if ($plan.New.Count -eq 0) { Write-Host '  가져올 파일이 없습니다.' -ForegroundColor Green; return }
    if (-not (Test-Yes (Read-Host '  가져올까요? 이미 있는 파일은 바꾸지 않습니다 (Y/N)'))) { Write-Host '  취소했습니다.'; return }
    Write-CopyResult (Copy-PlanFiles $plan $DataRoot) '가져오기'
}

# 처음 화면용: 등록된 내 PC에서만 마지막 백업을 알려 줍니다.
function Get-BackupNotice {
    $s = Read-KeyValueFile (Get-SettingsPath)
    if (-not $s -or -not $s.MyPcId -or $s.MyPcId -ne (Get-MachineId)) { return '' }
    if (-not $s.LastBackup) { return '기록을 아직 백업하지 않았습니다 → 9-2' }
    try { $d = ((Get-Date).Date - [datetime]::ParseExact([string]$s.LastBackup, 'yyyy-MM-dd HH:mm', $null).Date).Days } catch { return '' }
    if ($d -le 0) { return '' }
    return "마지막 기록 백업: ${d}일 전 → 9-2"
}