import AVFoundation
import DibsCore
import Observation
import PhoneLink

@MainActor @Observable final class Model {
    enum Picture: Equatable { case connecting, live, asleep, failed(String) }

    var status = Status(Broker(), now: 0)
    var statusAt = Date()
    var picture = Picture.connecting
    var phone: Phone?
    var name = Settings.load().phoneName
    var title: String { name ?? phone?.model ?? "No phone" }

    func rename(_ text: String) {
        let new = plain(text.trimmingCharacters(in: .whitespaces))
        name = new.isEmpty ? phone?.model ?? "Phone" : new
        Settings.change { $0.phoneName = name }
    }

    var aspect = 9.0 / 19.5
    /// The picture comes over HDMI.
    var viaKVM = false
    var adbGone = false
    var healing = false
    var healed = ""
    @ObservationIgnored var statusChanged: () -> Void = {}
    @ObservationIgnored let layer = AVSampleBufferDisplayLayer()
    @ObservationIgnored private(set) var frames = 0

    @ObservationIgnored private let paths = Paths.standard
    @ObservationIgnored private let tool = Bundle.main.executableURL!.deletingLastPathComponent().appending(path: "dibs").path
    @ObservationIgnored private var mirror: Mirror?
    @ObservationIgnored private var hdmi: Line?
    @ObservationIgnored private var viewing = 0

    // MARK: service

    func watch() {
        let paths = paths, tool = tool
        Thread.detachNewThread { [weak self] in
            while true {
                if let line = paths.open(service: tool), line.send(Request(.watch)) {
                    while let status = line.receive(Reply.self)?.status {
                        DispatchQueue.main.async { MainActor.assumeIsolated { self?.show(status) } }
                    }
                }
                sleep(1)
            }
        }
    }

    @ObservationIgnored var sample = false  // selftest shows made-up data

    func warmUp() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = ["warmup"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.qualityOfService = .utility
        try? p.run()
    }

    private func show(_ new: Status) {
        if sample { return }
        status = new
        statusAt = Date()
        statusChanged()
    }

    func send(_ op: Request.Op, client: Client? = nil) {
        let paths = paths, tool = tool
        DispatchQueue.global(qos: .userInitiated).async {
            guard let line = paths.open(service: tool), line.send(Request(op, client: client)) else { return }
            _ = line.receive(Reply.self)
        }
    }

