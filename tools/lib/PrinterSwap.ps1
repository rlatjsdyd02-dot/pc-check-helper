# 프린터 교체 도우미 (4-17): 헌 프린터의 설정을 적어 두고 → 새 프린터 설치 → 설정 옮기기 → 확인.
# 적어 둔 내용은 PC마다 저장되므로, 새 프린터가 나중에 오거나 PC를 다시 시작해도 이어서 할 수 있습니다.
# 헌 프린터를 지우지는 않습니다 (4-12에서 따로).

function Get-SwapPath { Join-Path $LogDir "프린터교체_$(Get-MachineId).txt" }

function Save-OldPrinter([string]$name) {
    $p = Get-PrinterWmi $name
    if (-not $p) { Write-Host "  '$name' 프린터를 찾지 못했습니다." -ForegroundColor Red; return $null }
    Write-Host '  헌 프린터의 설정을 읽는 중...' -ForegroundColor DarkGray
    $ip = [string](Get-PrinterIp $name)
    if (-not $ip) { $ip = [string](Get-WsdPrinterIp ([string]$p.PortName)) }
    $snmp = if ($ip) { Get-PrinterSnmpInfo $ip } else { $null }
    $pf = Get-PrinterPrefs $name
    $o = New-Obj @{
        Name = $name; Model = $(if ($snmp) { [string]$snmp.Model } else { '' }); Serial = $(if ($snmp) { [string]$snmp.Serial } else { '' })
        Pages = $(if ($snmp -and $null -ne $snmp.Pages) { [string][long]$snmp.Pages } else { '' })
        Driver = [string]$p.DriverName; Port = [string]$p.PortName; Ip = $ip; Duplex = $pf.Duplex; Color = $pf.Color; Paper = $pf.Paper
        IsDefault = [string][bool]$p.Default; Share = $(if ($p.Shared) { [string]$p.ShareName } else { '' }); Company = (Get-CurrentCompany); Memo = ''; Done = ''; Saved = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    }
    Show-OldPrinter $o
    if (-not (Format-PrinterPrefs $o)) { Write-Host '  이 Windows나 드라이버에서는 양면·컬러·용지 설정을 읽을 수 없습니다. 프린터 속성에서 보고 아래에 적으세요.' -ForegroundColor Yellow }
    $o.Memo = ([string](Read-Host '  따로 적어 둘 것 (급지함, 부서 코드, 워터마크 등 / 엔터 = 없음)')).Trim()
    Initialize-Dir $LogDir
    Save-KeyValueFile (Get-SwapPath) $o
    Write-Host '  적어 두었습니다. 헌 프린터를 치워도 됩니다.' -ForegroundColor Green
    return $o
}

function Show-OldPrinter($o) {
    Write-Host "  헌 프린터: $($o.Name)" -ForegroundColor White
    if ($o.Model) { Write-Host "     모델 $($o.Model)   시리얼 $($o.Serial)$(if ($o.Pages) { "   총 $('{0:N0}' -f [long]$o.Pages)장" })" }
    Write-Host "     연결 $($o.Port)$(if ($o.Ip) { " ($($o.Ip))" })   드라이버 $($o.Driver)"
    $t = Format-PrinterPrefs $o
    Write-Host "     인쇄 설정 $(if ($t) { $t } else { '(읽지 못함)' })   기본 프린터 $(if ([string]$o.IsDefault -eq 'True') { '예' } else { '아니요' })$(if ($o.Share) { "   공유 이름 $($o.Share)" })"
    if ($o.Memo) { Write-Host "     적어 둔 것: $($o.Memo)" -ForegroundColor Yellow }
}

