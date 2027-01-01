import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct PaneCommanderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup("PaneCommander") {
            MainWindowView(appState: appState)
        }
        .defaultSize(width: 1180, height: 720)
        .windowToolbarStyle(.unifiedCompact(showsTitle: true))
        .commands {
            CommandMenu("Nawigacja") {
                Button("Przełącz panel") {
                    appState.switchActivePane()
                }
                .keyboardShortcut(.tab, modifiers: [])

                Button("Katalog nadrzędny") {
                    appState.handleBackspaceInActivePane()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)

                Button("Otwórz zaznaczony element") {
                    appState.activateCurrentItem(in: appState.activePane)
                }
                .keyboardShortcut(.downArrow, modifiers: .command)
            }

            CommandMenu("Widok") {
                Button(appState.showHidden ? "Ukryj pliki ukryte" : "Pokaż pliki ukryte") {
                    appState.toggleShowHidden()
                }
                .keyboardShortcut(".", modifiers: .command)

                Button("Odśwież aktywny panel") {
                    appState.refreshActivePane()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}
