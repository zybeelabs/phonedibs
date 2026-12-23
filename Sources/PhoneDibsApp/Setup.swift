import PhoneDibsCore
import LocalAuthentication
import PhoneLink
import SwiftUI

/// The agents move into their phone: connect it, add a KVM, make it safe, tell the agents.
struct Setup: View {
    enum Step: Int, CaseIterable { case phone, kvm, security, agents }

    let model: Model
    var openLogins: () -> Void = {}
    var done: () -> Void = {}
    @State private var kvm: KVMSetup
    @State private var step: Step
    @State private var findings: [Finding]
    @State private var mac: [Finding] = []
    @State private var problem = ""
    @State private var name: String
    @State private var copied = false

    init(model: Model, kvm: KVMSetup? = nil, step: Step = .phone, findings: [Finding] = [], openLogins: @escaping () -> Void = {}, done: @escaping () -> Void = {}) {
        self.model = model
        self.openLogins = openLogins
        self.done = done
        _kvm = State(initialValue: kvm ?? KVMSetup(model: model))
        _step = State(initialValue: step)
        _findings = State(initialValue: findings)
        _name = State(initialValue: model.name ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: head.symbol).font(.system(size: 30)).foregroundStyle(.orange).frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(head.title).font(.title2.bold())
                    Text(head.text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 14) { content }.frame(maxWidth: .infinity, minHeight: 270, alignment: .topLeading)
            HStack {
                ForEach(Step.allCases, id: \.self) { s in Circle().fill(s == step ? .orange : .gray.opacity(0.3)).frame(width: 7, height: 7) }
                Spacer()
                if step != .phone { Button("Back") { go(-1) } }
                Button(step == .agents ? "Done" : "Next") { step == .agents ? finish() : go(1) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 540)
        .task { await kvm.refresh() }
        .task(id: step) { await check() }
    }

    private var head: (symbol: String, title: String, text: String) {
        switch step {
        case .phone: ("iphone", "A phone of their own", "This phone belongs to your agents. Nothing private should live on it.")
        case .kvm: ("display.and.arrow.down", "Do you have a Comet or a PiKVM?", "Optional, but it makes the phone faster to watch and hard to lose.")
        case .security: ("lock.shield", "Keep it safe", "What PhoneDibs checked, and what it will never do.")
        case .agents: ("sparkles", "Tell your agents", "\(model.title) is ready to work.")
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .phone:
            if let phone = model.phone {
                Label("\(phone.model) is connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.headline)
            } else {
                Label(problem.isEmpty ? "Waiting for a phone ..." : problem, systemImage: "cable.connector").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("On the phone: Settings > About phone > Software information, tap Build number seven times. Then Settings > Developer options, switch on USB debugging and plug in the cable.").font(.callout).foregroundStyle(.secondary)
            }
            Text("What is it called?").font(.headline).padding(.top, 8)
            TextField("Robin", text: $name).textFieldStyle(.roundedBorder)
        case .kvm: KVMStep(kvm: kvm)
        case .security:
            ForEach(findings + mac, id: \.text) { f in
                Label { Text(f.text).fixedSize(horizontal: false, vertical: true) } icon: {
                    Image(systemName: f.good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(f.good ? .green : .orange)
                }
            }
            Divider()
            Label("Agents use logins but never see a password. You allow each one.", systemImage: "key.fill")
            Label("Agents do not spend money.", systemImage: "creditcard.trianglebadge.exclamationmark")
            Label("PhoneDibs sends nothing to the internet: no cloud, no account, no telemetry.", systemImage: "house.fill")
            Button("Add a login for your agents ...", action: openLogins)
        case .agents:
            Text("Give this sentence to Claude Code, Codex or any other agent:")
            HStack {
                Text(sentence).font(.system(.body, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(sentence, forType: .string)
                    copied = true
                }
            }
            .padding(12)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            Text("Then look into the menu bar and watch them call dibs.").foregroundStyle(.secondary)
        }
    }

    private let sentence = "Run `phonedibs skill` and follow it whenever you need a phone."

    private func finish() {
        Settings.change { $0.setupDone = true }
        done()
    }

    private func go(_ by: Int) {
        if step == .phone { model.rename(name) }
        step = Step(rawValue: step.rawValue + by) ?? step
    }

    private func check() async {
        switch step {
        case .phone:
            // Plugging it in is enough, nobody has to press "again".
            while !Task.isCancelled, model.phone == nil {
                let result = await Task.detached { Result { try Adb.phones().first } }.value
                if case let .success(phone?) = result { model.phone = phone }
                if case let .failure(error) = result { problem = error.localizedDescription }
                try? await Task.sleep(for: .seconds(1.5))
            }
        case .security:
            let connected = kvm.stage == .connected
            let result = await Task.detached { () -> ([Finding], [Finding]) in
                let phone = (try? Adb.phones().first).flatMap { try? HomeCheck.run($0.serial) } ?? []
                return (phone, macFindings(kvm: connected))
            }.value
            if !result.0.isEmpty { findings = result.0 }
            mac = result.1
        default: break
        }
    }
}

/// The Mac's part of it: the Keychain is only as safe as the Mac.
private func macFindings(kvm: Bool) -> [Finding] {
    var out: [Finding] = []
    let touch = LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    out.append(Finding(good: true, text: touch ? "Touch ID confirms every login" : "Your Mac password confirms every login"))
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/fdesetup")
    p.arguments = ["status"]
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    if (try? p.run()) != nil {
        let on = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).contains("FileVault is On")
        out.append(Finding(good: on, text: on ? "This Mac's disk is encrypted" : "This Mac's disk is not encrypted. Switch on FileVault to protect the stored logins"))
    }
    if kvm { out.append(Finding(good: true, text: "The KVM is known by its certificate")) }
    return out
}
