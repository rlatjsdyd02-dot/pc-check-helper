# PC 점검 도우미 - 인터넷 실행용 (Windows 7 ~ 11, PowerShell 2.0 이상)
# 사용법 (PowerShell에 붙여 넣기):
#   Windows 10/11:  irm https://raw.githubusercontent.com/rlatjsdyd02-dot/pc-check-helper/main/run.ps1 | iex
#   모든 버전:      [Net.ServicePointManager]::SecurityProtocol=3072;$w=New-Object Net.WebClient;$w.Encoding=[Text.Encoding]::UTF8;iex $w.DownloadString('https://raw.githubusercontent.com/rlatjsdyd02-dot/pc-check-helper/main/run.ps1')
#
# 하는 일: GitHub에서 최신 버전을 임시 폴더에 받아 실행하고, 끝나면 프로그램 파일은 지웁니다.
#          보고서와 기록은 바탕화면의 "PC점검도우미" 폴더에 남습니다.
# Windows XP는 인터넷 실행이 안 됩니다 (GitHub 보안 연결 미지원). USB로 실행하세요.

& {
    $ErrorActionPreference = 'Stop'
    $repo   = 'rlatjsdyd02-dot/pc-check-helper'
    $branch = 'main'

    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 } catch {
        try { [Net.ServicePointManager]::SecurityProtocol = 3072 } catch {
            Write-Host ' 이 PC는 보안 연결(TLS 1.2)을 지원하지 않아 인터넷 실행이 안 됩니다. USB로 실행하세요.' -ForegroundColor Red
            return
        }
    }

    $work = Join-Path $env:TEMP ('PcKit_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $zip  = "$work.zip"
    $desktop = [Environment]::GetFolderPath('Desktop')
    $data = Join-Path $desktop 'PC점검도우미'

    try {
        Write-Host ' PC 점검 도우미를 받는 중...' -ForegroundColor Cyan
        $wc = New-Object Net.WebClient
        $wc.DownloadFile("https://github.com/$repo/archive/refs/heads/$branch.zip", $zip)
        New-Item -ItemType Directory -Path $work | Out-Null

        if (Get-Command Expand-Archive -ErrorAction SilentlyContinue) {
            Expand-Archive -LiteralPath $zip -DestinationPath $work -Force
        } else {
            $shell = New-Object -ComObject Shell.Application
            $shell.NameSpace($work).CopyHere($shell.NameSpace($zip).Items(), 0x14)
            $last = -1; $same = 0
            for ($i = 0; $i -lt 180 -and $same -lt 3; $i++) {
                Start-Sleep -Seconds 1
                $n = @(Get-ChildItem -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue).Count
                if ($n -gt 0 -and $n -eq $last) { $same++ } else { $same = 0 }
                $last = $n
            }
        }
        $main = Get-ChildItem -LiteralPath $work -Recurse -Filter 'PcKit.ps1' | Select-Object -First 1
        if (-not $main) { throw 'PcKit.ps1을 찾지 못했습니다.' }

        if (-not (Test-Path -LiteralPath $data)) { New-Item -ItemType Directory -Path $data | Out-Null }
        Write-Host " 보고서 저장 위치: $data" -ForegroundColor DarkGray

        # 64비트 Windows에서는 64비트 PowerShell로 실행
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $ps64 = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
        if ([IntPtr]::Size -eq 4 -and (Test-Path -LiteralPath $ps64)) { $ps = $ps64 }
        $args2 = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($main.FullName)`"", '-DataRoot', "`"$data`"")

        # 새 창에서 실행하고, 그 창이 닫힐 때까지 기다렸다가 임시 파일을 지웁니다.
        if ([Environment]::OSVersion.Version.Major -ge 6) {
            Write-Host ' 관리자 권한 확인 창이 뜨면 "예"를 눌러 주세요.' -ForegroundColor Yellow
            $proc = Start-Process $ps -Verb RunAs -PassThru -ArgumentList $args2
        } else {
            $proc = Start-Process $ps -PassThru -ArgumentList $args2
        }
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
