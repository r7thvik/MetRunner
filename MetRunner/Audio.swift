import SwiftUI
import AVFoundation
import AVKit

// Prepare local speech once. No speech synthesis or file I/O runs on the render thread.
final class Counts {
    private let synth = AVSpeechSynthesizer()
    private var cache = [[Float]]()
    private var preparing = false
    private var generation = 0
    var ready: (([[Float]]?) -> Void)?

    func prepare() {
        guard !preparing else { return }
        if cache.count == 8 { ready?(cache); return }
        preparing = true
        generation += 1
        let token = generation
        next(token)
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self, preparing, generation == token else { return }
            fail()
        }
    }

    private func fail() {
        generation += 1
        preparing = false
        synth.stopSpeaking(at: .immediate)
        ready?(nil)
    }

    private func next(_ token: Int) {
        let number = cache.count
        let text = ["one","two","three","four","five","six","seven","eight"][number]
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.57
        var samples = [Float]()
        var rate = 0.0
        synth.write(utterance) { [weak self] audio in
            guard let buffer = audio as? AVAudioPCMBuffer else { return }
            if buffer.frameLength > 0 {
                rate = buffer.format.sampleRate
                if let source = buffer.floatChannelData?[0] {
                    samples += UnsafeBufferPointer(start: source, count: Int(buffer.frameLength))
                } else if let source = buffer.int16ChannelData?[0] {
                    samples += UnsafeBufferPointer(start: source, count: Int(buffer.frameLength)).map { Float($0)/32768 }
                }
                return
            }
            let data = samples, inputRate = rate
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == token, cache.count == number else { return }
                guard inputRate > 0, let a = data.firstIndex(where: { abs($0) > 0.008 }),
                      let b = data.lastIndex(where: { abs($0) > 0.008 }) else { fail(); return }
                let peak = data[a...b].reduce(Float(0)) { max($0, abs($1)) }
                let ratio = inputRate / Audio.rate
                cache.append((0..<Int(Double(b-a+1)/ratio)).map { data[a + Int(Double($0)*ratio)] * (0.48/peak) })
                if cache.count == 8 { preparing = false; ready?(cache) }
                else { next(token) }
            }
        }
    }
}

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

final class Audio: ObservableObject {
    static let rate = 48000.0
    @Published var route = ""
    @Published var error: String?
    @Published var rep: Rep?
    @Published var display = Display(index: 0)
    @Published var paused = false
    @Published var muted = false
    @Published var preparing = false
    private let session = AVAudioSession.sharedInstance()
    private var outputIDs: [String] { session.currentRoute.outputs.map(\.uid) }
    private var selected = [String]()
    private var engine: AVAudioEngine?
    private var transport: Transport?
    private let counts = Counts()
    private var observations = [NSObjectProtocol]()
    private var timer: Timer?
    private var testing = false
    private var live: Bool { rep != nil || testing }

    init() {
        refresh()
        let nc = NotificationCenter.default
        observations.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            guard let self else { return }
            let reason = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if live && (reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue || outputIDs != selected) {
                interrupt("Output changed")
            }
            refresh()
        })
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.mediaServicesWereResetNotification,
                     AVAudioSession.mediaServicesWereLostNotification, UIApplication.didEnterBackgroundNotification] {
            observations.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.interrupt("Audio interrupted")
            })
        }
        observations.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] n in
            guard let self, let engine, n.object as? AVAudioEngine === engine else { return }
            interrupt("Audio configuration changed")
        })
    }

    deinit {
        for observer in observations { NotificationCenter.default.removeObserver(observer) }
        timer?.invalidate()
    }

    func refresh() {
        selected = outputIDs
        route = session.currentRoute.outputs.map(\.portName).joined(separator: ", ")
        if route.isEmpty { route = "No output" }
    }

    private func interrupt(_ reason: String) {
        guard live else { return }
        stop()
        error = "\(reason). Check the output and press Play to restart."
    }

    func test(_ options: Options) {
        var o = options
        o.startCount = false
        o.loop = false
        o.speed = 100
        start(Rep(score: Score(Show(initial: 168)), range: 0..<2, options: o), test: true)
    }

    func start(_ selection: Rep, test: Bool = false, keepMute: Bool = false, startAt: Int? = nil) {
        let silence = keepMute && muted
        stop()
        muted = silence
        error = nil
        testing = test
        display = Display(index: startAt ?? selection.first)
        if !test { rep = selection }
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setPrefersInterruptionOnRouteDisconnect(true)
            try session.setActive(true)
            guard !outputIDs.isEmpty, selected == outputIDs else {
                interrupt("Output changed")
                refresh()
                return
            }
            UIApplication.shared.isIdleTimerDisabled = !test
            if selection.needsSpeech {
                preparing = true
                counts.ready = { [weak self] words in
                    guard let self else { return }
                    guard let words else {
                        stop()
                        error = "English speech unavailable. Install an English system voice or choose Clicks."
                        return
                    }
                    begin(selection, words: words, startAt: startAt)
                }
                counts.prepare()
            } else { begin(selection, words: [], startAt: startAt) }
        } catch { stop(); self.error = error.localizedDescription }
    }

    private func begin(_ selection: Rep, words: [[Float]], startAt: Int?) {
        preparing = false
        guard outputIDs == selected else { interrupt("Output changed"); return }
        let clock: Transport
        do {
            clock = try Transport(selection, rate: Self.rate, words: words, startAt: startAt)
        } catch {
            stop()
            self.error = "Couldn’t load Drumline. Choose another click sound. " + error.localizedDescription
            return
        }
        clock.muted.store(muted, ordering: .releasing)
        transport = clock
        let graph = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1)!
        let node = AVAudioSourceNode(format: format) { _, _, n, buffers in
            let output = UnsafeMutableAudioBufferListPointer(buffers)[0].mData!.assumingMemoryBound(to: Float.self)
            clock.render(UnsafeMutableBufferPointer(start: output, count: Int(n)))
            return noErr
        }
        graph.attach(node)
        graph.connect(node, to: graph.mainMixerNode, format: format)
        engine = graph
        do {
            try graph.start()
            timer = Timer(timeInterval: 1/60, repeats: true) { [weak self] _ in
                guard let self, let transport else { return }
                let d = transport.display
                if d.waiting && paused {
                    paused = false
                    transport.paused.store(false, ordering: .releasing)
                }
                if d.finished { stop() }
                else if d != display { display = d }
            }
            RunLoop.main.add(timer!, forMode: .common)
        } catch { stop(); self.error = error.localizedDescription }
    }

    func stop() {
        transport?.stopped.store(true, ordering: .releasing)
        counts.ready = nil
        timer?.invalidate()
        timer = nil
        engine?.stop()
        engine = nil
        transport = nil
        if live { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
        UIApplication.shared.isIdleTimerDisabled = false
        rep = nil
        testing = false
        preparing = false
        paused = false
        muted = false
    }
    func pause() {
        guard let transport, !transport.display.waiting else { return }
        paused.toggle()
        transport.paused.store(paused, ordering: .releasing)
    }
    func mute() {
        muted.toggle()
        transport?.muted.store(muted, ordering: .releasing)
    }
    func advance() {
        transport?.requestAdvance(for: display)
    }
}
