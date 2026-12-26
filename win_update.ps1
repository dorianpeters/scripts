#Requires -Version 5.1
<#
.SYNOPSIS
  Update Development Environment Tools (Windows / PowerShell)
.DESCRIPTION
  Windows equivalent of update.sh. Updates the tools installed by
  win_setup.ps1: winget packages, mise-managed runtimes/tools, uv-managed
  Python and tools, and the Antigravity CLI (agy).
#>

$ErrorActionPreference = "Stop"

Write-Host "=================================================="
Write-Host "  Windows Development Environment Update"
Write-Host "=================================================="

# --------------------------------------------------
# OS & Environment Verification
# --------------------------------------------------
$IsWin = ($env:OS -eq "Windows_NT") -or ([System.Environment]::OSVersion.Platform -eq "Win32NT")
if (-not $IsWin) {
    Write-Error "This script is intended for Windows. On Linux or macOS, run ./update.sh instead."
    exit 1
}

# Helper to check if a command exists in PATH
function Test-CommandExists {
    param([Parameter(Mandatory = $true)][string]$Command)
    return $null -ne (Get-Command $Command -ErrorAction SilentlyContinue)
}

# Helper to refresh PATH in the current PowerShell session from Machine + User registry and standard tool dirs
function Update-SessionPath {
    $machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $combined = @($userPath, $machinePath) -join ";"

    $extraPaths = @(
        (Join-Path $env:LOCALAPPDATA "mise\shims"),
        (Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links"),
        (Join-Path $env:ProgramFiles "Git\cmd"),
        (Join-Path $env:LOCALAPPDATA "Programs\Git\cmd"),
        (Join-Path $env:ProgramFiles "GitHub CLI"),
        (Join-Path $env:LOCALAPPDATA "agy\bin"),
        (Join-Path $env:USERPROFILE ".local\bin")
    )

    $pathSet = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
    $finalPaths = New-Object System.Collections.Generic.List[string]

    foreach ($p in ($extraPaths + ($combined -split ";"))) {
        if (-not [string]::IsNullOrWhiteSpace($p)) {
            $trimmed = $p.Trim()
            if ($pathSet.Add($trimmed)) {
                $finalPaths.Add($trimmed)
            }
        }
    }

    $env:PATH = $finalPaths -join ";"
}

# Helper to run external commands and get the first line of output safely
function Get-ToolVersion {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [string[]]$Arguments = @("--version"),
        [string]$Fallback = "Not installed"
    )
    if (-not (Test-CommandExists $Command)) {
        return $Fallback
    }
    try {
        $output = & $Command @Arguments 2>$null | Select-Object -First 1
        if (-not [string]::IsNullOrWhiteSpace($output)) {
            return $output.ToString().Trim()
        }
        return $Fallback
    } catch {
        return $Fallback
    }
}

# Helper to run an external command where failure is non-fatal
function Invoke-BestEffort {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [string[]]$Arguments = @(),
        [string]$SkipMessage = "Skipped"
    )
    try {
        & $Command @Arguments
        if ($LASTEXITCODE -ne 0) {
            Write-Host $SkipMessage
        }
    } catch {
        Write-Host $SkipMessage
    }
}

Update-SessionPath

Write-Host "Detected OS: Windows ($([System.Environment]::OSVersion.VersionString))"

# --------------------------------------------------
# Update winget-installed packages
# --------------------------------------------------
Write-Host "--------------------------------------------------"
Write-Host "Updating winget packages"
Write-Host "--------------------------------------------------"

$WingetPackages = @(
    @{ Command = "git";      Id = "Git.Git";                 Name = "Git" },
    @{ Command = "mise";     Id = "jdx.mise";                Name = "mise" },
    @{ Command = "btop";     Id = "aristocratos.btop4win";   Name = "btop4win" },
    @{ Command = "rg";       Id = "BurntSushi.ripgrep.MSVC"; Name = "ripgrep (rg)" },
    @{ Command = "fd";       Id = "sharkdp.fd";              Name = "fd" },
    @{ Command = "ast-grep"; Id = "ast-grep.ast-grep";       Name = "ast-grep" },
    @{ Command = "jq";       Id = "jqlang.jq";               Name = "jq" },
    @{ Command = "yq";       Id = "MikeFarah.yq";            Name = "yq" },
    @{ Command = "gh";       Id = "GitHub.cli";              Name = "GitHub CLI (gh)" }
)

