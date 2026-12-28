param([string]$TargetPath)
$ErrorActionPreference = 'Stop'

$aliases = @{
    "win_flex.exe" = "flex.exe"
    "win_bison.exe" = "bison.exe"
}

foreach ($sourceName in $aliases.Keys) {
    $sourcePath = Join-Path $TargetPath $sourceName
    $destPath = Join-Path $TargetPath $aliases[$sourceName]

    if (-not (Test-Path $sourcePath)) {
        Write-Host "Error: $sourceName not found at $sourcePath" -ForegroundColor Red
        exit 1
    }

    Copy-Item -Path $sourcePath -Destination $destPath -Force
    Write-Host "Created alias: $($aliases[$sourceName])"
}
