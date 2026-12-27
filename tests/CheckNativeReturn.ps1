#requires -Version 7.6
# Read-only comparison of a finished two-window training session. No caller
# supplied profile path, character data, account identifier or write operation.
param([Parameter(Mandatory)][string]$Stage)
$ErrorActionPreference='Stop'
if(!('WitchfireCoop.Guard' -as [type])){Add-Type -Path "$PSScriptRoot\..\src\Guard.cs"}
$guard=[WitchfireCoop.Guard]
$root=[IO.Path]::GetFullPath("$PSScriptRoot\..\work")
$stage=(Resolve-Path -LiteralPath $Stage).Path
$relative=[IO.Path]::GetRelativePath($root,$stage)
if($relative -cnotmatch '^build-[0-9a-f]{32}\\clean\\work\\lab\\([0-9a-f]{32})$'){
    throw 'Use a named local rehearsal under the project work folder'
}
$run=$Matches[1]
$guard::Direct($stage)
$lab=Split-Path -Parent $stage
$quick=Join-Path (Split-Path -Parent $lab) "quick-$run"
$guard::Direct($quick)
if(Test-Path -LiteralPath "$lab\deployed.txt"){throw 'Wait for recovery'}
foreach($leaf in 'native.run','returned\party.owner'){
    $guard::Direct("$stage\$leaf")
    if([IO.File]::ReadAllText("$stage\$leaf") -cne $run){throw 'Wrong visit or incomplete recovery'}
}
& "$PSScriptRoot\CheckExit.ps1" -Stage $stage
function Read-TrainingSlot([string]$Folder){
    $file=Join-Path $Folder 'Slot_0.json'
    $guard::Direct($file)
    $size=(Get-Item -LiteralPath $file).Length
    if($size -le 0 -or $size -gt 32MB){throw 'Unexpected character file size'}
    $record=Get-Content -Raw -LiteralPath $file | ConvertFrom-Json -AsHashtable -Depth 512 -DateKind String
    if($record.GUID -cnotmatch '^[A-F0-9]{32}$' -or $record.GameVersion -cne '0.9.6.74203' -or
       $record.PlayerClass -cne 'Player.Class.Forsaken'){throw 'Unexpected test character'}
    $slots=$record.Save.PlayerController.ItemStorage.SaveLoadItemDataContainers
    if(!$slots -or @($slots | Where-Object { $_.sourceHandle -cmatch '\|HandCannon\.Medium\.Common$' -and $_.bStashed -eq $false }).Count -lt 1){
        throw 'Missing available starter weapon'
    }
    return $record
}
function Get-PersonalBalance($Data,[string]$Row){
    $sum=0L
    foreach($item in $Data.Save.PlayerController.ItemStorage.SaveLoadItemDataContainers){
        if($item.sourceHandle.EndsWith("|$Row",[StringComparison]::Ordinal)){
            if($item.itemCount -isnot [long] -or $item.itemCount -lt 0 -or $item.itemCount -gt 99999999){throw 'Invalid currency amount'}
            $sum+=[long]$item.itemCount
        }
    }
    return $sum
}
$identities=@{}
foreach($role in 'Host','Guest'){
    $index="$quick\$role\current.txt"
    $guard::Direct($index)
    $selected=[IO.File]::ReadAllText($index)
    if($selected -cnotmatch '^[0-9a-f]{32}$'){throw 'Invalid training selection'}
    $original=Read-TrainingSlot "$quick\$role\$selected"
    $saved="$stage\$role\Witchfire\Saved"
    $result=Read-TrainingSlot "$saved\SaveGames"
    if($result.GUID -cne $original.GUID -or $identities.ContainsKey($result.GUID)){
        throw 'Reused or changed co-op character'
    }
    $identities[$result.GUID]=$role
    $guard::Direct("$saved\Party.log")
    $log=Get-Content -LiteralPath "$saved\Party.log"
    $ready=@($log -match ' ready Play ')
    if($ready.Count -ne 1 -or $ready[0] -notmatch ' ready Play (-?\d+) (\d+) (\d+)$'){throw 'Expected one active visit'}
    $map=$original.Save.GameInstance.ProgressManager.IntegerMaps['Progression.Category.Default'].map
    if($map['Progression.Run.SavedSeed.Village'] -ne [int]$Matches[1]){throw 'Different starter seed'}
    if($role -eq 'Host'){
        $seed,$self,$other=$Matches[1],$Matches[2],$Matches[3]
        if($self -eq $other){throw 'One identity in both roles'}
    }elseif($Matches[1] -ne $seed -or $Matches[2] -ne $other -or $Matches[3] -ne $self){
        throw 'The two visits do not agree'
    }
    "PASS $role retained its own character in the disposable slot."
    foreach($row in 'Currency.Gold','Currency.BoosterToken','Currency.WitchTotem'){
        $before=Get-PersonalBalance $original $row
        $after=Get-PersonalBalance $result $row
        if($before -ne 0){throw 'Starter inventory unexpectedly contains a visit reward'}
        if($after -ne $before){throw "$role changed $row in its disposable save. Review the return before reusing it."}
    }
}
'PASS two distinct identities and reciprocal players. No visit currency was found in these closed test saves.'
