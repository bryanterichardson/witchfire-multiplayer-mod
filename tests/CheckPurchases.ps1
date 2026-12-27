#requires -Version 7.6
# Recheck a completed paired purchase after the games and loader are gone.
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Build,
      [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Base,
      [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Field)
$ErrorActionPreference='Stop'
& "$PSScriptRoot\CheckPortalPair.ps1" -Build $Build -Base $Base -Field $Field
$lab=Join-Path (Split-Path -Parent $PSScriptRoot) "work\build-$Build\clean\work\lab"
function Read-PurchaseFile([string]$path){
    [WitchfireCoop.Guard]::Direct($path)
    [IO.File]::ReadAllText($path)
}
foreach($seat in 'Host','Guest'){
    $start="$lab\$Base\$seat\Witchfire\Saved"
    $end="$lab\$Field\$seat\Witchfire\Saved"
    $before=Read-PurchaseFile "$start\Party.log"
    $after=Read-PurchaseFile "$end\Party.log"
    if($before -match 'xp error' -or $before -notmatch 'xp purchase level=2 .*fire=18800 ' -or
        $after -notmatch 'ranks ready' -or $after -notmatch 'exit starting Witchfire=18800 '){
        throw "Missing purchase or live confirmation for $seat"
    }
    $ranks=if($seat -eq 'Host'){'1,0,0,0,0,0'}else{'0,1,0,0,0,0'}
    if((Read-PurchaseFile "$start\exit.result") -cne "$Base home,4,0,20000,0,18800,1R$ranks,1200,0,1!"){
        throw "Unverified purchase price or ranks for $seat"
    }
    $data=ConvertFrom-Json -InputObject (Read-PurchaseFile "$end\SaveGames\Slot_0.json") -AsHashtable -Depth 512 -DateKind String
    $stats=$data.Save.Player.AbilitySystem.SaveLoadPropertyValues
    $values=foreach($attr in 'Flesh','Mind','Blood','Witchery','Arsenal','Faith'){ $stats[$attr+'Level'] }
    $funds=@($data.Save.PlayerController.ItemStorage.SaveLoadItemDataContainers | Where-Object {$_.sourceHandle -clike '*|Currency.Witchfire.Volatile'})
    if($data.PlayerLevel -ne 2 -or ($values -join ',') -cne $ranks -or $funds.Count -ne 1 -or $funds[0].itemCount -ne 18800 -or
        $stats.LevelPoints -ne 1 -or $stats.AvailableLevelPoints -ne 0 -or $stats.GnosisLevel -ne 0 -or $stats.GnosisLevelUpCounter -ne 1){
        throw "Inconsistent purchase after travel for $seat"
    }
}
'PASS host Flesh and guest Mind persisted with one 1200 charge apiece and 18800 remaining.'
