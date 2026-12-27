#requires -Version 7.6
# No switch to the trial desktop. No mouse actions, foreground changes
# or changes to any existing window on the user's interactive desktop.
param([ValidatePattern('^[0-9a-f]{32}$')][string]$Build,
    [ValidateSet('Outer','Worker','Check')][string]$Mode='Outer',
    [ValidatePattern('^VillageTrial_[0-9a-f]{32}$')][string]$Name,
    [ValidateRange(50,1280)][int]$Seconds=115,
    [ValidateSet('None','Host','Guest')][string]$Starter='None',[switch]$Matching,[switch]$Reverse,[switch]$Equipment,[switch]$Research,[switch]$NewGuns,[switch]$Passives,[switch]$Combat,[switch]$DelayDraw,[switch]$FinishDrawn,[switch]$Pickup,[switch]$HeldFire,[switch]$Target,[switch]$FinishTarget,[switch]$GuestFinish,
    [switch]$Choices,[switch]$PassivePool,[switch]$Gap,[ValidateSet(3,12,30,50)][int]$GapSeconds=3,[switch]$Watch,[ValidateSet('None','Campaign','Station','GuestNote','Journey','RoundTrip','Chart','GuestChart','Ascension','Home','Loot','Hunt','Gear','Base','Discard','Level','Spend')][string]$Route='None',
    [switch]$LevelHost,[switch]$Island,
    [ValidatePattern('^[0-9a-f]{32},[0-9a-f]{32}$')][string]$LevelSource,
    [ValidatePattern('^[0-9a-f]{32},[0-9a-f]{32}$')][string]$ClaimSource,
    [ValidatePattern('^[0-9a-f]{32}$')][string]$Prior)
