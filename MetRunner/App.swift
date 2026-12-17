import SwiftUI
import UniformTypeIdentifiers

extension Color {
    static let turf = Color(red: 0.78, green: 1, blue: 0.19)
    static let ink = Color(white: 0.10)
    static let panel = Color(white: 0.155)
    static let silver = Color(white: 0.76)
}

@main
struct MetRunner: App {
    static let exportRoot: URL = {
        let root = URL.temporaryDirectory.appending(path: "MetRunner-Exports")
        try? FileManager.default.removeItem(at: root)
        return root
    }()

    @StateObject private var audio = Audio()

    init() {
        _ = Self.exportRoot
    }

    var body: some Scene {
        WindowGroup {
            Desk(audio: audio)
                .preferredColorScheme(.dark).tint(.turf)
        }
    }
}

struct BigButton: ButtonStyle {
    var color: Color = .turf
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(Color.ink).background(color)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct Sheet<Content: View>: View {
    @Environment(\.dismiss) var dismiss
    var title: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        NavigationStack {
            content().scrollContentBackground(.hidden).background(Color.ink.ignoresSafeArea())
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }.tint(.turf)
    }
}

struct ShareFile: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

enum Panel: Identifiable {
    case library, settings, range, quick, newShow, show, share(URL), movement(Int?), drill(Int, Int?), part(Int,Int,Int?), split(Int,Int)
    var id: String { String(describing: self) }
}

