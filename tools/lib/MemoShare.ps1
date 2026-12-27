# 오류 메모 나누기 (4-16의 X, I): 내 오류 메모만 파일로 내보내고, 동료가 보낸 파일을 합칩니다.
# 내보내는 파일에는 제조사·모델·코드·증상·해결 방법만 들어갑니다. 인터넷으로 보내지는 않습니다.

$MemoFileHead = '# PC점검도우미 오류 메모 v1'

# 고객 정보로 보이는 것이 들어 있으면 그 이유 (없으면 '')
function Get-MemoRisk($e, $names) {
    $t = "$($e.Maker) $($e.Model) $($e.Code) $($e.Symptom) $($e.Fix)"
    $why = @()
    if ($t -match '[\w.+-]+@[\w-]+\.\w+') { $why += '이메일 주소' }
    if ($t -match '(^|\D)0\d{1,2}[-. ]?\d{3,4}[-. ]?\d{4}(\D|$)') { $why += '전화번호' }
    if ($t -match '(^|[^\d.])\d{1,3}(\.\d{1,3}){3}($|[^\d.])') { $why += 'IP 주소' }
    if ($t -match '비밀번호|비번|암호|password|\bpw\b') { $why += '비밀번호' }
    $k = Get-CompanyKey $t
    if (@($names | Where-Object { $_ -and $k.Contains($_) }).Count) { $why += '고객사나 담당자 이름' }
    return ($why -join ', ')
}

# 기록에 있는 고객사와 담당자 이름 (두 글자 이상)
function Get-KnownNames {
    $h = @{}
    foreach ($c in @(Get-CompanyIndex)) { $h[$c.CKey] = $true }
    foreach ($v in @(Get-CustomerVisits)) { if ($v.Person) { $h[(Get-CompanyKey $v.Person)] = $true } }
    return @($h.Keys | Where-Object { $_.Length -ge 2 })
}

function Export-ErrorMemos {
    $all = @(Get-MyErrors | Sort-Object Maker, Model, Code)
    if (-not $all.Count) { Write-Host '  내보낼 메모가 없습니다.' -ForegroundColor Yellow; return }
    $names = @(Get-KnownNames)
    $risk = @($all | ForEach-Object { Get-MemoRisk $_ $names })
    $okNo = @()
    Write-Host ''
    for ($i = 0; $i -lt $all.Count; $i++) {
        Write-Host ('  {0,2}. {1}  {2}' -f ($i + 1), (Format-ErrorTitle $all[$i]), $all[$i].Symptom)
        Write-Host "      → $($all[$i].Fix)" -ForegroundColor DarkGray
        if ($risk[$i]) { Write-Host "      [주의] $($risk[$i])이(가) 들어 있는 것 같습니다. 그냥 엔터를 누르면 빼고 내보냅니다." -ForegroundColor Red } else { $okNo += ($i + 1) }
    }
    $a = ([string](Read-Host "  내보낼 번호 (예: 1,3 / 엔터 = [주의]를 뺀 $($okNo.Count)건 / 0 = 취소)")).Trim()
    if ($a -eq '0') { Write-Host '  취소했습니다.'; return }
    $nums = if ($a) { @(Read-Numbers $a $all.Count) } else { $okNo }
    if (-not $nums.Count) { Write-Host '  내보낼 메모가 없습니다.' -ForegroundColor Yellow; return }
    $bad = @($nums | Where-Object { $risk[$_ - 1] })
    if ($bad.Count -and -not (Test-Yes (Read-Host "  $($bad -join ', ')번에 고객 정보가 있을 수 있습니다. 그대로 내보낼까요? (Y/N)"))) { Write-Host '  취소했습니다. 메모를 고친 뒤 다시 하세요.'; return }
    $lines = @($MemoFileHead) + @($nums | ForEach-Object { $e = $all[$_ - 1]; (@($e.Maker, $e.Model, $e.Code, $e.Symptom, $e.Fix) | ForEach-Object { ([string]$_) -replace '[\t\r\n]+', ' ' }) -join "`t" })
    Initialize-Dir $ReportDir
    $path = Join-Path $ReportDir ('오류메모_{0}.txt' -f (Get-Date).ToString('yyyyMMdd_HHmmss'))
    Write-Utf8File $path (($lines -join "`r`n") + "`r`n")
    Write-Host "  $($nums.Count)건을 저장했습니다: $path" -ForegroundColor Green
    Write-Host '  동료에게는 이 파일 하나만 보내세요. 받은 사람은 4-16에서 I로 가져옵니다.' -ForegroundColor DarkGray
}

