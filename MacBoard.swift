// MacBoard v4: play the MacBook trackpad as a velocity-sensitive MIDI keyboard.
// Build:  swiftc MacBoard.swift -o MacBoard
// Run:    ./MacBoard
// Keys:   Z / X = octave, + / - = transpose (0 = reset), K = calibrate, V = velocity curve, S = scale, R = scale root,
//         Space (hold) = sustain, M = press-to-modulate, Esc = quit
//         L = layout, G = follow GarageBand key, D = save GarageBand debug dump
//         E = edit custom layout (N = new zone, Delete = remove, Up/Down = change note)
//         P = tap-to-play / aim-then-click, F = full screen
//         C = choose your own chords for the eight pads (Return = done)

import AppKit
import CoreMIDI
import ApplicationServices
import Security

// MARK: - MIDI output

final class MIDIOut {
    private var client = MIDIClientRef()
    private var source = MIDIEndpointRef()

    init() {
        var status = MIDIClientCreate("MacBoard" as CFString, nil, nil, &client)
        if status == noErr {
            status = MIDISourceCreateWithProtocol(client, "MacBoard" as CFString, ._1_0, &source)
        }
        if status != noErr { print("Could not create the MIDI port, error \(status)") }
    }

    private func send(_ status: UInt8, _ d1: UInt8, _ d2: UInt8) {
        var word: UInt32 = 0x2000_0000 | UInt32(status) << 16 | UInt32(d1) << 8 | UInt32(d2)
        var list = MIDIEventList()
        withUnsafeMutablePointer(to: &list) { ptr in
            let packet = MIDIEventListInit(ptr, ._1_0)
            _ = MIDIEventListAdd(ptr, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &word)
            MIDIReceivedEventList(source, ptr)
        }
    }

    var transpose = 0       // semitones added to every note; release all notes before changing it
    private func pitch(_ n: Int) -> UInt8 { UInt8(max(0, min(127, n + transpose))) }

    func noteOn(_ n: Int, _ velocity: Int) { send(0x90, pitch(n), UInt8(velocity)) }
    func noteOff(_ n: Int) { send(0x80, pitch(n), 0) }
    func modWheel(_ v: Int) { send(0xB0, 1, UInt8(v)) }
    func sustain(_ on: Bool) { send(0xB0, 64, on ? 127 : 0) }
    func bend(_ v: Int) { send(0xE0, UInt8(v & 0x7F), UInt8(v >> 7)) }   // 8192 = centre
}

// MARK: - Raw trackpad data (Apple's private MultitouchSupport framework)

struct Contact {
    let id: Int32
    let position: CGPoint     // 0...1, origin bottom-left
    let size: Double          // grows with how much of the fingertip is flattened
    let majorAxis: Double     // long side of the contact ellipse; large for a palm
}

var onFrame: (([Contact]) -> Void)?

typealias FrameCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32

let frameCallback: FrameCallback = { _, data, count, _, _ in
    var contacts: [Contact] = []
    if let data = data {
        for i in 0..<Int(count) {
            let touch = data + i * 96                       // size of one touch record
            let state = touch.load(fromByteOffset: 20, as: Int32.self)
            guard state == 4 || state == 5 else { continue }   // finger is on the glass
            contacts.append(Contact(
                id: touch.load(fromByteOffset: 16, as: Int32.self),
                position: CGPoint(x: CGFloat(touch.load(fromByteOffset: 32, as: Float.self)),
                                  y: CGFloat(touch.load(fromByteOffset: 36, as: Float.self))),
                size: Double(touch.load(fromByteOffset: 48, as: Float.self)),
                majorAxis: Double(touch.load(fromByteOffset: 60, as: Float.self))))
        }
    }
    DispatchQueue.main.async { onFrame?(contacts) }
    return 0
}

var trackpadAspect: CGFloat = 1.55        // width / height, replaced by the real value if available

func startTrackpad() -> Bool {
    let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    guard let lib = dlopen(path, RTLD_NOW),
          let createSym = dlsym(lib, "MTDeviceCreateDefault"),
          let registerSym = dlsym(lib, "MTRegisterContactFrameCallback"),
          let startSym = dlsym(lib, "MTDeviceStart") else { return false }

    typealias Create = @convention(c) () -> UnsafeMutableRawPointer?
    typealias Register = @convention(c) (UnsafeMutableRawPointer, FrameCallback) -> Void
    typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void

    guard let device = unsafeBitCast(createSym, to: Create.self)() else { return false }
    if let sizeSym = dlsym(lib, "MTDeviceGetSensorSurfaceDimensions") {
        typealias Size = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>,
                                         UnsafeMutablePointer<Int32>) -> Int32
        var width: Int32 = 0, height: Int32 = 0
        _ = unsafeBitCast(sizeSym, to: Size.self)(device, &width, &height)
        if width > 0 && height > 0 {
            let ratio = CGFloat(width) / CGFloat(height)
            if ratio > 1 && ratio < 2.5 { trackpadAspect = ratio }
        }
    }
    unsafeBitCast(registerSym, to: Register.self)(device, frameCallback)
    unsafeBitCast(startSym, to: Start.self)(device, 0)
    return true
}

// MARK: - Layouts: every layout is a list of zones; later zones sit on top

struct Zone: Codable {
    var x, y, w, h: Double      // 0...1, origin bottom-left
    var semitone: Int           // relative to the base note
    var chord: [Int] = []       // extra notes above semitone (chord pads)
    var dark = false
    var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

let layoutNames = ["one row", "two rows", "chord pads", "custom"]

// One piano octave (C to C) filling the given vertical strip.
func pianoRow(y: Double, height: Double, offset: Int) -> [Zone] {
    let white = 1.0 / 8.0, black = white * 0.6
    var zones = [0, 2, 4, 5, 7, 9, 11, 12].enumerated().map { i, s in
        Zone(x: Double(i) * white, y: y, w: white, h: height, semitone: s + offset)
    }
    for (boundary, s) in [(1, 1), (2, 3), (4, 6), (5, 8), (6, 10)] {
        zones.append(Zone(x: Double(boundary) * white - black / 2, y: y + height * 0.45,
                          w: black, h: height * 0.55, semitone: s + offset, dark: true))
    }
    return zones
}

// The seven triads of the key, plus the first one an octave up.
func chordPads(root: Int, minor: Bool) -> [Zone] {
    let steps = minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11]
    func degree(_ i: Int) -> Int { return steps[i % 7] + 12 * (i / 7) }
    return (0..<8).map { i in
        let low = degree(i)
        return Zone(x: Double(i % 4) * 0.25, y: i < 4 ? 0.5 : 0.0, w: 0.25, h: 0.5,
                    semitone: root + low, chord: [degree(i + 2) - low, degree(i + 4) - low])
    }
}

