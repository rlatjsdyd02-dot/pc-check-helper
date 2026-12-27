# 오류 코드 메모장 (4-16): 직접 적은 메모와 미리 넣어 둔 기본 코드를 함께 찾습니다.

# ================================================================ 기본 코드
# 제조사 설명서·지원 페이지에서 확인한 것만 넣습니다. 확인하지 못한 코드는 넣지 마세요.
# 순서: 제조사, 모델, 코드, 찾기 규칙(정규식, 없으면 ''), 뜻, 할 일, 출처
$ErrorBase = @(
    'Canon', 'G6000 등 잉크젯', '1000', '', '뒤쪽 용지함에 종이가 없거나 제대로 넣지 않음', '종이를 넣고 가이드를 종이에 맞춘 뒤 급지구 덮개를 닫고 OK', 'Canon G6000 설명서',
    'Canon', 'G6000 등 잉크젯', '1200', '', '스캐너부(덮개)가 열려 있음', '덮개를 닫고 잠시 기다림. 잉크를 채우는 중에는 닫지 않기', 'Canon G6000 설명서',
    'Canon', 'G6000 등 잉크젯', '1300', '', '뒤쪽 용지함에서 넣은 종이가 걸림', '배출구나 뒤쪽 용지함 가운데 쉬운 쪽에서 두 손으로 천천히 빼기. 안 빠지면 억지로 당기지 말고 전원을 다시 켜기 (저절로 나오기도 함)', 'Canon G6000 설명서',
    'Canon', 'G6000 등 잉크젯', '1303', '', '카세트에서 넣은 종이가 걸림', '배출구·안쪽·카세트 급지구 순서로 보고, 없으면 뒤 덮개를 열어 빼기. 잉크가 새므로 기울이거나 뒤집지 않기', 'Canon G6000 설명서',
    'Canon', 'G6000 등 잉크젯', '1470', '', '프린트 헤드가 제대로 끼워지지 않음', '덮개를 열고 헤드 잠금 덮개와 조인트 버튼을 끝까지 누르기. 헤드의 주황색 라벨과 보호 테이프를 뗐는지 확인', 'Canon G6000 설명서',
    'Canon', 'G6000 등 잉크젯', '1471', '', '프린트 헤드를 인식하지 못함', '인쇄를 멈추고 잉크 밸브를 닫은 뒤 헤드를 뺐다가 다시 끼우기. 금색 단자와 노즐은 만지지 않기', 'Canon G6000 설명서',
    'Canon', 'G6000 등 잉크젯', '1641', '', '잉크가 아래쪽 선까지 줄었을 수 있음', '잉크통을 눈으로 확인하고 채우기. 선 아래로 내려간 채 계속 인쇄하면 잉크를 더 쓰거나 품질이 떨어질 수 있음', 'Canon G6000 설명서',
    'Canon', 'G6000 등 잉크젯', '1700', '', '폐잉크 흡수체가 거의 참', 'OK를 누르면 당분간 인쇄됨. 서비스센터 수리를 미리 예약. 옮길 때 기울이지 않기', 'Canon G6000 설명서',
    'Canon', 'G6000 등 잉크젯', '5100', '', '프린트 헤드가 움직이지 못함', '인쇄를 멈추고 전원을 끈 뒤 보호 테이프·걸린 종이 등 막는 것을 빼기. 투명 필름·흰 벨트·튜브는 만지지 않기. 다시 켜도 나오면 서비스센터', 'Canon G6000 설명서',
    'Canon', 'G6000 등 잉크젯', '5200', '', '프린터 오류 (잉크 부족·헤드 쪽)', '이 순서대로: 잉크 확인·채우기 → 전원 끄고 플러그 뽑기 → 다시 켜기 → 헤드 청소 → 잉크 플러시. 또 나오면 헤드 교체나 서비스센터', 'Canon G6000 설명서',
    'Canon', 'G6000 등 잉크젯', '5B00', '', '폐잉크 흡수체가 다 참', '현장에서 못 고침. 서비스센터 수리. 옮길 때 기울이지 않기', 'Canon 지원 페이지',
    'Canon', 'G6000 등 잉크젯', '6000', '', '프린터 오류', '걸린 종이를 빼고 전원을 끈 뒤 플러그를 뽑았다가 다시 켜기. 또 나오면 서비스센터', 'Canon G6000 설명서',
    'Epson', 'L3260 등 잉크젯', 'E-01', '', '프린터 오류', '안쪽에 걸린 종이나 보호재를 빼고 전원을 껐다 켜기. 또 나오면 서비스센터', 'Epson L3260 설명서',
    'Epson', 'L3260 등 잉크젯', 'W-01', '', '종이 걸림', '종이를 빼고 화면에 표시된 버튼을 누르기. 그래도 남으면 전원을 껐다 켜기', 'Epson L3260 설명서',
    'Epson', 'L3260 등 잉크젯', 'W-11', '', '잉크 패드 수명이 거의 끝남', '버튼을 누르면 당분간 인쇄됨. 서비스센터 교체를 미리 예약', 'Epson L3260 설명서',
    'Epson', 'L3260 등 잉크젯', 'E-11', '', '잉크 패드 수명이 끝남', '사용자가 교체할 수 없는 부품. 서비스센터 교체 (스캔은 쓸 수 있음)', 'Epson L3260 설명서',
    'Brother', '잉크젯', '46', '^(printunable|unabletoprint|machineerror|인쇄불가)?46$', '폐잉크 흡수체가 다 참 (Print Unable 46)', '현장에서 못 고침. 서비스센터 수리', 'Brother 지원 페이지',
    'HP', 'LaserJet', '10.xx', '^10\.', '토너의 메모리 칩을 읽지 못함', '토너를 뺐다가 다시 끼우고 전원을 껐다 켜기. 또 나오면 토너 교체', 'HP 지원 페이지',
    'HP', 'LaserJet', '13.xx', '^13\.', '종이 걸림 (뒤 숫자는 걸린 위치)', '화면에 나온 위치의 덮개를 열어 빼기. 종이가 없는데 계속 나오면 펌웨어 업데이트', 'HP 지원 페이지',
    'HP', 'LaserJet', '49', '^49(\.|$)', '펌웨어와 통신 문제 (49 Service Error). 잘못된 인쇄 작업 때문인 경우가 많음', '연결된 모든 PC의 대기열을 비우고 프린터를 다시 켜기 (4-7). 특정 문서에서만 나는지 확인. 계속되면 펌웨어 업데이트', 'HP 커뮤니티',
    'HP', 'LaserJet', '50.xx', '^50\.', '정착기(퓨저) 오류', '전원을 끄고 10분 뒤 켜기. 또 나오면 식힌 뒤 정착기를 다시 끼우거나 점검. 뜨거우니 주의', 'HP 지원 페이지',
    'HP', 'LaserJet Pro', '79', '^79(\.|$)', '내부 펌웨어 오류 (79 Service Error)', '전원을 끄고 30초 뒤 켜기. 멀티탭 없이 벽 콘센트에 연결. 대기열을 비우고 펌웨어 업데이트', 'HP 지원 페이지',
    'Samsung', '레이저', 'U1-23xx', '^u1-?23', '정착기(퓨저) 온도 오류', '전원을 껐다 켜기. 또 나오면 식힌 뒤 정착기 점검이나 서비스센터. 뜨거우니 주의', 'HP(삼성) 표시 메시지 안내',
    'Kyocera', '복합기 스캔', '1101', '', '스캔 보내기 실패: 받는 PC를 찾지 못함', 'PC 이름(호스트 이름)이나 IP를 확인. PC가 켜져 있고 같은 네트워크인지 확인 (4-10). 메일로 보낼 때는 서버 이름', 'Kyocera 설명서',
    'Kyocera', '복합기 스캔', '1102', '', '스캔 보내기 실패: PC에 로그인하지 못함', '스캔 계정 이름과 비밀번호를 다시 넣기. 도메인 사용자면 도메인 이름도 넣기 (4-10)', 'Kyocera 설명서',
    'Windows', '프린터 공유', '0x0000011b', '^(0x)?0*11b$', '공유 프린터 연결 거부 (2021년 보안 업데이트 뒤 PC 사이의 설정이 다름)', '두 PC 모두 Windows 업데이트를 끝까지 하기. 급하면 공유 대신 프린터 IP로 직접 설치 (4-4). 보안을 낮추는 레지스트리 방법은 권하지 않음', 'Microsoft KB4599464',
    'Windows', '프린터 공유', '0x00000709', '^(0x)?0*709$', '공유 프린터에 연결하지 못함 (Windows 11 22H2부터 연결 방식이 바뀜)', '별명이 아닌 실제 PC 이름으로 연결했는지 확인하고 두 PC를 업데이트. 안 되면 프린터 IP로 직접 설치 (4-4)', 'Microsoft Q&A'
)