# 받은 파일 읽기. 형식이 다르면 $null
function Read-MemoFile([string]$path) {
    if ((Get-Item -LiteralPath $path).Length -gt 2MB) { return $null }
    $lines = @(Get-Content -LiteralPath $path -Encoding UTF8)
    if (-not $lines.Count -or ([string]$lines[0]).Trim() -ne $MemoFileHead) { return $null }
    $rows = @(foreach ($l in ($lines | Select-Object -Skip 1)) {
        $x = ([string]$l).Split("`t")
        if ($x.Count -ne 5) { continue }
        $x = @($x | ForEach-Object { Limit-Text (([string]$_) -replace '[\x00-\x1f]', ' ').Trim() 500 })
        if (-not ($x[2] -or $x[3])) { continue }
        New-Obj @{ Mine = $true; Date = (Get-Date).ToString('yyyy-MM-dd'); Maker = [string]$x[0]; Model = [string]$x[1]; Code = [string]$x[2]; Rule = ''; Symptom = [string]$x[3]; Fix = [string]$x[4]; Source = '' }
    })
    return ,$rows
}

function Get-MemoText($e) { return (Get-ErrorKey "$($e.Maker)|$($e.Model)|$($e.Code)|$($e.Symptom)|$($e.Fix)") }

function Import-ErrorMemos {
    $a = ([string](Read-Host '  받은 파일을 이 창에 끌어다 놓고 엔터 (엔터만 = 취소)')).Trim().Trim('"', "'")
    if (-not $a) { Write-Host '  취소했습니다.'; return }
    if (-not (Test-Path -LiteralPath $a) -or (Get-Item -LiteralPath $a).PSIsContainer) { Write-Host '  파일을 찾지 못했습니다.' -ForegroundColor Red; return }
    $rows = Read-MemoFile $a
    if ($null -eq $rows) { Write-Host '  이 프로그램에서 내보낸 오류 메모 파일이 아닙니다.' -ForegroundColor Red; return }
    $mine = @(Get-MyErrors); $have = @{}; foreach ($e in $mine) { $have[(Get-MemoText $e)] = $true }
    $new = @(); $same = 0
    foreach ($e in $rows) { $k = Get-MemoText $e; if ($have.ContainsKey($k)) { $same++ } else { $have[$k] = $true; $new += $e } }
    if (-not $new.Count) { Write-Host "  새로 넣을 메모가 없습니다 (이미 있는 것 ${same}건)." -ForegroundColor Yellow; return }
    Write-Host "  새 메모 $($new.Count)건, 이미 있는 것 ${same}건"
    for ($i = 0; $i -lt $new.Count; $i++) {
        $e = $new[$i]; $dup = ''
        if ($e.Code -and @($mine | Where-Object { (Get-ErrorKey $_.Code) -eq (Get-ErrorKey $e.Code) -and (Get-ErrorKey $_.Maker) -eq (Get-ErrorKey $e.Maker) }).Count) { $dup = '  (같은 코드의 내 메모가 있음. 둘 다 남습니다)' }
        Write-Host ('  {0,2}. {1}  {2}{3}' -f ($i + 1), (Format-ErrorTitle $e), $e.Symptom, $dup)
        Write-Host "      → $($e.Fix)" -ForegroundColor DarkGray
    }
    $a = ([string](Read-Host '  넣을 번호 (예: 1,3 / 엔터 = 모두 / 0 = 취소)')).Trim()
    if ($a -eq '0') { Write-Host '  취소했습니다.'; return }
    $pick = if ($a) { @(Read-Numbers $a $new.Count | ForEach-Object { $new[$_ - 1] }) } else { $new }
    if (-not $pick.Count) { Write-Host '  넣지 않았습니다.'; return }
    Save-MyErrors (@($mine) + @($pick))
    Write-Host "  $($pick.Count)건을 내 메모에 넣었습니다. 맞는 내용인지 확인하고 쓰세요." -ForegroundColor Green
}
