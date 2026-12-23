import AppKit
import DibsCore
import SwiftUI

@MainActor final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let model = Model()
    private var logins: NSWindow?

    func applicationDidFinishLaunching(_: Notification) {
        popover.behavior = .transient
        popover.delegate = self
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        model.statusChanged = { [weak self] in self?.showStatus() }
        showStatus()
        addEditMenu()
        model.watch()
        if CommandLine.arguments.contains("--selftest") { selftest() }
    }

    private func showStatus() {
        let s = model.status
        let (symbol, text) = !s.asks.isEmpty ? ("key.fill", "PhoneDibs: an agent asks for a login") : s.takenOver ? ("pause.circle.fill", "PhoneDibs: agents are paused")
            : s.holder != nil ? ("iphone.radiowaves.left.and.right", "PhoneDibs: an agent is using the phone") : ("iphone", "PhoneDibs: free")
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        item.button?.title = s.queue.isEmpty ? "" : " \(s.queue.count)"
        item.button?.toolTip = text
    }

    @objc private func toggle() {
        if popover.isShown { return popover.performClose(nil) }
        guard let button = item.button else { return }
        let host = NSHostingController(rootView: Panel(model: model, openLogins: { [weak self] in self?.showLogins() }))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        model.startViewing()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func showLogins() {
        popover.performClose(nil)
        let window = logins ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Logins for agents"
        window.isReleasedWhenClosed = false
        window.sharingType = .none  // keeps it out of screenshots and screen sharing
        window.contentViewController = NSHostingController(rootView: Logins(model: model))
        window.center()
        logins = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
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
            print("\(name): picture=\(m.picture) frames=\(m.frames) renderer=\(m.layer.sampleBufferRenderer.status.rawValue) "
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
            let host = NSHostingView(rootView: Logins(model: self.model, names: ["google", "shop"]))
            host.appearance = NSAppearance(named: .aqua)
            host.frame.size = host.fittingSize
            if let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: image)
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/logins.png"))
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
