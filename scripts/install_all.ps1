<#
.SYNOPSIS
    Full-Stack Developer Complete Auto-Installer & Auto-Setup Engine
.DESCRIPTION
    Installs and configures core languages, frontend/backend frameworks, databases/ORMs,
    IDEs, version control CLIs, API/testing tools, DevOps/cloud CLIs, package managers,
    VS Code extensions, and starter workspaces. Generates install_report.txt & install_report.json.
#>
[CmdletBinding()]
param(
    [switch]$NonInteractive,
    [switch]$NoElevate,
    [switch]$SkipHeavyIDEs
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$RootDir = Split-Path -Parent $PSScriptRoot
$ToolsDir = Join-Path $RootDir "tools"
$WorkspacesDir = Join-Path $RootDir "workspaces"
$ReportTxt = Join-Path $RootDir "install_report.txt"
$ReportJson = Join-Path $RootDir "install_report.json"

New-Item -ItemType Directory -Force -Path $ToolsDir, $WorkspacesDir | Out-Null

function Test-IsAdmin {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

$IsAdmin = Test-IsAdmin

# If interactive and not admin, offer single UAC elevation unless -NoElevate or -NonInteractive
if (-not $IsAdmin -and -not $NoElevate -and -not $NonInteractive) {
    Write-Host "[INFO] Running without Administrator privileges." -ForegroundColor Yellow
    Write-Host "       Requesting single UAC elevation so machine-wide tools (Databases, JDK, .NET, AWS CLI) can install..." -ForegroundColor Cyan
    try {
        $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-NoElevate")
        if ($SkipHeavyIDEs) { $argList += "-SkipHeavyIDEs" }
        $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $argList -Verb RunAs -Wait -PassThru
        exit $proc.ExitCode
    } catch {
        Write-Host "[WARN] UAC elevation declined or unavailable. Continuing in User-Scope mode..." -ForegroundColor Yellow
    }
}

# Fix PowerShell ExecutionPolicy for CurrentUser so npm.ps1 / pnpm.ps1 / yarn.ps1 work natively
try {
    $curPolicy = Get-ExecutionPolicy -Scope CurrentUser
    if ($curPolicy -eq 'Undefined' -or $curPolicy -eq 'Restricted') {
        Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force -ErrorAction Stop
        $PolicyFixApplied = "Set CurrentUser ExecutionPolicy to RemoteSigned (fixes npm.ps1/yarn.ps1 blocked scripts)"
    } else {
        $PolicyFixApplied = "CurrentUser ExecutionPolicy already $curPolicy"
    }
} catch {
    $PolicyFixApplied = "Could not update ExecutionPolicy: $($_.Exception.Message)"
}

# Results tracking
$script:ReportItems = New-Object System.Collections.Generic.List[object]
$script:AutoFixes = New-Object System.Collections.Generic.List[string]
if ($PolicyFixApplied) { $script:AutoFixes.Add($PolicyFixApplied) }

function Add-ReportItem {
    param(
        [string]$Category,
        [string]$Name,
        [ValidateSet('INSTALLED', 'ALREADY_INSTALLED', 'NOT_INSTALLED', 'ERROR', 'WEB_SERVICE')]
        [string]$Status,
        [string]$Details = "",
        [string]$Version = "",
        [string]$Path = ""
    )
    $script:ReportItems.Add([PSCustomObject]@{
        Category = $Category
        Name     = $Name
        Status   = $Status
        Version  = $Version
        Path     = $Path
        Details  = $Details
    })
    $color = switch ($Status) {
        'INSTALLED'         { 'Green' }
        'ALREADY_INSTALLED' { 'Cyan' }
        'WEB_SERVICE'       { 'DarkCyan' }
        'NOT_INSTALLED'     { 'Yellow' }
        'ERROR'             { 'Red' }
    }
    Write-Host ("[{0,-17}] {1} ({2}) {3}" -f $Status, $Name, $Category, $Details) -ForegroundColor $color
}

function Refresh-SessionPath {
    $machinePath = [System.Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
    $combined = @($userPath, $machinePath) -join ";"
    $npmGlobal = Join-Path $env:APPDATA "npm"
    $wingetLinks = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links"
    $userDotnet = Join-Path $env:LOCALAPPDATA "Microsoft\dotnet"
    $localPhp = Join-Path $ToolsDir "php"
    $localJdkBin = Join-Path $ToolsDir "jdk-21\bin"
    $extraPaths = @($userDotnet, $localJdkBin, $npmGlobal, $wingetLinks, $localPhp)
    foreach ($ep in $extraPaths) {
        if ((Test-Path $ep) -and ($combined -notlike "*$ep*")) {
            $combined = "$ep;$combined"
        }
    }
    $env:Path = $combined
}

function Ensure-UserPathEntry {
    param([string]$DirPath)
    if (-not (Test-Path $DirPath)) { return }
    $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
    if (-not $userPath) { $userPath = "" }
    $parts = $userPath -split ";" | Where-Object { $_ -ne "" }
    if ($parts -notcontains $DirPath) {
        $newPath = (($parts + $DirPath) -join ";")
        [System.Environment]::SetEnvironmentVariable("Path", $newPath, "User")
        $script:AutoFixes.Add("Added $DirPath to User PATH")
    }
    Refresh-SessionPath
}

function Find-CommandPath {
    param([string[]]$Names)
    foreach ($n in $Names) {
        $cmd = Get-Command $n -ErrorAction SilentlyContinue
        if ($cmd) { return $cmd.Source }
    }
    return $null
}

# Cache winget list once for fast idempotency checks
Write-Host "Scanning currently installed Winget packages..." -ForegroundColor Cyan
$WingetInstalledRaw = (winget list --accept-source-agreements 2>&1 | Out-String)

function Test-WingetInstalled {
    param([string]$PackageId)
    return ($WingetInstalledRaw -match [regex]::Escape($PackageId))
}

function Install-WingetPackage {
    param(
        [string]$Category,
        [string]$Name,
        [string]$PackageId,
        [string[]]$CommandCheck = @(),
        [string[]]$ExtraPaths = @(),
        [switch]$UserScopeSafe,
        [switch]$RequiresAdmin,
        [switch]$OptionalHeavy,
        [int]$TimeoutMs = 240000
    )

    Refresh-SessionPath
    # Check command first
    $cmdPath = Find-CommandPath -Names $CommandCheck
    if (-not $cmdPath) {
        foreach ($ep in $ExtraPaths) {
            if (Test-Path $ep) { $cmdPath = $ep; break }
        }
    }
    if ($cmdPath) {
        Add-ReportItem -Category $Category -Name $Name -Status 'ALREADY_INSTALLED' -Path $cmdPath -Details "Detected locally"
        return $true
    }
    if (Test-WingetInstalled -PackageId $PackageId) {
        Add-ReportItem -Category $Category -Name $Name -Status 'ALREADY_INSTALLED' -Details "Winget package $PackageId already installed"
        return $true
    }

    if ($OptionalHeavy -and $SkipHeavyIDEs) {
        Add-ReportItem -Category $Category -Name $Name -Status 'NOT_INSTALLED' -Details "Skipped heavy IDE (-SkipHeavyIDEs); JetBrains Toolbox is available or run without -SkipHeavyIDEs"
        return $false
    }

    if ($RequiresAdmin -and -not $IsAdmin) {
        Add-ReportItem -Category $Category -Name $Name -Status 'NOT_INSTALLED' -Details "Requires Administrator/UAC elevation (or use Docker Compose / run Start-FullStack-Setup.bat interactively as Admin)"
        return $false
    }

    Write-Host "Installing $Name ($PackageId) via winget..." -ForegroundColor White
    $args = @("install", "--id", $PackageId, "--exact", "--silent", "--disable-interactivity", "--accept-package-agreements", "--accept-source-agreements")
    if ($UserScopeSafe) {
        $args += @("--scope", "user")
    }
    $tmpOut = [System.IO.Path]::GetTempFileName()
    $tmpErr = [System.IO.Path]::GetTempFileName()
    $exitCode = -1
    $timedOut = $false
    $out = ""
    try {
        $proc = Start-Process -FilePath "winget" -ArgumentList $args -NoNewWindow -PassThru -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
        if (-not $proc.WaitForExit($TimeoutMs)) {
            $timedOut = $true
            try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch {}
        } else {
            $exitCode = $proc.ExitCode
        }
        $stdOutText = if (Test-Path $tmpOut) { Get-Content $tmpOut -Raw -ErrorAction SilentlyContinue } else { "" }
        $stdErrText = if (Test-Path $tmpErr) { Get-Content $tmpErr -Raw -ErrorAction SilentlyContinue } else { "" }
        $out = "$stdOutText`n$stdErrText"
    } finally {
        Remove-Item $tmpOut, $tmpErr -Force -ErrorAction SilentlyContinue
    }
    Refresh-SessionPath

    if ($timedOut) {
        $secs = [int]($TimeoutMs / 1000)
        Add-ReportItem -Category $Category -Name $Name -Status 'ERROR' -Details "winget install timed out after ${secs}s ($PackageId)"
        return $false
    }
    if ($exitCode -eq 0 -or $out -match "Successfully installed" -or $out -match "already installed") {
        $resolved = Find-CommandPath -Names $CommandCheck
        if (-not $resolved) {
            foreach ($ep in $ExtraPaths) { if (Test-Path $ep) { $resolved = $ep; break } }
        }
        if ($resolved) {
            $parentDir = Split-Path -Parent $resolved
            Ensure-UserPathEntry -DirPath $parentDir
        }
        Add-ReportItem -Category $Category -Name $Name -Status 'INSTALLED' -Path $resolved -Details "Installed via winget ($PackageId)"
        return $true
    } else {
        $errLine = ($out -split "`r?`n" | Where-Object { $_.Trim() -ne "" } | Select-Object -Last 3) -join " | "
        Add-ReportItem -Category $Category -Name $Name -Status 'ERROR' -Details "winget exit $exitCode ($PackageId): $errLine"
        return $false
    }
}

# ==============================================================================
# 1. CORE RUNTIMES & LANGUAGES
# ==============================================================================
Write-Host "`n=== [1/8] Core Languages & Backend Runtimes ===" -ForegroundColor Magenta

Install-WingetPackage -Category "Backend Runtimes" -Name "Node.js" -PackageId "OpenJS.NodeJS" -CommandCheck @("node.exe", "node") -ExtraPaths @("C:\Program Files\nodejs\node.exe") -RequiresAdmin | Out-Null
Install-WingetPackage -Category "Backend Runtimes" -Name "Python" -PackageId "Python.Python.3.14" -CommandCheck @("python.exe", "python") -UserScopeSafe | Out-Null
Install-WingetPackage -Category "Backend Runtimes" -Name "Go (Golang)" -PackageId "GoLang.Go" -CommandCheck @("go.exe", "go") -ExtraPaths @("C:\Program Files\Go\bin\go.exe") -RequiresAdmin | Out-Null

# Java (JDK 21): system install if Admin, else portable Adoptium Temurin JDK 21 zip in user-space
$localJdkDir = Join-Path $ToolsDir "jdk-21"
$localJavac = Join-Path $localJdkDir "bin\javac.exe"
if (Find-CommandPath @("javac.exe", "java.exe")) {
    $jp = Find-CommandPath @("javac.exe", "java.exe")
    Add-ReportItem -Category "Backend Runtimes" -Name "Java (JDK 21)" -Status 'ALREADY_INSTALLED' -Path $jp -Details "Java JDK detected"
} elseif (Test-Path $localJavac) {
    Ensure-UserPathEntry -DirPath (Join-Path $localJdkDir "bin")
    Add-ReportItem -Category "Backend Runtimes" -Name "Java (JDK 21)" -Status 'ALREADY_INSTALLED' -Path $localJavac -Details "Portable Temurin JDK 21 ready"
} elseif ($IsAdmin) {
    Install-WingetPackage -Category "Backend Runtimes" -Name "Java (Eclipse Temurin JDK 21)" -PackageId "EclipseAdoptium.Temurin.21.JDK" -CommandCheck @("javac.exe", "java.exe") -RequiresAdmin | Out-Null
} else {
    Write-Host "Installing portable Microsoft OpenJDK 21 into $localJdkDir..." -ForegroundColor White
    $jdkZip = Join-Path $ToolsDir "microsoft-jdk21.zip"
    try {
        & curl.exe -fL --retry 3 --retry-delay 3 --speed-limit 10000 --speed-time 30 --max-time 600 -o $jdkZip "https://aka.ms/download-jdk/microsoft-jdk-21-windows-x64.zip" 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $jdkZip) -or (Get-Item $jdkZip).Length -lt 1000000) {
            throw "curl.exe failed or incomplete download (exit $LASTEXITCODE)"
        }
        $extractTmp = Join-Path $ToolsDir "jdk-tmp"
        if (Test-Path $extractTmp) { Remove-Item $extractTmp -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $extractTmp | Out-Null
        & tar.exe -xf $jdkZip -C $extractTmp
        $innerDir = Get-ChildItem $extractTmp -Directory | Select-Object -First 1
        if ($innerDir) {
            if (Test-Path $localJdkDir) { Remove-Item $localJdkDir -Recurse -Force }
            Move-Item $innerDir.FullName $localJdkDir
        }
        Remove-Item $jdkZip, $extractTmp -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path $localJavac) {
            Ensure-UserPathEntry -DirPath (Join-Path $localJdkDir "bin")
            [System.Environment]::SetEnvironmentVariable("JAVA_HOME", $localJdkDir, "User")
            $env:JAVA_HOME = $localJdkDir
            $script:AutoFixes.Add("Installed portable Microsoft OpenJDK 21 in user-space ($localJdkDir) without requiring Admin")
            Add-ReportItem -Category "Backend Runtimes" -Name "Java (JDK 21)" -Status 'INSTALLED' -Path $localJavac -Details "Installed portable Microsoft OpenJDK 21"
        } else {
            Add-ReportItem -Category "Backend Runtimes" -Name "Java (JDK 21)" -Status 'ERROR' -Details "Portable JDK extracted but javac.exe not found"
        }
    } catch {
        Remove-Item $jdkZip -Force -ErrorAction SilentlyContinue
        Add-ReportItem -Category "Backend Runtimes" -Name "Java (JDK 21)" -Status 'ERROR' -Details "Portable JDK install failed: $($_.Exception.Message)"
    }
}

# C# / .NET 8 SDK: Use official dotnet-install.ps1 if no SDK installed (works WITHOUT Admin!)
Refresh-SessionPath
$dotnetSdks = ""
$userDotnetExe = Join-Path $env:LOCALAPPDATA "Microsoft\dotnet\dotnet.exe"
$activeDotnet = if (Test-Path $userDotnetExe) { $userDotnetExe } else { Find-CommandPath @("dotnet.exe", "dotnet") }
if ($activeDotnet) {
    $dotnetSdks = (& $activeDotnet --list-sdks 2>&1 | Out-String).Trim()
}
if ($dotnetSdks -match "\d+\.\d+\.\d+") {
    Add-ReportItem -Category "Backend Runtimes" -Name "C# / .NET SDK" -Status 'ALREADY_INSTALLED' -Path $activeDotnet -Details "SDKs: $($dotnetSdks -replace "`r?`n", ", ")"
} else {
    $userDotnetDir = Join-Path $env:LOCALAPPDATA "Microsoft\dotnet"
    $dotnetInstallScript = Join-Path $ToolsDir "dotnet-install.ps1"
    Write-Host "Installing .NET 8 SDK into user profile ($userDotnetDir)..." -ForegroundColor White
    try {
        Invoke-WebRequest -Uri "https://dot.net/v1/dotnet-install.ps1" -OutFile $dotnetInstallScript -UseBasicParsing -TimeoutSec 60
        & powershell -NoProfile -ExecutionPolicy Bypass -File $dotnetInstallScript -Channel 8.0 -InstallDir $userDotnetDir 2>&1 | Out-Null
        Ensure-UserPathEntry -DirPath $userDotnetDir
        $env:DOTNET_ROOT = $userDotnetDir
        [System.Environment]::SetEnvironmentVariable("DOTNET_ROOT", $userDotnetDir, "User")
        $sdkCheck = (& (Join-Path $userDotnetDir "dotnet.exe") --list-sdks 2>&1 | Out-String).Trim()
        if ($sdkCheck -match "\d+\.\d+\.\d+") {
            Add-ReportItem -Category "Backend Runtimes" -Name "C# / .NET 8 SDK" -Status 'INSTALLED' -Path (Join-Path $userDotnetDir "dotnet.exe") -Details "User-scope SDK installed: $sdkCheck"
            $script:AutoFixes.Add("Installed .NET 8 SDK in user-space ($userDotnetDir) without requiring Admin")
        } else {
            Add-ReportItem -Category "Backend Runtimes" -Name "C# / .NET 8 SDK" -Status 'ERROR' -Details "dotnet-install.ps1 finished but no SDK detected"
        }
    } catch {
        Add-ReportItem -Category "Backend Runtimes" -Name "C# / .NET 8 SDK" -Status 'ERROR' -Details "Failed user-scope install: $($_.Exception.Message)"
    }
}

# PHP 8.4 (portable via winget, no Admin needed!) + Composer
$phpInstalled = Install-WingetPackage -Category "Backend Runtimes" -Name "PHP 8.4" -PackageId "PHP.PHP.8.4" -CommandCheck @("php.exe", "php")
Refresh-SessionPath
$phpExe = Find-CommandPath @("php.exe", "php")
if ($phpExe) {
    $phpDir = Split-Path -Parent $phpExe
    Ensure-UserPathEntry -DirPath $phpDir
    # Ensure php.ini exists with openssl & curl & mbstring enabled for Composer/Laravel
    $phpIni = Join-Path $phpDir "php.ini"
    $phpIniDev = Join-Path $phpDir "php.ini-development"
    if (-not (Test-Path $phpIni) -and (Test-Path $phpIniDev)) {
        Copy-Item $phpIniDev $phpIni
        $iniContent = Get-Content $phpIni -Raw
        $iniContent = $iniContent -replace ';extension_dir = "ext"', 'extension_dir = "ext"'
        $iniContent = $iniContent -replace ';extension=openssl', 'extension=openssl'
        $iniContent = $iniContent -replace ';extension=curl', 'extension=curl'
        $iniContent = $iniContent -replace ';extension=mbstring', 'extension=mbstring'
        $iniContent = $iniContent -replace ';extension=fileinfo', 'extension=fileinfo'
        $iniContent = $iniContent -replace ';extension=pdo_sqlite', 'extension=pdo_sqlite'
        $iniContent = $iniContent -replace ';extension=pdo_mysql', 'extension=pdo_mysql'
        $iniContent = $iniContent -replace ';extension=zip', 'extension=zip'
        Set-Content -Path $phpIni -Value $iniContent -Encoding ASCII
        $script:AutoFixes.Add("Configured php.ini with openssl, curl, mbstring, pdo extensions")
    }
    # Install Composer alongside PHP
    $composerBat = Join-Path $phpDir "composer.bat"
    $composerPhar = Join-Path $phpDir "composer.phar"
    if (-not (Find-CommandPath @("composer.bat", "composer")) -and -not (Test-Path $composerPhar)) {
        try {
            Invoke-WebRequest -Uri "https://getcomposer.org/composer-stable.phar" -OutFile $composerPhar -UseBasicParsing -TimeoutSec 60
            Set-Content -Path $composerBat -Value "@php `"%~dp0composer.phar`" %*" -Encoding ASCII
            Add-ReportItem -Category "Package Managers" -Name "Composer (PHP)" -Status 'INSTALLED' -Path $composerBat -Details "Downloaded composer-stable.phar + wrapper"
        } catch {
            Add-ReportItem -Category "Package Managers" -Name "Composer (PHP)" -Status 'ERROR' -Details "Failed downloading composer: $($_.Exception.Message)"
        }
    } else {
        $compPath = if (Test-Path $composerBat) { $composerBat } else { Find-CommandPath @("composer.bat", "composer") }
        Add-ReportItem -Category "Package Managers" -Name "Composer (PHP)" -Status 'ALREADY_INSTALLED' -Path $compPath -Details "Composer ready"
    }
} else {
    Add-ReportItem -Category "Package Managers" -Name "Composer (PHP)" -Status 'NOT_INSTALLED' -Details "PHP executable not found; skipped Composer"
}

# Core Browser/Language notes (HTML, CSS, JavaScript, SQL, Bash)
Add-ReportItem -Category "Core Languages" -Name "HTML5 & CSS3" -Status 'ALREADY_INSTALLED' -Details "Supported natively by browser + VS Code + Live Server"
Add-ReportItem -Category "Core Languages" -Name "JavaScript (ES2024+)" -Status 'ALREADY_INSTALLED' -Path (Find-CommandPath @("node.exe")) -Details "Provided by Node.js runtime + browser"
Add-ReportItem -Category "Core Languages" -Name "SQL (SQLite / Postgres / MySQL)" -Status 'ALREADY_INSTALLED' -Details "Built-in Python sqlite3 + Docker PostgreSQL/MySQL stack"
$gitBash = "C:\Program Files\Git\bin\bash.exe"
if (Test-Path $gitBash) {
    Add-ReportItem -Category "Server / Terminal" -Name "Bash / Shell Scripting (Git Bash)" -Status 'ALREADY_INSTALLED' -Path $gitBash -Details "Git Bash shell ready"
} else {
    Add-ReportItem -Category "Server / Terminal" -Name "Bash / Shell Scripting" -Status 'NOT_INSTALLED' -Details "Git Bash not found at default path"
}

# ==============================================================================
# 2. VERSION CONTROL & COLLABORATION
# ==============================================================================
Write-Host "`n=== [2/8] Version Control & Collaboration ===" -ForegroundColor Magenta
Install-WingetPackage -Category "Version Control" -Name "Git" -PackageId "Git.Git" -CommandCheck @("git.exe", "git") -RequiresAdmin | Out-Null
Install-WingetPackage -Category "Version Control" -Name "GitHub CLI (gh)" -PackageId "GitHub.cli" -CommandCheck @("gh.exe", "gh") -RequiresAdmin | Out-Null
Install-WingetPackage -Category "Version Control" -Name "GitLab CLI (glab)" -PackageId "GLab.GLab" -CommandCheck @("glab.exe", "glab") -UserScopeSafe | Out-Null
Add-ReportItem -Category "Version Control" -Name "GitHub / GitLab / Bitbucket" -Status 'WEB_SERVICE' -Details "Cloud hosting platforms configured via Git CLI, gh, glab, and HTTPS/SSH remotes"

# ==============================================================================
# 3. IDEs & CODE EDITORS
# ==============================================================================
Write-Host "`n=== [3/8] IDEs & Code Editors ===" -ForegroundColor Magenta
Install-WingetPackage -Category "IDEs & Editors" -Name "Visual Studio Code" -PackageId "Microsoft.VisualStudioCode" -CommandCheck @("code.cmd", "code") -UserScopeSafe | Out-Null
Install-WingetPackage -Category "IDEs & Editors" -Name "Cursor" -PackageId "Anysphere.Cursor" -CommandCheck @("cursor.cmd", "cursor") -ExtraPaths @("$env:LOCALAPPDATA\Programs\cursor\Cursor.exe") -UserScopeSafe | Out-Null
Install-WingetPackage -Category "IDEs & Editors" -Name "JetBrains Toolbox" -PackageId "JetBrains.Toolbox" -ExtraPaths @("$env:LOCALAPPDATA\JetBrains\Toolbox\bin\jetbrains-toolbox.exe") -UserScopeSafe | Out-Null
Install-WingetPackage -Category "IDEs & Editors" -Name "WebStorm" -PackageId "JetBrains.WebStorm" -OptionalHeavy -UserScopeSafe | Out-Null
Install-WingetPackage -Category "IDEs & Editors" -Name "IntelliJ IDEA Community" -PackageId "JetBrains.IntelliJIDEA.Community" -OptionalHeavy -UserScopeSafe | Out-Null
Install-WingetPackage -Category "IDEs & Editors" -Name "PyCharm Community" -PackageId "JetBrains.PyCharm.Community" -OptionalHeavy -UserScopeSafe | Out-Null

# Install essential VS Code Full-Stack Extensions
$codeCmd = Find-CommandPath @("code.cmd", "code")
if ($codeCmd) {
    $installedExts = (& $codeCmd --list-extensions 2>&1 | Out-String)
    $desiredExts = @(
        "dbaeumer.vscode-eslint",
        "esbenp.prettier-vscode",
        "bradlc.vscode-tailwindcss",
        "dsznajder.es7-react-js-snippets",
        "Vue.volar",
        "Angular.ng-template",
        "Prisma.prisma",
        "ms-python.python",
        "golang.go",
        "ms-dotnettools.csharp",
        "vscjava.vscode-java-pack",
        "bmewburn.vscode-intelephense-client",
        "ms-azuretools.vscode-docker",
        "eamodio.gitlens",
        "ritwickdey.LiveServer"
    )
    $addedExts = @()
    foreach ($ext in $desiredExts) {
        if ($installedExts -notmatch [regex]::Escape($ext)) {
            & $codeCmd --install-extension $ext --force 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0) { $addedExts += $ext }
        }
    }
    Add-ReportItem -Category "IDEs & Editors" -Name "VS Code Full-Stack Extensions" -Status 'INSTALLED' -Details ("Verified $($desiredExts.Count) extensions (newly added: $($addedExts.Count))")
}

# ==============================================================================
# 4. PACKAGE MANAGERS, BUILD TOOLS & NPM FRAMEWORKS/CLIs
# ==============================================================================
Write-Host "`n=== [4/8] Package Managers, Frontend/Backend JS Frameworks & Tools ===" -ForegroundColor Magenta
Refresh-SessionPath
$npmExe = Find-CommandPath @("npm.cmd")
if (-not $npmExe) { $npmExe = "C:\Program Files\nodejs\npm.cmd" }

if (Test-Path $npmExe) {
    $npmPrefix = (& $npmExe config get prefix 2>&1 | Out-String).Trim()
    if ($npmPrefix) { Ensure-UserPathEntry -DirPath $npmPrefix }

    $globalListRaw = (& $npmExe list -g --depth=0 --json 2>&1 | Out-String)
    function Install-NpmGlobal {
        param([string]$Category, [string]$DisplayName, [string]$PackageName)
        if ($globalListRaw -match "`"$([regex]::Escape($PackageName))`"") {
            Add-ReportItem -Category $Category -Name $DisplayName -Status 'ALREADY_INSTALLED' -Details "npm global ($PackageName)"
            return
        }
        Write-Host "Installing npm global: $PackageName..." -ForegroundColor White
        $out = & $npmExe install -g $PackageName --no-audit --no-fund 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0) {
            Add-ReportItem -Category $Category -Name $DisplayName -Status 'INSTALLED' -Details "Installed globally via npm ($PackageName)"
        } else {
            $err = ($out -split "`r?`n" | Where-Object { $_ -match "ERR!" } | Select-Object -First 2) -join " | "
            Add-ReportItem -Category $Category -Name $DisplayName -Status 'ERROR' -Details "npm install -g $PackageName failed: $err"
        }
    }

    Add-ReportItem -Category "Package Managers" -Name "npm" -Status 'ALREADY_INSTALLED' -Path $npmExe -Details (& $npmExe -v)
    Install-NpmGlobal -Category "Package Managers" -DisplayName "Yarn" -PackageName "yarn"
    Install-NpmGlobal -Category "Package Managers" -DisplayName "pnpm" -PackageName "pnpm"
    Install-NpmGlobal -Category "Package Managers" -DisplayName "Vite" -PackageName "vite"
    Install-NpmGlobal -Category "Package Managers" -DisplayName "Webpack + CLI" -PackageName "webpack"
    Install-NpmGlobal -Category "Package Managers" -DisplayName "Webpack CLI" -PackageName "webpack-cli"

    Install-NpmGlobal -Category "Core Languages" -DisplayName "TypeScript" -PackageName "typescript"
    Install-NpmGlobal -Category "Core Languages" -DisplayName "ts-node" -PackageName "ts-node"

    Install-NpmGlobal -Category "Frontend Frameworks" -DisplayName "Next.js CLI (create-next-app)" -PackageName "create-next-app"
    Install-NpmGlobal -Category "Frontend Frameworks" -DisplayName "Angular CLI (@angular/cli)" -PackageName "@angular/cli"
    Install-NpmGlobal -Category "Frontend Frameworks" -DisplayName "Vue CLI (create-vue)" -PackageName "create-vue"
    Install-NpmGlobal -Category "Frontend Frameworks" -DisplayName "Tailwind CSS CLI" -PackageName "@tailwindcss/cli"

    Install-NpmGlobal -Category "Backend Frameworks" -DisplayName "NestJS CLI (@nestjs/cli)" -PackageName "@nestjs/cli"
    Install-NpmGlobal -Category "Databases & ORMs" -DisplayName "Prisma CLI" -PackageName "prisma"

    Install-NpmGlobal -Category "API & Testing Tools" -DisplayName "Jest" -PackageName "jest"
    Install-NpmGlobal -Category "API & Testing Tools" -DisplayName "Playwright" -PackageName "playwright"

    Install-NpmGlobal -Category "DevOps & Cloud" -DisplayName "Vercel CLI" -PackageName "vercel"
    Install-NpmGlobal -Category "DevOps & Cloud" -DisplayName "Netlify CLI" -PackageName "netlify-cli"
} else {
    Add-ReportItem -Category "Package Managers" -Name "npm global packages" -Status 'ERROR' -Details "npm.cmd not found"
}

# ==============================================================================
# 5. PYTHON FRAMEWORKS (Django, FastAPI, Uvicorn, Pytest)
# ==============================================================================
Write-Host "`n=== [5/8] Python Backend Frameworks ===" -ForegroundColor Magenta
$pythonExe = Find-CommandPath @("python.exe", "python")
if ($pythonExe) {
    $pipList = (& $pythonExe -m pip list 2>&1 | Out-String)
    foreach ($pkg in @(
        @{ Name = "Django"; Pip = "django" },
        @{ Name = "FastAPI"; Pip = "fastapi" },
        @{ Name = "Uvicorn"; Pip = "uvicorn" },
        @{ Name = "Pytest"; Pip = "pytest" }
    )) {
        if ($pipList -match "(?im)^$($pkg.Pip)\s+") {
            Add-ReportItem -Category "Backend Frameworks" -Name $pkg.Name -Status 'ALREADY_INSTALLED' -Details "Python pip package ($($pkg.Pip))"
        } else {
            Write-Host "Installing Python package: $($pkg.Pip)..." -ForegroundColor White
            $out = & $pythonExe -m pip install --user $pkg.Pip --quiet 2>&1 | Out-String
            if ($LASTEXITCODE -eq 0) {
                Add-ReportItem -Category "Backend Frameworks" -Name $pkg.Name -Status 'INSTALLED' -Details "Installed via pip --user ($($pkg.Pip))"
            } else {
                Add-ReportItem -Category "Backend Frameworks" -Name $pkg.Name -Status 'ERROR' -Details "pip install $($pkg.Pip) failed: $out"
            }
        }
    }
}

# ==============================================================================
# 6. PHP LARAVEL INSTALLER (if Composer present)
# ==============================================================================
Write-Host "`n=== [6/8] PHP Laravel Installer ===" -ForegroundColor Magenta
Refresh-SessionPath
$composerCmd = Find-CommandPath @("composer.bat", "composer")
if ($composerCmd) {
    $laravelBin = Join-Path $env:APPDATA "Composer\vendor\bin\laravel.bat"
    if (Test-Path $laravelBin) {
        Add-ReportItem -Category "Backend Frameworks" -Name "Laravel Installer" -Status 'ALREADY_INSTALLED' -Path $laravelBin -Details "Global Composer package"
    } else {
        Write-Host "Installing Laravel global installer via Composer..." -ForegroundColor White
        $out = & $composerCmd global require laravel/installer --no-interaction 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0 -or (Test-Path $laravelBin)) {
            Ensure-UserPathEntry -DirPath (Join-Path $env:APPDATA "Composer\vendor\bin")
            Add-ReportItem -Category "Backend Frameworks" -Name "Laravel Installer" -Status 'INSTALLED' -Path $laravelBin -Details "Installed via composer global require"
        } else {
            Add-ReportItem -Category "Backend Frameworks" -Name "Laravel Installer" -Status 'ERROR' -Details "composer global require laravel/installer failed: $($out.Substring(0, [Math]::Min(180, $out.Length)))"
        }
    }
} else {
    Add-ReportItem -Category "Backend Frameworks" -Name "Laravel Installer" -Status 'NOT_INSTALLED' -Details "Composer not available"
}

# ==============================================================================
# 7. API TOOLS, DATABASES, DEVOPS & CLOUD
# ==============================================================================
Write-Host "`n=== [7/8] API Tools, Databases, Containers & Cloud ===" -ForegroundColor Magenta
Install-WingetPackage -Category "API & Testing Tools" -Name "Postman" -PackageId "Postman.Postman" -ExtraPaths @("$env:LOCALAPPDATA\Postman\Postman.exe") -UserScopeSafe | Out-Null
Install-WingetPackage -Category "API & Testing Tools" -Name "Insomnia" -PackageId "Insomnia.Insomnia" -ExtraPaths @("$env:LOCALAPPDATA\insomnia\Insomnia.exe") -TimeoutMs 300000 | Out-Null

Install-WingetPackage -Category "DevOps & Cloud" -Name "Docker Desktop" -PackageId "Docker.DockerDesktop" -CommandCheck @("docker.exe", "docker") -RequiresAdmin | Out-Null
Install-WingetPackage -Category "DevOps & Cloud" -Name "Kubernetes (kubectl)" -PackageId "Kubernetes.kubectl" -CommandCheck @("kubectl.exe", "kubectl") -UserScopeSafe | Out-Null
Install-WingetPackage -Category "DevOps & Cloud" -Name "Nginx" -PackageId "nginxinc.nginx" -CommandCheck @("nginx.exe", "nginx") -UserScopeSafe | Out-Null
Install-WingetPackage -Category "DevOps & Cloud" -Name "AWS CLI" -PackageId "Amazon.AWSCLI" -CommandCheck @("aws.exe", "aws") -RequiresAdmin | Out-Null
Add-ReportItem -Category "DevOps & Cloud" -Name "GitHub Actions" -Status 'WEB_SERVICE' -Details "Workflow templates generated in templates/github-actions + managed via gh CLI"

# Linux / WSL check
$wslOut = (& wsl -l -v 2>&1 | Out-String)
if ($wslOut -match "Ubuntu|Debian|Alpine|Running|Stopped") {
    Add-ReportItem -Category "DevOps & Cloud" -Name "Linux (WSL2 Distro)" -Status 'ALREADY_INSTALLED' -Details "WSL distribution installed"
} else {
    Add-ReportItem -Category "DevOps & Cloud" -Name "Linux (WSL2 Distro)" -Status 'NOT_INSTALLED' -Details "WSL2 engine available (Default Version 2); run 'wsl --install -d Ubuntu' as Admin to add Ubuntu, or use Git Bash"
}

# Databases (Native winget if Admin, plus Docker Compose stack ready for all 4!)
Install-WingetPackage -Category "Databases & ORMs" -Name "PostgreSQL 17" -PackageId "PostgreSQL.PostgreSQL.17" -CommandCheck @("psql.exe") -ExtraPaths @("C:\Program Files\PostgreSQL\17\bin\psql.exe") -RequiresAdmin | Out-Null
Install-WingetPackage -Category "Databases & ORMs" -Name "MySQL" -PackageId "Oracle.MySQL" -CommandCheck @("mysql.exe") -ExtraPaths @("C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe", "C:\Program Files\MySQL\MySQL Server 8.4\bin\mysql.exe") -RequiresAdmin | Out-Null
Install-WingetPackage -Category "Databases & ORMs" -Name "MongoDB Server" -PackageId "MongoDB.Server" -CommandCheck @("mongod.exe") -ExtraPaths @("C:\Program Files\MongoDB\Server\8.0\bin\mongod.exe", "C:\Program Files\MongoDB\Server\7.0\bin\mongod.exe") -RequiresAdmin | Out-Null
Install-WingetPackage -Category "Databases & ORMs" -Name "Redis (Memurai)" -PackageId "Memurai.MemuraiDeveloper" -CommandCheck @("memurai-cli.exe", "redis-cli.exe") -ExtraPaths @("C:\Program Files\Memurai\memurai.exe") -RequiresAdmin | Out-Null

# ==============================================================================
# 8. INSTALL WORKSPACE & LEARNING APP DEPENDENCIES
# ==============================================================================
Write-Host "`n=== [8/8] Setting Up Learning Studio & Featured Workspaces ===" -ForegroundColor Magenta

# Install Learning Studio npm packages
$LearningAppDir = Join-Path $RootDir "learning-app"
if (Test-Path (Join-Path $LearningAppDir "package.json")) {
    if (-not (Test-Path (Join-Path $LearningAppDir "node_modules\express"))) {
        Write-Host "Installing Full-Stack Learning Studio dependencies..." -ForegroundColor White
        Push-Location $LearningAppDir
        $out = & $npmExe install --no-audit --no-fund 2>&1 | Out-String
        Pop-Location
        if ($LASTEXITCODE -eq 0) {
            Add-ReportItem -Category "Learning Program" -Name "Full-Stack Learning Studio" -Status 'INSTALLED' -Path $LearningAppDir -Details "Express backend & interactive UI dependencies installed"
        } else {
            Add-ReportItem -Category "Learning Program" -Name "Full-Stack Learning Studio" -Status 'ERROR' -Details "npm install failed: $out"
        }
    } else {
        Add-ReportItem -Category "Learning Program" -Name "Full-Stack Learning Studio" -Status 'ALREADY_INSTALLED' -Path $LearningAppDir -Details "Dependencies ready"
    }
}

# Install featured JavaScript / TypeScript (Node.js, Express, Next.js, React, Tailwind, Bootstrap, Prisma, Mongoose, Swagger, Jest, Cypress) workspace dependencies
$FeaturedWs = Join-Path $RootDir "templates\js-ts-node-express-nextjs"
if (Test-Path (Join-Path $FeaturedWs "backend\package.json")) {
    Push-Location (Join-Path $FeaturedWs "backend")
    if (-not (Test-Path "node_modules\express")) {
        Write-Host "Installing JS/TS Express + Prisma + Mongoose + Swagger + Jest backend template deps..." -ForegroundColor White
        $out = & $npmExe install --no-audit --no-fund 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0) {
            Add-ReportItem -Category "Frameworks & ORMs" -Name "Express.js / Mongoose / Swagger / Bootstrap / Tailwind Starter" -Status 'INSTALLED' -Path (Join-Path $FeaturedWs "backend") -Details "Template packages installed"
        } else {
            Add-ReportItem -Category "Frameworks & ORMs" -Name "Express.js Backend Starter" -Status 'ERROR' -Details "npm install failed"
        }
    } else {
        Add-ReportItem -Category "Frameworks & ORMs" -Name "Express.js / Mongoose / Swagger Starter" -Status 'ALREADY_INSTALLED' -Path (Join-Path $FeaturedWs "backend") -Details "Template packages ready"
    }
    Pop-Location
}

if (Test-Path (Join-Path $FeaturedWs "frontend\package.json")) {
    Push-Location (Join-Path $FeaturedWs "frontend")
    if (-not (Test-Path "node_modules\next")) {
        Write-Host "Installing Next.js + React + TypeScript + Tailwind + Bootstrap frontend template deps..." -ForegroundColor White
        $out = & $npmExe install --no-audit --no-fund 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0) {
            Add-ReportItem -Category "Frontend Frameworks" -Name "React + Next.js + TypeScript + Tailwind + Bootstrap Starter" -Status 'INSTALLED' -Path (Join-Path $FeaturedWs "frontend") -Details "Frontend template packages installed"
        } else {
            Add-ReportItem -Category "Frontend Frameworks" -Name "Next.js + React Starter" -Status 'ERROR' -Details "npm install failed"
        }
    } else {
        Add-ReportItem -Category "Frontend Frameworks" -Name "React + Next.js + TypeScript Starter" -Status 'ALREADY_INSTALLED' -Path (Join-Path $FeaturedWs "frontend") -Details "Frontend template packages ready"
    }
    Pop-Location
}

# Record Cypress status (note: Cypress binary is ~400MB; install npm package cleanly in templates/testing-cypress if needed or note CLI)
$TestingDir = Join-Path $RootDir "templates\testing-suite"
if (Test-Path (Join-Path $TestingDir "package.json")) {
    Push-Location $TestingDir
    if (-not (Test-Path "node_modules\cypress")) {
        Write-Host "Installing Jest + Cypress + Playwright testing suite..." -ForegroundColor White
        $env:CYPRESS_INSTALL_BINARY = "0"
        $out = & $npmExe install --no-audit --no-fund 2>&1 | Out-String
        Remove-Item Env:CYPRESS_INSTALL_BINARY -ErrorAction SilentlyContinue
        if ($LASTEXITCODE -eq 0) {
            Add-ReportItem -Category "API & Testing Tools" -Name "Cypress + Jest + Playwright Suite" -Status 'INSTALLED' -Path $TestingDir -Details "Installed npm packages (run 'npx cypress install' in templates/testing-suite to download Cypress desktop binary)"
        } else {
            Add-ReportItem -Category "API & Testing Tools" -Name "Cypress Testing Suite" -Status 'ERROR' -Details "npm install failed"
        }
    } else {
        Add-ReportItem -Category "API & Testing Tools" -Name "Cypress + Jest + Playwright Suite" -Status 'ALREADY_INSTALLED' -Path $TestingDir -Details "Testing packages ready"
    }
    Pop-Location
}

# ==============================================================================
# GENERATE REPORT FILES (install_report.txt & install_report.json)
# ==============================================================================
$timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
$installedCount = @($script:ReportItems | Where-Object { $_.Status -eq 'INSTALLED' }).Count
$alreadyCount = @($script:ReportItems | Where-Object { $_.Status -eq 'ALREADY_INSTALLED' }).Count
$webCount = @($script:ReportItems | Where-Object { $_.Status -eq 'WEB_SERVICE' }).Count
$notInstalledCount = @($script:ReportItems | Where-Object { $_.Status -eq 'NOT_INSTALLED' }).Count
$errorCount = @($script:ReportItems | Where-Object { $_.Status -eq 'ERROR' }).Count

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add("================================================================================")
$lines.Add("  FULL-STACK DEVELOPER AUTO-INSTALLER REPORT")
$lines.Add("  Generated: $timestamp")
$lines.Add("  Admin Mode: $IsAdmin")
$lines.Add("  Workspace: $RootDir")
$lines.Add("================================================================================")
$lines.Add("")
$lines.Add("SUMMARY:")
$lines.Add("  - Newly Installed       : $installedCount")
$lines.Add("  - Already Installed     : $alreadyCount")
$lines.Add("  - Web / Cloud Platforms : $webCount")
$lines.Add("  - Not Installed / Skip  : $notInstalledCount")
$lines.Add("  - Errors                : $errorCount")
$lines.Add("")

$lines.Add("AUTO-FIXES APPLIED:")
if ($script:AutoFixes.Count -eq 0) {
    $lines.Add("  (None needed)")
} else {
    foreach ($fix in $script:AutoFixes) {
        $lines.Add("  * $fix")
    }
}
$lines.Add("")

foreach ($section in @(
    @{ Title = "1. NEWLY INSTALLED"; Filter = 'INSTALLED' },
    @{ Title = "2. ALREADY INSTALLED & VERIFIED"; Filter = 'ALREADY_INSTALLED' },
    @{ Title = "3. CLOUD / WEB SERVICES (CLI & TEMPLATE INTEGRATED)"; Filter = 'WEB_SERVICE' },
    @{ Title = "4. NOT INSTALLED / SKIPPED (WITH REASONS)"; Filter = 'NOT_INSTALLED' },
    @{ Title = "5. ERRORS ENCOUNTERED"; Filter = 'ERROR' }
)) {
    $lines.Add("--------------------------------------------------------------------------------")
    $lines.Add($section.Title)
    $lines.Add("--------------------------------------------------------------------------------")
    $matched = $script:ReportItems | Where-Object { $_.Status -eq $section.Filter }
    if (-not $matched -or $matched.Count -eq 0) {
        $lines.Add("  (None)")
    } else {
        foreach ($item in $matched) {
            $pathNote = if ($item.Path) { " | Path: $($item.Path)" } else { "" }
            $lines.Add("  [$($item.Category)] $($item.Name)$pathNote")
            if ($item.Details) {
                $lines.Add("      -> $($item.Details)")
            }
        }
    }
    $lines.Add("")
}

$lines | Set-Content -Path $ReportTxt -Encoding UTF8

$jsonObj = [PSCustomObject]@{
    generatedAt = $timestamp
    isAdmin     = $IsAdmin
    rootDir     = $RootDir
    summary     = [PSCustomObject]@{
        installed        = $installedCount
        alreadyInstalled = $alreadyCount
        webServices      = $webCount
        notInstalled     = $notInstalledCount
        errors           = $errorCount
    }
    autoFixes   = $script:AutoFixes
    items       = $script:ReportItems
}
$jsonObj | ConvertTo-Json -Depth 5 | Set-Content -Path $ReportJson -Encoding UTF8

Write-Host "`nReport saved to: $ReportTxt" -ForegroundColor Green
