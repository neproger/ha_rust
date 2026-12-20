$ErrorActionPreference = 'Stop'
$Failures = 0

function Check([string]$Name, [scriptblock]$Test) {
    try {
        if (& $Test) {
            Write-Host "PASS $Name"
        } else {
            $script:Failures++
            Write-Host "FAIL $Name"
        }
    } catch {
        $script:Failures++
        Write-Host "FAIL $Name ($($_.Exception.Message))"
    }
}

$Base = 'http://127.0.0.1:8080'
$health = Invoke-RestMethod "$Base/health/ready" -TimeoutSec 3
Check 'homectl ready' { $health.status -eq 'ready' }
Check 'homectl process' { [bool](Get-Process homectl-server -ErrorAction SilentlyContinue) }
Check 'z2m-rs process' { [bool](Get-Process z2m-rs -ErrorAction SilentlyContinue) }
Check 'mqtt port 1883' {
    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        $task = $client.ConnectAsync('127.0.0.1', 1883)
        $task.Wait(500) -and $client.Connected
    } finally {
        $client.Dispose()
    }
}
Check 'influxdb port 8086' {
    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        $task = $client.ConnectAsync('127.0.0.1', 8086)
        $task.Wait(500) -and $client.Connected
    } finally {
        $client.Dispose()
    }
}
Check 'telegraf process' { [bool](Get-Process telegraf -ErrorAction SilentlyContinue) }
Check 'homectl UI' { (Invoke-WebRequest -UseBasicParsing "$Base/" -TimeoutSec 3).StatusCode -eq 200 }

$devices = (Invoke-RestMethod "$Base/api/v1/devices" -TimeoutSec 3).devices
Check 'two zigbee buttons discovered' {
    @($devices | Where-Object { $_.integration_id -eq 'zigbee2mqtt' }).Count -ge 2
}

$z2m = Get-Content (Join-Path $PSScriptRoot '..\data\z2m-rs.log') -Tail 200 -ErrorAction SilentlyContinue | Out-String
Check 'z2m restored network' { $z2m -match 'herdsman started \(restored\)' -or $z2m -match 'Zigbee2MQTT started!' }

if ($Failures -gt 0) {
    Write-Host "$Failures check(s) failed"
    exit 1
}
Write-Host 'All smoke checks passed'
