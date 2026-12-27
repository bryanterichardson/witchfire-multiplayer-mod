#requires -Version 7.6
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Build,[ValidatePattern('^[0-9a-f]{32}$')][string]$Session)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$work=Join-Path $root 'work'
if(!('RevisionTests' -as [type])){
    Add-Type -Path "$root\src\Guard.cs","$root\launcher\Characters.cs","$root\launcher\Ranks.cs","$root\launcher\CoopRevision.cs","$PSScriptRoot\RevisionTests.cs"
}
# Read only the empty preset from a locally compiled client.
[RevisionTests]::Run($work,"$work\build-$Build\clean\starter.json")
'PASS synthetic return staging, separate selections, reopen, original retention and rejection of cross-player, stale, changed, incomplete and repeated saves.'

if($Session){
    $stage="$work\build-$Build\clean\work\lab\$Session"
    # CheckNativeReturn also checks the session folder, owner, cleanup,
    # separate starter identities, seed and reciprocal player assignments.
    & "$PSScriptRoot\CheckNativeReturn.ps1" -Stage $stage
    & "$PSScriptRoot\CheckPersonalLoot.ps1" -Stage $stage
    $events=Get-Content -LiteralPath "$stage\Host\Witchfire\Saved\Party.log"
    $counts=@{}
    foreach($key in 'gold','token'){
        $grant=@($events -match " loot grant $key before=")
        if($grant.Count -ne 1 -or $grant[0] -notmatch 'before=0 after=([1-9]\d*)$'){throw 'Ambiguous exercise award'}
        $counts[$key]=[int]$Matches[1]
    }
    [RevisionTests]::CheckUnbanked($stage,$counts.gold,$counts.token)
    'PASS rejected the missing gold and token balances in the closed rehearsal slots. No slot was changed.'
}
