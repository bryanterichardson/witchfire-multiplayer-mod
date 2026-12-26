#requires -Version 7.2
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Run,[switch]$Aim,[switch]$Rehearsal,[switch]$Field,[switch]$Defend,[switch]$Late,[ValidateRange(0,2400)][int]$Delay=0,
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
    [IO.File]::Copy("$stage\native.run","$stage\Host\Witchfire\Saved\rehearsal.local")
    [IO.File]::Copy("$stage\native.run","$stage\Guest\Witchfire\Saved\rehearsal.local")
}
$trace=if($Late){"$stage\late.log"}else{"$stage\input.log"}
if($Late){
    $deadline=(Get-Item -LiteralPath "$stage\playing.local").LastWriteTimeUtc.AddMinutes(20)
    while([datetime]::UtcNow -lt $deadline){
        if(!(Test-Path -LiteralPath $record) -or [IO.File]::ReadAllText($record) -cne $Run){throw 'Session closed before the 20 minute check'}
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
        Start-Sleep -Milliseconds 3500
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
