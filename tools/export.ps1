<#
.SYNOPSIS
    Export VOLTLINE release binaries on Windows using Godot 4.7.2.

.EXAMPLE
    .\tools\export.ps1 -Target windows
    .\tools\export.ps1 -Target all -GodotPath C:\godot\Godot_v4.7.2-stable_win64_console.exe
#>
[CmdletBinding()]
param(
    [ValidateSet("windows", "windows-arm64", "linux", "linux-arm64", "macos", "all")]
    [string]$Target = "windows",

    [string]$ProjectDir = "",

    [string]$GodotPath = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($ProjectDir)) {
    $ProjectDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
} else {
    $ProjectDir = (Resolve-Path $ProjectDir).Path
}

if (-not (Test-Path (Join-Path $ProjectDir "project.godot"))) {
    throw "No project.godot found in '$ProjectDir'"
}

if ([string]::IsNullOrWhiteSpace($GodotPath)) {
    if (-not [string]::IsNullOrWhiteSpace($env:GODOT)) {
        $GodotPath = $env:GODOT
    } else {
        $cmd = Get-Command "godot_console", "godot", "godot4" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $cmd) {
            $GodotPath = $cmd.Source
        }
    }
}

if ([string]::IsNullOrWhiteSpace($GodotPath) -or -not (Test-Path $GodotPath)) {
    throw "Godot 4.7.2 binary not found. Pass -GodotPath or set the GODOT environment variable."
}

$buildDir = Join-Path $ProjectDir "build"
New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
$gdignore = Join-Path $buildDir ".gdignore"
if (-not (Test-Path $gdignore)) {
    New-Item -ItemType File -Force -Path $gdignore | Out-Null
}

function Invoke-GodotChecked {
    param(
        [string[]]$Arguments,
        [string]$Label
    )
    $stdoutLog = [IO.Path]::GetTempFileName()
    $stderrLog = [IO.Path]::GetTempFileName()
    try {
        # Properly quote arguments for Windows CreateProcess (Start-Process -ArgumentList joins with spaces)
        $quotedArgs = ($Arguments | ForEach-Object {
            if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
        }) -join ' '

        $proc = Start-Process -FilePath $GodotPath -ArgumentList $quotedArgs `
            -NoNewWindow -Wait -PassThru `
            -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog
        $combined = @()
        if (Test-Path $stdoutLog) { $combined += Get-Content $stdoutLog }
        if (Test-Path $stderrLog) { $combined += Get-Content $stderrLog }

        $badLines = @($combined | Where-Object { $_ -match 'SCRIPT ERROR|ERROR:' })
        if ($proc.ExitCode -ne 0 -or $badLines.Count -gt 0) {
            Write-Host "$Label failed (exit $($proc.ExitCode)):" -ForegroundColor Red
            $issues = @($combined | Where-Object { $_ -match 'SCRIPT ERROR|ERROR:|WARNING:' })
            if ($issues.Count -gt 0) {
                $issues | ForEach-Object { Write-Host $_ -ForegroundColor Red }
            } else {
                $combined | Select-Object -Last 40 | ForEach-Object { Write-Host $_ }
            }
            exit 1
        }
    } finally {
        Remove-Item -Force -ErrorAction SilentlyContinue $stdoutLog, $stderrLog
    }
}

$classCache = Join-Path $ProjectDir ".godot\global_script_class_cache.cfg"
if (-not (Test-Path $classCache)) {
    Write-Host "== Importing project class cache..."
    Invoke-GodotChecked -Arguments @("--headless", "--path", $ProjectDir, "--import") -Label "Project import"
}

$targetMap = @{
    "windows"       = @{ Preset = "Windows Desktop"; Out = (Join-Path $buildDir "windows\VOLTLINE.exe") }
    "windows-arm64" = @{ Preset = "Windows arm64";   Out = (Join-Path $buildDir "windows-arm64\VOLTLINE.exe") }
    "linux"         = @{ Preset = "Linux";           Out = (Join-Path $buildDir "linux\VOLTLINE.x86_64") }
    "linux-arm64"   = @{ Preset = "Linux arm64";     Out = (Join-Path $buildDir "linux-arm64\VOLTLINE.arm64") }
    "macos"         = @{ Preset = "macOS";           Out = (Join-Path $buildDir "macos\VOLTLINE-macos.zip") }
}

$selected = if ($Target -eq "all") {
    @("windows", "windows-arm64", "linux", "linux-arm64", "macos")
} else {
    @($Target)
}

foreach ($t in $selected) {
    $cfg = $targetMap[$t]
    $outPath = $cfg.Out
    $outDir = Split-Path -Parent $outPath
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    if (Test-Path $outPath) { Remove-Item -Force -Recurse $outPath }

    Write-Host "== Exporting [$t] ($($cfg.Preset)) -> $outPath"
    Invoke-GodotChecked -Arguments @("--headless", "--path", $ProjectDir, "--export-release", $cfg.Preset, $outPath) -Label "Export '$($cfg.Preset)'"

    if (-not (Test-Path $outPath) -or (Get-Item $outPath).Length -le 0) {
        throw "Export produced missing or empty output: $outPath"
    }
    $item = Get-Item $outPath
    Write-Host ("   OK: {0} ({1:N2} MB)" -f $item.FullName, ($item.Length / 1MB))
}
