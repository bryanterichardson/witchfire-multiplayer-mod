# Witchfire multiplayer mod

An unofficial two-player co-op experiment for the Steam version of Witchfire on Windows x64. One player hosts through Unreal's native networking. A friends-only Steam lobby connects the players.

**Source version 0.5.0** targets Steam build `24222647` (game `0.9.6.74203`). Each player needs their own compatible installation and Steam account. Use identical builds made from the same checkout.

## Current scope

- Meet in the Hermitorium, choose separate co-op characters and take the host’s expedition portal to Outskirts. Leave both launchers open during automatic restarts.
- Fight the same enemies, share supported kill rewards and collect ammo separately. Hold **H** within two metres of a downed teammate for four seconds to revive them at 35% health.
- Keep the starting Medium hand cannon in slot one and the demonic slot empty. Slot two supports an owned common Light or Heavy hand cannon, Medium Shotgun or Heavy Auto Rifle.
- Research and claim your own projects at home. Equip a newly unlocked weapon separately. The launcher's **C** check shows research progress, supported unlocks and equipped weapons.
- Either player can absorb an ordinary red manifestation. Each player can use **F6** to make an independent Arcana choice.
- A confirmed return saves personal progress. A team wipe takes the party home with the previous characters. The launcher checks the temporary loader and solo files during cleanup.

## What has been tested

Two automated local game instances carried separate research projects through Outskirts and returned with different weapons on the next departure. The tests accelerated research time. Both weapon combinations passed firing, reloading, switching and extraction with the players in both roles.

With a weighted test pool, the guest selected Health Boost in the native menu. Both games measured an increase from 85 to 102 maximum health for the guest alone. Scripted guest choices also raised base stamina from 89 to 106.8. More Stamina still needs a native menu check. Other guest effects can appear active without affecting combat.

Open goals include a continuous 20-minute co-op fight with two friends on separate PCs, natural research pacing, independent starting classes, shared quest progress and rejoining after a game closes.

## Build from source

Use a Git checkout on Windows x64 with Git for Windows and PowerShell 7.6. Create a `downloads` directory at the repository root and place both official archives there unopened.

- [UE4SS v4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) — `UE4SS_v4.0.0.zip`
- [.NET Runtime 10.0.16 for Windows x64](https://dotnet.microsoft.com/en-us/download/dotnet/10.0) — `dotnet-runtime-10.0.16-win-x64.zip`

Run the following commands from the repository root in PowerShell. These checks use loopback connections and synthetic test data. They do not start Witchfire.

```powershell
pwsh -NoProfile -File ./tests/NativeLink.ps1
pwsh -NoProfile -File ./tests/NativeFaults.ps1
pwsh -NoProfile -File ./tests/CheckCampaignLink.ps1
pwsh -NoProfile -File ./pack-village.ps1 -VerifyOnly
```

The builder verifies both archives, compiles the launcher, checks character isolation and tests recovery. It prints a clean test folder under `work`. Use the generated `Play.cmd` in that folder. The file under `launcher` is a build input.

## Play and recover

Read [the co-op playtest guide](VILLAGE.md) before launching. Use matching builds on both PCs. To import a prior co-op roster, choose **I** in a fresh folder before hosting, joining or visiting home. Each person imports their own characters. Close Witchfire first and keep the launcher open during play. The launcher temporarily stages UE4SS and verifies cleanup. Use **Q** to stop. If interrupted, close the game and use **R** in the same launcher folder before starting solo play.

Keep saves, backups, test logs, lobby codes and account data private. Game assets and third-party runtimes are not included in the repository.
