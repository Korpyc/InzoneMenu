# InzoneMenu

Check the battery level of your first-generation Sony INZONE H7 or H9 from the macOS menu bar. InzoneMenu can also switch audio to your headset when you turn it on and back to your preferred output when you turn it off.

**[Download InzoneMenu 1.8](https://github.com/Korpyc/InzoneMenu/releases/download/v1.8/InzoneMenu-1.8-universal.dmg)** · macOS 14 or later · Apple Silicon and Intel · No Xcode required

The menu and settings are available in English and Ukrainian. InzoneMenu is an independent project with no affiliation with Sony.

## Screenshots

| Menu | General settings | Headset settings |
| :---: | :---: | :---: |
| ![INZONE H9 menu with volume, Game/Chat balance and noise mode](docs/screenshots/menu.png) | ![Output, microphone and login preferences](docs/screenshots/general.png) | ![Sidetone, noise control and battery alerts](docs/screenshots/headset.png) |

Captured from the macOS interface with sample headset data.

## Install

1. Quit any running copy of InzoneMenu. Open the downloaded disk image, drag **InzoneMenu.app** to **Applications**, then eject the disk image.
2. Set the switch on your first-generation USB receiver (`054c:0e53`) to **PC** and connect it to your Mac. Quit any other tools that poll the receiver.
3. Open **InzoneMenu**. Click the headphones icon in the menu bar to check the connection, battery level, active output and auto power-off timer. Open **Settings…** for firmware and receiver details.

The app has no Apple Developer ID signature or notarization. Starting with 1.6, releases use a persistent self-signed certificate. If macOS blocks the first launch because it cannot verify the developer, follow [Apple’s instructions](https://support.apple.com/en-us/102445). Only open the app if you trust the download. The [release notes](https://github.com/Korpyc/InzoneMenu/releases/tag/v1.8) include the disk image’s SHA-256 checksum.

## Audio switching

In **Settings → General → Return audio to**, choose what happens when the headset stops responding.

- **Auto · Previous device** (default) saves the output active just before InzoneMenu switches to Game. If that device is unavailable, the app tries built-in audio.
- **System default** leaves the output choice to macOS on disconnect. A connected USB receiver can keep INZONE Game selected even while the headset is off.
- **A specific device** returns to that output when available. If it disappears, the app tries the previous device and then built-in audio. Your selection stays saved for future connections.

InzoneMenu identifies return devices by their Core Audio UID. It can switch from an external display, USB interface, Bluetooth headphones or built-in audio to INZONE Game. It leaves the INZONE Chat output alone. A manual switch away from Game takes precedence when the headset turns off. If the receiver itself is unplugged, macOS handles the output change.

After two missed replies, **audio can play through your speakers**, even during a wireless dropout. If no suitable device is available, InzoneMenu leaves the output unchanged. Alerts follow the main output if both previously used the same device.

## Microphone switching

**Settings → General → Automatically switch microphone for INZONE** switches the macOS default input to INZONE Chat when the headset connects. If InzoneMenu switched the input and Chat is still selected when the headset turns off, **Fallback microphone** controls what happens next.

- **Auto · Previous device** restores the previous microphone, then tries the built-in microphone if needed. This is the default.
- **System default** leaves the choice to macOS. Chat may remain selected while the USB receiver is connected.
- **A specific microphone** takes priority when available. If it disappears, InzoneMenu follows the Auto order and remembers your choice for future sessions.

A manual input change takes precedence. If no suitable microphone is available, InzoneMenu leaves the input unchanged.

The microphone setting initially follows your existing audio switching preference. You can then change either setting independently. Apps with their own microphone selection must use the system default to follow macOS. Raising the boom mutes the headset microphone without changing inputs. When the headset disconnects, a call using the system default may pick up sound from the restored microphone.

## Headset settings

A green dot on the headphones icon means the connected H9 or H7 microphone is unmuted. It updates even when the menu is closed. Hover over the icon to check the status. The dot reflects the physical microphone switch, regardless of whether an app is recording. InzoneMenu does not record audio. Open **Settings → Headset** to adjust sidetone (how much of your own voice you hear) or enable low battery notifications. Alerts are off by default. They fire when the reported charge reaches or drops below 20%, 10% and 5%. If the headset skips multiple thresholds, only the current level is announced.

On the H9, **Noise Control** shows the current mode in the menu. Choose a mode there or in **Settings → Headset**. Select **Ambient** to adjust the ambient sound level and Voice Focus. The **NC/AMB button** setting determines which modes the physical button cycles through. **At power on** sets the mode for the next time you turn on the headset. Auto LED Off is also available.

Sidetone and ambient sound level update as you drag. InzoneMenu checks changes in the background so you can keep adjusting the controls. H7 support is based on protocol data and has not been tested on hardware.

## Headset volume

With the headset connected, drag **Headset volume** above the Game/Chat slider. Dragging either slider applies changes directly to the headset. The menu displays the last levels from the current connection immediately and refreshes them over USB. The percentage reflects the hardware scale from 0 to 30. The menu reads the level back from the USB receiver and leaves macOS volume, mute and Game/Chat balance unchanged.

**Use volume keys for INZONE** routes volume up, down and mute to the headset only while it is connected and INZONE Game or Chat is the active output. InzoneMenu asks macOS to display its classic volume indicator and corrects the bar if the receiver reports a different level. The percentage remains in the menu. This uses the private OSDUIHelper service, which may change or be unavailable on some macOS versions. The system Sound settings still show the capabilities of the physical USB device. Hold a volume key to repeat. Rapid changes are combined while a USB command is in flight. If Settings shows **Accessibility…**, grant InzoneMenu Accessibility access in macOS, then reopen Settings. Disable the checkbox to return the keys to macOS. The app listens for system media events only.

## Game and chat balance

With the headset connected, open the menu to adjust the hardware mix between Game (−5) and Chat (+5). Double-click the slider to center it. The slider follows the headset buttons while the menu is open. Route game audio to INZONE Game and voice chat to INZONE Chat to use both channels.

## Receiver and power management

InzoneMenu uses IOKit to detect the receiver and Core Audio to switch outputs. It requires no virtual audio driver, SwiftBar, Python or SwitchAudioSource. See the [INZONE protocol documentation](https://github.com/jpcarranza94/inzone-h9-mac/blob/main/docs/protocol.md) for the message format.

The app checks for a headset response every 0.55 seconds while connected and every 1.5 seconds while the headset is off. With the menu and settings closed, unchanged battery reports skip menu bar redraws. Volume and balance commands still interrupt background status reads. It stops polling when the receiver is unplugged or the Mac goes to sleep, discards pending results and checks for the receiver again on wake. It writes the auto power-off setting only when you choose a value from the menu.

## Build from source

Install Xcode and run these commands from the repository root.

```sh
./build.sh
open -R "$(cat build/staged)"
```

Finder will reveal the locally signed app. Drag it to **Applications** and open it.

### Keeping Accessibility permissions across builds

On the signing Mac, `~/Library/Application Support/InzoneMenu/signing.sha1` contains the 40-character fingerprint of the code signing certificate in the login keychain. This file contains no private key. The build verifies the bundle ID and certificate on every architecture. A configured identity must be available or the build fails. Fresh development checkouts without a signing profile use ad hoc signing.

Keep the **same certificate and private key** for future builds. Back them up securely outside the repository. Switching from ad hoc signing may require removing the old InzoneMenu entry and adding the installed app once in System Settings → Privacy & Security → Accessibility. Users do not need to install or trust the certificate.

## Settings

Click the headphones icon and choose **Settings…** (Налаштування…). Changes apply immediately.

- **Language** — choose English, Українська or System Default. The default follows the first supported language in your macOS preferences and falls back to English.
- **Automatically switch audio for INZONE** — turn this off to keep battery monitoring while choosing the output yourself.
- **Return audio to** — choose the previous device, the system default or a specific output. See [Audio switching](#audio-switching) for fallback behavior.
- **Open at login** — start InzoneMenu when you sign in. Install the app in Applications first. If prompted, allow it in System Settings → General → Login Items.
- **Refresh** — check the USB receiver and reload the headset status manually. The app also refreshes automatically.

InzoneMenu uses the native macOS login item. Launching or updating the app preserves your choice. To check the current status, run `/Applications/InzoneMenu.app/Contents/MacOS/InzoneMenu --login-status`.

To uninstall, turn off **Open at login**, quit InzoneMenu and move the app to the Trash.

## Tests and diagnostics

Run `./Tests/run.sh` in a graphical macOS session. The tests cover the build, routing decisions, battery indicator, polling suspension and wake handling. No headset is required.

To check a physical receiver, quit the app, connect the receiver and run `/Applications/InzoneMenu.app/Contents/MacOS/InzoneMenu --probe`. The output includes headset status and audio device names. Check for personal information before sharing it.

## Updates

Starting with 1.4, InzoneMenu checks GitHub Releases once a day for a newer stable version. Only release metadata is requested during a check. Disable daily checks or check manually in Settings. In 1.5 or later, choose **Update to … and Restart** in the menu or Settings to download, verify, install and restart in one click. Version 1.4 still requires separate download and installation clicks. If installation fails, open the release page and install the DMG manually.

### Publishing a signed update

Run `./build.sh --universal` on the signing Mac and package the already signed app at the path in `build/staged`. Do not sign the app again with an ad hoc identity. Use a stable tag such as `v1.8` and name the universal disk image `InzoneMenu-1.8-universal.dmg`. Match the app’s short version to the tag without the leading v. Sign the final DMG with the project’s Ed25519 key using the [Sparkle signing tools](https://sparkle-project.org/documentation/publishing/). Run this on the release Mac with the existing key in the login Keychain.

```sh
sign_update --account local.inzone.menu -p InzoneMenu-1.8-universal.dmg
```

Paste the resulting Base64 signature in place of SIGNATURE on its own line in the GitHub release notes, then attach the unchanged DMG.

```html
<!-- InzoneMenu-Ed25519: SIGNATURE -->
```

Keep the private key backed up securely outside the repository. The public key is pinned in `Sources/Updates.swift`. This signature verifies the disk image independently of Apple Developer ID and notarization.

## License and credits

Copyright © 2026 Korpyc. InzoneMenu is available under the [MIT License](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md) for protocol references, credits and licensing details. Both files are included in the app bundle and the disk image.

InzoneMenu is independent of Sony Corporation. Sony and INZONE are trademarks of their respective owners.
