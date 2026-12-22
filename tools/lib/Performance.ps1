# 속도 점검과 정리: 성능 수치, 프로세스 종료, 시작 프로그램, 임시 파일 (XP ~ 11)

$ProtectedProcessNames = @(
    'System', 'Idle', 'Registry', 'Memory Compression', 'Secure System', 'smss', 'csrss', 'wininit', 'winlogon',
    'services', 'lsass', 'LsaIso', 'lsm', 'svchost', 'fontdrvhost', 'dwm', 'explorer', 'sihost', 'ctfmon', 'taskhostw',
    'taskhost', 'taskeng', 'RuntimeBroker', 'StartMenuExperienceHost', 'ShellExperienceHost', 'ShellHost', 'SearchHost',
    'SearchApp', 'SearchUI', 'TextInputHost', 'conhost', 'dllhost', 'WmiPrvSE', 'wmiprvse', 'audiodg', 'spoolsv',
    'MsMpEng', 'NisSrv', 'MpDefenderCoreService', 'SecurityHealthService', 'SecurityHealthSystray', 'smartscreen',
    'SgrmBroker', 'WUDFHost', 'LockApp', 'ApplicationFrameHost', 'powershell', 'pwsh', 'WindowsTerminal', 'OpenConsole',
    'alg', 'wscntfy', 'msiexec', 'TrustedInstaller', 'wuauclt', 'cmd'
)

# ---------------------------------------------------------------- 성능 수치
function Get-CpuLoad {
    $vals = @(Get-Wmi Win32_Processor | ForEach-Object { [int]$_.LoadPercentage })
    if ($vals.Count -eq 0) { return 0 }
    return [int](($vals | Measure-Object -Average).Average)
}

function Get-RamUsage {
    $os = Get-Wmi Win32_OperatingSystem | Select-Object -First 1
    $total = [double]$os.TotalVisibleMemorySize * 1KB
    $free  = [double]$os.FreePhysicalMemory * 1KB
    $pct = if ($total -gt 0) { [int][math]::Round(($total - $free) / $total * 100) } else { 0 }
    New-Obj @{ Total = $total; Used = $total - $free; Free = $free; Pct = $pct }
}