# 헌 프린터와 새 프린터의 설정 비교 (헌 프린터에서 읽지 못한 칸은 뺌)
function Compare-SwapSettings($old, [string]$name) {
    $pf = Get-PrinterPrefs $name; $p = Get-PrinterWmi $name
    foreach ($d in @(@('Duplex', '양면'), @('Color', '컬러/흑백'), @('Paper', '용지'))) {
        $k = $d[0]; $v = [string]$old.$k; $n = [string]$pf[$k]
        if (-not $v) { continue }
        $a = @{ Duplex = ''; Color = ''; Paper = '' }; $b = @{ Duplex = ''; Color = ''; Paper = '' }; $a[$k] = $v; $b[$k] = $n
        New-Obj @{ Key = $k; Title = $d[1]; Old = (Format-PrinterPrefs $a); New = $(if ($n) { Format-PrinterPrefs $b } else { '(읽지 못함)' }); Value = $v; Same = ($v -eq $n) }
    }
    if ([string]$old.IsDefault -eq 'True') { New-Obj @{ Key = 'IsDefault'; Title = '기본 프린터'; Old = '예'; New = $(if ($p.Default) { '예' } else { '아니요' }); Value = 'True'; Same = [bool]$p.Default } }
}

function Write-SwapRows($rows) {
    foreach ($r in @($rows)) { Write-Host "     [$(if ($r.Same) { '같음' } else { '다름' })] $($r.Title): 헌 것 $($r.Old) / 새 것 $($r.New)" -ForegroundColor $(if ($r.Same) { 'Green' } else { 'Yellow' }) }
}

# 하나씩 맞춥니다 (한 가지가 안 되는 기종이어도 나머지는 되도록)
function Copy-SwapSettings($rows, [string]$name) {
    foreach ($r in @($rows | Where-Object { -not $_.Same })) {
        if ($r.Key -eq 'IsDefault') {
            try {
                $x = (Get-PrinterWmi $name).SetDefaultPrinter()
                if ($x -and $x.ReturnValue -ne 0) { throw "오류 코드 $($x.ReturnValue)" }
                Write-Host '    기본 프린터로 지정했습니다.' -ForegroundColor Green; Write-WorkLog "기본 프린터 지정: $name"
            } catch { Write-Host "    기본 프린터 지정 실패: $($_.Exception.Message)" -ForegroundColor Yellow }
            continue
        }
        $one = @{ Duplex = ''; Color = ''; Paper = '' }; $one[$r.Key] = $r.Value
        Set-PrinterPrefs $name (New-Obj $one)
    }
}

