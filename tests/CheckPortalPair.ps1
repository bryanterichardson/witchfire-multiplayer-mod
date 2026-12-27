#requires -Version 7.6
# Read only disposable visits from a completed native station test.
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Build,
      [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Base,
      [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Field,
      [ValidatePattern('^[0-9a-f]{32}$')][string]$Regroup,
      [switch]$Equipment,[switch]$Reverse,[switch]$Research,[switch]$Claims)
$ErrorActionPreference='Stop'
if(!('WitchfireCoop.Guard' -as [type])){Add-Type -Path "$PSScriptRoot\..\src\Guard.cs"}
$lab=Join-Path (Split-Path -Parent $PSScriptRoot) "work\build-$Build\clean\work\lab"
[WitchfireCoop.Guard]::Direct($lab)
if($Base -ceq $Field -or (Test-Path -LiteralPath "$lab\deployed.txt")){throw 'Incomplete native visit'}
function Read-JourneyFile([string]$path){
    [WitchfireCoop.Guard]::Direct($path)
    [IO.File]::ReadAllText($path)
}
foreach($id in $Base,$Field){
    $map=if($id -ceq $Base){'Home'}else{'Prologue'}
    if((Read-JourneyFile "$lab\$id\returned\party.owner") -cne $id -or (Read-JourneyFile "$lab\$id\playing.local") -cne $map){
        throw "Missing recovery receipt for $map"
    }
}
$seen=@{}
$initial=@{}
$final=@{}
foreach($seat in 'Host','Guest'){
    $start="$lab\$Base\$seat\Witchfire\Saved"
    $end="$lab\$Field\$seat\Witchfire\Saved"
    $before=Read-JourneyFile "$start\Party.log"
    $after=Read-JourneyFile "$end\Party.log"
    if(($before+$after) -match 'native error|fixture failed|station failed|exit unavailable' -or
        $before -notmatch 'home consent 4' -or
        ($seat -eq 'Host' -and ($before -notmatch 'station current 6 permitted=true' -or $before -notmatch 'home selection 4' -or $before -notmatch 'home travel held Level.Prologue'))){
        throw "Missing portal agreement for $seat"
    }
    foreach($record in $before,$after){
        if($record -match 'trigger alignment unavailable|barrel alignment unavailable' -or
            $record -notmatch 'partner trigger error=(0\.0[0-9]{2})\b'){
            throw "Unverified third-person grip for $seat"
        }
    }
    $owners=foreach($path in $start,$end){
        (ConvertFrom-Json -InputObject (Read-JourneyFile "$path\SaveGames\Slot_0.json") -Depth 512 -AsHashtable -DateKind String).GUID
    }
    if(!$owners[0] -or $owners[0] -ne $owners[1] -or $seen.ContainsKey($owners[0])){throw 'Wrong character after departure'}
    $seen[$owners[0]]=$seat
    if($after -notmatch 'ready Play ([1-9][0-9]*) ([0-9]+) ([0-9]+)'){throw "No entry signal from $seat"}
    $seed,$self,$other=$Matches[1],$Matches[2],$Matches[3]
    if($seat -eq 'Host'){
        $expected=$seed
        $a,$b=$self,$other
    }elseif($seed -ne $expected -or $self -ne $b -or $other -ne $a){throw 'Players or visit differ'}
    foreach($row in ($after -split '\r?\n')){
        if($Regroup -and $row -match 'passage start '){break}
        if($row -notmatch "view $seat Prologue .* players=$self/(-?\d+)/(-?\d+)/-?\d+/(\d+)/\d+,$other/(-?\d+)/(-?\d+)/"){continue}
        $pos=@([int]$Matches[1],[int]$Matches[2],[int]$Matches[4],[int]$Matches[5])
        if($Matches[3] -eq '6' -and !$initial.ContainsKey($self)){ $initial[$self]=$pos }
        if($Matches[3] -eq '5' -and $initial.ContainsKey($self)){ $final[$self]=$pos }
    }
    if(!$final.ContainsKey($self) -or
       [math]::Abs($final[$self][0]-$initial[$self][0])+[math]::Abs($final[$self][1]-$initial[$self][1]) -lt 100){
        throw "Missing movement or shot from $seat"
    }
}
foreach($axis in 0,1){
    if([math]::Abs($final[$a][$axis]-$final[$b][$axis+2]) -gt 50 -or [math]::Abs($final[$b][$axis]-$final[$a][$axis+2]) -gt 50){
        throw 'The two views do not agree on final positions'
    }
}
'PASS native Outskirts start and automatic paired departure, separate characters, matching visit, both moved and fired, positions agreed.'
if($Regroup){
    if($Regroup -in $Base,$Field -or (Read-JourneyFile "$lab\$Regroup\returned\party.owner") -cne $Regroup -or
        (Read-JourneyFile "$lab\$Regroup\playing.local") -cne 'Home'){throw 'No completed return to the Hermitorium'}
    foreach($seat in 'Host','Guest'){
        $fieldDir="$lab\$Field\$seat\Witchfire\Saved"
        $last="$lab\$Regroup\$seat\Witchfire\Saved"
        $trip=Read-JourneyFile "$fieldDir\Party.log"
        $log=Read-JourneyFile "$last\Party.log"
        $receipt=Read-JourneyFile "$fieldDir\exit.result"
        if($seat -eq 'Guest'){
            if($trip -notmatch 'exit cancel[\s\S]*exit status Offer'){throw 'Missing declined first vote'}
            $gold,$fire=3,73
            $expectedReceipt='passage,1,3,0,0,3,0,73,0,0!'
        }else{
            if($trip -notmatch 'passage check .* allowed=true'){throw 'Unavailable interaction'}
            $gold,$fire=5,121
            $expectedReceipt='passage,1,5,3,0,5,0,121,0,73!'
        }
        if($receipt -cne "$Field $expectedReceipt" -or $trip -match 'passage failed|home error' -or
            $log -match 'native error|exit unavailable' -or $log -notmatch 'ready Play ' -or
            $log -notmatch "exit starting Witchfire=$fire " -or $log -notmatch "exit start gold=$gold "){
            throw "Return or live balances failed for $seat"
        }
        $character=ConvertFrom-Json -InputObject (Read-JourneyFile "$last\SaveGames\Slot_0.json") -Depth 512 -AsHashtable -DateKind String
        if($seen[$character.GUID] -cne $seat){throw 'Unexpected identity after the passage'}
        $history=$character.Save.GameInstance.ProgressManager.IntegerMaps.'Progression.Category.Levels.Extractions'.map
        foreach($level in 'Level.Tower','Level.Village','Level.Prologue'){
            if([int]$history.$level -ne 0){throw "Unrequested extraction on $level"}
        }
    }
    'PASS declined then accepted passage, both characters home with separate test earnings and no expedition wins.'
}

if($Equipment){
    $tripIDs=@($Base,$Field)
    if($Regroup){$tripIDs+=$Regroup}
    foreach($visit in $tripIDs){
        foreach($seat in 'Host','Guest'){
            $code=if(($seat -eq 'Host') -xor $Reverse.IsPresent){2}else{1}
            $kind=if($code -eq 1){'Light'}else{'Heavy'}
            $dir="$lab\$visit\$seat\Witchfire\Saved"
            $flag=if($seat -eq 'Host'){"deferred$code"}else{"secondary$code"}
            if((Read-JourneyFile "$dir\$flag.local") -cne $visit){throw 'Missing loadout for this map'}
            $record=Read-JourneyFile "$dir\Party.log"
            $pattern=if($seat -eq 'Host'){"second weapon host BP_HandCannon_$($kind)_C"}else{"equipment second confirmed BP_HandCannon_$($kind)_C"}
            if($record -notmatch $pattern -or $record -match 'partner display unavailable|equipment guest refused|weapon restore refused|native error'){
                throw "Missing live weapon on $seat"
            }
            if($seat -eq 'Host'){
                $guestKind=if($kind -eq 'Light'){'Heavy'}else{'Light'}
                if($record -notmatch 'equipment verified separate host bag' -or
                   $record -notmatch "equipment retired Type\.Item\.Weapon\.HandCannon\.$guestKind" -or
                   $record -match 'equipment discard |visit ended|inventory changed|guest weapon leaked'){
                    throw 'Server did not retain a separate inventory and close the guest permission'
                }
                if($visit -ceq $Regroup -and (Read-JourneyFile "$dir\gear.closed") -cne $visit){
                    throw 'No closure receipt from final home visit'
                }
            }
            if($visit -cne $Regroup -and (Read-JourneyFile "$dir\gear.result") -cne "$visit $code!"){throw 'Missing live equipment receipt'}
            $selected=if(Test-Path -LiteralPath "$dir\confirmed-gear"){"$dir\confirmed-gear"}else{"$dir\SaveGames"}
            $character=ConvertFrom-Json -InputObject (Read-JourneyFile "$selected\Slot_0.json") -Depth 512 -AsHashtable -DateKind String
            if($seen[$character.GUID] -cne $seat){throw 'Unexpected loadout identity'}
            if($visit -ceq $Regroup){
                $store=Join-Path (Split-Path -Parent $lab) "quick-$Base\$seat"
                if((Read-JourneyFile "$store\current.txt") -cne $Field -or (Test-Path -LiteralPath "$store\$Regroup")){
                    throw 'Discarded home visit replaced a character'
                }
                $kept=ConvertFrom-Json -InputObject (Read-JourneyFile "$store\$Field\Slot_0.json") -Depth 512 -AsHashtable -DateKind String
                if($seen[$kept.GUID] -cne $seat){throw 'Different selected character'}
                $keptBag=$kept.Save.PlayerController.ItemStorage
                $project=$kept.Save.Subsystems.Research.SaveLoadResearchedProjects
                $unlocked=$kept.Save.GameInstance.ProgressManager.IntegerMaps['Progression.Category.Unlocked.Items'].map
                $other=if($kind -eq 'Light'){'Heavy'}else{'Light'}
                if($project["Research.Weapon.HandCannon.$kind"] -ne 1 -or $unlocked["Type.Item.Weapon.HandCannon.$kind"] -ne 1 -or
                    $project.Contains("Research.Weapon.HandCannon.$other") -or $unlocked.Contains("Type.Item.Weapon.HandCannon.$other") -or
                    ($keptBag.SaveLoadItemDataContainers | Where-Object sourceHandle -like "*|HandCannon.$other.*")){
                    throw 'Equipment or research transferred to the selected character'
                }
            }
            $bag=$character.Save.PlayerController.ItemStorage
            $weapons=@($bag.SaveLoadItemDataContainers | Where-Object sourceHandle -clike '*|HandCannon.*')
            $item=@($weapons | Where-Object sourceHandle -clike "*|HandCannon.$kind.Common")
            $gear=@($bag.SaveLoadEquippedSlotData | Where-Object equipSlotTag -ceq 'Type.Item.Weapon')
            if($weapons.Count -ne 2 -or $item.Count -ne 1 -or $gear.Count -ne 1 -or
               ($visit -cne $Regroup -and $item[0].slotId -ne $gear[0].equippedSlotIds[1])){
                throw "Unexpected stored loadout for $seat"
            }
        }
    }
    'PASS separate loadouts and identities across all paired portal visits.'
}
if($Research){
    if(!$Regroup -or $Equipment){throw 'Research requires a complete independent round trip'}
    foreach($seat in 'Host','Guest'){
        $own,$peer=if($seat -eq 'Host'){'Shotgun.Medium','AutoRifle.Heavy'}else{'AutoRifle.Heavy','Shotgun.Medium'}
        $key=[regex]::Escape($own)
        $start=Read-JourneyFile "$lab\$Base\$seat\Witchfire\Saved\Party.log"
        $work=Read-JourneyFile "$lab\$Field\$seat\Witchfire\Saved\Party.log"
        $regroupLog=Read-JourneyFile "$lab\$Regroup\$seat\Witchfire\Saved\Party.log"
        if(($start+$work+$regroupLog) -match 'study error' -or
           $start -notmatch "study started $key required=20(?:\.0+)?\b" -or
           $work -notmatch "study progressed $key .* to=20(?:\.0+)? complete=true" -or
           $regroupLog -notmatch "study regroup $key units=20(?:\.0+)? count=1 complete=true" -or
           $regroupLog -notmatch "study claim $key recorded=true duplicate=false item=(true|false)"){
            throw "$seat did not complete and claim exactly its own project"
        }
        $store=Join-Path (Split-Path -Parent $lab) "quick-$Base\$seat"
        if((Read-JourneyFile "$store\current.txt") -cne $Field){throw "Unexpected selected revision for $seat"}
        foreach($visit in $Base,$Field){
            $save=ConvertFrom-Json -InputObject (Read-JourneyFile "$store\$visit\Slot_0.json") -Depth 512 -AsHashtable -DateKind String
            $projects=$save.Save.Subsystems.Research
            $list=@($projects.SaveLoadCurrentProjects)
            $units=if($visit -eq $Base){0}else{20}
            if($seen[$save.GUID] -cne $seat -or $list.Count -ne 1 -or
               $list[0].projectHandle -cnotlike "*|Research.Weapon.$own" -or
               $list[0].timeUnits -ne $units -or
               $projects.SaveLoadResearchedProjects.Contains("Research.Weapon.$peer") -or
               $projects.SaveLoadResearchedProjects.Contains("Research.Weapon.$own")){
                throw "$seat project changed before its claim"
            }
        }
        # ClaimResearch writes access and history. Equipping is a separate
        # operation. This final local world is discarded when the trial ends.
        $homePath="$lab\$Regroup\$seat\Witchfire\Saved\SaveGames\Slot_0.json"
        $localSave=ConvertFrom-Json -InputObject (Read-JourneyFile $homePath) -Depth 512 -AsHashtable -DateKind String
        $history=$localSave.Save.Subsystems.Research
        $access=$localSave.Save.GameInstance.ProgressManager.IntegerMaps['Progression.Category.Unlocked.Items'].map
        $bag=$localSave.Save.PlayerController.ItemStorage.SaveLoadItemDataContainers
        if($seen[$localSave.GUID] -cne $seat -or @($history.SaveLoadCurrentProjects).Count -or
           $history.SaveLoadResearchedProjects["Research.Weapon.$own"] -ne 1 -or
           $history.SaveLoadResearchedProjects.Contains("Research.Weapon.$peer") -or
           $access["Type.Item.Weapon.$own"] -ne 1 -or $access.Contains("Type.Item.Weapon.$peer") -or
           @($bag | Where-Object sourceHandle -clike "*|$own.*").Count -gt 1 -or
           @($bag | Where-Object sourceHandle -clike "*|$peer.*").Count){throw "Incorrect local unlock for $seat"}
        "PASS $seat saved $own at 0 and 20, reopened it, claimed once and unlocked it locally. Field time accelerated."
    }
}
if($Claims){
    foreach($seat in 'Host','Guest'){
        $own,$peer=if($seat -eq 'Host'){'Shotgun.Medium','AutoRifle.Heavy'}else{'AutoRifle.Heavy','Shotgun.Medium'}
        $work=Join-Path (Split-Path -Parent $lab) "quick-$Base\$seat"
        if((Read-JourneyFile "$work\current.txt") -cne $Base){throw 'Missing banked research'}
        $path="$lab\$Field\$seat\Witchfire\Saved"
        $record=Read-JourneyFile "$path\Party.log"
        $arrival=Read-JourneyFile "$lab\$Base\$seat\Witchfire\Saved\Party.log"
        $type=if($seat -eq 'Host'){'second weapon host BP_Shotgun_Medium_C'}else{'equipment second confirmed BP_AutoRifle_Heavy_C'}
        $project=[regex]::Escape($own)
        if($arrival -match 'study error|study equip unavailable' -or
           $arrival -notmatch "study claim $project recorded=true duplicate=false" -or
           $arrival -notmatch "study equip $project stored=true slot=([1-9][0-9]*) live=BP_" -or
           $record -notmatch $type -or $record -match 'equipment guest refused|weapon restore refused|native error'){
            throw "Missing live claim, inventory action or subsequent weapon on $seat"
        }
        if($record -match 'study error' -or $record -notmatch "study retained $project claimed=true"){
            throw "Lost claim on next departure for $seat"
        }
        foreach($slot in "$work\$Base\Slot_0.json","$path\SaveGames\Slot_0.json"){
            $character=ConvertFrom-Json -InputObject (Read-JourneyFile $slot) -Depth 512 -AsHashtable -DateKind String
            $save=$character.Save
            $projects=$save.Subsystems.Research.SaveLoadResearchedProjects
            $items=$save.PlayerController.ItemStorage.SaveLoadItemDataContainers
            $keys=$save.GameInstance.ProgressManager.IntegerMaps['Progression.Category.Unlocked.Items'].map
            $bag=$save.PlayerController.ItemStorage
            $selected=@($bag.SaveLoadEquippedSlotData | Where-Object equipSlotTag -ceq 'Type.Item.Weapon')
            $weapon=@($items | Where-Object sourceHandle -clike "*|$own.Common")
            $detail=@($bag.SaveLoadWeaponDataDetails | Where-Object sourceHandle -clike "*|$own.Common")
            if($weapon.Count -ne 1 -or $detail.Count -ne 1 -or $weapon[0].detailsId -ne $detail[0].detailsId -or
               $weapon[0].itemCount -ne 1 -or $weapon[0].bStashed -or $selected.Count -ne 1 -or
               (($slot -ceq "$work\$Base\Slot_0.json" -or $seat -eq 'Guest') -and
                  $selected[0].equippedSlotIds[1] -ne $weapon[0].slotId)){
                throw "Saved weapon and equipped research slot differ for $seat"
            }
            if($seen[$character.GUID] -cne $seat -or $projects["Research.Weapon.$own"] -ne 1 -or
               $projects.Contains("Research.Weapon.$peer") -or $keys["Type.Item.Weapon.$own"] -ne 1 -or
               $keys.Contains("Type.Item.Weapon.$peer") -or
               @($items | Where-Object sourceHandle -clike "*|$peer.*").Count){
                throw "Unexpected items, research or access for $seat"
            }
        }
        "PASS $seat banked only $own, its research and unlock and kept them on the next Outskirts visit."
    }
}
