#requires -Version 7.6
# Developer-only campaign rehearsal. Called on the verified private desktop.
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Build,
      [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$First,
      [Parameter(Mandatory)][Diagnostics.Process]$Launcher,
      [Parameter(Mandatory)][ValidatePattern('^VillageTrial_[0-9a-f]{32}$')][string]$Desktop)
$ErrorActionPreference='Stop'
if([TrialWindow]::Current() -cne $Desktop){throw 'Expected the isolated worker desktop'}
$base=Join-Path (Split-Path -Parent $PSScriptRoot) "work\build-$Build"
$lab="$base\clean\work\lab"
$record="$lab\deployed.txt"
$guard=[WitchfireCoop.Guard]
foreach($p in $record,"$base\trial.txt","$base\clean\Village.dll","$base\clean\runtime\dotnet.exe"){$guard::Direct($p)}
if($Launcher.HasExited -or $Launcher.Path -ine "$base\clean\runtime\dotnet.exe" -or
   [IO.File]::ReadAllText("$base\trial.txt") -cne $guard::Hash("$base\clean\Village.dll")){
    throw 'Unverified rehearsal process'
}
$exe=$guard::Check((& "$PSScriptRoot\..\src\SteamLibrary.ps1"))
$all=[Collections.Generic.List[string]]::new()
function Read-CampaignValue([string]$path) {
    $guard::Direct($path)
    if(![IO.File]::Exists($path)){return ''}
    try{return [IO.File]::ReadAllText($path)}catch [IO.IOException]{return ''}
}
function Wait-CampaignVisit([string]$map){
    $until=[datetime]::UtcNow.AddMinutes(8)
    while(!$Launcher.HasExited -and [datetime]::UtcNow -lt $until){
        $id=Read-CampaignValue $record
        if($id -cmatch '^[0-9a-f]{32}$' -and !$all.Contains($id)){
            $scene=Read-CampaignValue "$lab\$id\playing.local"
            if($scene){
                if($scene -cne $map -or (!$all.Count -and $id -cne $First)){throw "Expected $map"}
                $all.Add($id)
                return $id
            }
        }
        Start-Sleep -Milliseconds 300
    }
    throw "Campaign did not reach $map"
}
function Send-CampaignKey([string]$role,[string]$key){
    if([TrialWindow]::Current() -cne $Desktop -or $Launcher.HasExited -or (Read-CampaignValue $record) -cne $run){
        throw 'Unexpected training session'
    }
    $pidPath="$lab\$run\$role.pid"
    $app=Get-Process -Id ([int](Read-CampaignValue $pidPath))
    try {
        if($app.Path -ine $exe -or $app.StartTime.ToUniversalTime() -gt [IO.File]::GetLastWriteTimeUtc($pidPath) -or
           (Read-CampaignValue "$lab\$run\native.run") -cne $run){throw 'Unexpected game process'}
        if($key -in 'Accept','Cancel'){[WitchfireCoop.AimPress]::ExitVote($app,$exe,($key -eq 'Cancel'))}
        else{[WitchfireCoop.AimPress]::Action($app,$exe,$key)}
    }finally{$app.Dispose()}
}
function Confirm-CampaignVote([string]$decision) {
    Send-CampaignKey Host Accept
    $until=[datetime]::UtcNow.AddSeconds(12)
    while((Read-CampaignValue "$lab\$run\Guest\Witchfire\Saved\exit.status") -cnotmatch "^$run Offer,[1-9][0-9]*!$"){
        if($Launcher.HasExited -or [datetime]::UtcNow -gt $until){throw 'Missing guest invitation'}
        Start-Sleep -Milliseconds 160
    }
    Start-Sleep -Milliseconds 650
    Send-CampaignKey Guest $decision
}
foreach($map in 'Home','Tower','Home','Village','Home'){
    $run=Wait-CampaignVisit $map
    "Campaign $map $run"
    Start-Sleep -Seconds 6
    switch($all.Count){
        1 {
            Confirm-CampaignVote Cancel
            Start-Sleep -Seconds 3
            Send-CampaignKey Guest Character
            Start-Sleep -Seconds 1
            Confirm-CampaignVote Accept
        }
        2 {
            # Real kill drops for both players, followed by a return at the entry arch.
            foreach($seat in 'Host','Guest'){
                $path="$lab\$run\$seat\Witchfire\Saved\hunt.local"
                $guard::Direct($path)
                [IO.File]::Copy("$lab\$run\native.run",$path,$false)
            }
            Start-Sleep -Seconds 31
            Confirm-CampaignVote Accept
        }
        3 {
            Send-CampaignKey Host Destination
            Start-Sleep -Seconds 2
            Confirm-CampaignVote Accept
        }
        4 {
            # Existing rehearsal-only combat and wipe, never a user build.
            $path="$lab\$run\Host\Witchfire\Saved\rehearsal.local"
            $guard::Direct($path)
            [IO.File]::Copy("$lab\$run\native.run",$path,$false)
        }
        5 {
            # End at the verified home under the launcher's ordinary bounded timeout.
            if(!$Launcher.WaitForExit(340000)){throw 'Final cleanup timed out'}
        }
    }
}
if($Launcher.ExitCode -or [IO.File]::Exists($record)){throw 'Campaign cleanup incomplete'}
& "$PSScriptRoot\CheckCampaign.ps1" -Build $Build -Visits $all.ToArray()
