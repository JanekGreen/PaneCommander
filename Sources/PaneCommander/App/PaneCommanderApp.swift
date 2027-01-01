import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        if Bundle.main.bundleURL.pathExtension != "app",
           let iconURL = Bundle.module.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = iconImage
        }
        NSApplication.shared.activate()

        DispatchQueue.main.async {
            Self.rebindCloseWindowShortcut()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// Rebinds system "Close Window" (`⌘W`) to `⌘⇧W` so `⌘W` reliably closes the active tab.
    private static func rebindCloseWindowShortcut() {
        guard let mainMenu = NSApp.mainMenu else { return }
        for item in mainMenu.items {
            guard let submenu = item.submenu else { continue }
            for subItem in submenu.items {
                if subItem.action == #selector(NSWindow.performClose(_:)),
                   subItem.keyEquivalent.lowercased() == "w",
                   subItem.keyEquivalentModifierMask.intersection([.command, .option, .control, .shift]) == .command {
                    subItem.keyEquivalentModifierMask = [.command, .shift]
                }
            }
        }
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
                Button("Przełącz panel (Tab)") {
                    appState.switchActivePane()
                }

                Button("Edytuj ścieżkę") {
                    appState.beginEditingPathInActivePane()
                }
                .keyboardShortcut("l", modifiers: .command)

                Button("Ulubione") {
                    appState.toggleBookmarksPopover()
                }
                .keyboardShortcut("d", modifiers: .command)

                Button("Szukaj...") {
                    appState.openSearchPalette()
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("Katalog nadrzędny") {
                    appState.handleBackspaceInActivePane()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)

                Button("Otwórz zaznaczony element") {
                    appState.activateCurrentItem(in: appState.activePane)
                }
                .keyboardShortcut(.downArrow, modifiers: .command)

                Divider()

                Button("Nowa karta") {
                    appState.addTabInActivePane()
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("Zamknij kartę") {
                    appState.closeActiveTab()
                }
                .keyboardShortcut("w", modifiers: .command)
                .disabled(appState.pane(appState.activePane).tabs.count <= 1)

                Button("Następna karta") {
                    appState.cycleTabInActivePane(forward: true)
                }
                .keyboardShortcut("]", modifiers: [.command, .shift])

                Button("Poprzednia karta") {
                    appState.cycleTabInActivePane(forward: false)
                }
                .keyboardShortcut("[", modifiers: [.command, .shift])
            }

            CommandMenu("Operacje") {
                Button("Podgląd QuickLook (F3)") {
                    appState.toggleQuickLook()
                }

                Divider()

                Button("Kopiuj (F5)") {
                    appState.requestTransfer(kind: .copy)
                }

                Button("Spakuj do ZIP (⌥F5)") {
                    appState.requestPackZip()
                }

                Button("Rozpakuj archiwum (⌥F9)") {
                    appState.requestUnpackArchive()
                }

                Button("Przenieś (F6)") {
                    appState.requestTransfer(kind: .move)
                }

                Button("Zmień nazwę (⇧F6)") {
                    appState.requestInlineRename()
                }

                Divider()

                Button("Nowy folder (F7)") {
                    appState.requestNewItem(isFile: false)
                }

                Button("Nowy plik (⇧F7)") {
                    appState.requestNewItem(isFile: true)
                }

                Divider()

                Button("Usuń do Kosza (F8)") {
                    appState.requestDelete(permanentOnly: false)
                }

                Button("Usuń na stałe (⇧F8)") {
                    appState.requestDelete(permanentOnly: true)
                }

                Divider()

                Button("Otwórz w Terminalu (F12)") {
                    appState.openTerminalInActivePane()
                }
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
