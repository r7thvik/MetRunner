import Foundation
import AVFAudio
import Synchronization

enum Tone: String, Codable, CaseIterable { case drumline = "Drumline", beep = "Beep", wood = "Woodblock", bell = "Cowbell" }
enum CountVoice: String, Codable, CaseIterable { case clicks = "Clicks", speech = "Spoken", both = "Both" }

struct Options: Codable, Equatable {
    var speed = 100
    var count = 4
    var startCount = true
    var loop = false
    var loopCount = false
    var voice = CountVoice.clicks
    var tone = Tone.drumline
    var accent = 0.83
    var regular = 0.62
    var subdivision = 0.35
    var countPattern: [Stress]?
    var scale: Double { Double(speed) / 100 }

    func countStress(_ index: Int) -> Stress {
        if let countPattern, countPattern.indices.contains(index) { return countPattern[index] }
        return index == 0 ? .accent : .regular
    }

    mutating func cycleCount(_ index: Int) {
        var pattern = (0..<8).map(countStress)
        pattern[index] = pattern[index].next
        countPattern = pattern
    }
}

struct Rep {
    let score: Score
    let range: Range<Int>
    var options: Options
    var accentAll = false
    var first: Int { range.lowerBound }
    var end: Int { range.upperBound }
    // Display the full musical position even when playback starts mid-set.
    func beats(_ display: Display, bySet: Bool) -> (current: Int, total: Int, flash: Stress?) {
        let pulse = score.pulses[display.index]
        let counting = display.count > 0
        let stress = counting ? options.countStress(display.count - 1) : (accentAll ? Stress.accent : pulse.beat.stress)
        let flash = display.flash ? stress : nil
        if counting { return (display.count, display.total, flash) }
        if bySet, let span = score.spans[pulse.setID] {
            return (display.index - span.lowerBound + 1, span.count, flash)
        }
        return (pulse.number, pulse.meter.pulses, flash)
    }

    var needsSpeech: Bool {
        guard options.voice != .clicks,
              let firstSpoken = (0..<8).first(where: { options.countStress($0) != .mute }) else { return false }
        return (options.count > firstSpoken && (options.startCount || (options.loop && options.loopCount))) ||
            score.pulses[range].contains { $0.beat.cue != .none && $0.beat.reentry > firstSpoken }
    }
}

struct Display: Equatable {
    enum Hold: Int { case none, cue, part }
    var index = 0
    var count = 0
    var total = 0
    var hold = Hold.none
    var holdID = 0
    var waiting: Bool { hold != .none }
    var finished = false
    var flash = false
    var packed: Int {
        (holdID << 28) | (index << 12) | (total << 8) | (count << 4) | (hold.rawValue << 2) | (finished ? 2 : 0) | (flash ? 1 : 0)
    }
    init(index: Int) { self.index = index }
    init(packed: Int) {
        // Validated scores have at most 60,000 pulses.
        index = (packed >> 12) & 0xffff
        holdID = packed >> 28
        total = (packed >> 8) & 15
        count = (packed >> 4) & 15
        hold = Hold(rawValue: (packed >> 2) & 3) ?? .none
        finished = packed & 2 != 0
        flash = packed & 1 != 0
    }
}

// Mutable timing state belongs exclusively to the audio callback.
final class Transport {
    let paused = Atomic(false)
    let muted = Atomic(false)
    let stopped = Atomic(false)
    private let advance = Atomic(0)

    func requestAdvance(for display: Display) {
        guard display.waiting else { return }
        advance.store(display.holdID, ordering: .releasing)
    }
    private let snapshot = Atomic(0)
    var display: Display { Display(packed: snapshot.load(ordering: .acquiring)) }

    private let rep: Rep
    private let rate: Double
    private let clicks: [[Float]]
    private let words: [[Float]]
    private var state: Display
    private var frame = 0
    private var deadline = 0.0
    private var sub = 0
    private var started = false
    private var freePassed = false
    private var sample = 0
    private var word = -1
    private var sound = -1
    private var flashUntil = 0