// Chord types a pad can be set to: the label suffix and the notes above the root.
let chordTypes: [(suffix: String, name: String, intervals: [Int])] = [
    ("", "major", [4, 7]), ("m", "minor", [3, 7]), ("7", "7", [4, 7, 10]),
    ("maj7", "maj7", [4, 7, 11]), ("m7", "m7", [3, 7, 10]), ("sus2", "sus2", [2, 7]),
    ("sus4", "sus4", [5, 7]), ("dim", "dim", [3, 6]), ("aug", "aug", [4, 8]),
    ("add9", "add9", [4, 7, 14])
]

// A chord the player chose for one pad. It stays the same when the key changes.
struct PadChord: Codable {
    var root: Int       // 0 = C ... 11 = B
    var type: Int       // index into chordTypes
}

// MARK: - Read the project key from GarageBand's window (macOS Accessibility)

enum GarageBand {
    static func strings() -> [String]? {
        guard let app = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.garageband10").first else { return nil }
        var found: [String] = []
        var visited = 0

        func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
            var out: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, name as CFString, &out) == .success ? out : nil
        }
        func walk(_ e: AXUIElement, _ depth: Int) {
            visited += 1
            if visited > 4000 || depth > 12 { return }
            let role = value(e, "AXRole") as? String ?? ""
            if role == "AXMenu" || role == "AXMenuBar" { return }   // menus list every key
            for name in ["AXValue", "AXTitle", "AXDescription"] {
                if let s = value(e, name) as? String, !s.isEmpty { found.append("\(role) \(name)\t\(s)") }
            }
            for child in value(e, "AXChildren") as? [AXUIElement] ?? [] { walk(child, depth + 1) }
        }

        let element = AXUIElementCreateApplication(app.processIdentifier)
        for window in value(element, "AXWindows") as? [AXUIElement] ?? [] { walk(window, 0) }
        return found
    }

    // Accepts text such as "Cmaj", "F# min" or "B\u{266D} major".
    static func parseKey(_ text: String) -> (root: Int, minor: Bool)? {
        var t = Substring(text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "\u{266F}", with: "#")
            .replacingOccurrences(of: "\u{266D}", with: "b"))
        let naturals: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        guard let first = t.first, var root = naturals[first] else { return nil }
        t = t.dropFirst()
        if t.first == "#" { root += 1; t = t.dropFirst() }
        else if t.first == "b" { root -= 1; t = t.dropFirst() }
        switch t.trimmingCharacters(in: .whitespaces).lowercased() {
        case "maj", "major": return ((root + 12) % 12, false)
        case "min", "minor": return ((root + 12) % 12, true)
        default: return nil
        }
    }

    static func currentKey() -> (root: Int, minor: Bool)? {
        for line in strings() ?? [] {
            if let text = line.split(separator: "\t").last, let key = parseKey(String(text)) { return key }
        }
        return nil
    }
}

// MARK: - Velocity curves and scale lock

let curves: [(name: String, exponent: Double)] =
    [("soft", 0.6), ("linear", 1.0), ("hard", 1.7)]     // "soft" reaches high velocity easily

let scales: [(name: String, steps: Set<Int>)] = [
    ("off", Set(0...11)),
    ("major", [0, 2, 4, 5, 7, 9, 11]),
    ("minor", [0, 2, 3, 5, 7, 8, 10]),
    ("major pentatonic", [0, 2, 4, 7, 9]),
    ("minor pentatonic", [0, 3, 5, 7, 10])
]
let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

// Nearest note that belongs to the scale (ties go downwards).
func snap(_ s: Int, scale: Int, root: Int) -> Int {
    for d in [0, -1, 1, -2, 2] where scales[scale].steps.contains((s + d - root + 24) % 12) {
        return s + d
    }
    return s
}

// MARK: - View: turns contacts into notes and draws the keys

final class KeyboardView: NSView {
    struct Finger {
        var position: CGPoint
        var peak: Double
        var frames = 1
        var start = ProcessInfo.processInfo.systemUptime
        var rejected = false          // palm, or a touch outside every zone
        var zone: Int? = nil          // for highlighting
        var notes: [Int] = []         // empty until the tap strength has been measured
        var startX: CGFloat = 0
        var size: Double = 0          // latest contact size
        var velocity = 0
    }

    struct Ripple {
        let at: CGPoint
        let strength: CGFloat         // 0...1
        let start = ProcessInfo.processInfo.systemUptime
    }
    var ripples: [Ripple] = []
    var animation: Timer?
    var aimMode = UserDefaults.standard.bool(forKey: "aim")
    var pressed = false
    // Calibration always uses taps.
    var clickToPlay: Bool { return aimMode && !calibrating }

    let midi = MIDIOut()
    var fingers: [Int32: Finger] = [:]
    var baseNote = 60
    var modulationOn = false
    var lastHit = ""
    var curve = 1
    var scale = 0
    var root = 0
    var sustaining = false
    var layoutIndex = 0
    var followGarageBand = false
    private var keyBeforeFollow: (root: Int, scale: Int)?   // restored when G is pressed again
    var syncTimer: Timer?
    var syncNote = ""
    var reading = false

    // Custom layout editing
    var custom: [Zone] = (UserDefaults.standard.data(forKey: "custom")
        .flatMap { try? JSONDecoder().decode([Zone].self, from: $0) }) ?? []
    var editing = false
    var selected: Int? = nil
    var drag: (finger: Int32, offset: CGPoint, resize: Bool)? = nil
    var lastTouch = CGPoint(x: 0.5, y: 0.5)

    // Choosing chords for the pads
    var padChords: [Int: PadChord] = (UserDefaults.standard.data(forKey: "padChords")
        .flatMap { try? JSONDecoder().decode([Int: PadChord].self, from: $0) }) ?? [:]
    var choosingChords = false
    var pickingPad: Int? = nil                  // nil while the eight pads are shown
    var touching = Set<Int32>()                 // fingers already counted as a tap
    var preview: [Int] = []
    var previewID = 0

    var zones: [Zone] {
        switch layoutIndex {
        case 1: return pianoRow(y: 0, height: 0.5, offset: 0) + pianoRow(y: 0.5, height: 0.5, offset: 12)
        case 2:
            var pads = chordPads(root: root, minor: scales[scale].name.hasPrefix("minor"))
            // While following GarageBand, the pads play the key's own chords.
            for (i, c) in padChords where !followGarageBand && pads.indices.contains(i) && chordTypes.indices.contains(c.type) {
                pads[i].semitone = c.root
                pads[i].chord = chordTypes[c.type].intervals
            }
            return pads
        case 3: return custom
        default: return pianoRow(y: 0, height: 1, offset: 0)
        }
    }

    // What a zone plays right now, after scale lock.
    func notes(for z: Zone) -> [Int] {
        if !z.chord.isEmpty { return [baseNote + z.semitone] + z.chord.map { baseNote + z.semitone + $0 } }
        return [baseNote + snap(z.semitone, scale: scale, root: root)]
    }
    private var cursorLocked = false
    private var pointerBeforeLock: CGPoint?        // where the mouse was before a finger landed
    private var pendingUnlock: DispatchWorkItem?