function Get-UptimeInfo {
    $os = Get-Wmi Win32_OperatingSystem | Select-Object -First 1
    $boot = ConvertFrom-WmiDate $os.LastBootUpTime
    $up = if ($boot) { (Get-Date) - $boot } else { New-TimeSpan }
    $fast = (Get-RegValue 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled') -eq 1
    $days = [int][math]::Floor($up.TotalDays)
    New-Obj @{ Days = $days; Text = ('{0}일 {1}시간' -f $days, $up.Hours); FastStartup = $fast; Boot = $boot }
}

function Get-SystemDriveInfo {
    $c = Get-Wmi Win32_LogicalDisk "DeviceID='$env:SystemDrive'" | Select-Object -First 1
    $size = [double]$c.Size; $free = [double]$c.FreeSpace
    $pct = if ($size -gt 0) { [int][math]::Round($free / $size * 100) } else { 0 }
    New-Obj @{ Size = $size; Free = $free; FreePct = $pct }
}

function Get-DriveUsage {
    foreach ($d in (Get-Wmi Win32_LogicalDisk 'DriveType=3')) {
        if (-not $d.Size) { continue }
        $pct = [int][math]::Round([double]$d.FreeSpace / [double]$d.Size * 100)
        $lv = ''
        if ($pct -lt 10 -or [double]$d.FreeSpace -lt 10GB) { $lv = 'bad' } elseif ($pct -lt 20) { $lv = 'warn' }
        New-Obj @{ Drive = $d.DeviceID; Label = $d.VolumeName; Size = Format-Size $d.Size; Free = Format-Size $d.FreeSpace; FreePct = "$pct%"; _Level = $lv }
    }
}

# ---------------------------------------------------------------- 프로세스
function Get-ProcessGroups {
    $sess  = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $procs = @(Get-Process | Where-Object { $_.SessionId -eq $sess -and $_.Id -ne $PID })

    $t1 = @{}
    foreach ($p in $procs) { try { $t1[$p.Id] = $p.TotalProcessorTime.TotalMilliseconds } catch { } }
    Start-Sleep -Milliseconds 1000
    $cores = [Environment]::ProcessorCount

    foreach ($g in ($procs | Group-Object ProcessName)) {
        $mem = 0; $cpu = 0; $win = 0
        $ids = New-Object System.Collections.ArrayList
        foreach ($p in $g.Group) {
            try {
                $p.Refresh()
                if ($p.HasExited) { continue }
                [void]$ids.Add($p.Id)
                $mem += $p.WorkingSet64
                if ($t1.ContainsKey($p.Id)) { $cpu += $p.TotalProcessorTime.TotalMilliseconds - $t1[$p.Id] }
                if ($p.MainWindowHandle -ne [IntPtr]::Zero) { $win++ }
            } catch { }
        }
        if ($ids.Count -eq 0) { continue }
        $first = $g.Group[0]
        $path = $null; $desc = $null; $company = $null
        try { $path = $first.Path; $desc = $first.Description; $company = $first.Company } catch { }

        $protect = ''
        if ($ProtectedProcessNames -contains $g.Name) { $protect = '시스템' }
        elseif (-not $path) { $protect = '확인 불가' }
        elseif ($path.StartsWith($env:SystemRoot, [StringComparison]::OrdinalIgnoreCase)) { $protect = '시스템' }
        elseif ($g.Name -match $SecurityNamePattern -or ($company -and $company -match $SecurityCompanyPattern)) { $protect = '보안 프로그램' }

        New-Obj @{
            Name     = $g.Name
            Desc     = if (Test-Blank $desc) { $g.Name } else { $desc.Trim() }
            Company  = $company
            Count    = $ids.Count
            MemBytes = [double]$mem
            Mem      = Format-Size $mem
            CpuPct   = [math]::Round($cpu / 10 / $cores, 1)
            Windows  = $win
            Protect  = $protect
            Ids      = @($ids)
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
    Write-Host (' 메모리 사용: {0} / {1} ({2}%)' -f (Format-Size $before.Used), (Format-Size $before.Total), $before.Pct)
    $ask = Get-AskText
    if ($ask) { Write-Host " 고객 확인: $ask" -ForegroundColor Yellow }
    Write-Host ''
    Write-Host ('  {0,3}  {1,-32} {2,4} {3,9} {4,6}  {5}' -f '번호', '프로그램', '개수', '메모리', 'CPU%', '창')
    for ($i = 0; $i -lt $cand.Count; $i++) {
        $c = $cand[$i]
        $w = if ($c.Windows) { '있음' } else { '-' }
        Write-Host ('  {0,3}. {1,-32} {2,4} {3,9} {4,6}  {5}' -f ($i + 1), (Limit-Text $c.Desc 32), $c.Count, $c.Mem, $c.CpuPct, $w)
    }
    Write-Host ''
    Write-Host ' 시스템·보안 프로그램은 목록에서 뺐습니다.' -ForegroundColor DarkGray
    Write-Host ' 고객에게 꺼도 되는 프로그램을 확인한 뒤 번호를 입력하세요.' -ForegroundColor Yellow
    $sel = @(Read-Numbers (Read-Host ' 종료할 번호 (예: 1,3,5-7 / 엔터 = 취소)') $cand.Count)
    if ($sel.Count -eq 0) { Write-Host ' 취소했습니다.'; return }

    $chosen = @($sel | ForEach-Object { $cand[$_ - 1] })
    Write-Host ''
    Write-Host ' 종료할 프로그램:' -ForegroundColor White
    foreach ($c in $chosen) { Write-Host "   - $($c.Desc) ($($c.Name), $($c.Mem))" }
    Write-Host ' 창이 있는 프로그램은 정상 종료를 요청합니다. 저장 안 된 문서가 있으면 저장할지 묻는 창이 뜹니다.' -ForegroundColor DarkGray
    if (-not (Test-Yes (Read-Host ' 진행할까요? (Y/N)'))) { Write-Host ' 취소했습니다.'; return }

    $ids = @($chosen | ForEach-Object { $_.Ids } | ForEach-Object { $_ })
    foreach ($p in @(Get-Process -Id $ids -ErrorAction SilentlyContinue)) {
        try { if ($p.MainWindowHandle -ne [IntPtr]::Zero) { [void]$p.CloseMainWindow() } } catch { }
    }
    for ($t = 0; $t -lt 10; $t++) {
        if (@(Get-Process -Id $ids -ErrorAction SilentlyContinue).Count -eq 0) { break }
        Start-Sleep -Seconds 1
    }

    $left = @(Get-Process -Id $ids -ErrorAction SilentlyContinue)
    if ($left.Count -gt 0) {
        Write-Host ''
        Write-Host ' 아직 종료되지 않은 프로그램:' -ForegroundColor Yellow
        foreach ($g in ($left | Group-Object ProcessName)) { Write-Host "   - $($g.Name) ($($g.Count)개)" }
        Write-Host ' 화면에 "저장하시겠습니까?" 창이 떠 있으면 먼저 처리하세요.' -ForegroundColor Yellow
        if (Test-Yes (Read-Host ' 강제 종료할까요? 저장 안 된 작업은 사라집니다 (Y/N)')) {
            foreach ($p in $left) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } }
            Start-Sleep -Seconds 1
        }
    }

    $after = Get-RamUsage
    $stillLeft = @(Get-Process -Id $ids -ErrorAction SilentlyContinue)
    $freed = [math]::Max(0, $before.Used - $after.Used)
    Write-Host ''
    Write-Host (' 메모리 사용: {0}% → {1}% (약 {2} 확보)' -f $before.Pct, $after.Pct, (Format-Size $freed)) -ForegroundColor Green
    if ($stillLeft.Count -gt 0) { Write-Host " 종료되지 않은 프로세스 $($stillLeft.Count)개가 남아 있습니다." -ForegroundColor Yellow }
    Write-WorkLog ('프로그램 종료: {0} / 메모리 {1}% → {2}%' -f (Join-Names $chosen 'Name'), $before.Pct, $after.Pct)
}

# ---------------------------------------------------------------- 시작 프로그램
# Windows 8 이상: 작업 관리자와 같은 "StartupApproved" 방식
# Windows 7 이하: 항목을 백업 위치로 옮겼다가 되돌리는 방식 (msconfig와 비슷)
$LegacyStartupKey = 'HKEY_LOCAL_MACHINE\SOFTWARE\PcCheckHelper\DisabledStartup'

function Get-LegacyBackupDir {
    $base = if ($env:ProgramData) { $env:ProgramData } else { Join-Path $env:ALLUSERSPROFILE 'Application Data' }
    return (Join-Path $base 'PcCheckHelper\DisabledStartup')
}

function Get-ExeFromCommand([string]$cmd) {
    if (-not $cmd) { return $null }
    $c = (Expand-UserPath $cmd.Trim())
    if ($c -match '^"([^"]+)"') { return $Matches[1] }
    if ($c -match '^(.+?\.(exe|lnk|bat|cmd|vbs|com))(\s|$)') { return $Matches[1] }
    return ($c -split '\s')[0]
}

function Get-StartupSources {
    $os = Get-OsInfo
    $hive = Get-UserHive
    $ap = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $list = New-Object System.Collections.ArrayList
    [void]$list.Add((New-Obj @{ Kind = 'Reg'; Path = "$hive\Software\Microsoft\Windows\CurrentVersion\Run"; Approved = "$hive\$ap\Run"; Where = '현재 사용자' }))
    [void]$list.Add((New-Obj @{ Kind = 'Reg'; Path = 'HKEY_LOCAL_MACHINE\Software\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKEY_LOCAL_MACHINE\$ap\Run"; Where = '모든 사용자' }))
    if ($os.Is64) {
        [void]$list.Add((New-Obj @{ Kind = 'Reg'; Path = 'HKEY_LOCAL_MACHINE\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKEY_LOCAL_MACHINE\$ap\Run32"; Where = '모든 사용자(32비트)' }))
    }
    $us = Get-UserShellFolder 'Startup'
    if ($us) { [void]$list.Add((New-Obj @{ Kind = 'Folder'; Path = $us; Approved = "$hive\$ap\StartupFolder"; Where = '사용자 시작 폴더' })) }
    $cs = Get-CommonShellFolder 'Common Startup'
    if ($cs) { [void]$list.Add((New-Obj @{ Kind = 'Folder'; Path = $cs; Approved = "HKEY_LOCAL_MACHINE\$ap\StartupFolder"; Where = '공용 시작 폴더' })) }
    return $list
}

function New-StartupItem($src, [string]$name, [string]$command, [bool]$enabled, [string]$mode, $shell) {
    $exe = Get-ExeFromCommand $command
    if ($exe -like '*.lnk' -and (Test-Path -LiteralPath $exe)) {
        try { $exe = $shell.CreateShortcut($exe).TargetPath } catch { }
    }
    $company = $null; $desc = $null
    if ($exe -and (Test-Path -LiteralPath $exe -PathType Leaf)) {
        try { $vi = (Get-Item -LiteralPath $exe).VersionInfo; $company = $vi.CompanyName; $desc = $vi.FileDescription } catch { }
    }
    $protect = ''
    if ($name -match '^SecurityHealth' -or $command -match 'SecurityHealthSystray') { $protect = 'Windows 보안' }
    elseif ($name -match $SecurityNamePattern -or $command -match $SecurityNamePattern -or ($company -and $company -match $SecurityCompanyPattern)) { $protect = '보안 프로그램' }

    New-Obj @{
        Name = $name; Command = $command; Kind = $src.Kind; SrcPath = $src.Path; Approved = $src.Approved; Where = $src.Where; Mode = $mode
        Desc = if (Test-Blank $desc) { [IO.Path]::GetFileNameWithoutExtension($name) } else { $desc.Trim() }
        Company = $company; Enabled = $enabled; State = if ($enabled) { '켜짐' } else { '꺼짐' }; Protect = $protect
        _Level = if ($enabled) { '' } else { 'muted' }
    }
}

function Get-StartupItems {
    $os = Get-OsInfo
    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch { }
    $mode = if ($os.IsWin8Up) { 'Approved' } else { 'Legacy' }
    $legacy = @{}
    foreach ($n in (Get-RegValueNames $LegacyStartupKey)) { $legacy[$n] = Get-RegValue $LegacyStartupKey $n }

    foreach ($src in (Get-StartupSources)) {
        $entries = New-Object System.Collections.ArrayList
        if ($src.Kind -eq 'Reg') {
            foreach ($n in (Get-RegValueNames $src.Path)) { if ($n) { [void]$entries.Add(@($n, [string](Get-RegValue $src.Path $n -Raw))) } }
        } else {
            foreach ($f in (Get-FileItems $src.Path)) { if ($f.Name -ne 'desktop.ini') { [void]$entries.Add(@($f.Name, $f.FullName)) } }
        }
        foreach ($e in $entries) {
            $enabled = $true
            if ($mode -eq 'Approved') {
                $b = Get-RegValue $src.Approved $e[0]
                if ($b -is [byte[]] -and $b.Length -gt 0 -and ($b[0] -band 1)) { $enabled = $false }
            }
            New-StartupItem $src $e[0] $e[1] $enabled $mode $shell
        }
        # 이 도구가 꺼 둔 항목 (Windows 7 이하 방식)
        foreach ($k in @($legacy.Keys)) {
            $parts = $k.Split('|')
            if ($parts.Count -eq 2 -and $parts[0] -eq $src.Path) {
                $cmd = if ($src.Kind -eq 'Folder') { [string]$legacy[$k] } else { [string]$legacy[$k] }
                New-StartupItem $src $parts[1] $cmd $false 'Legacy' $shell
            }
        }
    }
}

function Set-StartupItemState($item, [bool]$enable) {
    if ($item.Mode -eq 'Approved') {
        $bytes = New-Object byte[] 12
        if ($enable) { $bytes[0] = 2 }
        else {
            $bytes[0] = 3
            [Array]::Copy([BitConverter]::GetBytes((Get-Date).ToFileTime()), 0, $bytes, 4, 8)
        }
        Set-RegValue $item.Approved $item.Name $bytes 'Binary'
        return
    }
    # Legacy (Windows 7 이하)
    $key = "$($item.SrcPath)|$($item.Name)"
    if ($item.Kind -eq 'Reg') {
        if ($enable) {
            $cmd = [string](Get-RegValue $LegacyStartupKey $key)
            Set-RegValue $item.SrcPath $item.Name $cmd 'String'
            Remove-RegValue $LegacyStartupKey $key
        } else {
            Set-RegValue $LegacyStartupKey $key $item.Command 'String'
            Remove-RegValue $item.SrcPath $item.Name
        }
    } else {
        if ($enable) {
            $backup = [string](Get-RegValue $LegacyStartupKey $key)
            Move-Item -LiteralPath $backup -Destination (Join-Path $item.SrcPath $item.Name) -Force
            Remove-RegValue $LegacyStartupKey $key
        } else {
            $dir = Join-Path (Get-LegacyBackupDir) ([guid]::NewGuid().ToString('N').Substring(0, 8))
            Initialize-Dir $dir
            $dest = Join-Path $dir $item.Name
            Move-Item -LiteralPath $item.Command -Destination $dest -Force
            Set-RegValue $LegacyStartupKey $key $dest 'String'
        }
    }
}

function Save-StartupBackup($items) {
    Initialize-Dir $LogDir
    $file = Get-VisitPath '시작프로그램_백업' 'csv'
    if (-not (Test-Path -LiteralPath $file)) {
        $items | Select-Object Name, Desc, Company, State, Where, Command | Export-Csv -Path $file -NoTypeInformation -Encoding UTF8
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
            Write-Host ('  {0,3}. [{1}] {2}{3}{4}' -f ($i + 1), $it.State, (Limit-Text $it.Desc 40), $who, $tag) -ForegroundColor $color
        }
        $on = @($items | Where-Object { $_.Enabled }).Count
        Write-Host ''
        Write-Host " 켜진 시작 프로그램: ${on}개" -ForegroundColor Cyan
        Write-Host ' 끄기: D 번호 (예: D 1,3)    다시 켜기: E 번호 (예: E 2)    돌아가기: 엔터'
        $cmd = Read-Host ' 입력'
        if (-not $cmd) { return }
        if ($cmd -notmatch '^\s*([DdEeㅇㄷ])\s*(.+)$') { Write-Host ' 형식이 맞지 않습니다.' -ForegroundColor Red; Start-Sleep 1; continue }
        $enable = ($Matches[1] -match '[Eeㄷ]')
        foreach ($n in @(Read-Numbers $Matches[2] $items.Count)) {
            $it = $items[$n - 1]
            if ((-not $enable) -and $it.Protect) { Write-Host " $($it.Desc): 보호 항목이라 건너뜁니다." -ForegroundColor Yellow; continue }
            if ($enable -eq $it.Enabled) { continue }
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
function Get-TempTargets {
    $list = New-Object System.Collections.ArrayList
    [void]$list.Add((New-Obj @{ Name = '사용자 임시 파일'; Paths = @(Get-UserTempDir); Days = 1; Blocked = '' }))
    [void]$list.Add((New-Obj @{ Name = 'Windows 임시 파일'; Paths = @("$env:SystemRoot\Temp"); Days = 1; Blocked = '' }))
    [void]$list.Add((New-Obj @{ Name = 'Windows Update 다운로드 파일'; Paths = @("$env:SystemRoot\SoftwareDistribution\Download"); Days = 10; Blocked = '' }))
    if ($env:ProgramData) {
        [void]$list.Add((New-Obj @{ Name = 'Windows 오류 보고서'; Paths = @("$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue"); Days = 0; Blocked = '' }))
    }

    $local = Get-UserShellFolder 'Local AppData'
    if ($local) {
        $browsers = @(
            @{ Name = 'Chrome'; Proc = 'chrome'; Root = "$local\Google\Chrome\User Data" }
            @{ Name = 'Edge';   Proc = 'msedge'; Root = "$local\Microsoft\Edge\User Data" }
            @{ Name = '웨일';   Proc = 'whale';  Root = "$local\Naver\Naver Whale\User Data" }
        )
        foreach ($b in $browsers) {
            if (-not (Test-Path -LiteralPath $b.Root)) { continue }
            $paths = New-Object System.Collections.ArrayList
            foreach ($prof in (Get-DirItems $b.Root)) {
                if ($prof.Name -notmatch '^(Default|Profile \d+)$') { continue }
                foreach ($sub in 'Cache', 'Code Cache', 'GPUCache') {
                    $p = Join-Path $prof.FullName $sub
                    if (Test-Path -LiteralPath $p) { [void]$paths.Add($p) }
                }
            }
            if ($paths.Count -eq 0) { continue }
            $running = @(Get-Process -Name $b.Proc -ErrorAction SilentlyContinue).Count -gt 0
            $blocked = if ($running) { '브라우저 실행 중 - 닫은 뒤 정리 가능' } else { '' }
            [void]$list.Add((New-Obj @{ Name = "$($b.Name) 브라우저 캐시 (로그인·즐겨찾기는 유지)"; Paths = @($paths); Days = 0; Blocked = $blocked }))
        }
    }
    return $list
}

function Measure-TempTargets($targets) {
    foreach ($t in @($targets)) {
        $cutoff = (Get-Date).AddDays(-$t.Days)
        $files = @(Get-FilesSafe $t.Paths | Where-Object { $_.LastWriteTime -lt $cutoff })
        $size = 0.0
        foreach ($f in $files) { $size += $f.Length }
        Add-Member -InputObject $t -MemberType NoteProperty -Name Files -Value $files -Force
        Add-Member -InputObject $t -MemberType NoteProperty -Name Bytes -Value $size -Force
        Add-Member -InputObject $t -MemberType NoteProperty -Name SizeText -Value (Format-Size $size) -Force
        Add-Member -InputObject $t -MemberType NoteProperty -Name FileCount -Value $files.Count -Force
        $t
    }
}

function Get-TotalBytes($targets) {
    $sum = 0.0
    foreach ($t in @($targets)) { $sum += [double]$t.Bytes }
    return $sum
}

function Invoke-TempCleanup {
    Write-Host ''
    Write-Host ' 정리할 수 있는 파일을 계산하는 중... (1분 정도 걸릴 수 있습니다)' -ForegroundColor Cyan
    $targets = @(Measure-TempTargets (Get-TempTargets))
    $drv = Get-SystemDriveInfo
    Write-Host ''
    Write-Host (' {0} 여유 공간: {1} ({2}%)' -f $env:SystemDrive, (Format-Size $drv.Free), $drv.FreePct)
    Write-Host ''
    for ($i = 0; $i -lt $targets.Count; $i++) {
        $t = $targets[$i]
        $note  = if ($t.Blocked) { "  ← $($t.Blocked)" } else { '' }
        $color = if ($t.Blocked) { 'DarkGray' } else { 'White' }
        Write-Host ('  {0}. {1,-40} {2,10}  ({3:N0}개){4}' -f ($i + 1), $t.Name, $t.SizeText, $t.FileCount, $note) -ForegroundColor $color
    }
    $total = Get-TotalBytes @($targets | Where-Object { -not $_.Blocked })
    Write-Host ''
    Write-Host " 정리 가능: 약 $(Format-Size $total)" -ForegroundColor Cyan
    Write-Host ' 최근에 쓰인 임시 파일과 사용 중인 파일은 건드리지 않습니다.' -ForegroundColor DarkGray
    $ans = Read-Host ' 정리할 번호 (예: 1-4, A = 전체, 엔터 = 취소)'
    if (-not $ans) { Write-Host ' 취소했습니다.'; return }
    $sel = if ($ans -match '^\s*[Aaㅁ]\s*$') { @(1..$targets.Count) } else { @(Read-Numbers $ans $targets.Count) }

    $freedAll = 0.0
    foreach ($n in $sel) {
        $t = $targets[$n - 1]
        if ($t.Blocked) { Write-Host " $($t.Name): 건너뜀 ($($t.Blocked))" -ForegroundColor Yellow; continue }
        $freed = 0.0; $fail = 0
        foreach ($f in $t.Files) {
            try {
                $len = $f.Length
                if ($f.IsReadOnly) { $f.IsReadOnly = $false }
                $f.Delete()
                $freed += $len
            } catch { $fail++ }
        }
        $freedAll += $freed
        $failText = if ($fail) { " (사용 중이라 남긴 파일 ${fail}개)" } else { '' }
        Write-Host (' {0}: {1} 정리{2}' -f $t.Name, (Format-Size $freed), $failText) -ForegroundColor Green
        Write-WorkLog ('임시 파일 정리: {0} {1}' -f $t.Name, (Format-Size $freed))
    }
    $drv2 = Get-SystemDriveInfo
    Write-Host ''
    Write-Host (' 총 {0} 정리 / {1} 여유 공간: {2} → {3}' -f (Format-Size $freedAll), $env:SystemDrive, (Format-Size $drv.Free), (Format-Size $drv2.Free)) -ForegroundColor Green
}
