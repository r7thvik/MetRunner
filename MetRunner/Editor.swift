import SwiftUI

struct TempoDial: View {
    let label: String
    @Binding var value: Int
    var relative = false
    var large = false
    private var limits: ClosedRange<Int> { relative ? -300...300 : 20...320 }
    private let step = CGFloat.pi / 24
    @State private var previous: CGPoint?
    @State private var fraction: CGFloat = 0
    @GestureState private var dragging = false

    private func select(_ bpm: Int) {
        value = min(limits.upperBound, max(limits.lowerBound, bpm))
    }

    private func angle(_ point: CGPoint, _ r: CGFloat) -> CGFloat {
        atan2(point.x - r, r - point.y)
    }

    private func drag(_ r: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 5)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { event in
                let a = previous ?? event.startLocation
                let b = event.location
                previous = b
                let delta = angle(a,r) - angle(b,r)
                // Swipe across the readout or turn the rim through the angle wrap.
                let across = hypot(event.startLocation.x-r,event.startLocation.y-r) < r * 0.4
                let nearPivot = min(hypot(a.x-r,a.y-r),hypot(b.x-r,b.y-r)) < r * 0.24
                let change = across || nearPivot ? (a.x-b.x)/10 : atan2(sin(delta),cos(delta))/step
                let position = min(CGFloat(limits.upperBound), max(CGFloat(limits.lowerBound), CGFloat(value) + fraction + change))
                let bpm = Int(position.rounded())
                fraction = position - CGFloat(bpm)
                select(bpm)
            }
    }

    private func face(_ r: CGFloat) -> some View {
        Canvas { context, _ in
            func point(_ angle: CGFloat, _ radius: CGFloat) -> CGPoint {
                CGPoint(x: r + sin(angle)*r*radius,y: r - cos(angle)*r*radius)
            }
            func stroke(_ angle: CGFloat, _ from: CGFloat, _ to: CGFloat, _ color: Color, _ width: CGFloat) {
                var line = Path()
                line.move(to: point(angle,from))
                line.addLine(to: point(angle,to))
                context.stroke(line,with: .color(color),lineWidth: width)
            }
            let position = CGFloat(value) + fraction
            let hub = CGRect(x: 0.39*r,y: 0.39*r,width: 1.22*r,height: 1.22*r)
            context.fill(Path(ellipseIn: hub),with: .color(.black.opacity(0.58)))
            context.stroke(Path(ellipseIn: hub),with: .color(.white.opacity(0.28)),lineWidth: 1)
            for i in 0..<96 {
                stroke((CGFloat(i)/2-position)*step,0.61,0.635,.white.opacity(0.44),1)
            }
            for n in max(limits.lowerBound,value-18)...min(limits.upperBound,value+18) {
                let a = (CGFloat(n)-position)*step
                guard abs(a) <= step*18 else { continue }
                let major = n.isMultiple(of: 5)
                stroke(a,major ? 0.68 : 0.75,0.83,major ? .white : .white.opacity(0.55),major ? 2.5 : 1.5)
                if major {
                    let tick = Text("\(n)").font(.system(size: r * (relative ? 0.074 : 0.087),weight: .semibold)).monospacedDigit()
                        .foregroundStyle(n == value ? Color.turf : .white)
                    context.draw(tick,at: point(a,0.925))
                }
            }
            stroke(0,0.49,0.85,.turf,4)
            let marker = point(-position*step,0.54)
            context.fill(Path(ellipseIn: CGRect(x: marker.x-4,y: marker.y-4,width: 8,height: 8)),with: .color(.turf))
        }
        .overlay {
            VStack(spacing: 2) {
                Text(relative && value > 0 ? "+\(value)" : "\(value)")
                    .font(.custom("HelveticaNeue-Bold",fixedSize: r * 0.48)).monospacedDigit()
                    .tracking(-r * 0.024).minimumScaleFactor(0.55).lineLimit(1)
                Text(label.uppercased()).font(.system(size: r * 0.085, weight: .bold))
                    .tracking(1).foregroundStyle(Color.turf).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(width: r * 0.97)
        }
        .frame(width: 2*r,height: 2*r)
        .contentShape(Circle())
        .gesture(drag(r))
        .onChange(of: dragging) {
            if !dragging { previous = nil; fraction = 0 }
        }
        .onTapGesture { p in
            let a = angle(p,r)
            if hypot(p.x-r,p.y-r) > r*0.64 && abs(a) <= step*18.5 {
                select(value + Int((a/step).rounded()))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(value)")
        .accessibilityAdjustableAction { direction in
            select(value + (direction == .increment ? 1 : -1))
        }
    }

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width,geo.size.height)/2
            ZStack(alignment: .bottom) {
                face(r)
                HStack(spacing: 0) {
                    ForEach([-1,1],id: \.self) { direction in
                        Button { select(value+direction) } label: {
                            Image(systemName: direction < 0 ? "minus" : "plus")
                                .font(.title3.bold()).frame(width: max(48,r*0.42),height: 44)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .disabled(!limits.contains(value + direction))
                            .accessibilityLabel("\(direction < 0 ? "Decrease" : "Increase") \(label)")
                    }
                }.background(Color.white.opacity(0.07))
            }.frame(maxWidth: .infinity,maxHeight: .infinity)
        }.frame(minHeight: large ? 220 : 264, maxHeight: large ? 420 : 264).padding(.vertical, 8)
    }
}

