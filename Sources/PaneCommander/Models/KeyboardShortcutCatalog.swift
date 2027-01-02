import Foundation

struct KeyboardShortcutItem: Identifiable, Sendable, Equatable {
    let id: String
    let keys: String
    let descriptionKey: String

    var description: String {
        L10n.text(descriptionKey)
    }
}

struct KeyboardShortcutSection: Identifiable, Sendable, Equatable {
    let id: String
    let titleKey: String
    let items: [KeyboardShortcutItem]

    var title: String {
        L10n.text(titleKey)
    }
}

enum KeyboardShortcutCatalog {
    static var sections: [KeyboardShortcutSection] {
        [
            KeyboardShortcutSection(
                id: "navigation",
                titleKey: "shortcuts.section.navigation",
                items: [
                    KeyboardShortcutItem(id: "nav.tab", keys: "Tab", descriptionKey: "shortcuts.item.nav.tab"),
                    KeyboardShortcutItem(id: "nav.sync", keys: "⌘=", descriptionKey: "shortcuts.item.nav.sync"),
                    KeyboardShortcutItem(id: "nav.move", keys: "↑ / ↓", descriptionKey: "shortcuts.item.nav.move"),
                    KeyboardShortcutItem(id: "nav.home_end", keys: "Home / End", descriptionKey: "shortcuts.item.nav.home_end"),
                    KeyboardShortcutItem(id: "nav.enter", keys: "Enter / ⌘↓", descriptionKey: "shortcuts.item.nav.enter"),
                    KeyboardShortcutItem(id: "nav.parent", keys: "Backspace / ⌘↑", descriptionKey: "shortcuts.item.nav.parent"),
                    KeyboardShortcutItem(id: "nav.mark", keys: "Space", descriptionKey: "shortcuts.item.nav.mark"),
                    KeyboardShortcutItem(id: "nav.select_all", keys: "⌘A", descriptionKey: "shortcuts.item.nav.select_all"),
                    KeyboardShortcutItem(id: "nav.deselect_all", keys: "⌘⇧A", descriptionKey: "shortcuts.item.nav.deselect_all"),
                    KeyboardShortcutItem(id: "nav.quick_filter", keys: "A–Z / 0–9", descriptionKey: "shortcuts.item.nav.quick_filter"),
                    KeyboardShortcutItem(id: "nav.esc", keys: "Esc", descriptionKey: "shortcuts.item.nav.esc"),
                    KeyboardShortcutItem(id: "nav.edit_path", keys: "⌘L", descriptionKey: "shortcuts.item.nav.edit_path")
                ]
            ),
            KeyboardShortcutSection(
                id: "tabs",
                titleKey: "shortcuts.section.tabs",
                items: [
                    KeyboardShortcutItem(id: "tabs.new", keys: "⌘T", descriptionKey: "shortcuts.item.tabs.new"),
                    KeyboardShortcutItem(id: "tabs.close", keys: "⌘W", descriptionKey: "shortcuts.item.tabs.close"),
                    KeyboardShortcutItem(id: "tabs.next", keys: "⌘⇧] / ⌃Tab", descriptionKey: "shortcuts.item.tabs.next"),
                    KeyboardShortcutItem(id: "tabs.prev", keys: "⌘⇧[ / ⌃⇧Tab", descriptionKey: "shortcuts.item.tabs.prev")
                ]
            ),
            KeyboardShortcutSection(
                id: "search_view",
                titleKey: "shortcuts.section.search_view",
                items: [
                    KeyboardShortcutItem(id: "view.search", keys: "⌘F", descriptionKey: "shortcuts.item.view.search"),
                    KeyboardShortcutItem(id: "view.search_in_pane", keys: "⌥F7", descriptionKey: "shortcuts.item.view.search_in_pane"),
                    KeyboardShortcutItem(id: "view.reveal", keys: "⌘Enter", descriptionKey: "shortcuts.item.view.reveal"),
                    KeyboardShortcutItem(id: "view.bookmarks", keys: "⌘D", descriptionKey: "shortcuts.item.view.bookmarks"),
                    KeyboardShortcutItem(id: "view.add_bookmark", keys: "⌘⇧D", descriptionKey: "shortcuts.item.view.add_bookmark"),
                    KeyboardShortcutItem(id: "view.hidden", keys: "⌘.", descriptionKey: "shortcuts.item.view.hidden"),
                    KeyboardShortcutItem(id: "view.refresh", keys: "⌘R", descriptionKey: "shortcuts.item.view.refresh"),
                    KeyboardShortcutItem(id: "view.quicklook", keys: "F3", descriptionKey: "shortcuts.item.view.quicklook"),
                    KeyboardShortcutItem(id: "view.terminal", keys: "F12", descriptionKey: "shortcuts.item.view.terminal"),
                    KeyboardShortcutItem(id: "view.shortcuts", keys: "F1", descriptionKey: "shortcuts.item.view.shortcuts")
                ]
            ),
            KeyboardShortcutSection(
                id: "operations",
                titleKey: "shortcuts.section.operations",
                items: [
                    KeyboardShortcutItem(id: "ops.copy", keys: "F5", descriptionKey: "shortcuts.item.ops.copy"),
                    KeyboardShortcutItem(id: "ops.pack_zip", keys: "⌥F5", descriptionKey: "shortcuts.item.ops.pack_zip"),
                    KeyboardShortcutItem(id: "ops.unpack", keys: "⌥F9", descriptionKey: "shortcuts.item.ops.unpack"),
                    KeyboardShortcutItem(id: "ops.move", keys: "F6", descriptionKey: "shortcuts.item.ops.move"),
                    KeyboardShortcutItem(id: "ops.rename", keys: "⇧F6", descriptionKey: "shortcuts.item.ops.rename"),
                    KeyboardShortcutItem(id: "ops.new_folder", keys: "F7", descriptionKey: "shortcuts.item.ops.new_folder"),
                    KeyboardShortcutItem(id: "ops.new_file", keys: "⇧F7", descriptionKey: "shortcuts.item.ops.new_file"),
                    KeyboardShortcutItem(id: "ops.trash", keys: "F8", descriptionKey: "shortcuts.item.ops.trash"),
                    KeyboardShortcutItem(id: "ops.delete_permanent", keys: "⇧F8", descriptionKey: "shortcuts.item.ops.delete_permanent")
                ]
            )
        ]
    }

    static var totalShortcutCount: Int {
        sections.reduce(0) { $0 + $1.items.count }
    }

    static func filteredSections(matching rawQuery: String) -> [KeyboardShortcutSection] {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else {
            return sections
        }
        return sections.compactMap { section in
            let matchingItems = section.items.filter { item in
                item.keys.lowercased().contains(trimmed)
                    || item.description.lowercased().contains(trimmed)
            }
            guard !matchingItems.isEmpty else { return nil }
            return KeyboardShortcutSection(
                id: section.id,
                titleKey: section.titleKey,
                items: matchingItems
            )
        }
    }
}
