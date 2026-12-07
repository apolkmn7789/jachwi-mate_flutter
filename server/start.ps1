$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$driver = Join-Path $project '.tooling/java/sqlite-jdbc-3.51.3.0.jar'
$checksum = '3684AC5E9BD893CBE68EB0AC1708343F66BE829B1D2B5AB317E783D05ACD5AEF'
if (!(Test-Path -LiteralPath $driver)) {
    New-Item -Force -ItemType Directory -Path (Split-Path -Parent $driver) | Out-Null
    $download = "$driver.download"
    Invoke-WebRequest -TimeoutSec 60 -Uri 'https://repo.maven.apache.org/maven2/org/xerial/sqlite-jdbc/3.51.3.0/sqlite-jdbc-3.51.3.0.jar' -OutFile $download
    if ((Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash -ne $checksum) {
        throw 'SQLite JDBC download checksum mismatch'
    }
    Move-Item -LiteralPath $download -Destination $driver
}
if ((Get-FileHash -LiteralPath $driver -Algorithm SHA256).Hash -ne $checksum) {
    throw 'SQLite JDBC checksum mismatch'
}
Push-Location $project
try {
    & java -cp $driver server/StockServer.java
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
