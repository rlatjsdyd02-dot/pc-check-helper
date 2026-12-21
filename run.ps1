# PC 점검 도우미 - 인터넷 실행용
# 사용법 (PowerShell에 붙여 넣기):
#   irm https://raw.githubusercontent.com/rlatjsdyd02-dot/pc-check-helper/main/run.ps1 | iex
#
# 하는 일: GitHub에서 최신 버전을 임시 폴더에 받아 실행하고, 끝나면 프로그램 파일은 지웁니다.
#          보고서와 기록은 바탕화면의 "PC점검도우미" 폴더에 남습니다.

& {
    $ErrorActionPreference = 'Stop'
    $repo   = 'rlatjsdyd02-dot/pc-check-helper'
    $branch = 'main'

    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

    $work = Join-Path $env:TEMP ('PcKit_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $zip  = "$work.zip"
    $desktop = [Environment]::GetFolderPath('Desktop')
    $data = Join-Path $desktop 'PC점검도우미'

    try {
        Write-Host ' PC 점검 도우미를 받는 중...' -ForegroundColor Cyan
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/$repo/archive/refs/heads/$branch.zip" -OutFile $zip
        Expand-Archive -LiteralPath $zip -DestinationPath $work -Force
        $main = Get-ChildItem -LiteralPath $work -Recurse -Filter 'PcKit.ps1' | Select-Object -First 1
        if (-not $main) { throw 'PcKit.ps1을 찾지 못했습니다.' }

        if (-not (Test-Path -LiteralPath $data)) { New-Item -ItemType Directory -Path $data | Out-Null }
        Write-Host " 보고서 저장 위치: $data" -ForegroundColor DarkGray
        Write-Host ' 관리자 권한 확인 창이 뜨면 "예"를 눌러 주세요.' -ForegroundColor Yellow

        # 새 창(관리자)에서 실행하고, 그 창이 닫힐 때까지 기다렸다가 임시 파일을 지웁니다.
        $proc = Start-Process powershell.exe -Verb RunAs -PassThru -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($main.FullName)`"", '-DataRoot', "`"$data`"")
        Write-Host ' 새 창에서 실행 중입니다. 작업이 끝나 창을 닫으면 정리됩니다...' -ForegroundColor DarkGray
        $proc.WaitForExit()
        Write-Host ' 끝났습니다.' -ForegroundColor Green
    } catch {
        Write-Host " 실행하지 못했습니다: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host ' 인터넷 연결이나 보안 프로그램을 확인하거나, USB로 실행하세요.' -ForegroundColor Yellow
    } finally {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}
