#if DEBUG && targetEnvironment(simulator)
import AVFAudio
import UIKit
import SwiftUI

@MainActor func verify(_ audio: Audio, bySet: Binding<Bool>) async {
    let original = bySet.wrappedValue
    defer { bySet.wrappedValue = original }
    bySet.wrappedValue = false
    let base = URL.documentsDirectory
    var results = ""
    func log(_ ok: Bool,_ name: String) {
        results += "\(ok ? "PASS" : "FAIL") \(name) \(audio.error ?? "")\n"
        try? results.write(to: base.appending(path: "verify.txt"), atomically: true, encoding: .utf8)
    }
    func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
    func until(_ condition: () -> Bool) async {
        for _ in 0..<600 {
            if condition() || audio.error != nil { break }
            await wait(25)
        }
    }
    func capture(_ name: String) {
        guard let window = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try? image.pngData()?.write(to: base.appending(path: name+".png"))
    }
    await wait(700)
    capture("desk")
    let sample = Show.sample
    let score = Score(sample)
    do {
        let file = base.appending(path: "trial.json")
        let share = base.appending(path: "share.json")
        var lib = Library()
        lib.shows[0].name = "Offline change"
        try lib.save(file)
        let restored = try Library.load(file).shows[0]
        try Library.export(restored,to: share)
        let copy = try Library.imported(share)
        log(copy.name == "Offline change" && copy.id != restored.id && Score(copy).pulses[19].bpm == 144,"save, reopen, export, import")
    } catch { log(false,error.localizedDescription) }
    var options = Options()
    options.startCount = false
    options.loop = true
    func run(_ range: Range<Int>) {
        audio.start(Rep(score: score,range: range,options: options))
    }
    run(0..<17)
    await until { audio.display.index == 4 && audio.display.flash }
    await wait(35)
    capture("measureAccent")
    bySet.wrappedValue = true
    await until { audio.display.index == 5 && audio.display.flash }
    await wait(35)
    capture("setClicks")
    bySet.wrappedValue = false
    await until { audio.display.index == 6 && audio.display.flash }
    log(audio.rep != nil && audio.display.index >= 2,"audio running, output \(audio.route)")
    await wait(35)
    capture("tower")
    audio.pause()
    await wait(120)
    let position = audio.display
    await wait(650)
    log(audio.paused && audio.display == position,"pause")
    audio.mute()
    audio.pause()
    await wait(650)
    log(audio.muted && audio.display.index > position.index,"resume with muted pulse")
    audio.stop()
    run(19..<26)
    await until { audio.display.index == 19 && audio.display.flash }
    await until { audio.display.index == 19 && !audio.display.flash }
    await wait(35)
    capture("setStarts")
    log(audio.rep != nil && audio.display.index == 19,"mid-measure ramp start")
    bySet.wrappedValue = true
    await until { audio.display.index == 20 && audio.display.flash }
    await wait(35)
    log(audio.rep?.beats(audio.display,bySet: true).flash == .mute,"silent beat visible in set")
    capture("offBeat")
    bySet.wrappedValue = false
    audio.stop()
    options.count = 8
    options.startCount = true
    options.voice = .both
    run(0..<17)
    await until { audio.display.count >= 2 }
    log(audio.display.total == 8 && audio.display.count >= 2 && audio.rep != nil,"spoken + click 8 count")
    audio.stop()
    log(audio.rep == nil,"stop in count-in")
    options.startCount = false
    options.voice = .clicks
    run(24..<28)
    await until { audio.display.waiting }
    log(audio.display.hold == .part && audio.rep != nil,"end of Part 1")
    capture("hold")
    audio.advance()
    await until { audio.display.index == 25 }
    log(audio.rep != nil && audio.display.index == 25 && audio.display.count == 0,"Advance to Part 2 at 7/8, quarter = 168")
    audio.stop()
    run(39..<43)
    await wait(240)
    log(audio.rep != nil && audio.display.waiting,"free time")
    audio.advance()
    await wait(160)
    log(audio.rep != nil && audio.display.total == 4,"free time re-entry")
    audio.stop()
    run(39..<43)
    await wait(160)
    audio.stop()
    log(audio.display.waiting && audio.rep == nil,"stop in wait")
    run(0..<17)
    await wait(150)
    NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(),
        userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
    log(audio.rep == nil && audio.error?.contains("Output changed") == true,"synthetic route loss")
    await wait(300)
    audio.error = nil
    await wait(1100)
    run(0..<17)
    await wait(180)
    NotificationCenter.default.post(name: AVAudioSession.interruptionNotification,object: AVAudioSession.sharedInstance())
    log(audio.rep == nil && audio.error?.contains("interrupted") == true,"synthetic interruption")
    audio.error = nil
    log(true,"finished")
}
#endif
