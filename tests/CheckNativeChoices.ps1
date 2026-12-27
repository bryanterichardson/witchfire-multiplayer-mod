#requires -Version 7.2
param([Parameter(Mandatory)][string]$Stage,[switch]$RequireIdentity)
$ErrorActionPreference='Stop'
$hostLog=Get-Content -LiteralPath "$Stage\Host\Witchfire\Saved\Party.log"
$guestLog=Get-Content -LiteralPath "$Stage\Guest\Witchfire\Saved\Party.log"
$inputLog=Get-Content -LiteralPath "$Stage\input.log"
$claims=@($hostLog -match ' manifest confirmed ')
if($claims.Count -ne 2 -or $claims[0] -notmatch 'confirmed (\d+) collector=guest total=1$'){
    throw 'Expected one guest absorption'
}
$first=$Matches[1]
if($claims[1] -notmatch 'confirmed (\d+) collector=host total=2$' -or $Matches[1] -eq $first -or
   @($inputLog -match ' Guest Absorb ').Count -ne 2 -or !($hostLog -match 'fixture arcana host true')){
    throw 'Missing second drop, collector or repeated input'
}
if(@($guestLog -match 'manifest replicated fx=true').Count -lt 2 -or
    @($guestLog -match ' manifest guest before=').Count -ne 2 -or
    !($guestLog -match 'manifest guest before=0 after=1') -or !($guestLog -match 'manifest guest before=1 after=2') -or
    @($guestLog -match ' manifest row ').Count -ne 2 -or
    !($guestLog -match 'manifest row 1 stock=1') -or !($guestLog -match 'manifest row 2 stock=0')){
    throw 'Guest did not receive and spend exactly two credits'
}
'PASS replicated red crystal actors and both pickup orders. No duplicate award on a second press.'
foreach($side in 'Host','Guest'){
    $log=if($side -eq 'Guest'){$guestLog}else{$hostLog}
    if($log -match 'native error|manifest .*(issue|failed|refused)|ammo unavailable|fixture choice error|fixture failed' -or
        !($inputLog -match " $side Arcana$") -or !($log -match 'manifest open Arcana available=2') -or
        !($log -match 'fixture choice .* stock=0 rows=2 index=2 local=true visible=true editable=true') -or
        ($log -match 'fixture choice .* rows=[3-9]') -or !($log -match 'fixture arcana loaded true rows=2')){
        throw "$side Arcana ownership, row count or menu failed"
    }
    foreach($set in 1,2){
        if(!($log -match "fixture arcana set $set revealed=2 limit=2")){
            throw "$side needs the native pair of revealed options in each row"
        }
    }
    $selected=@($log -match 'fixture arcana select ')
    if($selected.Count -ne 1 -or $selected[0] -notmatch 'select ([012])$'){throw "$side did not select one option"}
    $which=$Matches[1]
    if(!($log -match "fixture option 145 $which .* active=true") -or
       @($log -match 'fixture option 145 .* active=true').Count -ne 1 -or
       !($log -match 'fixture choice .* stock=0 rows=2 .* active=1$')){
       throw "$side selection missing after the menu action"
    }
    if(@($log -match 'fixture option 136 .* can=true .* name=.+$').Count -ne 2 -or
       ($log -match 'fixture option 145 .* can=true') -or !($log -match 'fixture arcana button ') -or
       !($log -match 'fixture arcana end active=2$')){
        throw "$side did not display the choices, lock the first selection and activate the second by menu action"
    }
    $confirmed=@($log -cmatch ' fixture confirmed ')
    if(!$confirmed.Count -and !$RequireIdentity){
        "OPEN  $side legacy trial has no final row identities."
    }else{
        $actions=@($log -cmatch 'fixture arcana button ')
        if($confirmed.Count -ne 2 -or $actions.Count -ne 1 -or
           $actions[0] -cnotmatch ' choice=([012]) (.+)$'){throw "$side has incomplete final Arcana evidence"}
        $secondIndex=$Matches[1]
        $secondName=$Matches[2]
        $firstName=(@($log -cmatch "fixture option 145 $which .* active=true name=")[0] -creplace '^.* name=','')
        foreach($row in 1,2){
            $index,$name=if($row -eq 1){$which,$firstName}else{$secondIndex,$secondName}
            $lines=@($confirmed -cmatch " row=$row index=$index ")
            if(!$name -or $lines.Count -ne 1 -or
               $lines[0] -cnotmatch ' enabled=(true|false) revealed=true name=(.+)$' -or $Matches[2] -cne $name){
                throw "$side row $row does not match its original choice"
            }
            "PASS $side confirmed row $row index $index $name. Enabled on menu owner = $($Matches[1])."
        }
    }
    "PASS $side spent two credits and activated two rows, option $which on the first and a native menu action on the second."
}
