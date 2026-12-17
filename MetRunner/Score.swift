import Foundation

enum Stress: String, Codable, CaseIterable {
    case mute, regular, accent

    var next: Stress {
        switch self {
        case .mute: .regular
        case .regular: .accent
        case .accent: .mute
        }
    }
}
enum Cue: String, Codable, CaseIterable { case none = "None", fermata = "Fermata", free = "Free time" }
enum Change: String, Codable, CaseIterable { case inherit = "Inherit", set = "Set BPM", shift = "Relative", ramp = "Ramp" }

struct Beat: Codable, Equatable {
    var stress: Stress = .regular
    var change: Change = .inherit
    var bpm = 120
    var delta = 12
    var target = 152
    var length = 8
    var explicitStart = false
    var cue: Cue = .none
    var reentry = 0
}

enum Unit: Int, Codable, CaseIterable {
    case sixteenth = 1, eighth = 2, dottedEighth = 3, quarter = 4, dottedQuarter = 6, half = 8
    var name: String {
        switch self {
        case .sixteenth: "Sixteenth"
        case .eighth: "Eighth"
        case .dottedEighth: "Dotted eighth"
        case .quarter: "Quarter"
        case .dottedQuarter: "Dotted quarter"
        case .half: "Half"
        }
    }
}

struct Meter: Codable, Equatable {
    var top = 4
    var bottom = 4
    var unit: Unit = .quarter
    var divisions = 1
    var pulses: Int { top * 16 / bottom / unit.rawValue }
    var label: String { "\(top)/\(bottom)" }
    var units: [Unit] { Unit.allCases.filter { (top * 16 / bottom).isMultiple(of: $0.rawValue) } }
}

// A drill boundary can split a scored bar. Each side retains its original pulse positions.
struct Part: Codable, Identifiable {
    var id = UUID()
    var meter: Meter
    var first = 1
    var countedMeasures: Int?
    var measureCount: Int { countedMeasures ?? 1 }
    var beats: [Beat]
    var last: Int { first + beats.count - 1 }
    init(_ meter: Meter = Meter(), accents: [Int] = [1]) {
        self.meter = meter
        beats = (1...meter.pulses).map { Beat(stress: accents.contains($0) ? .accent : .regular) }
    }
    func slice(_ range: Range<Int>) -> Part {
        var p = self
        p.id = UUID()
        p.first += range.lowerBound
        p.beats = Array(beats[range])
        return p
    }
    func copy() -> Part { slice(beats.indices) }
}

struct Drill: Codable, Identifiable {
    var id = UUID()
    var name: String
    var parts = [Part()]
    func copy() -> Drill { Drill(name: name + " copy", parts: parts.map { $0.copy() }) }

    func split(at index: Int, offset: Int, name: String) -> (Drill, Drill) {
        var left = self
        let p = parts[index]
        left.parts = Array(parts.prefix(index))
        if offset > 0 { left.parts.append(p.slice(0..<offset)) }
        let right = [p.slice(offset..<p.beats.count)] + parts.dropFirst(index + 1)
        return (left, Drill(name: name, parts: Array(right)))
    }
}
struct Movement: Codable, Identifiable {
    var id = UUID()
    var name: String
    var sets = [Drill(name: "Set 1 → 2")]
    // Older shows omit this setting and stop between parts.
    var continueToNext: Bool?
}
struct Show: Codable, Identifiable {
    var id = UUID()
    var name = "New show"
    var initial = 120
    var movements = [Movement(name: "Part 1")]

    static let sample: Show = {
        var five = Part(Meter(top: 5), accents: [1,4])
        five.beats[3].change = .ramp
        five.beats[3].length = 6
        five.beats[3].target = 156
        let opening = Drill(name: "Set 1 → 2", parts: [Part(), Part(), Part(), five])
        var four = Part(accents: [1,3])
        four.beats[3].stress = .mute
        let turn = Drill(name: "Set 2 → 3", parts: [four.slice(0..<2)])
        let push = Drill(name: "Set 3 → 4", parts: [four.slice(2..<4), Part()])
        var seven = Part(Meter(top: 7, bottom: 8, unit: .eighth), accents: [1,4,6])
        seven.beats[0].change = .set
        seven.beats[0].bpm = 168
        var release = Part()
        release.beats[0].cue = .free
        release.beats[0].reentry = 4
        release.beats[0].change = .ramp
        release.beats[0].target = 108
        release.beats[0].length = 4
        return Show(name: "SAMPLE", movements: [
            Movement(name: "Part 1", sets: [opening, turn, push]),
            Movement(name: "Part 2", sets: [
                Drill(name: "Set 4 → 5", parts: [seven, seven.copy()]),
                Drill(name: "Set 5 → 6", parts: [release, Part(), Part()])
            ])
        ])
    }()

