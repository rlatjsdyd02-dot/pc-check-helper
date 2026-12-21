# 하드웨어 건강: 디스크, 메모리, 배터리, 비정상 종료 기록 (XP ~ 11)

# Windows 디스크(C:)가 있는 물리 디스크 번호 (XP부터 되는 WMI 연결 조회)
function Get-SystemDiskIndex {
    try {
        $parts = @(Get-WmiObject -Query "ASSOCIATORS OF {Win32_LogicalDisk.DeviceID='$env:SystemDrive'} WHERE AssocClass=Win32_LogicalDiskToPartition" -ErrorAction Stop)
        foreach ($p in $parts) {
            $disks = @(Get-WmiObject -Query "ASSOCIATORS OF {Win32_DiskPartition.DeviceID='$($p.DeviceID)'} WHERE AssocClass=Win32_DiskDriveToDiskPartition" -ErrorAction Stop)
            if ($disks.Count) { return [int]$disks[0].Index }
        }
    } catch { }
    return $null
}

function Get-DiskHealth {
    $sysIdx = Get-SystemDiskIndex

    # SMART 고장 예측 (XP부터, 관리자 권한 필요)
    $predict = @{}
    foreach ($s in (Get-Wmi MSStorageDriver_FailurePredictStatus '' 'root\wmi')) {
        $predict[([string]$s.InstanceName).ToUpper()] = [bool]$s.PredictFailure
    }

    # Windows 8 이상: 더 자세한 정보 (SSD/HDD, 수명, 온도)
    $phys = @{}
    if ((Get-OsInfo).IsWin8Up) {
        try {
            foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) {
                $rc = $null
                try { $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { }
                $phys[[string]$d.DeviceId] = New-Obj @{ Media = [string]$d.MediaType; Bus = [string]$d.BusType; Health = [string]$d.HealthStatus; Rc = $rc }
            }
        } catch { }
    }

    foreach ($dd in (Get-Wmi Win32_DiskDrive)) {
        $idx = [int]$dd.Index
        $p = $phys[[string]$idx]
        $media = '알 수 없음'
        if ($p -and $p.Media -eq 'SSD') { $media = 'SSD' }
        elseif ($p -and $p.Media -eq 'HDD') { $media = 'HDD' }
        elseif (($p -and $p.Bus -eq 'NVMe') -or ($dd.Model -match 'SSD|Solid State|NVMe')) { $media = 'SSD' }
        elseif ($p -and $p.Media -eq 'Unspecified') { $media = '알 수 없음' }
        $bus = if ($p) { $p.Bus } else { [string]$dd.InterfaceType }
        $isSys = ($null -ne $sysIdx) -and ($idx -eq $sysIdx)

        $notes = New-Object System.Collections.ArrayList
        $level = 'ok'
        if ($dd.Status -and $dd.Status -ne 'OK') { [void]$notes.Add("상태: $($dd.Status)"); $level = 'bad' }
        foreach ($k in $predict.Keys) {
            if ($predict[$k] -and $k.Contains(([string]$dd.PNPDeviceID).ToUpper())) { [void]$notes.Add('SMART 고장 예측 경고 - 즉시 백업'); $level = 'bad' }
        }
        if ($p -and $p.Health -and $p.Health -ne 'Healthy') { [void]$notes.Add("상태 이상: $($p.Health)"); $level = 'bad' }

        $wear = $null; $temp = $null; $hours = $null
        if ($p -and $p.Rc) {
            $wear = $p.Rc.Wear; $temp = $p.Rc.Temperature; $hours = $p.Rc.PowerOnHours
            if ($null -ne $wear -and $wear -ge 80) { [void]$notes.Add("수명 $wear% 사용 - 교체 준비"); $level = 'bad' }
            elseif ($null -ne $wear -and $wear -ge 50) { [void]$notes.Add("수명 $wear% 사용"); if ($level -eq 'ok') { $level = 'warn' } }
            if ($temp -and $temp -ge 60) { [void]$notes.Add("온도 높음 ($temp°C)"); if ($level -eq 'ok') { $level = 'warn' } }
            $errs = [int]$p.Rc.ReadErrorsUncorrected + [int]$p.Rc.WriteErrorsUncorrected
            if ($errs -gt 0) { [void]$notes.Add("복구 안 된 읽기/쓰기 오류 ${errs}건 - 백업 권장"); $level = 'bad' }
        }
        if ($isSys -and $media -eq 'HDD') { [void]$notes.Add('Windows가 HDD에 설치됨 → SSD로 바꾸면 가장 크게 빨라집니다'); if ($level -eq 'ok') { $level = 'warn' } }
        if ($notes.Count -eq 0) { [void]$notes.Add('양호') }

        New-Obj @{
            Name = $dd.Model; Media = $media; Bus = $bus; Size = Format-Size $dd.Size
            System = if ($isSys) { '예 (Windows)' } else { '' }
            Temp = if ($temp) { "$temp°C" } else { '' }
            Wear = if ($null -ne $wear) { "$wear%" } else { '' }
            Hours = if ($hours) { ('{0:N0}시간' -f $hours) } else { '' }
            Judge = ($notes -join ' / '); _Level = $level
        }
    }
}

