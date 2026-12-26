$ErrorActionPreference='Stop'
$test=Join-Path $PWD ('work\libraries-'+[guid]::NewGuid().ToString('N'))
[WitchfireCoop.Guard]::Direct($test)
$steam=Join-Path $test 'Steam Home'
$extra=Join-Path $test 'Second [Library]'
$main=Join-Path $steam 'steamapps'
$second=Join-Path $extra 'steamapps'
$index=Join-Path $main 'libraryfolders.vdf'
foreach($apps in $main,$second){[void][IO.Directory]::CreateDirectory($apps)}
function Confirm-LibraryRefusal([string]$Reason){
    try{$null=& .\src\SteamLibrary.ps1 -SteamRoots $steam}
    catch{if($_.Exception.Message -like $Reason){return};throw}
    throw "Expected refusal $Reason"
}
Confirm-LibraryRefusal '*not found*'
$line='        "path"   "'+$extra.Replace('\','\\')+'"'
[IO.File]::WriteAllLines($index,[string[]]@('"libraryfolders"','{',$line,$line,' "path" "relative"',' "path" "\\\\server\\unavailable"','}'))
[IO.File]::WriteAllText("$second\appmanifest_3156770.acf",'fixture')
if((& .\src\SteamLibrary.ps1 -SteamRoots @($steam,$steam)) -ne $second){throw 'Secondary library not found'}
[IO.File]::WriteAllText("$main\appmanifest_3156770.acf",'fixture')
Confirm-LibraryRefusal '*multiple*'
if((& .\src\SteamLibrary.ps1 -SteamApps $second -SteamRoots $steam) -ne $second){throw 'Explicit library ignored'}
if((& .\src\SteamLibrary.ps1 -SteamRoots $extra) -ne $second){throw 'Default library not found'}
'PASS - local Steam library selection, secondary path, missing and duplicate installations, manual choice'
