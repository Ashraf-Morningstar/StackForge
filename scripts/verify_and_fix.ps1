<#
.SYNOPSIS
    Verifies all installed tools, auto-fixes PATH / ExecutionPolicy issues, and updates verification_report.json + install_report.txt
#>
$ErrorActionPreference = 'Continue'
$RootDir = Split-Path -Parent $PSScriptRoot
$ToolsDir = Join-Path $RootDir "tools"
$ReportTxt = Join-Path $RootDir "install_report.txt"
$VerifyJson = Join-Path $RootDir "verification_report.json"

function Refresh-SessionPath {
    $machinePath = [System.Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
    $parts = @($userPath, $machinePath) -join ";"
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA "Microsoft\dotnet"),
        (Join-Path $ToolsDir "jdk-21\bin"),
        (Join-Path $env:APPDATA "npm"),
        (Join-Path $env:APPDATA "Composer\vendor\bin"),
        (Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links"),
        (Join-Path $ToolsDir "php"),
        "C:\Program Files\nodejs",
        "C:\Program Files\Git\cmd",
        "C:\Program Files\Go\bin",
        "C:\Program Files\Docker\Docker\resources\bin"
    )
    # Also scan WinGet Packages directory for portable executables (php, nginx, kubectl, glab)
    $wingetPkgs = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages"
    if (Test-Path $wingetPkgs) {
        Get-ChildItem $wingetPkgs -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            if ($_.Name -match "PHP\.PHP|nginxinc\.nginx|Kubernetes\.kubectl|GLab\.GLab") {
                $candidates += $_.FullName
                Get-ChildItem $_.FullName -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    $candidates += $_.FullName
                }
            }
        }
    }
    foreach ($c in $candidates) {
        if ((Test-Path $c) -and ($parts -notlike "*$c*")) {
            $parts = "$c;$parts"
        }
    }
    $env:Path = $parts
}

Refresh-SessionPath

# Auto-fix User PATH for WinGet portable tools if found on disk but not in User PATH
$userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
if (-not $userPath) { $userPath = "" }
$userParts = $userPath -split ";" | Where-Object { $_ -ne "" }
$pathUpdated = $false

foreach ($exeName in @("php.exe", "nginx.exe", "kubectl.exe", "glab.exe", "dotnet.exe")) {
    $cmd = Get-Command $exeName -ErrorAction SilentlyContinue
    if ($cmd) {
        $dir = Split-Path -Parent $cmd.Source
        if ($userParts -notcontains $dir -and $dir -like "$env:LOCALAPPDATA*") {
            $userParts += $dir
            $pathUpdated = $true
        }
    }
}
if ($pathUpdated) {
    [System.Environment]::SetEnvironmentVariable("Path", ($userParts -join ";"), "User")
    Write-Host "[AUTO-FIX] Updated User PATH with newly discovered tool directories." -ForegroundColor Green
}

$checks = @(
    @{ Name = "Node.js"; Cmd = "node"; Args = @("-v") },
    @{ Name = "npm"; Cmd = "npm.cmd"; Args = @("-v") },
    @{ Name = "Yarn"; Cmd = "yarn.cmd"; Args = @("-v") },
    @{ Name = "pnpm"; Cmd = "pnpm.cmd"; Args = @("-v") },
    @{ Name = "TypeScript"; Cmd = "tsc.cmd"; Args = @("-v") },
    @{ Name = "Vite"; Cmd = "vite.cmd"; Args = @("--version") },
    @{ Name = "Webpack CLI"; Cmd = "webpack.cmd"; Args = @("--version") },
    @{ Name = "Next.js CLI"; Cmd = "create-next-app.cmd"; Args = @("--version") },
    @{ Name = "Angular CLI"; Cmd = "ng.cmd"; Args = @("version") },
    @{ Name = "NestJS CLI"; Cmd = "nest.cmd"; Args = @("--version") },
    @{ Name = "Prisma CLI"; Cmd = "prisma.cmd"; Args = @("--version") },
    @{ Name = "Jest"; Cmd = "jest.cmd"; Args = @("--version") },
    @{ Name = "Playwright"; Cmd = "playwright.cmd"; Args = @("--version") },
    @{ Name = "Vercel CLI"; Cmd = "vercel.cmd"; Args = @("--version") },
    @{ Name = "Netlify CLI"; Cmd = "netlify.cmd"; Args = @("--version") },
    @{ Name = "Python"; Cmd = "python"; Args = @("--version") },
    @{ Name = "Django"; Cmd = "python"; Args = @("-m", "django", "--version") },
    @{ Name = "FastAPI"; Cmd = "python"; Args = @("-c", "import fastapi; print(fastapi.__version__)") },
    @{ Name = "Go"; Cmd = "go"; Args = @("version") },
    @{ Name = "C# / .NET SDK"; Cmd = $(if (Test-Path "$env:LOCALAPPDATA\Microsoft\dotnet\dotnet.exe") { "$env:LOCALAPPDATA\Microsoft\dotnet\dotnet.exe" } else { "dotnet" }); Args = @("--list-sdks") },
    @{ Name = "Java"; Cmd = $(if (Test-Path "$ToolsDir\jdk-21\bin\java.exe") { "$ToolsDir\jdk-21\bin\java.exe" } else { "java" }); Args = @("-version") },
    @{ Name = "PHP"; Cmd = "php"; Args = @("-v") },
    @{ Name = "Composer"; Cmd = "composer.bat"; Args = @("--version") },
    @{ Name = "Git"; Cmd = "git"; Args = @("--version") },
    @{ Name = "GitHub CLI"; Cmd = "gh"; Args = @("--version") },
    @{ Name = "GitLab CLI"; Cmd = "glab"; Args = @("--version") },
    @{ Name = "Docker"; Cmd = "docker"; Args = @("--version") },
    @{ Name = "Kubernetes (kubectl)"; Cmd = "kubectl"; Args = @("version", "--client") },
    @{ Name = "Nginx"; Cmd = "nginx"; Args = @("-v") },
    @{ Name = "AWS CLI"; Cmd = "aws"; Args = @("--version") },
    @{ Name = "VS Code"; Cmd = "code.cmd"; Args = @("--version") },
    @{ Name = "PostgreSQL (psql)"; Cmd = "psql"; Args = @("--version") },
    @{ Name = "MySQL"; Cmd = "mysql"; Args = @("--version") },
    @{ Name = "MongoDB (mongod)"; Cmd = "mongod"; Args = @("--version") }
)

