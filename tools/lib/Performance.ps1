# 속도 점검과 정리: 성능 수치, 프로세스 종료, 시작 프로그램, 임시 파일

# 종료 목록에서 빼는 Windows 핵심 프로세스
$ProtectedProcessNames = @(
    'System', 'Idle', 'Registry', 'Memory Compression', 'Secure System', 'smss', 'csrss', 'wininit', 'winlogon',
    'services', 'lsass', 'LsaIso', 'svchost', 'fontdrvhost', 'dwm', 'explorer', 'sihost', 'ctfmon', 'taskhostw',
    'RuntimeBroker', 'StartMenuExperienceHost', 'ShellExperienceHost', 'ShellHost', 'SearchHost', 'SearchApp',
    'TextInputHost', 'conhost', 'dllhost', 'WmiPrvSE', 'audiodg', 'spoolsv', 'MsMpEng', 'NisSrv', 'MpDefenderCoreService',
    'SecurityHealthService', 'SecurityHealthSystray', 'smartscreen', 'SgrmBroker', 'WUDFHost', 'LockApp',
    'ApplicationFrameHost', 'powershell', 'pwsh', 'WindowsTerminal', 'OpenConsole'
)

# ---------------------------------------------------------------- 성능 수치
function Get-CpuLoad {
    $q = { (Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction SilentlyContinue).PercentProcessorTime }
    $null = & $q
    Start-Sleep -Milliseconds 800
    return [int](& $q)
}

function Get-RamUsage {
    $os = Get-CimInstance Win32_OperatingSystem
    $total = [double]$os.TotalVisibleMemorySize * 1KB
    $free  = [double]$os.FreePhysicalMemory * 1KB
    [pscustomobject]@{ Total = $total; Used = $total - $free; Free = $free; Pct = [int][math]::Round(($total - $free) / $total * 100) }
}

function Get-UptimeInfo {
    $os = Get-CimInstance Win32_OperatingSystem
    $up = (Get-Date) - $os.LastBootUpTime
    $fast = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HiberbootEnabled -ErrorAction SilentlyContinue).HiberbootEnabled -eq 1
    [pscustomobject]@{ Days = [math]::Floor($up.TotalDays); Text = ('{0}일 {1}시간' -f [math]::Floor($up.TotalDays), $up.Hours); FastStartup = $fast }
}

function Get-SystemDriveInfo {
    $c = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
    [pscustomobject]@{ Size = [double]$c.Size; Free = [double]$c.FreeSpace; FreePct = [int][math]::Round($c.FreeSpace / $c.Size * 100) }
}

function Get-DriveUsage {
    Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
        $pct = if ($_.Size) { [int][math]::Round($_.FreeSpace / $_.Size * 100) } else { 0 }
        [pscustomobject]@{
            Drive = $_.DeviceID; Label = $_.VolumeName; Size = Format-Size $_.Size; Free = Format-Size $_.FreeSpace; FreePct = "$pct%"
            _Level = if ($pct -lt 10 -or $_.FreeSpace -lt 10GB) { 'bad' } elseif ($pct -lt 20) { 'warn' } else { '' }
        }
    }
}

