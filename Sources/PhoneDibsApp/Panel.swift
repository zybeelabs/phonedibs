import AVFoundation
import PhoneDibsCore
import SwiftUI

struct Panel: View {
    let model: Model
    var openLogins: () -> Void = {}
    var openMoveIn: () -> Void = {}
    @State private var problem = ""

    var body: some View {
        VStack(spacing: 12) {
            ForEach(model.status.asks, id: \.id) { question($0) }
            if !problem.isEmpty { Text(problem).font(.caption).foregroundStyle(.red) }
            screen
            if model.viaKVM, model.adbGone {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("adb is gone. You see it over HDMI.", systemImage: "cable.connector")
                        Spacer()
                        Button(model.healing ? "Working ..." : "Bring it back") { model.heal() }.controlSize(.small).disabled(model.healing)
                    }
                    if !model.healed.isEmpty { Text(model.healed).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                .font(.caption)
            }
            TimelineView(.periodic(from: .now, by: 1)) { time in
                people(late: time.date.timeIntervalSince(model.statusAt))
            }
            HStack(spacing: 14) {
                Text(model.title).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button { model.send(taken ? .handback : .takeover) } label: {
                    Label(taken ? "Resume agents" : "Pause agents", systemImage: taken ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.plain).foregroundStyle(taken ? .orange : .secondary)
                .help(taken ? "Agents go on where they stopped" : "Agents stop where they are until you resume them")
                Button(action: openLogins) { Image(systemName: "key") }.buttonStyle(.plain).foregroundStyle(.secondary).help("Logins for agents")
                Button(action: openMoveIn) { Image(systemName: "gearshape") }.buttonStyle(.plain).foregroundStyle(.secondary).help("Set up phone, Comet or PiKVM, and security")
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .font(.caption)
        }
        .padding(14)
        .frame(width: 300)
    }

    private func question(_ ask: Ask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text("\(Text(ask.client.split(separator: "/").dropFirst().first.map(String.init) ?? ask.label).bold()) wants to sign in with \(Text(ask.entry).bold())")
            } icon: { Image(systemName: "key.fill").foregroundStyle(.orange) }
            Text(ask.place).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            HStack {
                Button("Allow once") { decide(ask, .once) }.buttonStyle(.borderedProminent)
                Button("Allow today") { decide(ask, .today) }
                Spacer()
                Button("No") { decide(ask, .no) }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private func decide(_ ask: Ask, _ decision: Decision) {
        var r = Request(.decide)
        r.ask = ask.id
        r.decision = decision
        Task {
            let reply = await model.request(r)
            problem = reply.event == .ok ? "" : reply.message ?? "That did not work"
        }
    }

    private var taken: Bool { model.status.paused }

    private var screen: some View {
        ZStack {
            Color.black
            VideoView(layer: model.layer, crop: model.viaKVM).opacity(model.picture == .live ? 1 : 0)
            switch model.picture {
            case .live: EmptyView()
            case .connecting: ProgressView().controlSize(.small).tint(.white)
            case .asleep:
                VStack(spacing: 10) {
                    Image(systemName: "moon.zzz").font(.largeTitle)
                    Text("The phone is asleep")
                    Button("Wake it") { model.wake() }
                }
            case let .failed(why): Text(why).multilineTextAlignment(.center).padding()
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(width: min(272, 480 * model.aspect), height: min(480, 272 / model.aspect))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(taken ? Color.orange : .gray.opacity(0.3), lineWidth: taken ? 3 : 1))
    }

    @ViewBuilder private func people(late: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let left = model.status.handsOn {
                Text("Hands on. Back to work in \(duration(left - late)).").foregroundStyle(.secondary)
            }
            if let h = model.status.holder {
                HStack {
                    Image(systemName: taken ? "pause.circle.fill" : "play.circle.fill").foregroundStyle(taken ? .orange : .green)
                    name(h.id, h.label)
                    Spacer()
                    Text(h.steps.isEmpty ? "idle" : h.steps.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(1)
                    Text(duration(h.heldFor + late)).monospacedDigit().foregroundStyle(.secondary)
                    Button { model.send(.evict) } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.plain).help("Take the phone away from this agent")
                }
            } else {
                Text(taken ? "Agents are paused." : "Nobody is on it.").foregroundStyle(.secondary)
            }
            ForEach(Array(model.status.queue.enumerated()), id: \.element.id) { i, w in
                HStack {
                    Text("\(i + 1).").monospacedDigit().foregroundStyle(.secondary)
                    name(w.id, w.label)
                    Spacer()
                    Text("waiting \(duration(w.waitingFor + late))").monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func name(_ id: String, _ label: String) -> some View {
        let agent = id.split(separator: ":").first.map(String.init) ?? id
        let sub = id.split(separator: "/").dropFirst().first.map { " · \($0)" } ?? ""
        return Text("\(Text(label.isEmpty ? agent : label).bold())\(Text(sub).foregroundStyle(.secondary))").lineLimit(1).help(id)
    }
}

private struct VideoView: NSViewRepresentable {
    let layer: AVSampleBufferDisplayLayer
    let crop: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    /// The KVM sends the phone in the middle of a wide picture.
    func updateNSView(_: NSView, context: Context) { layer.videoGravity = crop ? .resizeAspectFill : .resizeAspect }
}