struct Desk: View {
    @ObservedObject var audio: Audio
    @State private var book = Library()
    @State private var score = Score(.sample)
    @State private var expanded = Set<UUID>()
    @State private var panel: Panel?
    @State private var showingAbout = false
    @State private var accentAll = false
    @State private var quickAccents = false
    @AppStorage(Desk.optionsKey + "-bySet") private var bySet = false
    @State private var importing = false
    @State private var readingImport = false
    @State private var problem: String?
    @State private var locked = false
    @State private var loaded = false
    @State private var saving = false
    @State private var exportDirectory: URL?
    @AppStorage("drumlineDefaultApplied") private var drumlineDefaultApplied = false
    @State private var confirm: String?
    @State private var deletion: (() -> Void)?
    @State private var undoMeasureChange: (() -> Void)?
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.2)))
    private var measureSwipe: (id: UUID, offset: CGFloat)?
    private static var optionsKey: String {
        #if DEBUG && targetEnvironment(simulator)
        if let trial = ProcessInfo.processInfo.environment["MR_TRIAL"] { return "trial-options-" + trial }
        #endif
        return "options"
    }
    @State private var options = (try? JSONDecoder().decode(Options.self, from: UserDefaults.standard.data(forKey: Desk.optionsKey) ?? Data())) ?? Options()
    private var show: Show { book.shows[book.active] }
    private var file: URL {
        #if DEBUG && targetEnvironment(simulator)
        if let trial = ProcessInfo.processInfo.environment["MR_TRIAL"], UUID(uuidString: trial) != nil {
            return URL.temporaryDirectory.appending(path: trial + ".json")
        }
        #endif
        return URL.applicationSupportDirectory.appending(path: "shows.json")
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if !drumlineDefaultApplied {
            options.tone = .drumline
            drumlineDefaultApplied = true
        }
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            book = try Library.load(file)
            score = Score(show)
            if let id = show.movements.first?.sets.first?.id { expanded = [id] }
        } catch {
            locked = true
            problem = "Couldn’t read the library. Saving is disabled to protect the original. " + error.localizedDescription
        }
    }

    private func update(_ change: (inout Library) -> Void, onSaved: (() -> Void)? = nil) {
        guard !locked else { problem = "Library unavailable. The original file is protected."; return }
        guard !saving else { return }
        var next = book
        change(&next)
        let destination = file
        saving = true
        Task { @MainActor in
            defer { saving = false }
            do {
                let nextScore = try await Task.detached(priority: .userInitiated) { [next] in
                    let active = try next.shows[next.active].validated()
                    try next.save(destination)
                    return Score(active)
                }.value
                let active = next.shows[next.active]
                if active.id != show.id { expanded = [active.movements[0].sets[0].id] }
                book = next
                score = nextScore
                panel = nil
                undoMeasureChange = nil
                onSaved?()
            } catch { problem = "Couldn’t save. " + error.localizedDescription }
        }
    }

    private func edit(_ change: (inout Show) -> Void, onSaved: (() -> Void)? = nil) {
        update({ change(&$0.shows[$0.active]) }, onSaved: onSaved)
    }
    private func changeMeasures(_ m: Int, _ s: Int, _ change: (inout [Part]) -> Void) {
        let previous = show.movements[m].sets[s].parts
        var parts = previous
        change(&parts)
        guard parts.map(\.id) != previous.map(\.id) else { return }
        edit({ $0.movements[m].sets[s].parts = parts }, onSaved: {
            undoMeasureChange = { edit { $0.movements[m].sets[s].parts = previous } }
        })
    }

    @State private var draggedMeasure: UUID?
    @State private var measureDropTarget: UUID?
    private static let measureDragType = "com.rithvik.MetRunner.measure"

    private func moveMeasure(_ source: UUID, to target: UUID, in setID: UUID, showID: UUID) {
        guard source != target, show.id == showID, panel == nil, confirm == nil,
              !readingImport, audio.rep == nil,
              let m = show.movements.firstIndex(where: { $0.sets.contains { $0.id == setID } }),
              let s = show.movements[m].sets.firstIndex(where: { $0.id == setID }) else { return }
        let parts = show.movements[m].sets[s].parts
        guard let from = parts.firstIndex(where: { $0.id == source }),
              let to = parts.firstIndex(where: { $0.id == target }) else { return }
        changeMeasures(m, s) { $0.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to) }
    }

    private func add(_ item: Show) {
        update { $0.shows.append(item); $0.active = $0.shows.count - 1 }
    }
    private func remove(_ label: String, _ action: @escaping () -> Void) {
        deletion = action
        confirm = label
    }
    private func receive(_ url: URL) {
        guard url.isFileURL else { return }
        load()
        guard !saving, !readingImport, audio.rep == nil, panel == nil, confirm == nil else {
            problem = "Finish the current action or stop playback before opening a show."
            return
        }
        readingImport = true
        Task { @MainActor in
            defer { readingImport = false }
            do {
                let imported = try await Task.detached(priority: .userInitiated) {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    return try Library.imported(url)
                }.value
                add(imported)
            } catch {
                problem = "Import failed. " + error.localizedDescription
            }
        }
    }

    private func export() {
        let dir = MetRunner.exportRoot.appending(path: UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let name = String(show.name.prefix(40)).replacingOccurrences(of: "/", with: "-")
            let url = dir.appending(path: name + ".json")
            try Library.export(show, to: url)
            exportDirectory = dir
            panel = .share(url)
        } catch {
            try? FileManager.default.removeItem(at: dir)
            problem = error.localizedDescription
        }
    }
    private func play(_ range: Range<Int>) {
        panel = nil
        audio.start(Rep(score: score, range: range, options: options, accentAll: accentAll))
    }

    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            if let rep = audio.rep {
                Tower(audio: audio, rep: rep, bySet: $bySet)
            } else {
                VStack(spacing: 0) {
                    top
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            heading
                            ForEach(show.movements.indices, id: \.self) { m in movement(m) }
                            Button { panel = .movement(nil) } label: {
                                Label("Add part", systemImage: "plus").frame(minHeight: 48)
                            }
                        }.padding(.horizontal, 18).padding(.bottom, 18)
                    }.id(show.id)
                    dock
                }
            }
        }
        .task {
            load()
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--verify") { await verify(audio, bySet: $bySet) }
            #endif
        }
        .disabled(saving || readingImport)
        .sheet(item: $panel, onDismiss: {
            if let exportDirectory {
                try? FileManager.default.removeItem(at: exportDirectory)
                self.exportDirectory = nil
            }
        }) { item in
            editor(item).tint(.turf)
                .disabled(saving)
                .interactiveDismissDisabled(saving)
                .alert("MetRunner", isPresented: alertBinding) { Button("OK") { clear() } }
                message: { Text(problem ?? audio.error ?? "") }
        }
        .onOpenURL(perform: receive)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do { receive(try result.get()) }
            catch { problem = "Import failed. " + error.localizedDescription }
        }
        .onChange(of: options) { UserDefaults.standard.set(try? JSONEncoder().encode(options), forKey: Desk.optionsKey) }
        .alert("MetRunner", isPresented: Binding(get: { panel == nil && alertBinding.wrappedValue }, set: { if !$0 { clear() } })) {
            Button("OK") { clear() }
        } message: { Text(problem ?? audio.error ?? "") }
        .alert(confirm ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button("Cancel", role: .cancel) { deletion = nil }
            Button("Delete", role: .destructive) { deletion?(); deletion = nil }
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(get: { problem != nil || audio.error != nil }, set: { if !$0 { clear() } })
    }
    private func clear() { problem = nil; audio.error = nil }

    private var top: some View {
        HStack(spacing: 6) {
            Button { panel = .library } label: {
                HStack(spacing: 6) {
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach([12,18,25,14], id: \.self) { h in
                            Rectangle().fill(Color.turf).frame(width: 3, height: CGFloat(h))
                        }
                    }.padding(.trailing, 4).accessibilityHidden(true)
                    Text("MetRunner").font(.custom("HelveticaNeue-Bold",size: 20,relativeTo: .title3)).tracking(-0.65)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Saved shows")
            Spacer()
            Button { panel = .quick } label: { Image(systemName: "metronome").frame(width: 44,height: 44) }
                .accessibilityLabel("Quick metronome")
            Button { panel = .settings } label: { Image(systemName: "slider.horizontal.3").frame(width: 44,height: 44) }
                .accessibilityLabel("Playback settings")
        }.font(.title3).foregroundStyle(.white).padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 4)
    }
    private var heading: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Button { panel = .library } label: {
                    HStack {
                        Text(show.name).font(.custom("HelveticaNeue-Bold",size: 46,relativeTo: .largeTitle)).tracking(-2).multilineTextAlignment(.leading)
                        Image(systemName: "chevron.down").font(.subheadline.bold()).foregroundStyle(.secondary)
                    }.foregroundStyle(.white)
                }.accessibilityHint("Open shows")
                Spacer()
                Menu {
                    Button("Edit show", systemImage: "pencil") { panel = .show }
                    Button("Duplicate show", systemImage: "plus.square.on.square") {
                        var copy = show
                        copy.id = UUID()
                        copy.name += " copy"
                        add(copy)
                    }
                    Button("Export show", systemImage: "square.and.arrow.up") { export() }
                    Button("Import show", systemImage: "square.and.arrow.down") { importing = true }
                    Button("New show", systemImage: "plus") { panel = .newShow }
                    if book.shows.count > 1 {
                        Button("Delete show", systemImage: "trash", role: .destructive) {
                            remove("Delete \(show.name)?") { update { $0.shows.remove(at: book.active); $0.active = 0 } }
                        }
                    }
                } label: { Image(systemName: "ellipsis").font(.title2).frame(width: 44,height: 44) }
                .accessibilityLabel("Show options").foregroundStyle(.white)
            }
            let n = show.movements.flatMap(\.sets).count
            Text("\(show.movements.count) \(show.movements.count == 1 ? "part" : "parts")  ·  \(n) \(n == 1 ? "set" : "sets")")
                .font(.subheadline).foregroundStyle(.secondary)
        }.padding(.top, 8)
    }

    private func movement(_ m: Int) -> some View {
        let group = show.movements[m]
        return VStack(spacing: 0) {
            Rectangle().fill(Color.turf).frame(height: 2)
            HStack {
                Text(String(format: "%02d", m+1)).font(.title2.bold()).foregroundStyle(Color.turf).monospacedDigit()
                    .frame(width: 44, alignment: .leading)
                Text(group.name).font(.title3.bold()).tracking(-0.45).lineLimit(2)
                Spacer()
                if m + 1 < show.movements.count {
                    let continues = group.continueToNext == true
                    Menu {
                        Picker("End of Part \(m+1)",selection: Binding(get: { continues },set: { value in
                            edit { $0.movements[m].continueToNext = value }
                        })) {
                            Text("Stop").tag(false)
                            Text("Continue").tag(true)
                        }.pickerStyle(.inline)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: continues ? "arrow.right" : "stop.fill")
                            Text(continues ? "Continue" : "Stop")
                            Image(systemName: "chevron.down")
                        }.font(.caption.bold()).fixedSize().foregroundStyle(continues ? Color.turf : Color.silver)
                            .frame(minHeight: 44)
                    }.accessibilityLabel("End of Part \(m+1)")
                        .accessibilityValue(continues ? "Continue" : "Stop")
                }
                Menu {
                    Button("Edit part", systemImage: "pencil") { panel = .movement(m) }
                    Button("Play part", systemImage: "play") { play(score.spans[group.id]!) }
                    if show.movements.count > 1 {
                        Button("Delete part", role: .destructive) {
                            remove("Delete \(group.name) and its sets?") { edit { $0.movements.remove(at: m) } }
                        }
                    }
                } label: { Image(systemName: "ellipsis").frame(width: 44,height: 44) }
                .accessibilityLabel("Movement options")
            }.font(.subheadline.bold()).foregroundStyle(.white).padding(.vertical, 3)
            ForEach(group.sets.indices, id: \.self) { s in row(m,s) }
            Button { panel = .drill(m,nil) } label: {
                Label("Add set", systemImage: "plus").font(.subheadline.bold()).frame(maxWidth: .infinity,minHeight: 44,alignment: .leading).padding(.leading,52)
            }
        }
    }

    private func row(_ m: Int, _ s: Int) -> some View {
        let sets = show.movements[m].sets
        let drill = sets[s]
        let open = expanded.contains(drill.id)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { play(score.spans[drill.id]!.lowerBound..<score.pulses.count) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill").font(.headline).foregroundStyle(Color.ink)
                            .frame(width: 44,height: 44).background(Color.turf)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(drill.name).font(.custom("HelveticaNeue-Bold",size: 21,relativeTo: .title3)).tracking(-0.6)
                            Text(score.summary(drill.id)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }.multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.accessibilityLabel("Play \(drill.name)").accessibilityHint("Play the show from this set")
                Menu {
                    Button("Play this set only", systemImage: "play") { play(score.spans[drill.id]!) }
                    Button("Edit set", systemImage: "pencil") { panel = .drill(m,s) }
                    Button("Split at beat", systemImage: "scissors") { panel = .split(m,s) }
                        .disabled(score.spans[drill.id]!.count < 2)
                    if s > 0 {
                        Button("Join previous set") {
                            edit { $0.movements[m].sets[s-1].parts += drill.parts; $0.movements[m].sets.remove(at: s) }
                        }
                    }
                    Button("Duplicate", systemImage: "plus.square.on.square") {
                        edit { $0.movements[m].sets.insert(drill.copy(), at: s+1) }
                    }
                    moveButtons(s,sets.count) { dest in edit { $0.movements[m].sets.swapAt(s,dest) } }
                    if sets.count > 1 {
                        Button("Delete set", role: .destructive) {
                            remove("Delete \(drill.name)?") { edit { $0.movements[m].sets.remove(at: s) } }
                        }
                    }
                } label: { Image(systemName: "ellipsis").frame(width: 44,height: 48) }
                    .accessibilityLabel("Options for \(drill.name)")
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        if open { expanded.remove(drill.id) } else { expanded.insert(drill.id) }
                    }
                } label: { Image(systemName: open ? "chevron.up" : "chevron.down").font(.subheadline.bold()).frame(width: 44,height: 48) }
                .accessibilityLabel("\(open ? "Collapse" : "Expand") \(drill.name)")
            }.foregroundStyle(.white).padding(.vertical, 9)
            if open {
                Divider()
                ForEach(drill.parts.indices, id: \.self) { i in partRow(m,s,i,drill) }
                Button { panel = .part(m,s,nil) } label: {
                    Label("Add measures", systemImage: "plus").frame(maxWidth: .infinity,minHeight: 48,alignment: .leading).padding(.leading,52)
                }.font(.subheadline.bold())
            }
        }.overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder private func moveButtons(_ i: Int, _ n: Int, _ swap: @escaping (Int) -> Void) -> some View {
        if i > 0 { Button("Move up", systemImage: "arrow.up") { swap(i-1) } }
        if i+1 < n { Button("Move down", systemImage: "arrow.down") { swap(i+1) } }
    }

    private func partRow(_ m: Int, _ s: Int, _ i: Int, _ drill: Drill) -> some View {
        let part = drill.parts[i]
        let span = score.spans[part.id]!
        let pulse = score.pulses[span.lowerBound]
        let partial = part.beats.count != part.meter.pulses
        let tempo = String(format: "%.0f",pulse.bpm) + (pulse.target.map { " → \($0)" } ?? "")
        let marks = score.pulses[span].dropFirst().filter { $0.beat.change != .inherit }
        let detail = marks.map { p in
            let target = p.target.map { " → \($0) in \(p.beat.length)" } ?? ""
            return "Beat \(p.number) · \(Int(p.bpm.rounded()))\(target)"
        }.joined(separator: "   ")
        let showID = show.id
        let offset = measureSwipe?.id == part.id ? measureSwipe?.offset ?? 0 : 0
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { play(span.lowerBound..<score.pulses.count) } label: {
                    Image(systemName: "play.fill").font(.system(size: 13))
                        .frame(width: 44,height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Play Part \(m+1) measure \(pulse.measureNumbers) from beat \(part.first)")
                    .padding(.trailing, 8)
                Button { panel = .part(m,s,i) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            Text(pulse.measureLabel).foregroundStyle(.secondary).frame(minWidth: 42,alignment: .leading)
                            Text(part.meter.label).bold()
                            if part.beats.count <= 8 {
                                HStack(spacing: 3) {
                                    ForEach(part.beats.indices,id: \.self) { j in
                                        (accentAll ? Stress.accent : part.beats[j].stress).square(9)
                                    }
                                }.accessibilityHidden(true)
                            }
                            Spacer(minLength: 0)
                            Text("\(tempo) bpm").foregroundStyle(.white).bold().lineLimit(1).minimumScaleFactor(0.72)
                        }
                        if part.beats.count > 8 {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 10, maximum: 11),spacing: 3)], alignment: .leading, spacing: 4) {
                                ForEach(part.beats.indices,id: \.self) { j in
                                    (accentAll ? Stress.accent : part.beats[j].stress).square(9)
                                }
                            }.accessibilityHidden(true)
                        }
                        if !detail.isEmpty { Text(detail).font(.caption.bold()).foregroundStyle(Color.silver) }
                        if partial || part.meter.unit != .quarter || part.meter.divisions > 1 {
                            Text([partial ? "Beats \(part.first)–\(part.last)" : "", part.meter.unit.name,
                                  part.meter.divisions > 1 ? "×\(part.meter.divisions)" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                .foregroundStyle(.secondary).font(.caption)
                        }
                        ForEach(part.beats.indices,id: \.self) { j in
                            let b = part.beats[j]
                            if b.cue != .none { Text("\(b.cue.rawValue) · beat \(part.first+j) · \(b.reentry == 0 ? "direct" : "\(b.reentry) in")").foregroundStyle(Color.silver).font(.caption.bold()) }
                        }
                    }.frame(maxWidth: .infinity,minHeight: 45).padding(.vertical,2).contentShape(Rectangle())
                }.foregroundStyle(.white)
                    .accessibilityIdentifier("measure-\(pulse.measure)-\(part.first)")
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 24, coordinateSpace: .global)
                            .updating($measureSwipe) { drag, swipe, _ in
                                let x = drag.translation.width
                                guard drill.parts.count > 1, abs(x) > abs(drag.translation.height) * 2 else {
                                    swipe = nil
                                    return
                                }
                                swipe = (part.id, min(88, max(-88, x)))
                            }
                            .onEnded { drag in
                                guard drill.parts.count > 1, panel == nil, confirm == nil,
                                      abs(drag.translation.width) > max(55, abs(drag.translation.height) * 2) else { return }
                                remove("Are you sure you want to delete this measure?") {
                                    changeMeasures(m, s) { $0.remove(at: i) }
                                }
                            }
                    )
                Button { panel = .part(m,s,i) } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }.accessibilityLabel("Measure \(pulse.measureNumbers) options").foregroundStyle(.secondary)
                    .accessibilityHint(drill.parts.count > 1 ? "Double-tap to edit. Move actions reorder this measure." : "")
                    .accessibilityActions {
                        if i > 0 {
                            Button("Move up") { moveMeasure(part.id, to: drill.parts[i - 1].id, in: drill.id, showID: showID) }
                        }
                        if i + 1 < drill.parts.count {
                            Button("Move down") { moveMeasure(part.id, to: drill.parts[i + 1].id, in: drill.id, showID: showID) }
                        }
                    }
                    .onDrag {
                        let provider = NSItemProvider()
                        if drill.parts.count > 1 {
                            draggedMeasure = part.id
                            provider.registerDataRepresentation(forTypeIdentifier: Self.measureDragType, visibility: .ownProcess) { completion in
                                completion(Data(part.id.uuidString.utf8), nil)
                                return nil
                            }
                        }
                        return provider
                    } preview: {
                        Text("\(pulse.measureLabel)  ·  \(part.meter.label)")
                            .font(.subheadline.bold().monospacedDigit())
                            .padding(14)
                            .foregroundStyle(Color.ink)
                            .background(Color.turf, in: RoundedRectangle(cornerRadius: 10))
                    }
            }.font(.subheadline.monospacedDigit())
                .background(Color.ink)
                .offset(x: offset)
                .background {
                    HStack(spacing: 0) {
                        trashReveal(max(0, offset))
                        Spacer(minLength: 0)
                        trashReveal(max(0, -offset))
                    }.accessibilityHidden(true)
                }
                .clipped()
            Divider().padding(.leading,52)
        }
        .overlay(alignment: (drill.parts.firstIndex { $0.id == draggedMeasure } ?? i) < i ? .bottom : .top) {
            if measureDropTarget == part.id, draggedMeasure != part.id,
               drill.parts.contains(where: { $0.id == draggedMeasure }) {
                Rectangle().fill(Color.turf).frame(height: 2).padding(.leading, 52)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: [Self.measureDragType], isTargeted: Binding(get: { measureDropTarget == part.id }, set: { targeted in
            if targeted { measureDropTarget = part.id }
            else if measureDropTarget == part.id { measureDropTarget = nil }
        })) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadDataRepresentation(forTypeIdentifier: Self.measureDragType) { data, _ in
                guard let data, let source = UUID(uuidString: String(decoding: data, as: UTF8.self)) else { return }
                Task { @MainActor in
                    moveMeasure(source, to: part.id, in: drill.id, showID: showID)
                }
            }
            return true
        }
    }

    private func trashReveal(_ width: CGFloat) -> some View {
        Image(systemName: "trash.fill")
            .font(.body.bold()).foregroundStyle(.white)
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .background(Color.red)
            .clipped()
    }

    private var dock: some View {
        VStack(spacing: 0) {
            HStack(spacing: 1) {
                Button { panel = .settings } label: {
                    VStack(spacing: 8) {
                        HStack(spacing: 2) {
                            ForEach(0..<max(1,options.count),id: \.self) { i in
                                (options.startCount && options.count > 0 ? options.countStress(i) : Stress.mute).square(7)
                            }
                        }.frame(height: 21).accessibilityHidden(true)
                        Text(options.startCount && options.count > 0 ? "\(options.count) in" : "No count")
                    }.frame(maxWidth: .infinity,minHeight: 78).background(Color.panel)
                }.accessibilityLabel("Count-in settings")
                Button { panel = .settings } label: {
                    dockItem("speedometer", "\(options.speed)%", options.speed != 100)
                }.accessibilityLabel("Rehearsal speed, \(options.speed) percent")
                Button { accentAll.toggle() } label: {
                    dockItem("chevron.right", "Accent", accentAll)
                }.accessibilityLabel("Accent").accessibilityValue(accentAll ? "On" : "Off")
                    .accessibilityHint("Override all beats and subdivisions except count-ins")
                Button { panel = .range } label: {
                    dockItem("repeat", "Loop", options.loop)
                }.accessibilityLabel("Loop").accessibilityValue(options.loop ? "On" : "Off")
                    .accessibilityHint("Loop settings and playback range")
            }.font(.headline).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
            Button { panel = .settings } label: {
                Label(audio.route, systemImage: "speaker.wave.2").font(.footnote).lineLimit(1).frame(minHeight: 44)
            }.foregroundStyle(.secondary)
                .padding(.horizontal, 54)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    Button { undoMeasureChange?() } label: {
                        Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44)
                            .foregroundStyle(undoMeasureChange == nil ? Color.secondary : .turf)
                    }.accessibilityLabel("Undo measure change")
                        .disabled(undoMeasureChange == nil)
                }.padding(.horizontal, 10)
        }.background(Color.ink)
    }

    private func dockItem(_ icon: String, _ label: String, _ active: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.title3.bold()).frame(height: 21)
            Text(label)
        }.frame(maxWidth: .infinity,minHeight: 78)
            .foregroundStyle(active ? Color.ink : .white)
            .background(active ? Color.turf : .panel)
    }

    @ViewBuilder private func editor(_ item: Panel) -> some View {
        switch item {
        case .library:
            Sheet(title: "On this iPhone") {
                List {
                    ForEach(book.shows.indices,id: \.self) { i in
                        Button { update { $0.active = i } } label: {
                            HStack { Text(book.shows[i].name); Spacer(); if i == book.active { Image(systemName: "checkmark") } }
                        }
                    }
                    Button("New show",systemImage: "plus") { panel = .newShow }
                    Button("Restore sample as copy",systemImage: "music.note.list") {
                        var sample = Show.sample
                        sample.id = UUID()
                        add(sample)
                    }
                    Section {
                        Button("About", systemImage: "info.circle") { showingAbout = true }
                    }
                }
                .alert("MetRunner", isPresented: $showingAbout) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Beta v0.2\n\nCreated by Rithvik Akasam\n\nOffline rehearsal metronome for marching band and drum corps.")
                }
            }
        case .newShow:
            NameForm(title: "New show", name: "", bpm: 120) { name, bpm in
                add(Show(name: name.trimmingCharacters(in: .whitespacesAndNewlines), initial: bpm))
            }
        case .show:
            NameForm(title: "Edit show", name: show.name, bpm: show.initial) { name, bpm in
                edit { $0.name = name; $0.initial = bpm }
            }
        case .movement(let index):
            NameForm(title: "Part", name: index.map { show.movements[$0].name } ?? "Part \(show.movements.count+1)") { name,_ in
                edit { if let index { $0.movements[index].name = name } else { $0.movements.append(Movement(name: name)) } }
            }
        case .drill(let m, let index):
            let sets = show.movements[m].sets
            NameForm(title: "Drill set", name: index.map { sets[$0].name } ?? "Set \(sets.count+1) → \(sets.count+2)") { name,_ in
                if let index {
                    edit { $0.movements[m].sets[index].name = name }
                } else {
                    let next = score.nextMeasure(after: show.movements[m].id)
                    let drill = Drill(name: name, parts: [next])
                    edit({ $0.movements[m].sets.append(drill) }, onSaved: { expanded.insert(drill.id) })
                }
            }
        case .part(let m,let s,let index):
            let parts = show.movements[m].sets[s].parts
            let part = index.map { parts[$0] } ?? score.nextMeasure(after: show.movements[m].sets[s].id)
            PartForm(part: part, adding: index == nil, splitMeasure: index != nil && score.isSplitMeasure(part.id),
                     delete: index.flatMap { i in
                         parts.count > 1 ? { changeMeasures(m, s) { $0.remove(at: i) } } : nil
                     }) { new in
                edit { value in
                    if let index {
                        value.movements[m].sets[s].parts[index] = new
                    } else {
                        value.movements[m].sets[s].parts.append(new)
                    }
                }
            } actions: {
                if let i = index {
                    Section {
                        Button("Duplicate", systemImage: "plus.square.on.square") {
                            edit { $0.movements[m].sets[s].parts.insert(part.copy(), at: i + 1) }
                        }
                    }
                }
            }
        case .split(let m,let s):
            let drill = show.movements[m].sets[s]
            SplitForm(score: score, drill: drill) { split in
                edit { $0.movements[m].sets.replaceSubrange(s...s, with: [split.0,split.1]) }
            }
        case .settings: Settings(options: $options,audio: audio)
        case .range: SelectionForm(show: show,score: score,options: $options,play: play)
        case .quick:
            Quick(accentsOnly: $quickAccents) { bpm,beats in
                var quick = Show(name: "Metronome",initial: bpm)
                quick.movements[0].sets = [Drill(name: "Quick metronome",parts: [Part(Meter(top: beats))])]
                var o = options
                o.loop = true
                o.startCount = false
                o.loopCount = false
                o.speed = 100
                panel = nil
                audio.start(Rep(score: Score(quick),range: 0..<beats,options: o,accentAll: quickAccents))
            }
        case .share(let url): ShareFile(url: url)
        }
    }
}
