# Village • play with one Steam friend

**Updating from a previous test?** End the visit with **Q** in the original launcher. Wait for cleanup on both PCs. Keep the old folder for recovery.

**Both players** • Open Steam and leave Witchfire closed. Use **Extract All** on the same new ZIP on each PC. Choose an empty, writable local folder outside the game and cloud sync. Double-click **Play.cmd** there. Character setup is automatic.

The ZIP includes .NET and UE4SS. Keep the `runtime` folder in place and leave the ZIP in `downloads` unopened. No PowerShell installation or policy changes are needed. This private build is unsigned. If you see an error naming `Native.ps1`, check that you opened the new folder. If Windows blocks this build, keep the exact warning for troubleshooting.

1. **Host** types **H** and presses Enter. Tell your friend the private code.
2. **Friend** types **J**, presses Enter and enters that code within five minutes. Press Enter with an empty code to go back.
3. **Both** compare the last digits shown in the launcher. Your own digits should match what your friend sees for their partner. Press **Y** if they match or **Q** to cancel.
4. **Wait for PLAY** in both games. Witchfire opens, equips your character and enters Village automatically. If the game pauses, choose **Resume**. Once both players are ready, step apart and play.

Each PC creates its own level-one co-op character on first use. There is no tutorial or manual character setup. The launcher keeps your co-op character separate from solo saves. Each visit uses a disposable copy. **Progress from the visit is discarded.**

## Finding your teammate and ammo

On the radar, **▲** marks you and the **cyan diamond** marks your teammate. The PLAY message disappears after a few seconds.

Each player needs to collect their own ammo. The host uses the original drop. The guest sees **AMMO** near the closest supported loose drop. Walk within two metres and tap **E** when prompted. If you’re full, you can return while the drop lasts. The amount can differ by player. Red manifestations are separate and still under development.

## If one player goes down

The downed player watches their teammate. Move within **2 metres** and **hold H for 4 seconds**. Stay close and keep holding. Taking damage, pausing, releasing H or losing contact interrupts the rescue. When the bar reaches 100%, the player returns at **35% health**. If both fall, the visit ends and both launchers return to the menu.

## Stop or try again

Keep the launcher open. To stop, switch back to the launcher and press **Q**. Wait for Witchfire to close and for confirmation that the loader was removed and solo files verified unchanged. You can host or join again from the same menu. At the menu, type **Q** and press Enter to quit.

- **C** checks your installation and shows the client ID for troubleshooting. It is optional. If IDs differ, make sure you both extracted the same release.
- **R** recovers an interrupted session. Close Witchfire first and use the same launcher folder. Keep that folder until recovery succeeds. On a mismatch, leave the game and saves alone and keep the error message.
- Use your own Steam copies on build **24222647**, two online Steam accounts that are friends and 64-bit Windows. The [.NET runtime](https://dotnet.microsoft.com/en-us/download/dotnet/10.0) includes its license and third-party notices. The [UE4SS ZIP](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) includes its license. If the launcher detects another loader in the game folder, stop and leave it in place.

## What to try

Start a 20-minute timer when both games show **PLAY**. Walk in different directions, turn, aim, shoot and reload. Find a patrol and alternate shots at one enemy. Check that both see the same death.

Check the white arrow for yourself and the cyan diamond for your teammate. Jump, aim and turn so you can check each other's hands and barrel direction. Compare the starting arch. When the guest takes a hit, look for a red flash and brief health reading.

If one player falls, check the view over the helper's shoulder. Try to fire while down. Watch whether enemies keep attacking the fallen player. Tap H once, then hold it for the full rescue. Check that you can both walk and shoot again.

Find a loose ammo drop after each player has fired. Try collecting the guest copy first and the host copy second, then reverse the order at a different drop. If a Village object starts a story, compare the new quest on both screens. Record the object's name or location if one player misses it.

Stop on a team wipe, disconnect, stuck controls, conflicting outcomes or a crash. Note the time, role and action. Skip red manifestations for now. Separate ability choices, reconnects and extraction are outside this build. Keep `work`, `profiles`, account details and logs private. No port forwarding or firewall changes are required by the launcher.
