# MacBoard

<img src="images/icon.png" alt="MacBoard icon" width="128">

Play your MacBook trackpad as a velocity-sensitive MIDI keyboard in GarageBand.

<p align="center">
  <a href="media/macboard-promo.mp4"><img src="images/promo.gif" alt="Animated MacBoard promo: tapping, soft and hard hits, pitch bend, chord pads and aim then click" width="320"></a>
  <br>
  <a href="media/macboard-promo.mp4"><b>▶ Watch with sound</b></a>
  <br>
  <sub>Animated illustration with synthesised sound, not a screen recording.</sub>
</p>

![A finger taps the trackpad, MacBoard sends a MIDI note, GarageBand plays it](images/how-it-works.svg)

> **Status: early version.** It has not yet been widely tested. It is built for the MacBook's built-in trackpad and needs macOS 11 or newer.

## Features

- **Velocity:** softer and harder taps play quieter and louder notes, with three curves and calibration.
- **On-screen trackpad:** shows the keys, your fingers, and each note as you play it.
- **Tap to play, or aim, then click** (`P`). *New, little tested.*
- **Full screen** (`F`). *New, little tested.*
- **Pitch bend:** slide one finger sideways.
- **Sustain** (`Space`) and **octave shift** (`Z` / `X`).
- **Scale lock** with a choice of root note.
- **Layouts:** one row, two rows, chord pads, or your own custom layout.
- **Vibrato/modulation** by pressing down hard.
- **GarageBand key sync** (experimental).

## Logic Pro: expected to work, not tested yet

MacBoard sends standard MIDI, so Logic Pro should see it like any other keyboard. **Nobody has tested this yet.** Key sync (`G`) works with GarageBand only.

