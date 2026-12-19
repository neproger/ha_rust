# Build (and optionally flash) the Ziggurat + OpenThread RCP firmware for ESP32-C6.
# Usage: .\esp32\build.ps1            # build only
#        .\esp32\build.ps1 -Port COM11 # build and flash
param([string]$Port)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$zig  = Join-Path $here 'ziggurat'
$fw   = Join-Path $zig 'firmwares\esp32-c6'

if (-not (Test-Path (Join-Path $zig 'crates\ziggurat-ot\Cargo.toml'))) {
    throw "ziggurat source not found in $zig (clone zigpy/ziggurat at 86662bd)"
}

# Locate an installed ESP-IDF (v6.1 was used to test this script).
$idf = $env:IDF_PATH
if (-not ($idf -and (Test-Path (Join-Path $idf 'export.ps1')))) {
    $idf = Join-Path $HOME '.espressif\esp-idf\v6.1'
}
if (-not (Test-Path (Join-Path $idf 'export.ps1'))) {
    throw "ESP-IDF not found; set IDF_PATH to an ESP-IDF checkout"
}

try {
    # 1. Ziggurat stack as a RISC-V staticlib.
    rustup target add riscv32imac-unknown-none-elf | Out-Null
    Push-Location (Join-Path $zig 'crates\ziggurat-ot')
    try {
        cargo build --release --target riscv32imac-unknown-none-elf --features esp-idf
        if ($LASTEXITCODE -ne 0) { throw "cargo build failed" }
    } finally { Pop-Location }

    # 2. Project-local patched copy of the IDF openthread component.
    $otSrc = Join-Path $idf 'components\openthread'
    $otDst = Join-Path $fw 'components\openthread'
    if (Test-Path $otDst) {
        # Remove junctions without recursing into the IDF tree.
        Get-ChildItem $otDst -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } |
            ForEach-Object { [IO.Directory]::Delete($_.FullName) }
        Remove-Item -Recurse -Force $otDst
    }
    New-Item -ItemType Directory -Force $otDst | Out-Null
    Get-ChildItem $otSrc | ForEach-Object {
        if ($_.Name -in 'openthread', 'lib') {
            New-Item -ItemType Junction -Path (Join-Path $otDst $_.Name) -Target $_.FullName | Out-Null
        } else {
            Copy-Item $_.FullName (Join-Path $otDst $_.Name) -Recurse -Force
        }
    }
    Get-ChildItem (Join-Path $fw 'patches\*.patch') | Sort-Object Name | ForEach-Object {
        Push-Location $otDst
        try {
            git apply -p1 $_.FullName
            if ($LASTEXITCODE -ne 0) { throw "patch failed: $($_.Name)" }
        } finally { Pop-Location }
    }
    Copy-Item (Join-Path $zig 'firmwares\glue\ziggurat_ncp.cpp') (Join-Path $otDst 'src\ncp\esp_openthread_ncp_hdlc.cpp') -Force
    Copy-Item (Join-Path $zig 'firmwares\glue\ziggurat_glue.cpp') (Join-Path $otDst 'src\ncp\ziggurat_glue.cpp') -Force

    # 3. ESP-IDF build (and optional flash).
    . (Join-Path $idf 'export.ps1') | Out-Null
    Push-Location $fw
    try {
        if (-not (Test-Path 'sdkconfig')) {
            idf.py set-target esp32c6
            if ($LASTEXITCODE -ne 0) { throw "idf.py set-target failed" }
        }
        idf.py build
        if ($LASTEXITCODE -ne 0) { throw "idf.py build failed" }
        if ($Port) {
            idf.py -p $Port flash
            if ($LASTEXITCODE -ne 0) { throw "idf.py flash failed" }
        }
    } finally { Pop-Location }

    Write-Host "Firmware: $(Join-Path $fw 'build\ziggurat_rcp.bin')"
} catch {
    Write-Error $_
    exit 1
}
