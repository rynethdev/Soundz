import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var model: AppModel!
    private var subscriptions = Set<AnyCancellable>()
    private var localKeyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        model = AppModel()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Soundz")
            button.image?.isTemplate = true
            button.toolTip = "Soundz — música y ambiente"
            button.target = self
            button.action = #selector(togglePanel)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        popover.contentSize = NSSize(width: 370, height: 640)
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.contentViewController = NSHostingController(rootView: SoundzPanel(model: model))
        Publishers.CombineLatest(model.ambient.$isPlaying, model.music.$isPlaying)
            .sink { [weak self] ambient, music in
                self?.statusItem.button?.toolTip = ambient || music ? "Soundz — reproduciendo" : "Soundz — en pausa"
            }.store(in: &subscriptions)
        // Keep media controls local to the panel; no global keyboard permissions.
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "q", self?.popover.isShown == true {
                NSApp.terminate(nil)
                return nil
            }
            return event
        }
        showPanel()
    }

    @objc private func togglePanel() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Pausar todo", action: #selector(pauseAll), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Salir de Soundz", action: #selector(quit), keyEquivalent: "q").target = self
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else if popover.isShown { popover.performClose(nil) }
        else { showPanel() }
    }

    private func showPanel() {
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    func popoverDidShow(_ notification: Notification) { model.music.setPanelVisible(true) }
    func popoverDidClose(_ notification: Notification) { model.music.setPanelVisible(false) }
    @objc private func pauseAll() { model.pauseAll() }
    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        model?.shutdown()
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
    }
}
