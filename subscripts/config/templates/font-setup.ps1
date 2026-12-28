#Requires -Version 5.1
param(
    [Parameter(Mandatory = $true)]
    [string]$TargetPath
)

$targetFonts = @(
    @{
        FileName = "UDEVGothicHSRFJPDOCEM-Bold.ttf"
        RegistryName = "UDEV Gothic HSRFJPDOCEM Bold (TrueType)"
    },
    @{
        FileName = "UDEVGothicHSRFJPDOCEM-BoldItalic.ttf"
        RegistryName = "UDEV Gothic HSRFJPDOCEM BoldItalic (TrueType)"
    },
    @{
        FileName = "UDEVGothicHSRFJPDOCEM-Italic.ttf"
        RegistryName = "UDEV Gothic HSRFJPDOCEM Italic (TrueType)"
    },
    @{
        FileName = "UDEVGothicHSRFJPDOCEM-Regular.ttf"
        RegistryName = "UDEV Gothic HSRFJPDOCEM Regular (TrueType)"
    }
)

Write-Host "Running font post-setup..."

# 必要なファイルだけを、展開の処理 (packages.psd1 の FilePattern と Flatten) が置きます。利用者のファイルがあり得るため、ここでは何も消しません。
foreach ($font in $targetFonts) {
    if (-not (Test-Path -LiteralPath (Join-Path $TargetPath $font.FileName) -PathType Leaf)) {
        Write-Host "Error: Font file not found: $($font.FileName)" -ForegroundColor Red
        exit 1
    }
}

$regPath = "HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts"
if (-not (Test-Path $regPath)) {
    New-Item -Path $regPath -Force -ErrorAction Stop | Out-Null
}

foreach ($font in $targetFonts) {
    $fullPath = Join-Path $TargetPath $font.FileName
    Set-ItemProperty -Path $regPath -Name $font.RegistryName -Value $fullPath -ErrorAction Stop
    Write-Host "Registered: $($font.RegistryName)"
}

Write-Host "Font post-setup completed."
