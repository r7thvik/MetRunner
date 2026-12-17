import Foundation

let rate = 48000.0
let sample = Show.sample
precondition(sample.name == "SAMPLE" && sample.movements.map(\.name) == ["Part 1", "Part 2"])
let score = Score(try sample.validated())
let parts = sample.movements[0].sets
precondition(score.spans[parts[0].id] == 0..<17 && score.pulses[16].meter.label == "5/4")
precondition(score.pulses[19].number == 3 && score.pulses[19].measure == 5 && score.pulses[19].beat.stress == .accent)
precondition(score.pulses[15...21].map(\.bpm) == [120,126,132,138,144,150,156])
precondition(score.pulses[39...43].map(\.bpm) == [168,153,138,123,108])
precondition(score.pulses[25...31].filter { $0.beat.stress == .accent }.map(\.number) == [1,4,6])
precondition(score.pulses[24].measure == 6 && score.pulses[25].measure == 1 && score.pulses[25].part == 2)
precondition(score.bars(in: 18..<34) == [18..<21,21..<25,25..<32,32..<34])
precondition(score.bars(in: 17..<21) == [17..<21])
precondition(score.pulses[0].location != score.pulses[25].location)
let split = parts[0].split(at: 1,offset: 2,name:"Break")
var changed = sample
changed.movements[0].sets.replaceSubrange(0...0,with: [split.0,split.1])
let rebuilt = Score(try changed.validated())
precondition(rebuilt.pulses.map(\.location) == score.pulses.map(\.location))
precondition(rebuilt.pulses.map(\.bpm) == score.pulses.map(\.bpm))
var pickup = Part().slice(2..<4)
pickup.beats[1].change = .shift
var show = Show()
show.movements[0].sets[0].parts = [pickup,Part(Meter(top: 6,bottom: 8,unit: .dottedQuarter))]
let pickupScore = Score(try show.validated())
precondition(pickupScore.pulses.count == 4 && pickupScore.pulses[0].number == 3 && pickupScore.pulses[2].bpm == 132)
var invalid = sample
invalid.movements[0].sets[0].parts[0].meter.bottom = 0
precondition((try? invalid.validated()) == nil)
print("PASS score, split, pickup, marching pulse, relative tempo, 3+2+2, invalid import")

do {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".json")
    defer { try? FileManager.default.removeItem(at: file) }
    try Library.export(sample, to: file)
    let imported = try Library.imported(file)
    precondition(imported.id != sample.id && imported.name == sample.name)
    precondition(Score(imported).pulses.map(\.location) == score.pulses.map(\.location))
    try Data("invalid JSON".utf8).write(to: file)
    precondition((try? Library.imported(file)) == nil)
    print("PASS JSON export, import, and malformed file rejection")
}

do {
    var combined = Part(Meter(top: 8))
    combined.countedMeasures = 2
    combined.beats[0].change = .ramp
    combined.beats[0].target = 180
    let drill = Drill(name: "Combined", parts: Array(0..<4).map { _ in Part() } + [combined, Part()])
    let (left, right) = drill.split(at: 4, offset: 4, name: "Split")
    var show = Show()
    show.movements[0].sets = [left, right]
    let score = Score(try show.validated())
    precondition(score.pulses[16..<24].allSatisfy { $0.measureLabel == "mm. 5–6" })
    precondition(score.pulses[24].measureLabel == "m. 7" && score.pulses[24].bpm == 180)
    precondition(score.summary(right.id) == "8 counts  ·  mm. 5–7")
    precondition(score.bars(in: 16..<28) == [16..<24, 24..<28])
    let decoded = try JSONDecoder().decode(Show.self, from: JSONEncoder().encode(show))
    let restored = Score(try decoded.validated())
    precondition(restored.pulses[24].measure == 7)
    print("PASS combined measure numbering, split, tempo and persistence")
}

