import SwiftUI

struct Settings: View {
    @Binding var options: Options
    @ObservedObject var audio: Audio
    var body: some View {
        Sheet(title: "Playback") {
            Form {
                Section("Output") {
                    HStack { Text(audio.route); Spacer(); RoutePicker().frame(width: 44,height: 44) }
                    Button("Test click",systemImage: "speaker.wave.2") { audio.test(options) }
                }
                Section("Count-in") {
                    Stepper("\(options.count) beats",value: $options.count,in: 0...8)
                    if options.count > 0 {
                        ClickSquares(name: "Count",count: options.count,stress: options.countStress) { i in
                            options.cycleCount(i)
                        }
                    }
                    Toggle("At rep start",isOn: $options.startCount)
                    Toggle("On each loop",isOn: $options.loopCount)
                    Picker("Count sound",selection: $options.voice) {
                        ForEach(CountVoice.allCases,id: \.self) { Text($0.rawValue) }
                    }.pickerStyle(.segmented)
                }
                Section("Rehearsal speed") {
                    Stepper("\(options.speed)%", value: $options.speed,in: 25...150,step: 1)
                    Slider(value: Binding(get: { Double(options.speed) },set: { options.speed = Int($0) }),in: 25...150,step: 5)
                        .accessibilityLabel("Speed percent")
                    Button("Original tempo") { options.speed = 100 }
                }
                Section("Click mix") {
                    Picker("Sound",selection: $options.tone) {
                        ForEach(Tone.allCases,id: \.self) { Text($0.rawValue) }
                    }.pickerStyle(.menu)
                    level("Accent",$options.accent)
                    level("Click",$options.regular)
                    level("Subdivision",$options.subdivision)
                }
            }
        }
    }
    private func level(_ name: String,_ value: Binding<Double>) -> some View {
        HStack {
            Text(name).font(.subheadline).frame(width: 94,alignment: .leading)
            Slider(value: value).accessibilityLabel(name)
            Text(value.wrappedValue.formatted(.percent.precision(.fractionLength(0)))).font(.caption).monospacedDigit()
        }
    }
}

struct PositionPicker: View {
    let score: Score
    let bars: [Range<Int>]
    @Binding var index: Int
    var through = false

    var body: some View {
        let bar = bars.first { $0.contains(index) }!
        Picker("Measure", selection: Binding(get: { bar.lowerBound }, set: { start in
            guard let selected = bars.first(where: { $0.lowerBound == start }) else { return }
            index = through ? selected.upperBound - 1 : start
        })) {
            ForEach(bars, id: \.lowerBound) { range in
                let p = score.pulses[range.lowerBound]
                Text("Part \(p.part) · \(p.measureLabel)").tag(range.lowerBound)
            }
        }.pickerStyle(.navigationLink)
        Picker("Beat", selection: $index) {
            ForEach(bar, id: \.self) { i in Text("\(score.pulses[i].number)").tag(i) }
        }
    }
}

struct SelectionForm: View {
    let show: Show
    let score: Score
    @Binding var options: Options
    let play: (Range<Int>) -> Void
    @State private var first = 0
    @State private var last: Int?
    var body: some View {
        let end = last ?? (score.pulses.count-1)
        let bars = score.bars(in: score.pulses.indices)
        Sheet(title: "Loop & range") {
            Form {
                Section {
                    Toggle("Loop",isOn: $options.loop)
                    Toggle("Count in on each loop",isOn: $options.loopCount).disabled(!options.loop)
                }
                Section("From") { position($first, bars: bars) }
                Section("Through · inclusive") {
                    position(Binding(get: { end },set: { last = $0 }),bars: bars,through: true)
                    Button("Through end of show") { last = nil }
                }
                Section {
                    if end < first {
                        Text("Choose an end beat at or after the start.").foregroundStyle(Color.silver)
                    } else {
                        Button("Play \(end-first+1) counts",systemImage: "play.fill") { play(first..<(end+1)) }
                            .buttonStyle(BigButton())
                    }
                }.listRowInsets(EdgeInsets())
            }
        }
    }

    private func position(_ value: Binding<Int>, bars: [Range<Int>], through: Bool = false) -> some View {
        let pulse = score.pulses[value.wrappedValue]
        return Group {
            Menu {
                ForEach(show.movements.indices, id: \.self) { m in
                    Section("Part \(m+1) · \(show.movements[m].name)") {
                        ForEach(show.movements[m].sets) { s in
                            let r = score.spans[s.id]!
                            Button("\(s.name) · \(score.summary(s.id))") { value.wrappedValue = through ? r.upperBound-1 : r.lowerBound }
                        }
                    }
                }
            } label: { HStack { Text(pulse.set); Spacer(); Image(systemName: "chevron.up.chevron.down") } }
            PositionPicker(score: score, bars: bars, index: value, through: through)
        }
    }
}

