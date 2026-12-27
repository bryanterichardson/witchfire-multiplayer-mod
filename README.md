# Witchfire multiplayer mod

An unofficial two-player co-op experiment for the Steam version of Witchfire on Windows x64. One player hosts through Unreal's native networking. A friends-only Steam lobby connects the players.

**Source version 0.4.0** targets Steam build `24222647` (game `0.9.6.74203`). Each player needs their own compatible installation and Steam account. Use identical builds made from the same checkout.

## Current scope

- Meet at the Hermitorium, choose separate co-op character slots and use the host’s expedition portal. Outskirts is the first destination. Keep the launchers running across automatic restarts.
- Fight the same enemies, share supported kill rewards and collect separate ammo. Hold **H** within two metres of a downed teammate for four seconds to revive them at 35% health.
- Keep the starter Medium hand cannon in slot one. You can use a common Light or Heavy you own in slot two. Leave the demonic slot empty.
- Save personal progress on confirmed returns. A team wipe takes the party home with the previous characters. The launcher checks the temporary loader and solo files during cleanup.

Automated tests on two local instances covered travel, switching, reloads, damage, revives and extraction. A continuous 20-minute two-person fight on separate PCs remains a playtest goal. Guest Arcana choices can appear active without granting the benefit. Other open areas include research, additional equipment, remote audio and reconnecting after a game closes.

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

Read [the co-op playtest guide](VILLAGE.md) before launching. Use matching builds on both PCs. Close Witchfire first and keep the launcher open during play. The launcher temporarily stages UE4SS and verifies cleanup. Use **Q** to stop. If interrupted, close the game and use **R** in the same launcher folder before starting solo play.

Keep saves, backups, test logs, lobby codes and account data private. Game assets and third-party runtimes are not included in the repository.