# ---------------------------------------------------------------- 프로세스
# 같은 이름의 프로세스(예: 크롬 여러 개)를 하나로 묶어 메모리/CPU를 합칩니다.
function Get-ProcessGroups {
    $sess  = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $procs = @(Get-Process | Where-Object { $_.SessionId -eq $sess -and $_.Id -ne $PID })

    $t1 = @{}
    foreach ($p in $procs) { try { $t1[$p.Id] = $p.TotalProcessorTime.TotalMilliseconds } catch { } }
    Start-Sleep -Milliseconds 1000
    $cores = [Environment]::ProcessorCount

    foreach ($g in ($procs | Group-Object ProcessName)) {
        $mem = 0; $cpu = 0; $win = 0
        foreach ($p in $g.Group) {
            try {
                $p.Refresh()
                if ($p.HasExited) { continue }
                $mem += $p.WorkingSet64
                if ($t1.ContainsKey($p.Id)) { $cpu += $p.TotalProcessorTime.TotalMilliseconds - $t1[$p.Id] }
                if ($p.MainWindowHandle -ne [IntPtr]::Zero) { $win++ }
            } catch { }
        }
        $first = $g.Group[0]
        $path = $null; $desc = $null; $company = $null
        try { $path = $first.Path; $desc = $first.Description; $company = $first.Company } catch { }

        $protect = ''
        if ($ProtectedProcessNames -contains $g.Name) { $protect = '시스템' }
        elseif (-not $path) { $protect = '확인 불가' }
        elseif ($path.StartsWith($env:SystemRoot, [StringComparison]::OrdinalIgnoreCase)) { $protect = '시스템' }
        elseif ($g.Name -match $SecurityNamePattern -or ($company -and $company -match $SecurityCompanyPattern)) { $protect = '보안 프로그램' }

        [pscustomobject]@{
            Name     = $g.Name
            Desc     = if (-not [string]::IsNullOrWhiteSpace($desc)) { $desc.Trim() } else { $g.Name }
            Company  = $company
            Count    = $g.Count
            MemBytes = $mem
            Mem      = Format-Size $mem
            CpuPct   = [math]::Round($cpu / 10 / $cores, 1)
            Windows  = $win
            Protect  = $protect
            Ids      = @($g.Group | ForEach-Object { $_.Id })
        }
    }
}

function Invoke-ProcessCleanup {
    Write-Host ''
    Write-Host ' 실행 중인 프로그램을 확인하는 중...' -ForegroundColor Cyan
    $all  = @(Get-ProcessGroups | Sort-Object MemBytes -Descending)
    $cand = @($all | Where-Object { -not $_.Protect } | Select-Object -First 25)
    $before = Get-RamUsage

    Write-Host ''
    Write-Host (" 메모리 사용: {0} / {1} ({2}%)" -f (Format-Size $before.Used), (Format-Size $before.Total), $before.Pct)
    Write-Host ''
    $i = 0
    $cand | ForEach-Object {
        $i++
        [pscustomobject]@{
            '번호' = $i; '프로그램' = (Limit-Text $_.Desc 32); '프로세스' = (Limit-Text $_.Name 22); '개수' = $_.Count
            '메모리' = $_.Mem; 'CPU%' = $_.CpuPct; '창' = if ($_.Windows) { '있음' } else { '-' }
        }
    } | Format-Table -AutoSize | Out-Host
    Write-Host ' 시스템·보안 프로그램은 목록에서 뺐습니다.' -ForegroundColor DarkGray
    Write-Host ' 고객에게 꺼도 되는 프로그램을 확인한 뒤 번호를 입력하세요.' -ForegroundColor Yellow
    $sel = @(Read-Numbers (Read-Host ' 종료할 번호 (예: 1,3,5-7 / 엔터 = 취소)') $cand.Count)
    if ($sel.Count -eq 0) { Write-Host ' 취소했습니다.'; return }

    $chosen = @($sel | ForEach-Object { $cand[$_ - 1] })
    Write-Host ''
    Write-Host ' 종료할 프로그램:' -ForegroundColor White
    $chosen | ForEach-Object { Write-Host "   - $($_.Desc) ($($_.Name), $($_.Mem))" }
    Write-Host ' 창이 있는 프로그램은 정상 종료를 요청합니다. 저장 안 된 문서가 있으면 저장할지 묻는 창이 뜹니다.' -ForegroundColor DarkGray
    if (-not (Test-Yes (Read-Host ' 진행할까요? (Y/N)'))) { Write-Host ' 취소했습니다.'; return }

    # 1단계: 정상 종료 요청
    $ids = @($chosen | ForEach-Object { $_.Ids })
    foreach ($p in @(Get-Process -Id $ids -ErrorAction SilentlyContinue)) {
        try { if ($p.MainWindowHandle -ne [IntPtr]::Zero) { [void]$p.CloseMainWindow() } } catch { }
    }
    for ($t = 0; $t -lt 10; $t++) {
        if (@(Get-Process -Id $ids -ErrorAction SilentlyContinue).Count -eq 0) { break }
        Start-Sleep -Seconds 1
    }

    # 2단계: 남은 것은 확인 후 강제 종료
    $left = @(Get-Process -Id $ids -ErrorAction SilentlyContinue)
    if ($left.Count) {
        Write-Host ''
        Write-Host ' 아직 종료되지 않은 프로그램:' -ForegroundColor Yellow
        $left | Group-Object ProcessName | ForEach-Object { Write-Host "   - $($_.Name) ($($_.Count)개)" }
        Write-Host ' 화면에 "저장하시겠습니까?" 창이 떠 있으면 먼저 처리하세요.' -ForegroundColor Yellow
        if (Test-Yes (Read-Host ' 강제 종료할까요? 저장 안 된 작업은 사라집니다 (Y/N)')) {
            $left | ForEach-Object { try { Stop-Process -Id $_.Id -Force -ErrorAction Stop } catch { } }
            Start-Sleep -Seconds 1
        }
    }

    $after = Get-RamUsage
    $stillLeft = @(Get-Process -Id $ids -ErrorAction SilentlyContinue)
    $freed = $before.Used - $after.Used
    Write-Host ''
    Write-Host (" 메모리 사용: {0}% → {1}% (약 {2} 확보)" -f $before.Pct, $after.Pct, (Format-Size ([math]::Max(0, $freed)))) -ForegroundColor Green
    if ($stillLeft.Count) { Write-Host " 종료되지 않은 프로세스 $($stillLeft.Count)개가 남아 있습니다." -ForegroundColor Yellow }
    Write-WorkLog ("프로그램 종료: {0} / 메모리 {1}% → {2}%" -f (($chosen | ForEach-Object { $_.Name }) -join ', '), $before.Pct, $after.Pct)
}

