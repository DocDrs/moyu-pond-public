#requires -Version 7.0
param(
    [Parameter(Mandatory)][string]$Godot,
    [Parameter(Mandatory)][string]$Templates,
    [string]$DotNet = "dotnet",
    [string]$Python = "python"
)
$ErrorActionPreference = "Stop"
$project = Split-Path -Parent $PSScriptRoot
$build = Join-Path $project "build"
$package = Join-Path $build "MoyuPond"
$patched = Join-Path $build "wallpaper-template"
$portable = Join-Path $build "isolated-build-profile"
New-Item -ItemType Directory -Force -Path $package,$patched,(Join-Path $portable "Roaming"),(Join-Path $portable "Local") | Out-Null
New-Item -ItemType File -Force -Path (Join-Path $build ".gdignore") | Out-Null
$oldAppData = $env:APPDATA
$oldLocalAppData = $env:LOCALAPPDATA
try {
    $env:APPDATA = Join-Path $portable "Roaming"
    $env:LOCALAPPDATA = Join-Path $portable "Local"
    $icon = Join-Path $project "assets/app/moyu_pond.ico"
    foreach ($name in @("windows_release_x86_64.exe", "windows_debug_x86_64.exe")) {
        & $Python (Join-Path $PSScriptRoot "prepare_wallpaper_template.py") (Join-Path $Templates $name) (Join-Path $patched $name) --icon $icon
        if ($LASTEXITCODE) { throw "Could not prepare Godot template: $name" }
    }
    & $DotNet publish (Join-Path $project "platform/windows/wallpaper/WallpaperHost.csproj") -c Release -r win-x64 --self-contained true -o (Join-Path $package "wallpaper")
    if ($LASTEXITCODE) { throw "Wallpaper bridge build failed" }
    & $Godot --headless --path $project --editor --import --quit
    if ($LASTEXITCODE) { throw "Godot import failed" }
    & $Godot --headless --path $project --export-release "Windows Desktop" (Join-Path $package "MoyuPond.exe")
    if ($LASTEXITCODE) { throw "Godot export failed" }
    Write-Output "Windows package: $package"
} finally {
    $env:APPDATA = $oldAppData
    $env:LOCALAPPDATA = $oldLocalAppData
}
