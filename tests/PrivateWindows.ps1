#requires -Version 7.6
# No switch to the trial desktop. No mouse actions, foreground changes
# or changes to any existing window on the user's interactive desktop.
param([ValidatePattern('^[0-9a-f]{32}$')][string]$Build,
    [ValidateSet('Outer','Worker','Check')][string]$Mode='Outer',
    [ValidatePattern('^VillageTrial_[0-9a-f]{32}$')][string]$Name,
    [ValidateRange(50,500)][int]$Seconds=115)
$ErrorActionPreference='Stop'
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
    if($Build){$cmd.Arguments+=' -Build '+$Build}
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
        & "$PSScriptRoot\DriveNative.ps1" -Build $Build -Run $run -Aim -Rehearsal
    }finally{
        # Even on a failed input check the launcher owns both exits, the
        # loader and the solo snapshot. Never kill it or restore over a save.
        $clientProcess.WaitForExit()
        Get-Content -LiteralPath $output
        $code=$clientProcess.ExitCode
        $clientProcess.Dispose()
        if($code -or (Test-Path -LiteralPath $record)){throw 'Check the launcher recovery before continuing'}
    }
}finally{if($desk){$desk.Dispose()}}
