# 하드웨어 건강: 디스크, 메모리, 배터리, 비정상 종료 기록

function Get-DiskHealth {
    $sysNum = $null
    try { $sysNum = (Get-Partition -DriveLetter $env:SystemDrive.Substring(0, 1) -ErrorAction Stop | Get-Disk -ErrorAction Stop).Number } catch { }
    $disks = @()
    try { $disks = @(Get-PhysicalDisk -ErrorAction Stop) } catch { return @() }

    foreach ($d in $disks) {
        $rc = $null
        try { $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { }

        $media = switch ([string]$d.MediaType) {
            'SSD' { 'SSD' }
            'HDD' { 'HDD' }
            default { if ([string]$d.BusType -eq 'NVMe') { 'SSD' } else { '알 수 없음' } }
        }
        $isSys = ($null -ne $sysNum) -and ([string]$d.DeviceId -eq [string]$sysNum)

        $notes = New-Object System.Collections.Generic.List[string]
        $level = 'ok'

        if ([string]$d.HealthStatus -ne 'Healthy') { $notes.Add("상태 이상: $($d.HealthStatus)"); $level = 'bad' }
        $wear = $null; $temp = $null; $hours = $null
        if ($rc) {
            $wear = $rc.Wear; $temp = $rc.Temperature; $hours = $rc.PowerOnHours
            if ($null -ne $wear -and $wear -ge 80) { $notes.Add("수명 $wear% 사용 - 교체 준비"); $level = 'bad' }
            elseif ($null -ne $wear -and $wear -ge 50) { $notes.Add("수명 $wear% 사용"); if ($level -eq 'ok') { $level = 'warn' } }
            if ($temp -and $temp -ge 60) { $notes.Add("온도 높음 ($temp°C)"); if ($level -eq 'ok') { $level = 'warn' } }
            $errs = [int]$rc.ReadErrorsUncorrected + [int]$rc.WriteErrorsUncorrected
            if ($errs -gt 0) { $notes.Add("복구 안 된 읽기/쓰기 오류 $errs 건 - 백업 권장"); $level = 'bad' }
        }
        if ($isSys -and $media -eq 'HDD') { $notes.Add('Windows가 HDD에 설치됨 → SSD로 바꾸면 가장 크게 빨라집니다'); if ($level -eq 'ok') { $level = 'warn' } }
        if ($notes.Count -eq 0) { $notes.Add('양호') }

        [pscustomobject]@{
            Name   = $d.FriendlyName
            Media  = $media
            Bus    = [string]$d.BusType
            Size   = Format-Size $d.Size
            System = if ($isSys) { '예 (Windows)' } else { '' }
            Temp   = if ($temp) { "$temp°C" } else { '' }
            Wear   = if ($null -ne $wear) { "$wear%" } else { '' }
            Hours  = if ($hours) { ('{0:N0}시간' -f $hours) } else { '' }
            Judge  = $notes -join ' / '
            _Level = $level
            IsSystemHdd = ($isSys -and $media -eq 'HDD')
        }
    }
}

function Get-RamInfo {
    $mods  = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $slots = (Get-CimInstance Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue | Measure-Object MemoryDevices -Sum).Sum
    $total = ($mods | Measure-Object Capacity -Sum).Sum
    $rows = foreach ($m in $mods) {
        $speed = if ($m.ConfiguredClockSpeed) { $m.ConfiguredClockSpeed } else { $m.Speed }
        [pscustomobject]@{ Slot = $m.DeviceLocator; Size = Format-Size $m.Capacity; Speed = if ($speed) { "$speed MT/s" } else { '' }; Maker = $m.Manufacturer; Part = ([string]$m.PartNumber).Trim() }
    }
    [pscustomobject]@{
        Total     = [double]$total
        TotalText = Format-Size $total
        Modules   = @($rows)
        Slots     = $slots
        FreeSlots = if ($slots) { [math]::Max(0, $slots - $mods.Count) } else { $null }
    }
}

function Get-BatteryInfo {
    if (-not (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)) { return @() }
    $f = Join-Path $env:TEMP ("battery_{0}.xml" -f [guid]::NewGuid())
    try {
        & powercfg.exe /batteryreport /xml /output "$f" | Out-Null
        if (-not (Test-Path -LiteralPath $f)) { return @() }
        $x = New-Object xml
        $x.Load($f)
        foreach ($b in @($x.BatteryReport.Batteries.Battery)) {
            $design = [double]$b.DesignCapacity; $full = [double]$b.FullChargeCapacity
            $pct = if ($design -gt 0) { [int][math]::Round($full / $design * 100) } else { $null }
            [pscustomobject]@{
                Name   = "$($b.Manufacturer) $($b.Id)".Trim()
                Design = "$design mWh"; Full = "$full mWh"
                Health = if ($null -ne $pct) { "$pct%" } else { '' }
                Cycles = $b.CycleCount
                Judge  = if ($null -eq $pct) { '' } elseif ($pct -lt 50) { '교체 권장' } elseif ($pct -lt 70) { '많이 닳음' } else { '양호' }
                _Level = if ($null -eq $pct) { '' } elseif ($pct -lt 50) { 'bad' } elseif ($pct -lt 70) { 'warn' } else { 'ok' }
            }
        }
    } catch { return @() }
    finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}

function Get-CrashEvents([int]$Days = 30) {
    $since = (Get-Date).AddDays(-$Days)
    $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 41, 1001, 6008; StartTime = $since } -ErrorAction SilentlyContinue)
    $bsod  = @($ev | Where-Object { $_.Id -eq 1001 -and $_.ProviderName -match 'WER-SystemErrorReporting|BugCheck' })
    $power = @($ev | Where-Object { $_.Id -eq 41 })
    $unexp = @($ev | Where-Object { $_.Id -eq 6008 })
    function Row($name, $list, $lv, $hint) {
        $last = if ($list.Count) { ($list | Sort-Object TimeCreated -Descending | Select-Object -First 1).TimeCreated.ToString('yyyy-MM-dd HH:mm') } else { '' }
        [pscustomobject]@{ Kind = $name; Count = $list.Count; Last = $last; Hint = $hint; _Level = if ($list.Count) { $lv } else { 'ok' } }
    }
    [pscustomobject]@{
        Days  = $Days
        BSOD  = $bsod.Count
        Power = $power.Count
        Rows  = @(
            (Row '블루스크린' $bsod 'bad' '드라이버·메모리·디스크 문제 가능성')
            (Row '비정상 종료 (전원 끊김/멈춤)' $power 'warn' '강제 전원 끄기, 정전, 멈춤 후 재시작')
            (Row '예기치 않은 종료' $unexp 'warn' '')
        )
    }
}
