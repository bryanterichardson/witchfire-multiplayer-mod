#requires -Version 7.6
# Run table-based Lua fixtures inside a rehearsal on PCs without a
# standalone Lua. Give each test a fresh environment. No engine objects,
# dynamic code loader, filesystem, real module registry or network.
$ErrorActionPreference='Stop'
$project=Split-Path -Parent $PSScriptRoot
$files=@('src/NativeCues','src/NativeInventory','src/NativeWeapons','src/NativeEquipment','src/NativeAudio','src/NativeAmmo','src/NativeHome','src/NativeArcana')
$cases=@('EquipmentCues','EquipmentReplica','RapidSwitch','WeaponAudio','WeaponSelection','EquipmentScope','DrawGuard','PersonalAmmo','HomeControls','ArcanaRows')
$defs=foreach($name in $files+@($cases | ForEach-Object {"tests/$_"})){
    $file=Join-Path $project "$name.lua"
    [WitchfireCoop.Guard]::Direct($file)
    "scripts['$name.lua']=function(_ENV)"
    [IO.File]::ReadAllText($file)
    'end'
}
$names=($cases | ForEach-Object {"'$_'"}) -join ','
@"
do
if role=="host" then
    local scripts={}
    $($defs -join [Environment]::NewLine)
    for _,test in ipairs({$names}) do
        local env={io={},package={loaded={}},assert=assert,tonumber=tonumber,tostring=tostring,
            pcall=pcall,error=error,select=select,type=type,next=next,ipairs=ipairs,pairs=pairs,
            setmetatable=setmetatable,math=math,table=table,string=string,print=function() end}
        env.dofile=function(key) return assert(scripts[key],key)(env) end
        env.require=function(key) return assert(env.package.loaded[key],key) end
        local ok,err=pcall(env.dofile,"tests/"..test..".lua")
        log("script test "..test.." "..(ok and "PASS" or tostring(err)))
    end
end
end
"@
