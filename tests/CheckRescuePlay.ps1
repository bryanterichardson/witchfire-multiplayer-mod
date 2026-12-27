param([Parameter(Mandatory)][string]$Stage,[switch]$PausedJoin)
$ErrorActionPreference='Stop'
& "$PSScriptRoot\CheckNativeAim.ps1" -Stage $Stage
$Stage=(Resolve-Path -LiteralPath $Stage).Path
$inputs=Get-Content -LiteralPath "$Stage\input.log"
$guestActions=Get-Content -LiteralPath "$Stage\Guest\Witchfire\Saved\Party.log"
if(!($inputs -match ' Guest Melee$') -or ($guestActions -match 'actions unavailable|actions missing') -or
   (($guestActions -join ' ') -notmatch 'fixture punch .*fixture melee returned weapon intact .* sights samples=')){
    throw 'No normal guest punch, intact weapon return and subsequent aim'
}
'PASS guest middle-mouse punch, re-equip with unchanged ammo, and both aim attempts.'
foreach($role in 'Host','Guest'){
    $log=Get-Content -LiteralPath "$Stage\$role\Witchfire\Saved\Party.log"
    if(!($log -match ' teammate cues ready') -or ($log -match 'rescue stopped|fixture failed|feedback unavailable|partner display unavailable') -or
        !($log -match ' rescue camera following') -or !($log -match ' rescue camera released true') -or
        !($log -match ' hud HOLD H TO REVIVE') -or !($log -match ' rescue wipe')){
        throw "Missing $role camera, helper prompt or wipe"
    }
    if(!($inputs -match " $role Help tap=True") -or !($inputs -match " $role Help tap=False")){
        throw "Missing $role input"
    }
    "PASS $role spectated, returned to their own camera and saw the team wipe."
}
$log=Get-Content -LiteralPath "$Stage\Host\Witchfire\Saved\Party.log"
if($PausedJoin){
    $ordered=($log -match '^.{9}(menu paused|control new isolated input|ready Play )') -join ' '
    if($ordered -notmatch 'menu paused .*control new isolated input .*ready Play '){
        throw 'Host did not pause before remote input creation and reach play'
    }
    'PASS Host paused during guest login and both players reached play.'
}
if(@($log -match 'rescue interrupted').Count -lt 2 -or @($log -match 'rescue complete').Count -ne 2){
    throw 'Expected two interruptions and two successful rescues'
}
foreach($seat in 1,2){
    $line=$log -match "rescue complete seat=$seat " | Select-Object -First 1
    if(!$line -or $line -notmatch 'hold=([\d.]+) range=([\d.]+) health=35%' -or
       [double]$Matches[1] -lt 4 -or [double]$Matches[2] -gt 200){
        throw "Unverified treatment at seat $seat"
    }
    "PASS $line"
}
# Check that the revived owner really got their gun back. The host
# authoritative count and the owner's own view must both have changed.
foreach($role in 'Guest','Host'){
    $mark=$inputs -match " $role AfterRevive$" | Select-Object -First 1
    if(!$mark){throw "Missing $role after-revive trigger"}
    $time=[timespan]::Parse($mark.Substring(0,8))
    $own=Get-Content -LiteralPath "$Stage\$role\Witchfire\Saved\Party.log"
    $ready=$own -match ' ready Play ' | Select-Object -First 1
    if($ready -notmatch ' ready Play -?\d+ (\d+) '){throw 'Missing local player ID'}
    $id=$Matches[1]
    foreach($view in @('Host','Guest')){
        if($view -eq 'Guest' -and $role -eq 'Host'){continue}
        $before=$after=$null
        foreach($row in (Get-Content -LiteralPath "$Stage\$view\Witchfire\Saved\Party.log")){
            if($row -notmatch "^(\d\d:\d\d:\d\d) view .*players=.*\b$id/-?\d+/-?\d+/-?\d+/(\d+)/(\d+)"){continue}
            $delta=(([timespan]::Parse($Matches[1])-$time).TotalSeconds+86400)%86400
            if($delta -in 86397,86398,86399 -and $Matches[2] -eq '6'){$before=[int]$Matches[3]}
            if($delta -le 4 -and $Matches[2] -eq '5'){$after=[int]$Matches[3]}
        }
        if(!$before -or !$after -or $before-$after -ne 1){throw "$view did not confirm $role firing after revival"}
    }
    $down=$inputs -match " $role DownTrigger$" | Select-Object -First 1
    if(!$down){throw "Missing attempted shot while $role was down"}
    $hit=[timespan]::Parse($down.Substring(0,8))
    if(!($own -match 'rescue camera following pitch=') -or $own -match 'impact unavailable|pose unavailable|pose absent|radar unavailable'){
        throw "$role missing spectator pitch or feedback"
    }
    if($role -eq 'Guest' -and !($own -match 'impact guest feedback')){throw 'Guest did not receive feedback'}
    foreach($view in 'Host','Guest'){
        if($view -eq 'Guest' -and $role -eq 'Host'){continue}
        $counts=@()
        foreach($row in (Get-Content -LiteralPath "$Stage\$view\Witchfire\Saved\Party.log")){
            if($row -notmatch "^(\d\d:\d\d:\d\d) view .*players=.*\b$id/-?\d+/-?\d+/-?\d+/(\d+)/(\d+)"){continue}
            $delta=(([timespan]::Parse($Matches[1])-$hit).TotalSeconds+86400)%86400
            if($delta -le 5 -or $delta -ge 86398){$counts+=("$($Matches[2])/$($Matches[3])")}
        }
        if($counts.Count -lt 5 -or @($counts | Sort-Object -Unique).Count -ne 1 -or $counts[0] -notlike '6/*'){
            throw "$view saw a shot or insufficient observations while $role was down"
        }
    }
    "PASS $role attempted to fire while down. Clip and reserve stayed unchanged."
    "PASS $role fired after regaining control."
    $walk=$inputs -match " $role AfterReviveWalk$" | Select-Object -First 1
    if(!$walk){throw "Missing $role movement after rescue"}
    $t=[timespan]::Parse($walk.Substring(0,8))
    foreach($view in 'Host','Guest'){
        $start=$finish=$null
        foreach($row in (Get-Content -LiteralPath "$Stage\$view\Witchfire\Saved\Party.log")){
            if($row -notmatch "^(\d\d:\d\d:\d\d) view .*players=.*\b$id/(-?\d+)/(-?\d+)/"){continue}
            $delta=(([timespan]::Parse($Matches[1])-$t).TotalSeconds+86400)%86400
            $p=@([int]$Matches[2],[int]$Matches[3])
            if($delta -in 86397,86398,86399){$start=$p}
            if($delta -in 2,3,4,5){$finish=$p}
        }
        if(!$start -or !$finish -or [Math]::Pow($finish[0]-$start[0],2)+[Math]::Pow($finish[1]-$start[1],2) -lt 10000){
            throw "$view did not see $role walk at least one metre after revival"
        }
    }
    "PASS both views saw $role walk after revival."
}
$hostLog=Get-Content -LiteralPath "$Stage\Host\Witchfire\Saved\Party.log"
$guestLog=Get-Content -LiteralPath "$Stage\Guest\Witchfire\Saved\Party.log"
foreach($side in 'Host','Guest'){
    $events=if($side -eq 'Host'){$hostLog}else{$guestLog}
    if(!($events -match 'fixture picker BP_BoosterManager_C local=true canOpen=true categories=true')){
        throw "$side menu did not point to the local character and controller"
    }
    if(!($events -match 'pose active resting_kneeling_loop') -or !($events -match 'partner airborne') -or
        !($events -match 'partner landed') -or !($inputs -match " $side Jump$")){
        throw "$side did not show the partner kneeling, airborne and landing"
    }
    if($events -match 'fixture failed|ammo unavailable|ammo notice issue|ability menu unavailable|story unavailable|story rejected|target memory unavailable|retarget unavailable'){
        throw "$side had a gameplay handler failure"
    }
    "PASS $side saw the partner kneel, jump and land."
}
if(@($hostLog -match 'fixture target true').Count -lt 2 -or ($hostLog -match 'target released=false') -or
   @($hostLog -match 'target released=true').Count -lt 2 -or ($hostLog -match 'helper=true seen=false')){
    throw 'Check AI targeting during rescue'
}
foreach($seat in 1,2){
    $pending=$false
    $released=$false
    foreach($event in $hostLog){
        if($event -match "rescue down seat=$seat$"){$pending=$true}
        if($pending -and $event -match 'target released=true'){$released=$true}
        if($event -match "rescue complete seat=$seat "){break}
    }
    if(!$released){throw "No target release while seat $seat was down"}
}
'PASS the server released downed targets and only offered visible helpers.'
if(!($hostLog -match 'story observed Elias_HealersHouse') -or !($guestLog -match 'story observed Elias_PrayerBook') -or
    @($hostLog -match 'story joined Elias_PrayerBook').Count -ne 1 -or @($guestLog -match 'story joined Elias_HealersHouse').Count -ne 1){
    throw 'Both quest activations need to arrive exactly once'
}
'PASS the host and guest each received the other quest start once.'
'PASS both ability menus reference the local character and controller.'
if(@($inputs -match ' Guest Collect ').Count -ne 2 -or !($inputs -match ' Guest SecondDrop') -or
    @($hostLog -match 'ammo result .*gain=1(?:\.0+)? ').Count -ne 2 -or
    @($guestLog -match 'ammo feedback \+1 AMMO').Count -ne 2 -or !($hostLog -match 'fixture original intact=true guest=90')){
    throw 'Missing personal pickup or duplicate collection'
}
$keys=@($hostLog | ForEach-Object {if($_ -match 'ammo result (\d+) '){$Matches[1]}} | Sort-Object -Unique)
$hostSecond=$hostLog -match 'fixture host first true' | Select-Object -First 1
if($keys.Count -ne 2 -or !($hostLog -match 'fixture guest first true before=35\.0 after=93\.0') -or
    $hostSecond -notmatch 'after=([0-9.]+) other=89\.0$' -or [double]$Matches[1] -le 35 -or [double]$Matches[1] -gt 93){
    throw 'The host needs a separate original in both collection orders'
}
# The second original can be a partial refill. Make sure this amount
# remains unchanged on the server when the guest takes the second copy.
$hostAmmo=[int]$Matches[1]
$hostReady=$hostLog -match ' ready Play ' | Select-Object -First 1
if($hostReady -notmatch ' ready Play -?\d+ (\d+) '){throw 'Missing host ID'}
$hostId=$Matches[1]
$receipt=$hostLog -match 'ammo result ' | Select-Object -Last 1
$post=$hostLog[([array]::IndexOf($hostLog,$receipt)+1)..($hostLog.Count-1)]
if(!($post -match " view .*players=.*\b$hostId/-?\d+/-?\d+/-?\d+/5/$hostAmmo\b")){
    throw 'Host reserve changed at second guest pickup'
}
$ready=$guestLog -match ' ready Play ' | Select-Object -First 1
if($ready -notmatch ' ready Play -?\d+ (\d+) '){throw 'Missing guest ID'}
$guestId=$Matches[1]
foreach($side in 'Host','Guest'){
    $events=if($side -eq 'Host'){$hostLog}else{$guestLog}
    $collected=$false
    $needed=$false
    foreach($event in $events){
        if($event -match 'rescue down seat=|rescue camera following'){break}
        if($event -match " view .*players=.*\b$guestId/-?\d+/-?\d+/-?\d+/6/89\b"){$needed=$true}
        if($needed -and $event -match " view .*players=.*\b$guestId/-?\d+/-?\d+/-?\d+/6/90\b"){$collected=$true}
    }
    if(!$collected){throw "$side didn't see the guest reserve refill"}
    $collected=$false
    $needed=$false
    $walk=$false
    foreach($event in $events){
        if($event -match 'portal walk'){$walk=$true}
        if(!$walk){continue}
        if($event -match " view .*players=.*\b$guestId/-?\d+/-?\d+/-?\d+/5/89\b"){$needed=$true}
        if($needed -and $event -match " view .*players=.*\b$guestId/-?\d+/-?\d+/-?\d+/5/90\b"){$collected=$true}
    }
    if(!$collected){throw "$side did not see the second pickup after the host collected"}
}
'PASS two individual copies in each pickup order, one guest credit per drop and both views confirmed the reserves.'
