# Witchfire co-op • v0.5.0 private progression test

**Start here** • Both players extract the same ZIP into separate, empty local folders. Keep each folder outside Witchfire and cloud sync. Open Steam and leave Witchfire closed. Double-click **Play.cmd**. Do not install anything from the ZIP or unpack the loader under `downloads`.

You need two Steam friends with separate accounts, their own copies of Witchfire on Steam build **24222647**, and 64-bit Windows. The launcher includes the [.NET runtime](https://dotnet.microsoft.com/en-us/download/dotnet/10.0) and [UE4SS 4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) with their license files. This private build is unsigned. It needs no PowerShell install, policy changes or port forwarding. If an error names `Native.ps1`, check that you opened the new folder. Keep the exact message if Windows blocks the launcher.

**Returning from v0.2.1, v0.3.0 or v0.4.0?** Each of you can keep your own progress. Finish any recovery in your old folder and close the old launcher. In the new launcher, choose **I** before hosting, joining or using B. Drag your own old `Play.cmd` into the window or paste its folder path. Check the preview, then press **Y** to copy or Enter to cancel. Use **C** to check your selected character. Skip I to start fresh.

This copies each occupied co-op slot's current save and keeps the active slot selected. Your old folder stays intact. Future progress stays in whichever folder you use. You cannot merge characters or overwrite a roster. If a new folder already has characters, keep it and extract another fresh copy. Never use your solo saves or your friend's folder.

## Meet in the Hermitorium

1. The host enters **H** and gives the private code to the friend. The friend enters **J** and types the code within five minutes.
2. Compare the last digits of your Steam IDs. Each player should see the other person's digits. Both press **Y** if they match. Use **Q** to cancel.
3. Leave both launchers open. Wait for **PLAY** on both PCs. You should be standing together at home in the Hermitorium. Move apart before using a station. If you opened a pause menu, choose **Resume**. If the title screen reappears while joining, wait for automatic recovery. If the launcher reports a failed join, let cleanup finish and use a new code.

## Your weapons

You can start with just the original hand cannon. This build does not give either player free gear. Once your character owns a supported second weapon, equip it in slot two. Keep the starter in slot one and the demonic slot empty.

| Slot | Supported equipment |
| --- | --- |
| 1 | The starting Medium hand cannon |
| 2 | Empty or one common Light hand cannon, Heavy hand cannon, Medium Shotgun or Heavy Auto Rifle |
| 3 | Empty |

Use your usual weapon keys. The local tests used **2** and **1**. Let the draw finish before firing. The guest may briefly wait for the server on the first draw. Try a shot, a reload, melee and sights with each gun. Check that your teammate sees the switch.

**C** shows the saved pair. If CHECK WEAPONS appears, check all three slots before starting the portal. **F4** at home previews each saved character’s second gun. To change your equipped pair before a session, use **B**, equip gear you own, close the inventory, then hold **F7**. Check the saved loadout. A discard or interrupted save keeps your previous choice. Try native inventory changes together only as a separate test. Close menus before the host starts the trip.

## Personal research

1. If the research station is available, each of you can start a different weapon project. Leave your second slots empty for this test. Close both menus before leaving.
2. After returning, check your progress at the station. Claim your own completed project to unlock the weapon.
3. Open your inventory. Equip the new weapon in slot two and keep the starter in slot one. Finish the next portal departure before quitting so the game can save your selection.

Use **C** in the launcher to check saved research time, unlocked weapons and your equipped pair. If a change is missing, keep the launcher message and note what each player researched, claimed or equipped. Do not copy a teammate’s profile.

## Your first trip

1. **Host** • Open the expedition portal and choose **Outskirts**. Follow the game's Start and Continue prompts. Back cancels browsing. The final in-game confirmation takes both players.
2. **Friend** • Finish any purchase and close your menu. You don’t need to visit the portal or approve the trip.
3. **Both** • Witchfire closes and restarts automatically on each map change. Keep the launchers open. Wait for **PLAY** again. Your party stays together without a new code.
4. **Both** • Explore Outskirts. To come home, find the return passage. The host faces it from normal interaction distance. The friend stands within four metres. When the co-op prompt appears, the host presses **F7** and then the friend confirms with **F7**. Stay there until both games confirm. Avoid using the solo travel prompt.
5. Wait for **PLAY** in the Hermitorium. Check your own balances and use the portal again. An Outskirts return does not count as an expedition victory. On later expeditions stand together in the same safe, open portal zone for the return vote.

**If both fall**, the launchers reload the last saved characters at home. Unbanked rewards are lost. A closed game, lost party or manual quit ends the session.

## Characters and shared progress

- You each have three personal co-op character slots. Leave the default selected on the first trip or press **F4** at home to preview another. The chosen slot loads at departure. Purchases belong to the character currently standing at home. This build skips the introduction and starts each slot as Forsaken. The F4 preview shows the last saved selection.
- **Ascension** • When you have enough Witchfire, try different stat purchases at home. Complete your choices and close the menu before leaving. Depart together to save. Check the cost and the purchased stat on your next map. The automated test bought Flesh for the host and Mind for the guest. Using the menus together needs a human check.
- **Island chart** • The host can collect it normally. If the guest gets there first, wait for **TAKE ISLAND CHART** and press **E**. Look for **ISLAND CHART SHARED** on both screens. The host can now select Island of the Damned. Stay on your current characters and depart to save the unlock.
- **Notes** • As a guest, press **E** at the named prompt for the shooting range, workshop or sanctuary note. **NOTE SHARED** confirms both inventory copies. Check whether the text opens in your inventory. Only the shooting range pickup was exercised in both games. **TEAMMATE FOUND** only reports a pickup. It does not grant you the item. Other quest items, equipment, gold and recipes do not use this note-sharing rule.
- **Kill rewards** are shared automatically. Each player gets the full confirmed amount. You collect your own loose ammo, gold and Arcana tokens. The host uses the usual interaction. The friend can press **E** within two metres of a labelled drop. One standard drop can refill both of your equipped weapons. Your partner still has to collect their copy.
- **Red manifestations** • The host can absorb one normally. The friend can press **E** beside **ABSORB FOR BOTH**. Each can press **F6** when safe to choose their own ability. The guest can test **Health Boost** and **More Stamina**. Check the maximum before and after choosing. Other abilities can still appear active without working in combat. Treat Arcana, ammunition, tokens and story changes as temporary.

## Combat and recovery

The white arrow marks you and the cyan diamond marks your friend. If one player falls, the other moves within two metres and holds **H** for four seconds. The rescued player returns at 35% health. Taking damage, moving away, releasing the key or pausing interrupts the rescue.

If **CONNECTION INTERRUPTED** appears, keep both games and launchers open. The guest's game may slow while waiting. The host's world continues. If the connection recovers, normal speed should return. If a game or party closes, wait for cleanup, then use a new code from the same folders.

| Launcher key | Use |
| --- | --- |
| **Q** | Switch to the launcher to stop. Wait for loader removal and solo-file verification before starting Witchfire normally. At the menu enter Q to quit. |
| **I** | Copy your own co-op characters into an empty launcher folder. Available before the first character is created. |
| **C** | Compare version and client ID. Check your co-op character's level, equipped weapons, research, currencies and expedition returns. |
| **B** | Visit your co-op character at home alone. Stay in the Hermitorium. Hold F7 in the game to save and close or press and release F8 to discard. |
| **R** | Recover after an interruption. Close Witchfire first and use the same launcher folder. On a mismatch, leave the installation and saves alone and keep the error message. |

Your characters live inside each extracted folder. Keep the previous folder intact. Use **I** in a fresh extraction if you want to carry over your progress. Keep v0.1.0 separately if you want its direct Island or Village commands. Never swap profiles or copy a solo save into the mod folder.

## What to tell us

Check that you can return home together and depart again. Try a 20-minute fight, including melee, aiming, a revive, both copies of a drop and a red crystal. Compare sounds, hit feedback, portal markers, selected abilities and the first story interaction you find. If a gun vanishes, note which slot you chose, whether you had just switched, and what your partner saw. If a vote fails, record who used which key and where each player stood. Stop on a crash, conflicting outcomes or stuck controls. Note local time, role, action and both client IDs. Keep account details, `work`, `profiles` and raw logs private.
