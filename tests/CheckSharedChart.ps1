#requires -Version 7.6
# One player used the native pickup. Inspect two saved copies after the
# launcher has closed both visits, never an installed or solo profile.
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Build,
      [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Base,
      [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Field,
      [ValidateSet('Host','Guest')][string]$Collector='Host')
$ErrorActionPreference='Stop'
if(!('WitchfireCoop.Guard' -as [type])){Add-Type -Path "$PSScriptRoot\..\src\Guard.cs"}
$lab=Join-Path (Split-Path -Parent $PSScriptRoot) "work\build-$Build\clean\work\lab"
[WitchfireCoop.Guard]::Direct($lab)
if($Base -ceq $Field -or (Test-Path -LiteralPath "$lab\deployed.txt")){throw 'Incomplete chart visit'}
function Read-ChartFile([string]$path){
    [WitchfireCoop.Guard]::Direct($path)
    [IO.File]::ReadAllText($path)
}
$owners=@{}
$chart='/Game/Gameplay/Inventory/Data/AdventureItemsData.AdventureItemsData|NavigationChart.Tower'
foreach($id in $Base,$Field){
    $map=Read-ChartFile "$lab\$id\playing.local"
    if((Read-ChartFile "$lab\$id\returned\party.owner") -cne $id -or
        ($id -ceq $Base -and $map -cne 'Home') -or ($id -ceq $Field -and $map -cnotin 'Prologue','Tower')){
        throw 'Missing character recovery or wrong map'
    }
    foreach($seat in 'Host','Guest'){
        $saved="$lab\$id\$seat\Witchfire\Saved"
        $log=Read-ChartFile "$saved\Party.log"
        if($log -match 'native error|chart unavailable|station failed|exit unavailable' -or $log -notmatch 'ready Play '){
            throw 'Unverified game'
        }
        $data=ConvertFrom-Json -InputObject (Read-ChartFile "$saved\SaveGames\Slot_0.json") -Depth 512 -AsHashtable -DateKind String
        if($data.GUID -notmatch '^[a-f0-9]{32}$'){throw 'Missing character'}
        if($id -ceq $Base){
            if($owners.ContainsKey($data.GUID) -or $log -notmatch 'chart opening own=0' -or
                $log -notmatch 'chart confirmed Tower' -or $log -notmatch 'home consent [14]'){
                throw "Unverified chart at home for $seat"
            }
            if($seat -eq $Collector -and ($log -notmatch 'chart binding [EF]' -or $log -notmatch 'chart input true')){
                throw 'Missing input from the expected collector'
            }
            if($seat -eq 'Host' -and $log -notmatch 'station choice 4 permitted=true'){
                throw 'Missing native Island permission'
            }
            if($log -notmatch 'ISLAND CHART SHARED'){throw 'Missing shared chart feedback'}
            $owners[$data.GUID]=$seat
        }
        $items=@($data.Save.PlayerController.ItemStorage.SaveLoadItemDataContainers | Where-Object {$_.sourceHandle -ceq $chart})
        if($owners[$data.GUID] -cne $seat -or $items.Count -ne 1 -or $items[0].itemCount -ne 1 -or $items[0].bStashed -ne $false){
            throw "Wrong chart or identity for $seat in $map"
        }
    }
}
'PASS one native chart unlocked the Island. Separate saved characters still owned exactly one chart each after departure.'
