import AppKit
import SwiftUI

struct FunctionKeyBar: View {
    @Bindable var appState: AppState
    @State private var flagsMonitor: Any?

    var body: some View {
        let shift = appState.isShiftPressed
        let option = appState.isOptionPressed

        VStack(spacing: 0) {
            Divider()

            HStack(spacing: 4) {
                fnButton(
                    key: "F3",
                    label: "Podgląd",
                    isEnabled: true,
                    isDestructive: false,
                    action: { appState.toggleQuickLook() }
                )
                .help("Podgląd QuickLook (F3)")

                fnButton(
                    key: option ? "⌥F5" : "F5",
                    label: option ? "Spakuj ZIP" : "Kopiuj",
                    isEnabled: true,
                    isDestructive: false,
                    action: {
                        if option {
                            appState.requestPackZip()
                        } else {
                            appState.requestTransfer(kind: .copy)
                        }
                    }
                )

                fnButton(
                    key: shift ? "⇧F6" : "F6",
                    label: shift ? "Zmień nazwę" : "Przenieś",
                    isEnabled: true,
                    isDestructive: false,
                    action: {
                        if shift {
                            appState.requestInlineRename()
                        } else {
                            appState.requestTransfer(kind: .move)
                        }
                    }
                )

                fnButton(
                    key: shift ? "⇧F7" : "F7",
                    label: shift ? "Nowy plik" : "Nowy folder",
                    isEnabled: true,
                    isDestructive: false,
                    action: { appState.requestNewItem(isFile: shift) }
                )

                fnButton(
                    key: shift ? "⇧F8" : "F8",
                    label: shift ? "Usuń trwale" : "Usuń",
                    isEnabled: true,
                    isDestructive: shift,
                    action: { appState.requestDelete(permanentOnly: shift) }
                )

                fnButton(
                    key: option ? "⌥F9" : "F12",
                    label: option ? "Rozpakuj" : "Terminal",
                    isEnabled: true,
                    isDestructive: false,
                    action: {
                        if option {
                            appState.requestUnpackArchive()
                        } else {
                            appState.openTerminalInActivePane()
                        }
                    }
                )
                .help(option ? "Rozpakuj archiwum ZIP/RAR (⌥F9)" : "Otwórz w Terminalu (F12)")
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .onAppear {
            if flagsMonitor == nil {
                flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
                    let shiftActive = event.modifierFlags.contains(.shift)
                    let optionActive = event.modifierFlags.contains(.option)
                    Task { @MainActor in
                        if appState.isShiftPressed != shiftActive {
                            appState.isShiftPressed = shiftActive
                        }
                        if appState.isOptionPressed != optionActive {
                            appState.isOptionPressed = optionActive
                        }
                    }
                    return event
                }
            }
        }
        .onDisappear {
            if let monitor = flagsMonitor {
                NSEvent.removeMonitor(monitor)
                flagsMonitor = nil
            }
        }
    }

    private func fnButton(
        key: String,
        label: String,
        isEnabled: Bool,
        isDestructive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(key)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isDestructive ? Color.red : .secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isDestructive ? Color.red.opacity(0.14) : Color.secondary.opacity(0.14))
                    )
                Text(label)
                    .font(.system(size: 11.5, weight: isDestructive ? .medium : .regular))
                    .foregroundStyle(isDestructive ? Color.red : (isEnabled ? Color.primary : Color(nsColor: .tertiaryLabelColor)))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}
