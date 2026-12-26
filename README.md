# Witchfire multiplayer mod

An unofficial two-player co-op experiment for the Steam version of Witchfire on Windows x64. One player hosts a Village expedition through Unreal's native networking. A friends-only Steam lobby connects the players.

**This repository contains source code.** The test targets Steam build `24222647` (game `0.9.6.74203`). Each player needs their own compatible installation and Steam account.

## Current scope

Two players can enter Village, move independently and fight the same enemies. The launcher creates separate co-op characters and uses disposable copies for each expedition. Progress is discarded when the visit ends. Extraction, campaign progression and reconnects are unfinished.

- Hold **H** within two metres of a downed teammate for four seconds to revive them at 35% health.
- Each player collects a separate copy of supported loose ammo. The guest presses **E** near the **AMMO** marker.
- Selected Village quest starts are shared. Dialogue, quest rewards and independent manifestation choices still need work.

The latest rescue, pickup and quest changes have been tested with automated input on two local game instances. A continuous 20-minute two-person session remains a playtest goal.

## Build from source

Use a Git checkout on Windows x64 with Git for Windows and PowerShell 7.6. Create a `downloads` directory at the repository root and place both official archives there unopened.

- [UE4SS v4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) — `UE4SS_v4.0.0.zip`
- [.NET Runtime 10.0.16 for Windows x64](https://dotnet.microsoft.com/en-us/download/dotnet/10.0) — `dotnet-runtime-10.0.16-win-x64.zip`

Run the following commands from the repository root in PowerShell. These checks use loopback connections and synthetic test data. They do not start Witchfire.

```powershell
pwsh -NoProfile -File ./tests/NativeLink.ps1
pwsh -NoProfile -File ./tests/NativeFaults.ps1
pwsh -NoProfile -File ./pack-village.ps1 -VerifyOnly
```

The builder verifies both archives, compiles the launcher, checks character isolation and tests recovery. It prints a clean test folder under `work`. Use the generated `Play.cmd` in that folder. The file under `launcher` is a build input.

## Play and recover

Read [the Village playtest guide](VILLAGE.md) before launching. Use matching builds on both PCs. Close Witchfire first and keep the launcher open during play. The launcher temporarily stages UE4SS and verifies cleanup. Use **Q** to stop. If interrupted, close the game and use **R** in the same launcher folder before starting solo play.

Keep saves, backups, test logs, lobby codes and account data private. Game assets and third-party runtimes are not included in the repository.