struct NameForm: View {
    let title: String
    @State var name: String
    @State var bpm = 0
    var save: (String,Int) -> Void
    var body: some View {
        Sheet(title: title) {
            Form {
                TextField("Name",text: $name).font(.title2.bold())
                if bpm > 0 { TempoDial(label: "Initial BPM", value: $bpm) }
            }.toolbar { Button("Save") { save(name,bpm) }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
        }
    }
}

struct SplitForm: View {
    let score: Score
    let drill: Drill
    @State var index = 1
    @State var name = "New set"
    var body: some View {
        let range = score.spans[drill.id]!
        Sheet(title: "Split set") {
            Form {
                TextField("New set name",text: $name)
                Picker("First beat of new set",selection: $index) {
                    ForEach(1..<range.count,id: \.self) { i in Text(score.pulses[range.lowerBound+i].location).tag(i) }
                }.pickerStyle(.navigationLink)
                Button("Split here") {
                    let position = range.lowerBound + index
                    if let i = drill.parts.firstIndex(where: { score.spans[$0.id]!.contains(position) }) {
                        save(drill.split(at: i, offset: position - score.spans[drill.parts[i].id]!.lowerBound, name: name))
                    }
                }
            }
        }
    }
    var save: ((Drill,Drill)) -> Void
}

extension Stress {
    var label: String {
        switch self {
        case .mute: "Off"
        case .regular: "Click"
        case .accent: "Accent"
        }
    }

    var color: Color {
        switch self {
        case .mute: .black
        case .regular: .white
        case .accent: .turf
        }
    }

    func square(_ size: CGFloat) -> some View {
        Rectangle()
            .fill(color)
            .strokeBorder(.white.opacity(self == .mute ? 0.45 : 0.12), lineWidth: 1)
            .frame(width: size, height: size)
    }
}

struct ClickSquares: View {
    let name: String
    var first = 1
    let count: Int
    let stress: (Int) -> Stress
    let cycle: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 54),spacing: 7)],
                      alignment: .leading,spacing: 9) {
                ForEach(0..<count,id: \.self) { i in
                    let state = stress(i)
                    Button { cycle(i) } label: {
                        state.square(44).overlay {
                            VStack(spacing: 1) {
                                Text("\(first+i)").font(.headline.monospacedDigit())
                                Image(systemName: state == .mute ? "minus" : state == .regular ? "circle.fill" : "chevron.right")
                                    .font(.system(size: 9,weight: .heavy))
                            }.foregroundStyle(state == .mute ? Color.white : .ink)
                        }
                    }.buttonStyle(.plain)
                        .accessibilityLabel("\(name) \(first+i)")
                        .accessibilityValue(state.label)
                        .accessibilityHint("Tap for \(state.next.label)")
                }
            }
            HStack(spacing: 16) {
                ForEach(Stress.allCases,id: \.self) { state in
                    HStack(spacing: 5) {
                        state.square(12)
                        Text(state.label)
                    }
                }
            }.font(.caption.weight(.medium))
        }.padding(.vertical,4)
    }
}

struct PartForm<Actions: View>: View {
    @State var part: Part
    let adding: Bool
    let splitMeasure: Bool
    var delete: (() -> Void)?
    var save: (Part,Int) -> Void
    @ViewBuilder var actions: () -> Actions
    @State private var confirmingDelete = false
    @State private var copies = 1
    @State private var selected = 0
    @State private var removed = [Int:Beat]()
    private var meter: Meter { part.meter }