func make(_ score: Score,_ range: Range<Int>,_ o: Options = Options(count: 0), words: [[Float]] = []) -> Transport {
    // The synthetic beep has a sharp first sample and silent tail for the onset checks.
    var clicks = o
    clicks.tone = .beep
    return try! Transport(Rep(score: score, range: range, options: clicks),rate: rate,words: words)
}
func pcm(_ t: Transport,_ n: Int) -> [Float] {
    var data = Array(repeating: Float(0),count:n)
    data.withUnsafeMutableBufferPointer { t.render($0) }
    return data
}
func silence(_ samples: [Float]) -> Bool { samples.allSatisfy { $0 == 0 } }

let defaults = Options(count: 0, loop: true)
precondition(defaults.tone == .drumline)
let drumline = try Transport(Rep(score:score,range:25..<39,options:defaults),rate:rate)
let rendered = pcm(drumline,240000)
// Compare each pulse with its source PCM, including through the repeat.
func reference(_ name: String, gain: Double) throws -> [Float] {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path:"MetRunner/Drumline-\(name).wav")
    let data = try Data(contentsOf:url)
    return stride(from:44,to:data.count,by:2).map { i in
        let sample = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset:i,as:Int16.self) }
        return Float(sample) / 32768 * Float(gain * 0.60)
    }
}
let normal = try reference("Normal",gain:defaults.regular)
let accent = try reference("Accent",gain:defaults.accent)
precondition(normal != accent && !silence(normal) && !silence(accent))
for i in 0..<28 {
    let first = Int((Double(i)*60000/7).rounded())
    let end = Int((Double(i+1)*60000/7).rounded())
    let source = [0,3,5].contains(i%7) ? accent : normal
    precondition(rendered[first..<end].elementsEqual(source.prefix(end-first)))
}
for all in [false,true] {
    let quick = Rep(score: Score(Show()),range: 0..<4,options: defaults,accentAll: all)
    let audio = pcm(try Transport(quick,rate: rate),8*24000)
    for i in 0..<8 {
        let sample = all || i.isMultiple(of: 4) ? accent : normal
        let start = i*24000
        precondition(audio[start..<(start+12000)].elementsEqual(sample.prefix(12000)))
    }
}
print("PASS quick metronome, two loops with Accents only on and off match Drumline audio")
var subShow = Show()
subShow.movements[0].sets[0].parts[0].meter.divisions = 2
let subdivided = try Transport(Rep(score:Score(subShow),range:0..<2,options:defaults),rate:rate)
let subClicks = pcm(subdivided,48000)
let subdivision = try reference("Normal",gain:defaults.subdivision)
precondition(subClicks[12000..<24000].elementsEqual(subdivision.prefix(12000)))
precondition(subClicks[24000..<36000].elementsEqual(normal.prefix(12000)))
print("PASS Drumline default, 28 exact WAV matches in 7/8, loop, separate subdivision gain")

// At quarter = 168, a 7/8 bar is exactly 1.25 seconds (60,000 frames).
let seven = make(score,25..<39,Options(count:0,loop:true))
let twoBars = pcm(seven,120001)
let hits = twoBars.indices.filter { twoBars[$0] != 0 && ($0 == 0 || twoBars[$0-1] == 0) }
precondition(hits == (0...14).map { Int((Double($0) * 60000 / 7).rounded()) })
precondition(hits.indices.filter { twoBars[hits[$0]] > 0.38 } == [0,3,5,7,10,12,14])
precondition(seven.display.index == 25)
let entry = make(score,24..<39,Options(speed:80,count:0))
_ = pcm(entry,24000)
precondition(entry.display.hold == .part && entry.display.index == 24 && score.pulses[24].beat.cue == .none)
precondition(silence(pcm(entry,480000)) && entry.display.hold == .part)
entry.requestAdvance(for: entry.display)
let lead = pcm(entry,21430)
let leadHits = lead.indices.filter { lead[$0] != 0 && ($0 == 0 || lead[$0-1] == 0) }
precondition(leadHits == [0,10714,21429] && entry.display.count == 0 && entry.display.index == 27)
print("PASS SAMPLE 7/8 at quarter = 168, 60000 frames/bar, 3+2+2, loop and scaled part entry")