struct Quick: View {
    @Binding var accentsOnly: Bool
    var play: (Int,Int) -> Void
    @State private var bpm = 120
    @State private var beats = 4
    @State private var taps = [TimeInterval]()
    var body: some View {
        Sheet(title: "Quick metronome") {
            VStack(spacing: 0) {
                TempoDial(label: "BPM",value: $bpm,large: true)
                Rectangle().fill(Color.silver).frame(height: 1)
                Stepper(value: $beats,in: 1...16) {
                    VStack(alignment: .leading,spacing: 7) {
                        Text("\(beats) \(beats == 1 ? "beat" : "beats") per bar")
                        HStack(spacing: 3) {
                            ForEach(0..<beats,id: \.self) { i in
                                (accentsOnly || i == 0 ? Stress.accent : .regular).square(8)
                            }
                        }.accessibilityHidden(true)
                    }
                }.frame(minHeight: 74)
                Divider()
                Button { accentsOnly.toggle() } label: {
                    HStack {
                        Text("Accents only")
                        Spacer()
                        Text(accentsOnly ? "On" : "Off")
                            .frame(width: 74,height: 36)
                            .foregroundStyle(accentsOnly ? Color.ink : .white)
                            .background(accentsOnly ? Color.turf : .panel)
                    }.frame(minHeight: 62).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel("Accents only")
                    .accessibilityValue(accentsOnly ? "On" : "Off")
                    .accessibilityHint("Play the accent sound on every beat")
                HStack(spacing: 8) {
                    Button("Tap tempo") {
                        let time = ProcessInfo.processInfo.systemUptime
                        if time - (taps.last ?? 0) > 3.1 { taps = [] }
                        taps.append(time)
                        taps = Array(taps.suffix(6))
                        if taps.count > 1 && time > taps[0] {
                            bpm = min(320,max(20,Int((60 * Double(taps.count-1)/(time-taps[0])).rounded())))
                        }
                    }.buttonStyle(BigButton(color: .white))
                    Button("Start",systemImage: "play.fill") { play(bpm,beats) }.buttonStyle(BigButton())
                }.padding(.top,14)
            }.font(.headline).padding(.horizontal,20).padding(.bottom,18)
        }
    }
}

private struct BeatGrid: View {
    let current: Int
    let total: Int
    let flash: Color?
    let markers: [Int]
    let markerColor: Color

