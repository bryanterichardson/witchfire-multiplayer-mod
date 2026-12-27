#requires -Version 7.6
# These measurements complement the credit and picker checks. A menu row
# alone cannot establish that a new maximum applied to the right pawn.
param([Parameter(Mandatory)][string]$Stage,[switch]$RequireGuestRows,[switch]$RequireGuestPassive)
$ErrorActionPreference='Stop'
& "$PSScriptRoot\CheckNativeChoices.ps1" -Stage $Stage -RequireIdentity:($RequireGuestRows -or $RequireGuestPassive)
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
if($RequireGuestRows -or $RequireGuestPassive){
    $expectedReceipt=0
    if(($log.Host+$log.Guest) -match 'arcana sync error|arcana unavailable|manifest row issue'){throw 'Arcana processing failed'}
    foreach($row in 1,2){
        $selected=@($log.Guest -cmatch " fixture confirmed row=$row ")
        $sent=@($log.Guest -cmatch " arcana active row=$row ")
        if($selected.Count -ne 1 -or $selected[0] -cnotmatch ' index=(\d+) enabled=true revealed=true name='){throw "No enabled guest row $row"}
        $index=$Matches[1]
        $name=$names.Guest[$row-1]
        $code=switch($name){'Health Boost'{1} 'More Stamina'{2} default{15}}
        if($sent.Count -ne 1 -or $sent[0] -cnotmatch " option=$index name=\S+ code=$code$"){throw "Guest choice mismatch for $name"}
        $effects=@($log.Host -cmatch " arcana guest effect \S+ row=$row ")
        if($code -eq 15){
            if($effects.Count){throw "Unexpected server effect for $name"}
            "PASS guest row $row identified $name and did not substitute a server passive."
            continue
        }
        $key,$field=if($code -eq 1){'HEALTH_01','health'}else{'STAMINA_02','MaxBaseStamina'}
        if($effects.Count -ne 1 -or $effects[0] -cnotmatch " effect $key row=$row "){throw "Missing or repeated effect for $name"}
        $before,$after=if($row -eq 1){141,145}else{145,151}
        foreach($source in 'Server','Guest'){
            $start=Read-Maximum $source $before $field
            $end=Read-Maximum $source $after $field
            if($start -le 0 -or [Math]::Abs($start*1.2-$end) -gt 0.01){throw "$source $name changed $start to $end"}
        }
        $expectedReceipt=$expectedReceipt -bor ($code -shl (4*($row-1)))
        "PASS $name on guest row $row changed $field from $start to $end in both views."
    }
    $acks=@($log.Guest -cmatch ' arcana server receipt ')
    if(($expectedReceipt -and (!$acks.Count -or $acks[-1] -cnotmatch " receipt $expectedReceipt$")) -or (!$expectedReceipt -and $acks.Count)){
        throw 'No matching guest receipt'
    }
    if($RequireGuestPassive -and !$expectedReceipt){throw 'No supported guest passive in this roll'}
}
$proven=0
foreach($i in 0,1){
    $before,$after=if($i -eq 0){141,145}else{145,151}
    foreach($side in 'Host','Guest'){
        $name=$names[$side][$i]
        $other=if($side -eq 'Host'){'Guest'}else{'Host'}
        if($name -eq $names[$other][$i]){ "OPEN  $side and $other both selected $name";continue }
        $field=switch($name){'Health Boost'{'health'} 'Health Sacrifice'{'health'} 'More Stamina'{'MaxBaseStamina'} default{''}}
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