    func validated() throws -> Show {
        var ids = Set<UUID>()
        var size = 0
        func valid(_ name: String) -> Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 120 }
        guard valid(name), (20...320).contains(initial), !movements.isEmpty else { throw Invalid.score }
        for m in movements {
            guard ids.insert(m.id).inserted, valid(m.name), !m.sets.isEmpty else { throw Invalid.score }
            for s in m.sets {
                guard ids.insert(s.id).inserted, valid(s.name), !s.parts.isEmpty else { throw Invalid.score }
                for p in s.parts {
                    let t = p.meter
                    size += p.beats.count
                    guard size <= 60000, ids.insert(p.id).inserted, (1...16).contains(t.top),
                          [2,4,8,16].contains(t.bottom), t.units.contains(t.unit), (1...8).contains(t.divisions),
                          (1...16).contains(p.measureCount), (1...t.pulses).contains(p.first), !p.beats.isEmpty, p.last <= t.pulses else { throw Invalid.score }
                    for b in p.beats {
                        guard (20...320).contains(b.bpm), (20...320).contains(b.target), (-300...300).contains(b.delta),
                              (1...1024).contains(b.length), (0...8).contains(b.reentry) else { throw Invalid.score }
                    }
                }
            }
        }
        return self
    }
    enum Invalid: LocalizedError {
        case score
        var errorDescription: String? { "Check names (1–120 characters), meters and beat values. Shows support up to 60,000 counts." }
    }
}

struct Pulse {
    let part: Int
    let setID: UUID
    let set: String
    let measure: Int
    let lastMeasure: Int
    let number: Int
    let meter: Meter
    let beat: Beat
    let bpm: Double
    let target: Int?
    var stopAfterPart: Int?
    var measureNumbers: String { measure == lastMeasure ? "\(measure)" : "\(measure)–\(lastMeasure)" }
    var measureLabel: String { (measure == lastMeasure ? "m. " : "mm. ") + measureNumbers }
    var location: String { "Part \(part) · \(measureLabel) · beat \(number)" }
}

struct Score {
    var pulses = [Pulse]()
    var spans = [UUID: Range<Int>]()
    var changes = [Int]()
    private var measureStarts = [UUID: [Int]]()
    let movementNames: [String]
    init(_ show: Show) {
        movementNames = show.movements.map(\.name)
        var tempo = Double(show.initial)
        var ramp: (start: Double, target: Int, length: Int, elapsed: Int)?
        for (index, movement) in show.movements.enumerated() {
            var measure = 0
            let start = pulses.count
            var previous: Part?
            for drill in movement.sets {
                let first = pulses.count
                for part in drill.parts {
                    let pos = pulses.count
                    if previous?.meter.top != part.meter.top || previous?.meter.bottom != part.meter.bottom ||
                        previous?.meter.unit != part.meter.unit || previous?.measureCount != part.measureCount ||
                        previous?.last != part.first - 1 {
                        measure += previous?.measureCount ?? 1
                        measureStarts[drill.id, default: []].append(pos - first + 1)
                    }
                    for (offset, beat) in part.beats.enumerated() {
                        let reachedEnd = ramp.map { $0.elapsed == $0.length } ?? false
                        if pulses.count == start || beat.change != .inherit || pulses.last?.meter != part.meter || reachedEnd {
                            changes.append(pulses.count)
                        }
                        if reachedEnd { ramp = nil }
                        switch beat.change {
                        case .inherit: break
                        case .set: tempo = Double(beat.bpm); ramp = nil
                        case .shift: tempo = min(320, max(20, tempo + Double(beat.delta))); ramp = nil
                        case .ramp:
                            if beat.explicitStart { tempo = Double(beat.bpm) }
                            ramp = (tempo, beat.target, beat.length, 0)
                        }
                        pulses.append(Pulse(part: index + 1, setID: drill.id, set: drill.name, measure: measure,
                                            lastMeasure: measure + part.measureCount - 1, number: part.first + offset,
                                            meter: part.meter, beat: beat, bpm: tempo, target: ramp?.target))
                        if var r = ramp {
                            r.elapsed += 1
                            tempo = r.start + (Double(r.target) - r.start) * Double(r.elapsed) / Double(r.length)
                            ramp = r
                        }
                    }
                    spans[part.id] = pos..<pulses.count
                    previous = part
                }
                spans[drill.id] = first..<pulses.count
            }
            spans[movement.id] = start..<pulses.count
            if index + 1 < show.movements.count, movement.continueToNext != true, pulses.count > start {
                pulses[pulses.count - 1].stopAfterPart = index + 1
            }
        }
    }

