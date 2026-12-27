#requires -Version 7.6
# Use only a closed local pair. The Hunt rehearsal injects damage but gives
# neither character a fixed reward. The actual pickups determine the totals.
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Build,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Session,
    [ValidatePattern('^[0-9a-f]{32}$')][string]$Prior)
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
$actors=@{}
foreach($role in 'Host','Guest'){
    $store="$work\quick-$key\$role"
    $seat="$root\$role\Witchfire\Saved"
    if((Read-Check "$seat\essence.local") -cne $Session -or (Read-Check "$seat\hunt.local") -cne $Session -or (Read-Check "$store\current.txt") -cne $Session){
        throw 'Wrong test or selection'
    }
    $priorKey=Read-Check "$store\$Session.previous"
    if($priorKey -cnotmatch '^[0-9a-f]{32}$' -or $priorKey -ceq $Session){throw 'Missing original selection'}
    $before=Read-Profile "$store\$priorKey\Slot_0.json"
    $after=Read-Profile "$store\$Session\Slot_0.json"
    $closed=Read-Profile "$seat\SaveGames\Slot_0.json"
    $lines=(Read-Check "$seat\Party.log") -split '\r?\n'
    if($lines -match '(native|essence|home) error|exit unavailable|rescue wipe|home (marker|fire|credited|remote grant)' -or
       @($lines -match ' ready Play ').Count -ne 1 -or @($lines -match ' exit consent ').Count -ne 1){
        throw 'Unexpected rehearsal or control failure'
    }
    if($role -eq 'Host'){
        if(@($lines -match ' hunt hit 1 defeated=true$').Count -ne 1 -or @($lines -match ' hunt hit 2 defeated=true$').Count -ne 1){
            throw 'Both controlled kills required'
        }
        $drops=@($lines -match ' essence collected [1-9]\d*$')
        if($drops.Count -ne 2){throw 'Expected two native death rewards'}
        $earned=[int]($drops[0].Split(' ')[-1])+[int]($drops[1].Split(' ')[-1])
        if(@($lines -match " essence host total=$earned remote=").Count -ne 1){throw 'Missing or repeated server credit'}
    }elseif(@($lines -match " essence guest total=$earned balance=").Count -ne 1){throw 'Missing or repeated recipient credit'}
    if($actors[$after.Id] -or $after.Id -cne $before.Id -or $closed.Hash -cne $after.Hash -or
       $after.Wins -ne $before.Wins+1 -or $after.Other -ne $before.Other -or $after.Fire -ne $before.Fire+$earned -or
       @($lines -match " exit saved Witchfire=$($after.Fire) earned=$earned ").Count -ne 1){
        throw "$role inventory did not reconcile"
    }
    $actors[$after.Id]=$true
    "PASS $role gained $earned Witchfire from two native death rewards and saved $($after.Fire) after extraction."
}
