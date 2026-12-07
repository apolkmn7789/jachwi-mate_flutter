$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
function Get-VerifiedJar($artifact, $checksum) {
    $jar = Join-Path $project ('.tooling/java/' + ($artifact.Split('/')[-1]))
    if (!(Test-Path -LiteralPath $jar)) {
        New-Item -Force -ItemType Directory -Path (Split-Path -Parent $jar) | Out-Null
        $download = "$jar.$PID.download"
        try {
            Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 -Uri "https://repo.maven.apache.org/maven2/$artifact" -OutFile $download
            if ((Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash -ne $checksum) {
                throw "Download checksum mismatch for $artifact"
            }
            Move-Item -Force -LiteralPath $download -Destination $jar
        } finally {
            if (Test-Path -LiteralPath $download) { Remove-Item -LiteralPath $download }
        }
    }
    if ((Get-FileHash -LiteralPath $jar -Algorithm SHA256).Hash -ne $checksum) {
        throw "Checksum mismatch for $jar"
    }
    return $jar
}
$driver = Get-VerifiedJar 'org/xerial/sqlite-jdbc/3.51.3.0/sqlite-jdbc-3.51.3.0.jar' '3684AC5E9BD893CBE68EB0AC1708343F66BE829B1D2B5AB317E783D05ACD5AEF'
$gson = Get-VerifiedJar 'com/google/code/gson/gson/2.13.2/gson-2.13.2.jar' 'DD0CE1B55A3ED2080CB70F9C655850CDA86C206862310009DCB5E5C95265A5E0'
Push-Location $project
try {
    $classes = Join-Path $project '.tooling/java/classes'
    New-Item -Force -ItemType Directory -Path $classes | Out-Null
    $separator = [IO.Path]::PathSeparator
    $classpath = "$driver$separator$gson"
    $sources = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'src') -Recurse -Filter '*.java' -File |
        Select-Object -ExpandProperty FullName)
    & javac -encoding UTF-8 --release 21 -cp $classpath -d $classes @sources
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & java -cp "$classes$separator$classpath" jachwimate.Server
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
