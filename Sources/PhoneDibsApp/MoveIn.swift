import DibsCore
import PhoneLink
import SwiftUI

/// First start: the agents move into their phone.
struct MoveIn: View {
    let model: Model
    var done: () -> Void = {}
    @State var findings: [Finding] = []
    @State private var problem = ""
    @State private var name = ""
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("A phone of their own").font(.title2.bold())
                Text("This phone belongs to your agents. Nothing private should live on it.").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                if !problem.isEmpty { Label(problem, systemImage: "cable.connector.slash").foregroundStyle(.secondary) }
                ForEach(findings, id: \.text) { f in
                    Label {
                        Text(f.text).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: f.good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(f.good ? .green : .orange)
                    }
                }
                Button("Check again") { Task { await check() } }.controlSize(.small)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("What is it called?").font(.headline)
                TextField("Robin", text: $name).textFieldStyle(.roundedBorder).onSubmit(finish)
            }
            KVMSection(model: model)
            VStack(alignment: .leading, spacing: 6) {
                Text("Tell your agents").font(.headline)
                HStack {
                    Text("Run `dibs skill` and follow it whenever you need a phone.").textSelection(.enabled)
                    Spacer()
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("Run `dibs skill` and follow it whenever you need a phone.", forType: .string)
                        copied = true
                    }
                    .controlSize(.small)
                }
            }
            HStack {
                Spacer()
                Button("Done", action: finish).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
        .task {
            name = model.name ?? ""
            if findings.isEmpty { await check() }
        }
    }

    private func check() async {
        let result = await Task.detached { () -> Result<[Finding], Error> in
            Result {
                guard let phone = try Adb.phones().first else { throw PhoneError("No phone yet. Connect it with a cable and allow USB debugging") }
                return try HomeCheck.run(phone.serial)
            }
        }.value
        switch result {
        case let .success(list): (findings, problem) = (list, "")
        case let .failure(error): (findings, problem) = ([], error.localizedDescription)
        }
    }

    private func finish() {
        model.rename(name)
        done()
    }
}
