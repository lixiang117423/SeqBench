# One-command local Windows build for SeqBench (.exe NSIS + .msi WiX)
# Prerequisites on Windows: Node.js 22+, Rust (rustup), Visual Studio C++ Build Tools (MSVC), WebView2
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

Write-Host "== 1. Installing npm workspace dependencies =="
npm ci

Write-Host "== 2. Typecheck & Vitest unit tests =="
npm run typecheck
npm test

Write-Host "== 3. Staging Windows x64 engines =="
& (Join-Path $PSScriptRoot "fetch-win-engines.ps1")

Write-Host "== 4. Building Tauri v2 Windows installers (NSIS .exe + WiX .msi) =="
npm run tauri:build

Write-Host "== Build complete! Installers are in apps\desktop\src-tauri\target\release\bundle\ =="
