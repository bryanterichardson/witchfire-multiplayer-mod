#requires -Version 7.2
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Run,[switch]$Aim,[switch]$Rehearsal,[switch]$Choices,[switch]$Field,[switch]$Defend,[switch]$Late,[switch]$Gap,[switch]$Watch,[switch]$Equipment,[ValidateRange(0,2400)][int]$Delay=0,
    [ValidatePattern('^[0-9a-f]{32}$')][string]$Build)
$ErrorActionPreference='Stop'
Set-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
if(!('WitchfireCoop.Guard' -as [type])){
    Add-Type -Path ./src/Guard.cs,./src/WindowWatch.cs,./tests/AimPress.cs
}
if($Aim -and !('WitchfireCoop.AimPress' -as [type])){throw 'Missing training window controls'}
Add-Type -Path ./tests/RangePress.cs
$exe=[WitchfireCoop.Guard]::Check((& ./src/SteamLibrary.ps1))
$clientRoot="$PWD"
if($Build){
    if($Field -or $Defend){throw 'The compiled release has no field trial driver'}
    $clientRoot="$PWD\work\build-$Build\clean"
    [WitchfireCoop.Guard]::Direct("$clientRoot\Village.dll")
    if(!(Test-Path -LiteralPath "$clientRoot\Village.dll" -PathType Leaf)){throw 'Missing compiled test build'}
}
$stage="$clientRoot\work\lab\$Run"
$record="$clientRoot\work\lab\deployed.txt"
[WitchfireCoop.Guard]::Direct($stage)
[WitchfireCoop.Guard]::Direct($record)
function Confirm-Rehearsal {
    if([IO.File]::ReadAllText($record) -cne $Run -or [IO.File]::ReadAllText("$stage\native.run") -cne $Run){throw 'Not the active rehearsal'}
    foreach($role in 'Host','Guest'){
        $path="$stage\$role\Witchfire\Saved"
        [WitchfireCoop.Guard]::Direct($path)
        if(!(Test-Path -LiteralPath "$stage\$role.pid") -or
           !(Select-String -LiteralPath "$path\Config\WindowsNoEditor\Engine.ini" -SimpleMatch 't.MaxFPS=30' -Quiet)){throw 'Local windows only'}
    }
}
if($Rehearsal -and $Build -and $Aim){
    $log="$stage\Host\Witchfire\Saved\Party.log"
    $timer=[Diagnostics.Stopwatch]::StartNew()
    while(Test-Path -LiteralPath $record){
        if((Test-Path -LiteralPath $log) -and (Select-String -LiteralPath $log -Pattern ' ready Village ' -Quiet)){
            Confirm-Rehearsal
            $hostGame=Get-Process -Id ([int](Get-Content -LiteralPath "$stage\Host.pid"))
            [WitchfireCoop.AimPress]::Pause($hostGame,$exe)
            "Joining while paused"
            Start-Sleep -Milliseconds 6700
            if((Select-String -LiteralPath $log -Pattern 'menu paused' -Quiet) -and !(Test-Path "$stage\playing.local")){
                Confirm-Rehearsal
                [WitchfireCoop.AimPress]::Pause($hostGame,$exe)
                "Leaving pause menu"
            }
            break
        }
        if($timer.Elapsed.TotalMinutes -gt 6){throw 'No Village signal'}
        Start-Sleep -Milliseconds 80
    }
}
$until=[datetime]::UtcNow.AddMinutes(8)
while(!(Test-Path -LiteralPath "$stage\playing.local")){
    if([datetime]::UtcNow -gt $until -or [IO.File]::ReadAllText($record) -cne $Run){throw 'No play signal'}
    Start-Sleep -Milliseconds 250
}
Confirm-Rehearsal
$games=@{}
foreach($role in 'Host','Guest'){
    $file=Get-Item -LiteralPath "$stage\$role.pid"
    $game=Get-Process -Id ([int](Get-Content -LiteralPath $file.FullName))
    if($game.Path -ne $exe -or $game.StartTime.ToUniversalTime() -gt $file.LastWriteTimeUtc){throw 'Process identity changed'}
    $games[$role]=$game
}
if($Rehearsal){
    if(!$Build -or !$Aim -or $Late){throw 'Use a compiled local rehearsal with -Aim'}
    if($Choices){
        foreach($role in 'Host','Guest'){
            [IO.File]::Copy("$stage\native.run","$stage\$role\Witchfire\Saved\choices.local")
        }
    }
    [IO.File]::Copy("$stage\native.run","$stage\Host\Witchfire\Saved\rehearsal.local")
    [IO.File]::Copy("$stage\native.run","$stage\Guest\Witchfire\Saved\rehearsal.local")
}
$trace=if($Late){"$stage\late.log"}else{"$stage\input.log"}
if($Watch){
    if(!$Late -or !$Aim -or !$Build -or $Gap -or $Rehearsal){throw 'Use only in an isolated compiled endurance trial'}
    function Select-DefenseSlot([int]$slot){
        $action=if($slot -eq 1){'Secondary'}else{'Primary'}
        $pattern=if($slot -eq 1){'Heavy|Light'}else{'Medium'}
        foreach($role in 'Host','Guest'){
            Confirm-Rehearsal
            [WitchfireCoop.AimPress]::Action($games[$role],$exe,$action)
        }
        $stop=[datetime]::UtcNow.AddSeconds(10)
        $ready=$false
        do{
            Confirm-Rehearsal
            $drawn=@{}
            foreach($side in 'Host own','Host other','Guest own'){
                $seat,$who=$side.Split(' ')
                $journal=Get-Content -LiteralPath "$stage\$seat\Witchfire\Saved\Party.log" -Tail 150
                if($journal -match 'gear error|native error|partner display unavailable'){throw 'Weapon observer failed'}
                $line=$journal -match " gear $who index=" | Select-Object -Last 1
                if($line -match " gear $who index=$slot .* held=BP_HandCannon_($pattern)_C/([1-9][0-9.]*)/([1-9][0-9.]*)/[1-9][0-9]*/[1-9][0-9]* "){
                    $drawn[$side]=$Matches[1]+' '+$Matches[2]+' '+$Matches[3]
                }
            }
            $ready=$drawn.Count -eq 3 -and $drawn['Guest own'] -ceq $drawn['Host other'] -and
                (!$slot -or $drawn['Host own'].Split(' ')[0] -cne $drawn['Guest own'].Split(' ')[0]) -and
                ($journal -match ('equipment authority '+$(if($slot){'([23]) own=\1'}else{'1 own=1'})))
            if(!$ready){Start-Sleep -Milliseconds 350}
        }until($ready -or [datetime]::UtcNow -gt $stop)
        if(!$ready){throw "Unverified defense slot $slot"}
        "PASS defense loadouts. Host $($drawn['Host own']), guest and authority $($drawn['Guest own'])."
    }
    if($Equipment){
        # Only after normal movement and firing. Never send a shot based
        # on the guest view alone, or use an unverified controller.
        Confirm-Rehearsal
        foreach($role in 'Host','Guest'){
            $mark="$stage\$role\Witchfire\Saved\gear.local"
            [WitchfireCoop.Guard]::Direct($mark)
            [IO.File]::Copy("$stage\native.run",$mark)
        }
        Start-Sleep -Seconds 1
        Select-DefenseSlot 1
    }
    $until=(Get-Item -LiteralPath "$stage\playing.local").LastWriteTimeUtc.AddSeconds(1179)
    $pressed=@{}
    foreach($role in 'Host','Guest'){
        Confirm-Rehearsal
        [IO.File]::Copy("$stage\native.run","$stage\$role\Witchfire\Saved\watch.local")
    }
    while([datetime]::UtcNow -lt $until){
        # Both players can die naturally. Stop driving the windows before
        # launcher cleanup. This is a wipe, never a late controls pass.
        if((Get-Content -LiteralPath "$stage\Host\Witchfire\Saved\Party.log" -Tail 30) -match ' rescue wipe$'){
            'Team wipe. Stopping defense inputs. Late controls not tested.'
            return
        }
        Confirm-Rehearsal
        foreach($role in 'Host','Guest'){
            $tail=Get-Content -LiteralPath "$stage\$role\Witchfire\Saved\Party.log" -Tail 16
            if($tail -match ' trial error '){throw 'Field observer failed'}
            $press=$tail -match ' trial (trigger|reload) ' | Select-Object -Last 1
            if(!$press -or $press -eq $pressed[$role]){continue}
            $pressed[$role]=$press
            $action=if($press -match ' trial reload '){'Reload'}else{'Single'}
            "$role $press" | Add-Content -LiteralPath "$stage\input.log"
            [WitchfireCoop.AimPress]::Action($games[$role],$exe,$action)
        }
        Start-Sleep -Milliseconds 135
    }
    foreach($role in 'Guest','Host'){
        Confirm-Rehearsal
        $events=Get-Content -LiteralPath "$stage\$role\Witchfire\Saved\Party.log"
        if(@($events -match ' trial begin ').Count -ne 1 -or
           @($events -match ' trial done ').Count -ne 1 -or
           $events -match ' trial error| fixture |OPERATOR ABORT| trial ended '){
            throw "Missing or repeated automated defense for $role"
        }
        [WitchfireCoop.AimPress]::Action($games[$role],$exe,'Reload')
    }
    if($Equipment){
        Start-Sleep -Seconds 4
        Select-DefenseSlot 0
    }
}
if($Late){
    $target=if($Gap){106}else{1200}
    $deadline=(Get-Item -LiteralPath "$stage\playing.local").LastWriteTimeUtc.AddSeconds($target)
    while([datetime]::UtcNow -lt $deadline){
        if(!(Test-Path -LiteralPath $record) -or [IO.File]::ReadAllText($record) -cne $Run){throw 'Session closed before the late input check'}
        Start-Sleep -Seconds 2
    }
}else{Start-Sleep -Seconds 3}
foreach($role in 'Guest','Host'){
    $actions=if($Late){'Single','Reload'}else{'Walk','Single','Reload'}
    foreach($action in $actions){
        Confirm-Rehearsal
        "$(Get-Date -Format HH:mm:ss) $role $action" | Tee-Object -FilePath $trace -Append
        if($Aim){[WitchfireCoop.AimPress]::Action($games[$role],$exe,$action)}
        else{[WitchfireCoop.RangePress]::$action($games[$role],$exe)}
        if($Rehearsal -and $role -eq 'Host' -and $action -eq 'Walk'){
            Start-Sleep -Milliseconds 1400
            Confirm-Rehearsal
            "$(Get-Date -Format HH:mm:ss) Guest Melee" | Tee-Object -FilePath $trace -Append
            [WitchfireCoop.AimPress]::Melee($games['Guest'],$exe)
            Start-Sleep -Milliseconds 1940
        }elseif($Rehearsal -and $role -eq 'Host' -and $action -eq 'Reload'){
            Start-Sleep -Milliseconds 1100
            foreach($i in 1,2){
                Confirm-Rehearsal
                "$(Get-Date -Format HH:mm:ss) Guest Gold" | Tee-Object -FilePath $trace -Append
                [WitchfireCoop.AimPress]::Collect($games['Guest'],$exe)
                Start-Sleep -Milliseconds 900
            }
        }else{Start-Sleep -Milliseconds 3500}
    }
}
if($Aim){
    foreach($role in 'Guest','Host','Guest'){
        Confirm-Rehearsal
        "$(Get-Date -Format HH:mm:ss) $role Aim" | Tee-Object -FilePath $trace -Append
        [WitchfireCoop.AimPress]::Hold($games[$role],$exe)
        Start-Sleep -Milliseconds 1600
    }
}
if($Rehearsal){
    foreach($attempt in 1,2){
        Confirm-Rehearsal
        "$(Get-Date -Format HH:mm:ss) Guest Collect $attempt" | Tee-Object -FilePath $trace -Append
        [WitchfireCoop.AimPress]::Collect($games['Guest'],$exe)
        Start-Sleep -Milliseconds 700
    }
    foreach($seat in 2,1){
        $role=if($seat -eq 2){'Host'}else{'Guest'}
        $timer=[Diagnostics.Stopwatch]::StartNew()
        while(!(Select-String -LiteralPath "$stage\Host\Witchfire\Saved\Party.log" -Pattern "rescue down seat=$seat" -Quiet)){
            Confirm-Rehearsal
            if($timer.Elapsed.TotalSeconds -gt 27){throw 'No fall detected'}
            Start-Sleep -Milliseconds 200
        }
        Start-Sleep -Milliseconds 850
        Confirm-Rehearsal
        $patient=if($seat -eq 2){'Guest'}else{'Host'}
        "$(Get-Date -Format HH:mm:ss) $patient DownTrigger" | Tee-Object -FilePath $trace -Append
        [WitchfireCoop.AimPress]::Action($games[$patient],$exe,'Single')
        Start-Sleep -Milliseconds 220
        foreach($tap in $true,$false){
            Confirm-Rehearsal
            "$(Get-Date -Format HH:mm:ss) $role Help tap=$tap" | Tee-Object -FilePath $trace -Append
            [WitchfireCoop.AimPress]::Help($games[$role],$exe,$tap)
            Start-Sleep -Milliseconds 800
        }
        $patient=if($seat -eq 2){'Guest'}else{'Host'}
        Confirm-Rehearsal
        if(!(Select-String -LiteralPath "$stage\Host\Witchfire\Saved\Party.log" -Pattern "rescue complete seat=$seat " -Quiet)){
            throw 'Rescue was not completed'
        }
        "$(Get-Date -Format HH:mm:ss) $patient AfterRevive" | Tee-Object -FilePath $trace -Append
        [WitchfireCoop.AimPress]::Action($games[$patient],$exe,'Single')
        if($patient -eq 'Guest'){
            Start-Sleep -Milliseconds 1300
            Confirm-Rehearsal
            "$(Get-Date -Format HH:mm:ss) Guest Token" | Tee-Object -FilePath $trace -Append
            [WitchfireCoop.AimPress]::Collect($games['Guest'],$exe)
        }
    }
    $timer=[Diagnostics.Stopwatch]::StartNew()
    foreach($role in 'Host','Guest'){
        $log="$stage\$role\Witchfire\Saved\Party.log"
        while(!(Select-String -LiteralPath $log -Pattern 'portal walk' -Quiet)){
            Confirm-Rehearsal
            if($timer.Elapsed.TotalSeconds -gt 12){throw 'Post-revive walk not ready'}
            Start-Sleep -Milliseconds 150
        }
        Confirm-Rehearsal
        "$(Get-Date -Format HH:mm:ss) $role AfterReviveWalk" | Tee-Object -FilePath $trace -Append
        [WitchfireCoop.AimPress]::Action($games[$role],$exe,'Walk')
    }
    Start-Sleep -Milliseconds 4700
    Confirm-Rehearsal
    "$(Get-Date -Format HH:mm:ss) Guest SecondDrop" | Tee-Object -FilePath $trace -Append
    [WitchfireCoop.AimPress]::Collect($games['Guest'],$exe)
    Start-Sleep -Milliseconds 2100
    foreach($role in 'Host','Guest'){
        Confirm-Rehearsal
        "$(Get-Date -Format HH:mm:ss) $role Jump" | Tee-Object -FilePath $trace -Append
        [WitchfireCoop.AimPress]::Jump($games[$role],$exe)
        Start-Sleep -Milliseconds 2200
    }
    if($Choices){
        $timer=[Diagnostics.Stopwatch]::StartNew()
        foreach($phase in 'absorb','choose'){
            while(!(Select-String -LiteralPath "$stage\Host\Witchfire\Saved\Party.log" -Pattern "fixture arcana $phase" -Quiet)){
                Confirm-Rehearsal
                if($timer.Elapsed.TotalSeconds -gt 60){throw "No crystal for $phase"}
                Start-Sleep -Milliseconds 200
            }
            Confirm-Rehearsal
            if($phase -eq 'absorb'){
                foreach($attempt in 1,2){
                    "$(Get-Date -Format HH:mm:ss) Guest Absorb $attempt" | Tee-Object -FilePath $trace -Append
                    [WitchfireCoop.AimPress]::Collect($games['Guest'],$exe)
                    Start-Sleep -Milliseconds 900
                }
            }else{
                foreach($role in 'Guest','Host'){
                    Confirm-Rehearsal
                    "$(Get-Date -Format HH:mm:ss) $role Arcana" | Tee-Object -FilePath $trace -Append
                    [WitchfireCoop.AimPress]::Arcana($games[$role],$exe)
                    Start-Sleep -Milliseconds 1300
                }
            }
        }
    }
}
if(!$Field -and !$Defend){return}
$mission=if($Defend){'defend'}else{'start'}
$limit=if($Defend){1280}else{75}
if([IO.File]::ReadAllText("$stage\trial.local") -cne 'local-only'){throw 'Missing local trial marker'}
if($Delay){
    $end=[datetime]::UtcNow.AddSeconds($Delay)
    while([datetime]::UtcNow -lt $end){
        if(!(Test-Path -LiteralPath $record) -or [IO.File]::ReadAllText($record) -cne $Run){throw 'Session closed before the approach'}
        Start-Sleep -Seconds 2
    }
}
Confirm-Rehearsal
$pressed=@{}
foreach($role in 'Host','Guest'){
    [IO.File]::WriteAllText("$stage\$role\Witchfire\Saved\approach.local",$mission)
}
$timeout=[Diagnostics.Stopwatch]::StartNew()
do{
    Confirm-Rehearsal
    $done=0
    foreach($role in 'Host','Guest'){
        $log=Get-Content -LiteralPath "$stage\$role\Witchfire\Saved\Party.log" -Tail 18
        if($log -match ' trial error '){throw "$role trial error"}
        if($log -match ' trial (done|ended) '){$done++;continue}
        $trigger=$log -match ' trial (trigger|reload) ' | Select-Object -Last 1
        if($trigger -and $trigger -ne $pressed[$role]){
            $pressed[$role]=$trigger
            "$role $trigger" | Tee-Object -FilePath "$stage\input.log" -Append
            if($trigger -match ' trial reload '){[WitchfireCoop.RangePress]::Reload($games[$role],$exe)}
            else{[WitchfireCoop.RangePress]::Single($games[$role],$exe)}
        }
    }
    Start-Sleep -Milliseconds 65
}while($done -lt 2 -and $timeout.Elapsed.TotalSeconds -lt $limit -and (Test-Path -LiteralPath $record))
