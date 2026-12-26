<div align="center">

<img src="images/icon.png" alt="MacBoard icon" width="140">

# MacBoard

### Play your MacBook trackpad as a velocity-sensitive MIDI keyboard in GarageBand. 

![Platform](https://img.shields.io/badge/macOS-11%2B-0f9da8?style=for-the-badge&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-AppKit-ff8c29?style=for-the-badge&logo=swift&logoColor=white)
![MIDI](https://img.shields.io/badge/MIDI-CoreMIDI-1f2933?style=for-the-badge)
![Status](https://img.shields.io/badge/status-early%20version-f2c94c?style=for-the-badge)
[![License: MIT](https://img.shields.io/badge/license-MIT-3fb950?style=for-the-badge)](LICENSE)

[![Install MacBoard](https://img.shields.io/badge/%E2%AC%87%20Install-MacBoard.dmg-0f9da8?style=for-the-badge)](https://github.com/PraveenRamR/MacBoard/releases/latest/download/MacBoard.dmg)

[**Features**](#-features) &nbsp;•&nbsp;
[**Install**](https://github.com/PraveenRamR/MacBoard/releases/latest/download/MacBoard.dmg) &nbsp;•&nbsp;
[**Install guide**](#-install) &nbsp;•&nbsp;
[**First use**](#-first-use) &nbsp;•&nbsp;
[**Controls**](#-controls) &nbsp;•&nbsp;
[**Troubleshooting**](#-troubleshooting) &nbsp;•&nbsp;
[**Report an issue**](https://github.com/PraveenRamR/MacBoard/issues/new)

<br>

<a href="media/macboard-promo.mp4"><img src="images/promo.gif" alt="Animated MacBoard promo: tapping, soft and hard hits, pitch bend, chord pads and aim then click" width="320"></a>

<a href="media/macboard-promo.mp4"><b>▶ Watch with sound</b></a>

<sub>Animated illustration with synthesised sound, not a screen recording.</sub>

</div>

<br>

![A finger taps the trackpad, MacBoard sends a MIDI note, GarageBand plays it](images/how-it-works.svg)

> [!NOTE]
> **Status: early version.** It has not yet been widely tested. It is built for the MacBook's built-in trackpad and needs macOS 11 or newer.

---

## ✨ Features

| | Feature | What you get |
|:---:|---|---|
| 🎚️ | **Velocity** | Softer and harder taps play quieter and louder notes, with three curves and calibration |
| 🖐️ | **On-screen trackpad** | Shows the keys, your fingers, and each note as you play it |
| 🎯 | **Tap to play, or aim, then click** (<kbd>P</kbd>) | Two ways to play. *New, little tested* |
| 🖥️ | **Full screen** (<kbd>F</kbd>) | The keyboard fills your display. *New, little tested* |
| 〰️ | **Pitch bend** | Slide one finger sideways |
| 🎹 | **Sustain and octaves** | <kbd>Space</kbd> to sustain, <kbd>Z</kbd> / <kbd>X</kbd> to shift octave |
| ↕️ | **Transpose** | <kbd>+</kbd> / <kbd>-</kbd> move everything by semitones, to match a singer |
| 🔒 | **Scale lock** | With a choice of root note |
| 🧩 | **Layouts** | One row, two rows, chord pads, or your own custom layout |
| 🌊 | **Vibrato / modulation** | Press down hard |
| 🔑 | **GarageBand key sync** | Experimental |

## 🧪 Logic Pro: expected to work, not tested yet

MacBoard sends standard MIDI, so Logic Pro should see it like any other keyboard. **Nobody has tested this yet.** Key sync (<kbd>G</kbd>) works with GarageBand only.

> [!IMPORTANT]
> **Testers wanted:** if you have Logic Pro, please try it and [open a GitHub issue](https://github.com/PraveenRamR/MacBoard/issues/new) with your Mac model, macOS and Logic Pro versions, and what worked or didn't. Reports that everything works are useful too.

## 🛡️ Is it safe? Why does macOS warn me?

macOS shows a warning because **MacBoard is not yet notarized by Apple**. Notarization is planned for later. Until then, Apple has not scanned this app, so you don't have to take our word for it: the full source code is in this repository and you can build it yourself.

What the code does:

- 👆 Reads finger positions from the trackpad, using Apple's private `MultitouchSupport` framework.
- 🎵 Sends notes to other apps through a virtual MIDI port.
- 🖱️ Holds the mouse pointer still while your fingers are on the trackpad and MacBoard is the active app.
- 🔍 If you turn on key sync (<kbd>G</kbd>), reads the text in GarageBand's windows through the Accessibility permission.
- 💾 Saves your calibration and custom layout on your Mac. If you press <kbd>D</kbd>, it writes `garageband-ax.txt` to your home folder.
- 🔔 Asks GitHub once a day whether a newer version is out, and when you press <kbd>⌘</kbd> <kbd>U</kbd>. If you click <b>Update</b>, it downloads the new version from GitHub. There is no tracking.

> [!CAUTION]
> Only download it from this repository.

## 🚀 Install

![Open the app, go to Privacy and Security, click Open Anyway](images/open-anyway.svg)

### Option A: download the app

<div align="center">

[![Download MacBoard.dmg](https://img.shields.io/badge/%E2%AC%87%20Download-MacBoard.dmg-0f9da8?style=for-the-badge)](https://github.com/PraveenRamR/MacBoard/releases/latest/download/MacBoard.dmg)

</div>

1. [Download `MacBoard.dmg`](https://github.com/PraveenRamR/MacBoard/releases/latest/download/MacBoard.dmg) and open it.
2. Drag **MacBoard** onto **Applications**.
3. Open MacBoard from Applications. macOS blocks it and says it can't verify the app. Click **Done** (do not choose Move to Trash).
4. Open **System Settings → Privacy & Security** and scroll down to **Security**.
5. Next to the message about MacBoard, click **Open Anyway**.
6. Confirm with your password or Touch ID, then click **Open Anyway** again if asked.

You only do this once per version. On macOS 14 or older, you can instead right-click the app and choose **Open**.

On a work or university Mac, the administrator may block this.

### Option B: build it yourself

The script always builds for the Mac you run it on. It adds the other chip type (Apple silicon or Intel) only if your developer tools can.

1. Open Terminal and run this (skip if already installed):
   ```bash
   xcode-select --install
   ```
2. Download this repository (**Code → Download ZIP**) and unzip it.
3. In Terminal, type `cd ` (with a space), drag the unzipped folder into the window and press <kbd>Return</kbd>.
4. Build the app:
   ```bash
   bash build_dmg.sh
   ```
5. Open the new `MacBoard.dmg` and drag the app to Applications.

## 🎬 First use

1. Open **GarageBand** and create a **Software Instrument** track.
2. Open **MacBoard**.
3. With the MacBoard window in front, tap the trackpad. You should hear the selected instrument.
4. Press <kbd>K</kbd> and follow the screen: 5 soft taps, then 5 hard taps.

> [!TIP]
> Choose another instrument in GarageBand to change the sound.

## 🖱️ Using the trackpad as a mouse again

![Press Cmd+Tab to switch from playing to using the mouse](images/mouse-or-play.svg)

While your fingers are on the trackpad, the pointer is hidden and locked. An external or Bluetooth mouse works normally whenever the trackpad is not being touched. With only the trackpad, **use the keyboard to leave**:

| You want to | Do this |
|---|---|
| Use the mouse for a moment (for example in GarageBand) | Press <kbd>Cmd</kbd>+<kbd>Tab</kbd> |
| Go back to playing | Press <kbd>Cmd</kbd>+<kbd>Tab</kbd> again, or click the MacBoard window |
| Stop completely | Press <kbd>Esc</kbd> or <kbd>Cmd</kbd>+<kbd>Q</kbd> |
| Recover if the app stops responding | Press <kbd>Cmd</kbd>+<kbd>Option</kbd>+<kbd>Esc</kbd> and force quit MacBoard |

Notes play only while MacBoard is in front.

## 🎮 Controls

| Key | What it does |
|:---:|---|
| Tap | Play a note. Harder taps are louder (estimated from fingertip contact size) |
| Slide one finger sideways | Pitch bend (single notes only) |
| <kbd>Space</kbd> (hold) | Sustain |
| <kbd>Z</kbd> / <kbd>X</kbd> | Octave down / up |
| <kbd>+</kbd> / <kbd>-</kbd> | Transpose up or down a semitone (up to 12); <kbd>0</kbd> resets |
| <kbd>K</kbd> | Calibrate tap strength |
| <kbd>V</kbd> | Velocity curve: soft, linear, hard |
| <kbd>S</kbd> | Scale lock: off, major, minor, major pentatonic, minor pentatonic |
| <kbd>R</kbd> | Change the scale's root note |
| <kbd>L</kbd> | Layout: one row, two rows, chord pads, custom |
| <kbd>P</kbd> | Switch between tap to play and aim, then click |
| <kbd>F</kbd> | Full screen on/off |
| <kbd>C</kbd> | Choose your own chords for the eight pads; <kbd>Return</kbd> when done |
| <kbd>E</kbd> | Edit the custom layout; press again to save |
| <kbd>G</kbd> | Follow the GarageBand project key (major or minor) |
| <kbd>D</kbd> | Save a troubleshooting file for key sync |
| <kbd>M</kbd> | Vibrato/modulation when you press down hard: on/off |
| <kbd>Tab</kbd> | Use the trackpad as a mouse, for example for the menu bar; press again to play |
| <kbd>Cmd</kbd>+<kbd>U</kbd> | Check for a newer version, and install it with one click |
| <kbd>Esc</kbd> or <kbd>Cmd</kbd>+<kbd>Q</kbd> | Quit |

Most controls are also in the menu bar (**MacBoard, Play, Chords, View, Help**). Layout, octave, transpose, scale, velocity curve and vibrato are remembered between launches.

### Two ways to play

- **Tap to play:** touching a key plays it.
- **Aim, then click:** rest or slide a finger to see which key you are on, then press the trackpad down to play it. Release the click to stop.

The window has the shape of your trackpad and shows where each finger is.

## 🎹 Layouts

![One-row piano layout on the trackpad](images/layout-one-row.svg)

- **One row:** one octave, C to C. Black keys are in the upper part.
- **Two rows:** the top row is one octave higher than the bottom row.
- **Chord pads:** each pad plays a chord from the chosen key, or one you choose with <kbd>C</kbd>: tap a pad, tap a note and a chord type, then **OK**. Chosen chords are saved and do not change with the key. Press <kbd>G</kbd> to play the chords of the GarageBand key instead, and <kbd>G</kbd> again to get yours back.
- **Custom:** your own zones.

<details>
<summary><b>See the two-row and chord pad layouts</b></summary>
<br>

![Two-row layout](images/layout-two-rows.svg)

![Chord pad layout in C major](images/layout-chord-pads.svg)

</details>

*The pictures are illustrations of the layouts, not screenshots.*

<details>
<summary><b>✏️ Editing a custom layout</b></summary>
<br>

Press <kbd>E</kbd>, then:

- Drag a zone with one finger to move it.
- Drag its top-right corner to resize it.
- <kbd>N</kbd> adds a zone where you last touched.
- <kbd>Delete</kbd> removes the selected zone.
- <kbd>↑</kbd> / <kbd>↓</kbd> changes its note.

Press <kbd>E</kbd> again to save.

</details>

<details>
<summary><b>🔑 Following the GarageBand key (experimental)</b></summary>
<br>

1. Open your project with the key visible in GarageBand's top display.
2. In MacBoard, press <kbd>G</kbd>.
3. Allow MacBoard in **System Settings → Privacy & Security → Accessibility**.
4. Quit and reopen MacBoard, then press <kbd>G</kbd> again.

If it says the key was not found, press <kbd>D</kbd> and open an issue. Check `garageband-ax.txt` for private project names before attaching it.

</details>

## 🔧 Troubleshooting

| Problem | Try this |
|---|---|
| No sound | Check that the track has an instrument loaded (pick one in the Library). Select a software instrument track. Restart GarageBand while MacBoard is open. Check the volume |
| Swipes switch desktops | Turn off those gestures in **System Settings → Trackpad → More Gestures** |
| A finger shows as a red dot | It was treated as a palm, or it is outside every zone. Use your fingertip |
| Loudness feels uneven | Press <kbd>K</kbd> again and tap with the same part of your finger |
| Sound is delayed | Use wired headphones or the built-in speakers, not Bluetooth |
| Key sync asks for permission again after updating from 0.1.0 | Remove MacBoard from the Accessibility list and add it again. You only need to do this once |

## 🗑️ Uninstall

Quit MacBoard and drag it from Applications to the Trash. Remove it from the Accessibility list if you added it.

## 🤝 Contributing

Bug reports, test results and ideas are welcome. [Open an issue](https://github.com/PraveenRamR/MacBoard/issues/new).

Please read the [Contributing guide](CONTRIBUTING.md) and [Code of Conduct](CODE_OF_CONDUCT.md). For security problems, see the [Security Policy](SECURITY.md).

## 👤 Author

Created by **Praveen Ram Ramasubramani** ([@PraveenRamR](https://github.com/PraveenRamR)).

## 📄 License

[MIT](LICENSE) © 2026 Praveen Ram Ramasubramani

---

<div align="center">

**If MacBoard made you smile, give it a ⭐**

</div>
