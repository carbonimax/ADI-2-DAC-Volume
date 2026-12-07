# ADI-2 Volume

A macOS menu bar app for the RME ADI-2 DAC fs. When the DAC is the default sound output, the keyboard volume keys set the volume of the DAC itself, over USB MIDI.

## Features

- **Volume keys**: 1 dB per press, 0.5 dB while the key repeats, on the DAC's active output (Line Out, Phones or IEM).
- **Mute key**: mutes or unmutes the active output. A volume key pressed while muted unmutes first.
- **Feedback sound**: like macOS, the volume sound plays when a volume key is released if "Play feedback when volume is changed" is on in System Settings > Sound. Hold Shift to do the opposite.
- **Menu bar**: volume of the active output in dB, or "Muted".
- **Output selection**: Line Out, Phones or IEM. Outputs with nothing plugged in are greyed out.
- **Parametric EQ**: Off, Manual or one of the DAC's 20 presets, shown with their names.
- **Loudness**: on or off.

Settings changed on the DAC or in ADI-2 Remote are read again each time the menu opens.

## Requirements

- Apple silicon Mac, macOS 14 or later.
- Xcode Command Line Tools (`xcode-select --install`).
- RME ADI-2 DAC fs connected over USB and selected as the default sound output.

Tested on the ADI-2 DAC fs only.

## Install

```bash
git clone https://github.com/carbonimax/ADI-2-DAC-Volume.git
cd ADI-2-DAC-Volume
./build.sh
mv "build/ADI-2 Volume.app" /Applications/
open "/Applications/ADI-2 Volume.app"
```

1. On first launch, allow the app in System Settings > Privacy & Security > Input Monitoring. The app notices the permission within 2 seconds.
2. To start the app at login, add it to the login items in System Settings > General.

`build.sh` first checks the protocol and the translations (`Tests/main.swift`), then builds and signs the app in `build/`.

### Code signing

macOS ties the Input Monitoring permission to the app's signature. With an ad hoc signature, the permission is lost on every build. To sign with your own identity:

```bash
SIGN_ID="<SHA-1 fingerprint or identity name>" ./build.sh
```

`security find-identity -v -p codesigning` lists the available identities. Without a valid identity, `build.sh` signs ad hoc.

## Output selection: DAC setting

The DAC only offers a toggle to the next plugged-in output. The app toggles until it reaches the output chosen in the menu.

On the DAC, in Device Mode, set **Mute Line** to **Toggle plugged**. "Toggle Ph/Line" also works, but then IEM cannot be reached while something is plugged into Phones. With any other setting, the outputs stay greyed out in the menu.

## Languages

The app follows the macOS language: English, French, German, Spanish or Japanese. The German, Spanish and Japanese translations have not yet been reviewed by native speakers: corrections are welcome.

To add a language:

1. Copy `Resources/en.lproj` to `Resources/<code>.lproj`, for example `it.lproj`.
2. Translate the right-hand side of each line in `Localizable.strings`. Keep `%@` and `%02X`.
3. Run `./build.sh`: it fails if a key or a format is missing.

Line Out, Phones, IEM and Loudness are the DAC's own labels and stay untranslated.

## How it works

- The app listens to the volume keys at the HID level, without blocking them. It therefore also works next to apps that capture these keys, such as Lunar.
- It talks to the DAC in SysEx over the DAC's USB MIDI port, following the protocol published by RME: [adi2remote_midi_protocol.zip](https://www.rme-audio.de/downloads/adi2remote_midi_protocol.zip).
- It never sends the commands that store or erase data in the DAC (setups, EQ presets, names).

| File | Role |
|---|---|
| `Sources/Protocol.swift` | SysEx message format |
| `Sources/main.swift` | Menu bar app |
| `Resources/*.lproj` | Translations |
| `Tests/main.swift` | Protocol check, with bytes recorded on the DAC, and translation check |
| `Icon/make-icon.swift` | Draws the icon |

App log:

```bash
/usr/bin/log show --last 10m --predicate 'subsystem == "com.millerbros.adi2volume"'
```

## Limitations

- Only the active output is controlled.
- A preset renamed in ADI-2 Remote keeps its old name in the menu until the DAC reconnects.
- A preset edited on the DAC (Temp state) has no menu entry, so nothing is checked.

## Disclaimer

Independent project, neither affiliated with nor endorsed by RME. RME and ADI-2 DAC are trademarks of their respective owners. The app changes settings on the DAC: use it at your own risk.

## License

[MIT](LICENSE)
