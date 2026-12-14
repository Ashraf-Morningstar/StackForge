<#
.SYNOPSIS
    Packages cross-platform StackForge releases (Windows, macOS/Linux, Universal) with SHA256SUMS.txt
#>
param(
    [string]$Version = "1.0.0"
)

$ErrorActionPreference = 'Stop'
$RootDir = Split-Path -Parent $PSScriptRoot
$ReleasesDir = Join-Path $RootDir "releases"
$StageDir = Join-Path $ReleasesDir "stage"

if (Test-Path $StageDir) { Remove-Item $StageDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $ReleasesDir, $StageDir | Out-Null

function Copy-RepoFiles {
    param([string]$Dest, [string]$Platform)
    New-Item -ItemType Directory -Force -Path $Dest | Out-Null
    foreach ($dir in @("assets", "learning-app", "mobile-android", "scripts", "templates")) {
        $srcDir = Join-Path $RootDir $dir
        $dstDir = Join-Path $Dest $dir
        if (Test-Path $srcDir) {
            robocopy $srcDir $dstDir /E /XJ /R:1 /W:1 /XD node_modules data .next dist /XF *.log | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "robocopy failed for $dir with exit $LASTEXITCODE" }
        }
    }
    Copy-Item (Join-Path $RootDir "README.md") $Dest -Force
    if ($Platform -eq "win" -or $Platform -eq "universal") {
        foreach ($f in @("Start-StackForge.bat", "Start-FullStack-Setup.bat", "Launch-Learning-Studio.bat")) {
            if (Test-Path (Join-Path $RootDir $f)) { Copy-Item (Join-Path $RootDir $f) $Dest -Force }
        }
    }
    if ($Platform -eq "unix" -or $Platform -eq "universal") {
        Copy-Item (Join-Path $RootDir "Start-StackForge-Unix.sh") $Dest -Force
    }
}

# 1. Windows Release ZIP
$winStage = Join-Path $StageDir "StackForge-v$Version-windows"
Copy-RepoFiles -Dest $winStage -Platform "win"
$winZip = Join-Path $ReleasesDir "StackForge-v$Version-windows.zip"
if (Test-Path $winZip) { Remove-Item $winZip -Force }
Compress-Archive -Path "$winStage\*" -DestinationPath $winZip -Force

# 2. macOS / Linux Release TAR.GZ
$unixStage = Join-Path $StageDir "StackForge-v$Version-macos-linux"
Copy-RepoFiles -Dest $unixStage -Platform "unix"
$unixTar = Join-Path $ReleasesDir "StackForge-v$Version-macos-linux.tar.gz"
if (Test-Path $unixTar) { Remove-Item $unixTar -Force }
& tar.exe -czf $unixTar -C $StageDir "StackForge-v$Version-macos-linux"

# 3. Universal Cross-Platform Release ZIP
$uniStage = Join-Path $StageDir "StackForge-v$Version-universal"
Copy-RepoFiles -Dest $uniStage -Platform "universal"
$uniZip = Join-Path $ReleasesDir "StackForge-v$Version-universal.zip"
if (Test-Path $uniZip) { Remove-Item $uniZip -Force }
Compress-Archive -Path "$uniStage\*" -DestinationPath $uniZip -Force

Remove-Item $StageDir -Recurse -Force

# Checksums
$sumsFile = Join-Path $ReleasesDir "SHA256SUMS.txt"
Get-ChildItem $ReleasesDir -File | Where-Object { $_.Name -ne "SHA256SUMS.txt" } | ForEach-Object {
    $h = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower()
    "$h  $($_.Name)"
} | Set-Content -Path $sumsFile -Encoding ASCII

Write-Host "Built release artifacts in $ReleasesDir" -ForegroundColor Green
Get-ChildItem $ReleasesDir -File | Select-Object Name, Length | Format-Table -AutoSize
$global:LASTEXITCODE = 0
exit 0
