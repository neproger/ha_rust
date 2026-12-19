$ErrorActionPreference = 'Continue'

function Stop-Pid([int]$ProcessId) {
    $process = Get-Process -Id $ProcessId -ErrorAction SilentlyContinue
    if (-not $process) { return }
    Write-Host "Stopping $($process.ProcessName) (PID $ProcessId)..."
    try {
        Stop-Process -Id $ProcessId -Force -ErrorAction Stop
        $process.WaitForExit(5000) | Out-Null
    } catch {
        Write-Host "  could not stop PID ${ProcessId}: $($_.Exception.Message)"
    }
}

# Stop in reverse dependency order: Zigbee bridge, UI/core, local MQTT broker.
foreach ($name in @('z2m-rs', 'homectl-server', 'script-worker')) {
    $processes = Get-Process -Name $name -ErrorAction SilentlyContinue
    if ($processes) {
        $processes | ForEach-Object { Stop-Pid $_.Id }
    } else {
        Write-Host "$name is not running."
    }
}

# Only stop the local IPv4 broker started by start-stack.ps1; a Windows
# Mosquitto service may hold the IPv6-only socket.
$brokers = Get-NetTCPConnection -LocalPort 1883 -State Listen -ErrorAction SilentlyContinue |
    Where-Object { $_.LocalAddress -in @('127.0.0.1', '0.0.0.0') }
if ($brokers) {
    $brokers | ForEach-Object { Stop-Pid $_.OwningProcess }
} else {
    Write-Host 'local MQTT broker is not running.'
}
