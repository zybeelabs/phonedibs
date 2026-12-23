import DibsCore
import SwiftUI

/// Optional: a KVM that still sees the phone when adb is gone.
struct KVMSection: View {
    let model: Model
    @State private var state = ""
    @State private var connected = false
    @State private var host = ""
    @State private var mark = ""
    @State private var user = "admin"
    @State private var password = ""
    @State private var source = ""
    @State private var existing = false
    @State private var busy = false
    @State private var problem = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Comet or PiKVM").font(.headline)
            if connected {
                HStack {
                    Label(state, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Spacer()
                    Button("Forget") { act(Request(.kvmRemove)) { connected = false } }.controlSize(.small)
                }
            } else if mark.isEmpty {
                Text("Optional. It still sees the phone after a restart, when adb is off.").foregroundStyle(.secondary)
                HStack {
                    TextField("address, or leave empty and search", text: $host).textFieldStyle(.roundedBorder)
                    Button(host.isEmpty ? "Search" : "Look") { host.isEmpty ? search() : look() }.disabled(busy)
                }
            } else {
                Text("Found at \(host). Certificate **\(grouped)**. Only this device will ever get the password.").fixedSize(horizontal: false, vertical: true)
                Picker("", selection: $existing) { Text("I type the password").tag(false); Text("It is in my Keychain").tag(true) }.labelsHidden().pickerStyle(.segmented)
                HStack {
                    if existing { TextField("name of the Keychain entry", text: $source) } else {
                        TextField("user", text: $user).frame(width: 110)
                        SecureField("password", text: $password)
                    }
                    Button("Connect") { connect() }.disabled(busy)
                }
                .textFieldStyle(.roundedBorder)
            }
            if busy { ProgressView().controlSize(.small) }
            if !problem.isEmpty { Text(problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }
        .task { await refresh() }
        .onDisappear { password = "" }
    }

    private var grouped: String { mark.prefix(16).enumerated().map { $0 > 0 && $0 % 4 == 0 ? " \($1)" : "\($1)" }.joined().uppercased() }

    private func refresh() async {
        let reply = await model.request(Request(.kvmState))
        connected = reply.event == .ok
        state = reply.message ?? ""
        if !connected, !state.contains("there is no KVM") { problem = state }
    }

    private func search() {
        act(Request(.kvmFind)) { found in
            let hosts = found.split(separator: "\n").map(String.init)
            if let first = hosts.first { host = first; look() } else { problem = "None found on this network. Type its address." }
        }
    }

    private func look() {
        var r = Request(.kvmLook)
        r.name = host
        act(r) { mark = $0 }
    }

    private func connect() {
        var r = Request(.kvmAdd)
        r.name = host
        r.fingerprint = mark
        r.entry = Entry(name: "kvm", user: existing ? "" : user, password: password, apps: [], sites: [])
        r.source = existing ? source : nil
        password = ""
        act(r) { _ in Task { await refresh() } }
    }

    private func act(_ r: Request, _ then: @escaping () -> Void) { act(r) { _ in then() } }

    private func act(_ r: Request, _ then: @escaping (String) -> Void) {
        busy = true
        problem = ""
        Task {
            let reply = await model.request(r)
            busy = false
            if reply.event == .ok { then(reply.message ?? "") } else { problem = reply.message ?? "That did not work" }
        }
    }
}