function Get-BaseErrors {
    for ($i = 0; $i + 6 -lt $ErrorBase.Count; $i += 7) {
        New-Obj @{ Mine = $false; Date = ''; Maker = $ErrorBase[$i]; Model = $ErrorBase[$i + 1]; Code = $ErrorBase[$i + 2]; Rule = $ErrorBase[$i + 3]; Symptom = $ErrorBase[$i + 4]; Fix = $ErrorBase[$i + 5]; Source = $ErrorBase[$i + 6] }
    }
}

# ================================================================ 내 메모
# 기록\오류코드메모.txt : 적은 날 / 제조사 / 모델 / 코드 / 증상 / 해결 방법 (탭으로 구분)
function Get-ErrorBookPath { Join-Path $LogDir '오류코드메모.txt' }

function Get-MyErrors {
    $p = Get-ErrorBookPath
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    $rows = New-Object System.Collections.ArrayList
    foreach ($l in (Get-Content -LiteralPath $p -Encoding UTF8)) {
        $x = ([string]$l).Split("`t")
        if ($x.Count -lt 6) { continue }
        [void]$rows.Add((New-Obj @{ Mine = $true; Date = $x[0]; Maker = $x[1]; Model = $x[2]; Code = $x[3]; Rule = ''; Symptom = $x[4]; Fix = $x[5]; Source = '' }))
    }
    return @($rows)
}

