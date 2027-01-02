<div align="center">

<img src="docs/icon.png" width="128" alt="VIceMac icon">

# VIceMac

**A native Mac launcher for playing your own copy of GTA VI through [WinMac](https://github.com/sahib453/WinMac).**

Choose your game folder. VIceMac installs what's missing, keeps it up to date and gives you real settings.

<a href="https://github.com/eduard-lt/VIceMac/releases/latest/download/VIceMac.zip"><img src="docs/download.svg" height="52" alt="Download for Mac"></a>
&nbsp;
<a href="https://ko-fi.com/eduardolteanu"><img src="docs/coffee.svg" height="52" alt="Buy me a coffee"></a>

Free. Apple silicon, macOS 15 or later. [All releases](https://github.com/eduard-lt/VIceMac/releases)

<img src="docs/picture.png" width="860" alt="The Picture page, with profiles, console version and lighting">

</div>

> [!IMPORTANT]
> You need your own copy of the game. VIceMac contains no game files and doesn't help you get them.

## What it does

**Sets everything up.** Rosetta 2, WinMac and its engine are installed for you. When a new WinMac comes out, VIceMac shows what changed, backs up your saves and updates it when you click. It also tells you when there's a new VIceMac.

**Makes the picture yours.** Switch between Balanced, Smooth, Best looking and On battery, or save your own profile. Choose Series S or Series X graphics or the PS5 Pro look, resolution, sharpness, ray tracing, FSR 4, frame generation, HDR and a frame rate limit. On M5 Macs, frame generation can hold a steady 60, 80 or 120, and a calmer picture for driving is one switch away. A drawing to scale shows how much of your screen the game really draws. If something you chose in the game’s own F10 menu wins over a setting, VIceMac says so.

**Uses what’s new in WinMac.** Anti-lag makes the controller and keys react sooner. On macOS 27 you can play without Rosetta 2, through Native ARM64 Wine on the Setup page. AMD Redstone can make the extra frames in place of Apple’s MetalFX. All of this needs WinMac 0.1.23.

**Changes the world while you play.** Pick the weather, the time of day or a colour look on the Enhanced page, and the running game follows within a second. You can also play in first person, bring the rain back and choose how busy the streets are.

**Lets you play your way.** Change every key and mouse button, bring in a `bindings.ini` from VODKA, and choose which controller buttons the game shows. Play with a Switch 2 Pro Controller, which macOS doesn't support by itself.

**Measures the speed.** The Benchmark page has the game play the same route by itself and gives you the average frame rate, the 1% low, the slowest five seconds, the GPU time and a graph. Every run stays in a history, so you can compare any two, see which settings were different, and save the settings of a good one as a profile. It uses WinMac's own benchmark and a copy of your saves.

**Remembers how it ran.** The History page shows the frame rate and chip temperature of your last 50 play sessions, and tells you when the Mac slowed down to cool off. It reads the game's own log after you quit, so it costs next to nothing while you play.

**Looks after your saves.** They are backed up before every start, and you can go back to any backup. Saves from VODKA can be imported.

**Starts fresh when you want.** WinMac leaves the prepared graphics of older versions behind. Clean Up on the Setup page removes those, or all of them if the game got slower after an update. Your saves, settings and mods stay.

**Makes room for the game.** If other apps hold a lot of memory, the Play page names them and lets you quit them.

**Explains crashes.** If the game closes with an error, VIceMac reads the log and suggests fixes to try, many of them one click away.

**Lets you try another port.** Choose Florida Driving Sim at the top left. VIceMac installs it, keeps it up to date, backs up its saves and opens it. If you already play with WinMac, its first setup is mostly filled in for you. Its own app prepares the graphics, starts the game and has its own picture settings. It needs macOS 26 or newer.

**Runs your own WinMac.** If you work on a fork, set it up, add its folder under WinMac version on the Setup page and switch between it and the official one. They share your saves, so VIceMac backs them up before a fork first runs. It never updates a folder you added or changes its code.

**Goes deeper if you want.** Add `.asi`, `.dll` and Lua mods, or search every switch WinMac offers, each with an explanation. Gyro aiming is there to try too, as an experiment.

<table>
  <tr>
    <td width="50%"><img src="docs/setup.png" alt="The Setup page, showing what is installed and the storage used"></td>
    <td width="50%"><img src="docs/keyboard.png" alt="The Keyboard page, with mouse and driving options"></td>
  </tr>
  <tr>
    <td align="center">Setup and storage</td>
    <td align="center">Keyboard and mouse</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/crash.png" alt="The crash window, with fixes to try"></td>
    <td width="50%"><img src="docs/advanced.png" alt="The Advanced page, with searchable switches"></td>
  </tr>
  <tr>
    <td align="center">Crash help</td>
    <td align="center">Advanced switches</td>
  </tr>
</table>

## Install

1. [Download VIceMac.zip](https://github.com/eduard-lt/VIceMac/releases/latest/download/VIceMac.zip), open it and drag VIceMac to Applications.
2. Open VIceMac. macOS blocks it the first time, because the app isn't notarized by Apple. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Choose your game folder. VIceMac installs the rest.

Setup asks you for one file, because only Apple may hand it out: the [Game Porting Toolkit](https://developer.apple.com/games/game-porting-toolkit/), free with any Apple Account. Leave it in Downloads and setup carries on by itself. Updates reuse it, so you only download it once.

If you'd rather not open a downloaded app, [build it yourself](#build-it-yourself). It takes one command.

## What you need

- A Mac with Apple silicon and macOS 15 or later
- 16 GB of memory. On these Macs VIceMac turns on WinMac’s 16 GB settings by itself. Series X graphics are best with more than 24 GB
- About 4 GB for the engine, plus room for graphics files that grow as you play
- Your own copy of the game

## Questions

**How well does it run?**
That depends on your Mac and settings. WinMac does the heavy lifting and is still in development, so expect rough edges. Start with Balanced, then try Smooth if you want more speed. Ray tracing starts off on M1 to M4 and on Macs with 16 GB, because it costs many frames there. You can turn it on under Picture.

**Why does the first start take so long?**
WinMac prepares the game's graphics for your Mac. It happens again after some picture changes and updates. **Prepare All** on the Setup page makes everything ahead of time, so the game stutters less in new places. It needs WinMac 0.1.22. **Prepare Recent** only makes what you met in earlier sessions.

**Does it change my game files?**
No. It reads them and leaves them where they are.

**Something is broken. Where do I report it?**
Problems with the launcher belong in [VIceMac's issues](https://github.com/eduard-lt/VIceMac/issues). Problems inside the game usually belong in [WinMac's](https://github.com/sahib453/WinMac/issues). **Copy Report** on the Setup page collects the details. Read it before you post it.

## Support

VIceMac is free and made in my spare time. If it got you into Leonida, you can [buy me a coffee](https://ko-fi.com/eduardolteanu). That supports this launcher. The part that makes the game run is [WinMac](https://github.com/sahib453/WinMac), so give them a star too.

## Build it yourself

You need Apple's command line tools (`xcode-select --install`).

```bash
bash build.sh
```

This puts VIceMac in Applications. `bash tests/check.sh` runs the checks, and `bash release.sh` makes the zip for a release.

<details>
<summary>Where things are in the code</summary>

- `Sources/Installer.swift`: setup and updates, done by WinMac's own scripts
- `Sources/Folders.swift`: other WinMac folders, such as a fork
- `Sources/Model.swift`: settings, starting the game, reading its log, saves and backups
- `Sources/Profiles.swift`, `Crash.swift`, `Storage.swift`: profiles, crash help, and the check of the game's files
- `Sources/Keys.swift`, `Knobs.swift`, `Mods.swift`, `SaveImport.swift`, `Pad.swift`: keys, advanced switches, mods, save import and controllers
- `Sources/Screen.swift`, `Menu.swift`, `Neighbours.swift`: picture sizes and the HDR tip, choices from the F10 menu, and other apps’ memory
- `Sources/World.swift`: the live weather, time and colours, and the small Lua mod behind them
- `Sources/Benchmark.swift`: runs WinMac's benchmark script and reads its results
- `Sources/Florida.swift`, `FloridaPages.swift`: Florida Driving Sim, the other port
- `Sources/App.swift`, `Panels.swift` and the `*Page.swift` files: the window and its pages

`tests/check.sh install` and `tests/check.sh update` run the real download, in the folders that `VICEMAC_WINMAC` and `VICEMAC_SUPPORT` name.

</details>

VIceMac is under the [MIT licence](LICENSE). WinMac and [Florida Driving Sim](https://codeberg.org/RobinWithoutBatman/florida-driving-sim) have their own. The live weather, time and colours run on [ViceHook](https://github.com/0x000NULL/vicehook) (MIT), which VIceMac downloads when you set them up. Switch 2 Pro Controller support builds on what [Switch 2 Mac](https://github.com/vizzerx/switch-2-mac) and [SDL](https://github.com/libsdl-org/SDL) found out ([notices](LICENSE-THIRD-PARTY)).

---

<sub>VIceMac is an unofficial fan project. It isn't affiliated with or endorsed by Rockstar Games, Take-Two Interactive, Microsoft, Apple or WinMac. Grand Theft Auto is a trademark of Take-Two Interactive.</sub>