let mid = make(score,19..<21)
let midPCM = pcm(mid,20001)
precondition(midPCM[0] > 0.38 && mid.display.index == 20 && midPCM[20000] == 0)
let cross = make(score,15..<23)
let crossing = pcm(cross,160000)
var elapsed = 0.0
for bpm in [120,126,132,138,144,150,156,156] {
    let f = Int(elapsed.rounded())
    if bpm == 150 { precondition(crossing[f] == 0) }
    else { precondition(crossing[f] != 0 && (f == 0 || crossing[f-1] == 0)) }
    elapsed += rate*60/Double(bpm)
}
let rit = pcm(make(score,41..<44),23000)
precondition(rit[0] != 0 && rit[Int((rate*60/138).rounded())] != 0)
print("PASS mixed-meter set, beat 3 accent, mute, mid-accel and rit, cross-set PCM timestamps")

for cue in [Cue.fermata,.free] {
    for entry in [0,8] {
        var test = Show()
        var bar = Part()
        bar.beats[0].cue = cue
        bar.beats[0].reentry = entry
        let target = cue == .free ? 0 : 1
        bar.beats[target].change = .set
        bar.beats[target].bpm = 150
        test.movements[0].sets[0].parts = [bar]
        let t = make(Score(test),0..<4,Options(speed:80,count:0))
        let begin = pcm(t,30001)
        precondition(t.display.waiting && (cue == .free ? silence(begin) : begin[0] > 0))
        precondition(silence(pcm(t,480000)) && t.display.waiting)
        t.requestAdvance(for: t.display)
        let output = pcm(t,24000*entry+1)
        for i in 0...entry { precondition(output[24000*i] > 0 && (i == 0 || output[24000*i-1] == 0)) }
        precondition(!t.display.waiting && t.display.count == 0 && t.display.index == target)
    }
}
print("PASS both cue types, silent holds, immediate and 8-count re-entry at scaled destination BPM")

let words = (1...8).map { [Float($0)/10] }
let spoken = make(score,19..<20,Options(speed:80,count:8,loop:true,loopCount:true,voice:.speech),words:words)
let counts = pcm(spoken,25000*10)
for i in 0..<8 { precondition(counts[i*25000] == words[i][0]) }
precondition(counts[200000] > 0.38 && counts[225000] == 0.1)
let looping = make(score,0..<2,Options(count:0,loop:true))
_ = pcm(looping,13000)
looping.paused.store(true,ordering:.releasing)
precondition(silence(pcm(looping,64000)) && looping.display.index == 0)
looping.paused.store(false,ordering:.releasing)
precondition(pcm(looping,11001)[11000] > 0 && looping.display.index == 1)
looping.muted.store(true,ordering:.releasing)
precondition(silence(pcm(looping,24000)) && looping.display.index == 0 && looping.display.flash)
looping.stopped.store(true,ordering:.releasing)
looping.muted.store(false,ordering:.releasing)
precondition(silence(pcm(looping,60000)))
print("PASS spoken samples, count on loop, pause, resume, visual mute, stop")

var clockShow = Show(initial:137)
clockShow.movements[0].sets[0].parts = [Part(Meter(top: 7,bottom: 8,unit: .eighth,divisions: 2))]
let long = make(Score(clockShow),0..<7,Options(count:0,loop:true))
let frames = 3600*48000
var block = [Float](repeating: 0,count: 509)
var events = 0
var prior = Float.zero
var maxError = 0.0
var position = 0
while position < frames {
    let n = min(block.count,frames-position)
    block.withUnsafeMutableBufferPointer { long.render(UnsafeMutableBufferPointer(rebasing:$0[..<n])) }
    for i in 0..<n {
        if prior == 0 && block[i] != 0 {
            let expected = Double(events)*48000*60/(137*4)
            maxError = max(maxError,abs(Double(position+i)-expected))
            events += 1
        }
        prior = block[i]
    }
    position += n
}
print("60 min PCM: \(events) events, max absolute error \(maxError) frames")
precondition(events == 137*4*60 && maxError <= 0.5)

let selection = Rep(score:score,range:17..<21,options:Options(count:0,loop:true,tone:.beep))
let jump = try Transport(selection,rate: rate,startAt:19)
precondition(pcm(jump,1)[0] > 0.38 && jump.display.index == 19)
_ = pcm(jump,39200)
precondition(jump.display.index == 17)
let free = make(score,39..<43,Options(count:8))
precondition(silence(pcm(free,48000)) && free.display.waiting && free.display.count == 0)
print("PASS jump, original loop boundary, free time overrides lead-in")