if (Test-CommandExists "winget") {
    foreach ($pkg in $WingetPackages) {
        Write-Host "Checking $($pkg.Name) ($($pkg.Id))..."
        $output = @()
        $exitCode = -1
        try {
            $output = @(& winget upgrade --id $pkg.Id -e --accept-source-agreements --accept-package-agreements 2>&1)
            $exitCode = $LASTEXITCODE
        } catch {
            $output = @("$($_.Exception.Message)")
        }

        $outputText = ($output | Out-String)

        if ($exitCode -eq 0) {
            Write-Host "Updated $($pkg.Name)."
        } elseif ($exitCode -eq -1978335189 -or $exitCode -eq -1978335212 -or
                  $outputText -match "No available upgrade|No applicable update|No installed package found") {
            Write-Host "$($pkg.Name) is already up to date."
        } else {
            Write-Host "Notice: $($pkg.Name) was not updated (may be up to date or not installed via winget)."
        }
        Update-SessionPath
    }
} else {
    Write-Host "Warning: winget not found. Skipping winget package updates."
}

# --------------------------------------------------
# Update mise and mise-managed tools
# --------------------------------------------------
Write-Host "--------------------------------------------------"
Write-Host "Updating mise and managed runtimes"
Write-Host "--------------------------------------------------"

Update-SessionPath

if (Test-CommandExists "mise") {
    Write-Host "--> Upgrading mise-managed tools (node, pnpm, aube, uv, eza, fastfetch, bottom)..."
    Invoke-BestEffort -Command "mise" -Arguments @("upgrade") -SkipMessage "Some mise tools could not be upgraded."

    Update-SessionPath
} else {
    Write-Host "mise not found in PATH, skipping."
}

# --------------------------------------------------
# Update uv-managed Python and tools
# --------------------------------------------------
Write-Host "--------------------------------------------------"
Write-Host "Updating uv-managed Python and tools"
Write-Host "--------------------------------------------------"

if (Test-CommandExists "uv") {
    Write-Host "--> Upgrading uv-managed Python installations..."
    Invoke-BestEffort -Command "uv" -Arguments @("python", "upgrade") -SkipMessage "uv python upgrade skipped."

    Write-Host "--> Upgrading uv global tools..."
    Invoke-BestEffort -Command "uv" -Arguments @("tool", "upgrade", "--all") -SkipMessage "uv tool upgrade skipped."
} else {
    Write-Host "uv not found in PATH, skipping."
}

# --------------------------------------------------
# Update Antigravity CLI (agy)
# --------------------------------------------------
Write-Host "--------------------------------------------------"
Write-Host "Updating Antigravity CLI (agy)"
Write-Host "--------------------------------------------------"

if (Test-CommandExists "agy") {
    Write-Host "--> Updating Antigravity CLI (agy)..."
    Invoke-BestEffort -Command "agy" -Arguments @("update") -SkipMessage "agy update skipped."
} else {
    Write-Host "agy not found in PATH, skipping."
}

# --------------------------------------------------
# Verification
# --------------------------------------------------
Write-Host "--------------------------------------------------"
Write-Host "Verification"
Write-Host "--------------------------------------------------"

Write-Host "mise:      $(Get-ToolVersion -Command 'mise')"
Write-Host "Node:      $(Get-ToolVersion -Command 'node')"
Write-Host "npm:       $(Get-ToolVersion -Command 'npm')"
Write-Host "pnpm:      $(Get-ToolVersion -Command 'pnpm')"
Write-Host "aube:      $(Get-ToolVersion -Command 'aube')"
Write-Host "uv:        $(Get-ToolVersion -Command 'uv')"
Write-Host "Python:    $(Get-ToolVersion -Command 'uv' -Arguments @('run', 'python', '--version'))"
Write-Host "Git:       $(Get-ToolVersion -Command 'git')"
Write-Host "gh:        $(Get-ToolVersion -Command 'gh')"
Write-Host "rg:        $(Get-ToolVersion -Command 'rg')"
Write-Host "fd:        $(Get-ToolVersion -Command 'fd')"
Write-Host "ast-grep:  $(Get-ToolVersion -Command 'ast-grep')"
Write-Host "jq:        $(Get-ToolVersion -Command 'jq')"
Write-Host "yq:        $(Get-ToolVersion -Command 'yq')"
Write-Host "eza:       $(Get-ToolVersion -Command 'eza' -Fallback 'Installed')"
Write-Host "btop:      $(Get-ToolVersion -Command 'btop' -Fallback 'Installed')"
Write-Host "bottom:    $(Get-ToolVersion -Command 'btm' -Fallback 'Installed')"
Write-Host "fastfetch: $(Get-ToolVersion -Command 'fastfetch' -Fallback 'Installed')"
Write-Host "agy:       $(Get-ToolVersion -Command 'agy' -Fallback 'Installed')"

Write-Host "=================================================="
Write-Host "All updates complete!"
Write-Host "=================================================="
