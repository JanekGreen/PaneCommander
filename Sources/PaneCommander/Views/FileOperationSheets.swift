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
                Text(prompt.isFile ? L10n.text("sheet.new_file.title") : L10n.text("sheet.new_folder.title"))
                    .font(.headline)
                Text(BookmarkFormatting.shortPath(prompt.directoryURL.path))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            VStack(alignment: .leading, spacing: 6) {
                TextField(prompt.isFile ? L10n.text("sheet.new_file.placeholder") : L10n.text("sheet.new_folder.placeholder"), text: $name)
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
                Button(L10n.text("common.cancel"), role: .cancel) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button(L10n.text("common.create")) {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 380)
        .onAppear {
            name = prompt.isFile ? L10n.text("sheet.new_file.default") : L10n.text("sheet.new_folder.default")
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
        return L10n.format("sheet.delete.multi", prompt.targets.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: prompt.permanentOnly ? "exclamationmark.triangle.fill" : "trash")
                    .font(.system(size: 20))
                    .foregroundStyle(prompt.permanentOnly ? Color.red : Color.orange)

                Text(prompt.permanentOnly
                     ? L10n.format("sheet.delete.permanent.title", summaryTitle)
                     : L10n.format("sheet.delete.trash.title", summaryTitle))
                    .font(.headline)
                    .lineLimit(2)
            }

            Text(prompt.permanentOnly
                 ? L10n.text("sheet.delete.permanent.message")
                 : L10n.text("sheet.delete.trash.message"))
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
                        Text(L10n.format("sheet.delete.more_items", prompt.targets.count - 5))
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
                    Button(L10n.text("common.cancel"), role: .cancel) {
                        onCancel()
                    }
                    .keyboardShortcut(.defaultAction)

                    Button(L10n.text("sheet.delete.permanent.button"), role: .destructive) {
                        onDeletePermanently()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                } else {
                    Button(L10n.text("common.cancel"), role: .cancel) {
                        onCancel()
                    }
                    .keyboardShortcut(.cancelAction)

                    Button(L10n.text("sheet.delete.permanent.button"), role: .destructive) {
                        onDeletePermanently()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)

                    Button(L10n.text("sheet.delete.trash.button")) {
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
                Text(L10n.text("sheet.conflict.title"))
                    .font(.headline)
            }

            Text(L10n.format("sheet.conflict.message", prompt.destinationDirectory.lastPathComponent, prompt.conflictingNames.count))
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
                    Text(L10n.format("sheet.delete.more_items", prompt.conflictingNames.count - 5))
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
                Button(L10n.text("common.cancel"), role: .cancel) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(L10n.text("sheet.conflict.skip")) {
                    onResolve(.skip)
                }
                .buttonStyle(.bordered)

                Button(L10n.text("sheet.conflict.keep_both")) {
                    onResolve(.keepBoth)
                }
                .buttonStyle(.bordered)

                Button(L10n.text("sheet.conflict.overwrite")) {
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
