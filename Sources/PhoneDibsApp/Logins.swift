import PhoneDibsCore
import SwiftUI

/// Saving and deleting ask for Touch ID in the service. This window never receives a stored password.
struct Logins: View {
    let model: Model
    @State var names: [String] = []
    @State private var name = ""
    @State private var user = ""
    @State private var password = ""
    @State private var source = ""
    @State private var sites = ""
    @State private var apps = ""
    @State private var message = ""
    @State private var existing = false
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Agents can use these logins but never see them. The first time, they have to ask you.").foregroundStyle(.secondary)
            if names.isEmpty { Text("Nothing stored yet.").foregroundStyle(.secondary) }
            ForEach(names, id: \.self) { entry in
                HStack {
                    Image(systemName: "key.fill").foregroundStyle(.orange)
                    Text(entry)
                    Spacer()
                    Button("Delete") { remove(entry) }.controlSize(.small)
                }
            }
            Divider()
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow { Text("Name"); TextField("google", text: $name) }
                GridRow { Text("Password from"); Picker("", selection: $existing) { Text("I type it").tag(false); Text("My Keychain").tag(true) }.labelsHidden().pickerStyle(.segmented) }
                if existing {
                    GridRow { Text("Keychain entry"); TextField("its exact name", text: $source) }
                    GridRow { Text("User"); TextField("empty: take it from the entry", text: $user) }
                } else {
                    GridRow { Text("User"); TextField("test@example.com", text: $user) }
                    GridRow { Text("Password"); SecureField("", text: $password) }
                }
                GridRow { Text("Only on sites"); TextField("accounts.google.com", text: $sites) }
                GridRow { Text("Only in apps"); TextField("com.google.android.gms", text: $apps) }
            }
            Text("Use test accounts. An agent that controls the phone could uncover a password after it was typed.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Text(message).foregroundStyle(failed ? .red : .secondary)
                Spacer()
                Button("Save with Touch ID") { save() }.buttonStyle(.borderedProminent).disabled(busy || name.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 460)
        .task { if names.isEmpty { await load() } }
        .onDisappear { password = "" }
    }

    private func words(_ text: String) -> [String] { text.split { ", \n".contains($0) }.map(String.init) }

    private func load() async {
        let reply = await model.request(Request(.vaultList))
        if reply.event == .ok { names = (reply.message ?? "").split(separator: "\n").map(String.init) }
    }

    private func save() {
        var r = Request(.vaultAdd)
        r.entry = Entry(name: name, user: user, password: existing ? "-" : password, apps: words(apps), sites: words(sites))
        r.source = existing ? source : nil
        if let problem = r.entry?.problem { return show(problem, failed: true) }
        run(r) { name = ""; user = ""; source = ""; sites = ""; apps = "" }
        password = ""
    }

    private func remove(_ entry: String) {
        var r = Request(.vaultRemove)
        r.name = entry
        run(r) {}
    }

    private func run(_ r: Request, then: @escaping () -> Void) {
        busy = true
        Task {
            let reply = await model.request(r)
            busy = false
            show(reply.message ?? "", failed: reply.event != .ok)
            if reply.event == .ok { then() }
            await load()
        }
    }

    private func show(_ text: String, failed: Bool) {
        message = text
        self.failed = failed
    }
}
