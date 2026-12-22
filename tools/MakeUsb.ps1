#requires -version 2.0
<#
  USB 만들기 / 업데이트
  - GitHub에서 최신 버전을 받아 USB에 복사합니다. 인터넷이 안 되면 이 폴더의 파일을 복사합니다.
  - USB에 있는 "보고서", "기록", "드라이버" 폴더는 건드리지 않습니다.
#>
$ErrorActionPreference = 'Stop'
$KitDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$LocalRoot = Split-Path -Parent $KitDir
. (Join-Path $KitDir 'lib\Compat.ps1')
. (Join-Path $KitDir 'lib\UsbTools.ps1')

function Get-UsbDrives {
    $letters = New-Object System.Collections.ArrayList
    foreach ($d in (Get-Wmi Win32_LogicalDisk 'DriveType=2')) { if (-not ($letters -contains $d.DeviceID)) { [void]$letters.Add($d.DeviceID) } }
    # USB 외장 SSD/HDD는 "로컬 디스크"로 보이므로 연결 방식(USB)으로도 찾습니다.
    foreach ($disk in (Get-Wmi Win32_DiskDrive "InterfaceType='USB'")) {
        $id = ([string]$disk.DeviceID).Replace('\', '\\')
        foreach ($part in @(Get-WmiObject -Query "ASSOCIATORS OF {Win32_DiskDrive.DeviceID='$id'} WHERE AssocClass=Win32_DiskDriveToDiskPartition" -ErrorAction SilentlyContinue)) {
            foreach ($ld in @(Get-WmiObject -Query "ASSOCIATORS OF {Win32_DiskPartition.DeviceID='$($part.DeviceID)'} WHERE AssocClass=Win32_LogicalDiskToPartition" -ErrorAction SilentlyContinue)) {
                if (-not ($letters -contains $ld.DeviceID)) { [void]$letters.Add($ld.DeviceID) }
            }
        }
    }
    foreach ($l in $letters) {
        if ($l -eq $env:SystemDrive) { continue }
        $d = Get-Wmi Win32_LogicalDisk "DeviceID='$l'" | Select-Object -First 1
        if ($d -and $d.Size) { New-Obj @{ Drive = $l; Label = $d.VolumeName; Size = [double]$d.Size; Free = [double]$d.FreeSpace } }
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
    [void](Read-Host ' 엔터를 누르면 닫힙니다')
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
$source = $LocalRoot; $tmp = ''
try {
    Write-Host ' GitHub에서 최신 버전을 받는 중...' -ForegroundColor Cyan
    $n = Get-LatestKit
    $source = $n.Root; $tmp = $n.Tmp
    Write-Host " 최신 버전을 받았습니다 (v$($n.Version))." -ForegroundColor Green
} catch {
    Write-Host " GitHub에서 받지 못해 이 PC의 파일로 만듭니다. ($($_.Exception.Message))" -ForegroundColor Yellow
}

try {
    Write-Host " $target 에 복사하는 중... USB를 빼지 마세요." -ForegroundColor Cyan
    Install-KitFiles $source $target
    Write-Host ''
    Write-Host " 완료: $target 에 PC 점검 도우미 v$(Get-KitFolderVersion $target) 를 넣었습니다." -ForegroundColor Green
    Write-Host ' 고객 PC에서는 USB의 "시작.bat"을 더블클릭하면 됩니다.'
    Write-Host " 프린터 드라이버는 $(Join-Path $target '드라이버') 폴더에 넣어 두세요." -ForegroundColor DarkGray
    Write-Host ' 다음부터는 USB에서 메뉴 9-1로도 업데이트할 수 있습니다.' -ForegroundColor DarkGray
} catch {
    Write-Host " 실패: $($_.Exception.Message)" -ForegroundColor Red
} finally { Remove-KitDownload $tmp }
Write-Host ''
[void](Read-Host ' 엔터를 누르면 닫힙니다')