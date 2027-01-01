import SwiftUI

struct NewItemSheet: View {
    let prompt: NewItemPrompt
    let onConfirm: (String) -> String?
    let onCancel: () -> Void

    @State private var name: String = ""
    @State private var errorMessage: String?
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(prompt.isFile ? "Nowy plik (⇧F7)" : "Nowy folder (F7)")
                    .font(.headline)
                Text(BookmarkFormatting.shortPath(prompt.directoryURL.path))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            VStack(alignment: .leading, spacing: 6) {
                TextField(prompt.isFile ? "np. notatki.txt" : "np. NowyFolder", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($isNameFocused)
                    .onSubmit {
                        submit()
                    }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
            }

            HStack {
                Spacer()
                Button("Anuluj", role: .cancel) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button("Utwórz") {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 380)
        .onAppear {
            name = prompt.isFile ? "nowy_plik.txt" : "NowyFolder"
            DispatchQueue.main.async {
                isNameFocused = true
            }
        }
    }

    private func submit() {
        if let err = onConfirm(name) {
            errorMessage = err
        }
    }
}

struct DeleteConfirmationSheet: View {
    let prompt: DeletePrompt
    let onTrash: () -> Void
    let onDeletePermanently: () -> Void
    let onCancel: () -> Void

    private var summaryTitle: String {
        if prompt.targets.count == 1 {
            return "„\(prompt.targets[0].name)”"
        }
        return "\(prompt.targets.count) zaznaczonych elementów"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: prompt.permanentOnly ? "exclamationmark.triangle.fill" : "trash")
                    .font(.system(size: 20))
                    .foregroundStyle(prompt.permanentOnly ? Color.red : Color.orange)

                Text(prompt.permanentOnly
                     ? "Usunąć trwale \(summaryTitle)? (⇧F8)"
                     : "Usuń \(summaryTitle) (F8)")
                    .font(.headline)
                    .lineLimit(2)
            }

            Text(prompt.permanentOnly
                 ? "Te elementy zostaną natychmiast i trwale usunięte z dysku z pominięciem Kosza. Tej operacji nie można cofnąć."
                 : "Domyślnie elementy zostaną przeniesione do systemowego Kosza macOS. Możesz też usunąć je na stałe (⇧F8).")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            if prompt.targets.count > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(prompt.targets.prefix(5)) { entry in
                        Text("• \(entry.name)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if prompt.targets.count > 5 {
                        Text("… i jeszcze \(prompt.targets.count - 5)")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.secondary.opacity(0.08))
                )
            }

            HStack(spacing: 8) {
                Spacer()
                if prompt.permanentOnly {
                    Button("Anuluj", role: .cancel) {
                        onCancel()
                    }
                    .keyboardShortcut(.defaultAction)

                    Button("Usuń na stałe", role: .destructive) {
                        onDeletePermanently()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                } else {
                    Button("Anuluj", role: .cancel) {
                        onCancel()
                    }
                    .keyboardShortcut(.cancelAction)

                    Button("Usuń na stałe", role: .destructive) {
                        onDeletePermanently()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)

                    Button("Do Kosza") {
                        onTrash()
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(18)
        .frame(width: 430)
    }
}

struct ConflictResolutionSheet: View {
    let prompt: TransferConflictPrompt
    let onResolve: (NameConflictResolution) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 20))
                    .foregroundStyle(.orange)
                Text("Konflikt nazw w katalogu docelowym")
                    .font(.headline)
            }

            Text("W katalogu „\(prompt.destinationDirectory.lastPathComponent)” istnieją już elementy o tych samych nazwach (\(prompt.conflictingNames.count)):")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(prompt.conflictingNames.prefix(5), id: \.self) { name in
                    Text("• \(name)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if prompt.conflictingNames.count > 5 {
                    Text("… i jeszcze \(prompt.conflictingNames.count - 5)")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.secondary.opacity(0.08))
            )

            HStack(spacing: 8) {
                Button("Anuluj", role: .cancel) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Pomiń") {
                    onResolve(.skip)
                }
                .buttonStyle(.bordered)

                Button("Zachowaj oba") {
                    onResolve(.keepBoth)
                }
                .buttonStyle(.bordered)

                Button("Nadpisz") {
                    onResolve(.overwrite)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 450)
    }
}