    private func resize(_ first: Int, _ last: Int) {
        for (offset,b) in part.beats.enumerated() { removed[part.first+offset] = b }
        part.first = first
        part.beats = (first...last).map { removed[$0] ?? Beat(stress: $0 == 1 ? .accent : .regular) }
        selected = min(selected,part.beats.count-1)
    }
    private func meterBinding<T>(_ key: WritableKeyPath<Meter,T>) -> Binding<T> {
        Binding(get: { meter[keyPath: key] },set: { value in
            part.meter[keyPath:key] = value
            if !meter.units.contains(meter.unit) { part.meter.unit = Unit(rawValue:16/meter.bottom)! }
            resize(1,meter.pulses)
        })
    }
    var body: some View {
        Sheet(title: adding ? "Add measures" : "Edit measure") {
            Form {
                actions()
                if delete != nil {
                    Section {
                        Button("Delete measure", systemImage: "trash", role: .destructive) {
                            confirmingDelete = true
                        }
                    }
                }
                Section("Clicks") {
                    ClickSquares(name: "Beat", first: part.first, count: part.beats.count,
                                 stress: { part.beats[$0].stress }) { i in
                        part.beats[i].stress = part.beats[i].stress.next
                    }
                    HStack {
                        Button("All clicks") {
                            for i in part.beats.indices { part.beats[i].stress = .regular }
                        }
                        if meter.top == 7 && meter.bottom == 8 && meter.unit == .eighth {
                            Spacer()
                            Button("Accent 3 + 2 + 2") {
                                for i in part.beats.indices {
                                    part.beats[i].stress = [1,4,6].contains(part.first+i) ? .accent : .regular
                                }
                            }
                        }
                    }.buttonStyle(.borderless).font(.subheadline.bold())
                }
                Section("Meter") {
                    Group {
                        Stepper("Beats   \(meter.top)",value: meterBinding(\.top),in: 1...16)
                        Picker("Denominator", selection: meterBinding(\.bottom)) {
                            ForEach([2,4,8,16],id: \.self) { Text("/\($0)") }
                        }.pickerStyle(.segmented)
                        Picker("Click unit", selection: meterBinding(\.unit)) {
                            ForEach(meter.units,id: \.self) { Text($0.name) }
                        }
                    }.disabled(splitMeasure)
                    Stepper("Subdivisions   ×\(meter.divisions)",value: $part.meter.divisions,in: 1...8)
                }
                Section {
                    Stepper("First beat   \(part.first)",value: Binding(get: { part.first },set: { resize($0,max($0,part.last)) }), in: 1...meter.pulses)
                    Stepper("Last beat   \(part.last)",value: Binding(get: { part.last },set: { resize(part.first,$0) }), in: part.first...meter.pulses)
                    Stepper("Measures   ×\(copies)",value: $copies,in: 1...128)
                } header: { Text("\(part.beats.count * copies) drill counts") }
                if part.beats.indices.contains(selected) {
                    Section("Tempo & cues") {
                        Picker("Edit beat",selection: $selected) {
                            ForEach(part.beats.indices,id: \.self) { i in
                                let b = part.beats[i]
                                let change = b.change == .inherit ? "" : " · " + b.change.rawValue
                                let cue = b.cue == .none ? "" : " · " + b.cue.rawValue
                                Text("\(i+part.first)\(change)\(cue)").tag(i)
                            }
                        }
                    }
                    BeatForm(number: part.first+selected,beat: Binding(get: { part.beats[min(selected,part.beats.count-1)] },
                                                                      set: { part.beats[selected] = $0 }))
                }
            }
            .environment(\.editMode, .constant(adding ? .inactive : .active))
            .toolbar { Button("Save") { save(part,copies) } }
            .alert("Are you sure you want to delete this measure?", isPresented: $confirmingDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { delete?() }
            }
        }
    }
}

struct BeatForm: View {
    let number: Int
    @Binding var beat: Beat
    var body: some View {
        Section("Beat \(number)") {
            Picker("Tempo",selection: $beat.change) {
                ForEach(Change.allCases,id: \.self) { Text($0.rawValue) }
            }
            if beat.change == .ramp { Toggle("Set starting BPM",isOn: $beat.explicitStart) }
            if beat.change == .set || (beat.change == .ramp && beat.explicitStart) {
                TempoDial(label: beat.change == .ramp ? "Start BPM" : "BPM", value: $beat.bpm)
            }
            if beat.change == .shift {
                TempoDial(label: "BPM change", value: $beat.delta, relative: true)
            }
            if beat.change == .ramp {
                TempoDial(label: "End BPM", value: $beat.target)
                Stepper("Length   \(beat.length) beats",value: $beat.length,in: 1...1024)
            }
        }
        Section {
            Picker("Cue",selection: $beat.cue) {
                ForEach(Cue.allCases,id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.segmented)
            if beat.cue != .none {
                Stepper("Re-entry   \(beat.reentry == 0 ? "Immediate" : "\(beat.reentry) in")",value: $beat.reentry,in: 0...8)
            }
        } header: { Text("Cue on beat \(number)") }
    }
}
