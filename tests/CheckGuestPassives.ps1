#requires -Version 7.6
# The NewGuns -Passives exercise scripts the choices and two credits.
# The private connection, native effects and both game views are real.
param([Parameter(Mandatory)][string]$Stage)
$ErrorActionPreference='Stop'
if(!('WitchfireCoop.Guard' -as [type])){Add-Type -Path "$PSScriptRoot\..\src\Guard.cs"}
$root=(Resolve-Path -LiteralPath $Stage).Path
[WitchfireCoop.Guard]::Direct($root)
$id=Split-Path -Leaf $root
if($id -cnotmatch '^[a-f0-9]{32}$' -or (Test-Path -LiteralPath "$root\..\deployed.txt") -or
    [IO.File]::ReadAllText("$root\returned\party.owner") -cne $id){throw 'Wait for trial cleanup'}
$trial=@{}
foreach($seat in 'Host','Guest'){
    $path="$root\$seat\Witchfire\Saved\Party.log"
    [WitchfireCoop.Guard]::Direct($path)
    $trial[$seat]=[IO.File]::ReadAllLines($path)
    if($trial[$seat] -match 'passive test error|native error|arcana unavailable|arcana sync error'){throw "Failed $seat exercise"}
}
function Read-Sample($seat,$actor,$phase){
    # Earlier trial builds kept polling. Require every observation in
    # the same phase to agree and reject any change, even transient.
    $lines=@($trial[$seat] -cmatch " passive test $actor $phase " | ForEach-Object {$_ -replace '^\S+ ',''} | Sort-Object -Unique)
    if($lines.Count -ne 1 -or $lines[0] -cnotmatch ' health=(\d+(?:\.\d+)?) stamina=(\d+(?:\.\d+)?)$'){
        throw "Missing $seat $actor $phase"
    }
    @([double]$Matches[1],[double]$Matches[2])
}
$applied=@($trial.Host -cmatch ' arcana guest effect ')
$received=@($trial.Guest -cmatch ' arcana server receipt ')
if($applied.Count -ne 2 -or $applied[0] -cnotmatch ' HEALTH_01 row=1 ' -or $applied[1] -cnotmatch ' STAMINA_02 row=2 ' -or
   $received.Count -ne 2 -or $received[0] -cnotmatch ' receipt 1$' -or $received[1] -cnotmatch ' receipt 33$'){
    throw 'Expected separate health and stamina confirmations in order'
}
$initial=Read-Sample Host own before
$final=Read-Sample Host own after
$a=Read-Sample Guest own before
$b=Read-Sample Guest own after
$c=Read-Sample Host remote before
$d=Read-Sample Host remote after
foreach($i in 0,1){
    if($initial[$i] -ne $final[$i] -or $a[$i] -ne $c[$i] -or $b[$i] -ne $d[$i] -or
       $a[$i] -le 0 -or [Math]::Abs($a[$i]*1.2-$b[$i]) -gt 0.01){throw "Unexpected stat change for index $i"}
}
"PASS scripted guest choices, two separate credits, health $($a[0]) to $($b[0]), stamina $($a[1]) to $($b[1]). Both views agree and host unchanged."