function Save-MyErrors($rows) {
    Initialize-Dir $LogDir
    $lines = @($rows | Where-Object { $_ } | ForEach-Object { (@($_.Date, $_.Maker, $_.Model, $_.Code, $_.Symptom, $_.Fix) | ForEach-Object { ([string]$_) -replace '[\t\r\n]+', ' ' }) -join "`t" })
    Write-Utf8File (Get-ErrorBookPath) (($lines -join "`r`n") + "`r`n")
}

# 같은 줄인지 (고치기·지우기에서 원래 줄을 찾을 때)
function Test-SameError($a, $b) {
    foreach ($n in 'Date', 'Maker', 'Model', 'Code', 'Symptom', 'Fix') { if ([string]$a.$n -ne [string]$b.$n) { return $false } }
    return $true
}

# ================================================================ 찾기
# "E-05", "e 05", "E05"를 같은 코드로 봅니다.
function Get-ErrorKey([string]$s) { return ($s.ToLower() -replace '[\s\-_.:/()]', '') }

# 정확히 같은 코드 → 내 메모 → 기본 코드 순서
function Find-Errors([string]$query) {
    $raw = $query.Trim().ToLower() -replace '\s', ''
    $key = Get-ErrorKey $query
    if (-not $key) { return @() }
    $terms = @($query.Trim() -split '\s+' | ForEach-Object { Get-ErrorKey $_ } | Where-Object { $_ })
    $hits = New-Object System.Collections.ArrayList
    $n = 0
    foreach ($e in @(@(Get-MyErrors) + @(Get-BaseErrors))) {
        $n++
        $code = Get-ErrorKey $e.Code
        $exact = ($code -and $code -eq $key) -or ($e.Rule -and ($raw -match $e.Rule -or $key -match $e.Rule))
        $ok = $exact
        if (-not $ok) {
            $ok = $true
            $head = Get-ErrorKey "$($e.Maker)|$($e.Model)|$($e.Code)|$($e.Symptom)"
            $fix = Get-ErrorKey $e.Fix
            foreach ($t in $terms) {
                if ($head.Contains($t)) { continue }
                if ($e.Rule -and $t -match $e.Rule) { continue }
                if ($t -notmatch '\d' -and $fix.Contains($t)) { continue }     # 숫자는 해결 방법에서 찾지 않음 (메뉴 번호와 섞임)
                # "HP 13.B2"처럼 점이 있는 코드는 원래 글자로도 확인
                if ($e.Rule -and @($query.Trim().ToLower() -split '\s+' | Where-Object { (Get-ErrorKey $_) -eq $t -and $_ -match $e.Rule }).Count) { continue }
                $ok = $false; break
            }
        }
        if ($ok) { [void]$hits.Add((New-Obj @{ Rank = $(if ($exact) { 0 } else { 10 }) + $(if ($e.Mine) { 0 } else { 1 }); No = $n; Item = $e })) }
    }
    return @($hits | Sort-Object Rank, No | ForEach-Object { $_.Item })
}