# ---------------------------------------------------------------- 시작 프로그램
function Get-ExeFromCommand([string]$cmd) {
    if (-not $cmd) { return $null }
    $c = [Environment]::ExpandEnvironmentVariables($cmd.Trim())
    if ($c -match '^"([^"]+)"') { return $Matches[1] }
    if ($c -match '^(.+?\.(exe|lnk|bat|cmd|vbs|com))(\s|$)') { return $Matches[1] }
    return ($c -split '\s')[0]
}

function Get-StartupSources {
    $u = Get-ConsoleUser
    $hkcu = if ($u.Sid -and (Test-Path -LiteralPath "Registry::HKEY_USERS\$($u.Sid)")) { "Registry::HKEY_USERS\$($u.Sid)" } else { 'HKCU:' }
    $ap = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $userStartup = if ($u.Profile) { Join-Path $u.Profile 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup' } else { [Environment]::GetFolderPath('Startup') }
    @(
        @{ Kind = 'Reg';    Path = "$hkcu\Software\Microsoft\Windows\CurrentVersion\Run";               Approved = "$hkcu\$ap\Run";           Where = '현재 사용자' }
        @{ Kind = 'Reg';    Path = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run';             Approved = "HKLM:\$ap\Run";           Where = '모든 사용자' }
        @{ Kind = 'Reg';    Path = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKLM:\$ap\Run32";         Where = '모든 사용자(32비트)' }
        @{ Kind = 'Folder'; Path = $userStartup;                                                       Approved = "$hkcu\$ap\StartupFolder"; Where = '사용자 시작 폴더' }
        @{ Kind = 'Folder'; Path = [Environment]::GetFolderPath('CommonStartup');                      Approved = "HKLM:\$ap\StartupFolder"; Where = '공용 시작 폴더' }
    )
}

function Get-StartupItems {
    $shell = $null
    foreach ($src in Get-StartupSources) {
        $entries = @()
        if ($src.Kind -eq 'Reg') {
            $key = Get-Item -LiteralPath $src.Path -ErrorAction SilentlyContinue
            if ($key) {
                foreach ($n in $key.GetValueNames()) { if ($n) { $entries += [pscustomobject]@{ Name = $n; Command = [string]$key.GetValue($n) } } }
            }
        } elseif ($src.Path -and (Test-Path -LiteralPath $src.Path)) {
            Get-ChildItem -LiteralPath $src.Path -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' } |
                ForEach-Object { $entries += [pscustomobject]@{ Name = $_.Name; Command = $_.FullName } }
        }
        if ($entries.Count -eq 0) { continue }

        $approved = Get-Item -LiteralPath $src.Approved -ErrorAction SilentlyContinue
        foreach ($e in $entries) {
            $enabled = $true
            if ($approved) {
                $b = $approved.GetValue($e.Name)
                if ($b -is [byte[]] -and $b.Length -gt 0 -and ($b[0] -band 1)) { $enabled = $false }
            }
            $exe = Get-ExeFromCommand $e.Command
            if ($exe -like '*.lnk' -and (Test-Path -LiteralPath $exe)) {
                try {
                    if (-not $shell) { $shell = New-Object -ComObject WScript.Shell }
                    $exe = $shell.CreateShortcut($exe).TargetPath
                } catch { }
            }
            $company = $null; $desc = $null
            if ($exe -and (Test-Path -LiteralPath $exe -PathType Leaf)) {
                try { $vi = (Get-Item -LiteralPath $exe).VersionInfo; $company = $vi.CompanyName; $desc = $vi.FileDescription } catch { }
            }
            $protect = ''
            if ($e.Name -match '^SecurityHealth' -or $e.Command -match 'SecurityHealthSystray') { $protect = 'Windows 보안' }
            elseif ($e.Name -match $SecurityNamePattern -or $e.Command -match $SecurityNamePattern -or ($company -and $company -match $SecurityCompanyPattern)) { $protect = '보안 프로그램' }

            [pscustomobject]@{
                Name     = $e.Name
                Desc     = if (-not [string]::IsNullOrWhiteSpace($desc)) { $desc.Trim() } else { [IO.Path]::GetFileNameWithoutExtension($e.Name) }
                Company  = $company
                Command  = $e.Command
                Where    = $src.Where
                Approved = $src.Approved
                Enabled  = $enabled
                State    = if ($enabled) { '켜짐' } else { '꺼짐' }
                Protect  = $protect
                _Level   = if (-not $enabled) { 'muted' } else { '' }
            }
        }
    }
}

# 작업 관리자의 "시작 앱 사용 안 함"과 같은 방식입니다 (프로그램은 그대로, 되살리기 가능).
function Set-StartupItemState($item, [bool]$enable) {
    if (-not (Test-Path -LiteralPath $item.Approved)) { New-Item -Path $item.Approved -Force | Out-Null }
    $bytes = New-Object byte[] 12
    if ($enable) { $bytes[0] = 2 }
    else {
        $bytes[0] = 3
        [Array]::Copy([BitConverter]::GetBytes((Get-Date).ToFileTime()), 0, $bytes, 4, 8)
    }
    Set-ItemProperty -LiteralPath $item.Approved -Name $item.Name -Value $bytes -Type Binary
}

function Save-StartupBackup($items) {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
    $file = Join-Path $LogDir ('시작프로그램_백업_{0}_{1}.csv' -f (Get-DayStamp), $env:COMPUTERNAME)
    if (-not (Test-Path -LiteralPath $file)) {
        $items | Select-Object Name, Desc, Company, State, Where, Command | Export-Csv -LiteralPath $file -NoTypeInformation -Encoding UTF8
    }
}

function Invoke-StartupManager {
    if (-not (Test-Admin)) { Write-Host ' 관리자 권한이 없어 "모든 사용자" 항목은 바꿀 수 없습니다.' -ForegroundColor Yellow }
    $u = Get-ConsoleUser
    while ($true) {
        $items = @(Get-StartupItems)
        Save-StartupBackup $items
        Clear-Host
        Write-Host " 시작 프로그램 관리   (대상 사용자: $($u.Name))" -ForegroundColor White
        Write-Host ' 부팅할 때 같이 켜지는 프로그램입니다. 꺼도 프로그램은 지워지지 않고, 언제든 다시 켤 수 있습니다.' -ForegroundColor DarkGray
        Write-Host ''
        for ($i = 0; $i -lt $items.Count; $i++) {
            $it = $items[$i]
            $color = if ($it.Protect) { 'DarkGray' } elseif ($it.Enabled) { 'White' } else { 'DarkYellow' }
            $tag   = if ($it.Protect) { " [보호: $($it.Protect)]" } else { '' }
            $who   = if ($it.Company) { " - $(Limit-Text $it.Company 28)" } else { '' }
            Write-Host ("  {0,3}. [{1}] {2}{3}{4}" -f ($i + 1), $it.State, (Limit-Text $it.Desc 40), $who, $tag) -ForegroundColor $color
        }
        $on = @($items | Where-Object { $_.Enabled }).Count
        Write-Host ''
        Write-Host " 켜진 시작 프로그램: $on 개" -ForegroundColor Cyan
        Write-Host ' 끄기: D 번호 (예: D 1,3)    다시 켜기: E 번호 (예: E 2)    돌아가기: 엔터'
        $cmd = Read-Host ' 입력'
        if (-not $cmd) { return }
        if ($cmd -notmatch '^\s*([DdEeㅇㄷ])\s*(.+)$') { Write-Host ' 형식이 맞지 않습니다.' -ForegroundColor Red; Start-Sleep 1; continue }
        $enable = $Matches[1] -match '[Eeㄷ]'
        foreach ($n in @(Read-Numbers $Matches[2] $items.Count)) {
            $it = $items[$n - 1]
            if (-not $enable -and $it.Protect) { Write-Host " $($it.Desc): 보호 항목이라 건너뜁니다." -ForegroundColor Yellow; continue }
            try {
                Set-StartupItemState $it $enable
                $word = if ($enable) { '켬' } else { '끔' }
                Write-Host " $($it.Desc): $word" -ForegroundColor Green
                Write-WorkLog "시작 프로그램 $word : $($it.Desc) ($($it.Where))"
            } catch {
                Write-Host " $($it.Desc): 실패 ($($_.Exception.Message))" -ForegroundColor Red
            }
        }
        Write-Host ' 바뀐 설정은 다음 로그인(재부팅)부터 적용됩니다.' -ForegroundColor DarkGray
        Start-Sleep -Seconds 2
    }
}

# ---------------------------------------------------------------- 임시 파일
# 바로가기(junction)를 따라가지 않고 파일만 찾습니다 (다른 폴더를 지우는 사고 방지).
function Get-FilesSafe([string[]]$roots) {
    $stack = New-Object System.Collections.Stack
    foreach ($r in $roots) { if ($r -and (Test-Path -LiteralPath $r -PathType Container)) { $stack.Push($r) } }
    while ($stack.Count) {
        $dir = New-Object IO.DirectoryInfo ([string]$stack.Pop())
        try { foreach ($f in $dir.EnumerateFiles()) { $f } } catch { }
        try {
            foreach ($s in $dir.EnumerateDirectories()) {
                if (-not ($s.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $stack.Push($s.FullName) }
            }
        } catch { }
    }
}

function Get-TempTargets {
    $u = Get-ConsoleUser
    $prof = if ($u.Profile) { $u.Profile } else { $env:USERPROFILE }
    $list = New-Object System.Collections.Generic.List[object]
    $list.Add([pscustomobject]@{ Name = '사용자 임시 파일';              Paths = @("$prof\AppData\Local\Temp");                     Days = 1;  Blocked = '' })
    $list.Add([pscustomobject]@{ Name = 'Windows 임시 파일';             Paths = @("$env:SystemRoot\Temp");                         Days = 1;  Blocked = '' })
    $list.Add([pscustomobject]@{ Name = 'Windows Update 다운로드 파일';  Paths = @("$env:SystemRoot\SoftwareDistribution\Download"); Days = 10; Blocked = '' })
    $list.Add([pscustomobject]@{ Name = 'Windows 오류 보고서';           Paths = @("$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue"); Days = 0; Blocked = '' })

    $browsers = @(
        @{ Name = 'Chrome'; Proc = 'chrome'; Root = "$prof\AppData\Local\Google\Chrome\User Data" }
        @{ Name = 'Edge';   Proc = 'msedge'; Root = "$prof\AppData\Local\Microsoft\Edge\User Data" }
        @{ Name = '웨일';   Proc = 'whale';  Root = "$prof\AppData\Local\Naver\Naver Whale\User Data" }
    )
    foreach ($b in $browsers) {
        if (-not (Test-Path -LiteralPath $b.Root)) { continue }
        $paths = @(Get-ChildItem -LiteralPath $b.Root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(Default|Profile \d+)$' } |
                   ForEach-Object { foreach ($sub in 'Cache', 'Code Cache', 'GPUCache') { Join-Path $_.FullName $sub } } |
                   Where-Object { Test-Path -LiteralPath $_ })
        if ($paths.Count -eq 0) { continue }
        $running = [bool](Get-Process $b.Proc -ErrorAction SilentlyContinue)
        $list.Add([pscustomobject]@{
            Name = "$($b.Name) 브라우저 캐시 (로그인·즐겨찾기는 유지)"; Paths = $paths; Days = 0
            Blocked = if ($running) { '브라우저 실행 중 - 닫은 뒤 정리 가능' } else { '' }
        })
    }
    return $list
}

function Measure-TempTargets($targets) {
    foreach ($t in $targets) {
        $cutoff = (Get-Date).AddDays(-$t.Days)
        $files = @(Get-FilesSafe $t.Paths | Where-Object { $_.LastWriteTime -lt $cutoff })
        $size = ($files | Measure-Object Length -Sum).Sum
        if (-not $size) { $size = 0 }
        $t | Add-Member -NotePropertyName Files -NotePropertyValue $files -Force
        $t | Add-Member -NotePropertyName Bytes -NotePropertyValue ([double]$size) -Force
        $t | Add-Member -NotePropertyName SizeText -NotePropertyValue (Format-Size $size) -Force
        $t | Add-Member -NotePropertyName FileCount -NotePropertyValue $files.Count -Force
    }
    return $targets
}

function Invoke-TempCleanup {
    Write-Host ''
    Write-Host ' 정리할 수 있는 파일을 계산하는 중... (1분 정도 걸릴 수 있습니다)' -ForegroundColor Cyan
    $targets = @(Measure-TempTargets (Get-TempTargets))
    $drv = Get-SystemDriveInfo
    Write-Host ''
    Write-Host (" {0} 여유 공간: {1} ({2}%)" -f $env:SystemDrive, (Format-Size $drv.Free), $drv.FreePct)
    Write-Host ''
    for ($i = 0; $i -lt $targets.Count; $i++) {
        $t = $targets[$i]
        $note = if ($t.Blocked) { "  ← $($t.Blocked)" } else { '' }
        $color = if ($t.Blocked) { 'DarkGray' } else { 'White' }
        Write-Host ("  {0}. {1,-40} {2,10}  ({3:N0}개){4}" -f ($i + 1), $t.Name, $t.SizeText, $t.FileCount, $note) -ForegroundColor $color
    }
    $total = ($targets | Where-Object { -not $_.Blocked } | Measure-Object Bytes -Sum).Sum
    Write-Host ''
    Write-Host " 정리 가능: 약 $(Format-Size $total)" -ForegroundColor Cyan
    Write-Host ' 최근에 쓰인 임시 파일과 사용 중인 파일은 건드리지 않습니다.' -ForegroundColor DarkGray
    $ans = Read-Host ' 정리할 번호 (예: 1-4, A = 전체, 엔터 = 취소)'
    if (-not $ans) { Write-Host ' 취소했습니다.'; return }
    $sel = if ($ans -match '^\s*[Aaㅁ]\s*$') { 1..$targets.Count } else { @(Read-Numbers $ans $targets.Count) }

    $freedAll = 0
    foreach ($n in $sel) {
        $t = $targets[$n - 1]
        if ($t.Blocked) { Write-Host " $($t.Name): 건너뜀 ($($t.Blocked))" -ForegroundColor Yellow; continue }
        $freed = 0; $fail = 0
        foreach ($f in $t.Files) {
            try {
                $len = $f.Length
                if ($f.IsReadOnly) { $f.IsReadOnly = $false }
                $f.Delete()
                $freed += $len
            } catch { $fail++ }
        }
        $freedAll += $freed
        $failText = if ($fail) { " (사용 중이라 남긴 파일 $fail 개)" } else { '' }
        Write-Host (" {0}: {1} 정리{2}" -f $t.Name, (Format-Size $freed), $failText) -ForegroundColor Green
        Write-WorkLog ("임시 파일 정리: {0} {1}" -f $t.Name, (Format-Size $freed))
    }
    $drv2 = Get-SystemDriveInfo
    Write-Host ''
    Write-Host (" 총 {0} 정리 / {1} 여유 공간: {2} → {3}" -f (Format-Size $freedAll), $env:SystemDrive, (Format-Size $drv.Free), (Format-Size $drv2.Free)) -ForegroundColor Green
}
