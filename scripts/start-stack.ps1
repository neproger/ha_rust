param(
    [string]$Z2mDir = 'C:\Users\ASUS\z2m-rs'
)

$ErrorActionPreference = 'Stop'
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$DataDir = Join-Path $RepoRoot 'data'
$ZigbeeData = Join-Path $DataDir 'zigbee2mqtt'
$HomectlDir = Join-Path $RepoRoot 'third_party\homectl'
$HomectlExe = Join-Path $HomectlDir 'target\release\homectl-server.exe'
$HomectlUi = Join-Path $HomectlDir 'ui\dist'
$HomectlData = Join-Path $DataDir 'homectl'
$BrokerExe = Join-Path $RepoRoot 'broker\target\release\mqtt-broker.exe'
$Z2mExe = Join-Path $Z2mDir 'target\debug\z2m-rs.exe'
$BrokerLog = Join-Path $DataDir 'mqtt-broker.log'
$BrokerErr = Join-Path $DataDir 'mqtt-broker.err.log'
$HomectlLog = Join-Path $DataDir 'homectl.log'
$HomectlErr = Join-Path $DataDir 'homectl.err.log'
$Z2mLog = Join-Path $DataDir 'z2m-rs.log'
$Z2mErr = Join-Path $DataDir 'z2m-rs.err.log'
$InfluxDir = Join-Path $DataDir 'influxdb'
$InfluxTokenFile = Join-Path $InfluxDir 'token.txt'
$InfluxLog = Join-Path $DataDir 'influxdb.log'
$InfluxErr = Join-Path $DataDir 'influxdb.err.log'
$TelegrafLog = Join-Path $DataDir 'telegraf.log'
$TelegrafErr = Join-Path $DataDir 'telegraf.err.log'
$TelegrafConf = Join-Path $RepoRoot 'scripts\telegraf.conf'

if (-not (Test-Path $BrokerExe)) { throw "mqtt-broker binary not found: $BrokerExe (run cargo build --release --manifest-path broker/Cargo.toml)" }
if (-not (Test-Path $HomectlExe)) { throw "homectl binary not found: $HomectlExe (build third_party/homectl, see docs/homectl-local-fixes.md)" }
if (-not (Test-Path (Join-Path $HomectlUi 'index.html'))) { throw "homectl UI not built: $HomectlUi (run npm run build in third_party/homectl/ui)" }
if (-not (Test-Path $Z2mExe)) { throw "z2m-rs binary not found: $Z2mExe (build it in $Z2mDir)" }
New-Item -ItemType Directory -Force -Path $DataDir, $ZigbeeData, $HomectlData, $InfluxDir, (Join-Path $ZigbeeData 'external_converters') | Out-Null
$ConverterSrc = Join-Path $RepoRoot 'zigbee\esp32c6-display.js'
if (Test-Path $ConverterSrc) {
    Copy-Item -Force $ConverterSrc (Join-Path $ZigbeeData 'external_converters\esp32c6-display.js')
}

function Find-Tool([string]$Name, [string]$Override, [string]$PackagePattern) {
    if ($Override) { return $Override }
    $command = Get-Command $Name -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    $base = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    $found = Get-ChildItem $base -Directory -Filter $PackagePattern -ErrorAction SilentlyContinue |
        ForEach-Object { Get-ChildItem $_.FullName -Recurse -Depth 5 -File -Filter $Name -ErrorAction SilentlyContinue } |
        Select-Object -First 1
    if ($found) { return $found.FullName }
    return $null
}

$InfluxdExe = Find-Tool 'influxd.exe' $env:INFLUXD_EXE 'InfluxData.InfluxDB.OSS_*'
$InfluxExe = Find-Tool 'influx.exe' $env:INFLUX_EXE 'InfluxData.InfluxDB.CLI_*'
$TelegrafExe = Find-Tool 'telegraf.exe' $env:TELEGRAF_EXE 'InfluxData.Telegraf_*'
if (-not $InfluxdExe) { throw 'influxd.exe not found (winget install InfluxData.InfluxDB.OSS)' }
if (-not $InfluxExe) { throw 'influx.exe not found (winget install InfluxData.InfluxDB.CLI)' }
if (-not $TelegrafExe) { throw 'telegraf.exe not found (winget install InfluxData.Telegraf)' }
if (-not (Test-Path $TelegrafConf)) { throw "Telegraf config not found: $TelegrafConf" }