function Get-RamInfo {
    $mods  = @(Get-Wmi Win32_PhysicalMemory)
    $slots = 0
    foreach ($a in (Get-Wmi Win32_PhysicalMemoryArray)) { $slots += [int]$a.MemoryDevices }
    $total = 0.0
    $rows = New-Object System.Collections.ArrayList
    foreach ($m in $mods) {
        $total += [double]$m.Capacity
        $speed = if ($m.ConfiguredClockSpeed) { $m.ConfiguredClockSpeed } else { $m.Speed }
        [void]$rows.Add((New-Obj @{ Slot = $m.DeviceLocator; Size = Format-Size $m.Capacity; Speed = if ($speed) { "$speed MT/s" } else { '' }; Maker = $m.Manufacturer; Part = ([string]$m.PartNumber).Trim() }))
    }
    if ($total -eq 0) { $total = (Get-RamUsage).Total }
    New-Obj @{
        Total = $total; TotalText = Format-Size $total; Modules = @($rows); Slots = $slots
        FreeSlots = if ($slots -gt 0) { [math]::Max(0, $slots - $mods.Count) } else { $null }
    }
}

function New-BatteryRow([string]$name, [double]$design, [double]$full, $cycles) {
    $pct = if ($design -gt 0) { [int][math]::Round($full / $design * 100) } else { $null }
    $judge = ''; $lv = ''
    if ($null -ne $pct) {
        if ($pct -lt 50) { $judge = '교체 권장'; $lv = 'bad' } elseif ($pct -lt 70) { $judge = '많이 닳음'; $lv = 'warn' } else { $judge = '양호'; $lv = 'ok' }
    }
    New-Obj @{ Name = $name; Design = "$design mWh"; Full = "$full mWh"; Health = if ($null -ne $pct) { "$pct%" } else { '' }; Cycles = $cycles; Judge = $judge; _Level = $lv }
}

function Get-BatteryInfo {
    if (@(Get-Wmi Win32_Battery).Count -eq 0) { return @() }
    # 1) Windows 8 이상: powercfg 배터리 보고서
    if ((Get-OsInfo).IsWin8Up) {
        $f = Join-Path $env:TEMP ('battery_{0}.xml' -f [guid]::NewGuid().ToString('N'))
        try {
            & powercfg.exe /batteryreport /xml /output "$f" | Out-Null
            if (Test-Path -LiteralPath $f) {
                $x = New-Object xml
                $x.Load($f)
                $rows = @(foreach ($b in @($x.BatteryReport.Batteries.Battery)) { New-BatteryRow ("$($b.Manufacturer) $($b.Id)").Trim() $b.DesignCapacity $b.FullChargeCapacity $b.CycleCount })
                if ($rows.Count) { return $rows }
            }
        } catch { } finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    }
    # 2) 구형: WMI 배터리 정보
    $design = @(Get-Wmi BatteryStaticData '' 'root\wmi')
    $full   = @(Get-Wmi BatteryFullChargedCapacity '' 'root\wmi')
    $rows = @()
    for ($i = 0; $i -lt [math]::Min($design.Count, $full.Count); $i++) {
        $rows += New-BatteryRow ([string]$design[$i].DeviceName) $design[$i].DesignedCapacity $full[$i].FullChargedCapacity ''
    }
    return $rows
}

function Get-CrashEvents([int]$Days = 30) {
    $since = (Get-Date).AddDays(-$Days)
    $ev = @()
    if ((Get-OsInfo).IsVistaUp) {
        try { $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 41, 1001, 6008; StartTime = $since } -ErrorAction Stop) } catch { }
        $ev = @($ev | ForEach-Object { New-Obj @{ Id = [int]$_.Id; Source = $_.ProviderName; Time = $_.TimeCreated } })
    } else {
        try {
            $ev = @(Get-EventLog -LogName System -After $since -ErrorAction Stop | Where-Object { @(1001, 6008) -contains [int]($_.EventID -band 0xFFFF) } |
                    ForEach-Object { New-Obj @{ Id = [int]($_.EventID -band 0xFFFF); Source = $_.Source; Time = $_.TimeGenerated } })
        } catch { }
    }
    $bsod  = @($ev | Where-Object { $_.Id -eq 1001 -and $_.Source -match 'WER-SystemErrorReporting|BugCheck|Save Dump|System Error' })
    $power = @($ev | Where-Object { $_.Id -eq 41 })
    $unexp = @($ev | Where-Object { $_.Id -eq 6008 })

    $rows = New-Object System.Collections.ArrayList
    foreach ($r in @(@('블루스크린', $bsod, 'bad', '드라이버·메모리·디스크 문제 가능성'),
                     @('비정상 종료 (전원 끊김/멈춤)', $power, 'warn', '강제 전원 끄기, 정전, 멈춤 후 재시작'),
                     @('예기치 않은 종료', $unexp, 'warn', ''))) {
        $list = @($r[1])
        $last = ''
        if ($list.Count) { $last = (@($list | Sort-Object Time -Descending)[0]).Time.ToString('yyyy-MM-dd HH:mm') }
        [void]$rows.Add((New-Obj @{ Kind = $r[0]; Count = $list.Count; Last = $last; Hint = $r[3]; _Level = if ($list.Count) { $r[2] } else { 'ok' } }))
    }
    New-Obj @{ Days = $Days; BSOD = $bsod.Count; Power = $power.Count; Unexp = $unexp.Count; Rows = @($rows) }
}
