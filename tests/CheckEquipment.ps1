#requires -Version 7.6
# Match real key presses to native weapon states and selected closed saves.
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Build,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Session,
    [ValidatePattern('^[0-9a-f]{32}$')][string]$Prior,
    [switch]$LoadoutOnly,
    [ValidateSet('None','Host','Guest')][string]$Starter='None',[switch]$Matching,[switch]$Reverse,
    [switch]$Distinct,[switch]$Combat,[switch]$NewGuns)
$ErrorActionPreference='Stop'
if(!('WitchfireCoop.Guard' -as [type])){Add-Type -Path "$PSScriptRoot\..\src\Guard.cs"}
$guard=[WitchfireCoop.Guard]
$work="$PSScriptRoot\..\work\build-$Build\clean\work"
$root="$work\lab\$Session"
$key=if($Prior){$Prior}else{$Session}
function Read-Check([string]$File){
    $guard::Direct([IO.Path]::GetFullPath($File))
    [IO.File]::ReadAllText($File)
}
if((Test-Path "$work\lab\deployed.txt") -or (Read-Check "$root\returned\party.owner") -cne $Session){
    throw 'Wait for cleanup'
}
$types=@{Medium='HandCannon.Medium';Light='HandCannon.Light';Heavy='HandCannon.Heavy';Shotgun='Shotgun.Medium';Rifle='AutoRifle.Heavy'}
function Get-Actor([string]$option) { 'BP_'+$types[$option].Replace('.','_')+'_C' }
function Get-Loadout([string]$folder,[string]$kind) {
    $value=Read-Check "$folder\Slot_0.json" | ConvertFrom-Json -AsHashtable -Depth 512 -DateKind String
    $bag=$value.Save.PlayerController.ItemStorage
    $gear=@($bag.SaveLoadEquippedSlotData | Where-Object equipSlotTag -ceq 'Type.Item.Weapon')
    if($gear.Count -ne 1){throw 'Ambiguous loadout'}
    $ids=$gear[0].equippedSlotIds
    $expected=@('Medium')
    if($kind){$expected+=$kind}elseif($ids[1] -ne -1){throw 'Starter borrowed a secondary'}
    for($i=0;$i -lt $expected.Count;$i++){
        $match=@($bag.SaveLoadItemDataContainers | Where-Object slotId -eq $ids[$i])
        if($match.Count -ne 1 -or $match[0].bStashed -or
            $match[0].sourceHandle -cnotlike "*|$($types[$expected[$i]]).Common"){
            throw "Wrong $kind loadout at $i"
        }
    }
    if($Distinct){
        $guns=@($bag.SaveLoadItemDataContainers | Where-Object sourceHandle -cmatch '\|(HandCannon|Shotgun|AutoRifle)\.')
        $research=$value.Save.Subsystems.Research.SaveLoadResearchedProjects
        $unlocks=$value.Save.GameInstance.ProgressManager.IntegerMaps['Progression.Category.Unlocked.Items'].map
        $keys=@($unlocks.Keys | Where-Object {$_ -cmatch '^Type\.Item\.Weapon\.(HandCannon|Shotgun|AutoRifle)\.'})
        if($keys.Count -ne $expected.Count -or ($kind -and $unlocks["Type.Item.Weapon.$($types[$kind])"] -ne 1) -or
           $unlocks['Type.Item.Weapon.HandCannon.Medium'] -ne 1){throw "Weapon eligibility changed for $kind"}
        $projects=@($research.Keys | Where-Object {$_ -cmatch '^Research\.Weapon\.(HandCannon|Shotgun|AutoRifle)\.'})
        if($guns.Count -ne $expected.Count -or $projects.Count -ne $expected.Count -or
            ($kind -and $research["Research.Weapon.$($types[$kind])"] -ne 1) -or
            $research['Research.Weapon.HandCannon.Medium'] -ne 1 -or $ids.Count -ne 3 -or $ids[2] -ne -1){
            throw "Expected only Medium and $kind with their own unlocks"
        }
    }
    $value.GUID
}
function Confirm-Firing($lines,[string]$perspective,[string]$kind,[int]$index){
    $first=$null
    $shotTotal=$null
    $reloaded=$false
    foreach($line in $lines){
        if($line -notmatch " gear $perspective index=$index .* held=$(Get-Actor $kind)/(\d+)(?:\.0+)?/(\d+)(?:\.0+)?/(\d+)/(\d+)"){continue}
        $clip=[int]$Matches[1]
        $total=[int]$Matches[2]
        if([int]$Matches[3] -le 0 -or [int]$Matches[4] -le 0 -or $clip -gt $total){continue}
        if(!$first -and $clip -gt 0 -and $total -gt $clip){$first=@($clip,$total);continue}
        if(!$first){continue}
        # CurrentAmmo includes rounds in the magazine. Only firing changes the total.
        $spent=$first[0]-$clip
        if($spent -gt 0 -and $spent -le 3 -and $first[1]-$total -eq $spent){
            $shotTotal=$total
            $reloaded=$false
        }
        if($null -ne $shotTotal -and $clip -eq $first[0] -and $total -eq $shotTotal){$reloaded=$true}
    }
    if(!$reloaded){throw "$perspective $kind weapon did not fire and reload"}
    Write-Host "PASS $perspective $kind fired and reloaded from its own reserve."
    "$($first[0]),$($first[1]),$shotTotal"
}
$seen=@{}
$remote=@{}
foreach($role in 'Host','Guest'){
    $store="$work\quick-$key\$role"
    $seat="$root\$role\Witchfire\Saved"
    $kind=if(($role -eq 'Host') -xor $Reverse.IsPresent){'Heavy'}else{'Light'}
    if($Matching){$kind=if($Reverse){'Light'}else{'Heavy'}}
    $partner=if($role -eq 'Host'){'Guest'}else{'Host'}
    $other=if($Matching){$kind}elseif($Starter -eq $partner){''}elseif($kind -eq 'Heavy'){'Light'}else{'Heavy'}
    if($NewGuns){
        if($Starter -ne 'None' -or $Matching){throw 'Expected two different research weapons'}
        $kind,$other=if($kind -eq 'Heavy'){'Shotgun','Rifle'}else{'Rifle','Shotgun'}
    }
    if($role -eq $Starter){$kind=''}
    $second=[array]::IndexOf(@('','Light','Heavy','Shotgun','Rifle'),$kind)
    if((Read-Check "$seat\gear.result") -cne "$Session $second!"){throw "Missing confirmed $role weapon"}
    if((Read-Check "$seat\gear.local") -cne $Session -or (Read-Check "$store\current.txt") -cne $Session){
        throw 'Wrong test or selection'
    }
    $prev=Read-Check "$store\$Session.previous"
    if($prev -cnotmatch '^[0-9a-f]{32}$' -or $prev -ceq $Session){throw 'Missing original selection'}
    $id=Get-Loadout "$store\$prev" $kind
    if(!$id -or $seen.ContainsKey($id)){throw 'Missing or duplicate identity'}
    $seen[$id]=$true
    $saved=if(Test-Path -LiteralPath "$seat\confirmed-gear"){"$seat\confirmed-gear"}else{"$seat\SaveGames"}
    if($id -cne (Get-Loadout "$store\$Session" $kind) -or
        $guard::Hash("$saved\Slot_0.json") -cne $guard::Hash("$store\$Session\Slot_0.json")){
        throw 'Different player or selected file'
    }
    $lines=(Read-Check "$seat\Party.log") -split '\r?\n'
    if($lines -match 'native error|gear error|exit unavailable|rescue wipe' -or
        @($lines -match ' ready Play ').Count -ne 1 -or @($lines -match ' exit consent ').Count -ne 1){
        throw 'Movement or extraction unavailable'
    }
    if(!($lines -match "exit returning wins=")){throw "No return recorded in $role"}
    if($kind){
        if(!($lines -match "gear own index=0 .*secondary=$(Get-Actor $kind)/[1-9]") -or
           !($lines -match "gear own index=1 .*held=$(Get-Actor $kind)/[1-9]")){
            throw "No usable $kind loadout in $role"
        }
    }elseif(!($lines -match 'gear own index=0 .*secondary=- held=BP_HandCannon_Medium_C/') -or
            $lines -match 'gear own index=1 |gear own .* secondary=BP_HandCannon_'){
        throw "Starter $role gained a live weapon"
    }
    if($role -eq 'Host' -and ($Matching -or !$other) -and $lines -match 'equipment visiting |equipment retired '){
        throw 'Unexpected visit permission for a known or absent secondary'
    }
    if($Distinct -and $role -eq 'Host' -and $other -and !$Matching){
        $peer=$other
        if(@($lines -match "equipment visiting $peer$").Count -ne 1 -or
            @($lines -match "equipment retired Type\.Item\.Weapon\.$([regex]::Escape($types[$peer]))$").Count -ne 1){
            throw "Visit permission for $peer did not open and close exactly once"
        }
    }
    if(!$LoadoutOnly){
        $models=($lines -match ' partner hand cannon r_weapon ') -join ' '
        if(!$other -and ($models -notmatch 'BP_HandCannon_Medium_C ' -or $models -match 'BP_HandCannon_(Heavy|Light)_C ')){
            throw "Expected only the starter model on $partner"
        }
        if($other -and $models -notmatch "BP_HandCannon_Medium_C .*$(Get-Actor $other) .*BP_HandCannon_Medium_C "){
            throw "Missing partner draw or holster in $role"
        }
        if($role -eq 'Guest'){
            $authority=$second+1
            # The starter and secondary may have different table sizes. Check
            # exact resolved counts at draw, then attribute shot and reload to
            # the server-confirmed selection, even if the sizes match.
            foreach($gun in $kind,'Medium'){
                if(!$gun){continue}
                $idCode=if($gun -eq 'Medium'){1}else{$authority}
                $tables=@($lines -match " audio resolved weapon $([regex]::Escape($types[$gun])) ")
                if($tables.Count -ne 1 -or $tables[0] -notmatch ' ([1-9]\d*)/\1 ready=true$'){
                    throw "Incomplete guest sound table for $gun"
                }
                $count=$Matches[1]
                $held=$shot=$confirmed=$false
                foreach($event in $lines){
                    if($event -match ' equipment authority '){
                        $held=$event -match " equipment authority $idCode own=$idCode$"
                        $shot=$false
                    }
                    if(!$held){continue}
                    if($event -match " shot native sound table $count$"){$shot=$true}
                    if($shot -and $event -match " reload native sound table $count$"){$confirmed=$true;break}
                }
                if(!$confirmed){throw "Missing guest shot and reload with $gun sound table"}
                "PASS $gun resolved $count guest cues and used the table for firing and reloading."
            }
            $choices=($lines -match ' equipment authority ') -join ' '
            if($kind -and $choices -notmatch "authority $authority own=$authority.*authority 1 own=1"){throw "Missing server switch confirmation"}
        }
        if($lines -match 'partner display unavailable|feedback unavailable|ammo unavailable|audio unavailable|weapon expired|weapon restore refused|gear error'){
            throw "Weapon or partner update failed in $role"
        }
        if($Combat -and $kind){
            $actions=($lines -match 'gear punch |gear melee returned |sights samples=') -join ' '
            if($actions -notmatch "gear punch $(Get-Actor $kind) .*gear melee returned $(Get-Actor $kind) .*sights samples=\d+ invalid=0 min=([\d.]+) max=([\d.]+) released=([\d.]+)" -or
                [double]$Matches[1] -le 0 -or [double]$Matches[2]-[double]$Matches[1] -gt 2 -or [double]$Matches[3] -le [double]$Matches[2]){
                throw "No confirmed $role melee recovery and stable sights"
            }
            "PASS $role recovered from melee and released steady sights on $kind."
        }
        if(Test-Path -LiteralPath "$root\Host\Witchfire\Saved\gearammo.local"){
            if($role -eq 'Host'){
                if((Read-Check "$seat\gearammo.local") -cne $Session -or
                    @($lines -match "gear pickup independent ").Count -ne 1 -or
                    @($lines -match "ammo result \d+ gain=[1-9].* held=[1-9].* stowed=[1-9]").Count -ne 1 -or
                    @($lines -match 'gear original true ').Count -ne 1){
                    throw 'Personal secondary pickup or original host pickup not confirmed'
                }
                "PASS one personal pickup replenished both reserves, original available to host."
            }elseif(@($lines -match 'ammo feedback \+[1-9]').Count -ne 1){
                throw 'No unique guest feedback for ammo'
            }
        }
        if($role -eq 'Guest' -and (Test-Path -LiteralPath "$root\Host\Witchfire\Saved\gearammo.local")){
            $rows=@($lines -match 'gear own index=1 ')
            if($rows[-1] -notmatch "primary=BP_HandCannon_Medium_C/6(?:\.0+)?/90(?:\.0+)?/"){
                throw 'No guest-side replication to stowed primary'
            }
        }
        $secondary=if($kind){Confirm-Firing $lines own $kind 1}
        $primary=Confirm-Firing $lines own Medium 0
        if($role -eq 'Host'){
            $remote.Secondary=if($other){Confirm-Firing $lines other $other 1}
            $remote.Primary=Confirm-Firing $lines other Medium 0
        }elseif($secondary -cne $remote.Secondary -or $primary -cne $remote.Primary){
            throw 'Guest and authority ammunition do not agree'
        }
    }
    if($kind){"PASS $role saved a distinct $kind secondary and a Medium primary."}
    else{"PASS $role kept the starter alone."}
}
# A trigger that was already held when the native life fired can remain
# latched. A later tap alone does not exercise this case.
$hostDir="$root\Host\Witchfire\Saved"
if(Test-Path -LiteralPath "$hostDir\fireguest.local"){
    $authority=(Read-Check "$hostDir\Party.log") -split '\r?\n'
    foreach($side in 'Guest','Host'){
        $index=if($side -eq 'Host'){1}else{2}
        $order=3-$index
        $user=(Read-Check "$root\$side\Witchfire\Saved\Party.log") -split '\r?\n'
        if((Read-Check "$hostDir\fire$($side.ToLowerInvariant()).local") -cne $Session -or
           $user -match 'rescue stopped|fixture failed' -or
           @($user -match 'rescue released fire BP_HandCannon_(Light|Heavy)_C').Count -ne 1 -or
           !($user -match 'rescue camera released true')){
            throw "Missing native release and control recovery for $side"
        }
        $idLine=$user -match ' ready Play ' | Select-Object -First 1
        if($idLine -notmatch ' ready Play -?\d+ (\d+) '){throw "Missing $side player"}
        $player=$Matches[1]
        $start=$end=$null
        foreach($line in $authority){
            if($line -match "fixture held shot $order BP_HandCannon_(Light|Heavy)_C ammo=([\d.]+)"){
                $start=[double]$Matches[2]
            }
            if($line -match "rescue complete seat=$index .* health=35%"){
                $end=$line.Substring(0,8)
                break
            }
        }
        if(!$end -or !$start){throw "Missing held shot or rescue for $side"}
        $totals=@()
        $restored=$false
        $down=$false
        foreach($line in $authority){
            if($line -match "rescue down seat=$index$"){$down=$true;continue}
            if(!$down -or $line -notmatch " view .*players=.*\b$player/-?\d+/-?\d+/-?\d+/\d+/(\d+)"){continue}
            $delta=(([timespan]::Parse($line.Substring(0,8))-[timespan]::Parse($end)).TotalSeconds+86400)%86400
            if($delta -ge 86394){$totals+=[int]$Matches[1]}
            if($delta -in 2,3,4,5 -and $totals.Count -and [int]$Matches[1] -lt $totals[-1]){$restored=$true}
        }
        if($totals.Count -lt 4 -or @($totals|Sort-Object -Unique).Count -ne 1 -or
           $start-$totals[0] -notin 0,1 -or !$restored){throw "Unstable downed ammo or missing shot after $side revival"}
        "PASS $side released a held trigger, kept $($totals[0]) rounds through rescue and fired again."
    }
}