function Invoke-PrinterSwap {
    Write-Host ''
    Write-Host ' ===== 프린터 교체 도우미 =====' -ForegroundColor White
    Write-Host '  헌 프린터 적어 두기 → 새 프린터 설치 → 설정 옮기기 → 확인 순서입니다. 헌 프린터를 떼기 전에 시작하세요.' -ForegroundColor DarkGray

    # 1. 헌 프린터
    Write-Host ''; Write-Host ' [1/4] 헌 프린터' -ForegroundColor Cyan
    $old = Read-KeyValueFile (Get-SwapPath)
    if ($old -and $old.Done) { $old = $null }
    if ($old) {
        Write-Host "  $($old.Saved)에 적어 둔 것이 있습니다." -ForegroundColor Green
        Show-OldPrinter $old
        if (([string](Read-Host '  엔터 = 이어서 하기, N = 헌 프린터를 새로 고르기')).Trim() -match '^[Nnㅜ]$') { $old = $null }
    }
    if (-not $old) {
        $n = Select-InstalledPrinter '  바꿀 헌 프린터 번호 (엔터 = 취소)'
        if (-not $n) { Write-Host '  취소했습니다.'; return }
        $old = @(Save-OldPrinter $n | Where-Object { $_ })[-1]
        if (-not $old) { return }
    }

    # 2. 새 프린터
    Write-Host ''; Write-Host ' [2/4] 새 프린터' -ForegroundColor Cyan
    if ($old.Ip) { Write-Host "  새 프린터에 헌 프린터의 IP($($old.Ip))를 그대로 주면 다른 PC는 주소를 바꾸지 않아도 됩니다. 기종이 다르면 다른 PC에도 새 드라이버가 필요합니다." -ForegroundColor DarkGray }
    Write-Host '   1. 이미 설치했습니다 (목록에서 고르기)'
    Write-Host '   2. 지금 설치합니다 (설치 마법사 4-4)'
    $a = ([string](Read-Host '  번호 (엔터 = 나중에. 다시 4-17을 하면 이어집니다)')).Trim()
    if ($a -eq '2') { Invoke-PrinterInstall | Out-Host }
    elseif ($a -ne '1') { Write-Host '  헌 프린터의 설정은 적어 두었습니다. 새 프린터를 설치한 뒤 다시 4-17을 하세요.'; return }
    Write-Host '  새 프린터를 고르세요.' -ForegroundColor White
    $new = Select-InstalledPrinter '  새 프린터 번호 (엔터 = 나중에)'
    if (-not $new) { Write-Host '  여기까지 저장했습니다. 다시 4-17을 하면 이어집니다.'; return }
    if ($new -eq $old.Name) {
        $np = Get-PrinterWmi $new
        if ([string]$np.DriverName -eq [string]$old.Driver) { Write-Host '  헌 프린터와 같은 프린터입니다. 새 프린터를 설치한 뒤 다시 고르세요.' -ForegroundColor Yellow; return }
    }

    # 3. 설정 옮기기
    Write-Host ''; Write-Host ' [3/4] 설정 옮기기' -ForegroundColor Cyan
    $rows = @(Compare-SwapSettings $old $new)
    Write-SwapRows $rows
    $diff = @($rows | Where-Object { -not $_.Same })
    if (-not $rows.Count) { Write-Host '  자동으로 옮길 수 있는 설정이 없습니다. 적어 둔 내용을 보고 직접 맞추세요.' -ForegroundColor Yellow }
    elseif (-not $diff.Count) { Write-Host '  이미 헌 프린터와 같습니다.' -ForegroundColor Green }
    elseif (-not (Test-Admin)) { Write-Host '  관리자 권한이 없어 옮길 수 없습니다. 다시 실행해서 권한을 허용하세요.' -ForegroundColor Red }
    elseif (Test-Yes (Read-Host "  다른 설정 $($diff.Count)개를 새 프린터('$new')에 맞출까요? (Y/N)")) {
        Copy-SwapSettings $diff $new
        # 4. 다시 읽어서 확인
        Write-Host ''; Write-Host ' [4/4] 확인' -ForegroundColor Cyan
        $rows = @(Compare-SwapSettings $old $new)
        Write-SwapRows $rows
        $diff = @($rows | Where-Object { -not $_.Same })
        if ($diff.Count) { Write-Host '  맞추지 못한 것은 새 프린터에 없는 기능일 수 있습니다. 프린터 속성(4-9)에서 확인하세요.' -ForegroundColor Yellow }
        else { Write-Host '  모두 헌 프린터와 같게 맞췄습니다.' -ForegroundColor Green }
    } else { Write-Host '  설정은 바꾸지 않았습니다.' }

    Write-Host ''
    Write-Host '  자동으로 옮겨지지 않는 것 (직접 확인)' -ForegroundColor White
    if ($old.Share) { Write-Host "   - 헌 프린터는 '$($old.Share)' 이름으로 공유 중이었습니다. 다른 PC도 쓰면 4-11에서 새 프린터를 공유하세요." -ForegroundColor Yellow }
    if ($old.Memo) { Write-Host "   - 적어 둔 것: $($old.Memo)" -ForegroundColor Yellow }
    Write-Host '   - 복합기 안의 주소록, 스캔 보낼 곳(4-10), 부서 코드, 팩스 번호'
    Write-Host '   - 다른 PC의 프린터 (4-5로 같은 설정을 설치할 수 있음)'
    Write-Host '   - 헌 프린터의 남은 토너·잉크 반납이나 폐기'

    $test = '안 함'
    if (Test-Yes (Read-Host '  새 프린터로 테스트 페이지를 인쇄할까요? (Y/N)')) { $test = if (@(Send-PrinterTestPage $new)[-1]) { '완료' } else { '확인 필요' } }
    Write-WorkLog "프린터 교체: $($old.Name) → $new"
    if (Test-Yes (Read-Host '  새 프린터의 설치 기록 카드를 만들까요? (Y/N)')) {
        [void](New-InstallCard $new $test "프린터 교체. 헌 프린터: $($old.Name) $($old.Model) 시리얼 $($old.Serial)$(if ($old.Pages) { " 총 $($old.Pages)장" })")
    }
    $old.Done = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    Save-KeyValueFile (Get-SwapPath) $old
    Write-Host '  교체를 마쳤습니다. 헌 프린터를 목록에서 지우려면 4-12를 쓰세요 (여기서는 지우지 않습니다).' -ForegroundColor Green
}
