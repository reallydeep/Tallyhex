// PromptLensApp.swift — PromptLens
// Entry point. Menu bar only — no Dock icon.
import SwiftUI
import AppKit
import PromptLensCore

@main
struct PromptLensApp: App {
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

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var engine: UsageEngine!
    private var settingsWindow: NSWindow?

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

        // React to context health changes → update icon tint
        Task { @MainActor in
            for await _ in engine.$snapshot.values {
                self.updateMenuBarIcon()
            }
        }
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
        guard var image = NSImage(systemSymbolName: name, accessibilityDescription: "PromptLens")?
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
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 280),
                styleMask:   [.titled, .closable],
                backing:     .buffered,
                defer:       false
            )
            window.title = "PromptLens Settings"
            window.contentViewController = NSHostingController(rootView: SettingsView())
            window.center()
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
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
    static let openSettings = Notification.Name("promptlens.openSettings")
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