    /// Runs off the main thread; may take as long as a person needs for Touch ID.
    func request(_ r: Request) async -> Reply {
        let paths = paths, tool = tool
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let line = paths.open(service: tool)
                let reply = line?.send(r) == true ? line?.receive(Reply.self) : nil
                done.resume(returning: reply ?? Reply(.error, "The PhoneDibs service does not answer"))
            }
        }
    }

    // MARK: picture, only while somebody looks

    func startViewing() {
        stopViewing()
        let round = viewing
        picture = .connecting
        Thread.detachNewThread { [weak self] in
            while true {
                let outcome: Picture
                do {
                    // HDMI first: quicker, and the phone has no work with it.
                    try self?.watchHDMI(round)
                    guard let phone = try Adb.phones().first else { throw PhoneError("No phone connected") }
                    guard let url = Bundle.main.url(forResource: "scrcpy-server", withExtension: nil), let server = try? Data(contentsOf: url)
                    else { throw PhoneError("The app is incomplete; please install it again") }
                    if Adb.isAwake(phone.serial) {
                        let mirror = Mirror(serial: phone.serial, server: server)
                        guard DispatchQueue.main.sync(execute: { MainActor.assumeIsolated { self?.adopt(mirror, phone, round) ?? false } }) else { return }
                        try mirror.run { event in
                            nonisolated(unsafe) let event = event
                            DispatchQueue.main.async { MainActor.assumeIsolated { self?.show(event, round) } }
                        }
                        outcome = .connecting
                    } else {
                        outcome = .asleep
                        DispatchQueue.main.async { MainActor.assumeIsolated { self?.phone = phone } }
                    }
                } catch is CancellationError {
                    outcome = .connecting
                } catch {
                    outcome = .failed(error.localizedDescription)
                }
                guard DispatchQueue.main.sync(execute: { MainActor.assumeIsolated { self?.retry(outcome, round) ?? false } }) else { return }
                sleep(1)
            }
        }
    }

    func stopViewing() {
        viewing += 1
        mirror?.stop()
        mirror = nil
        hdmi?.stop()
        hdmi = nil
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
    }

    /// The picture through the KVM. Returns when there is none, throws when it ends.
    private nonisolated func watchHDMI(_ round: Int) throws {
        let (paths, tool) = DispatchQueue.main.sync { MainActor.assumeIsolated { (self.paths, self.tool) } }
        guard let line = paths.open(service: tool), line.send(Request(.kvmVideo, wait: 3)), line.receive(Reply.self)?.event == .ok else { return }
        let settings = Settings.load()
        let gone = (try? Adb.phones().first) == nil
        let mine = DispatchQueue.main.sync { MainActor.assumeIsolated { () -> Bool in
            guard round == viewing else { return false }
            hdmi = line
            viaKVM = true
            adbGone = gone
            aspect = settings.phoneAspect
            return true
        } }
        guard mine else { return }
        var picture = KVMPicture(), count = 0, wide = false, dark = false
        while let data = line.receiveRaw() {
            guard let sample = picture.sample(data) else { continue }
            nonisolated(unsafe) let event = Mirror.Event.frame(sample, key: false)
            DispatchQueue.main.async { MainActor.assumeIsolated { self.show(event, round) } }
            count += 1
            if count == 1 || count % (dark ? 15 : 90) == 0, let image = Snapshot.decode(sample) {
                dark = KVMPicture.isDark(image)
                wide = !dark && KVMPicture.isWide(image, aspect: settings.phoneAspect)
                let (nowWide, nowDark, nowGone) = (wide, dark, count % 270 == 0 ? (try? Adb.phones().first) == nil : nil as Bool?)
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    guard round == self.viewing else { return }
                    self.picture = nowDark ? .asleep : .live
                    self.aspect = nowWide ? 1 / settings.phoneAspect : settings.phoneAspect
                    if let nowGone { self.adbGone = nowGone }
                } }
            }
        }
        throw CancellationError()
    }

    func heal() {
        healing = true
        healed = ""
        let tool = tool
        Task {
            healed = await Task.detached {
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: tool)
                p.arguments = ["kvm", "heal", "--as", "robin-doctor"]
                p.standardOutput = pipe
                p.standardError = pipe
                guard (try? p.run()) != nil else { return "That did not work" }
                let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                let r = Process()
                r.executableURL = p.executableURL
                r.arguments = ["release", "--as", "robin-doctor"]
                r.standardOutput = FileHandle.nullDevice
                try? r.run()
                return text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "dibs: ", with: "")
            }.value
            healing = false
        }
    }

    func wake() {
        guard let serial = phone?.serial else {
            var r = Request(.kvmKeys)
            r.keys = ["ShiftLeft"]
            Task { _ = await request(r) }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { Adb.wake(serial) }
    }

    private func adopt(_ new: Mirror, _ phone: Phone, _ round: Int) -> Bool {
        guard round == viewing else { return false }
        mirror = new
        viaKVM = false
        adbGone = false
        self.phone = phone
        return true
    }

    private func retry(_ outcome: Picture, _ round: Int) -> Bool {
        guard round == viewing else { return false }
        picture = outcome
        return true
    }

    private func show(_ event: Mirror.Event, _ round: Int) {
        guard round == viewing else { return }
        switch event {
        case let .size(width, height):
            aspect = Double(width) / Double(max(height, 1))

        case let .frame(sample, _):
            if layer.sampleBufferRenderer.status == .failed { layer.sampleBufferRenderer.flush() }
            layer.sampleBufferRenderer.enqueue(sample)
            frames += 1
            if picture != .live, !viaKVM { picture = .live }
        }
    }
}
