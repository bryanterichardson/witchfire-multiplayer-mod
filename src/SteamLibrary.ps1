# Resolve only Witchfire's own local manifest. The launch guard still
# verifies the selected build and files before any deployment.
param([string]$SteamApps,[string[]]$SteamRoots)
$ErrorActionPreference='Stop'
if($SteamApps){return [IO.Path]::GetFullPath($SteamApps)}
if(!$PSBoundParameters.ContainsKey('SteamRoots')){
    $SteamRoots=@(
        Get-ItemPropertyValue -LiteralPath 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue
        Join-Path ${env:ProgramFiles(x86)} 'Steam'
    )
}
function Get-LocalSteamFolder([string]$Folder){
    if($Folder -notmatch '^[a-z]:[\\/]' -or $Folder -match '[\x00-\x1f*?"<>|]'){return}
    try{
        $full=[IO.Path]::GetFullPath($Folder)
        $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($full))
        if($drive.DriveType -in 'Fixed','Removable' -and $drive.IsReady){
            return [IO.Path]::Combine($full,'steamapps')
        }
    }catch{return}
}
$folders=@(foreach($root in $SteamRoots){
    $apps=Get-LocalSteamFolder $root
    if(!$apps){continue}
    $apps
    $index=[IO.Path]::Combine($apps,'libraryfolders.vdf')
    if(![IO.File]::Exists($index)){continue}
    foreach($line in [IO.File]::ReadLines($index)){
        if($line -match '^\s*"path"\s+"([^"]+)"\s*$'){
            Get-LocalSteamFolder ($Matches[1].Replace('\\','\'))
        }
    }
})
$found=@($folders | Sort-Object -Unique | Where-Object {
    [IO.File]::Exists([IO.Path]::Combine($_,'appmanifest_3156770.acf'))
})
if(!$found.Count){throw 'Witchfire was not found in a local Steam library. Check its installation or pass -SteamApps to play.ps1.'}
if($found.Count -gt 1){throw 'Found multiple Witchfire installations. Select the correct steamapps folder with -SteamApps in play.ps1.'}
$found[0]
