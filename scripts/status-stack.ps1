$ErrorActionPreference = 'Continue'
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

$broker = Get-NetTCPConnection -LocalPort 1883 -State Listen -ErrorAction SilentlyContinue |
    Where-Object { $_.LocalAddress -in @('127.0.0.1', '0.0.0.0') }
if ($broker) {
    Write-Host "mqtt broker: listening on 127.0.0.1:1883 (PID $(($broker | ForEach-Object OwningProcess) -join ', '))"
} else {
    Write-Host 'mqtt broker: stopped'
}

$influx = Get-NetTCPConnection -LocalPort 8086 -State Listen -ErrorAction SilentlyContinue
if ($influx) {
    Write-Host "influxdb: listening on 127.0.0.1:8086 (PID $(($influx | ForEach-Object OwningProcess) -join ', '))"
} else {
    Write-Host 'influxdb: stopped'
}

foreach ($name in @('homectl-server', 'z2m-rs', 'telegraf')) {
    $processes = Get-Process -Name $name -ErrorAction SilentlyContinue
    if ($processes) {
        Write-Host "${name}: running (PID $(($processes | ForEach-Object Id) -join ', '))"
    } else {
        Write-Host "${name}: stopped"
    }
}

try {
    $health = Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:8080/health/ready' -TimeoutSec 2
    Write-Host "health: $($health.StatusCode) $($health.Content)"
} catch {
    Write-Host 'health: unreachable'
}

try {
    $devices = (Invoke-RestMethod 'http://127.0.0.1:8080/api/v1/devices' -TimeoutSec 2).devices
    Write-Host "devices: $($devices.Count)"
    $devices | ForEach-Object {
        $value = $_.data.Sensor.value
        if ($null -ne $value) { Write-Host "  $($_.id) [$value]" } else { Write-Host "  $($_.id)" }
    }
} catch {
    Write-Host 'devices: unavailable'
}

try {
    $tail = Get-Content (Join-Path $RepoRoot 'data\z2m-rs.log') -Tail 200 -ErrorAction SilentlyContinue | Out-String
    if ($tail -match 'herdsman started \(restored\)') {
        Write-Host 'zigbee: z2m-rs restored network'
    } elseif ($tail -match 'Zigbee2MQTT started!') {
        Write-Host 'zigbee: z2m-rs started'
    }
} catch {}
