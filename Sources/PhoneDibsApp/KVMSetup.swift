import AppKit
import PhoneDibsCore
import Observation
import SwiftUI

/// Finds, checks and connects a KVM. The password goes to the service once and is not kept here.
@MainActor @Observable final class KVMSetup {
    enum Stage { case ask, searching, blocked, missing, found, connecting, connected, skipped }

    var stage = Stage.ask
    var host = ""
    var mark = ""
    var user = "admin"
    var password = ""
    var source = ""
    var fromKeychain = false
    var state = ""
    var problem = ""
    @ObservationIgnored private let model: Model

    init(model: Model) { self.model = model }

    func refresh() async {
        let reply = await model.request(Request(.kvmState))
        guard reply.event == .ok else { return }
        state = reply.message ?? ""
        stage = .connected
    }

    /// Keeps trying while macOS blocks the way, so allowing it is enough to go on.
    func search() async {
        stage = .searching
        problem = ""
        while !Task.isCancelled {
            let reply = await model.request(Request(.kvmFind))
            if reply.event == .ok {
                guard let first = reply.message?.split(separator: "\n").first else { stage = .missing; return }
                host = String(first)
                return await look()
            }
            stage = .blocked
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func look() async {
        problem = ""
        stage = .searching
        var r = Request(.kvmLook)
        r.name = host.trimmingCharacters(in: .whitespaces)
        let reply = await model.request(r)
        if reply.event == .ok, let text = reply.message {
            (host, mark, stage) = (r.name ?? "", text, .found)
        } else {
            (problem, stage) = (reply.message ?? "No answer", .missing)
        }
    }

    func connect() async {
        var r = Request(.kvmAdd)
        r.name = host
        r.fingerprint = mark
        r.entry = Entry(name: "kvm", user: fromKeychain ? "" : user, password: password, apps: [], sites: [])
        r.source = fromKeychain ? source : nil
        password = ""
        problem = ""
        stage = .connecting
        let reply = await model.request(r)
        if reply.event == .ok { await refresh() } else { (problem, stage) = (reply.message ?? "That did not work", .found) }
    }

    func forget() async {
        let reply = await model.request(Request(.kvmRemove))
        if reply.event == .ok { stage = .ask } else { problem = reply.message ?? "" }
    }
}

struct KVMStep: View {
    @Bindable var kvm: KVMSetup
    @State private var search: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch kvm.stage {
            case .ask, .skipped:
                Text("A small box on the phone's HDMI and USB. With it you get the picture faster, and the phone can be reached even after a restart.").foregroundStyle(.secondary)
                choice("GL.iNet Comet", "Found and set up for you", "cable.connector") { find() }
                choice("PiKVM", "Experimental", "cpu") { find() }
                choice("No, just the phone", "You can add one later", "iphone") { kvm.stage = .skipped }
                if kvm.stage == .skipped { Label("Fine, a cable or Wi-Fi is enough.", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            case .searching:
                wait("Looking around on your network ...")
            case .blocked:
                Label("macOS asks you first", systemImage: "hand.raised.fill").font(.headline)
                Text("New apps may not look around on your network. Switch on **PhoneDibs** in the list, and this goes on by itself.").foregroundStyle(.secondary)
                Button("Open the list") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!) }.buttonStyle(.borderedProminent)
                wait("Waiting for your permission ...")
            case .missing:
                Text("Nothing found on this network. Is it switched on and in the same network as this Mac? You can also type its address.").foregroundStyle(.secondary)
                HStack {
                    TextField("192.168.1.20", text: $kvm.host).textFieldStyle(.roundedBorder)
                    Button("Connect") { Task { await kvm.look() } }.disabled(kvm.host.isEmpty)
                    Button("Search again") { find() }
                }
            case .found:
                Label("Found it at \(kvm.host)", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.headline)
                VStack(alignment: .leading, spacing: 4) {
                    Text(grouped).font(.system(.title3, design: .monospaced)).textSelection(.enabled)
                    Text("This is the fingerprint of its certificate. From now on the password goes only to this one device. If another one ever answers, it gets nothing.").font(.callout).foregroundStyle(.secondary)
                }
                Picker("", selection: $kvm.fromKeychain) { Text("Type its password").tag(false); Text("It is in my Keychain").tag(true) }.labelsHidden().pickerStyle(.segmented)
                HStack {
                    if kvm.fromKeychain { TextField("name of the Keychain entry", text: $kvm.source) } else {
                        TextField("user", text: $kvm.user).frame(width: 120)
                        SecureField("password", text: $kvm.password)
                    }
                    Button("Connect with Touch ID") { Task { await kvm.connect() } }.buttonStyle(.borderedProminent)
                        .disabled(kvm.fromKeychain ? kvm.source.isEmpty : kvm.password.isEmpty)
                }
                .textFieldStyle(.roundedBorder)
            case .connecting:
                wait("Confirm with Touch ID ...")
            case .connected:
                Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.headline)
                Text(kvm.state.isEmpty ? "keyboard ready, picture on" : kvm.state).foregroundStyle(.secondary)
                Text("The picture now comes over HDMI.").foregroundStyle(.secondary)
                Button("Forget this device") { Task { await kvm.forget() } }.controlSize(.small)
            }
            if !kvm.problem.isEmpty { Text(kvm.problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }
        .onDisappear {
            search?.cancel()
            kvm.password = ""
        }
    }

    private var grouped: String { kvm.mark.prefix(16).enumerated().map { $0 > 0 && $0 % 4 == 0 ? " \($1)" : "\($1)" }.joined().uppercased() }

    private func find() {
        search?.cancel()
        search = Task { await kvm.search() }
    }

    private func wait(_ text: String) -> some View {
        HStack { ProgressView().controlSize(.small); Text(text).foregroundStyle(.secondary) }
    }

    private func choice(_ title: String, _ hint: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title2).frame(width: 30).foregroundStyle(.orange)
                VStack(alignment: .leading) { Text(title).font(.headline); Text(hint).font(.callout).foregroundStyle(.secondary) }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(12)
            .contentShape(Rectangle())
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
