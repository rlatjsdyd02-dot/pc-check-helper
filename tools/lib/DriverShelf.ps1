# 드라이버 폴더 점검 (9-4): USB '드라이버' 폴더에 무엇이 있고 무엇이 빠졌는지 봅니다. 파일은 바꾸지 않습니다.

$DriverShelfOldYears = 5

# INF 하나 → 32비트/64비트/ARM 모델 목록
function Read-ShelfInf([string]$path) {
    $inf = Read-PrinterInf $path
    if (-not $inf) { return $null }
    $x86 = @(Get-InfArchModels $inf 'ntx86' $false); $x64 = @(); $arm = @()
    # 구분 표시가 하나도 없는 옛날 INF는 32비트용으로만 셈
    if (Test-InfDecorated $inf) { $x64 = @(Get-InfArchModels $inf 'ntamd64' $true); $arm = @(Get-InfArchModels $inf 'ntarm64' $true) }
    if (-not ($x86.Count + $x64.Count + $arm.Count)) { return $null }
    $v = Get-InfDriverVer $path
    New-Obj @{ X86 = $x86; X64 = $x64; Arm = $arm; Date = $(if ($v) { $v.Date } else { $null }); Version = $(if ($v) { [string]$v.Version } else { '' }) }
}

# '드라이버' 바로 아래 폴더마다 한 줄
function Get-DriverShelf {
    $h = @{}; $order = New-Object System.Collections.ArrayList
    foreach ($dir in (Get-DriverFolders)) {
        foreach ($f in @(Get-FilesSafe @($dir))) {
            if ($f.Name -eq '여기에_드라이버_넣기.txt') { continue }
            $rel = $f.FullName.Substring($dir.Length).TrimStart('\'); $parts = $rel.Split('\')
            $top = if ($parts.Count -gt 1) { $parts[0] } else { '(드라이버 폴더 바로 안)' }
            $key = "$dir|$top"
            if (-not $h.ContainsKey($key)) { $h[$key] = New-Obj @{ Dir = $dir; Folder = $top; X86 = @{}; X64 = @{}; Arm = @{}; Date = $null; Version = ''; Files = 0; Bytes = [double]0; Packed = 0 }; [void]$order.Add($key) }
            $o = $h[$key]; $o.Files++; $o.Bytes += $f.Length
            if ($f.Extension -match '^\.(zip|exe|cab|7z|msi|rar)$') { $o.Packed++ }
            if ($f.Extension -ne '.inf') { continue }
            $i = Read-ShelfInf $f.FullName
            if (-not $i) { continue }
            foreach ($a in 'X86', 'X64', 'Arm') { foreach ($m in $i.$a) { $o.$a[$m] = $true } }
            if ($i.Date -and (-not $o.Date -or $i.Date -gt $o.Date)) { $o.Date = $i.Date; $o.Version = $i.Version }
        }
    }
    foreach ($k in $order) {
        $o = $h[$k]; $all = @{}
        foreach ($a in 'X86', 'X64', 'Arm') { foreach ($m in $o.$a.Keys) { $all[$m] = $true } }
        New-Obj @{ Dir = $o.Dir; Folder = $o.Folder; Models = @($all.Keys | Sort-Object); X86 = $o.X86; X64 = $o.X64; Arm = $o.Arm; Date = $o.Date; Version = $o.Version; Files = $o.Files; Bytes = $o.Bytes; Packed = $o.Packed }
    }
}

# 문제마다 Level / Folder / Text
function Get-ShelfIssues($shelf) {
    $has = @{ X86 = @{}; X64 = @{} }; $where = @{}
    foreach ($s in $shelf) {
        foreach ($a in 'X86', 'X64') { foreach ($m in $s.$a.Keys) { $has[$a][$m] = $true } }
        foreach ($m in $s.Models) { if (-not $where.ContainsKey($m)) { $where[$m] = @() }; $where[$m] = @($where[$m]) + @($s) }
    }
    foreach ($s in $shelf) {
        if (-not $s.Models.Count) {
            $t = if ($s.Packed) { '압축 파일이나 설치 파일만 있습니다. 압축을 풀어 .inf 파일이 보이게 넣어야 4-4에서 쓸 수 있습니다' } else { '프린터 드라이버(.inf)를 찾지 못했습니다' }
            New-Obj @{ _Level = 'bad'; Folder = $s.Folder; Text = $t }; continue
        }
        $no64 = @($s.Models | Where-Object { -not $has.X64.ContainsKey($_) }); $no32 = @($s.Models | Where-Object { -not $has.X86.ContainsKey($_) })
        if ($no64.Count) { New-Obj @{ _Level = 'warn'; Folder = $s.Folder; Text = "64비트 드라이버가 없습니다 (모델 $($no64.Count)개). 요즘 PC는 대부분 64비트입니다" } }
        if ($no32.Count) { New-Obj @{ _Level = 'info'; Folder = $s.Folder; Text = "32비트 드라이버가 없습니다 (모델 $($no32.Count)개). 오래된 32비트 PC에 설치할 때만 필요합니다" } }
        if ($s.Date -and $s.Date -lt (Get-Date).AddYears(-$DriverShelfOldYears)) { New-Obj @{ _Level = 'warn'; Folder = $s.Folder; Text = "$($s.Date.ToString('yyyy-MM-dd')) 드라이버입니다 (${DriverShelfOldYears}년 넘음). 제조사 홈페이지에 새 버전이 있는지 확인하세요" } }
    }
    # 같은 모델이 다른 버전으로 두 폴더에 있음 (폴더 짝마다 한 번)
    $seen = @{}
    foreach ($m in @($where.Keys | Sort-Object)) {
        $w = @($where[$m]); if ($w.Count -lt 2) { continue }
        for ($i = 0; $i -lt $w.Count; $i++) { for ($j = $i + 1; $j -lt $w.Count; $j++) {
            $k = "$($w[$i].Dir)\$($w[$i].Folder)|$($w[$j].Dir)\$($w[$j].Folder)"
            if ($seen.ContainsKey($k) -or $w[$i].Version -eq $w[$j].Version) { continue }
            $seen[$k] = $true
            New-Obj @{ _Level = 'info'; Folder = "$($w[$i].Folder), $($w[$j].Folder)"; Text = "같은 모델($m)이 다른 버전으로 들어 있습니다: $($w[$i].Version) / $($w[$j].Version)" }
        } }
    }
    # 저장해 둔 설정(4-5)에 필요한 드라이버
    foreach ($p in @(Get-PrinterProfiles)) {
        $d = [string]$p.Driver
        if (-not $where.ContainsKey($d) -and -not (Test-ClassDriver $d)) { New-Obj @{ _Level = 'bad'; Folder = "저장된 설정 '$($p.Title)'"; Text = "필요한 드라이버 '$d'이(가) 드라이버 폴더에 없습니다. 이 드라이버가 없는 PC에는 4-5로 설치할 수 없습니다" } }
    }
}

function Invoke-DriverShelf {
    Write-Host ''
    Write-Host ' ===== 드라이버 폴더 점검 =====' -ForegroundColor White
    if (-not @(Get-DriverFolders).Count) { Write-Host "  '드라이버' 폴더가 없습니다. USB 최상위에 만들고 제조사 드라이버를 압축 풀어 넣으세요." -ForegroundColor Yellow; return }
    Write-Host '  드라이버 파일을 읽는 중... (많으면 1~2분)' -ForegroundColor Cyan
    $shelf = @(Get-DriverShelf | Sort-Object Folder)
    $issues = @(Get-ShelfIssues $shelf)
    if (-not $shelf.Count) { Write-Host '  드라이버 폴더가 비어 있습니다. 자주 설치하는 프린터의 드라이버를 제조사 홈페이지에서 받아 압축을 풀어 넣으세요.' -ForegroundColor Yellow }
    $rows = @(foreach ($s in $shelf) {
        New-Obj @{ Folder = $s.Folder; Count = "$($s.Models.Count)개"; X64 = $(if ($s.X64.Count) { '있음' } else { '없음' }); X86 = $(if ($s.X86.Count) { '있음' } else { '없음' }); Arm = $(if ($s.Arm.Count) { '있음' } else { '' })
            Date = $(if ($s.Date) { $s.Date.ToString('yyyy-MM-dd') } else { '' }); Version = $s.Version; Size = (Format-Size $s.Bytes); Models = (Limit-Text ($s.Models -join ', ') 300) }
    })
    foreach ($r in $rows) { Write-Host ''; Write-Host "  ▶ $($r.Folder)  모델 $($r.Count), $($r.Size)" -ForegroundColor White; Write-Host "     64비트 $($r.X64) / 32비트 $($r.X86)$(if ($r.Arm) { ' / ARM 있음' })   $($r.Date) $($r.Version)"; if ($r.Models) { Write-Host "     $(Limit-Text $r.Models 90)" -ForegroundColor DarkGray } }
    Write-Host ''
    $rank = @{ bad = 0; warn = 1; info = 2 }
    $issues = @($issues | Sort-Object @{ Expression = { $rank[$_._Level] } }, Folder)
    if ($shelf.Count -and -not $issues.Count) { Write-Host '  빠지거나 오래된 드라이버가 없습니다.' -ForegroundColor Green }
    foreach ($i in $issues) {
        $tag = switch ($i._Level) { 'bad' { '[문제]' } 'warn' { '[주의]' } default { '[참고]' } }; $c = switch ($i._Level) { 'bad' { 'Red' } 'warn' { 'Yellow' } default { 'Gray' } }
        Write-Host "  $tag $($i.Folder): $($i.Text)" -ForegroundColor $c
    }
    if (-not ($shelf.Count + $issues.Count)) { return }
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>드라이버 폴더 점검</title><style>$(Get-ReportCss)</style></head><body><h1>드라이버 폴더 점검</h1><div class='meta'>$((Get-Date).ToString('yyyy-MM-dd HH:mm')) · $(Enc ((Get-DriverFolders) -join ', '))</div>" +
        '<h2>확인할 것</h2>' + (ConvertTo-HtmlTable $issues @('폴더', '내용') @('Folder', 'Text') '빠지거나 오래된 드라이버가 없습니다.') +
        '<h2>들어 있는 드라이버</h2>' + (ConvertTo-HtmlTable $rows @('폴더', '모델 수', '64비트', '32비트', 'ARM', '날짜', '버전', '크기', '모델') @('Folder', 'Count', 'X64', 'X86', 'Arm', 'Date', 'Version', 'Size', 'Models')) +
        '<p class="note">파일에 적힌 내용으로 본 것이라 실제 설치까지 확인한 것은 아닙니다. 최신인지는 제조사 홈페이지에서 확인하세요.</p></body></html>'
    Initialize-Dir $ReportDir
    $path = Join-Path $ReportDir '드라이버점검.html'
    Write-Utf8File $path $html
    Write-Host "  저장: $path" -ForegroundColor Green
    if (-not $NoOpen) { Start-Process $path }
}
