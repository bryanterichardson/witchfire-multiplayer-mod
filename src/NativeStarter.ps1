# Level-one co-op character for Steam build 24222647 only. Start at the
# home base with the default weapon. Read no existing saves or account data.
function New-VillageCharacter {
    $now=[datetime]::UtcNow.ToString('yyyy.MM.dd-HH.mm.ss',[cultureinfo]::InvariantCulture)
    $base='/Game/Gameplay/Inventory/Data'
    function New-StarterItem([int]$Id,[string]$Table,[string]$Name,[int]$Count=1){
        $leaf=$Table.Split('/')[-1]
        @{slotId=$Id;detailsId=$Id;itemCount=$Count;bStashed=$false;dateTimeAdded=$now
          sourceHandle="$base/$Table.$leaf|$Name"}
    }
    function New-StarterDetail([int]$Id,[string]$Table,[string]$Name){
        @{detailsId=$Id;tierQuestId=-1;sourceHandle="$base/ItemDetails/$Table.$Table|$Name"}
    }
    $gun='HandCannon.Medium.Common'
    $storage=@{
        SaveLoadItemDataContainers=@(
            New-StarterItem 1 'Abilities/MeleeItemsData' 'Ability.Melee.Punch.Common'
            New-StarterItem 2 'Weapons/HandCannonsItemData' $gun
            New-StarterItem 3 'ConsumableItemsData' 'Consumable.EmergencyAmmo.Standard'
            New-StarterItem 4 'CommonItemsData' 'Consumable.HealthPotion' 3
        )
        SaveLoadWeaponDataDetails=@(New-StarterDetail 2 'WeaponDataDetails' $gun)
        SaveLoadAbilityItemDataDetails=@(New-StarterDetail 1 'AbilityItemDataDetails' 'Ability.Melee.Punch')
        SaveLoadItemDataDetails=@(
            New-StarterDetail 3 'ConsumableItemsDataDetails' 'Consumable.EmergencyAmmo.Standard'
            New-StarterDetail 4 'ConsumableItemsDataDetails' 'HealthPotion'
        )
        SaveLoadEquippedSlotData=@(
            @{equipSlotTag='Type.Item.Weapon';equippedSlotIds=@(2,-1,-1)}
            foreach($type in 'Fetish','Ring','Relic','Ability.Spell.Light','Ability.Spell.Heavy'){
                @{equipSlotTag="Type.Item.$type";equippedSlotIds=@(-1)}
            }
            @{equipSlotTag='Type.Item.Ability.Melee';equippedSlotIds=@(1)}
            @{equipSlotTag='Type.Item.BoosterProphecy';equippedSlotIds=@(-1,-1,-1,-1,-1,-1,-1)}
        )
    }
    $progress=@{
        IntegerMaps=@{
            'Progression.Category.Default'=@{map=@{
                'Progression.Player.StartingClassSet'=1
                'Progression.Tutorial.IntroShown'=1
                'Progression.Prologue.Completed'=1
                'Progression.Base.ArrivalCutscenePlayed'=1
                'Progression.Run.SavedSeed.Village'=24461
            }}
            'Progression.Category.Unlocked.Items'=@{map=@{
                'Type.Item.Ability.Melee.Punch'=1
                'Type.Item.Weapon.HandCannon.Medium'=1
            }}
            'Progression.Category.Levels.Entered'=@{map=@{'Level.Base'=1;'Level.Prologue'=1}}
        }
        GameplayTagMaps=@{'Progression.Category.Default'=@{map=@{
            'Progression.Base.LastExpeditionLevel'=@{tagName='Level.Prologue'}
        }}}
    }
    @{
        GUID=[guid]::NewGuid().ToString('N').ToUpperInvariant()
        SaveVersion=34;OriginalSaveVersion=34
        GameVersion='0.9.6.74203';OriginalGameVersion='0.9.6.74203'
        GameTime=0;LastPlayedDate=$now;PlayerClass='Player.Class.Forsaken';PlayerLevel=1
        Save=@{
            Subsystems=@{Research=@{SaveLoadResearchedProjects=@{'Research.Weapon.HandCannon.Medium'=1}}}
            GameInstance=@{ProgressManager=$progress}
            PlayerController=@{ItemStorage=$storage}
            Player=@{
                SaveLoadSelectedMeselGiftIndex=-1
                RosaryComponent=@{SaveLoadActiveBeads=@('','','','','')}
                AbilitySystem=@{SaveLoadPropertyValues=@{
                    FleshLevel=0;MindLevel=0;BloodLevel=0;WitcheryLevel=0;ArsenalLevel=0;FaithLevel=0
                    LevelPoints=0;AvailableLevelPoints=0;GnosisLevel=0;GnosisLevelUpCounter=0
                }}
            }
        }
    }
}

# Empty stores only. Validate a fresh private slot before publishing its index.
# Never fall back to a solo save, another player's character or a previous run.
function Get-VillageStarter([string]$Store,[string]$Scratch){
    $current=Get-PartyRevision $Store
    if($current){[void](Assert-NativeStarter $current);return $current}
    $guard::Direct($Store)
    if((Test-Path -LiteralPath $Store) -and (Get-ChildItem -LiteralPath $Store -Force)){
        throw 'Co-op character files exist without a selection. Kept them untouched. Extract the release in a new folder.'
    }
    $guard::Direct($Scratch)
    if(Test-Path -LiteralPath $Scratch){throw 'Character preparation folder already exists.'}
    [void][IO.Directory]::CreateDirectory($Scratch)
    $slot=New-VillageCharacter
    $path=Join-Path $Scratch 'Slot_0.json'
    $guard::Direct($path)
    $stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
    try{
        $data=[Text.Encoding]::UTF8.GetBytes(($slot | ConvertTo-Json -Depth 24))
        $stream.Write($data,0,$data.Length)
    }finally{$stream.Dispose()}
    if((Assert-NativeStarter $Scratch) -cne $slot.GUID -or !(Save-PartySlots $Store $Scratch '')){
        throw 'Could not prepare your co-op character.'
    }
    $current=Get-PartyRevision $Store
    if((Assert-NativeStarter $current) -cne $slot.GUID){throw 'Co-op character selection changed.'}
    $current
}
