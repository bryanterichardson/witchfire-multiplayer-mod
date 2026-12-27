#requires -Version 7.6
# Read only the five disposable visits from one completed two-client exercise.
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Build,
      [Parameter(Mandatory)][ValidateCount(5,5)][ValidatePattern('^[0-9a-f]{32}$')][string[]]$Visits)
$ErrorActionPreference='Stop'
if(!('WitchfireCoop.Guard' -as [type])){Add-Type -Path "$PSScriptRoot\..\src\Guard.cs"}
$guard=[WitchfireCoop.Guard]
$lab=Join-Path (Split-Path -Parent $PSScriptRoot) "work\build-$Build\clean\work\lab"
$guard::Direct($lab)
if([IO.File]::Exists("$lab\deployed.txt") -or @($Visits | Sort-Object -Unique).Count -ne 5){throw 'Incomplete campaign'}
function Read-CampaignValue([string]$path) {
    $guard::Direct($path)
    [IO.File]::ReadAllText($path)
}
$all=$Visits
$First=$all[0]
$owners=@()
$maps='Home','Tower','Home','Village','Home'
for($i=0;$i -lt $all.Count;$i++){
    $id=$all[$i]
    if((Read-CampaignValue "$lab\$id\playing.local") -cne $maps[$i]){throw 'Wrong visit order'}
}
foreach($id in $all){
    if((Read-CampaignValue "$lab\$id\returned\party.owner") -cne $id){throw 'No recovery receipt'}
    foreach($seat in 'Host','Guest'){
        $log=Read-CampaignValue "$lab\$id\$seat\Witchfire\Saved\Party.log"
        if($log -match 'native error|fixture failed|exit unavailable' -or $log -notmatch 'ready Play '){throw "Unverified game $id"}
    }
}
foreach($seat in 'Host','Guest'){
    $slot=if($seat -eq 'Host'){1}else{2}
    if((Read-CampaignValue "$lab\$First\$seat\Witchfire\Saved\exit.result") -notmatch "^$First home,1,[0-9,]+,$slot!$"){throw 'Wrong starting selection'}
    $last=$all[4]
    if((Read-CampaignValue "$lab\$last\$seat\Witchfire\Saved\home.cards") -notmatch "^$last $slot,"){throw 'Selection lost on death'}
    if((Read-CampaignValue "$lab\$($all[3])\$seat\Witchfire\Saved\Party.log") -notmatch 'team defeated'){throw 'Expected team defeat'}
    if((Read-CampaignValue "$lab\$($all[1])\$seat\Witchfire\Saved\Party.log") -notmatch 'exit home wins=1'){throw 'Expected Island return'}
    $ids=foreach($id in $all[1..4]){
        $slotFile="$lab\$id\$seat\Witchfire\Saved\SaveGames\Slot_0.json"
        $character=ConvertFrom-Json -InputObject (Read-CampaignValue $slotFile) -Depth 512 -AsHashtable -DateKind String
        if($character.GUID -notmatch '^[0-9a-f]{32}$'){throw 'Missing identity'}
        $items=$character.Save.PlayerController.ItemStorage.SaveLoadItemDataContainers
        $pay=@($items | Where-Object {$_.sourceHandle -clike '*|Currency.Witchfire.Volatile'})
        $history=$character.Save.GameInstance.ProgressManager.IntegerMaps.'Progression.Category.Levels.Extractions'.map
        if($id -ne $all[3] -and ($pay.Count -ne 1 -or $pay[0].itemCount -ne 1340 -or
            $history.'Level.Tower' -ne 1 -or [int]$history.'Level.Village' -ne 0)){
            throw "Rewards or extraction record lost or duplicated for $seat after return."
        }
        $character.GUID
    }
    $owners+=$ids[0]
    $final=Read-CampaignValue "$lab\$last\$seat\Witchfire\Saved\Party.log"
    if($final -notmatch 'exit starting Witchfire=1340 '){throw 'Wrong live Witchfire after wipe'}
    if(!$ids[0] -or @($ids | Sort-Object -Unique).Count -ne 1){throw 'Character changed between worlds'}
}
if($owners[0] -eq $owners[1]){throw 'The two players shared a save.'}
'PASS 1,340 Witchfire and one Island return per character, no Coast win or duplicate rewards after defeat.'
'PASS one party from the Hermitorium through an Island extraction, a Coast wipe and a return home.'
