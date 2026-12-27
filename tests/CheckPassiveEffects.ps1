#requires -Version 7.6
# These measurements complement the credit and picker checks. A menu row
# alone cannot establish that a new maximum applied to the right pawn.
param([Parameter(Mandatory)][string]$Stage)
$ErrorActionPreference='Stop'
& "$PSScriptRoot\CheckNativeChoices.ps1" -Stage $Stage
$log=@{}
foreach($side in 'Host','Guest'){
    $log[$side]=Get-Content -LiteralPath "$Stage\$side\Witchfire\Saved\Party.log"
}
function Read-Maximum([string]$where,[int]$sample,[string]$field){
    $file=if($where -eq 'Server'){'Host'}else{$where}
    $view=if($where -eq 'Server'){'server'}else{'owner'}
    $lines=@($log[$file] -cmatch " arcana stats $view $sample ")
    if($lines.Count -ne 1){throw "Missing unique $where sample at $sample"}
    $values=[regex]::Matches($lines[0]," $field=(\d+(\.\d+)?)(?= |$)")
    if($values.Count -ne 1){throw "No unique $field on $where"}
    [double]::Parse($values[0].Groups[1].Value,[cultureinfo]::InvariantCulture)
}
$names=@{}
foreach($side in 'Host','Guest'){
    $one=@($log[$side] -match 'fixture option 145 .* active=true .*name=')
    $two=@($log[$side] -match 'fixture arcana button ')
    if($one.Count -ne 1 -or $two.Count -ne 1){throw 'Ambiguous Arcana selection'}
    $names[$side]=@(($one[0] -replace '^.* name=','').Trim(),($two[0] -replace '^.* choice=\d+ ','').Trim())
}
$proven=0
foreach($i in 0,1){
    $before,$after=if($i -eq 0){141,145}else{145,151}
    foreach($side in 'Host','Guest'){
        $name=$names[$side][$i]
        $other=if($side -eq 'Host'){'Guest'}else{'Host'}
        if($name -eq $names[$other][$i]){ "OPEN  $side and $other both selected $name";continue }
        $field=switch($name){'Health Boost'{'health'} 'Health Sacrifice'{'health'} 'More Stamina'{'MaxStamina'} default{''}}
        if(!$field){"OPEN  $side selected $name. Needs an action or a different stat.";continue}
        $deltas=@{}
        foreach($seat in 'Host','Guest','Server'){
            $deltas[$seat]=(Read-Maximum $seat $after $field)-(Read-Maximum $seat $before $field)
        }
        $expected=if($name -ceq 'Health Sacrifice'){$deltas[$side] -lt 0}else{$deltas[$side] -gt 0}
        $otherHealth=$field -eq 'health' -and $names[$other][$i] -in 'Health Boost','Health Sacrifice'
        if(!$expected -or (!$otherHealth -and $deltas[$other] -ne 0) -or $deltas.Server -ne $deltas.Guest){
            throw "$side $name mismatch. Host $($deltas.Host), guest $($deltas.Guest), server guest $($deltas.Server)."
        }
        $partner=if($otherHealth){'Both chose health effects.'}else{'Other character unchanged.'}
        "PASS $side selected $name and changed $field by $($deltas[$side]). Authority agreed. $partner"
        $proven++
    }
}
if(!$proven){"OPEN  No measurable, distinct passive in this roll."}
