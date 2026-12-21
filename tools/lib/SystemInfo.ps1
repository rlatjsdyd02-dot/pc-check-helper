# PC 기본 정보와 네트워크

function Get-PcInfo {
    $os  = Get-CimInstance Win32_OperatingSystem
    $cs  = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $cv  = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue

    $need = switch ([int]$cpu.Architecture) {
        0  { 'x86 (32비트) 드라이버' }
        9  { 'x64 (64비트) 드라이버' }
        12 { 'ARM64 드라이버 (x64 드라이버는 대부분 동작 안 함)' }
        default { '확인 필요' }
    }
    $domain = if ($cs.PartOfDomain) { "$($cs.Domain) (도메인 가입)" } else { "$($cs.Domain) (작업 그룹)" }

    [pscustomobject]@{
        ComputerName = $env:COMPUTERNAME
        OS           = $os.Caption
        Release      = $cv.DisplayVersion
        Build        = "$($os.BuildNumber).$($cv.UBR)"
        Arch         = $os.OSArchitecture
        DriverNeed   = $need
        Maker        = "$($cs.Manufacturer) $($cs.Model)".Trim()
        Domain       = $domain
        User         = $cs.UserName
        LastBoot     = $os.LastBootUpTime
        IsAdmin      = Test-Admin
    }
}

function Get-NetworkInfo {
    Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled = TRUE' | ForEach-Object {
        $ipv4 = @($_.IPAddress | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' })
        $mask = @($_.IPSubnet  | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' })
        [pscustomobject]@{
            Adapter = $_.Description
            IP      = $ipv4 -join ', '
            Mask    = $mask -join ', '
            Gateway = (@($_.DefaultIPGateway) -join ', ')
            DNS     = (@($_.DNSServerSearchOrder) -join ', ')
            DHCP    = if ($_.DHCPEnabled) { '자동(DHCP)' } else { '수동(고정)' }
            MAC     = $_.MACAddress
            _Level  = if ($_.DefaultIPGateway) { '' } else { 'muted' }
        }
    }
}