    var body: some View {
        let columns = total <= 2 ? total : total <= 8 ? (total+1)/2 : Int(Double(total).squareRoot().rounded())
        let rows = (total + columns - 1) / columns
        Canvas { context, size in
            let gap = min(7, min(size.width/CGFloat(columns),size.height/CGFloat(rows)) * 0.08)
            let width = (size.width + gap) / CGFloat(columns)
            let height = (size.height + gap) / CGFloat(rows)
            func cell(_ number: Int) -> CGRect {
                let i = number - 1
                return CGRect(x: CGFloat(i % columns)*width, y: CGFloat(i / columns)*height,
                              width: width-gap, height: height-gap)
            }
            // Draw rows and gutters so even a long set needs no view per beat.
            for row in 0..<rows {
                let start = row * columns + 1
                let end = min(start + columns - 1, total)
                context.fill(Path(cell(start).union(cell(end))),with: .color(Color(white: 0.235)))
            }
            for column in 1..<columns {
                let rect = CGRect(x: CGFloat(column)*width-gap,y: 0,width: gap,height: size.height)
                context.fill(Path(rect),with: .color(.ink))
            }
            if let flash { context.fill(Path(cell(current)),with: .color(flash)) }
            let rule = min(7, height*0.065)
            for number in markers {
                let rect = cell(number)
                let bar = CGRect(x: rect.minX,y: rect.minY,width: rect.width,height: rule)
                context.fill(Path(bar),with: .color(markerColor))
            }
            let fontSize = min(height*0.61, width*1.25/CGFloat(String(total).count))
            if fontSize >= 10 {
                for number in 1...total {
                    let rect = cell(number)
                    let color: Color = number == current ? (flash == nil ? .white : .ink) : .silver
                    let text = Text("\(number)").font(.custom("HelveticaNeue-Bold",fixedSize: fontSize))
                        .monospacedDigit().foregroundStyle(color)
                    context.draw(text,at: CGPoint(x: rect.midX,y: rect.midY))
                }
            } else {
                let text = Text("\(current)").font(.title.bold()).monospacedDigit().foregroundStyle(Color.white)
                context.draw(text,at: CGPoint(x: size.width/2,y: size.height/2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Beat display")
        .accessibilityValue("\(current) of \(total)")
    }
}

struct Tower: View {
    @ObservedObject var audio: Audio
    let rep: Rep
    @Binding var bySet: Bool
    @State private var jumping = false
    private var d: Display { audio.display }
    private var pulse: Pulse { rep.score.pulses[d.index] }
    private var endedPart: Int? { d.hold == .part ? pulse.stopAfterPart : nil }
    private var status: String {
        if audio.preparing { return "Preparing voice" }
        if audio.paused { return "Paused" }
        if endedPart != nil { return "Waiting" }
        if d.waiting { return pulse.beat.cue.rawValue + " · waiting" }
        if d.count > 0 { return "Count-in  \(d.count) / \(d.total)" }
        let playing = rep.options.loop ? "Looping" : "Playing"
        return rep.accentAll ? playing + " · Accent" : playing
    }
    private var next: String {
        if endedPart != nil {
            let destination = rep.score.pulses[d.index+1]
            return "Next  ·  \(destination.set)  ·  \(destination.measureLabel)  ·  \(destination.meter.label)  ·  \(Int((destination.bpm*rep.options.scale).rounded())) BPM"
        }
        let i = rep.score.changes.first { $0 > d.index && $0 < rep.end }
        guard let i else { return rep.options.loop ? "Next  ·  Loop to \(rep.score.pulses[rep.first].location)" : "Through \(rep.score.pulses[rep.end-1].location)" }
        let p = rep.score.pulses[i]
        let target = p.target.map { " → \(Int((Double($0)*rep.options.scale).rounded()))" } ?? ""
        let destination = p.part == pulse.part ? "Next" : "Part \(p.part)"
        return "\(destination)  ·  \(p.measureLabel) b. \(p.number)   \(p.meter.label)   \(Int((p.bpm*rep.options.scale).rounded()))\(target) BPM"
    }
    var body: some View {
        let beats = rep.beats(d, bySet: bySet)
        let flash: Color? = audio.paused ? nil : beats.flash.map {
            if d.count > 0 { return Color(red: 0.35, green: 0.68, blue: 1) }
            return switch $0 {
            case .accent: .turf
            case .regular: .white
            case .mute: Color(white: 0.61)
            }
        }
        let accent: Color = d.waiting || audio.paused || d.count > 0 ? .white : .turf
        VStack(spacing: 12) {
            HStack {
                Label(audio.route,systemImage: "speaker.wave.2").lineLimit(1).font(.subheadline)
                Spacer()
                Button(audio.muted ? "Unmute" : "Mute",systemImage: audio.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") { audio.mute() }
                    .frame(minHeight: 48).foregroundStyle(audio.muted ? Color.silver : .white).font(.headline)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(pulse.set).font(.title.bold()).tracking(-1).lineLimit(2).minimumScaleFactor(0.65)
                Spacer()
                if rep.score.movementNames.count > 1 {
                    Text("PART \(pulse.part)").font(.headline).foregroundStyle(Color.silver)
                }
            }
            HStack {
                Text(status.uppercased()).tracking(0.8).font(.subheadline.bold()).foregroundStyle(accent)
                    .lineLimit(2).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Picker("Show beats by",selection: $bySet) {
                    Text("Measure").tag(false)
                    Text("Set").tag(true)
                }.pickerStyle(.segmented).frame(maxWidth: 174)
            }
            BeatGrid(current: beats.current, total: beats.total, flash: flash,
                     markers: d.count > 0 ? [] : rep.score.countMarkers(at: d.index, bySet: bySet),
                     markerColor: bySet ? Stress.accent.color : .turf)
            if let part = endedPart {
                VStack(alignment: .leading,spacing: 4) {
                    Text("End of Part \(part)").font(.title.bold()).tracking(-1)
                    Text("Next · \(rep.score.movementNames[part])").font(.headline).foregroundStyle(Color.silver)
                }.frame(maxWidth: .infinity,alignment: .leading)
            }
            HStack {
                Button {
                    if !audio.paused { audio.pause() }
                    jumping = true
                } label: {
                    stat("MEASURE ▾", pulse.measureNumbers)
                }.disabled(d.waiting || audio.preparing)
                    .accessibilityLabel("Measure \(pulse.measureNumbers), jump to beat")
                stat("METER",pulse.meter.label)
                stat("♩ BPM",String(format: "%.0f",pulse.bpm*rep.options.scale))
            }
            Text(next).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(2).minimumScaleFactor(0.7)
            if d.waiting {
                Button(endedPart.map { "Advance to Part \($0+1)" } ?? "Advance",systemImage: "forward.end.fill") {
                    audio.advance()
                }.buttonStyle(BigButton())
            }
            Button("Stop",systemImage: "stop.fill") { audio.stop() }.buttonStyle(BigButton(color: .silver))
        }.padding(.horizontal,18).padding(.vertical,10)
        .sheet(isPresented: $jumping, onDismiss: { if audio.paused { audio.pause() } }) {
            JumpForm(rep: rep, index: d.index) { index in
                jumping = false
                audio.start(rep, keepMute: true, startAt: index)
            }
        }
    }
    private func stat(_ label: String, _ value: String) -> some View {
        VStack {
            Text(value).font(.title.bold()).monospacedDigit()
            Text(label).font(.caption.bold()).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

struct JumpForm: View {
    let rep: Rep
    @State var index: Int
    let play: (Int) -> Void
    var body: some View {
        Sheet(title: "Jump within rep") {
            Form {
                PositionPicker(score: rep.score, bars: rep.score.bars(in: rep.range), index: $index)
                Button("Play from here",systemImage: "play.fill") { play(index) }
            }
        }
    }
}