# ================================================================ 화면
function Format-ErrorTitle($e) { return ((@($e.Maker, $e.Model, $e.Code) | Where-Object { $_ }) -join ' ') }

function Show-ErrorItem($e) {
    $tag = if ($e.Mine) { '[내 메모]' } else { '[기본]' }
    Write-Host ''
    Write-Host "  $tag $(Format-ErrorTitle $e)" -ForegroundColor $(if ($e.Mine) { 'Green' } else { 'Cyan' })
    if ($e.Symptom) { Write-Host "     뜻·증상: $($e.Symptom)" }
    if ($e.Fix) { Write-Host "     할 일  : $($e.Fix)" -ForegroundColor White }
    if ($e.Mine) { Write-Host "     적은 날: $($e.Date)" -ForegroundColor DarkGray }
    else { Write-Host "     출처: $($e.Source). 모델마다 뜻이 다를 수 있으니 설명서도 확인하세요." -ForegroundColor DarkGray }
}

function Read-ErrorFields($old) {
    $v = @{}
    foreach ($f in @(@('Maker', '제조사 (예: Canon, 삼성)'), @('Model', '모델 (예: G6000)'), @('Code', '오류 코드 (예: E-05, 없으면 엔터)'), @('Symptom', '뜻이나 증상 (예: 정착기 오류)'), @('Fix', '해결 방법 (예: 뒤 덮개를 열고 종이 조각 제거)'))) {
        $cur = [string]$old.($f[0])
        $hint = if ($cur) { " [엔터 = $cur]" } else { '' }
        $a = ([string](Read-Host "  $($f[1])$hint")).Trim()
        $v[$f[0]] = if ($a -eq '-') { '' } elseif ($a) { $a } else { $cur }
    }
    return $v
}

function Add-ErrorMemo([string]$code = '') {
    Write-Host ''
    Write-Host '  새 메모 (다른 고객 PC에서도 보이므로 고객 이름이나 비밀번호는 적지 마세요)' -ForegroundColor White
    $v = Read-ErrorFields (New-Obj @{ Maker = ''; Model = ''; Code = $code; Symptom = ''; Fix = '' })
    if (-not $v.Code -and -not $v.Symptom) { Write-Host '  코드나 증상 가운데 하나는 있어야 합니다. 저장하지 않았습니다.' -ForegroundColor Yellow; return }
    if (-not $v.Fix) { Write-Host '  해결 방법은 비어 있습니다. 나중에 찾아서 고칠 수 있습니다.' -ForegroundColor Yellow }
    $v.Date = (Get-Date).ToString('yyyy-MM-dd')
    Save-MyErrors (@(Get-MyErrors) + @(New-Obj $v))
    Write-Host '  적었습니다.' -ForegroundColor Green
}

function Edit-ErrorMemo($e) {
    $a = ([string](Read-Host '  E = 이 메모 고치기, D = 지우기, 엔터 = 넘어가기')).Trim()
    if ($a -match '^[Eeㄷ]$') {
        Write-Host '  바꿀 칸만 입력하세요. 칸을 비우려면 - 를 입력하세요.' -ForegroundColor DarkGray
        $v = Read-ErrorFields $e
        if (-not $v.Code -and -not $v.Symptom) { Write-Host '  코드나 증상 가운데 하나는 있어야 합니다. 바꾸지 않았습니다.' -ForegroundColor Yellow; return }
        $rows = @(Get-MyErrors)
        foreach ($r in $rows) { if (Test-SameError $r $e) { foreach ($k in $v.Keys) { $r.$k = $v[$k] }; $r.Date = (Get-Date).ToString('yyyy-MM-dd'); break } }
        Save-MyErrors $rows
        Write-Host '  고쳤습니다.' -ForegroundColor Green
    } elseif ($a -match '^[Ddㅇ]$') {
        if (-not (Test-Yes (Read-Host "  '$(Format-ErrorTitle $e)' 메모를 지울까요? 되돌릴 수 없습니다 (Y/N)"))) { Write-Host '  지우지 않았습니다.'; return }
        $gone = $false
        $rows = @(foreach ($r in @(Get-MyErrors)) { if (-not $gone -and (Test-SameError $r $e)) { $gone = $true } else { $r } })
        Save-MyErrors $rows
        Write-Host '  지웠습니다.' -ForegroundColor Green
    }
}