$ErrorActionPreference='Stop'
if($Route -eq 'Campaign' -and ($Island -or $LevelSource -or $LevelHost -or $Prior -or $Seconds -lt 125 -or $Seconds -gt 180)){
    throw 'Use a fresh campaign trial with 135 seconds per visit.'
}
if($Route -in 'Station','GuestNote','Journey','RoundTrip','Chart','GuestChart','Ascension' -and ($Island -or $LevelSource -or $LevelHost -or $Prior -or $Seconds -gt 100)){
    throw 'Use a fresh station trial with 60 seconds of play.'
}
if($Passives -and !$NewGuns){throw 'Use Passives in a fresh NewGuns trial'}
if($NewGuns -and ($Route -ne 'Gear' -or $Target -or $Starter -ne 'None' -or $Prior -or $Matching -or $HeldFire)){throw 'Use NewGuns with a fresh distinct Gear trial'}
if($ClaimSource -and ($Route -ne 'Journey' -or $Research -or $Equipment)){throw 'Use ClaimSource with Journey and two completed research projects'}
if($Research -and ($Route -ne 'RoundTrip' -or $Equipment -or $Prior)){throw 'Use Research on a fresh RoundTrip without equipment'}
if($Matching -and ($Starter -ne 'None' -or $Route -ne 'Gear' -or $Prior -or $FinishDrawn)){
    throw 'Use Matching for a fresh Gear test with two secondaries.'
}
if($Starter -ne 'None' -and ($Route -ne 'Gear' -or $Prior -or $FinishDrawn -or $DelayDraw)){
    throw 'Use Starter with a fresh Gear test and a normal return to primary.'
}
if($GuestFinish -and (!$FinishTarget -or !$Reverse)){throw 'Use GuestFinish with FinishTarget and Reverse for the Heavy guest'}
if($FinishTarget -and !$Target){throw 'Use FinishTarget with the two-weapon Target exercise'}
if($Target -and ($Route -ne 'Gear' -or !$Combat -or $Seconds -lt 110 -or $DelayDraw -or $Matching -or $Starter -ne 'None' -or $FinishDrawn)){
    throw 'Use Target only with a fresh Gear -Combat test and at least 110 seconds'
}
if($HeldFire -and ($Route -ne 'Gear' -or !$FinishDrawn -or $Pickup -or $Seconds -lt 151)){
    throw 'Use HeldFire in a Gear drill with FinishDrawn, no pickup and 156 seconds.'
}
if($Pickup -and ($Route -ne 'Gear' -or !$FinishDrawn -or $Seconds -lt 118)){throw 'Pickup requires Gear and FinishDrawn with at least 118 seconds'}
if($FinishDrawn -and !(($Route -eq 'Gear' -and $Seconds -ge 105) -or ($Route -eq 'Base' -and $Prior))){throw 'FinishDrawn requires Gear or an equipped personal visit'}
if($DelayDraw -and $Route -ne 'Gear'){throw 'Use Gear for delayed drawing'}
if($Combat -and ($Route -ne 'Gear' -or $Seconds -lt 96)){throw 'Use Gear with at least 96 seconds for melee and aiming'}
if($Equipment -and !$Watch -and $Route -notin 'Journey','RoundTrip'){throw 'Equipment requires a portal trip or a local defense'}
if($Reverse -and $Route -ne 'Gear' -and !$Equipment){throw 'Reverse requires a weapon trial'}
$personal=$Route -in 'Base','Discard','Level','Spend'
if($Route -eq 'Spend' -and !$Prior){throw 'Choose a completed Island trial first'}
$combined=$Gap -and $Route -eq 'Loot' -and $GapSeconds -eq 12
if($Route -ne 'None' -and ($Watch -or $Choices -or ($Gap -and !$combined) -or !$Build)){throw 'Use a separate route exercise'}
if($Route -eq 'Loot' -and $Seconds -lt 100){throw 'Use 110 seconds for loot and extraction'}
if($Watch -and ($Seconds -lt 1250 -or $Gap -or $Choices)){throw 'Use a standalone 1265 second endurance trial'}
if($Gap -and !$combined -and ($Choices -or $Seconds -lt 145 -or $Seconds -ge 1250)){throw 'Use 155 seconds and no choices for the gap exercise'}
if($PassivePool -and !$Choices){throw 'PassivePool requires the isolated two-crystal exercise'}
if($Choices -and ($Seconds -lt 170 -or $Seconds -ge 1250)){throw 'Use 176 seconds for the Arcana exercise'}
Set-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
Add-Type -Path .\tests\TrialWindow.cs,.\src\Guard.cs,.\src\WindowWatch.cs,.\tests\AimPress.cs
if($Mode -ne 'Outer' -and (!$Name -or [TrialWindow]::Current() -cne $Name)){ throw 'Unexpected desktop. No game started.' }
if($Mode -eq 'Check'){'PASS child desktop';return}
$desk=$null
try{
    if($Mode -eq 'Outer'){
        if($Name){throw 'Use a new trial desktop'}
        $desk=[TrialWindow]::new()
        $Name=$desk.Name
    }
    $next=if($Mode -eq 'Outer'){'Worker'}else{'Check'}
    $out=Join-Path $PWD "work\$Name-$next.txt"
    [WitchfireCoop.Guard]::Direct($out)
    $cmd=[Diagnostics.ProcessStartInfo]::new("$PSHOME\pwsh.exe")
    $cmd.WorkingDirectory=$PWD.Path
    $cmd.Arguments='-NoLogo -NoProfile -File "'+$PSCommandPath+'" -Name '+$Name+' -Mode '+$next+' -Seconds '+$Seconds
    $cmd.Arguments+=' -Route '+$Route
    if($Island){$cmd.Arguments+=' -Island'}
    if($LevelHost){$cmd.Arguments+=' -LevelHost'}
    if($ClaimSource){$cmd.Arguments+=' -ClaimSource '+$ClaimSource}
    if($LevelSource){$cmd.Arguments+=' -LevelSource '+$LevelSource}
    if($Matching){$cmd.Arguments+=' -Matching'}
    $cmd.Arguments+=' -Starter '+$Starter
    if($Reverse){$cmd.Arguments+=' -Reverse'}
    if($Target){$cmd.Arguments+=' -Target'}
    if($FinishTarget){$cmd.Arguments+=' -FinishTarget'}
    if($GuestFinish){$cmd.Arguments+=' -GuestFinish'}
    if($HeldFire){$cmd.Arguments+=' -HeldFire'}
    if($Pickup){$cmd.Arguments+=' -Pickup'}
    if($FinishDrawn){$cmd.Arguments+=' -FinishDrawn'}
    if($DelayDraw){$cmd.Arguments+=' -DelayDraw'}
    if($Combat){$cmd.Arguments+=' -Combat'}
    if($Passives){$cmd.Arguments+=' -Passives'}
    if($NewGuns){$cmd.Arguments+=' -NewGuns'}
    if($Research){$cmd.Arguments+=' -Research'}
    if($Equipment){$cmd.Arguments+=' -Equipment'}
    if($Prior){$cmd.Arguments+=' -Prior '+$Prior}
    if($Build){$cmd.Arguments+=' -Build '+$Build}
    if($PassivePool){$cmd.Arguments+=' -PassivePool'}
    if($Choices){$cmd.Arguments+=' -Choices'}
    if($Gap){$cmd.Arguments+=' -Gap -GapSeconds '+$GapSeconds}
    if($Watch){$cmd.Arguments+=' -Watch'}
    $child=[TrialWindow]::Start($cmd,$Name,$out)
    try{
        $child.WaitForExit()
        Get-Content -LiteralPath $out
        if($child.ExitCode){throw 'Isolated trial failed'}
    }finally{$child.Dispose()}
    if($Mode -eq 'Outer'){return}
    'PASS worker desktop'
    if(!$Build){return}
    $base=Join-Path $PWD "work\build-$Build"
    $client="$base\clean"
    $lab="$client\work\lab"
    $record="$lab\deployed.txt"
    foreach($path in "$base\trial.txt","$client\Village.dll","$client\runtime\dotnet.exe",$record){
        [WitchfireCoop.Guard]::Direct($path)
    }
    if([IO.File]::ReadAllText("$base\trial.txt") -cne [WitchfireCoop.Guard]::Hash("$client\Village.dll")){
        throw 'Only a freshly built rehearsal can start'
    }
    if((Test-Path $record) -or (Test-Path 'work\lab\deployed.txt') -or (Test-Path 'release\*\work\lab\deployed.txt')){
        throw 'Outstanding session'
    }
    $output=Join-Path $base "$Name.txt"
    $start=[Diagnostics.ProcessStartInfo]::new("$client\runtime\dotnet.exe")
    $start.WorkingDirectory=$client
    $start.Arguments='"'+$client+'\Village.dll" local '+$Seconds
    $start.Environment['WITCHFIRE_TRIAL_DESKTOP']=$Name
    $start.Environment['WITCHFIRE_TRIAL_POOL']=if($PassivePool){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_PASSIVES']=if($Passives){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_GUNS']=if($NewGuns){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_RESEARCH']=if($Research -or $ClaimSource){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_MATCHING']=if($Matching){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_STARTER']=$Starter
    $start.Environment['WITCHFIRE_TRIAL_REVERSE']=if(($Route -eq 'Gear' -or $Equipment) -and $Reverse){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_EQUIPMENT']=if(($Route -eq 'Gear' -or $Equipment) -and !$Prior){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_CAMPAIGN']=if($Route -in 'Campaign','Station','GuestNote','Journey','RoundTrip','Chart','GuestChart','Ascension'){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_SHORTCUTS']=if($Route -eq 'Campaign'){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_ISLAND']=if($Island){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_SHARE']=if($Route -eq 'Hunt' -or $FinishTarget){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_LEVEL_HOST']=if($LevelHost){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_CLAIMS']=if($ClaimSource){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_LEVEL_SOURCE']=if($ClaimSource){$ClaimSource}elseif($LevelSource){$LevelSource}else{''}
    $start.Environment['WITCHFIRE_TRIAL_LEVEL']=if($Route -eq 'Level'){'1'}elseif($Route -eq 'Spend'){'earned'}elseif($Route -eq 'Ascension'){'paired'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_BASE']=if($personal){'1'}else{'0'}
    $start.Environment['WITCHFIRE_TRIAL_PRIOR']=if($Prior){$Prior}else{''}
    $start.Environment['WITCHFIRE_TRIAL_GAP']=if($Gap){[string]($GapSeconds*1000)}else{'0'}
    $clientProcess=[TrialWindow]::Start($start,$Name,$output)
    try{
        $until=[DateTime]::UtcNow.AddSeconds(130)
        while(!(Test-Path -LiteralPath $record) -and !$clientProcess.HasExited -and [DateTime]::UtcNow -lt $until){
            Start-Sleep -Milliseconds 450
        }
        if(!(Test-Path -LiteralPath $record)){throw 'Launcher failed before deployment'}
        $run=[IO.File]::ReadAllText($record)
        if($run -cnotmatch '^[0-9a-f]{32}$'){throw 'Invalid run ID'}
        "PASS verified isolated desktop for run $run"
        if($personal){
            $ready="$lab\$run\Base\Witchfire\Saved\base.ready"
            $until=[DateTime]::UtcNow.AddSeconds(145)
            while(!(Test-Path -LiteralPath $ready)){
                if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw 'Hermitorium did not open'}
                Start-Sleep -Milliseconds 300
            }
            $exe=[WitchfireCoop.Guard]::Check((& ./src/SteamLibrary.ps1))
            $pidFile=Get-Item -LiteralPath "$lab\$run\Base.pid"
            $game=Get-Process -Id ([int](Get-Content -LiteralPath $pidFile.FullName))
            if([IO.File]::ReadAllText($record) -cne $run -or $game.Path -ne $exe -or
               $game.StartTime.ToUniversalTime() -gt $pidFile.LastWriteTimeUtc){throw 'Wrong Hermitorium process'}
            Start-Sleep -Seconds 3
            if($FinishDrawn){
                [WitchfireCoop.AimPress]::Action($game,$exe,'Secondary')
                Start-Sleep -Seconds 4
            }
            [WitchfireCoop.AimPress]::ExitVote($game,$exe,($Route -eq 'Discard'))
        }elseif($Route -eq 'Campaign'){
            & "$PSScriptRoot\DriveCampaign.ps1" -Build $Build -First $run -Launcher $clientProcess -Desktop $Name
        }elseif($Route -ne 'None'){
            $until=[DateTime]::UtcNow.AddMinutes(7)
            while(!(Test-Path -LiteralPath "$lab\$run\playing.local")){
                if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw 'No paired Village visit'}
                Start-Sleep -Milliseconds 250
            }
            foreach($role in 'Host','Guest'){
                if([IO.File]::ReadAllText($record) -cne $run){throw 'Visit changed'}
                $kind=if($Route -in 'RoundTrip','Ascension'){'journey'}else{$Route.ToLowerInvariant()}
                $path="$lab\$run\$role\Witchfire\Saved\$kind.local"
                [WitchfireCoop.Guard]::Direct($path)
                [IO.File]::Copy("$lab\$run\native.run",$path)
            }
            if($Route -in 'Home','Loot','Hunt','Gear','Station','GuestNote','Journey','RoundTrip','Chart','GuestChart','Ascension'){
                $exe=[WitchfireCoop.Guard]::Check((& ./src/SteamLibrary.ps1))
                $saved="$lab\$run"
                $events=Join-Path $saved 'return.log'
                if($combined){[IO.File]::WriteAllText("$saved\interruption.local",'12')}
                if($Prior){[IO.File]::WriteAllText("$saved\prior.local",$Prior)}
                function Send-ExitInput([string]$seat,[bool]$cancel,[bool]$pickup=$false,[string]$action=''){
                    if([IO.File]::ReadAllText($record) -cne $run -or $clientProcess.HasExited){throw 'Session ended'}
                    $pidFile=Get-Item -LiteralPath "$saved\$seat.pid"
                    $game=Get-Process -Id ([int](Get-Content -LiteralPath $pidFile.FullName))
                    if($game.Path -ne $exe -or $game.StartTime.ToUniversalTime() -gt $pidFile.LastWriteTimeUtc){throw 'Wrong training window'}
                    if($action -eq 'Sight'){[WitchfireCoop.AimPress]::Hold($game,$exe);return}
                    if($action -eq 'Rescue'){[WitchfireCoop.AimPress]::Help($game,$exe,$false);return}
                    if($action -eq 'Punch'){[WitchfireCoop.AimPress]::Melee($game,$exe);return}
                    if($action -eq 'Back'){[WitchfireCoop.AimPress]::Pause($game,$exe);return}
                    if($action){[WitchfireCoop.AimPress]::Action($game,$exe,$action);return}
                    if($pickup){[WitchfireCoop.AimPress]::Collect($game,$exe);return}
                    [WitchfireCoop.AimPress]::ExitVote($game,$exe,$cancel)
                    "$(Get-Date -Format HH:mm:ss) $seat cancel=$cancel" | Add-Content -LiteralPath $events
                }
                if($Route -eq 'GuestNote'){
                    $guestLog="$saved\Guest\Witchfire\Saved\Party.log"
                    $hostLog="$saved\Host\Witchfire\Saved\Party.log"
                    $until=[DateTime]::UtcNow.AddSeconds(38)
                    while(!(Select-String -LiteralPath $guestLog -Pattern 'TAKE SHOOTING RANGE NOTE' -Quiet)){
                        if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw 'Missing guest note prompt'}
                        Start-Sleep -Milliseconds 220
                    }
                    Start-Sleep -Seconds 3
                    Send-ExitInput Guest $false $false InteractionE
                    Start-Sleep -Seconds 6
                    if(!(Select-String -LiteralPath $hostLog -Pattern 'home note interaction SHOOTING RANGE NOTE' -Quiet)){
                        throw 'Missing authorized note interaction'
                    }
                    foreach($journal in $hostLog,$guestLog){
                        if(!(Select-String -LiteralPath $journal -Pattern 'NOTE SHARED +/ +SHOOTING RANGE NOTE' -Quiet)){
                            throw 'Missing confirmed note pickup'
                        }
                    }
                    "PASS guest collected the shooting range note with feedback in both games."
                }elseif($Route -in 'Station','Journey','RoundTrip','Chart','GuestChart','Ascension'){
                    $log="$saved\Host\Witchfire\Saved\Party.log"
                    if($Route -in 'Chart','GuestChart'){
                        $collector=if($Route -eq 'GuestChart'){'Guest'}else{'Host'}
                        $collectionLog="$saved\$collector\Witchfire\Saved\Party.log"
                        $until=[DateTime]::UtcNow.AddSeconds(61)
                        do{
                            if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw 'No chart interaction'}
                            Start-Sleep -Milliseconds 200
                            $hand=Get-Content -LiteralPath $collectionLog -Tail 32 | Where-Object {$_ -cmatch ' chart binding [EF](,|$)'} | Select-Object -Last 1
                        }until($hand)
                        if($hand -cnotmatch ' chart binding ([EF])'){throw 'Unknown chart input'}
                        # Let player input settle after joining and moving to the chart.
                        $action='Interaction'+$Matches[1]
                        Start-Sleep -Seconds 36
                        Send-ExitInput $collector $false $false $action
                        Start-Sleep -Seconds 5
                        if(!(Select-String -LiteralPath $collectionLog -Pattern 'chart observed|chart collected|chart pickup panel|station binding' -Quiet)){
                            Send-ExitInput $collector $false $false $action
                        }
                        foreach($seat in 'Host','Guest'){
                            $journal="$saved\$seat\Witchfire\Saved\Party.log"
                            while(!(Select-String -LiteralPath $journal -Pattern 'chart confirmed Tower' -Quiet)){
                                if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw "Unconfirmed chart for $seat"}
                                Start-Sleep -Milliseconds 200
                            }
                        }
                    }
                    $until=[DateTime]::UtcNow.AddSeconds(30)
                    do{
                        if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw 'No station interaction'}
                        Start-Sleep -Milliseconds 180
                        $binding=Get-Content -LiteralPath $log -Tail 25 | Where-Object {$_ -cmatch ' station binding [EF](,|$)'} | Select-Object -Last 1
                    }until($binding)
                    if($binding -cnotmatch ' station binding ([EF])'){throw 'Unknown station input'}
                    $stationKey=$Matches[1]
                    if($ClaimSource){
                        foreach($side in 'Host','Guest'){
                            $journal="$saved\$side\Witchfire\Saved\Party.log"
                            while(!(Select-String -LiteralPath $journal -Pattern 'study claim .* recorded=true duplicate=false' -Quiet)){
                                if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw "Missing $side claim"}
                                Start-Sleep -Milliseconds 220
                            }
                        }
                    }
                    Send-ExitInput Host $false $false ('Interaction'+$stationKey)
                    $until=[DateTime]::UtcNow.AddSeconds(12)
                    while(!(Select-String -LiteralPath $log -Pattern 'station choice [0-9]+ permitted=' -Quiet)){
                        if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw 'No native selector'}
                        Start-Sleep -Milliseconds 240
                    }
                    Send-ExitInput Guest $false $false Walk
                    Start-Sleep -Seconds 2
                    if($Route -eq 'Station'){
                        Send-ExitInput Host $false $false Back
                        Start-Sleep -Seconds 4
                        if(Select-String -LiteralPath $log -Pattern 'home selection |home consent |exit accept ' -Quiet){throw 'Back started a trip'}
                        if(!(Select-String -LiteralPath $log -Pattern 'station closed' -Quiet)){throw 'Selector did not close'}
                        "PASS browsing and Back stayed home."
                    }else{
                        $choice=4
                        $map='Prologue'
                        if($Route -in 'Chart','GuestChart'){
                            if(!(Select-String -LiteralPath $log -Pattern 'station choice 4 permitted=true' -Quiet)){throw 'Island not unlocked'}
                            if(Select-String -LiteralPath $log -Pattern 'station current 4 permitted=true' -Quiet){
                                $choice=1
                                $map='Tower'
                            }
                        }
                        if(Select-String -LiteralPath $log -Pattern 'home selection |home consent |exit accept ' -Quiet){throw 'Browsing started a trip'}
                        $page=if($choice -eq 4){6}else{4}
                        $current="station current $page permitted=true"
                        if(!(Select-String -LiteralPath $log -Pattern $current -Quiet)){throw 'No permitted current page'}
                        Send-ExitInput Host $false $false StartExpedition
                        # Some pages open a second native confirmation screen.
                        $until=[DateTime]::UtcNow.AddSeconds(7)
                        while(!(Select-String -LiteralPath $log -Pattern 'home selection |station closed' -Quiet)){
                            if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){break}
                            if(@(Select-String -LiteralPath $log -Pattern $current).Count -ge 2){
                                Send-ExitInput Host $false $false StartExpedition
                                break
                            }
                            Start-Sleep -Milliseconds 200
                        }
                        $until=[DateTime]::UtcNow.AddSeconds(12)
                        while(!(Select-String -LiteralPath $log -Pattern "home selection $choice$" -Quiet)){
                            if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw 'No native travel request'}
                            Start-Sleep -Milliseconds 200
                        }
                        "PASS host started $map from the portal without guest input."
                    }
                    if($Route -in 'Journey','RoundTrip','Chart','GuestChart','Ascension'){
                        $first=$run
                        $until=[DateTime]::UtcNow.AddMinutes(7)
                        do{
                            if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw 'Missing shared field visit'}
                            Start-Sleep -Milliseconds 400
                            try{$next=[IO.File]::ReadAllText($record)}catch [IO.IOException]{$next=''}
                        }until($next -cmatch '^[0-9a-f]{32}$' -and $next -cne $first -and (Test-Path -LiteralPath "$lab\$next\playing.local"))
                        $run=$next
                        $saved="$lab\$run"
                        [WitchfireCoop.Guard]::Direct($saved)
                        if([IO.File]::ReadAllText("$saved\playing.local") -cne $map -or
                            [IO.File]::ReadAllText("$saved\native.run") -cne $run -or
                            [IO.File]::ReadAllText("$lab\$first\returned\party.owner") -cne $first){throw 'Wrong map or missing home receipt'}
                        Start-Sleep -Seconds 3
                        foreach($seat in 'Host','Guest'){
                            Send-ExitInput $seat $false $false Walk
                            Start-Sleep -Seconds 1
                            Send-ExitInput $seat $false $false Single
                            Start-Sleep -Seconds 2
                        }
                        "PASS same local party reached $map. Sent independent walk and fire actions for $run."
                        if($Route -eq 'RoundTrip'){
                            # Only signal the disposable game after both input samples.
                            Start-Sleep -Seconds 4
                            foreach($seat in 'Host','Guest'){
                                $marker="$saved\$seat\Witchfire\Saved\home.local"
                                [WitchfireCoop.Guard]::Direct($marker)
                                if([IO.File]::ReadAllText($record) -cne $run){throw 'Field visit changed'}
                                [IO.File]::Copy("$saved\native.run",$marker)
                            }
                            $until=[DateTime]::UtcNow.AddSeconds(22)
                            foreach($seat in 'Host','Guest'){
                                $view="$saved\$seat\Witchfire\Saved\Party.log"
                                while(!(Select-String -LiteralPath $view -Pattern 'exit eligible 1$' -Quiet)){
                                    if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw 'No shared passage'}
                                    Start-Sleep -Milliseconds 250
                                }
                            }
                            Start-Sleep -Seconds 7
                            Send-ExitInput Host $false
                            Start-Sleep -Seconds 2
                            Send-ExitInput Guest $true
                            Start-Sleep -Seconds 3
                            Send-ExitInput Host $false
                            Start-Sleep -Seconds 2
                            Send-ExitInput Guest $false
                            $until=[DateTime]::UtcNow.AddMinutes(7)
                            do{
                                if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $until){throw 'No return to the shared Hermitorium'}
                                Start-Sleep -Milliseconds 400
                                try{$regroup=[IO.File]::ReadAllText($record)}catch [IO.IOException]{$regroup=''}
                            }until($regroup -cmatch '^[0-9a-f]{32}$' -and $regroup -notin $first,$run -and (Test-Path -LiteralPath "$lab\$regroup\playing.local"))
                            "Hermitorium reopened for $regroup."
                        }
                    }
                }elseif($Route -eq 'Loot'){
                    Start-Sleep -Seconds 22
                    Send-ExitInput Guest $false $true
                    Start-Sleep -Seconds 2
                    Send-ExitInput Guest $false $true
                    Start-Sleep -Seconds 32
                    Send-ExitInput Guest $false $true
                    Start-Sleep -Seconds 7
                }elseif($Route -eq 'Gear'){
                    Start-Sleep -Seconds 6
                    if($DelayDraw){
                        $mark="$saved\Guest\Witchfire\Saved\delaydraw.local"
                        [WitchfireCoop.Guard]::Direct($mark)
                        [IO.File]::Copy("$saved\native.run",$mark)
                    }
                    function Read-Weapon([string]$seat,[string]$view,[int]$slot) {
                        $journal="$saved\$seat\Witchfire\Saved\Party.log"
                        [WitchfireCoop.Guard]::Direct($journal)
                        $line=Get-Content -LiteralPath $journal | Where-Object {$_ -match "gear $view index="} | Select-Object -Last 1
                        if(!$line -or $line -notmatch "gear $view index=$slot .* held=BP_(HandCannon_Light|HandCannon_Heavy|HandCannon_Medium|Shotgun_Medium|AutoRifle_Heavy)_C/([1-9]\d*)(?:\.0+)?/([1-9]\d*)(?:\.0+)?/[1-9]\d*/[1-9]\d* "){
                            throw "Cannot confirm $seat $view weapon before input"
                        }
                        $gun=$Matches[1]
                        $clip,$total=$Matches[2],$Matches[3]
                        if(($slot -eq 0) -ne ($gun -eq 'HandCannon_Medium')){throw 'Wrong held weapon'}
                        if($slot -and $NewGuns.IsPresent -ne ($gun -in 'Shotgun_Medium','AutoRifle_Heavy')){throw 'Unexpected weapon family'}
                        "$($gun -replace '^HandCannon_','') $clip $total"
                    }
                    function Invoke-TargetPair {
                        foreach($side in 'Host','Guest'){
                            $path="$saved\$side\Witchfire\Saved\geartarget.local"
                            [WitchfireCoop.Guard]::Direct($path)
                            [IO.File]::Copy("$saved\native.run",$path)
                        }
                        $ids=@{}
                        function Wait-Target([double]$before,[int]$seconds=3){
                            $timer=[Diagnostics.Stopwatch]::StartNew()
                            do {
                                $values=@{}
                                foreach($side in 'Host','Guest'){
                                    $journal="$saved\$side\Witchfire\Saved\Party.log"
                                    [WitchfireCoop.Guard]::Direct($journal)
                                    $lines=Get-Content -LiteralPath $journal -Tail 220
                                    if($lines -match 'gear error|native error|gear target released'){throw 'Target drill interrupted'}
                                    $latest=$lines -match ' gear target ' | Select-Object -Last 1
                                    if(!$latest -or $latest -cnotmatch ' gear target ((\w+)_\d+) clear=(true|false) hp=([\d.]+)$'){continue}
                                    if($ids[$side] -and $ids[$side] -cne $Matches[1]){throw "Changed target on $side"}
                                    if($ids['class'] -and $ids['class'] -cne $Matches[2]){throw 'Different enemy classes'}
                                    $ids[$side]=$Matches[1]
                                    $ids['class']=$Matches[2]
                                    $value=[double]::Parse($Matches[4],[cultureinfo]::InvariantCulture)
                                    if($value -eq 0 -or $Matches[3] -ceq 'true'){$values[$side]=$value}
                                }
                                if($values.Count -eq 2 -and $values.Host -eq $values.Guest -and $values.Host -lt $before){return $values.Host}
                                Start-Sleep -Milliseconds 100
                            }while($timer.Elapsed.TotalSeconds -lt $seconds)
                            throw "No matching enemy health change from $before"
                        }
                        try{
                            $hp=Wait-Target ([double]::MaxValue) 10
                            $order=if($Reverse){'Host','Guest'}else{'Guest','Host'}
                            # Choose who opens the drill using the earlier
                            # 25 and 38 damage observations. Real hits can
                            # differ. Always verify the actual final input.
                            if($GuestFinish -and $hp%63 -gt 0 -and $hp%63 -le 25){
                                $order='Guest','Host'
                            }
                            $round=0
                            if($FinishTarget){$order=$order*3}
                            foreach($seat in $order){
                                if($hp -le 0 -and $round -ge 2){break}
                                if($hp -le 0){throw 'Enemy unavailable before both shots'}
                                Start-Sleep -Milliseconds 700
                                if((Wait-Target ([double]::MaxValue)) -ne $hp){throw 'Target health changed before input'}
                                $untouched=if($seat -eq 'Host'){'other'}else{'own'}
                                $view=if($seat -eq 'Host'){'own'}else{'other'}
                                $other=Read-Weapon Host $untouched 1
                                $before=Read-Weapon Host $view 1
                                if($before -cne (Read-Weapon $seat own 1)){throw 'Unconfirmed shot owner'}
                                Send-ExitInput $seat $false $false Single
                                $next=Wait-Target $hp
                                Start-Sleep -Milliseconds 600
                                $after=Read-Weapon Host $view 1
                                $gun,$clip,$total=$before.Split(' ')
                                if($after -cne "$gun $([int]$clip-1) $([int]$total-1)" -or $after -cne (Read-Weapon $seat own 1) -or
                                    $other -cne (Read-Weapon Host $untouched 1)){throw 'Unconfirmed ammo delta'}
                                "PASS $seat $gun fired one round. Both views saw $($ids['class']) $hp to $next. Partner ammo stable."
                                $round++
                                $evidence="$saved\target.log"
                                [WitchfireCoop.Guard]::Direct($evidence)
                                "$seat $gun $hp $next" | Add-Content -LiteralPath $evidence
                                $hp=$next
                            }
                            if($FinishTarget -and $hp -gt 0){throw 'Target survived six verified hits'}
                        }finally{
                            foreach($side in 'Host','Guest'){
                                $path="$saved\$side\Witchfire\Saved\targetdone.local"
                                [WitchfireCoop.Guard]::Direct($path)
                                [IO.File]::Copy("$saved\native.run",$path)
                            }
                        }
                    }
                    foreach($slot in 1,0){
                        $draw=if($slot){'Secondary'}else{'Primary'}
                        $actions=if($Combat -and $slot){$draw,'Punch','Sight','Single','Reload'}else{$draw,'Single','Reload'}
                        foreach($action in $actions){
                            if($action -ne $draw){
                                $hostSlot=if($Starter -eq 'Host'){0}else{$slot}
                                $guestSlot=if($Starter -eq 'Guest'){0}else{$slot}
                                $local=Read-Weapon Host own $hostSlot
                                $heldGuest=Read-Weapon Guest own $guestSlot
                                $remote=Read-Weapon Host other $guestSlot
                                if($heldGuest -cne $remote -or ($slot -and ($local.Split(' ')[0] -ceq $heldGuest.Split(' ')[0]) -ne $Matching.IsPresent)){
                                    throw 'Client and authority weapons disagree'
                                }
                            }
                            if($Target -and $slot -and $action -eq 'Single'){
                                Invoke-TargetPair
                                Start-Sleep -Seconds 2
                                continue
                            }
                            foreach($role in 'Host','Guest'){
                                if($role -eq $Starter -and $action -notin 'Single','Reload'){continue}
                                Send-ExitInput $role $false $false $action
                            }
                            if($DelayDraw -and $action -eq 'Secondary'){
                                Start-Sleep -Milliseconds 2600
                                $before=Read-Weapon Guest own 1
                                $trace="$saved\Guest\Witchfire\Saved\Party.log"
                                if($before -cne (Read-Weapon Host other 1) -or
                                   !(Select-String -Quiet -LiteralPath $trace -Pattern 'equipment waiting for draw [2-5]') -or
                                   (Select-String -Quiet -LiteralPath $trace -Pattern 'equipment input ready [2-5]')){
                                    throw 'No verified delay with a matching weapon'
                                }
                                Send-ExitInput Guest $false $false Single
                                Start-Sleep -Milliseconds 1100
                                if($before -cne (Read-Weapon Guest own 1) -or $before -cne (Read-Weapon Host other 1)){
                                    throw 'Shot accepted before acknowledgement'
                                }
                                'PASS guest trigger spent no rounds while the server acknowledgement was delayed.'
                            }
                            Start-Sleep -Seconds 4
                        }
                    }
                    if($FinishDrawn){
                        foreach($role in 'Host','Guest'){Send-ExitInput $role $false $false Secondary}
                        Start-Sleep -Seconds 4
                        $local=Read-Weapon Host own 1
                        $heldGuest=Read-Weapon Guest own 1
                        if($heldGuest -cne (Read-Weapon Host other 1) -or $local.Split(' ')[0] -ceq $heldGuest.Split(' ')[0]){
                            throw 'Unconfirmed second draw before departure'
                        }
                        'PASS both secondary weapons drawn again for departure.'
                        if($HeldFire){
                            foreach($patient in 'Guest','Host'){
                                $helper=if($patient -eq 'Guest'){'Host'}else{'Guest'}
                                $seat=if($patient -eq 'Guest'){2}else{1}
                                $tag='fire'+$patient.ToLowerInvariant()
                                $mark="$saved\Host\Witchfire\Saved\$tag.local"
                                [WitchfireCoop.Guard]::Direct($mark)
                                $baseline=Read-Weapon $patient own 1
                                [IO.File]::Copy("$saved\native.run",$mark)
                                Send-ExitInput $patient $false $false HoldFire
                                Start-Sleep -Milliseconds 900
                                $log="$saved\Host\Witchfire\Saved\Party.log"
                                if(!(Select-String -Quiet -LiteralPath $log -Pattern "rescue down seat=$seat$")){throw "No $patient down"}
                                $stopped=Read-Weapon $patient own 1
                                if($baseline -ceq $stopped){throw 'No shot before knockdown'}
                                Send-ExitInput $patient $false $false Single
                                Start-Sleep -Seconds 2
                                if($stopped -cne (Read-Weapon $patient own 1)){throw "$patient fired again while down"}
                                Send-ExitInput $helper $false $false Rescue
                                if(!(Select-String -Quiet -LiteralPath $log -Pattern "rescue complete seat=$seat ") -or
                                   $stopped -cne (Read-Weapon $patient own 1)){throw "No stable rescue of $patient"}
                                if($patient -eq 'Guest' -and $stopped -cne (Read-Weapon Host other 1)){throw 'Authority disagreed on ammo'}
                                Start-Sleep -Seconds 1
                                Send-ExitInput $patient $false $false Single
                                Start-Sleep -Seconds 2
                                $after=Read-Weapon $patient own 1
                                if($after.Split(' ')[0] -cne $baseline.Split(' ')[0] -or
                                   [double]$after.Split(' ')[2] -ge [double]$stopped.Split(' ')[2]){
                                    throw "$patient could not fire after rescue"
                                }
                                if($patient -eq 'Guest' -and $after -cne (Read-Weapon Host other 1)){throw 'No restored guest fire on authority'}
                                Send-ExitInput $patient $false $false Reload
                                Start-Sleep -Seconds 4
                                $full=Read-Weapon $patient own 1
                                if($full.Split(' ')[1] -ne $baseline.Split(' ')[1] -or $full.Split(' ')[2] -ne $after.Split(' ')[2]){
                                    throw "No $patient reload after rescue"
                                }
                                "PASS $patient held fire at knockdown. Before $baseline, down $stopped, rescued $after."
                            }
                        }
                        if($Pickup){
                            $mark="$saved\Host\Witchfire\Saved\gearammo.local"
                            [WitchfireCoop.Guard]::Direct($mark)
                            [IO.File]::Copy("$saved\native.run",$mark)
                            $end=[DateTime]::UtcNow.AddSeconds(12)
                            $journal="$saved\Host\Witchfire\Saved\Party.log"
                            while(!(Select-String -Quiet -LiteralPath $journal -Pattern 'gear pickup placed')){
                                if($clientProcess.HasExited -or [DateTime]::UtcNow -gt $end){throw 'Missing ammo fixture'}
                                Start-Sleep -Milliseconds 250
                            }
                            Start-Sleep -Seconds 2
                            Send-ExitInput Guest $false $true
                            Start-Sleep -Seconds 3
                            Send-ExitInput Guest $false $true
                            Start-Sleep -Seconds 2
                            $after=Read-Weapon Guest own 1
                            if($after -cne (Read-Weapon Host other 1) -or $after.Split(' ')[1] -ne $heldGuest.Split(' ')[1] -or
                                $after.Split(' ')[0] -ne $heldGuest.Split(' ')[0] -or [double]$after.Split(' ')[2] -le [double]$heldGuest.Split(' ')[2]){
                                throw 'Personal pickup and server did not agree'
                            }
                            'PASS secondary ammo gain replicated with no change to the loaded clip.'
                        }
                    }
                }elseif($Route -eq 'Hunt'){Start-Sleep -Seconds 33}
                else{Start-Sleep -Seconds 9}
                if($Route -notin 'Station','GuestNote','Journey','RoundTrip','Chart','GuestChart','Ascension'){
                    Send-ExitInput Host $false
                    Start-Sleep -Seconds 2
                    Send-ExitInput Guest $true
                    Start-Sleep -Seconds 2
                    Send-ExitInput Host $false
                    Start-Sleep -Seconds 2
                    Send-ExitInput Guest $false
                }
            }
        }elseif($Seconds -ge 1250 -or $Gap){
            # No scripted damage or spawning. Watch permits the two test
            # windows to defend against natural patrols between checks.
            & "$PSScriptRoot\DriveNative.ps1" -Build $Build -Run $run -Aim
            & "$PSScriptRoot\DriveNative.ps1" -Build $Build -Run $run -Aim -Late -Gap:$Gap -Watch:$Watch -Equipment:$Equipment
        }else{
            & "$PSScriptRoot\DriveNative.ps1" -Build $Build -Run $run -Aim -Rehearsal -Choices:$Choices
        }
    }finally{
        # Even on a failed input check the launcher owns both exits, the
        # loader and the solo snapshot. Never kill it or restore over a save.
        $clientProcess.WaitForExit()
        Get-Content -LiteralPath $output
        $code=$clientProcess.ExitCode
        $clientProcess.Dispose()
        if($code -or (Test-Path -LiteralPath $record)){throw 'Check the launcher recovery before continuing'}
    }
    if($Route -in 'Chart','GuestChart'){& "$PSScriptRoot\CheckSharedChart.ps1" -Build $Build -Base $first -Field $run -Collector $collector}
    if($Route -eq 'Ascension'){& "$PSScriptRoot\CheckPurchases.ps1" -Build $Build -Base $first -Field $run}
    if($FinishDrawn -and $Route -eq 'Base'){
        $saved="$lab\$run\Base\Witchfire\Saved"
        $proof=Get-Content -LiteralPath "$saved\Party.log" | Where-Object {$_ -match ' base selection [12] held=BP_HandCannon_(Heavy|Light)_C$'} | Select-Object -Last 1
        if(!$proof -or $proof -notmatch ' base selection (1 held=BP_HandCannon_Light|2 held=BP_HandCannon_Heavy)_C$'){
            throw 'Personal save did not start with the selected weapon in hand'
        }
        $code=$Matches[1].Substring(0,1)
        $chosen="$client\work\quick-$Prior\Host\current.txt"
        [WitchfireCoop.Guard]::Direct($chosen)
        if([IO.File]::ReadAllText($chosen) -cne $run -or
           [IO.File]::ReadAllText("$saved\base.result") -cnotmatch ("^"+$run+" save,[0-9]+,[0-9]+,"+$code+"!$")){
            throw 'Personal weapon save was not selected'
        }
        'PASS confirmed personal secondary still drawn at F7 and new character revision selected.'
    }
    if($Route -eq 'Journey'){& "$PSScriptRoot\CheckPortalPair.ps1" -Build $Build -Base $first -Field $run -Equipment:$Equipment -Reverse:$Reverse -Claims:([bool]$ClaimSource)}
    if($Route -eq 'RoundTrip'){& "$PSScriptRoot\CheckPortalPair.ps1" -Build $Build -Base $first -Field $run -Regroup $regroup -Equipment:$Equipment -Reverse:$Reverse -Research:$Research}
}finally{if($desk){$desk.Dispose()}}
