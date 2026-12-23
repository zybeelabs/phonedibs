import AppKit
import PhoneDibsCore
import PhoneLink
import SwiftUI

@MainActor final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let model = Model()
    private var logins: NSWindow?
    private var moveIn: NSWindow?

    func applicationDidFinishLaunching(_: Notification) {
        // After an update the old version may still be running: the new one takes over.
        let old = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").filter { $0 != .current }
        if !old.isEmpty, !CommandLine.arguments.contains("--selftest") {
            old.forEach { $0.terminate() }
            model.send(.stop)  // its service too; watching starts ours
        }
        popover.behavior = .transient
        popover.delegate = self
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        model.statusChanged = { [weak self] in self?.showStatus() }
        showStatus()
        addEditMenu()
        model.watch()
        if CommandLine.arguments.contains("--selftest") { return selftest() }
        model.warmUp()
        if CommandLine.arguments.contains("--setup-kvm") { showMoveIn(.kvm) } else if CommandLine.arguments.contains("--setup") || Settings.load().setupDone != true { showMoveIn() }
    }

    private func showStatus() {
        let s = model.status
        let (symbol, text) = !s.asks.isEmpty ? ("key.fill", "PhoneDibs: an agent asks for a login") : s.paused ? ("pause.circle.fill", "PhoneDibs: agents are paused")
            : s.holder != nil ? ("iphone.radiowaves.left.and.right", "PhoneDibs: an agent is at work") : ("iphone", "PhoneDibs: free")
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        item.button?.title = s.queue.isEmpty ? "" : " \(s.queue.count)"
        item.button?.toolTip = text
    }

    @objc private func toggle() {
        if popover.isShown { return popover.performClose(nil) }
        guard let button = item.button else { return }
        let host = NSHostingController(rootView: Panel(model: model, openLogins: { [weak self] in self?.showLogins() }, openMoveIn: { [weak self] in self?.showMoveIn() }))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        model.startViewing()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func show(_ window: inout NSWindow?, _ title: String, _ content: NSViewController) {
        popover.performClose(nil)
        let w = window ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        w.title = title
        w.isReleasedWhenClosed = false
        w.contentViewController = content
        w.delegate = self
        w.setContentSize(content.view.fittingSize)
        w.center()
        window = w
        NSApp.setActivationPolicy(.regular)  // in the Dock while a window is open, so that nobody loses it
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
    }

    func windowWillClose(_ note: Notification) {
        let closing = note.object as? NSWindow
        if ![logins, moveIn].contains(where: { $0 !== closing && $0?.isVisible == true }) { NSApp.setActivationPolicy(.accessory) }
    }

    /// Opening the app again, from the Dock, Spotlight or Finder.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        if let open = [moveIn, logins].compactMap({ $0 }).first(where: \.isVisible) {
            NSApp.activate(ignoringOtherApps: true)
            open.makeKeyAndOrderFront(nil)
        } else if Settings.load().setupDone != true { showMoveIn() } else if !popover.isShown {
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.async { self.toggle() }  // once the app is in front, or the panel closes again at once
        }
        return false
    }

    private func showLogins() {
        show(&logins, "Logins for agents", NSHostingController(rootView: Logins(model: model)))
        logins?.sharingType = .none  // keeps it out of screenshots and screen sharing
    }

    private func showMoveIn(_ step: Setup.Step = .phone) {
        moveIn?.close()
        moveIn = nil
        show(&moveIn, "Set up PhoneDibs", NSHostingController(rootView: Setup(model: model, step: step, openLogins: { [weak self] in self?.showLogins() }, done: { [weak self] in self?.moveIn?.close() })))
    }

    /// Without a menu, copy and paste do not work in text fields.
    private func addEditMenu() {
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy), "c"), ("Paste", #selector(NSText.paste), "v"), ("Select All", #selector(NSText.selectAll), "a")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        let bar = NSMenu(), item = NSMenuItem()
        item.submenu = edit
        bar.addItem(NSMenuItem())
        bar.addItem(item)
        NSApp.mainMenu = bar
    }

    func popoverDidClose(_: Notification) {
        model.stopViewing()
        popover.contentViewController = nil
    }

    /// Opens the panel, pauses and resumes the agents; used by scripts/app-check.sh.
    private func selftest() {
        let folder = CommandLine.arguments.last ?? "."
        popover.behavior = .applicationDefined
        func at(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated(work) }
        }
        func report(_ name: String) {
            let m = model, s = m.status
            print("\(name): picture=\(m.picture) hdmi=\(m.viaKVM) frames=\(m.frames) renderer=\(m.layer.sampleBufferRenderer.status.rawValue) "
                + "holder=\(s.holder?.id ?? "-") queue=\(s.queue.count) yours=\(s.takenOver)")
            fflush(stdout)
            guard let view = popover.contentViewController?.view, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        at(1) { self.toggle(); self.popover.appearance = NSAppearance(named: .aqua) }
        at(5) { report("agent"); self.model.send(.takeover) }
        at(6.5) { report("paused"); self.model.send(.handback) }
        at(8) {
            report("resumed")
            self.model.sample = true
            self.model.status = Status(Broker(), asks: [Ask(id: 1, client: "claude:1/checkout", label: "shop", entry: "google", place: "accounts.example.com")], now: 0)
        }
        at(8.6) {
            report("ask")
            @MainActor func draw(_ view: some View, _ name: String) {
                let host = NSHostingView(rootView: view)
                host.appearance = NSAppearance(named: .aqua)
                host.frame.size = host.fittingSize
                guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
                host.cacheDisplay(in: host.bounds, to: image)
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
            }
            draw(Logins(model: self.model, names: ["google", "shop"]), "logins")
            let findings = [Finding(good: true, text: "One account, its own"), Finding(good: false, text: "There is a SIM card. Agents could call, text and read your codes")]
            for (name, step, kvm) in [("1-phone", Setup.Step.phone, KVMSetup.Stage.ask), ("2-ask", .kvm, .ask), ("3-blocked", .kvm, .blocked), ("4-found", .kvm, .found), ("5-connected", .kvm, .connected), ("6-security", .security, .connected), ("7-agents", .agents, .connected)] {
                let k = KVMSetup(model: self.model)
                k.stage = kvm
                k.host = "192.0.2.20"
                k.mark = "3f9a01c27be45d18" + String(repeating: "0", count: 48)
                draw(Setup(model: self.model, kvm: k, step: step, findings: findings), "setup-\(name)")
            }
            self.popover.close()
        }
        at(10) { NSApp.terminate(nil) }
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
