# 회사 정보(고객 문서 위에 들어가는 이름·로고·연락처)와 프린터 사용 안내문 (PowerShell 2.0 호환)
# 회사 정보는 USB의 "회사정보" 폴더에만 저장하고, 기록 백업(9-2)에 포함됩니다.

# ---------------------------------------------------------------- 회사 정보
function Get-CompanyDir { Join-Path $DataRoot '회사정보' }
function Get-CompanyInfo {
    $i = Read-KeyValueFile (Join-Path (Get-CompanyDir) '회사정보.txt')
    if (-not $i -or -not ("$($i.Name)$($i.Phone)")) { return $null }
    return $i
}

# 로고를 문서에 맞는 크기(최대 480x140)로 줄여 PNG로 저장
function Save-CompanyLogo([string]$from) {
    Add-Type -AssemblyName System.Drawing
    if ((Get-Item -LiteralPath $from).Length -gt 30MB) { throw '파일이 너무 큽니다 (30MB까지)' }
    $img = $null; $bmp = $null; $g = $null
    try {
        try { $img = [Drawing.Image]::FromFile($from) } catch { throw '그림 파일이 아니거나 읽을 수 없습니다 (PNG, JPG, BMP, GIF만 됨)' }
        $k = [math]::Min([double]1, [math]::Min([double](480 / $img.Width), [double](140 / $img.Height)))
        $w = [math]::Max(1, [int]($img.Width * $k)); $h = [math]::Max(1, [int]($img.Height * $k))
        $bmp = New-Object Drawing.Bitmap $w, $h
        $g = [Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.DrawImage($img, 0, 0, $w, $h)
        Initialize-Dir (Get-CompanyDir)
        $ms = New-Object IO.MemoryStream
        $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
        if ($img) { $img.Dispose(); $img = $null }      # 저장된 로고를 다시 고른 경우 파일을 놓아줌
        [IO.File]::WriteAllBytes((Join-Path (Get-CompanyDir) '로고.png'), $ms.ToArray())
        $ms.Dispose()
    } finally { if ($g) { $g.Dispose() }; if ($bmp) { $bmp.Dispose() }; if ($img) { $img.Dispose() } }
}

function Get-LogoTag {
    $p = Join-Path (Get-CompanyDir) '로고.png'
    if (-not (Test-Path -LiteralPath $p)) { return '' }
    try { return "<img alt='' style='max-height:56px;max-width:220px' src='data:image/png;base64,$([Convert]::ToBase64String([IO.File]::ReadAllBytes($p)))'>" } catch { return '' }
}

# 고객 문서 맨 위 한 줄. 입력한 정보가 없으면 아무것도 넣지 않습니다.
function Get-CompanyHeader {
    $i = Get-CompanyInfo
    if (-not $i) { return '' }
    $line = @(); if ($i.Phone) { $line += "전화 $(Enc $i.Phone)" }; if ($i.Hours) { $line += (Enc $i.Hours) }; if ($i.Email) { $line += (Enc $i.Email) }
    $logo = Get-LogoTag
    $left = if ($logo) { "<td style='border:none;width:1%;padding:0 14px 0 0;vertical-align:middle'>$logo</td>" } else { '' }
    return "<table style='margin-bottom:14px;border-bottom:1px solid #ccc'><tr>$left<td style='border:none;padding:0 0 8px;vertical-align:middle'><b style='font-size:17px'>$(Enc $i.Name)</b><br><span style='color:#555'>$($line -join ' · ')</span></td></tr></table>"
}

function Set-CompanyInfo {
    $old = Read-KeyValueFile (Join-Path (Get-CompanyDir) '회사정보.txt')
    if (-not $old) { $old = New-Obj @{ Name = ''; Phone = ''; Hours = ''; Email = '' } }
    function AskCo($label, $current) {
        $v = ([string](Read-Host "  $label$(if ($current) { " (엔터 = $current)" })")).Trim()
        if (-not $v) { return [string]$current }
        if ($v -eq '-') { return '' }
        return $v
    }
    Write-Host ''
    Write-Host ' ===== 회사 정보 =====' -ForegroundColor White
    Write-Host '  한 번 넣어 두면 작업 확인서, 쉬운 결과지, 프린터 사용 안내문에 자동으로 들어갑니다.' -ForegroundColor DarkGray
    Write-Host '  모르는 칸은 엔터, 지우려면 - 를 입력하세요. 로고와 연락처를 써도 되는지는 회사에 확인하세요.' -ForegroundColor DarkGray
    $n = AskCo '회사 이름' $old.Name
    $p = AskCo '고객이 전화할 번호' $old.Phone
    $h = AskCo '전화 받는 시간 (예: 평일 9시~18시)' $old.Hours
    $m = AskCo '이메일' $old.Email
    Initialize-Dir (Get-CompanyDir)
    Save-KeyValueFile (Join-Path (Get-CompanyDir) '회사정보.txt') (New-Obj @{ Name = $n; Phone = $p; Hours = $h; Email = $m })
    $logo = Join-Path (Get-CompanyDir) '로고.png'
    $has = Test-Path -LiteralPath $logo
    $f = ([string](Read-Host "  로고 그림 파일을 이 창으로 끌어다 놓고 엔터 ($(if ($has) { '엔터 = 지금 로고 그대로, - = 로고 빼기' } else { '엔터 = 로고 없음' }))")).Trim().Trim('"', "'").Trim()
    if ($f -eq '-') { if ($has) { [IO.File]::Delete($logo); Write-Host '  로고를 뺐습니다.' } }
    elseif ($f) {
        if (-not (Test-Path -LiteralPath $f)) { Write-Host '  로고 파일을 찾지 못했습니다. 나머지는 저장했습니다.' -ForegroundColor Yellow }
        else { try { Save-CompanyLogo $f; Write-Host '  로고를 저장했습니다.' -ForegroundColor Green } catch { Write-Host "  로고를 넣지 못했습니다: $($_.Exception.Message)" -ForegroundColor Yellow } }
    }
    Write-Host '  저장했습니다.' -ForegroundColor Green
    if (-not $n -and -not $p) { Write-Host '  이름과 전화번호가 모두 비어 있어 문서에는 들어가지 않습니다.' -ForegroundColor Yellow }
}

# ---------------------------------------------------------------- 프린터 사용 안내문
# tank = 잉크를 부어 쓰는 프린터, ink = 잉크 카트리지, laser = 레이저(토너), '' = 모름
function Get-PrinterKind([string]$model, $supplies = $null) {
    $s = (@($supplies | Where-Object { $_ } | ForEach-Object { $_.Name }) -join ' ')
    if ($s -match 'Ink Tank|Ink Bottle|잉크 ?탱크') { return 'tank' }
    if ($s -match 'Toner|토너|Drum|드럼|Fuser') { return 'laser' }
    if ($model -match 'Smart Tank|Ink ?Tank|EcoTank|MegaTank|\bDCP-T\d|\bMFC-T\d|Canon G\d{4}|EPSON (L|ET-)\d{3,5}') { return 'tank' }
    if ($model -match 'Laser|\bHL-L?\d|\b(MFC|DCP)-[L\d]|\bSL-[A-Z]|\bLBP|ECOSYS|Phaser|bizhub|imageRUNNER|ApeosPort|DocuCentre|DocuPrint|\bIM C?\d|\bMP C?\d') { return 'laser' }
    if ($model -match 'OfficeJet|DeskJet|ENVY|PIXMA|Canon (TS|TR|MG|MX|E)\d|\b(MFC|DCP)-J|Expression|WorkForce') { return 'ink' }
    if ($s -match '\bInk\b|잉크') { return 'ink' }
    return ''
}
$GuideKinds = @('tank', 'ink', 'laser')
$GuideKindText = @{ tank = '잉크를 부어 쓰는 프린터 (무한잉크)'; ink = '잉크 카트리지를 갈아 끼우는 프린터'; laser = '레이저 프린터·복합기 (토너)' }

function Get-GuideSections([string]$kind, [bool]$isNet, [string]$supply, [string]$scan) {
    $s = New-Object System.Collections.ArrayList
    function Add-Sec($t, $l, [bool]$num = $true) { [void]$s.Add((New-Obj @{ Title = $t; Lines = @($l); Num = $num })) }
    Add-Sec '종이 넣기' @(
        '종이 묶음을 살짝 펼쳐 서로 붙지 않게 한 뒤, 가지런히 맞춥니다.',
        '표시된 최대 선을 넘지 않게 넣습니다.',
        '양옆의 가이드를 종이에 딱 맞게 밀어 줍니다.',
        '젖거나 구겨진 종이는 쓰지 마세요. 종이가 걸립니다.')
    $sup = if ($supply) { " ($supply)" } else { '' }
    if ($kind -eq 'tank') {
        $l = @('인쇄가 끝난 뒤, 잉크통의 눈금을 봅니다. 아래쪽 선보다 적으면 채웁니다.', '잉크병과 잉크통의 색이 같은지 꼭 확인합니다.', '위쪽 선까지만 천천히 채우고, 뚜껑을 끝까지 닫습니다.', '화면에 "잉크를 채웠습니까?"가 나오면 채운 색만 "예"를 누릅니다.')
        Add-Sec "잉크 채우기$sup" $l
    } elseif ($kind -eq 'ink') {
        $l = @('프린터를 켠 채로 덮개를 열고, 움직임이 멈출 때까지 기다립니다.', '다 쓴 카트리지를 빼고, 새 카트리지의 보호 테이프를 뗍니다.', '금속 부분은 손으로 만지지 말고, 딸깍 소리가 날 때까지 끼웁니다.', '덮개를 닫고 준비가 끝날 때까지 기다립니다.')
        Add-Sec "잉크 바꾸기$sup" $l
    } else {
        $l = @('방금 인쇄했다면 안쪽이 뜨겁습니다. 잠시 식힌 뒤 덮개를 엽니다.', '다 쓴 토너를 빼고, 새 토너의 보호 테이프와 덮개를 떼어 냅니다.', '끝까지 밀어 넣고 덮개를 닫습니다.', '가루가 묻으면 마른 천으로 털고 찬물로 씻습니다. 뜨거운 물은 쓰지 마세요.')
        Add-Sec "토너 바꾸기$sup" $l
    }
    $jam = @('프린터 전원을 끕니다.')
    if ($kind -eq 'laser') { $jam += '안쪽이 뜨거울 수 있으니 잠시 식힌 뒤 덮개를 엽니다.' } else { $jam += '덮개를 열어 종이가 걸린 곳을 찾습니다.' }
    Add-Sec '종이가 걸렸을 때' @($jam + @('두 손으로 종이를 잡고 천천히 당깁니다. 세게 당기면 찢어집니다.', '찢어진 조각이 남지 않았는지 보고, 덮개를 닫고 전원을 켭니다.', '잘 빠지지 않으면 억지로 빼지 말고 연락해 주세요.'))
    $np = @('프린터 화면이나 불빛을 봅니다. 종이나 잉크·토너가 떨어졌을 수 있습니다.', '프린터를 껐다가 10초 뒤에 다시 켭니다.')
    if ($kind -ne 'laser') { $np[0] = '프린터 화면이나 불빛을 봅니다. 종이나 잉크가 떨어졌을 수 있습니다.' } else { $np[0] = '프린터 화면이나 불빛을 봅니다. 종이나 토너가 떨어졌을 수 있습니다.' }
    if ($isNet) { $np += 'PC에서 인터넷이 되는지 봅니다. 안 되면 공유기 전원을 확인합니다.' } else { $np += '프린터와 PC를 잇는 선이 양쪽 모두 꽂혀 있는지 봅니다.' }
    Add-Sec '인쇄가 안 될 때' @($np + @('하던 일을 저장하고 PC를 다시 시작합니다.', '그래도 안 되면 프린터 화면을 사진으로 찍고 연락해 주세요.'))
    if ($scan) { Add-Sec '스캔하기' @($scan) $false }
    $tip = @('인쇄가 안 나올 때 인쇄 버튼을 여러 번 누르지 마세요. 나중에 한꺼번에 나옵니다.')
    if ($kind -eq 'laser') { $tip += '프린터의 바람구멍을 막지 마세요.' }
    else { $tip += '일주일에 한 번은 컬러로 한 장 인쇄해 주세요. 잉크가 굳는 것을 막습니다.'; $tip += '끌 때는 멀티탭이 아니라 프린터의 전원 버튼으로 꺼 주세요.' }
    if ($kind -eq 'tank') { $tip += '프린터를 기울이거나 눕히지 마세요. 잉크가 샐 수 있습니다.' }
    if ($isNet) { $tip += '공유기나 Wi-Fi 비밀번호를 바꾸면 프린터도 다시 연결해야 합니다. 바꾸기 전에 연락해 주세요.' }
    Add-Sec '알아 두면 좋은 것' $tip $false
    return @($s)
}

function New-PrinterGuide([string]$name = '') {
    Write-Host ''
    Write-Host ' ===== 프린터 사용 안내문 =====' -ForegroundColor White
    if (-not $name) { $name = Select-InstalledPrinter '  안내문을 만들 프린터 번호 (엔터 = 취소)' }
    if (-not $name) { Write-Host '  취소했습니다.'; return }
    if (-not (Get-CompanyInfo)) {
        Write-Host '  아직 회사 정보가 없어 연락처 자리가 빈칸으로 나옵니다.' -ForegroundColor Yellow
        if (Test-Yes (Read-Host '  지금 넣을까요? (Y/N)')) { Set-CompanyInfo }
    }
    $p = Get-PrinterWmi $name
    $ip = [string](Get-PrinterIp $name)
    if (-not $ip -and $p) { $ip = [string](Get-WsdPrinterIp ([string]$p.PortName)) }
    $snmp = $null
    if ($ip) { Write-Host '  프린터 정보를 읽는 중...' -ForegroundColor DarkGray; $snmp = Get-PrinterSnmpInfo $ip }
    $model = "$(if ($snmp) { $snmp.Model }) $name $($p.DriverName)"
    $isNet = ([string]$p.PortName -notmatch '^(USB|DOT4|LPT)')

    $guess = Get-PrinterKind $model $(if ($snmp) { $snmp.Supplies } else { $null })
    Write-Host '  프린터 종류' -ForegroundColor White
    for ($i = 0; $i -lt 3; $i++) { Write-Host "   $($i + 1). $($GuideKindText[$GuideKinds[$i]])$(if ($GuideKinds[$i] -eq $guess) { '  ← 이것으로 보임' })" }
    $kind = ''
    while (-not $kind) {
        $a = ([string](Read-Host "  번호 (엔터 = $(if ($guess) { '표시된 것' } else { '취소' }))")).Trim()
        if (-not $a) { if (-not $guess) { Write-Host '  취소했습니다.'; return }; $kind = $guess }
        elseif ($a -match '^[1-3]$') { $kind = $GuideKinds[[int]$a - 1] }
        else { Write-Host '  1, 2, 3 가운데 고르세요.' -ForegroundColor Yellow }
    }
    $supply = ([string](Read-Host "  쓰는 $(if ($kind -eq 'laser') { '토너' } else { '잉크' }) 이름이나 번호 (엔터 = 넣지 않음)")).Trim()
    $scan = ''
    if (Test-Yes (Read-Host '  스캔도 쓰는 고객인가요? (Y/N)')) {
        $st = Read-ScanState
        $def = if ($st -and $st.Folder) { "스캔한 파일은 PC의 `"$($st.Folder)`" 폴더에 들어옵니다." } else { '' }
        $scan = ([string](Read-Host "  스캔 방법을 한 줄로 적어 주세요 (엔터 = $(if ($def) { $def } else { '넣지 않음' }))")).Trim()
        if (-not $scan) { $scan = $def }
    }
    $memo = ([string](Read-Host '  이 고객에게 따로 알려 줄 말 (엔터 = 없음)')).Trim()

    $co = Get-CompanyInfo; $cust = Get-CustomerInfo
    $cells = @(foreach ($x in @(Get-GuideSections $kind $isNet $supply $scan)) {
        $tag = if ($x.Num) { 'ol' } else { 'ul' }
        "<h2>$(Enc $x.Title)</h2><$tag>" + ((@($x.Lines | ForEach-Object { "<li>$(Enc $_)</li>" })) -join '') + "</$tag>"
    })
    if ($memo) { $cells += "<h2>따로 알려 드려요</h2><p>$(Enc $memo)</p>" }
    # 왼쪽: 종이·잉크·걸림, 오른쪽: 나머지
    $left = $cells[0..2] -join ''; $right = $cells[3..($cells.Count - 1)] -join ''
    $phone = if ($co -and $co.Phone) { Enc $co.Phone } else { '<span class="blank">&nbsp;</span>' }
    $who = @(); if ($co -and $co.Name) { $who += Enc $co.Name }; if ($cust -and $cust.Tech) { $who += "담당 $(Enc $cust.Tech)" }; if ($co -and $co.Hours) { $who += Enc $co.Hours }
    $meta = "$(if ($cust -and $cust.Company) { "$(Enc $cust.Company) · " })$((Get-Date).ToString('yyyy년 M월 d일'))"
    $css = ' body{max-width:860px;font-size:15px;line-height:1.5;word-break:keep-all} h1{font-size:25px} h2{font-size:17px;margin:14px 0 6px;border-bottom:2px solid #1a5fb4} ol,ul{margin:0;padding-left:22px} li{margin:4px 0} p{margin:4px 0}' +
        ' .btn{padding:8px 16px;font-size:14px;margin:8px 0} table.two{font-size:15px} table.two td{border:none;width:50%;padding:0 14px 0 0} table.two td.r{padding:0 0 0 14px}' +
        ' .call{border:2px solid #1a5fb4;padding:12px 16px;margin-top:16px;page-break-inside:avoid} .call b{font-size:24px} .blank{display:inline-block;width:260px;border-bottom:1px solid #333}' +
        ' @page{size:A4;margin:12mm} @media print{body{padding:0;font-size:13.5px} table.two{font-size:13.5px}}'
    $html = "<!DOCTYPE html><html lang='ko'><head><meta http-equiv='Content-Type' content='text/html; charset=utf-8'><title>프린터 사용 안내 - $(Enc $name)</title><style>$(Get-ReportCss)$css</style></head><body>" +
        "<div class='noprint'><button class='btn' onclick='window.print()'>인쇄 / PDF로 저장</button></div>$(Get-CompanyHeader)<h1>프린터 사용 안내</h1><div class='meta'><b>$(Enc $name)</b> · $meta</div>" +
        "<table class='two'><tr><td>$left</td><td class='r'>$right</td></tr></table>" +
        "<div class='call'>문의 전화 <b>$phone</b><br>$($who -join ' · ')</div><p class='note'>모양과 순서는 프린터마다 조금 다를 수 있습니다. 자세한 방법은 프린터 설명서를 따라 주세요.</p></body></html>"
    Initialize-Dir $ReportDir
    $path = Join-Path $ReportDir ('사용안내문_{0}_{1}.html' -f (Get-Date).ToString('yyyyMMdd_HHmmss'), (ConvertTo-SafeFileName $name))
    Write-Utf8File $path $html
    Add-VisitDoc $path
    Write-WorkLog "프린터 사용 안내문: $name"
    Write-Host "  저장: $path" -ForegroundColor Green
    Write-Host '  고객에게 드리기 전에, 이 프린터와 다른 설명이 없는지 한 번 읽어 보세요.' -ForegroundColor DarkGray
    if (-not $NoOpen) { Start-Process $path }
}