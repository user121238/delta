param(
    [string]$OutDir = "dist/pbem00-delta",
    [string]$Runtime = "linux-arm64"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
try {
    Write-Host "[1/3] Building frontend into wwwroot..."
    npm --prefix frontend run build
    if ($LASTEXITCODE -ne 0) { throw "Frontend build failed" }

    $target = Join-Path $root $OutDir
    $publishDir = Join-Path $target "publish"
    if (Test-Path $target) { Remove-Item -Recurse -Force $target }
    New-Item -ItemType Directory -Path $publishDir -Force | Out-Null

    Write-Host "[2/3] Publishing .NET 10 ($Runtime, framework-dependent)..."
    dotnet publish backend/Delta.Api/Delta.Api.csproj -c Release -r $Runtime --no-self-contained -o $publishDir --nologo
    if ($LASTEXITCODE -ne 0) { throw "Backend publish failed" }

    Write-Host "[3/3] Staging lightweight Docker deployment files in $OutDir..."
    Copy-Item "Dockerfile.prebuilt" (Join-Path $target "Dockerfile")
    Copy-Item "docker-compose.yml" (Join-Path $target "docker-compose.yml")
    if (Test-Path ".env") {
        Copy-Item ".env" (Join-Path $target ".env")
    } else {
        Copy-Item ".env.example" (Join-Path $target ".env")
    }

    $dataDir = Join-Path $target "data"
    New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
    if (Test-Path "backend/Delta.Api/Data/delta.db") {
        Write-Host "    Including existing delta.db & uploads into data/ (checkpointing WAL first)..."
        python -c "import sqlite3; c=sqlite3.connect('backend/Delta.Api/Data/delta.db'); c.execute('PRAGMA wal_checkpoint(TRUNCATE)'); c.close()"
        Copy-Item "backend/Delta.Api/Data/delta.db" (Join-Path $dataDir "delta.db")
        if (Test-Path "backend/Delta.Api/Data/uploads") {
            Copy-Item "backend/Delta.Api/Data/uploads" (Join-Path $dataDir "uploads") -Recurse
        }
    }

    Write-Host "`nDone! Copy '$OutDir' to /root/delta on PBEM00 and run: cd /root/delta && docker compose up -d --build"
}
finally {
    Pop-Location
}
