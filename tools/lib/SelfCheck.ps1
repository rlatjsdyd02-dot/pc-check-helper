# USB 자가 점검 (9-6): 프로그램 파일이 빠지거나 손상되지 않았는지, 기록을 저장할 수 있는지, 백업은 했는지 봅니다.
# 파일 목록(tools\filelist.txt)은 새 버전을 올리기 전에 New-KitFileList로 다시 만듭니다.

function Get-KitListPath([string]$root) { Join-Path $root 'tools\filelist.txt' }

function Get-FileSha1([string]$path) {
    $sha = New-Object System.Security.Cryptography.SHA1CryptoServiceProvider
    $s = [IO.File]::OpenRead($path)
    try { return ([BitConverter]::ToString($sha.ComputeHash($s)) -replace '-', '') } finally { $s.Close() }
}

function Get-KitFiles([string]$root) {
    $root = $root.TrimEnd('\')
    foreach ($i in $KitCopyItems) {
        $p = Join-Path "$root\" $i
        if (-not (Test-Path -LiteralPath $p)) { continue }
        if ((Get-Item -LiteralPath $p -Force).PSIsContainer) { foreach ($f in @(Get-FilesSafe @($p))) { $rel = $f.FullName.Substring($root.Length).TrimStart('\'); if ($rel -ne 'tools\filelist.txt') { $rel } } }
        else { $i }
    }
}

# 개발용: 첫 줄은 버전, 다음부터 "SHA1 <탭> 경로"
function New-KitFileList([string]$root) {
    $lines = @(Get-KitFolderVersion $root) + @(Get-KitFiles $root | Sort-Object | ForEach-Object { "$(Get-FileSha1 (Join-Path "$($root.TrimEnd('\'))\" $_))`t$_" })
    Write-Utf8File (Get-KitListPath $root) (($lines -join "`r`n") + "`r`n")
}

# 빠진 파일과 달라진 파일. 목록이 없으면 $null
function Compare-KitFiles([string]$root) {
    $lp = Get-KitListPath $root
    if (-not (Test-Path -LiteralPath $lp)) { return $null }
    $lines = @(Get-Content -LiteralPath $lp -Encoding UTF8 | Where-Object { $_ })
    $miss = @(); $diff = @(); $n = 0
    foreach ($l in ($lines | Select-Object -Skip 1)) {
        $x = ([string]$l).Split("`t"); if ($x.Count -ne 2) { continue }
        $n++; $p = Join-Path "$($root.TrimEnd('\'))\" $x[1]
        if (-not (Test-Path -LiteralPath $p)) { $miss += $x[1]; continue }
        try { if ((Get-FileSha1 $p) -ne $x[0]) { $diff += $x[1] } } catch { $diff += "$($x[1]) (읽을 수 없음)" }
    }
    New-Obj @{ Version = [string]$lines[0]; Count = $n; Missing = $miss; Changed = $diff }
}

function Get-SelfFindings {
    $isUsb = ($KitRoot.TrimEnd('\') -eq $DataRoot.TrimEnd('\'))
    $fixTip = if ($isUsb) { '9-1(USB 업데이트)로 다시 설치하세요' } else { '프로그램을 닫고 다시 실행하세요' }
    # 1. 프로그램 파일
    $c = Compare-KitFiles $KitRoot
    if (-not $c) { New-Finding 'warn' "파일 목록이 없어 프로그램 파일을 확인하지 못했습니다 - $fixTip" }
    elseif ($c.Version -ne $KitVersion) { New-Finding 'bad' "프로그램 버전이 섞여 있습니다 (v$KitVersion / v$($c.Version)) - $fixTip" }
    elseif ($c.Missing.Count + $c.Changed.Count) {
        if ($c.Missing.Count) { New-Finding 'bad' "빠진 파일 $($c.Missing.Count)개: $(Limit-Text ($c.Missing -join ', ') 200) - $fixTip" }
        if ($c.Changed.Count) { New-Finding 'bad' "내용이 달라진 파일 $($c.Changed.Count)개: $(Limit-Text ($c.Changed -join ', ') 200) - $fixTip" }
    } else { New-Finding 'ok' "프로그램 파일 $($c.Count)개: 빠지거나 손상된 것 없음 (v$KitVersion)" }
    foreach ($d in 'tools_new', 'tools_old') { if (Test-Path -LiteralPath (Join-Path "$KitRoot\" $d)) { New-Finding 'warn' "업데이트하다 남은 $d 폴더가 있습니다 - 9-1을 다시 하면 정리됩니다" } }

    # 2. 저장할 수 있는지 (작은 파일을 쓰고 읽고 지움)
    $t = Join-Path "$DataRoot\" ('저장시험_{0}.tmp' -f [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        $txt = [guid]::NewGuid().ToString('N')
        [IO.File]::WriteAllText($t, $txt)
        if ([IO.File]::ReadAllText($t) -ne $txt) { throw '쓴 내용과 읽은 내용이 다릅니다' }
        New-Finding 'ok' '기록 저장: 정상'
    } catch { New-Finding 'bad' "기록을 저장할 수 없습니다: $($_.Exception.Message) - USB의 쓰기 금지 스위치와 남은 공간을 확인하세요" }
    finally { if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Force -ErrorAction SilentlyContinue } }

    # 3. 남은 공간
    if ($DataRoot -match '^([A-Za-z]:)') {
        $ld = Get-Wmi Win32_LogicalDisk "DeviceID='$($Matches[1])'" | Select-Object -First 1
        if ($ld -and $ld.Size) {
            $free = [double]$ld.FreeSpace; $lv = if ($free -lt 200MB) { 'bad' } elseif ($free -lt 2GB) { 'warn' } else { 'ok' }
            New-Finding $lv "남은 공간: $(Format-Size $free) (전체 $(Format-Size $ld.Size), $($ld.FileSystem))$(if ($lv -ne 'ok') { ' - 오래된 드라이버나 보고서를 내 PC로 옮기세요' })"
        }
    }

    # 4. 기록 파일
    $empty = @(foreach ($d in $LogDir, $ReportDir) { foreach ($f in @(Get-FileItems $d)) { if ($f -and $f.Length -eq 0) { $f.Name } } })
    if ($empty.Count) { New-Finding 'warn' "내용이 비어 있는 기록 $($empty.Count)개: $(Limit-Text ($empty -join ', ') 200) - USB를 그냥 뽑으면 생길 수 있습니다. 백업이 있으면 그 파일을 확인하세요" }
    else { New-Finding 'ok' "기록 $(@(Get-FileItems $LogDir | Where-Object { $_ }).Count)개, 문서 $(@(Get-FileItems $ReportDir | Where-Object { $_ }).Count)개: 비어 있는 파일 없음" }

    if (-not $isUsb) { New-Finding 'ok' '인터넷으로 실행 중이라 백업과 드라이버 폴더는 확인하지 않았습니다'; return }

    # 5. 백업, 6. 드라이버 폴더
    $s = Read-KeyValueFile (Get-SettingsPath)
    $days = $null
    if ($s -and $s.LastBackup) { try { $days = ((Get-Date).Date - [datetime]::ParseExact([string]$s.LastBackup, 'yyyy-MM-dd HH:mm', $null).Date).Days } catch { } }
    if ($null -eq $days) { New-Finding 'warn' '기록을 백업한 적이 없습니다 - 내 PC에서 9-2를 하세요' }
    elseif ($days -gt 7) { New-Finding 'warn' "마지막 백업이 ${days}일 전입니다 - 내 PC에서 9-2를 하세요" }
    else { New-Finding 'ok' "마지막 백업: $(if ($days) { "${days}일 전" } else { '오늘' })" }
    $inf = @(Get-DriverFolders | ForEach-Object { Get-FilesSafe @($_) } | Where-Object { $_.Extension -eq '.inf' }).Count
    if ($inf) { New-Finding 'ok' "드라이버 폴더: .inf 파일 ${inf}개 (자세히는 9-4)" } else { New-Finding 'warn' '드라이버 폴더에 프린터 드라이버가 없습니다 - 자주 설치하는 기종의 드라이버를 압축 풀어 넣어 두세요' }
}

function Invoke-SelfCheck {
    Write-Host ''
    Write-Host ' ===== USB 자가 점검 =====' -ForegroundColor White
    Write-Host '  확인하는 중... 아무것도 바꾸지 않습니다.' -ForegroundColor Cyan
    $f = @(Get-SelfFindings)
    Write-Host ''
    Write-Findings $f
    $bad = @($f | Where-Object { $_.Level -eq 'bad' }).Count; $warn = @($f | Where-Object { $_.Level -eq 'warn' }).Count
    Write-Host ''
    if ($bad) { Write-Host "  현장에 가기 전에 해결할 문제가 ${bad}건 있습니다." -ForegroundColor Red }
    elseif ($warn) { Write-Host "  쓸 수 있습니다. 확인하면 좋은 것이 ${warn}건 있습니다." -ForegroundColor Yellow }
    else { Write-Host '  모두 정상입니다. 가지고 나가도 됩니다.' -ForegroundColor Green }
}
