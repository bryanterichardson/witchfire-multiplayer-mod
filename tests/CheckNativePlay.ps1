#requires -Version 7.2
param([Parameter(Mandatory)][string]$Stage,[int]$Seconds=0,[switch]$Gap,[ValidateSet(3,12,30,50)][int]$GapSeconds=3)
$ErrorActionPreference='Stop'
$Stage=(Resolve-Path -LiteralPath $Stage).Path
& "$PSScriptRoot\CheckExit.ps1" -Stage $Stage
if(!(Test-Path -LiteralPath "$Stage\playing.local") -or !(Test-Path -LiteralPath "$Stage\returned\party.owner") -or
    [IO.File]::ReadAllText("$Stage\returned\party.owner") -cne (Split-Path -Leaf $Stage) -or
    (Test-Path -LiteralPath "$Stage\receipt")){throw 'Missing recovered session'}
$inputs=Get-Content -LiteralPath "$Stage\input.log"
$samples=@{}
$players=@{}
foreach($role in 'Host','Guest'){
    $log=Get-Content -LiteralPath "$Stage\$role\Witchfire\Saved\Party.log"
    if($log -match ' (native error|node error|trial error|weapon expired|trip cancelled) '){throw "Failed $role runtime"}
    $ready=@($log -match ' ready Play ')
    if($ready.Count -ne 1 -or $ready[0] -notmatch ' ready Play (-?\d+) (\d+) (\d+)$'){throw "Missing $role readiness"}
    $players[$role]=@{Seed=$Matches[1];Self=$Matches[2];Other=$Matches[3]}
    $lines=$log[([array]::IndexOf($log,$ready[0])+1)..($log.Count-1)]
    $samples[$role]=@(foreach($line in $lines){
        if($line -notmatch "^(\d\d:\d\d:\d\d) view $role Village actors=(\d+) other=(\d+) aim=([^ ]+) players=(.+)$"){continue}
        $row=@{Time=[timespan]::Parse($Matches[1]);Actors=[int]$Matches[2];Foreign=[int]$Matches[3]}
        foreach($entry in $Matches[5].Split(',')){
            $id,$x,$y,$z,$clip,$ammo=$entry.Split('/')
            $row[$id]=@{X=[int]$x;Y=[int]$y;Clip=[int]$clip;Ammo=[int]$ammo}
        }
        if(!$row[$players[$role].Self] -or !$row[$players[$role].Other]){continue}
        $row
    })
    $rows=$samples[$role]
    if($rows.Count -lt 20 -or !($rows | Where-Object Actors -GT 0)){throw "Too few $role observations or no replicated enemies"}
    $duration=($rows[-1].Time-$rows[0].Time).TotalSeconds
    if($duration -lt 0){$duration+=86400}
    if($duration -lt $Seconds){throw "Short visit $role $duration seconds"}
    for($i=1;$i -lt $rows.Count;$i++){
        $interval=($rows[$i].Time-$rows[$i-1].Time).TotalSeconds
        if($interval -lt 0){$interval+=86400}
        if($interval -gt 6){throw "$role sample gap $interval seconds"}
    }
    $foreign=@($rows|Where-Object Foreign -GT 0)
    if($foreign.Count){Write-Warning "$role saw unexpected actor authority in $($foreign.Count) samples"}
    "PASS $role two players in Village for $duration seconds with $($rows.Count) samples."
}
$h=$players.Host
$g=$players.Guest
if($h.Seed -ne $g.Seed -or $h.Self -ne $g.Other -or $h.Other -ne $g.Self -or $h.Self -eq $g.Self){throw 'Nonreciprocal visit'}
function Get-Delta($one,$two){[math]::Sqrt([math]::Pow($one.X-$two.X,2)+[math]::Pow($one.Y-$two.Y,2))}
foreach($role in 'Guest','Host'){
    $marks=@($inputs -match " $role (Walk|Single|Reload)$")
    if($marks.Count -ne 3){throw 'Missing trial inputs'}
    $t=[timespan]::Parse($marks[0].Substring(0,8))
    $me=$players[$role].Self
    $other=$players[$role].Other
    $positions=@{}
    # Whole-second logs can put the next person's first step in the
    # previous walk. Stop the position comparison at their actual input.
    $walkLength=12
    if($role -eq 'Guest'){
        $next=@($inputs -match ' Host Walk$')
        if($next.Count -ne 1){throw 'Missing host walk time'}
        $start=[timespan]::Parse($next[0].Substring(0,8))
        $walkLength=[math]::Min(12.0,(($start-$t).TotalSeconds+86400)%86400)
        if($walkLength -lt 8){throw 'Overlapping trial inputs'}
    }
    foreach($view in 'Host','Guest'){
        $window=@($samples[$view] | Where-Object { (($_.Time-$t).TotalSeconds+86400)%86400 -lt 12 })
        $baseline=@($samples[$view] | Where-Object { (($t-$_.Time).TotalSeconds+86400)%86400 -in 1,2,3 })
        if(!$baseline.Count -or $window.Count -lt 8){throw "Incomplete $role controls"}
        $before=$baseline[-1]
        $after=$window[-1]
        $walk=@($window | Where-Object { (($_.Time-$t).TotalSeconds+86400)%86400 -lt $walkLength })
        if($walk.Count -lt 8){throw "Incomplete independent $role walk"}
        $positions[$view]=$walk[-1][$me]
        $moved=Get-Delta $before[$me] $walk[-1][$me]
        if($moved -lt 100 -or (Get-Delta $before[$other] $walk[-1][$other]) -gt 40){throw "$view cannot confirm independent $role movement"}
        if($view -eq 'Host' -or $view -eq $role){
            $ammo=$before[$me].Ammo
            if($before[$me].Clip -lt 2 -or !($window | Where-Object {$_[$me].Clip -eq $before[$me].Clip-1 -and $_[$me].Ammo -eq $ammo-1}) -or
                $after[$me].Clip -ne 6 -or $after[$me].Ammo -ne $ammo-1){throw "$view did not see $role fire and reload"}
        }
        if($view -eq 'Host'){
            # A delayed sample may still show the preceding player's reload at
            # walk start. Require a full clip before the new trigger, then
            # check every sample through the shooter's reload for leakage.
            $trigger=[timespan]::Parse($marks[1].Substring(0,8))
            $loaded=@($window | Where-Object { (($trigger-$_.Time).TotalSeconds+86400)%86400 -in 1,2,3 })
            if(!$loaded.Count -or $loaded[-1][$other].Clip -ne 6){throw 'Missing completed partner reload before shot'}
            foreach($sample in $window){
                $elapsed=(($sample.Time-$trigger).TotalSeconds+86400)%86400
                if($sample[$other].Ammo -ne $before[$other].Ammo -or ($elapsed -lt 12 -and $sample[$other].Clip -ne 6)){
                    throw 'Ammunition leaked between players'
                }
            }
        }
    }
    if((Get-Delta $positions.Host $positions.Guest) -gt 50){throw 'Position disagreed across windows'}
    "PASS $role independent walk, single shot and reload using automated window input."
}
if($Seconds -ge 1200 -or $Gap){
    if($Gap){
        foreach($role in 'Host','Guest'){
            $events=Get-Content -LiteralPath "$Stage\$role\Witchfire\Saved\Party.log"
            if($role -eq 'Guest' -and $GapSeconds -gt 3){
                $held=@($events -match ' connection pace held ')
                $normal=@($events -match ' connection pace restored ')
                if($held.Count -ne 1 -or $normal.Count -ne 1 -or ($held[0] -split ' ')[-1] -ne ($normal[0] -split ' ')[-1]){
                    throw 'Original guest frame limit did not return'
                }
            }
            $restored=@($events -match ' contact restored after ')
            if($restored.Count -ne 1 -or $restored[0] -notmatch ' after (\d+\.\d+)s$' -or
               [math]::Abs([double]$Matches[1]-$GapSeconds) -gt 1.0){throw "$role did not recover the requested gap"}
            if(@($events -match ' waiting for teammate connection$').Count -ne 1 -or
               $events -match ' rescue stopped| visit ended| native error'){
                throw "$role did not recover the same session after losing relay traffic"
            }
        }
        'PASS both game loops detected the interruption and resumed.'
    }
    $minTime=if($Gap){105}else{1199}
    $late=Get-Content -LiteralPath "$Stage\late.log"
    foreach($role in 'Guest','Host'){
        $actions=@($late -match " $role (Single|Reload)$")
        if($actions.Count -ne 2){throw 'Missing late input test'}
        $start=[timespan]::Parse($actions[0].Substring(0,8))
        $id=$players[$role].Self
        foreach($view in 'Host','Guest'){
            if($view -eq 'Guest' -and $role -eq 'Host'){continue}
            $rows=$samples[$view]
            if((($start-$rows[0].Time).TotalSeconds+86400)%86400 -lt $minTime){throw 'Early input check'}
            $prior=@($rows | Where-Object { (($start-$_.Time).TotalSeconds+86400)%86400 -in 1,2,3 })
            $after=@($rows | Where-Object { (($_.Time-$start).TotalSeconds+86400)%86400 -lt 10 })
            $from=$prior[-1][$id]
            if(!$prior.Count -or $after.Count -lt 6 -or
                !($after|Where-Object {$_[$id].Clip -eq $from.Clip-1 -and $_[$id].Ammo -eq $from.Ammo-1}) -or
                $after[-1][$id].Clip -ne 6 -or $after[-1][$id].Ammo -ne $from.Ammo-1){
                throw "$view did not confirm late $role fire and reload"
            }
        }
        if($Gap){"PASS $role fired and reloaded after the $GapSeconds-second interruption."}
        else{"PASS $role fired and reloaded after 20 minutes."}
    }
}