$results = New-Object System.Collections.Generic.List[object]
foreach ($c in $checks) {
    $cmdInfo = Get-Command $c.Cmd -ErrorAction SilentlyContinue
    if (-not $cmdInfo) {
        $results.Add([PSCustomObject]@{ Name = $c.Name; Command = $c.Cmd; Ok = $false; Output = "Not found in PATH" })
        continue
    }
    try {
        $out = (& $cmdInfo.Source @($c.Args) 2>&1 | Out-String).Trim()
        $firstLine = ($out -split "`r?`n" | Where-Object { $_.Trim() -ne "" } | Select-Object -First 1)
        if ($LASTEXITCODE -eq 0 -or ($c.Name -eq "C# / .NET SDK" -and $out -match "\d+\.\d+")) {
            if ($c.Name -eq "C# / .NET SDK" -and -not ($out -match "\d+\.\d+")) {
                $results.Add([PSCustomObject]@{ Name = $c.Name; Command = $c.Cmd; Ok = $false; Output = "Runtime only (no SDK)" })
            } else {
                $results.Add([PSCustomObject]@{ Name = $c.Name; Command = $c.Cmd; Ok = $true; Output = $firstLine })
            }
        } else {
            $results.Add([PSCustomObject]@{ Name = $c.Name; Command = $c.Cmd; Ok = $false; Output = "Exit $LASTEXITCODE : $firstLine" })
        }
    } catch {
        $results.Add([PSCustomObject]@{ Name = $c.Name; Command = $c.Cmd; Ok = $false; Output = $_.Exception.Message })
    }
}

$results | ConvertTo-Json -Depth 4 | Set-Content -Path $VerifyJson -Encoding UTF8

# Append live runtime verification summary to install_report.txt if it exists
if (Test-Path $ReportTxt) {
    $content = Get-Content $ReportTxt -Raw
    $marker = "--------------------------------------------------------------------------------`r?`n6. LIVE RUNTIME COMMAND VERIFICATION"
    if ($content -match $marker) {
        $content = $content -replace "(?s)--------------------------------------------------------------------------------\r?\n6\. LIVE RUNTIME COMMAND VERIFICATION.*", ""
    }
    $vLines = New-Object System.Collections.Generic.List[string]
    $vLines.Add("--------------------------------------------------------------------------------")
    $vLines.Add("6. LIVE RUNTIME COMMAND VERIFICATION ($(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))")
    $vLines.Add("--------------------------------------------------------------------------------")
    foreach ($r in $results) {
        $tag = if ($r.Ok) { "[OK]     " } else { "[MISSING]" }
        $vLines.Add("  $tag $($r.Name) -> $($r.Output)")
    }
    $vLines.Add("")
    ($content.TrimEnd() + "`r`n`r`n" + ($vLines -join "`r`n")) | Set-Content -Path $ReportTxt -Encoding UTF8
}

$okCount = ($results | Where-Object { $_.Ok }).Count
Write-Host "Verification complete: $okCount / $($results.Count) CLI tools verified working." -ForegroundColor Cyan