// Appending copies the whole previous click pattern, even across a drill boundary.
let turn = sample.movements[0].sets[1]
let fullFive = Score(sample).nextMeasure(after:turn.id)
precondition(fullFive.beats.map(\.stress) == [.accent,.regular,.regular,.regular])
var withSplit = sample
withSplit.movements[0].sets[2].parts.removeLast()
let joined = Score(withSplit).nextMeasure(after:withSplit.movements[0].sets[2].id)
precondition(joined.beats.map(\.stress) == [.accent,.regular,.accent,.mute])
var bars = Show()
let first = Part()
var custom = Part(accents:[])
custom.beats[2].cue = .fermata
custom.beats[2].change = .shift
bars.movements[0].sets[0].parts = [first,custom]
var appended = Score(bars).nextMeasure(after:bars.movements[0].id)
precondition(appended.beats == Array(repeating:Beat(),count:4) && appended.id != custom.id)
appended.beats[1].stress = .mute
precondition(bars.movements[0].sets[0].parts[0].beats[0].stress == .accent && custom.beats[1].stress == .regular)
precondition(Score(sample).nextMeasure(after:sample.movements[1].sets[0].id).beats.map(\.stress) == [.accent,.regular,.regular,.accent,.regular,.accent,.regular])
print("PASS appended measures, prior bars unchanged, split measures, 3+2+2, no copied cues or tempo marks")

var pattern = Options(count:3,loop:true,loopCount:true,voice:.both,tone:.beep)
let oldData = try JSONEncoder().encode(pattern)
let restoredOptions = try JSONDecoder().decode(Options.self,from:oldData)
precondition((0..<4).map(restoredOptions.countStress) == [.accent,.regular,.regular,.regular])
pattern.cycleCount(0)
pattern.cycleCount(2)
pattern.count = 1
pattern = try JSONDecoder().decode(Options.self, from:JSONEncoder().encode(pattern))
pattern.count = 3
precondition((0..<3).map(pattern.countStress) == [.mute,.regular,.accent])
var silentShow = Show()
silentShow.movements[0].sets[0].parts = [Part(Meter(divisions:2),accents:[])]
silentShow.movements[0].sets[0].parts[0].beats[0].stress = .mute
let dry = Score(silentShow)
let overrides = Rep(score:dry,range:0..<2,options:pattern,accentAll:true)
let played = pcm(try Transport(overrides,rate:rate,words:words),192000)
let strong = Float(pattern.accent * 0.48)
let plain = Float(pattern.regular * 0.48)
for offset in [0,120000] {
    precondition(played[offset..<(offset+24000)].allSatisfy { $0 == 0 })
    precondition(played[offset+24000] == plain + words[1][0])
    precondition(played[offset+48000] == strong + words[2][0])
}
for offset in stride(from:72000,to:120000,by:12000) { precondition(played[offset] == strong) }
pattern.startCount = false
let stored = pcm(make(dry,0..<2,pattern),48000)
precondition(stored.prefix(24000).allSatisfy { $0 == 0 } && stored[24000] == plain)
silentShow.movements[0].sets[0].parts[0].beats[0].cue = .free
silentShow.movements[0].sets[0].parts[0].beats[0].reentry = 3
let reentry = try Transport(Rep(score:Score(silentShow),range:0..<2,options:pattern,accentAll:true),rate:rate,words:words)
_ = pcm(reentry,32)
precondition(reentry.display.waiting)
reentry.requestAdvance(for: reentry.display)
precondition(pcm(reentry,72001).elementsEqual(played.prefix(72001)))
print("PASS count pattern persistence, silent spoken counts, Accent on muted beats and subdivisions, start/loop/cue count-ins unchanged")
pattern.startCount = true
pattern.voice = .speech
let speech = pcm(make(dry,0..<2,pattern,words:words),72000)
precondition(speech[0] == 0 && speech[24000] == 0.2 && speech[48000] == 0.375)
pattern.countPattern = Array(repeating:.mute,count:8)
precondition(!Rep(score:dry,range:0..<2,options:pattern).needsSpeech)
print("PASS customized spoken-only off, normal and accented counts")

