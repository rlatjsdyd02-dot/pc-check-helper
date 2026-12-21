#requires -version 5.1
<#
  USB 만들기 / 업데이트
  - GitHub에서 최신 버전을 받아 USB에 복사합니다. 인터넷이 안 되면 이 폴더의 파일을 복사합니다.
  - USB에 있는 "보고서", "기록" 폴더는 건드리지 않습니다.
#>
$ErrorActionPreference = 'Stop'
$Repo   = 'rlatjsdyd02-dot/pc-check-helper'
$Branch = 'main'
$LocalRoot = Split-Path $PSScriptRoot -Parent
$CopyItems = @('시작.bat', '사용법.txt', 'tools')

function Get-UsbDrives {
    $letters = New-Object System.Collections.Generic.HashSet[string]
    Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=2' -ErrorAction SilentlyContinue | ForEach-Object { [void]$letters.Add($_.DeviceID) }
    try {
        Get-Disk -ErrorAction Stop | Where-Object { $_.BusType -eq 'USB' } | Get-Partition -ErrorAction SilentlyContinue |
            Where-Object { $_.DriveLetter } | ForEach-Object { [void]$letters.Add("$($_.DriveLetter):") }
    } catch { }
    foreach ($l in $letters) {
        $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$l'" -ErrorAction SilentlyContinue
        if ($d -and $d.Size) {
            [pscustomobject]@{ Drive = $l; Label = $d.VolumeName; Size = $d.Size; Free = $d.FreeSpace }
        }
    }
}

function Format-GB($b) { '{0:N1} GB' -f ($b / 1GB) }

Clear-Host
Write-Host '=============================================' -ForegroundColor DarkCyan
Write-Host '      PC 점검 도우미 - USB 만들기 / 업데이트' -ForegroundColor White
Write-Host '=============================================' -ForegroundColor DarkCyan
Write-Host ''

$drives = @(Get-UsbDrives | Sort-Object Drive)
if ($drives.Count -eq 0) {
    Write-Host ' USB를 찾지 못했습니다. USB를 꽂고 다시 실행하세요.' -ForegroundColor Red
    Read-Host ' 엔터를 누르면 닫힙니다' | Out-Null
    return
}
for ($i = 0; $i -lt $drives.Count; $i++) {
    $d = $drives[$i]
    $name = if ($d.Label) { $d.Label } else { '(이름 없음)' }
    $has = if (Test-Path -LiteralPath "$($d.Drive)\tools\PcKit.ps1") { '  ← 이미 설치됨 (업데이트)' } else { '' }
    Write-Host ("  {0}. {1} {2}  (전체 {3}, 남은 공간 {4}){5}" -f ($i + 1), $d.Drive, $name, (Format-GB $d.Size), (Format-GB $d.Free), $has)
}
Write-Host ''
$pick = Read-Host ' USB 번호를 고르세요 (엔터 = 취소)'
if (-not $pick -or $pick -notmatch '^\d+$' -or [int]$pick -lt 1 -or [int]$pick -gt $drives.Count) { Write-Host ' 취소했습니다.'; return }
$target = $drives[[int]$pick - 1].Drive + '\'

# 다른 용도의 "tools" 폴더가 있으면 덮어쓰지 않도록 확인
if ((Test-Path -LiteralPath "$target\tools") -and -not (Test-Path -LiteralPath "$target\tools\PcKit.ps1")) {
    Write-Host " $target 에 다른 'tools' 폴더가 있습니다. 덮어쓰면 그 안의 파일이 섞일 수 있습니다." -ForegroundColor Yellow
    if ((Read-Host ' 그래도 계속할까요? (Y/N)') -notmatch '^\s*[Yyㅛ]') { Write-Host ' 취소했습니다.'; return }
}

# 원본 준비: GitHub 최신 버전 → 실패하면 이 폴더
$source = $LocalRoot
$tmp = $null
if ($Repo -notlike '*rlatjsdyd02-dot/pc-check-helper*') {
    try {
        Write-Host ' GitHub에서 최신 버전을 받는 중...' -ForegroundColor Cyan
        $tmp = Join-Path $env:TEMP ('PcKitUsb_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        $ProgressPreference = 'SilentlyContinue'
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/$Repo/archive/refs/heads/$Branch.zip" -OutFile "$tmp.zip"
        Expand-Archive -LiteralPath "$tmp.zip" -DestinationPath $tmp -Force
        $source = (Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1).FullName
        Write-Host ' 최신 버전을 받았습니다.' -ForegroundColor Green
    } catch {
        Write-Host " GitHub에서 받지 못해 이 PC의 파일로 만듭니다. ($($_.Exception.Message))" -ForegroundColor Yellow
        $source = $LocalRoot
    }
}

try {
    Write-Host " $target 에 복사하는 중..." -ForegroundColor Cyan
    if (Test-Path -LiteralPath "$target\tools\PcKit.ps1") { Remove-Item -LiteralPath "$target\tools" -Recurse -Force }
    foreach ($item in $CopyItems) {
        $src = Join-Path $source $item
        if (-not (Test-Path -LiteralPath $src)) { throw "원본에 '$item'이 없습니다: $src" }
        Copy-Item -LiteralPath $src -Destination $target -Recurse -Force
    }
    $ver = (Select-String -LiteralPath (Join-Path $target 'tools\PcKit.ps1') -Pattern "KitVersion\s*=\s*'([^']+)'" | Select-Object -First 1).Matches[0].Groups[1].Value
    Write-Host ''
    Write-Host " 완료: $target 에 PC 점검 도우미 v$ver 를 넣었습니다." -ForegroundColor Green
    Write-Host ' 고객 PC에서는 USB의 "시작.bat"을 더블클릭하면 됩니다.'
} catch {
    Write-Host " 실패: $($_.Exception.Message)" -ForegroundColor Red
} finally {
    if ($tmp) {
        Remove-Item -LiteralPath "$tmp.zip" -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Write-Host ''
Read-Host ' 엔터를 누르면 닫힙니다' | Out-Null