**Testers wanted:** if you have Logic Pro, please try it and [open a GitHub issue](https://github.com/PraveenRamR/MacBoard/issues/new) with your Mac model, macOS and Logic Pro versions, and what worked or didn't. Reports that everything works are useful too.

## Is it safe? Why does macOS warn me?

macOS shows a warning because **MacBoard is not yet notarized by Apple**. Notarization is planned for later. Until then, Apple has not scanned this app, so you don't have to take our word for it: the full source code is in this repository and you can build it yourself.

What the code does:

- Reads finger positions from the trackpad, using Apple's private `MultitouchSupport` framework.
- Sends notes to other apps through a virtual MIDI port.
- Holds the mouse pointer still while MacBoard is the active app.
- If you turn on key sync (`G`), reads the text in GarageBand's windows through the Accessibility permission.
- Saves your calibration and custom layout on your Mac. If you press `D`, it writes `garageband-ax.txt` to your home folder.
- Makes no network connections.

Only download it from this repository.

## Install

![Open the app, go to Privacy and Security, click Open Anyway](images/open-anyway.svg)

### Option A: download the app

Use this if a `MacBoard.dmg` is listed under **Releases**.

1. Download `MacBoard.dmg` and open it.
2. Drag **MacBoard** onto **Applications**.
3. Open MacBoard from Applications. macOS blocks it and says it can't verify the app. Click **Done** (do not choose Move to Trash).
4. Open **System Settings → Privacy & Security** and scroll down to **Security**.
5. Next to the message about MacBoard, click **Open Anyway**.
6. Confirm with your password or Touch ID, then click **Open Anyway** again if asked.

You only do this once per version. On macOS 14 or older, you can instead right-click the app and choose **Open**.

On a work or university Mac, the administrator may block this.

### Option B: build it yourself

The script always builds for the Mac you run it on. It adds the other chip type (Apple silicon or Intel) only if your developer tools can.

1. Open Terminal and run `xcode-select --install` (skip if already installed).
2. Download this repository (**Code → Download ZIP**) and unzip it.
3. In Terminal, type `cd ` (with a space), drag the unzipped folder into the window and press Return.
4. Run `bash build_dmg.sh`
5. Open the new `MacBoard.dmg` and drag the app to Applications.

## First use

1. Open **GarageBand** and create a **Software Instrument** track.
2. Open **MacBoard**.
3. With the MacBoard window in front, tap the trackpad. You should hear the selected instrument.
4. Press `K` and follow the screen: 5 soft taps, then 5 hard taps.

Choose another instrument in GarageBand to change the sound.

## Using the trackpad as a mouse again

![Press Cmd+Tab to switch from playing to using the mouse](images/mouse-or-play.svg)

While MacBoard is in front, the pointer is hidden and locked, so **use the keyboard to leave**:

| You want to | Do this |
|---|---|
| Use the mouse for a moment (for example in GarageBand) | Press `Cmd+Tab` |
| Go back to playing | Press `Cmd+Tab` again, or click the MacBoard window |
| Stop completely | Press `Esc` or `Cmd+Q` |
| Recover if the app stops responding | Press `Cmd+Option+Esc` and force quit MacBoard |

Notes play only while MacBoard is in front.

## Controls

| Key | What it does |
|---|---|
| Tap | Play a note. Harder taps are louder (estimated from fingertip contact size) |
| Slide one finger sideways | Pitch bend (single notes only) |
| `Space` (hold) | Sustain |
| `Z` / `X` | Octave down / up |
| `K` | Calibrate tap strength |
| `V` | Velocity curve: soft, linear, hard |
| `S` | Scale lock: off, major, minor, major pentatonic, minor pentatonic |
| `R` | Change the scale's root note |
| `L` | Layout: one row, two rows, chord pads, custom |
| `P` | Switch between tap to play and aim, then click |
| `F` | Full screen on/off |
| `E` | Edit the custom layout; press again to save |
| `G` | Follow the GarageBand project key (major or minor) |
| `D` | Save a troubleshooting file for key sync |
| `M` | Vibrato/modulation when you press down hard: on/off |
| `Esc` or `Cmd+Q` | Quit |

### Two ways to play

- **Tap to play:** touching a key plays it.
- **Aim, then click:** rest or slide a finger to see which key you are on, then press the trackpad down to play it. Release the click to stop.

The window has the shape of your trackpad and shows where each finger is.

### Layouts

![One-row piano layout on the trackpad](images/layout-one-row.svg)

- **One row:** one octave, C to C. Black keys are in the upper part.
- **Two rows:** the top row is one octave higher than the bottom row.
- **Chord pads:** each pad plays a three-note chord from the chosen key.
- **Custom:** your own zones.

![Two-row layout](images/layout-two-rows.svg)

![Chord pad layout in C major](images/layout-chord-pads.svg)

*The pictures are illustrations of the layouts, not screenshots.*

### Editing a custom layout

Press `E`, then:

- Drag a zone with one finger to move it.
- Drag its top-right corner to resize it.
- `N` adds a zone where you last touched.
- `Delete` removes the selected zone.
- `↑` / `↓` changes its note.

Press `E` again to save.

### Following the GarageBand key (experimental)

1. Open your project with the key visible in GarageBand's top display.
2. In MacBoard, press `G`.
3. Allow MacBoard in **System Settings → Privacy & Security → Accessibility**.
4. Quit and reopen MacBoard, then press `G` again.

If it says the key was not found, press `D` and open an issue. Check `garageband-ax.txt` for private project names before attaching it.

## Troubleshooting

| Problem | Try this |
|---|---|
| No sound | Check that the track has an instrument loaded (pick one in the Library). Select a software instrument track. Restart GarageBand while MacBoard is open. Check the volume |
| Swipes switch desktops | Turn off those gestures in **System Settings → Trackpad → More Gestures** |
| A finger shows as a red dot | It was treated as a palm, or it is outside every zone. Use your fingertip |
| Loudness feels uneven | Press `K` again and tap with the same part of your finger |
| Sound is delayed | Use wired headphones or the built-in speakers, not Bluetooth |
| Key sync stopped after an update | Remove MacBoard from the Accessibility list and add it again |

## Uninstall

Quit MacBoard and drag it from Applications to the Trash. Remove it from the Accessibility list if you added it.
