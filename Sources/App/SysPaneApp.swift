import SwiftUI
import AppKit
import SysPaneCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        configureWindowLifecycleObservers()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()
    }

    private func configureWindowLifecycleObservers() {
        let nc = NotificationCenter.default
        let updateActive: () -> Void = { [weak self] in
            let app = NSApplication.shared
            let hasVisible = app.windows.contains { $0.isVisible && !$0.isMiniaturized }
            let isActive = app.isActive && !app.isHidden && hasVisible
            Task { @MainActor [weak self] in
                self?.appState?.setWindowActive(isActive)
            }
        }

        let names: [Notification.Name] = [
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification,
            NSApplication.didHideNotification,
            NSApplication.didUnhideNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification
        ]
        for name in names {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                updateActive()
            })
        }
    }
}

@main
struct SysPaneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup("SysPane") {
            MainWindowView()
                .environmentObject(appState)
                .frame(minWidth: 800, minHeight: 540)
                .onAppear {
                    appDelegate.appState = appState
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
        }
        .defaultSize(width: 920, height: 620)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("\(L10n.tr("nav.settings", fallback: "Settings"))...") {
                    appState.showSettingsSheet = true
                }
                .keyboardShortcut(",", modifiers: [.command])
            }
            CommandMenu(L10n.tr("menu.navigate", fallback: "Navigate")) {
                ForEach(NavigationTab.allCases) { tab in
                    Button(tab.title) {
                        appState.selectedTab = tab
                    }
                    .keyboardShortcut(tab.shortcutKey, modifiers: [.command])
                }
                Divider()
                Button(L10n.tr("action.refresh", fallback: "Refresh")) {
                    appState.refreshAll()
                }
                .keyboardShortcut("r", modifiers: [.command])
            }
        }
    }
}
