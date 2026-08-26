function Get-DiscordCallIPs {
    Write-Host "[*] Fetching local IP addresses..." -ForegroundColor Cyan
    $localIPs = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceAlias -ne "Loopback Pseudo-Interface 1" }).IPAddress
    Write-Host "[+] Local IP(s): $($localIPs -join ', ')" -ForegroundColor Green

    Write-Host "[*] Scanning active UDP connections for Discord voice traffic..." -ForegroundColor Cyan
    $connections = Get-NetUDPEndpoint | Where-Object { $_.LocalPort -gt 1024 }

    $discordDomains = @(
        "voice.discord.gg",
        "us-east1.voice.discord.gg",
        "us-west1.voice.discord.gg",
        "eu-central1.voice.discord.gg",
        "ap-south1.voice.discord.gg"
    )

    $knownVoiceIPs = @()
    foreach ($domain in $discordDomains) {
        try {
            $ips = [System.Net.Dns]::GetHostAddresses($domain) | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | ForEach-Object { $_.IPAddressToString }
            $knownVoiceIPs += $ips
        } catch {}
    }

    $potentialDiscordIPs = @()
    foreach ($conn in $connections) {
        $remoteIP = $conn.RemoteAddress
        $remotePort = $conn.RemotePort
        if ($remoteIP -in @("0.0.0.0", "255.255.255.255", "::", "")) { continue }
        if ($knownVoiceIPs -contains $remoteIP) {
            $potentialDiscordIPs += [PSCustomObject]@{ RemoteIP = $remoteIP; RemotePort = $remotePort; LocalPort = $conn.LocalPort; Status = "Known Discord Voice Server" }
        } elseif ($remotePort -ge 50000 -and $remotePort -le 60000 -and $remoteIP -match '^\d+\.\d+\.\d+\.\d+$') {
            $potentialDiscordIPs += [PSCustomObject]@{ RemoteIP = $remoteIP; RemotePort = $remotePort; LocalPort = $conn.LocalPort; Status = "Suspected Voice (high UDP port)" }
        }
    }

    $uniqueIPs = $potentialDiscordIPs | Sort-Object RemoteIP -Unique
    if ($uniqueIPs.Count -eq 0) {
        Write-Host "[-] No Discord voice IPs found. Make sure you are in a call and the call is active." -ForegroundColor Yellow
        Write-Host "[*] Try running as Administrator and ensure Discord is using UDP." -ForegroundColor Yellow
    } else {
        Write-Host "[+] Found $($uniqueIPs.Count) potential Discord voice endpoints:" -ForegroundColor Green
        $uniqueIPs | Format-Table RemoteIP, RemotePort, LocalPort, Status -AutoSize
        Write-Host "[*] Attempting reverse DNS:" -ForegroundColor Cyan
        foreach ($entry in $uniqueIPs) {
            try {
                $hostname = [System.Net.Dns]::GetHostEntry($entry.RemoteIP).HostName
                Write-Host "  $($entry.RemoteIP) -> $hostname" -ForegroundColor Gray
            } catch {
                Write-Host "  $($entry.RemoteIP) -> (no PTR record)" -ForegroundColor Gray
            }
        }
    }
    Write-Host "[*] To see all current connections in real-time, use: netstat -ano | findstr UDP" -ForegroundColor DarkGray
}
Get-DiscordCallIPs
