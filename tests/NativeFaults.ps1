#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-Location -LiteralPath (Split-Path $PSScriptRoot -Parent)
$files='Guard','Room','SteamApi','SteamParty','PartyRules','NativeLink' | ForEach-Object {"src/$_.cs"}
Add-Type -Path ($files+'tests/NativeFaults.cs') -CompilerOptions '/define:NATIVE'
[WitchfireCoop.NativeFaults]::Test()
'PASS delayed transport with loss, reordered status, malformed packets and suspended membership'
