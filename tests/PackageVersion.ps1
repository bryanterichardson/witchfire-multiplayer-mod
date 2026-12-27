$ErrorActionPreference='Stop'
. "$PSScriptRoot\..\src\PackageVersion.ps1"
function Require-Rejection([scriptblock]$Action){
    try{& $Action}catch{return}
    throw 'Expected the version check to fail'
}
foreach($bad in '','v1.2.3','1.2','1.2.3.4','1.02.3','01.2.3','1.2.00','1.2.3-rc','1.2.3+build','1.2.3 ','1.2.3/zip',"1.2.3`n4.5.6"){
    Require-Rejection {ConvertTo-PackageVersion $bad}
}
$ten=ConvertTo-PackageVersion "0.10.0`n"
if($ten.ToString() -cne '0.10.0'){throw 'Incorrect package version'}
$old=@('Witchfire-Village-1cd1ba4.zip','Witchfire-Village-v0.9.11.zip','Witchfire-Village-v0.1.0.zip')
Assert-NewPackage $ten $old
Require-Rejection {Assert-NewPackage '0.9.11' $old}
Require-Rejection {Assert-NewPackage '0.2.0' $old}
Require-Rejection {Assert-NewPackage $ten ($old+'Witchfire-Village-v1.0.0.zip')}
'PASS stable package versions, legacy names, numeric ordering and duplicate prevention'