// One 4/4 pulse split into three clicks, then a new movement at a different tempo.
var ending = Part(Meter(top:1,divisions:3))
var opening = Part(Meter(top:2))
opening.beats[0].change = .set
opening.beats[0].bpm = 200
var concert = Show(movements:[
    Movement(name:"Part 1",sets:[Drill(name:"A",parts:[ending])]),
    Movement(name:"Part 2",sets:[Drill(name:"B",parts:[opening])]),
    Movement(name:"Part 3",sets:[Drill(name:"C")])
])
let legacy = try JSONEncoder().encode(concert)
precondition(!String(decoding:legacy,as:UTF8.self).contains("continueToNext"))
let oldScore = Score(try JSONDecoder().decode(Show.self,from:legacy).validated())
precondition(oldScore.bars(in: 0..<7) == [0..<1,1..<3,3..<7])
precondition(oldScore.pulses.allSatisfy { $0.measure == 1 })
precondition(oldScore.nextMeasure(after: concert.movements[0].id).beats.count == 1)
var singleBars = Show(movements:[Movement(name:"A",sets:[Drill(name:"One",parts:[Part(Meter(top: 7))])]),Movement(name:"B")])
precondition(Score(singleBars).nextMeasure(after: singleBars.movements[1].id).beats.count == 4)
print("PASS part-local measure numbers, split bars, clipped ranges and independent click inheritance")
let stopped = make(oldScore,0..<7)
let endPCM = pcm(stopped,96000)
precondition(endPCM[0] > 0 && endPCM[8000] > 0 && endPCM[16000] > 0)
precondition(endPCM[24000...].allSatisfy { $0 == 0 } && stopped.display.hold == .part)
let firstHold = stopped.display
stopped.requestAdvance(for: firstHold)
let firstCountSample = pcm(stopped, 1)[0]
stopped.requestAdvance(for: firstHold)
let nextPCM = pcm(stopped,28800)
precondition(firstCountSample > 0 && nextPCM[14399] > 0 && nextPCM[28799] == 0)
precondition(stopped.display.hold == .part && stopped.display.index == 2)
precondition(silence(pcm(stopped, 512)) && stopped.display.hold == .part)
stopped.requestAdvance(for: stopped.display)
precondition(pcm(stopped,1)[0] > 0 && stopped.display.index == 3)
_ = pcm(stopped,57600)
precondition(stopped.display.finished && !stopped.display.waiting)
let single = make(oldScore,0..<1)
_ = pcm(single,24001)
precondition(single.display.finished && !single.display.waiting)
let singleLoop = make(oldScore,0..<1,Options(count:0,loop:true))
precondition(pcm(singleLoop,24001)[24000] > 0 && !singleLoop.display.waiting)
concert.movements[0].continueToNext = true
let saved = try JSONEncoder().encode(concert)
let automatic = Score(try JSONDecoder().decode(Show.self,from:saved))
let uninterrupted = make(automatic,0..<7)
let across = pcm(uninterrupted,52801)
precondition(across[23999] == 0 && across[24000] > 0 && across[38400] > 0)
precondition(uninterrupted.display.index == 2 && uninterrupted.display.hold == .part)
concert.movements[0].continueToNext = false
concert.movements[0].sets[0].parts[0].beats[0].cue = .fermata
concert.movements[0].sets[0].parts[0].beats[0].reentry = 2
let shared = make(Score(concert),0..<3)
_ = pcm(shared,24001)
precondition(shared.display.hold == .part)
shared.requestAdvance(for: shared.display)
_ = pcm(shared,1)
precondition(shared.display.index == 1 && shared.display.count == 1 && shared.display.total == 2)
concert.movements[1].sets[0].parts[0].beats[0].cue = .free
let adjacent = make(Score(concert),0..<3)
_ = pcm(adjacent,24001)
adjacent.requestAdvance(for: adjacent.display)
precondition(pcm(adjacent,1)[0] > 0 && adjacent.display.index == 1 && !adjacent.display.waiting)
print("PASS old shows, last subdivision, part stop and advance, gapless continue, range end, loop and coincident cues")