    // Marker numbers are local to the complete set or measure, not the selected range.
    func countMarkers(at index: Int, bySet: Bool) -> [Int] {
        let pulse = pulses[index]
        if bySet { return measureStarts[pulse.setID] ?? [] }
        return (1...pulse.meter.pulses).filter { number in
            let i = index + number - pulse.number
            guard pulses.indices.contains(i), pulses[i].part == pulse.part,
                  pulses[i].measure == pulse.measure else { return false }
            return spans[pulses[i].setID]?.lowerBound == i
        }
    }

    // Keep a split bar together, even when a rep begins halfway through it.
    func bars(in range: Range<Int>) -> [Range<Int>] {
        var bars = [Range<Int>]()
        var start = range.lowerBound
        for i in range.dropFirst() {
            if pulses[i].part != pulses[start].part || pulses[i].measure != pulses[start].measure {
                bars.append(start..<i)
                start = i
            }
        }
        if !range.isEmpty { bars.append(start..<range.upperBound) }
        return bars
    }

    func isSplitMeasure(_ id: UUID) -> Bool {
        guard let span = spans[id] else { return false }
        let first = pulses[span.lowerBound]
        return [span.lowerBound - 1, span.upperBound].contains { index in
            pulses.indices.contains(index) && pulses[index].part == first.part &&
                pulses[index].measure == first.measure
        }
    }

    func nextMeasure(after id: UUID) -> Part {
        guard let end = spans[id]?.last else { return Part() }
        let last = pulses[end]
        var part = Part(last.meter)
        // A measure can span several drill sets. Copy only its click states.
        for p in pulses[...end].reversed() {
            guard p.part == last.part, p.measure == last.measure else { break }
            part.beats[p.number - 1].stress = p.beat.stress
        }
        return part
    }

    func summary(_ id: UUID) -> String {
        guard let range = spans[id], let last = range.last else { return "" }
        let a = pulses[range.lowerBound], b = pulses[last]
        let mm = a.measure == b.lastMeasure ? "m. \(a.measure)" : "mm. \(a.measure)–\(b.lastMeasure)"
        return "\(range.count) \(range.count == 1 ? "count" : "counts")  ·  \(mm)"
    }
}

struct Library: Codable {
    var shows: [Show] = [.sample]
    var active = 0
    static let limit = 32 * 1024 * 1024
    static func read(_ url: URL) throws -> Data {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw CocoaError(.fileReadTooLarge) }
        return data
    }
    static func load(_ url: URL) throws -> Library {
        guard FileManager.default.fileExists(atPath: url.path) else { return Library() }
        let library = try JSONDecoder().decode(Library.self, from: read(url))
        guard library.shows.indices.contains(library.active) else { throw Show.Invalid.score }
        for show in library.shows { _ = try show.validated() }
        return library
    }
    func save(_ url: URL) throws {
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.limit else { throw CocoaError(.fileWriteOutOfSpace) }
        try data.write(to: url, options: .atomic)
    }
    static func imported(_ url: URL) throws -> Show {
        var show = try JSONDecoder().decode(Show.self, from: read(url)).validated()
        show.id = UUID()
        return show
    }
    static func export(_ show: Show, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(show)
        guard data.count <= limit else { throw CocoaError(.fileReadTooLarge) }
        try data.write(to: url, options: .atomic)
    }
}
