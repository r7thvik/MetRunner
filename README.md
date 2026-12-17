# MetRunner beta v0.2

by Rithvik Akasam

A native SwiftUI rehearsal metronome for iPhone, iOS 18 or later. No packages, accounts or network connection required.

## Run

1. Open `MetRunner.xcodeproj` in Xcode. The verified toolchain was Xcode 27.2.
2. Select the **MetRunner** scheme and an iPhone simulator. Press **⌘R**.
3. For a physical iPhone, connect and unlock it, select the MetRunner target under **Signing & Capabilities**, choose your team, and use a unique bundle ID if prompted. Select the phone as the destination and press **⌘R**. Follow any device pairing or Developer Mode prompts.
4. Check the output at the bottom of the screen. Tap it to choose an iOS route, set levels and play a **Test click**. Start with low device volume. Test again after connecting or changing speakers.

If Xcode reports missing types such as `Audio`, `Score`, or `Library`, open the top-level `MetRunner.xcodeproj` from the full project folder. The app target compiles the Swift files in `MetRunner/` together. Select the shared **MetRunner** scheme, then use **Product → Clean Build Folder** and build again.



## Click sound

**Drumline** is the default. The normal and accent WAVs are the MuseScore Drumline emulation of the BOSS DB-90, from MuseScore General 0.2.1. See [credits and license](MetRunner/Drumline-LICENSE.txt). Subdivisions reuse the normal sample with a separate level. **Playback → Click mix → Sound** also offers Beep, Woodblock and Cowbell. **Test click** plays an accent followed by a regular beat.

## Click patterns

- Open a measure and tap a numbered square to cycle through black (off), white (click) and lime (accent). **All clicks** clears accents and mutes in that measure. Use the **Edit beat** slider in **Gradual** mode to select a beat without changing its click sound. Tap a tempo label for the dial, or tap its number to type.
- **Add measures** and the first bar of a new set inherit the preceding measure’s meter and clicks in that part. Earlier bars stay unchanged. New bars inherit the running tempo without copying tempo instructions or cues.
- Tap the count-in on the home screen to edit its squares. Starts, loops and cue re-entries use the first positions of the same eight-beat pattern. Shortening the count preserves later positions. Off silences the number and click while time continues.
- **Accent** temporarily forces every playback beat and subdivision to sound accented, including muted beats. Count-ins and silent cue waits are unaffected. Tap again to hear the saved patterns. The override resets on relaunch.

## Rehearse

- The editable **SAMPLE** show opens on first launch. **Set 1 → 2** has 17 counts. **Set 3 → 4** starts at m. 5 beat 3, accented at 144 BPM during a 120→156 ramp. Part 1 ends after m. 6. Measure numbers restart at 1 in each part. Part 2 begins with two measures of 7/8 grouped 3+2+2. At ♩ = 168 each eighth-note click is 178.57 ms apart and each bar lasts 1.25 seconds. Free time precedes Part 2, m. 3.
- Tap a set name or its play button to start from that set. Expand the set and tap the triangle beside any measure to start there. For split measures, each triangle starts on the first beat of its fragment. For a single set, open its menu and choose **Play this set only**.
- Each part defaults to **Stop**. At **End of Part 1**, tap **Advance to Part 2** to resume. To play straight through, tap **Stop** beside the part name and choose **Continue**. The show saves this choice for each part. Written cues still apply.
- Open **Loop** to choose an inclusive range by part, set, measure and beat. Leave looping off for one pass. Tap the measure number during playback to jump within the rep. Closing the picker resumes playback.
- During playback, choose **Measure** or **Set** to follow the current beat within that measure or drill set. The choice is saved. Count-in beats flash blue. In **Measure**, a lime line marks each set start. In **Set**, a lime line marks each measure start. Counts flash lime for accents, white for clicks and light gray for silent beats. Muting output keeps the visual beat running.
- Tap the MetRunner logo to open saved shows. Tap **New show**, enter a name, choose the starting tempo and save. Parts start with **Part 1** and default to **Part 2**, **Part 3** and so on. Tap the show title to switch shows. Its options menu handles renaming, duplication, export and import. Save to Files or share an editable JSON copy. Imported files open as new shows. Local edits save automatically. Export a backup before deleting the app.
- Expand a set and tap a measure to edit it. BPM refers to quarter notes. The click unit sets the marching pulse, click spacing and drill count. Use **Counts as measures** to give one combined bar a range of measure numbers. **Split at beat** creates a new set without moving any musical events. **Join previous set** removes a boundary. Press and hold a measure’s three dots on the home screen, then drag it to another measure in the same set. Tap the dots to edit, duplicate or delete.
- Turn the dial under the lime pointer, tap a tick or use − / + to set 20–320 BPM in one-BPM steps for the show, a beat, a ramp endpoint or the quick metronome. Relative changes use a signed dial and clamp the resulting tempo to 20–320 BPM before rehearsal scaling. Quick metronome also supports **Tap tempo**. Its **Accents only** switch plays the accent on every beat. The switch is independent of the show’s **Accent** control and resets on app relaunch.
- Tempo is linear in beat position. A ramp of six beats reaches its target six intervals after its start. New or edited ramps fit within the remaining beats of the measure. Subdivisions divide each interval evenly. A new marking replaces any active ramp.
- Fermata plays the marked pulse without subdivisions, then holds. Free time waits before its pulse, including on a direct start. **Advance** uses the cue's own count at the destination tempo. At the end of an unlooped selection there is no following beat, so advancing a final fermata ends the rep.
- Spoken counts use a local English system voice, rendered to samples before starting. If speech is unavailable, choose clicks. The app keeps the display awake during playback and stops on backgrounding, interruption or route loss. Check the route before restarting. An external radio link downstream of iOS is invisible to the app.

## Reproduce checks

From this folder in Terminal, run the portable score and PCM checks.

```sh
swiftc -O MetRunner/Score.swift MetRunner/Transport.swift Tests/main.swift -o /tmp/metrunner-check
/tmp/metrunner-check
```

In Xcode, select an iPhone simulator and press **⌘U** for UI automation. The test uses a separate temporary show library. To exercise audio and simulated loss notifications, run a Debug simulator build with the launch argument `--verify`. This plays audio. Results and screenshots are written to the simulator app's Documents directory. Remove the argument for normal use.

## Verification limits

The offline check compares all 28 Drumline hits in four bars of 7/8 against the source WAVs. A separate timing test uses Beep to detect onsets and scans one hour of mono 48 kHz PCM in 509-frame blocks. At ♩ = 137 with two subdivisions per eighth note in a looping 7/8 bar, it detected all 32,880 onsets. Maximum absolute deviation from ideal time was 0.4964 samples (10.34 µs). This bounds the tested render schedule only. The visual pulse reads the render cursor and does not compensate for downstream buffering.

Simulator testing covers transport, spoken count preparation, cue holds, local persistence, the share sheet, JSON round-trip and injected route-loss and interruption notifications. Physical speaker disconnects, Bluetooth or wired switching, speech intelligibility over the horn, extended live playback and tower-to-field latency remain unmeasured. For the field test, record a common reference and the field signal simultaneously on two synchronized channels. Report sample offset divided by recording rate, microphone distance, output route and the spread across repeated clicks. Include the first click after a long hold.
