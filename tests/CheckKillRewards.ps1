#requires -Version 7.6
# Only inspect a closed local pair. Hunt injects damage. Target uses
# alternating weapon inputs. The actual pickups determine both awards.
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Build,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Session,
    [ValidatePattern('^[0-9a-f]{32}$')][string]$Prior,[switch]$Target,[switch]$GuestFinish)
$ErrorActionPreference='Stop'
if(!('WitchfireCoop.Guard' -as [type])){Add-Type -Path "$PSScriptRoot\..\src\Guard.cs"}
$guard=[WitchfireCoop.Guard]
$work="$PSScriptRoot\..\work\build-$Build\clean\work"
$root="$work\lab\$Session"
$key=if($Prior){$Prior}else{$Session}
$map=[IO.File]::ReadAllText("$root\playing.local")
if($map -cnotin 'Village','Tower'){throw 'Unknown test map'}
$other=if($map -ceq 'Village'){'Level.Tower'}else{'Level.Village'}
function Read-Check([string]$File){
    $guard::Direct([IO.Path]::GetFullPath($File))
    [IO.File]::ReadAllText($File)
}
if((Test-Path "$work\lab\deployed.txt") -or (Read-Check "$root\returned\party.owner") -cne $Session){
    throw 'Wait for cleanup'
}
function Read-Profile([string]$Slot){
    $value=Read-Check $Slot | ConvertFrom-Json -AsHashtable -Depth 512 -DateKind String
    $items=$value.Save.PlayerController.ItemStorage.SaveLoadItemDataContainers
    $fire=0
    foreach($item in $items){
        if($item.sourceHandle -clike '*|Currency.Witchfire.Volatile'){$fire+=$item.itemCount}
    }
    $levels=$value.Save.GameInstance.ProgressManager.IntegerMaps['Progression.Category.Levels.Extractions'].map
    $wins=[int]$levels."Level.$map"
    if($value.GUID -cnotmatch '^[0-9A-F]{32}$' -or $value.PlayerLevel -lt 1){throw 'Invalid character'}
    @{Id=$value.GUID;Fire=$fire;Wins=[int]$wins;Other=[int]$levels.$other;Hash=$guard::Hash($Slot)}
}
if($GuestFinish -and !$Target){throw 'Use GuestFinish with Target'}
$test='hunt'
$count=2
if($Target){
    if($Prior -or $map -cne 'Village'){throw 'Expected fresh Village target exercise'}
    $test='geartarget'
    $count=1
    $hits=@((Read-Check "$root\target.log") -split '\r?\n' | Where-Object {$_})
    if($hits.Count -notin 2,3,4,5,6){throw 'Missing two-shooter proof'}
    $shooter=$weapon=$null
    $previousHealth=$null
    foreach($hit in $hits){
        if($hit -cnotmatch '^(Host|Guest) (Heavy|Light) ([1-9]\d*(?:\.\d+)?) (\d+(?:\.\d+)?)$' -or $Matches[1] -eq $shooter -or $Matches[2] -eq $weapon){
            throw 'Expected alternating weapons and shooters'
        }
        $shooter,$weapon=$Matches[1],$Matches[2]
        $hp=[double]$Matches[3]
        $remaining=[double]$Matches[4]
        if(($null -ne $previousHealth -and $hp -ne $previousHealth) -or $remaining -ge $hp){throw 'Missing damage step'}
        $previousHealth=$remaining
    }
    if($previousHealth -ne 0){throw 'No lethal shot'}
    if($GuestFinish -and $shooter -cne 'Guest'){throw 'The guest did not deliver the last shot'}
    "Final verified input from $shooter with $weapon."
}
$actors=@{}
foreach($role in 'Host','Guest'){
    $store="$work\quick-$key\$role"
    $seat="$root\$role\Witchfire\Saved"
    if((Read-Check "$seat\essence.local") -cne $Session -or (Read-Check "$seat\$test.local") -cne $Session -or (Read-Check "$store\current.txt") -cne $Session){
        throw 'Wrong test or selection'
    }
    $priorKey=Read-Check "$store\$Session.previous"
    if($priorKey -cnotmatch '^[0-9a-f]{32}$' -or $priorKey -ceq $Session){throw 'Missing original selection'}
    $before=Read-Profile "$store\$priorKey\Slot_0.json"
    $after=Read-Profile "$store\$Session\Slot_0.json"
    $path=if($Target -and (Test-Path -LiteralPath "$seat\confirmed-gear")){'confirmed-gear'}else{'SaveGames'}
    $closed=Read-Profile "$seat\$path\Slot_0.json"
    $lines=(Read-Check "$seat\Party.log") -split '\r?\n'
    if($lines -match '(native|essence|home) error|exit unavailable|rescue wipe|home (marker|fire|credited|remote grant)' -or
       @($lines -match ' ready Play ').Count -ne 1 -or @($lines -match ' exit consent ').Count -ne 1){
        throw 'Unexpected rehearsal or control failure'
    }
    if($Target){
        if(($lines -match ' hunt hit | gear error') -or (Read-Check "$seat\targetdone.local") -cne $Session){
            throw 'Not an isolated target visit'
        }
        $observed=@($lines -cmatch ' gear target \w+ clear=(true|false) hp=')
        $id=$null
        $last=-1
        $observations=@(foreach($state in $observed){
            if($state -cnotmatch ' gear target (\w+) clear=(true|false) hp=([\d.]+)$' -or ($id -and $id -cne $Matches[1])){
                throw "$role changed targets"
            }
            $id=$Matches[1]
            $current=[double]$Matches[3]
            if($current -ne $last){$current}
            $last=$current
        })
        if($observations.Count -ne $hits.Count+1){throw "Unconfirmed target damage on $role"}
        for($i=0;$i -lt $hits.Count;$i++){
            $step=$hits[$i].Split(' ')
            if([double]$step[2] -ne $observations[$i] -or [double]$step[3] -ne $observations[$i+1]){throw "Unmatched target hit on $role"}
        }
    }
    if($role -eq 'Host'){
        if(!$Target -and (@($lines -match ' hunt hit 1 defeated=true$').Count -ne 1 -or @($lines -match ' hunt hit 2 defeated=true$').Count -ne 1)){
            throw 'Both controlled kills required'
        }
        $drops=@($lines -match ' essence collected [1-9]\d*$')
        if($drops.Count -ne $count){throw "Expected $count native death reward(s)"}
        $earned=0
        foreach($drop in $drops){$earned+=[int]($drop.Split(' ')[-1])}
        if(@($lines -match " essence host total=$earned remote=").Count -ne 1){throw 'Missing or repeated server credit'}
    }elseif(@($lines -match " essence guest total=$earned balance=").Count -ne 1){throw 'Missing or repeated recipient credit'}
    if($actors[$after.Id] -or $after.Id -cne $before.Id -or $closed.Hash -cne $after.Hash -or
       $after.Wins -ne $before.Wins+1 -or $after.Other -ne $before.Other -or $after.Fire -ne $before.Fire+$earned -or
       @($lines -match " exit saved Witchfire=$($after.Fire) earned=$earned ").Count -ne 1){
        throw "$role inventory did not reconcile"
    }
    $actors[$after.Id]=$true
    "PASS $role gained $earned Witchfire from $count native death reward(s) and saved $($after.Fire) after extraction."
}