    // Tap-strength calibration
    var softSize = UserDefaults.standard.object(forKey: "soft2") as? Double ?? 0.25
    var hardSize = UserDefaults.standard.object(forKey: "hard2") as? Double ?? 1.0
    var softSamples: [Double] = []
    var hardSamples: [Double] = []
    var calibrating = false

    override var acceptsFirstResponder: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryGeneric)
        restoreSettings()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    var paused = false      // true while an alert is on screen
    var mouseMode = false   // Tab: the trackpad moves the pointer instead of playing

    // Layout, sound and scale are kept between launches.
    func saveSettings() {
        let d = UserDefaults.standard
        var keptRoot = root, keptScale = scale
        if followGarageBand, let before = keyBeforeFollow { keptRoot = before.root; keptScale = before.scale }
        d.set(layoutIndex, forKey: "set.layout")
        d.set(baseNote, forKey: "set.base")
        d.set(midi.transpose, forKey: "set.transpose")
        d.set(keptRoot, forKey: "set.root")
        d.set(keptScale, forKey: "set.scale")
        d.set(curve, forKey: "set.curve")
        d.set(modulationOn, forKey: "set.mod")
    }

    private func restoreSettings() {
        let d = UserDefaults.standard
        func saved(_ name: String, _ range: ClosedRange<Int>, _ fallback: Int) -> Int {
            guard let value = d.object(forKey: name) as? Int, range.contains(value) else { return fallback }
            return value
        }
        layoutIndex = saved("set.layout", 0...(layoutNames.count - 1), layoutIndex)
        if layoutIndex == 3 && custom.isEmpty { layoutIndex = 0 }
        baseNote = saved("set.base", 24...96, baseNote)
        midi.transpose = saved("set.transpose", -12...12, 0)
        root = saved("set.root", 0...11, root)
        scale = saved("set.scale", 0...(scales.count - 1), scale)
        curve = saved("set.curve", 0...(curves.count - 1), curve)
        modulationOn = d.bool(forKey: "set.mod")
    }

    func toggleMouseMode() {
        releaseAll()
        unlockCursor()
        mouseMode.toggle()
        needsDisplay = true
    }

    // MARK: Menu bar

    // A menu item that does the same as a key.
    func command(_ key: String) {
        if choosingChords {
            finishChoosing()
            if key == "c" { needsDisplay = true; return }
        }
        handleKey(key)
    }

    // A menu item that picks one value directly.
    func choose(_ setting: String, _ value: Int) {
        if choosingChords { finishChoosing() }
        releaseAll()
        switch setting {
        case "layout":
            if editing { saveCustom(); editing = false; drag = nil; selected = nil }
            layoutIndex = value
        case "root": if followGarageBand { toggleFollow() }; root = value
        case "scale": if followGarageBand { toggleFollow() }; scale = value
        case "curve": curve = value
        default: break
        }
        needsDisplay = true
    }

    func isChosen(_ setting: String, _ value: Int) -> Bool {
        switch setting {
        case "layout": return layoutIndex == value
        case "root": return root == value
        case "scale": return scale == value
        case "curve": return curve == value
        default: return false
        }
    }

    func resetChords() {
        if choosingChords { finishChoosing() }
        releaseAll()
        padChords = [:]
        UserDefaults.standard.removeObject(forKey: "padChords")
        needsDisplay = true
    }

    private func lockCursor() {
        guard !paused, !cursorLocked, let window = window, let screen = NSScreen.screens.first else { return }
        let centre = CGPoint(x: window.frame.midX, y: screen.frame.height - window.frame.midY)
        pointerBeforeLock = CGEvent(source: nil)?.location
        CGWarpMouseCursorPosition(centre)
        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
        cursorLocked = true
    }

    // The pointer is held only while fingers are on the built-in trackpad, so that
    // an external or Bluetooth mouse works the rest of the time.
    private func holdCursorWhileTouched() {
        lockCursor()
        pendingUnlock?.cancel()
        let unlock = DispatchWorkItem { [weak self] in self?.unlockCursor() }
        pendingUnlock = unlock
        // The short wait keeps the click of a tap-to-click inside this window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: unlock)
    }

    func unlockCursor() {
        pendingUnlock?.cancel()
        guard cursorLocked else { return }
        if let point = pointerBeforeLock { CGWarpMouseCursorPosition(point) }
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
        cursorLocked = false
    }

    func handle(_ contacts: [Contact]) {
        // The raw data arrives even when another app is in front, so ignore it then.
        guard NSApp.isActive, !paused, !mouseMode else { return }
        if !contacts.isEmpty { holdCursorWhileTouched() }

        if editing { edit(contacts); return }
        if choosingChords { chooseChords(contacts); return }

        for c in contacts {
            var f = fingers[c.id] ?? Finger(position: c.position, peak: c.size, frames: 0)
            f.position = c.position
            f.size = c.size
            f.frames += 1

            if !f.rejected && isPalm(c) {
                f.rejected = true
                let playing = f.notes
                f.notes = []
                stop(playing, ignoring: c.id)
            }
            if !f.rejected {
                if f.notes.isEmpty && clickToPlay {
                    // Aiming: the key is highlighted and nothing sounds until a click.
                } else if f.notes.isEmpty {
                    f.peak = max(f.peak, c.size)
                    // Two frames to measure the tap; very faint touches are ignored.
                    if f.frames >= 2 && !isFaint(f.peak) { play(&f) }
                } else if f.notes.count == 1 && fingers.values.filter({ !$0.rejected }).count == 1 {
                    let steps = max(-1, min(1, (f.position.x - f.startX) * 8))
                    midi.bend(max(0, min(16383, 8192 + Int(steps * 8191))))
                }
            }
            fingers[c.id] = f
        }

        let present = Set(contacts.map { $0.id })
        for id in Array(fingers.keys) where !present.contains(id) { lift(id) }
        needsDisplay = true
    }

    // In edit mode a finger drags a zone; grabbing near its top-right corner resizes it.
    private func edit(_ contacts: [Contact]) {
        if let d = drag, !contacts.contains(where: { $0.id == d.finger }) { drag = nil; saveCustom() }
        guard let c = contacts.first(where: { $0.id == drag?.finger }) ?? (drag == nil ? contacts.first : nil)
        else { needsDisplay = true; return }
        let px = Double(c.position.x), py = Double(c.position.y)
        lastTouch = c.position

        if let d = drag, let i = selected, custom.indices.contains(i) {
            if d.resize {
                custom[i].w = max(0.05, min(1 - custom[i].x, px - custom[i].x))
                custom[i].h = max(0.1, min(1 - custom[i].y, py - custom[i].y))
            } else {
                custom[i].x = max(0, min(1 - custom[i].w, px - Double(d.offset.x)))
                custom[i].y = max(0, min(1 - custom[i].h, py - Double(d.offset.y)))
            }
        } else if let i = custom.lastIndex(where: { $0.rect.contains(c.position) }) {
            selected = i
            let z = custom[i]
            let corner = px > z.x + z.w - min(0.04, z.w / 3) && py > z.y + z.h - min(0.08, z.h / 3)
            drag = (c.id, CGPoint(x: px - z.x, y: py - z.y), corner)
        }
        needsDisplay = true
    }

    // MARK: Choosing chords

    private enum ChordButton { case pad(Int), note(Int), kind(Int), keyDefault, ok, done }

    // The buttons on the trackpad while choosing chords, in 0...1 coordinates.
    private var chordButtons: [(rect: CGRect, button: ChordButton)] {
        var list: [(rect: CGRect, button: ChordButton)] = []
        if pickingPad == nil {
            for i in 0..<8 {
                list.append((CGRect(x: Double(i % 4) * 0.25, y: i < 4 ? 0.6 : 0.2, width: 0.25, height: 0.4), .pad(i)))
            }
            list.append((CGRect(x: 0, y: 0, width: 1, height: 0.2), .done))
        } else {
            for i in 0..<12 {
                list.append((CGRect(x: Double(i % 6) / 6, y: i < 6 ? 0.8 : 0.6, width: 1.0 / 6, height: 0.2), .note(i)))
            }
            for i in 0..<chordTypes.count {
                list.append((CGRect(x: Double(i % 5) * 0.2, y: i < 5 ? 0.38 : 0.18, width: 0.2, height: 0.2), .kind(i)))
            }
            list.append((CGRect(x: 0, y: 0, width: 0.5, height: 0.16), .keyDefault))
            list.append((CGRect(x: 0.5, y: 0, width: 0.5, height: 0.16), .ok))
        }
        return list
    }

    // What a pad is set to now, chosen or taken from the key.
    private func padChord(_ i: Int) -> PadChord {
        if let c = padChords[i] { return c }
        let z = chordPads(root: root, minor: scales[scale].name.hasPrefix("minor"))[i]
        let type = chordTypes.firstIndex { $0.intervals == z.chord } ?? 0
        return PadChord(root: z.semitone % 12, type: type)
    }

    private func chordName(_ c: PadChord) -> String {
        return noteNames[c.root] + chordTypes[c.type].suffix
    }

    // Each new finger counts as one tap.
    private func chooseChords(_ contacts: [Contact]) {
        for c in contacts where !touching.contains(c.id) && !isPalm(c) {
            guard let hit = chordButtons.first(where: { $0.rect.contains(c.position) }) else { continue }
            press(hit.button)
            addRipple(at: c.position, strength: 0.3)
        }
        touching = Set(contacts.map { $0.id })
        needsDisplay = true
    }

    private func press(_ button: ChordButton) {
        switch button {
        case .pad(let i):
            pickingPad = i
            hear(padChord(i))
        case .note(let n):
            guard let i = pickingPad else { return }
            var c = padChord(i); c.root = n
            choose(c, for: i)
        case .kind(let t):
            guard let i = pickingPad else { return }
            var c = padChord(i); c.type = t
            choose(c, for: i)
        case .keyDefault:
            guard let i = pickingPad else { return }
            padChords[i] = nil
            savePadChords()
            hear(padChord(i))
        case .ok:
            pickingPad = nil
        case .done:
            finishChoosing()
        }
    }

    private func choose(_ c: PadChord, for i: Int) {
        padChords[i] = c
        savePadChords()
        hear(c)
    }

    private func savePadChords() {
        if let data = try? JSONEncoder().encode(padChords) { UserDefaults.standard.set(data, forKey: "padChords") }
    }

    // Play the chord briefly, so it can be checked by ear.
    private func hear(_ c: PadChord) {
        stopPreview()
        preview = ([0] + chordTypes[c.type].intervals).map { baseNote + c.root + $0 }.filter { $0 >= 0 && $0 <= 127 }
        for n in preview { midi.noteOn(n, 80) }
        let id = previewID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if id == self.previewID { self.stopPreview() }
        }
    }

    private func stopPreview() {
        previewID += 1
        for n in preview { midi.noteOff(n) }
        preview = []
    }

    private func finishChoosing() {
        stopPreview()
        choosingChords = false
        pickingPad = nil
    }

    private func drawChordButtons(in pad: NSRect, scaleUp: CGFloat) {
        let current = pickingPad.map { padChord($0) }
        for (area, button) in chordButtons {
            let rect = NSRect(x: pad.minX + area.minX * pad.width, y: pad.minY + area.minY * pad.height,
                              width: area.width * pad.width, height: area.height * pad.height)
            var label = ""
            var fill = NSColor(white: 0.97, alpha: 1)
            switch button {
            case .pad(let i):
                label = chordName(padChord(i))
                if padChords[i] != nil { fill = NSColor.systemYellow }
            case .note(let n):
                label = noteNames[n]
                if current?.root == n { fill = NSColor.systemTeal }
            case .kind(let t):
                label = chordTypes[t].name
                if current?.type == t { fill = NSColor.systemTeal }
            case .keyDefault:
                label = "Use the key's chord"
                fill = NSColor(white: 0.8, alpha: 1)
            case .ok:
                label = "OK: " + (current.map { chordName($0) } ?? "")
                fill = NSColor.systemGreen
            case .done:
                label = "Done"
                fill = NSColor.systemGreen
            }
            fill.setFill()
            rect.fill()
            NSColor.gray.setStroke()
            NSBezierPath(rect: rect).stroke()
            let font = NSFont.systemFont(ofSize: 18 * scaleUp, weight: .semibold)
            let size = label.size(withAttributes: [.font: font])
            label.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                       withAttributes: [.font: font, .foregroundColor: NSColor.black])
        }
    }

    func saveCustom() {
        if let data = try? JSONEncoder().encode(custom) { UserDefaults.standard.set(data, forKey: "custom") }
    }

    private func isPalm(_ c: Contact) -> Bool {
        return c.majorAxis > 20 || c.size > max(2.5, hardSize * 2)
    }

    private func isFaint(_ size: Double) -> Bool {
        return !calibrating && size < softSize * 0.4
    }

    private func play(_ f: inout Finger) {
        let all = zones
        guard let i = all.lastIndex(where: { $0.rect.contains(f.position) }) else { f.rejected = true; return }
        let t = max(0, min(1, (f.peak - softSize) / (hardSize - softSize)))
        let velocity = 25 + Int(pow(t, curves[curve].exponent) * 102)
        let playing = notes(for: all[i]).filter { $0 >= 0 && $0 <= 127 }
        midi.bend(8192)
        for n in playing { midi.noteOn(n, velocity) }
        f.zone = i
        f.notes = playing
        f.velocity = velocity
        f.startX = f.position.x
        addRipple(at: f.position, strength: CGFloat(velocity) / 127)
        let delay = (ProcessInfo.processInfo.systemUptime - f.start) * 1000
        lastHit = String(format: "velocity %d   size %.2f   delay %.0f ms", velocity, f.peak, delay)
        if calibrating { record(f.peak) }
    }

    // Release notes that no other finger is still holding.
    private func stop(_ released: [Int], ignoring id: Int32? = nil) {
        for n in released where !fingers.contains(where: { $0.key != id && $0.value.notes.contains(n) }) {
            midi.noteOff(n)
        }
    }

    private func lift(_ id: Int32) {
        guard var f = fingers.removeValue(forKey: id) else { return }
        defer {
            if fingers.isEmpty { midi.bend(8192); midi.modWheel(0) }
        }
        if f.rejected || (clickToPlay && f.notes.isEmpty) { return }
        let veryShortTap = f.notes.isEmpty
        if veryShortTap {
            if isFaint(f.peak) { return }
            play(&f)
        }
        let released = f.notes
        if veryShortTap {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self.stop(released) }
        } else {
            stop(released)
        }
    }

    // MARK: GarageBand key sync

    func toggleFollow() {
        followGarageBand.toggle()
        syncTimer?.invalidate()
        syncNote = ""
        guard followGarageBand else {
            if let key = keyBeforeFollow { root = key.root; scale = key.scale }
            needsDisplay = true
            return
        }
        keyBeforeFollow = (root, scale)
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if !AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) {
            syncNote = "Allow MacBoard in Accessibility settings, then reopen"
        }
        syncTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.sync() }
        sync()
    }

    func sync() {
        guard followGarageBand, !reading, AXIsProcessTrusted() else { return }
        reading = true
        DispatchQueue.global(qos: .utility).async {
            let key = GarageBand.currentKey()
            DispatchQueue.main.async {
                self.reading = false
                guard self.followGarageBand else { return }
                if let key = key {
                    let newScale = key.minor ? 2 : 1
                    if key.root != self.root || newScale != self.scale {
                        self.releaseAll()
                        self.root = key.root
                        self.scale = newScale
                    }
                    self.syncNote = "following GarageBand"
                } else {
                    self.syncNote = "GarageBand key not found (press D)"
                }
                self.needsDisplay = true
            }
        }
    }

    func dumpGarageBand() {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("garageband-ax.txt")
        let text = GarageBand.strings()?.joined(separator: "\n") ?? "GarageBand is not running"
        try? text.write(to: url, atomically: true, encoding: .utf8)
        syncNote = "saved garageband-ax.txt in your home folder"
    }

    private func record(_ size: Double) {
        if softSamples.count < 5 {
            softSamples.append(size)
        } else {
            hardSamples.append(size)
        }
        guard hardSamples.count == 5 else { return }
        let soft = softSamples.sorted()[2], hard = hardSamples.sorted()[2]   // medians
        calibrating = false
        if hard > soft + 0.05 {
            softSize = soft
            hardSize = hard
            UserDefaults.standard.set(soft, forKey: "soft2")
            UserDefaults.standard.set(hard, forKey: "hard2")
            print(String(format: "Calibrated: soft %.2f, hard %.2f", soft, hard))
        } else {
            print("Soft and hard taps were too similar. Press K and try again.")
        }
    }

    private func click(down: Bool) {
        if down {
            // The finger pressing down is the one with the largest contact.
            let waiting = fingers.filter { !$0.value.rejected && $0.value.notes.isEmpty }
            guard let id = waiting.max(by: { $0.value.size < $1.value.size })?.key,
                  var f = fingers[id] else { return }
            f.peak = f.size
            f.start = ProcessInfo.processInfo.systemUptime
            play(&f)
            fingers[id] = f
        } else {
            for id in Array(fingers.keys) {
                guard let playing = fingers[id]?.notes, !playing.isEmpty else { continue }
                fingers[id]?.notes = []
                stop(playing, ignoring: id)
            }
            midi.bend(8192)
        }
        needsDisplay = true
    }

    private func addRipple(at point: CGPoint, strength: CGFloat) {
        ripples.append(Ripple(at: point, strength: strength))
        guard animation == nil else { return }
        animation = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            let now = ProcessInfo.processInfo.systemUptime
            self.ripples.removeAll { now - $0.start > 0.45 }
            if self.ripples.isEmpty { timer.invalidate(); self.animation = nil }
            self.needsDisplay = true
        }
    }

    override func pressureChange(with event: NSEvent) {
        if choosingChords || mouseMode { return }
        if clickToPlay && !editing {
            let down = event.stage >= 1
            if down != pressed { pressed = down; click(down: down) }
            return
        }
        guard modulationOn else { return }
        let amount = event.stage >= 2 ? 1 : (event.stage == 1 ? event.pressure : 0)
        midi.modWheel(Int(amount * 127))
    }

    func releaseAll() {
        stopPreview()
        for f in fingers.values { for n in f.notes { midi.noteOff(n) } }
        fingers.removeAll()
        midi.bend(8192)
        midi.modWheel(0)
        sustaining = false
        midi.sustain(false)
        pressed = false
        needsDisplay = true
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {                                   // Space
            sustaining = false
            midi.sustain(false)
            needsDisplay = true
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { NSApp.terminate(nil); return }   // Esc
        if event.keyCode == 48 { if !event.isARepeat { toggleMouseMode() }; return }   // Tab
        if editing && [51, 125, 126].contains(Int(event.keyCode)) {
            if let i = selected, custom.indices.contains(i) {
                if event.keyCode == 51 { custom.remove(at: i); selected = nil; drag = nil }
                else { custom[i].semitone += event.keyCode == 126 ? 1 : -1; custom[i].chord = [] }
                saveCustom()
                needsDisplay = true
            }
            return
        }
        if event.isARepeat { return }
        if choosingChords {                     // only Return, C, Delete and octave work here
            if [36, 76].contains(Int(event.keyCode)) || event.charactersIgnoringModifiers?.lowercased() == "c" {
                finishChoosing()
            } else if event.keyCode == 51 {
                press(.keyDefault)
            } else if event.charactersIgnoringModifiers?.lowercased() == "z" {
                stopPreview(); baseNote = max(24, baseNote - 12)
            } else if event.charactersIgnoringModifiers?.lowercased() == "x" {
                stopPreview(); baseNote = min(96, baseNote + 12)
            }
            needsDisplay = true
            return
        }
        if let key = event.charactersIgnoringModifiers?.lowercased() { handleKey(key) }
    }

    private func handleKey(_ key: String) {
        switch key {
        case " ": sustaining = true; midi.sustain(true)
        case "v": curve = (curve + 1) % curves.count
        case "s": if followGarageBand { toggleFollow() }; releaseAll(); scale = (scale + 1) % scales.count
        case "r": if followGarageBand { toggleFollow() }; releaseAll(); root = (root + 1) % 12
        case "l": releaseAll(); editing = false; drag = nil; layoutIndex = (layoutIndex + 1) % layoutNames.count
        case "g": releaseAll(); toggleFollow()
        case "c":
            releaseAll()
            if followGarageBand { toggleFollow() }
            if editing { saveCustom(); editing = false; drag = nil; selected = nil }
            layoutIndex = 2
            choosingChords = true
            pickingPad = nil
            touching = []
        case "p":
            releaseAll()
            aimMode.toggle()
            UserDefaults.standard.set(aimMode, forKey: "aim")
        case "f": window?.toggleFullScreen(nil)
        case "d": dumpGarageBand()
        case "e":
            releaseAll()
            if editing { saveCustom() }
            editing.toggle()
            drag = nil
            selected = nil
            if editing {
                if custom.isEmpty {                       // start from the layout on screen
                    custom = layoutIndex == 3 ? pianoRow(y: 0, height: 1, offset: 0) : zones
                }
                layoutIndex = 3
            }
        case "n" where editing:
            custom.append(Zone(x: min(0.875, Double(lastTouch.x)), y: min(0.6, Double(lastTouch.y)),
                               w: 0.125, h: 0.4, semitone: 0))
            selected = custom.count - 1
            saveCustom()
        case "+", "=": releaseAll(); midi.transpose = min(12, midi.transpose + 1)
        case "-", "_": releaseAll(); midi.transpose = max(-12, midi.transpose - 1)
        case "0": releaseAll(); midi.transpose = 0
        case "z": releaseAll(); baseNote = max(24, baseNote - 12)
        case "x": releaseAll(); baseNote = min(96, baseNote + 12)
        case "k": calibrating = true; softSamples = []; hardSamples = []
        case "m": modulationOn.toggle(); midi.modWheel(0)
        default: break
        }
        needsDisplay = true
    }

    private func text(_ s: String, at p: NSPoint, color: NSColor, size: CGFloat = 14) {
        s.draw(at: p, withAttributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color
        ])
    }

    // The largest rectangle with the trackpad's proportions that fits between the two text bars.
    private var padRect: NSRect {
        let area = bounds.insetBy(dx: 20, dy: 46)
        var width = area.width, height = width / trackpadAspect
        if height > area.height { height = area.height; width = height * trackpadAspect }
        return NSRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    }

    private func place(_ p: CGPoint, in pad: NSRect) -> NSPoint {
        return NSPoint(x: pad.minX + p.x * pad.width, y: pad.minY + p.y * pad.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let pad = padRect, scaleUp = max(1, pad.width / 800)
        let all = zones
        let sounding = Set(fingers.values.filter { !$0.notes.isEmpty }.compactMap { $0.zone })
        var aimed = Set<Int>()
        if clickToPlay && !editing {
            for f in fingers.values where !f.rejected && f.notes.isEmpty {
                if let i = all.lastIndex(where: { $0.rect.contains(f.position) }) { aimed.insert(i) }
            }
        }
        let octave = baseNote / 12 - 1
        let white = NSColor(white: 0.97, alpha: 1), black = NSColor(white: 0.12, alpha: 1)

        NSColor(white: 0.17, alpha: 1).setFill()
        bounds.fill()

        // The trackpad
        let corner = 22 * scaleUp
        let outline = NSBezierPath(roundedRect: pad.insetBy(dx: -7, dy: -7),
                                   xRadius: corner + 7, yRadius: corner + 7)
        NSColor(white: 0.45, alpha: 1).setFill()
        outline.fill()

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: pad, xRadius: corner, yRadius: corner).addClip()
        NSColor.darkGray.setFill()
        pad.fill()
        if choosingChords { drawChordButtons(in: pad, scaleUp: scaleUp) }
        for (i, z) in all.enumerated() where !choosingChords {
            let rect = NSRect(x: pad.minX + CGFloat(z.x) * pad.width, y: pad.minY + CGFloat(z.y) * pad.height,
                              width: CGFloat(z.w) * pad.width, height: CGFloat(z.h) * pad.height)
            var fill = z.dark ? black : white
            if aimed.contains(i) { fill = NSColor.systemOrange.withAlphaComponent(1) }
            if sounding.contains(i) { fill = NSColor.systemTeal }
            fill.setFill()
            rect.fill()
            (editing && selected == i ? NSColor.systemRed : NSColor.gray).setStroke()
            let border = NSBezierPath(rect: rect)
            border.lineWidth = editing && selected == i ? 4 : 1
            border.stroke()

            let n = notes(for: z)[0]
            var label = noteNames[(n + 120) % 12]
            if z.chord.isEmpty { label += z.dark ? "" : "\(n / 12 - 1)" }
            else { label += chordTypes.first { $0.intervals == z.chord }?.suffix ?? "" }
            let locked = z.chord.isEmpty && n != baseNote + z.semitone
            text(label, at: NSPoint(x: rect.minX + 8, y: rect.minY + (z.dark ? 8 : 20)),
                 color: locked ? .gray : (z.dark ? .white : .black), size: (z.dark ? 13 : 20) * scaleUp)
        }
        let now = ProcessInfo.processInfo.systemUptime
        for r in ripples {
            let age = CGFloat((now - r.start) / 0.45)
            guard age < 1 else { continue }
            let c = place(r.at, in: pad)
            let radius = (16 + age * (30 + 90 * r.strength)) * scaleUp
            let ring = NSBezierPath(ovalIn: NSRect(x: c.x - radius, y: c.y - radius,
                                                   width: radius * 2, height: radius * 2))
            ring.lineWidth = (2 + 6 * r.strength) * scaleUp
            NSColor.systemOrange.withAlphaComponent(1 - age).setStroke()
            ring.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()

        // Fingers, each with a bubble naming its note
        for f in fingers.values {
            let c = place(f.position, in: pad)
            let radius = 11 * scaleUp
            (f.rejected ? NSColor.systemRed : NSColor.systemOrange).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - radius, y: c.y - radius,
                                        width: radius * 2, height: radius * 2)).fill()
            if f.rejected || editing { continue }

            var label = ""
            if let n = f.notes.first {
                label = "\(noteNames[n % 12])\(n / 12 - 1)   \(f.velocity)"
            } else if clickToPlay, let z = all.last(where: { $0.rect.contains(f.position) }) {
                let n = notes(for: z)[0]
                label = "\(noteNames[(n + 120) % 12])\(n / 12 - 1)   click"
            }
            if label.isEmpty { continue }
            let font = NSFont.systemFont(ofSize: 15 * scaleUp, weight: .bold)
            let size = label.size(withAttributes: [.font: font])
            var bubble = NSRect(x: c.x - size.width / 2 - 10, y: c.y + radius + 12,
                                width: size.width + 20, height: size.height + 8)
            if bubble.maxY > bounds.maxY - 28 { bubble.origin.y = c.y - radius - 12 - bubble.height }
            NSColor(white: 0.05, alpha: 0.9).setFill()
            NSBezierPath(roundedRect: bubble, xRadius: 8, yRadius: 8).fill()
            label.draw(at: NSPoint(x: bubble.minX + 10, y: bubble.minY + 4),
                       withAttributes: [.font: font, .foregroundColor: NSColor.white])
        }

        let scaleText = scale == 0 ? "off" : "\(noteNames[root]) \(scales[scale].name)"
        var info = "Octave \(octave)   +/- Transpose \(midi.transpose > 0 ? "+" : "")\(midi.transpose)   P: \(aimMode ? "aim, then click" : "tap to play")"
        info += "   V: \(curves[curve].name)   S: \(scaleText)"
        info += "   Space sustain\(sustaining ? " ON" : "")"
        info += "   M mod: \(modulationOn ? "on" : "off")"
        text(info, at: NSPoint(x: 10, y: bounds.maxY - 22), color: .white, size: 12)
        var status = "\(lastHit)   L: \(layoutNames[layoutIndex])   F full screen   C chords   G/E/K   Tab mouse   Esc quit   \(syncNote)"
        if editing { status = "EDIT: drag zone, top-right corner resizes. N new, Delete, Up/Down note, E done" }
        if choosingChords {
            status = pickingPad == nil
                ? "CHORDS: tap a pad to change it. Tap Done or press Return to play"
                : "Pad \(pickingPad! + 1): tap a note and a chord type, then OK"
        }
        if calibrating {
            status = softSamples.count < 5
                ? "Tap SOFTLY: \(softSamples.count)/5"
                : "Tap HARD: \(hardSamples.count)/5"
        }
        if mouseMode { status = "MOUSE MODE: use the menus, then press Tab to play again" }
        text(status, at: NSPoint(x: 10, y: 8), color: .white, size: 12)
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var window: NSWindow!
    var view: KeyboardView!

    // MARK: Menus

    func buildMenus() -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let sub = NSMenu(title: title)
            item.submenu = sub
            bar.addItem(item)
            return sub
        }
        @discardableResult
        func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ value: String? = nil, key: String = "") -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            item.representedObject = value
            return item
        }
        func choices(_ menu: NSMenu, _ title: String, _ setting: String, _ names: [String]) {
            let item = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let sub = NSMenu(title: title)
            for (i, name) in names.enumerated() { add(sub, name, #selector(chooseValue(_:)), "\(setting) \(i)") }
            item.submenu = sub
        }
        let key = #selector(menuKey(_:))

        let main = menu("MacBoard")
        add(main, "About MacBoard", #selector(showAbout(_:)))
        add(main, "Check for Updates\u{2026}", #selector(checkForUpdates(_:)), key: "u")
        main.addItem(NSMenuItem.separator())
        let quit = main.addItem(withTitle: "Quit MacBoard", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp

        // Plain keys are named in the titles: as menu shortcuts they would bypass the view.
        let play = menu("Play")
        choices(play, "Layout  (L)", "layout", ["One row", "Two rows", "Chord pads", "Custom"])
        add(play, "Edit Custom Layout  (E)", key, "e")
        play.addItem(NSMenuItem.separator())
        choices(play, "Scale Lock  (S)", "scale", scales.map { $0.name.capitalized })
        choices(play, "Root Note  (R)", "root", noteNames)
        add(play, "Octave Up  (X)", key, "x")
        add(play, "Octave Down  (Z)", key, "z")
        add(play, "Transpose Up  (+)", key, "+")
        add(play, "Transpose Down  (-)", key, "-")
        add(play, "Reset Transpose  (0)", key, "0")
        play.addItem(NSMenuItem.separator())
        choices(play, "Velocity Curve  (V)", "curve", curves.map { $0.name.capitalized })
        add(play, "Calibrate Tap Strength  (K)", key, "k")
        add(play, "Vibrato on Hard Press  (M)", key, "m")
        add(play, "Aim, Then Click  (P)", key, "p")

        let chords = menu("Chords")
        add(chords, "Choose My Chords  (C)", key, "c")
        add(chords, "Reset to the Key's Chords\u{2026}", #selector(confirmResetChords(_:)))
        chords.addItem(NSMenuItem.separator())
        add(chords, "Follow GarageBand Key  (G)", key, "g")

        let display = menu("View")
        add(display, "Full Screen  (F)", key, "f")
        add(display, "Use Trackpad as Mouse  (Tab)", #selector(menuMouseMode(_:)))

        let help = menu("Help")
        add(help, "User Guide", #selector(openGuide(_:)))
        add(help, "Report a Problem", #selector(reportProblem(_:)))
        help.addItem(NSMenuItem.separator())
        add(help, "About the Developer", #selector(showDeveloper(_:)))
        NSApp.helpMenu = help
        return bar
    }

    private func setting(of item: NSMenuItem) -> (name: String, value: Int)? {
        let parts = (item.representedObject as? String)?.split(separator: " ") ?? []
        guard parts.count == 2, let value = Int(parts[1]) else { return nil }
        return (String(parts[0]), value)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        var on = false
        if let s = setting(of: item) {
            on = view.isChosen(s.name, s.value)
        } else if let key = item.representedObject as? String {
            on = (key == "g" && view.followGarageBand) || (key == "m" && view.modulationOn)
                || (key == "p" && view.aimMode) || (key == "e" && view.editing) || (key == "c" && view.choosingChords)
        } else if item.action == #selector(menuMouseMode(_:)) {
            on = view.mouseMode
        }
        item.state = on ? .on : .off
        return true
    }

    @objc func menuKey(_ item: NSMenuItem) {
        if let key = item.representedObject as? String { view.command(key) }
    }
    @objc func chooseValue(_ item: NSMenuItem) {
        if let s = setting(of: item) { view.choose(s.name, s.value) }
    }
    @objc func menuMouseMode(_ sender: Any?) { view.toggleMouseMode() }

    @objc func confirmResetChords(_ sender: Any?) {
        let answer = alert("Reset your chords?", "The eight pads go back to the chords of the key. Your own chords are removed.",
                           ["Reset", "Cancel"])
        if answer == .alertFirstButtonReturn { view.resetChords() }
    }

    @objc func openGuide(_ sender: Any?) { openPage("https://github.com/PraveenRamR/MacBoard#readme") }
    @objc func reportProblem(_ sender: Any?) { openPage("https://github.com/PraveenRamR/MacBoard/issues/new") }

    @objc func showAbout(_ sender: Any?) {
        let credits = NSAttributedString(string: "Play your MacBook trackpad as a MIDI keyboard.\nMade by Praveen Ram Ramasubramani.",
                                         attributes: [.font: NSFont.systemFont(ofSize: 11),
                                                      .foregroundColor: NSColor.labelColor])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc func showDeveloper(_ sender: Any?) {
        let answer = alert("Praveen Ram Ramasubramani", "Developer of MacBoard.",
                           ["GitHub", "X", "Close"])
        if answer == .alertFirstButtonReturn { openPage("https://github.com/PraveenRamR") }
        if answer == .alertSecondButtonReturn { openPage("https://x.com/praveenram08") }
    }

    private func openPage(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    // MARK: Updates
    // Asks GitHub for the newest release, at most once a day unless the user asks.
    private let latestRelease = URL(string: "https://api.github.com/repos/PraveenRamR/MacBoard/releases/latest")!
    private let releasePage = URL(string: "https://github.com/PraveenRamR/MacBoard/releases/latest")!

    @objc func checkForUpdates(_ sender: Any?) { checkForUpdates(askedByUser: true) }

    private func checkForUpdates(askedByUser: Bool) {
        let now = Date().timeIntervalSince1970
        if !askedByUser && now - UserDefaults.standard.double(forKey: "lastUpdateCheck") < 86_400 { return }
        guard let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else { return }

        var request = URLRequest(url: latestRelease, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let tag = json?["tag_name"] as? String
            DispatchQueue.main.async {
                guard let tag = tag else {
                    if askedByUser { _ = self.alert("Could not check for updates", "Check your internet connection and try again.", ["OK"]) }
                    return
                }
                UserDefaults.standard.set(now, forKey: "lastUpdateCheck")
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                if latest.compare(current, options: .numeric) == .orderedDescending {
                    let assets = json?["assets"] as? [[String: Any]] ?? []
                    let link = assets.first { $0["name"] as? String == "MacBoard.dmg" }?["browser_download_url"] as? String
                    let dmg = link.flatMap(URL.init(string:))
                    if let dmg = dmg, dmg.scheme == "https", dmg.host == "github.com", self.canReplaceItself {
                        let answer = self.alert("MacBoard \(latest) is available",
                                                "You have version \(current). MacBoard can download it, install it and reopen.",
                                                ["Update", "Later"])
                        if answer == .alertFirstButtonReturn { self.install(dmg, newerThan: current) }
                    } else {
                        let answer = self.alert("MacBoard \(latest) is available",
                                                "You have version \(current). Download the new one, quit MacBoard and drag it into Applications.",
                                                ["Download", "Later"])
                        if answer == .alertFirstButtonReturn { NSWorkspace.shared.open(self.releasePage) }
                    }
                } else if askedByUser {
                    _ = self.alert("MacBoard is up to date", "Version \(current) is the newest one.", ["OK"])
                }
            }
        }.resume()
    }

    // MARK: Installing an update

    private var updating = false

    // False when run from the disk image, from a temporary copy made by macOS,
    // or from a folder this user cannot write to.
    private var canReplaceItself: Bool {
        let app = Bundle.main.bundlePath
        return app.hasSuffix(".app") && !app.hasPrefix("/Volumes/") && !app.contains("/AppTranslocation/")
            && FileManager.default.isWritableFile(atPath: (app as NSString).deletingLastPathComponent)
    }

    private struct UpdateError: LocalizedError { let errorDescription: String? }

    private func install(_ dmg: URL, newerThan current: String) {
        if updating { return }
        updating = true
        window.title = "MacBoard: downloading the update\u{2026}"
        URLSession.shared.downloadTask(with: dmg) { file, response, error in
            do {
                guard let file = file, (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw UpdateError(errorDescription: error?.localizedDescription ?? "The download failed.")
                }
                try self.replaceApp(with: file, newerThan: current)
                DispatchQueue.main.async { self.relaunch() }
            } catch {
                DispatchQueue.main.async {
                    self.updating = false
                    self.window.title = "MacBoard"
                    let answer = self.alert("The update could not be installed", error.localizedDescription,
                                            ["Open download page", "Cancel"])
                    if answer == .alertFirstButtonReturn { NSWorkspace.shared.open(self.releasePage) }
                }
            }
        }.resume()
    }

    private func replaceApp(with dmg: URL, newerThan current: String) throws {
        let files = FileManager.default
        let installed = Bundle.main.bundleURL
        // A working folder on the same disk as the app, so that the swap is a single step.
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: installed, create: true)
        let mount = work.appendingPathComponent("disk")
        try files.createDirectory(at: mount, withIntermediateDirectories: true)
        try run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-mountpoint", mount.path])
        defer {
            try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"])
            try? files.removeItem(at: work)
        }
        let staged = work.appendingPathComponent("MacBoard.app")
        try run("/usr/bin/ditto", [mount.appendingPathComponent("MacBoard.app").path, staged.path])
        try checkSignature(of: staged)
        let version = Bundle(url: staged)?.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        guard version.compare(current, options: .numeric) == .orderedDescending else {
            throw UpdateError(errorDescription: "The downloaded app is not newer than this one.")
        }
        _ = try files.replaceItemAt(installed, withItemAt: staged)
    }

    // The new app must be intact and satisfy this app's own signing requirement:
    // the same identifier, signed with the same certificate.
    private func checkSignature(of app: URL) throws {
        var me: SecCode?
        var myFiles: SecStaticCode?
        var requirement: SecRequirement?
        var new: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        guard SecCodeCopySelf([], &me) == errSecSuccess, let running = me,
              SecCodeCopyStaticCode(running, [], &myFiles) == errSecSuccess, let mine = myFiles,
              SecCodeCopyDesignatedRequirement(mine, [], &requirement) == errSecSuccess, let same = requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &new) == errSecSuccess, let candidate = new,
              SecStaticCodeCheckValidity(candidate, flags, same) == errSecSuccess else {
            throw UpdateError(errorDescription: "The download is not signed by MacBoard's certificate, so it was not installed.")
        }
    }

    private func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw UpdateError(errorDescription: "\((tool as NSString).lastPathComponent) failed.")
        }
    }

    // Waits for this copy to quit, then opens the new one.
    private func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$1\"",
                             String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        try? process.run()
        NSApp.terminate(nil)
    }

    // Shows an alert with the pointer free and the trackpad not playing.
    private func alert(_ title: String, _ text: String, _ buttons: [String]) -> NSApplication.ModalResponse {
        view.releaseAll()
        view.unlockCursor()
        view.paused = true
        let box = NSAlert()
        box.messageText = title
        box.informativeText = text
        for button in buttons { box.addButton(withTitle: button) }
        let answer = box.runModal()
        view.paused = false
        return answer
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Read the trackpad first, so that the window can take its proportions.
        let trackpadFound = startTrackpad()
        let frame = NSRect(x: 0, y: 0, width: 900, height: 860 / trackpadAspect + 92)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "MacBoard"
        view = KeyboardView(frame: frame)
        window.contentView = view
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        onFrame = { [weak self] contacts in self?.view.handle(contacts) }
        if !trackpadFound { print("Could not read the trackpad on this macOS version.") }
        window.collectionBehavior = [.fullScreenPrimary]
        NSApp.activate(ignoringOtherApps: true)
        checkForUpdates(askedByUser: false)
    }

    func applicationWillResignActive(_ notification: Notification) {
        view?.mouseMode = false
        view?.saveSettings()
        view?.releaseAll()
        view?.unlockCursor()
        view?.needsDisplay = true
    }
    func applicationWillTerminate(_ notification: Notification) {
        view?.saveSettings()
        view?.releaseAll()
        view?.unlockCursor()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)

app.mainMenu = delegate.buildMenus()
app.run()
