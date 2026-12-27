# 남은 기록 정리 (9-5): 한 줄 명령어로 실행했을 때 이 PC의 바탕화면에 남은 'PC점검도우미' 폴더와 임시 프로그램 파일을 찾아 지웁니다.
# 이 프로그램이 만든 이름의 파일만 지웁니다. 모르는 파일, 고객 문서, 다른 프로그램은 건드리지 않습니다.

$LeftoverFolder = 'PC점검도우미'
$LeftoverRules = @(
    '^기록\\작업전상태_\d{8}_[^\\]+\.json$', '^기록\\(작업기록|작업전상태|점검요약|고객정보|작업시간|방문확인|문서목록|마무리점검|올인원점검|올인원항목)_\d{8}_[^\\]+\.txt$',
    '^기록\\시작프로그램_백업_\d{8}_[^\\]+\.csv$', '^기록\\프린터교체_[0-9a-f]{8}\.txt$', '^기록\\(설치기록_모음|할일메모|오류코드메모)\.txt$',
    '^보고서\\\d{8}_\d{4}_[^\\]+\.html$',
    '^보고서\\(올인원점검|작업확인서|업무일지|고객결과지|사용안내문|큰폴더|프린터현황|스캔설정|소모품예정|설치기록|준비물|월간정리)_\d{6}[^\\]*\.html$',
    '^보고서\\고객사이력_[^\\]+\.html$', '^보고서\\드라이버점검\.html$', '^보고서\\오류메모_\d{8}_\d{6}\.txt$',
    '^프린터설정\\[^\\]+\.txt$', '^회사정보\\(회사정보\.txt|로고\.png)$', '^설정\.txt$',
    '^연습\\(연습폴더|연습결과|설정)\.txt$', '^연습\\회사정보\\회사정보\.txt$', '^연습\\기록\\[^\\]+\.(txt|csv)$', '^연습\\보고서\\[^\\]+\.(html|txt)$'
)
$LeftoverLines = @('기록\설치기록_모음.txt', '기록\할일메모.txt', '기록\오류코드메모.txt')      # 줄마다 한 건이라 합칠 수 있는 파일

function Test-LeftoverFile([string]$rel) { foreach ($r in $LeftoverRules) { if ($rel -match $r) { return $true } }; return $false }

