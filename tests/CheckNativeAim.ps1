# Validate a local hand-cannon test after running DriveNative with -Aim.
param([Parameter(Mandatory)][string]$Stage)
$ErrorActionPreference='Stop'
& "$PSScriptRoot\CheckNativePlay.ps1" -Stage $Stage -Seconds 45
foreach($role in 'Guest','Host'){
    $log=Get-Content -LiteralPath "$Stage\$role\Witchfire\Saved\Party.log"
    if(!($log -match ' partner model SK_Preyer ') -or !($log -match ' radar partner marker range=.*self=true') -or ($log -match ' hud (HOST|GUEST)   ')){
        throw "Missing $role teammate display"
    }
    if(!($log -match ' partner pose head=[1-9].* muzzle=[1-9].*visible=true') -or
        !($log -match ' teammate cues ready') -or ($log -match 'barrel alignment unavailable|feedback unavailable|display unavailable|rescue stopped')){
        throw "Incomplete $role combat feedback"
    }
    if($role -eq 'Guest' -and (!($log -match ' partner flash true') -or !($log -match ' partner trail z=[1-9]') -or
            !(($log -match ' audio resolved weapon HandCannon.Medium 16/16 ready=true') -and
              ($log -match ' shot native sound table 16') -and ($log -match ' reload native sound table 16')))){
        throw 'Missing guest weapon feedback'
    }
    "PASS $role radar and self arrow, full remote mesh and hand-mounted barrel"
    if(!($log -match ' radar partner marker range=') -or ($log -match 'radar unavailable|entry portal unavailable')){
        throw "Missing $role radar or portal support"
    }
    if($role -eq 'Host' -and !($log -match 'entry portal host true')){throw 'No active starting portal'}
    if($role -eq 'Guest' -and !($log -match 'entry portal sustained true')){throw 'Guest portal effect did not last'}
    "PASS $role radar marker and starting portal effect"
    $aim=@($log -match ' sights samples=')
    if($aim.Count -lt $(if($role -eq 'Guest'){2}else{1})){throw "Missing $role aim test"}
    foreach($line in $aim){
        if($line -notmatch 'samples=(\d+) invalid=0 min=([\d.]+) max=([\d.]+) released=([\d.]+)' -or
            [int]$Matches[1] -lt 12 -or [double]$Matches[2] -lt 63 -or [double]$Matches[3] -gt 66 -or
            [double]$Matches[3]-[double]$Matches[2] -gt 1 -or [double]$Matches[4] -lt 89 -or [double]$Matches[4] -gt 91){
            throw "Unstable $role aim $line"
        }
        "PASS $role $line"
    }
}