precondition(Show().movements[0].name == "Part 1")
var visual = Rep(score: score, range: 19..<25, options: Options())
var snapshot = Display(index: 19)
snapshot.flash = true
precondition(visual.beats(snapshot,bySet: false) == (3,4,.accent))
precondition(visual.beats(snapshot,bySet: true) == (1,6,.accent))
snapshot.index = 20
precondition(visual.beats(snapshot,bySet: true) == (2,6,.mute))
snapshot.index = 22
precondition(visual.beats(snapshot,bySet: true) == (4,6,.regular))
snapshot.flash = false
precondition(visual.beats(snapshot,bySet: true).flash == nil)
snapshot.flash = true
visual.accentAll = true
precondition(visual.beats(snapshot,bySet: false) == (2,4,.accent))
snapshot.count = 2
snapshot.total = 4
precondition(visual.beats(snapshot,bySet: true) == (2,4,.regular))
visual.options.cycleCount(1)
visual.options.cycleCount(1)
precondition(visual.beats(snapshot,bySet: true).flash == .mute)
let countIn = try Transport(Rep(score: score, range: 0..<1, options: Options(count: 2)), rate: rate)
_ = pcm(countIn, 5_039)
precondition(countIn.display.count == 1 && countIn.display.flash)
_ = pcm(countIn, 1)
precondition(countIn.display.count == 1 && !countIn.display.flash)
_ = pcm(countIn, 19_472)
precondition(countIn.display.count == 2 && countIn.display.flash)
let offRep = Rep(score: score,range: 20..<21,options: Options(count:0))
let offClock = try Transport(offRep,rate:rate)
precondition(silence(pcm(offClock, 512)))
precondition(offRep.beats(offClock.display, bySet: false) == (4,4,.mute))
precondition(offRep.beats(offClock.display, bySet: true) == (2,6,.mute))
precondition(silence(pcm(offClock, 6000)) && offRep.beats(offClock.display, bySet: false).flash == nil)
let longSet = Drill(name:"Same",parts:(0..<10).map { _ in Part() })
let repeatedName = Score(Show(movements:[Movement(name:"Part 1",sets:[Drill(name:"Same"),longSet])]))
let longRep = Rep(score: repeatedName,range: 39..<44,options: Options())
precondition(longRep.beats(Display(index:43),bySet:true) == (40,40,nil))
print("PASS Part 1 default, measure/set positions, long sets, duplicate names, off, clicks, accents, override and count-in flashes")

// The last two sets in Part 1 share measure 5. Its second set starts on beat 3.
precondition(score.countMarkers(at: 0,bySet: true) == [1,5,9,13])
precondition(score.countMarkers(at: 4,bySet: false).isEmpty)
precondition(score.countMarkers(at: 17,bySet: false) == [1,3])
precondition(score.countMarkers(at: 19,bySet: false) == [1,3])
precondition(score.countMarkers(at: 19,bySet: true) == [3])
precondition(score.countMarkers(at: 24,bySet: true) == [3])
precondition(score.countMarkers(at: 25,bySet: true) == [1,8])
precondition(score.countMarkers(at: 25,bySet: false) == [1])
precondition(pickupScore.countMarkers(at: 0,bySet: false) == [3])
precondition(pickupScore.countMarkers(at: 0,bySet: true) == [1,3])
precondition(repeatedName.countMarkers(at: 4,bySet: false) == [1])
precondition(repeatedName.countMarkers(at: 39,bySet: true) == Array(stride(from: 1,through: 40,by: 4)))
print("PASS set starts within measures, measure starts within sets, split bar, pickup, part reset and duplicate names")

let splitFragments = Show.sample.movements[0].sets
precondition(score.isSplitMeasure(splitFragments[1].parts[0].id))
precondition(score.isSplitMeasure(splitFragments[2].parts[0].id))
precondition(!score.isSplitMeasure(splitFragments[0].parts[0].id))
print("PASS both split measure fragments identified")
