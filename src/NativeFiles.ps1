$code='Guard','Room','SteamApi','SteamParty','PartyRules','NativeLink','WindowWatch' | ForEach-Object {"src/$_.cs"}
$lua='NativePlay','NativePlayers','NativeInventory','NativeControls','NativeWeapons','NativePartner','NativeFeedback','NativeCues','NativePortal','NativeRadar','NativeImpact','NativeThreat','NativeStory','NativeAmmo','NativeRevive','NativeTravel','NativeSpawns','WindowPause','Marker','Prompt' |
    ForEach-Object {"src/$_.lua"}
$startup='Native.ps1','profiles.ps1','src/NativeFiles.ps1','src/NativeStage.ps1','src/NativeStarter.ps1','src/SteamLibrary.ps1'
[pscustomobject]@{Compiler=$code; Scripts=$lua; Runtime=$startup+$code+$lua}