function Rotate-Log([string]$Path) {
    if (Test-Path $Path) {
        Move-Item -Force -Path $Path -Destination ($Path -replace '\.log$', '.prev.log')
    }
}

function Test-Tcp([int]$Port) {
    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        $task = $client.ConnectAsync('127.0.0.1', $Port)
        return $task.Wait(500) -and $client.Connected
    } catch {
        return $false
    } finally {
        $client.Dispose()
    }
}

if (-not (Test-Tcp 1883)) {
    Rotate-Log $BrokerLog
    Rotate-Log $BrokerErr
    $broker = Start-Process -FilePath $BrokerExe -WorkingDirectory $DataDir -WindowStyle Hidden `
        -RedirectStandardOutput $BrokerLog -RedirectStandardError $BrokerErr -PassThru
    Write-Host "Started mqtt-broker (PID $($broker.Id)), waiting for 127.0.0.1:1883..."
    $ready = $false
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 300
        if (Test-Tcp 1883) { $ready = $true; break }
    }
    if (-not $ready) { throw "mqtt-broker did not open 127.0.0.1:1883; see $BrokerLog / $BrokerErr" }
} else {
    Write-Host 'MQTT broker already listening on 127.0.0.1:1883.'
}

if (-not (Test-Tcp 8086)) {
    Rotate-Log $InfluxLog
    Rotate-Log $InfluxErr
    $env:INFLUXD_HTTP_BIND_ADDRESS = '127.0.0.1:8086'
    $env:INFLUXD_BOLT_PATH = Join-Path $InfluxDir 'influxd.bolt'
    $env:INFLUXD_ENGINE_PATH = Join-Path $InfluxDir 'engine'
    $env:INFLUXD_REPORTING_DISABLED = 'true'
    $influxd = Start-Process -FilePath $InfluxdExe -WorkingDirectory $InfluxDir -WindowStyle Hidden `
        -RedirectStandardOutput $InfluxLog -RedirectStandardError $InfluxErr -PassThru
    $env:INFLUXD_HTTP_BIND_ADDRESS = $null
    $env:INFLUXD_BOLT_PATH = $null
    $env:INFLUXD_ENGINE_PATH = $null
    $env:INFLUXD_REPORTING_DISABLED = $null
    Write-Host "Started influxdb (PID $($influxd.Id)), waiting for 127.0.0.1:8086..."
    $ready = $false
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 300
        if (Test-Tcp 8086) { $ready = $true; break }
    }
    if (-not $ready) { throw "influxdb did not open 127.0.0.1:8086; see $InfluxLog / $InfluxErr" }
} else {
    Write-Host 'influxdb already listening on 127.0.0.1:8086.'
}

if (-not (Test-Path $InfluxTokenFile)) {
    $influxToken = -join (1..32 | ForEach-Object { '{0:x2}' -f (Get-Random -Minimum 0 -Maximum 256) })
    Set-Content -Path $InfluxTokenFile -Value $influxToken -NoNewline -Encoding ascii
} else {
    $influxToken = (Get-Content $InfluxTokenFile -Raw).Trim()
}
$setupAllowed = $false
try {
    $setupAllowed = [bool](Invoke-RestMethod 'http://127.0.0.1:8086/api/v2/setup' -TimeoutSec 3).allowed
} catch {}
if ($setupAllowed) {
    & $InfluxExe setup --host 'http://127.0.0.1:8086' --org 'influxdata' --bucket 'home' `
        --token $influxToken --username 'homectl' --password 'homectl-local-password' --force | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'influxdb initial setup failed' }
    Write-Host 'Initialized InfluxDB organization influxdata, bucket home.'
}

if (-not (Get-Process telegraf -ErrorAction SilentlyContinue)) {
    Rotate-Log $TelegrafLog
    Rotate-Log $TelegrafErr
    $env:INFLUX_TOKEN = $influxToken
    $telegraf = Start-Process -FilePath $TelegrafExe -ArgumentList @('--config', $TelegrafConf) `
        -WorkingDirectory $DataDir -WindowStyle Hidden `
        -RedirectStandardOutput $TelegrafLog -RedirectStandardError $TelegrafErr -PassThru
    $env:INFLUX_TOKEN = $null
    Start-Sleep -Milliseconds 500
    if ($telegraf.HasExited) { throw "telegraf exited; see $TelegrafLog / $TelegrafErr" }
    Write-Host "Started telegraf (PID $($telegraf.Id))."
} else {
    Write-Host 'telegraf already running.'
}

if (-not (Get-Process homectl-server -ErrorAction SilentlyContinue)) {
    Rotate-Log $HomectlLog
    Rotate-Log $HomectlErr
    $env:HOMECTL_UI_DIST_DIR = $HomectlUi
    $env:PORT = '8080'
    $env:DATABASE_URL = "sqlite://$($HomectlData -replace '\\', '/')/homectl.db?mode=rwc"
    $env:INFLUX_URL = 'http://127.0.0.1:8086'
    $env:INFLUX_TOKEN = $influxToken
    $env:RUST_LOG = 'homectl_server=info'
    $homectl = Start-Process -FilePath $HomectlExe -WorkingDirectory $HomectlData -WindowStyle Hidden `
        -RedirectStandardOutput $HomectlLog -RedirectStandardError $HomectlErr -PassThru
    $env:HOMECTL_UI_DIST_DIR = $null
    $env:PORT = $null
    $env:DATABASE_URL = $null
    $env:INFLUX_URL = $null
    $env:INFLUX_TOKEN = $null
    $env:RUST_LOG = $null
    Write-Host "Started homectl (PID $($homectl.Id)), waiting for /health/ready..."
    $ready = $false
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 500
        try {
            $response = Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:8080/health/ready' -TimeoutSec 2
            if ($response.StatusCode -eq 200) { $ready = $true; break }
        } catch {}
    }
    if (-not $ready) { throw "homectl did not become ready; see $HomectlLog / $HomectlErr" }
} else {
    Write-Host 'homectl already running.'
}

