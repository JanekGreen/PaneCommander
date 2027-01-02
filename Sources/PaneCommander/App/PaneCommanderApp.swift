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
            CommandMenu(L10n.text("menu.navigation")) {
                Button(L10n.text("menu.nav.switch_pane")) {
                    appState.switchActivePane()
                }

                Button(L10n.text("menu.nav.sync_opposite_pane")) {
                    appState.matchOppositePaneToActive()
                }
                .keyboardShortcut("=", modifiers: .command)

                Button(L10n.text("menu.nav.edit_path")) {
                    appState.beginEditingPathInActivePane()
                }
                .keyboardShortcut("l", modifiers: .command)

                Button(L10n.text("menu.nav.bookmarks")) {
                    appState.toggleBookmarksPopover()
                }
                .keyboardShortcut("d", modifiers: .command)

                Button(L10n.text("menu.nav.add_bookmark")) {
                    appState.bookmarkCurrentDirectory()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button(L10n.text("menu.nav.search")) {
                    appState.openSearchPalette()
                }
                .keyboardShortcut("f", modifiers: .command)

                Button(L10n.text("menu.nav.search_in_pane")) {
                    appState.beginInlineSearchInActivePane()
                }

                Button(L10n.text("menu.nav.reveal_in_folder")) {
                    appState.revealCurrentSearchResultInFolder(in: appState.activePane)
                }
                .disabled(!appState.pane(appState.activePane).activeTab.hasActiveSearchQuery)

                Button(L10n.text("menu.nav.parent")) {
                    appState.handleBackspaceInActivePane()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)

                Button(L10n.text("menu.nav.open_selected")) {
                    appState.activateCurrentItem(in: appState.activePane)
                }
                .keyboardShortcut(.downArrow, modifiers: .command)

                Divider()

                Button(L10n.text("menu.nav.new_tab")) {
                    appState.addTabInActivePane()
                }
                .keyboardShortcut("t", modifiers: .command)

                Button(L10n.text("menu.nav.close_tab")) {
                    appState.closeActiveTab()
                }
                .keyboardShortcut("w", modifiers: .command)
                .disabled(appState.pane(appState.activePane).tabs.count <= 1)

                Button(L10n.text("menu.nav.next_tab")) {
                    appState.cycleTabInActivePane(forward: true)
                }
                .keyboardShortcut("]", modifiers: [.command, .shift])

                Button(L10n.text("menu.nav.prev_tab")) {
                    appState.cycleTabInActivePane(forward: false)
                }
                .keyboardShortcut("[", modifiers: [.command, .shift])

                Divider()

                Button(L10n.text("menu.nav.select_all")) {
                    appState.selectAllInActivePane()
                }

                Button(L10n.text("menu.nav.deselect_all")) {
                    appState.deselectAllInActivePane()
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            }

            CommandMenu(L10n.text("menu.operations")) {
                Button(L10n.text("menu.ops.quicklook")) {
                    appState.toggleQuickLook()
                }

                Divider()

                Button(L10n.text("menu.ops.copy")) {
                    appState.requestTransfer(kind: .copy)
                }

                Button(L10n.text("menu.ops.pack_zip")) {
                    appState.requestPackZip()
                }

                Button(L10n.text("menu.ops.unpack")) {
                    appState.requestUnpackArchive()
                }

                Button(L10n.text("menu.ops.move")) {
                    appState.requestTransfer(kind: .move)
                }

                Button(L10n.text("menu.ops.rename")) {
                    appState.requestInlineRename()
                }

                Divider()

                Button(L10n.text("menu.ops.new_folder")) {
                    appState.requestNewItem(isFile: false)
                }

                Button(L10n.text("menu.ops.new_file")) {
                    appState.requestNewItem(isFile: true)
                }

                Divider()

                Button(L10n.text("menu.ops.trash")) {
                    appState.requestDelete(permanentOnly: false)
                }

                Button(L10n.text("menu.ops.delete_permanently")) {
                    appState.requestDelete(permanentOnly: true)
                }

                Divider()

                Button(L10n.text("menu.ops.terminal")) {
                    appState.openTerminalInActivePane()
                }
            }

            CommandMenu(L10n.text("menu.view")) {
                Button(appState.showHidden ? L10n.text("menu.view.hide_hidden") : L10n.text("menu.view.show_hidden")) {
                    appState.toggleShowHidden()
                }
                .keyboardShortcut(".", modifiers: .command)

                Button(L10n.text("menu.view.refresh")) {
                    appState.refreshActivePane()
                }
                .keyboardShortcut("r", modifiers: .command)
            }

            CommandGroup(replacing: .help) {
                Button(L10n.text("menu.help.shortcuts")) {
                    appState.toggleShortcutsSheet()
                }
            }
        }
    }
}
