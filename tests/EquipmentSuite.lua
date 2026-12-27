-- Run with a standalone Lua interpreter from the project directory.
-- Fixtures use local tables in place of Unreal actors and sockets.
for _,name in ipairs({
    "EquipmentCues","EquipmentReplica","RapidSwitch","WeaponAudio",
    "WeaponSelection","EquipmentScope","DrawGuard","PersonalAmmo","ArcanaRows"
}) do
    dofile("tests/"..name..".lua")
end