if (-not (Get-Process z2m-rs -ErrorAction SilentlyContinue)) {
    Rotate-Log $Z2mLog
    Rotate-Log $Z2mErr
    $env:ZIGBEE2MQTT_DATA = $ZigbeeData
    $env:Z2M_CONVERTER_LAZY = '1'
    $env:Z2M_CONVERTER_TRANSPORT = 'endpoint'
    $env:Z2M_CONVERTER_ARTIFACT_DIR = Join-Path $DataDir 'z2m-artifact'
    $env:Z2M_CONVERTER_HERDSMAN_DIR = Join-Path $DataDir 'z2m-herdsman'
    $env:Z2M_CONVERTER_CACHE_DIR = Join-Path $DataDir 'z2m-state\cache'
    $env:Z2M_CONVERTER_RUNTIME_DIR = Join-Path $DataDir 'z2m-state\runtime'
    $env:Z2M_CONVERTER_FETCH = 'https'
    $env:Z2M_CONVERTER_ALLOW_NETWORK = '1'
    $env:Z2M_ONBOARD_NO_SERVER = '1'
    $env:RUST_LOG = 'ziggurat_driver=info'
    $z2m = Start-Process -FilePath $Z2mExe -WorkingDirectory $Z2mDir -WindowStyle Hidden `
        -RedirectStandardOutput $Z2mLog -RedirectStandardError $Z2mErr -PassThru
    foreach ($var in @(
        'ZIGBEE2MQTT_DATA', 'Z2M_CONVERTER_LAZY', 'Z2M_CONVERTER_TRANSPORT',
        'Z2M_CONVERTER_ARTIFACT_DIR', 'Z2M_CONVERTER_HERDSMAN_DIR',
        'Z2M_CONVERTER_CACHE_DIR', 'Z2M_CONVERTER_RUNTIME_DIR',
        'Z2M_CONVERTER_FETCH', 'Z2M_CONVERTER_ALLOW_NETWORK',
        'Z2M_ONBOARD_NO_SERVER', 'RUST_LOG'
    )) {
        Remove-Item "Env:$var" -ErrorAction SilentlyContinue
    }
    Write-Host "Started z2m-rs (PID $($z2m.Id)), waiting for startup..."
    $started = $false
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 500
        if (Test-Path $Z2mLog) {
            $tail = Get-Content $Z2mLog -Tail 30 -ErrorAction SilentlyContinue
            if ($tail -match 'Zigbee2MQTT started!') { $started = $true; break }
        }
        if ($z2m.HasExited) { break }
    }
    if (-not $started) { Write-Warning "z2m-rs did not report 'Zigbee2MQTT started!'; see $Z2mLog / $Z2mErr" }
} else {
    Write-Host 'z2m-rs already running.'
}

& (Join-Path $PSScriptRoot 'status-stack.ps1')
