#requires -Version 7.6
# Offline only. No Steam, game process, profile, or installation is involved.
$ErrorActionPreference='Stop'
Set-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
$files=(& ./src/NativeFiles.ps1).Compiler+@('tests/CampaignLinkTests.cs')
Add-Type -Path $files -CompilerOptions '/define:NATIVE'
[WitchfireCoop.CampaignLinkTests]::Run()