    // Decode once before playback. Both files share the render node's mono 48 kHz format.
    private static let drumline = Result {
        try ["Drumline-Normal", "Drumline-Accent"].map { name -> [Float] in
            #if os(macOS)
            let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: name + ".wav")
            #else
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else {
                throw CocoaError(.fileNoSuchFile)
            }
            #endif
            let file = try AVAudioFile(forReading: url)
            let format = file.processingFormat
            guard format.sampleRate == 48000, format.channelCount == 1, (1...48000).contains(file.length),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
                  let samples = buffer.floatChannelData?[0] else { throw CocoaError(.fileReadCorruptFile) }
            try file.read(into: buffer)
            return Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
        }
    }

    init(_ rep: Rep, rate: Double, words: [[Float]] = [], startAt: Int? = nil) throws {
        self.rep = rep
        self.rate = rate
        let o = rep.options
        // In spoken-only mode the number carries the accent instead of a click.
        self.words = words.enumerated().map { index, samples in
            guard o.voice == .speech, o.countPattern != nil, o.countStress(index) == .accent else { return samples }
            return samples.map { $0 * 1.25 }
        }
        clicks = try [o.regular, o.accent, o.subdivision].enumerated().map { type, gain in
            let waveform: (Double, Double) -> Double
            switch o.tone {
            case .drumline:
                let source = try Self.drumline.get()[type == 1 ? 1 : 0]
                // Leave room for a simultaneous spoken count at full accent level.
                return source.map { $0 * Float(gain * 0.60) }
            case .beep: waveform = { x, t in cos(3100 * x) * exp(-80 * t) }
            case .wood: waveform = { x, t in (0.68 * cos(920 * x) + 0.32 * cos(2670 * x)) * exp(-112 * t) }
            case .bell: waveform = { x, t in (0.45 * cos(550 * x) + 0.35 * cos(836 * x) + 0.2 * cos(3300 * x)) * exp(-49 * t) }
            }
            let pitch = [1.0, 1.27, 0.85][type]
            return (0..<Int(rate * 0.075)).map { i -> Float in
                let t = Double(i) / rate
                let x = 2 * Double.pi * pitch * t
                return Float(waveform(x, t) * gain * 0.48)
            }
        }
        state = Display(index: startAt ?? rep.first)
        state.total = o.startCount ? o.count : 0
        snapshot.store(state.packed, ordering: .releasing)
    }

    private func nextBeat(count: Int? = nil) {
        state.index += 1
        if state.index == rep.end {
            if !rep.options.loop {
                state.index -= 1
                state.finished = true
                return
            }
            state.index = rep.first
            if count == nil && rep.options.loopCount { state.total = rep.options.count }
        }
        if let count { state.total = count }
        started = false
        sub = 0
    }

    private func hold(_ reason: Display.Hold) {
        state.holdID += 1
        state.hold = reason
    }

    private func event() {
        let o = rep.options
        let pulses = rep.score.pulses

        if state.waiting {
            guard advance.exchange(0, ordering: .acquiringAndReleasing) == state.holdID else { return }
            let atPartEnd = state.hold == .part
            state.hold = .none
            deadline = Double(frame)
            let beat = pulses[state.index].beat
            if atPartEnd || beat.cue == .fermata {
                nextBeat(count: beat.cue == .fermata ? beat.reentry : 0)
                // A free-time marker on the next downbeat shares the part's Advance.
                if atPartEnd && pulses[state.index].beat.cue == .free {
                    state.total = pulses[state.index].beat.reentry
                    freePassed = true
                }
            } else { state.total = beat.reentry; freePassed = true }
        } else if started {
            let pulse = pulses[state.index]
            sub += 1
            if pulse.beat.cue == .fermata || sub == pulse.meter.divisions {
                if pulse.stopAfterPart != nil && state.index + 1 < rep.end {
                    hold(.part)
                    return
                }
                if pulse.beat.cue == .fermata { hold(.cue); return }
                nextBeat()
            }
        }
        guard !state.finished else { return }
        let p = pulses[state.index]
        // BPM is quarter notes per minute. The marching pulse determines click spacing.
        let quarterFrames = rate * 60 / (p.bpm * o.scale)
        let duration = quarterFrames * Double(p.meter.unit.rawValue) / Double(Unit.quarter.rawValue)
        sample = 0
        word = -1
        sound = -1
        // At a free-time start, the cue's re-entry replaces the ordinary lead-in.
        if !started && p.beat.cue == .free && !freePassed {
            hold(.cue)
            state.total = 0
            return
        }
        if state.count < state.total {
            let stress = o.countStress(state.count)
            state.count += 1
            if stress != .mute {
                if o.voice != .clicks && words.count >= state.count { word = state.count - 1 }
                if o.voice != .speech { sound = stress == .accent ? 1 : 0 }
            }
            deadline += duration
        } else {
            state.count = 0
            state.total = 0
            freePassed = false
            started = true
            if rep.accentAll { sound = 1 }
            else if p.beat.stress != .mute { sound = sub > 0 ? 2 : (p.beat.stress == .accent ? 1 : 0) }
            deadline += p.beat.cue == .fermata ? duration : duration / Double(p.meter.divisions)
        }
        if state.count > 0 || sub == 0 {
            flashUntil = frame + Int(min(rate * 0.105, duration * 0.52))
        }
    }

    func render(_ buffer: UnsafeMutableBufferPointer<Float>) {
        buffer.initialize(repeating: 0)
        guard !stopped.load(ordering: .acquiring), !paused.load(ordering: .relaxed) else { return }
        let silent = muted.load(ordering: .relaxed)
        var offset = 0
        while offset < buffer.count && !state.finished {
            if frame >= Int(deadline.rounded()) {
                event()
                if state.waiting || state.finished { break }
            }
            // Round cumulative deadlines, never individual intervals.
            let n = min(buffer.count - offset, Int(deadline.rounded()) - frame)
            if !silent {
                if sound >= 0 { mix(clicks[sound], into: buffer, offset: offset, n: n, step: 1) }
                if word >= 0 {
                    let speed = max(1, Double(words[word].count) / (deadline - Double(frame) + Double(sample)))
                    mix(words[word], into: buffer, offset: offset, n: n, step: speed)
                }
            }
            sample += n
            offset += n
            frame += n
        }
        state.flash = !state.waiting && !state.finished && frame < flashUntil
        snapshot.store(state.packed, ordering: .releasing)
    }

    private func mix(_ source: [Float], into buffer: UnsafeMutableBufferPointer<Float>, offset: Int, n: Int, step: Double) {
        for i in 0..<n {
            let position = Int(Double(sample + i) * step)
            if position >= source.count { break }
            buffer[offset+i] += source[position]
        }
    }
}
