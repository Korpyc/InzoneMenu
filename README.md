# InzoneMenu

Check the battery level of your first-generation Sony INZONE H7 or H9 from the macOS menu bar. InzoneMenu can also switch audio to your headset when you turn it on and back to your speakers when you turn it off.

**[Download InzoneMenu 1.0](https://github.com/Korpyc/InzoneMenu/releases/download/v1.0/InzoneMenu-1.0-universal.zip)** · macOS 14 or later · Apple Silicon and Intel · No Xcode required

The app interface is in Ukrainian. InzoneMenu is an independent project with no affiliation with Sony.

## Install

1. Unzip the download and drag **InzoneMenu.app** to **Applications**.
2. Set the switch on your first-generation USB receiver (`054c:0e53`) to **PC** and connect it to your Mac. Quit any other tools that poll the receiver.
3. Open **InzoneMenu**. Click the headphones icon in the menu bar to see the battery level, charging status, firmware version and auto power-off timer.

The app is ad hoc signed and has no Apple Developer ID signature or notarization. If macOS blocks the first launch because it cannot verify the developer, follow [Apple’s instructions](https://support.apple.com/en-us/102445). Only open the app if you trust the download. The [release notes](https://github.com/Korpyc/InzoneMenu/releases/tag/v1.0) include the ZIP file’s SHA-256 checksum.

## Audio switching

Automatic switching uses the exact output names in [Route.swift](Sources/Route.swift).

- When the headset connects, the app switches from `MAG 341C OLED` or `MacBook Pro Speakers` to `INZONE H9 / INZONE H7 - Game`.
- After two consecutive missed replies, the app switches from Game back to the MSI monitor, or to MacBook Pro Speakers if the monitor is unavailable. **Losing the wireless connection can send audio to your speakers.**
- Bluetooth, INZONE Chat and other outputs stay under macOS control. A manual selection lasts until the next headset connection change. Alerts follow the main output if both previously used the same device. The microphone stays unchanged.

If your display model or device names differ, you can still use battery monitoring and select your output manually in macOS. To customize automatic switching, edit the output names before building from source.

## Monitor volume

Headset features work without BetterDisplay. For MSI volume controls, install BetterDisplay in `/Applications`. The menu uses its command-line interface to keep the displayed level in sync with the monitor’s DDC volume.

For 1% volume steps on the MSI, open **Keyboard → Native Audio Key Settings** in BetterDisplay. Select **Current audio device matches a controllable display’s name** and enable **Make fine scale default for volume keys**. Under **Configure Steps**, set the total, standard and fine values to **100 / 6 / 1**. This shared scale also sets the standard brightness step to 6%.

## Receiver and power management

InzoneMenu uses IOKit to detect the receiver and Core Audio to switch outputs. It requires no virtual audio driver, SwiftBar, Python or SwitchAudioSource. See the [INZONE protocol documentation](https://github.com/jpcarranza94/inzone-h9-mac/blob/main/docs/protocol.md) for the message format.

The app checks for a headset response every 0.55 seconds while connected and every 1.5 seconds while the headset is off. It stops polling when the receiver is unplugged or the Mac goes to sleep, discards pending results and checks for the receiver again on wake. It writes the auto power-off setting only when you choose a value from the menu.

## Build from source

Install Xcode and run these commands from the repository root.

```sh
./build.sh
open -R "$(cat build/staged)"
```

Finder will reveal the locally signed app. Drag it to **Applications** and open it.

## Start at login (optional)

Install the app in `/Applications` and quit it from the menu bar. From the repository root, run these commands once.

```sh
mkdir -p ~/Library/LaunchAgents
cp local.inzone.menu.plist ~/Library/LaunchAgents/
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/local.inzone.menu.plist
```

To disable automatic startup, run the following command and move `~/Library/LaunchAgents/local.inzone.menu.plist` to the Trash. To uninstall the app, also move InzoneMenu.app from Applications to the Trash.

```sh
launchctl bootout "gui/$(id -u)" ~/Library/LaunchAgents/local.inzone.menu.plist
```

## Tests and diagnostics

Run `./Tests/run.sh` in a graphical macOS session. The tests cover the build, routing decisions, battery indicator, polling suspension and wake handling. No headset is required.

To check a physical receiver, quit the app, connect the receiver and run `/Applications/InzoneMenu.app/Contents/MacOS/InzoneMenu --probe`. The output includes headset status and audio device names. Check for personal information before sharing it.
