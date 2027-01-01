import Foundation
import AppKit
import SwiftUI
import SysPaneCore

@MainActor
@main
struct ScreenshotCapture {
    static func main() {
        let outDirPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/screenshots"
        let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let appState = AppState()
        let rootView = MainWindowView()
            .environmentObject(appState)
            .frame(width: 920, height: 620)

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(x: 0, y: 0, width: 920, height: 620)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 620),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "SysPane"
        window.contentView = hostingView
        window.center()

        // Wait up to 4.0s for initial async hardware refresh to complete.
        let deadline = Date().addingTimeInterval(4.0)
        while Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            if !appState.isRefreshing && appState.storage != nil {
                break
            }
        }
        // Let SwiftUI settle one extra beat.
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))

        let captures: [(filename: String, tab: NavigationTab, appearance: NSAppearance.Name)] = [
            ("overview-dark.png", .overview, .darkAqua),
            ("overview-light.png", .overview, .aqua),
            ("cleaner-dark.png", .cleaner, .darkAqua),
            ("storage-dark.png", .storage, .darkAqua),
            ("system-dark.png", .system, .darkAqua)
        ]

        for cap in captures {
            appState.selectedTab = cap.tab
            let appearance = NSAppearance(named: cap.appearance)
            window.appearance = appearance
            hostingView.appearance = appearance
            hostingView.needsLayout = true
            hostingView.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))

            let bounds = hostingView.bounds
            guard let rep = hostingView.bitmapImageRepForCachingDisplay(in: bounds) else {
                fputs("Failed to allocate bitmap rep for \(cap.filename)\n", stderr)
                continue
            }
            hostingView.cacheDisplay(in: bounds, to: rep)

            guard let png = rep.representation(using: .png, properties: [:]) else {
                fputs("Failed to encode PNG for \(cap.filename)\n", stderr)
                continue
            }
            let target = outDir.appendingPathComponent(cap.filename)
            do {
                try png.write(to: target, options: .atomic)
                print("Saved \(cap.filename) (\(png.count) bytes)")
            } catch {
                fputs("Failed to write \(cap.filename): \(error)\n", stderr)
            }
        }

        exit(0)
    }
}