function Show-ErrorHits($hits) {
    $hits = @($hits)
    $e = $null
    if ($hits.Count -le 3) {
        foreach ($h in $hits) { Show-ErrorItem $h }
        $mine = @($hits | Where-Object { $_.Mine })
        if ($mine.Count -eq 1) { $e = $mine[0]; if ($hits.Count -gt 1) { Write-Host ''; Write-Host "  내 메모: $(Format-ErrorTitle $e)" } }
        elseif ($mine.Count -gt 1) { $hits = $mine } else { return }
    }
    if (-not $e) {
        Write-Host ''
        $shown = @($hits | Select-Object -First 30)
        for ($i = 0; $i -lt $shown.Count; $i++) { Write-Host ('  {0,2}. {1} {2}  {3}' -f ($i + 1), $(if ($shown[$i].Mine) { '[내 메모]' } else { '[기본]' }), (Format-ErrorTitle $shown[$i]), $shown[$i].Symptom) }
        if ($hits.Count -gt 30) { Write-Host "  ... 외 $($hits.Count - 30)건. 찾을 말을 더 자세히 넣어 보세요." -ForegroundColor DarkGray }
        $a = ([string](Read-Host '  자세히 볼 번호 (엔터 = 다시 찾기)')).Trim()
        if ($a -notmatch '^\d{1,2}$' -or [int]$a -lt 1 -or [int]$a -gt $shown.Count) { return }
        $e = $shown[[int]$a - 1]
        Show-ErrorItem $e
    }
    if ($e.Mine) { Edit-ErrorMemo $e }
}

function Invoke-ErrorBook {
    Write-Host ''
    Write-Host ' ===== 오류 코드 메모장 =====' -ForegroundColor White
    Write-Host "  내 메모 $(@(Get-MyErrors).Count)건, 기본 코드 $(@(Get-BaseErrors).Count)건" -ForegroundColor DarkGray
    while ($true) {
        Write-Host ''
        Write-Host '  코드·제조사·증상으로 찾기 (예: 5B00, 삼성 U1-2320, 종이 걸림)'
        Write-Host '  N = 새로 적기, L = 내 메모 모두 보기, X = 동료에게 줄 파일로 내보내기, I = 받은 파일 가져오기' -ForegroundColor DarkGray
        $q = ([string](Read-Host '  찾을 말 (엔터 = 끝)')).Trim()
        if (-not $q) { return }
        if ($q -match '^[Nnㅜ]$') { Add-ErrorMemo; continue }
        if ($q -match '^[Xxㅌ]$') { Export-ErrorMemos; continue }
        if ($q -match '^[Iiㅑ]$') { Import-ErrorMemos; continue }
        if ($q -match '^[Llㅣ]$') {
            $all = @(Get-MyErrors | Sort-Object Maker, Model, Code)
            if ($all.Count) { Show-ErrorHits $all } else { Write-Host '  아직 적은 메모가 없습니다. N을 눌러 적어 보세요.' -ForegroundColor Yellow }
            continue
        }
        # 한글 제조사 이름도 찾기
        $q2 = $q
        foreach ($p in @(@('캐논', 'canon'), @('엡손', 'epson'), @('브라더', 'brother'), @('삼성', 'samsung'), @('교세라', 'kyocera'), @('쿄세라', 'kyocera'), @('윈도우', 'windows'), @('윈도', 'windows'))) { $q2 = $q2.Replace($p[0], $p[1]) }
        $hits = @(Find-Errors $q)
        if ($q2 -ne $q) { foreach ($h in @(Find-Errors $q2)) { if (-not @($hits | Where-Object { $_.Mine -eq $h.Mine -and (Test-SameError $_ $h) }).Count) { $hits += $h } } }
        if ($hits.Count) { Show-ErrorHits $hits; continue }
        Write-Host "  '$q'(으)로 찾은 것이 없습니다." -ForegroundColor Yellow
        if (Test-Yes (Read-Host '  해결 방법을 알면 지금 적어 둘까요? (Y/N)')) { Add-ErrorMemo $(if ($q -match '\d') { $q } else { '' }) }
    }
}
