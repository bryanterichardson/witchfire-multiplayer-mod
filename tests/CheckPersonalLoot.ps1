param([Parameter(Mandatory)][string]$Stage)
$ErrorActionPreference='Stop'
$server=Get-Content -LiteralPath "$Stage\Host\Witchfire\Saved\Party.log"
$guest=Get-Content -LiteralPath "$Stage\Guest\Witchfire\Saved\Party.log"
$inputs=Get-Content -LiteralPath "$Stage\input.log"
if(($server+$guest) -match 'ammo unavailable|loot unavailable|ammo notice issue|fixture failed'){throw 'Personal loot handler stopped'}
if(@($inputs -match ' Guest Gold$').Count -ne 2 -or !($inputs -match ' Guest Token$')){throw 'Missing pickup inputs'}
foreach($pair in @(@('gold','Currency.Gold'),@('token','Currency.BoosterToken'))){
    $kind=$pair[0]
    $name=$pair[1]
    $award=@($server -match "loot grant $kind before=")
    if($award.Count -ne 1 -or $award[0] -notmatch 'before=0 after=([1-9]\d*)$'){throw "Missing or duplicate $kind grant"}
    $qty=[int]$Matches[1]
    if(!($server -match "fixture personal $name host=0 remote=$qty original=true") -or
       !($guest -match "fixture personal $name guest=$qty$") -or
       @($guest -match "loot confirmed $kind expected=$qty current=$qty$").Count -ne 1){
        throw "$kind did not reach exactly the intended character"
    }
    "PASS $qty $kind credited once in both guest inventory views. The host kept its own pickup."
}
