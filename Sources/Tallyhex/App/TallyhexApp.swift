// TallyhexApp.swift — Tallyhex
// Entry point. Menu bar only — no Dock icon.
import SwiftUI
import AppKit
import TallyhexCore

@main
struct TallyhexApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Settings window (accessible via gear icon in popover)
        Settings {
            SettingsView()
        }
    }
}

// ─────────────────────────────────────────
// MARK: - AppDelegate
// ─────────────────────────────────────────

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var engine: UsageEngine!
    private var settingsWindow: NSWindow?
    private var mainWindow: NSWindow?

    // ─────────────────────────────────────────────────────────────
    // Lifecycle
    // ─────────────────────────────────────────────────────────────

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide from Dock and App Switcher
        NSApp.setActivationPolicy(.accessory)

        engine = UsageEngine()
        setupStatusItem()
        setupPopover()
        engine.startMonitoring()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(openSettingsWindow),
            name: .openSettings,
            object: nil
        )

        NotificationCenter.default.addObserver(self, selector: #selector(openMainWindow), name: .openMainWindow, object: nil)

        // The app has no window at first, so the first launch shows where it lives.
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if let button = self.statusItem.button, !self.popover.isShown { self.showPopover(relativeTo: button) }
            }
        }

        // React to context health changes → update icon tint
        Task { @MainActor in
            for await _ in engine.$snapshot.values {
                self.updateMenuBarIcon()
            }
        }
    }

    /// Opening the app again from Finder or Spotlight shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openMainWindow()
        return false
    }

    // ─────────────────────────────────────────────────────────────
    // Status Bar
    // ─────────────────────────────────────────────────────────────

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.image  = makeMenuBarImage(status: .unknown)
        button.action = #selector(handleStatusItemClick)
        button.target = self
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover(relativeTo: sender)
        }
    }

    private func showPopover(relativeTo button: NSStatusBarButton) {
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    @MainActor private func updateMenuBarIcon() {
        statusItem.button?.image = makeMenuBarImage(status: engine.contextHealthStatus)
    }

    private func makeMenuBarImage(status: ContextHealthStatus) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let name   = "hexagon.fill"
        guard var image = NSImage(systemSymbolName: name, accessibilityDescription: "Tallyhex")?
            .withSymbolConfiguration(config) else { return nil }

        // Color only when context needs attention. Otherwise match the other menu bar icons.
        guard let tint = tintColor(for: status) else {
            image.isTemplate = true
            return image
        }
        image = image.tinted(with: tint)
        image.isTemplate = false
        return image
    }

    private func tintColor(for status: ContextHealthStatus) -> NSColor? {
        switch status {
        case .warning:  .systemOrange
        case .critical: .systemRed
        default:        nil
        }
    }

    // ─────────────────────────────────────────────────────────────
    // Settings Window
    // ─────────────────────────────────────────────────────────────

    @objc private func openSettingsWindow() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 360),
                styleMask:   [.titled, .closable],
                backing:     .buffered,
                defer:       false
            )
            window.title = "Tallyhex Settings"
            window.contentViewController = NSHostingController(rootView: SettingsView())
            window.center()
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // ─────────────────────────────────────────────────────────────
    // Main Window
    // ─────────────────────────────────────────────────────────────

    @objc private func openMainWindow() {
        popover.performClose(nil)
        if mainWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 720),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Tallyhex"
            window.contentViewController = NSHostingController(rootView: MainWindowView(engine: engine))
            window.setContentSize(NSSize(width: 1020, height: 720))
            window.contentMinSize = NSSize(width: 760, height: 480)
            window.center()
            window.setFrameAutosaveName("main")
            window.isReleasedWhenClosed = false
            window.delegate = self
            mainWindow = window
        }
        // A real window belongs in the Dock and app switcher. It leaves again when closed.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === mainWindow { NSApp.setActivationPolicy(.accessory) }
    }

    // ─────────────────────────────────────────────────────────────
    // Popover
    // ─────────────────────────────────────────────────────────────

    private func setupPopover() {
        popover = NSPopover()
        popover.behavior    = .transient
        popover.animates    = true

        // One engine for the whole app
        let rootView = PopoverView(engine: engine)
        let host = NSHostingController(rootView: rootView)
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
    }
}

// ─────────────────────────────────────────
// MARK: - Notification Names
// ─────────────────────────────────────────

extension Notification.Name {
    static let openSettings = Notification.Name("tallyhex.openSettings")
    static let openMainWindow = Notification.Name("tallyhex.openMainWindow")
}

// ─────────────────────────────────────────
// MARK: - NSImage + Tint
// ─────────────────────────────────────────

extension NSImage {
    func tinted(with color: NSColor) -> NSImage {
        let image = self.copy() as! NSImage
        image.lockFocus()
        color.set()
        let rect = NSRect(origin: .zero, size: image.size)
        rect.fill(using: .sourceAtop)
        image.unlockFocus()
        return image
    }
}
