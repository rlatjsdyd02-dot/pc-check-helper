# PC 기본 정보와 네트워크 (XP ~ 11)

function Get-PcInfo {
    $os = Get-OsInfo
    $cs = Get-Wmi Win32_ComputerSystem | Select-Object -First 1

    $need = if ($os.IsArm) { 'ARM64 드라이버 (x64 드라이버는 대부분 동작 안 함)' }
            elseif ($os.Is64) { 'x64 (64비트) 드라이버' }
            else { 'x86 (32비트) 드라이버' }
    $domain = ''
    if ($cs) { $domain = if ($cs.PartOfDomain) { "$($cs.Domain) (도메인 가입)" } else { "$($cs.Domain) (작업 그룹)" } }
    $release = if ($os.Release) { " $($os.Release)" } else { '' }

    New-Obj @{
        ComputerName = $env:COMPUTERNAME
        OS           = "$($os.Caption)$release"
        Build        = $os.BuildText
        Arch         = $os.Bits
        DriverNeed   = $need
        Maker        = if ($cs) { ("$($cs.Manufacturer) $($cs.Model)").Trim() } else { '' }
        Domain       = $domain
        User         = if ($cs) { $cs.UserName } else { '' }
        IsAdmin      = Test-Admin
        PSVersion    = "PowerShell $($os.PSVersion).0" + $(if ($os.Ps32On64) { ' (32비트로 실행 중)' } else { '' })
    }
}

function Get-NetworkInfo {
    foreach ($a in (Get-Wmi Win32_NetworkAdapterConfiguration 'IPEnabled = TRUE')) {
        $ipv4 = @(@($a.IPAddress) | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' })
        $mask = @(@($a.IPSubnet)  | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' })
        $gw   = @(@($a.DefaultIPGateway) | Where-Object { $_ })
        New-Obj @{
            Adapter = $a.Description
            IP      = $ipv4 -join ', '
            Mask    = $mask -join ', '
            Gateway = $gw -join ', '
            DNS     = (@($a.DNSServerSearchOrder) | Where-Object { $_ }) -join ', '
            DHCP    = if ($a.DHCPEnabled) { '자동(DHCP)' } else { '수동(고정)' }
            MAC     = $a.MACAddress
            IPs     = $ipv4
            Masks   = $mask
            _Level  = if ($gw.Count) { '' } else { 'muted' }
        }
    }
}
