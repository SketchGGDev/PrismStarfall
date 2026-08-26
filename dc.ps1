# Get-DiscordCallIP_STUN.ps1
# Uses STUN to validate Discord voice server IP

Add-Type -AssemblyName System.Net

function Send-STUNRequest {
    param(
        [string]$TargetIP,
        [int]$TargetPort = 3478  # Standard STUN port, Discord uses similar
    )

    try {
        $stunMsg = [System.Convert]::FromBase64String("AAAAEAAAAP///wAAAAAAAAAAAAAAAA==") # STUN binding request
        $udpClient = New-Object System.Net.Sockets.UdpClient
        $udpClient.Client.ReceiveTimeout = 2000
        $remoteEP = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Parse($TargetIP), $TargetPort)
        
        $bytesSent = $udpClient.Send($stunMsg, $stunMsg.Length, $remoteEP)
        $receiveEP = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
        $response = $udpClient.Receive([ref]$receiveEP)
        $udpClient.Close()

        if ($response.Length -gt 0) {
            return $receiveEP.Address.IPAddressToString
        }
    } catch {
        return $null
    }
    return $null
}

function Get-ActiveDiscordCallIP {
    Write-Host "[*] Scanning for active Discord voice connections..." -ForegroundColor Cyan

    # 1. Get all UDP endpoints
    $connections = Get-NetUDPEndpoint | Where-Object { $_.LocalPort -gt 1024 -and $_.RemoteAddress -ne "0.0.0.0" }

    # 2. Known Discord voice domains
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

    # 3. Find connections matching known voice IPs
    $candidateConnections = @()
    foreach ($conn in $connections) {
        if ($knownVoiceIPs -contains $conn.RemoteAddress) {
            $candidateConnections += $conn
        }
    }

    if ($candidateConnections.Count -eq 0) {
        Write-Host "[-] No Discord voice connections found via netstat." -ForegroundColor Yellow
        Write-Host "[*] Make sure you are in an active voice call." -ForegroundColor Yellow
        return
    }

    # 4. For each candidate, try STUN to confirm it's a media server
    Write-Host "[*] Validating candidates via STUN..." -ForegroundColor Cyan
    foreach ($conn in $candidateConnections) {
        $ip = $conn.RemoteAddress
        $port = $conn.RemotePort

        # Try standard STUN port, but Discord may use the actual voice port
        $stunPort = 3478
        Write-Host "[*] Testing $ip:$stunPort ..." -ForegroundColor Gray
        $responseIP = Send-STUNRequest -TargetIP $ip -TargetPort $stunPort

        if ($responseIP -ne $null) {
            Write-Host "[+] CONFIRMED: Active Discord call server IP = $ip" -ForegroundColor Green
            Write-Host "[+] Port: $port" -ForegroundColor Green
            Write-Host "[+] STUN response from: $responseIP" -ForegroundColor Gray

            # Reverse DNS
            try {
                $hostname = [System.Net.Dns]::GetHostEntry($ip).HostName
                Write-Host "[+] Hostname: $hostname" -ForegroundColor Gray
            } catch {
                Write-Host "[+] Hostname: (no PTR)" -ForegroundColor Gray
            }
            return
        }
    }

    # Fallback: if STUN fails, show the best candidate anyway
    Write-Host "[*] STUN validation failed or timed out. Showing best candidate:" -ForegroundColor Yellow
    $best = $candidateConnections[0]
    Write-Host "[+] Likely Discord call IP: $($best.RemoteAddress)" -ForegroundColor Green
    Write-Host "[+] Port: $($best.RemotePort)" -ForegroundColor Green
}

# Run
Get-ActiveDiscordCallIP