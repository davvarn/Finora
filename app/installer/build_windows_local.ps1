# Builds Finora for Windows (x64) locally and packages both:
# 1) dist\Finora-Windows-x64-Portable.zip
# 2) dist\Finora-Windows-x64-Setup.exe (if Inno Setup 6 is installed)

$ErrorActionPreference = "Stop"
$AppRoot = Split-Path -Parent $PSScriptRoot
$RepoRoot = Split-Path -Parent $AppRoot
$DistDir = Join-Path $RepoRoot "dist"

New-Item -ItemType Directory -Force -Path $DistDir | Out-Null

Write-Host "==> Building Finora Windows Release..." -ForegroundColor Cyan
Set-Location $AppRoot
flutter pub get
flutter build windows --release

$ReleaseDir = Join-Path $AppRoot "build\windows\x64\runner\Release"
if (-not (Test-Path (Join-Path $ReleaseDir "Finora.exe"))) {
    Write-Error "Build failed or Windows Developer Mode is not enabled. Run 'start ms-settings:developers' and enable Developer Mode."
    exit 1
}

# 1. Create Portable ZIP
$ZipPath = Join-Path $DistDir "Finora-Windows-x64-Portable.zip"
if (Test-Path $ZipPath) { Remove-Item $ZipPath -Force }
Write-Host "==> Packaging Portable ZIP: $ZipPath" -ForegroundColor Cyan
Compress-Archive -Path "$ReleaseDir\*" -DestinationPath $ZipPath -CompressionLevel Optimal

# 2. Build Setup.exe via Inno Setup 6 (if installed)
$IsccCandidates = @(
    "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
    "C:\Program Files\Inno Setup 6\ISCC.exe",
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
)
$Iscc = $IsccCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1

if ($Iscc) {
    Write-Host "==> Building Windows Setup.exe with Inno Setup..." -ForegroundColor Cyan
    & $Iscc (Join-Path $PSScriptRoot "windows_installer.iss")
    Write-Host "==> Created installer: $(Join-Path $DistDir 'Finora-Windows-x64-Setup.exe')" -ForegroundColor Green
} else {
    Write-Host "==> Note: Install Inno Setup 6 (winget install JRSoftware.InnoSetup) to also generate Finora-Windows-x64-Setup.exe locally." -ForegroundColor Yellow
}

Write-Host "==> Done! Output files are in: $DistDir" -ForegroundColor Green