function Test-PlainDir([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { return $false }
    $i = Get-Item -LiteralPath $p -Force
    return ($i.PSIsContainer -and -not ($i.Attributes -band [IO.FileAttributes]::ReparsePoint))      # 다른 곳으로 연결된 폴더는 제외
}

# 바탕화면에 남은 기록 폴더 (USB나 프로그램 폴더는 제외)
function Get-LeftoverDirs {
    $seen = @{}
    foreach ($d in @([Environment]::GetFolderPath('Desktop'), (Get-UserShellFolder 'Desktop'), (Join-Path ([string](Get-ConsoleUser).Profile) 'Desktop'))) {
        if (Test-Blank $d) { continue }
        $p = (Join-Path $d $LeftoverFolder).TrimEnd('\'); $k = $p.ToLower()
        if ($seen.ContainsKey($k) -or -not (Test-PlainDir $p)) { continue }
        if ((Test-Path -LiteralPath (Join-Path $p 'tools\PcKit.ps1')) -or $k -eq $KitRoot.TrimEnd('\').ToLower()) { continue }
        $seen[$k] = $true; $p
    }
}

# 받다가 끊겨 임시 폴더에 남은 프로그램 파일 (지금 실행 중인 것은 제외)
function Get-LeftoverKits {
    $seen = @{}
    foreach ($t in @($env:TEMP, (Get-UserTempDir))) {
        if (Test-Blank $t) { continue }
        foreach ($i in @(@(Get-DirItems $t) + @(Get-FileItems $t))) {
            if (-not $i -or $i.Name -notmatch '^PcKit(New)?_[0-9a-f]{8}(\.zip)?$' -or $seen.ContainsKey($i.FullName.ToLower())) { continue }
            if ("$($KitRoot)\".ToLower().StartsWith("$($i.FullName -replace '\.zip$', '')\".ToLower())) { continue }
            $seen[$i.FullName.ToLower()] = $true
            $i
        }
    }
}

function Get-LeftoverFiles([string]$dir) {
    foreach ($f in @(Get-FilesSafe @($dir))) { $rel = $f.FullName.Substring($dir.Length).TrimStart('\'); New-Obj @{ Rel = $rel; Path = $f.FullName; Length = $f.Length; Known = (Test-LeftoverFile $rel) } }
}

function Test-SameBytes([string]$a, [string]$b) {
    if ((Get-Item -LiteralPath $a -Force).Length -ne (Get-Item -LiteralPath $b -Force).Length) { return $false }
    return ([Convert]::ToBase64String([IO.File]::ReadAllBytes($a)) -ceq [Convert]::ToBase64String([IO.File]::ReadAllBytes($b)))
}

# USB로 옮기기. 돌려주는 값: USB에 안전하게 있는 파일의 Rel 목록 (여기 없는 것은 지우지 않음)
function Copy-LeftoverToUsb($files) {
    $safe = @{}
    foreach ($f in $files) {
        if ($f.Rel -like '연습\*') { $safe[$f.Rel] = $true; continue }      # 연습 기록은 옮길 필요 없음
        $dst = Join-Path "$DataRoot\" $f.Rel
        if (($f.Rel -eq '설정.txt' -or $f.Rel -like '회사정보\*') -and (Test-Path -LiteralPath $dst)) {
            Write-Host "   $($f.Rel): 내 USB에 이미 있어 USB의 것을 그대로 씁니다." -ForegroundColor DarkGray; $safe[$f.Rel] = $true; continue
        }
        try {
            Initialize-TreeDir (Split-Path -Parent $dst)
            if (-not (Test-Path -LiteralPath $dst)) { Copy-Item -LiteralPath $f.Path -Destination $dst -Force -ErrorAction Stop }
            elseif ($LeftoverLines -contains $f.Rel) {
                $have = @{}; $old = @(Get-Content -LiteralPath $dst -Encoding UTF8); foreach ($l in $old) { $have[[string]$l] = $true }
                $add = @(Get-Content -LiteralPath $f.Path -Encoding UTF8 | Where-Object { $_ -and -not $have.ContainsKey([string]$_) })
                if ($add.Count) { Write-Utf8File $dst (((@($old | Where-Object { $_ }) + $add) -join "`r`n") + "`r`n") }
                $safe[$f.Rel] = $true; continue
            }
            if (Test-SameBytes $f.Path $dst) { $safe[$f.Rel] = $true }
        } catch { Write-Host "   복사하지 못했습니다: $($f.Rel) ($($_.Exception.Message))" -ForegroundColor Red }
    }
    return $safe
}

# 빈 폴더만 안쪽부터 지움
function Remove-EmptyDirs([string]$dir) {
    foreach ($s in @(Get-DirItems $dir)) { if ($s -and (Test-PlainDir $s.FullName)) { Remove-EmptyDirs $s.FullName } }
    if (-not @(Get-ChildItem -LiteralPath $dir -Force).Count) { Remove-Item -LiteralPath $dir -Force }
}

function Close-Kit { exit }

function Invoke-Leftover {
    Write-Host ''
    Write-Host ' ===== 이 PC에 남은 기록 정리 =====' -ForegroundColor White
    Write-Host '  한 줄 명령어로 실행하면 이 PC 바탕화면에 보고서와 기록이 남습니다. 그것만 찾아서 지웁니다.' -ForegroundColor DarkGray
    $kits = @(Get-LeftoverKits); $dirs = @(Get-LeftoverDirs)
    if (-not ($kits.Count + $dirs.Count)) { Write-Host '  이 PC에 남은 기록이 없습니다.' -ForegroundColor Green; Show-LeftoverNote; return }
    if (Test-MyPc) { Write-Host '  [주의] 등록한 내 PC입니다. 내가 모아 둔 기록일 수 있으니 확인하고 지우세요.' -ForegroundColor Yellow }
    $closed = $false

    foreach ($dir in $dirs) {
        $files = @(Get-LeftoverFiles $dir); $known = @($files | Where-Object { $_.Known }); $other = @($files | Where-Object { -not $_.Known })
        $here = ($dir.ToLower() -eq $DataRoot.ToLower())
        $size = 0; foreach ($f in $known) { $size += $f.Length }
        Write-Host ''
        Write-Host "  ▶ $dir$(if ($here) { '  (지금 쓰고 있는 기록)' })" -ForegroundColor Cyan
        foreach ($g in @($known | Group-Object { $_.Rel.Split('\')[0] } | Sort-Object Name)) { Write-Host "     $($g.Name): $($g.Count)개" }
        Write-Host "     이 프로그램이 만든 파일 $($known.Count)개 ($(Format-Size $size))"
        if ($other.Count) {
            Write-Host "     모르는 파일 $($other.Count)개는 지우지 않습니다" -ForegroundColor Yellow
            foreach ($o in ($other | Select-Object -First 5)) { Write-Host "      - $($o.Rel)" -ForegroundColor DarkGray }
        }
        if (-not $known.Count) { if (-not $files.Count) { Remove-EmptyDirs $dir; Write-Host '     빈 폴더라 지웠습니다.' -ForegroundColor Green }; continue }

        $del = $known
        if ($here) {
            Write-Host '     필요한 보고서는 먼저 USB나 메일로 옮기세요. 지우면 프로그램도 같이 끝납니다.' -ForegroundColor Yellow
        } elseif (Test-Yes (Read-Host "     먼저 내 기록($DataRoot)으로 복사할까요? 권장 (Y/N)")) {
            $safe = Copy-LeftoverToUsb $known
            $del = @($known | Where-Object { $safe.ContainsKey($_.Rel) })
            Write-Host "     확인된 파일 $($del.Count)개" -ForegroundColor Green
            if ($del.Count -lt $known.Count) { Write-Host "     내용이 다르거나 복사하지 못한 $($known.Count - $del.Count)개는 지우지 않고 남깁니다." -ForegroundColor Yellow }
        }
        if (-not $del.Count) { continue }
        $a = ([string](Read-Host "     파일 $($del.Count)개를 지웁니다. 휴지통에도 남지 않아 되돌릴 수 없습니다. 지우려면 '지우기'라고 입력하세요 (엔터 = 취소)")).Trim()
        if ($a -ne '지우기') { Write-Host '     지우지 않았습니다.'; continue }
        $fail = 0
        foreach ($f in $del) { try { Remove-Item -LiteralPath $f.Path -Force -ErrorAction Stop } catch { $fail++; Write-Host "     지우지 못했습니다: $($f.Rel)" -ForegroundColor Red } }
        try { Remove-EmptyDirs $dir } catch { }
        Write-Host "     [완료] $($del.Count - $fail)개를 지웠습니다.$(if (Test-Path -LiteralPath $dir) { ' 남은 파일이 있어 폴더는 그대로 있습니다.' })" -ForegroundColor Green
        if ($here) { $closed = $true }
    }

    if ($kits.Count) {
        Write-Host ''
        Write-Host "  임시 폴더에 남은 프로그램 파일 $($kits.Count)개 (고객 정보 없음)" -ForegroundColor Cyan
        foreach ($k in $kits) { Write-Host "     $($k.FullName)" }
        if (Test-Yes (Read-Host '     지울까요? (Y/N)')) {
            foreach ($k in $kits) { try { Remove-Item -LiteralPath $k.FullName -Recurse -Force -ErrorAction Stop; Write-Host "     지웠습니다: $($k.Name)" -ForegroundColor Green } catch { Write-Host "     지우지 못했습니다: $($k.Name)" -ForegroundColor Red } }
        }
    }
    Show-LeftoverNote
    if ($closed) { [void](Read-Host '  기록을 지웠으므로 프로그램을 끝냅니다. 엔터를 누르세요'); Close-Kit }
}

function Show-LeftoverNote {
    Write-Host ''
    Write-Host '  남겨 두는 것: 최적화와 시작 프로그램을 되돌릴 때 쓰는 원래 값(3-6, 2-2). 고객 정보는 없습니다.' -ForegroundColor DarkGray
    Write-Host '  USB에 저장한 기록은 이 메뉴에서 지우지 않습니다.' -ForegroundColor DarkGray
}
