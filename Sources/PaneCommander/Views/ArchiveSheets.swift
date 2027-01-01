import SwiftUI

struct PackArchiveSheet: View {
    let prompt: PackArchivePrompt
    let onConfirm: (String, Bool) -> String?
    let onCancel: () -> Void

    @State private var archiveName: String = ""
    @State private var useOppositePane: Bool = true
    @State private var errorMessage: String?
    @FocusState private var isNameFocused: Bool

    private var destinationPreview: String {
        let dir = useOppositePane ? prompt.oppositeDirectory : prompt.sourceDirectory
        return BookmarkFormatting.shortPath(dir.path)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Spakuj do archiwum ZIP (⌥F5)")
                    .font(.headline)
                Text(prompt.sourceURLs.count == 1
                     ? "Element: „\(prompt.sourceURLs[0].lastPathComponent)”"
                     : "Liczba elementów: \(prompt.sourceURLs.count)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                TextField("np. archiwum.zip", text: $archiveName)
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

            VStack(alignment: .leading, spacing: 6) {
                Picker("Katalog docelowy:", selection: $useOppositePane) {
                    Text("Przeciwny panel").tag(true)
                    Text("Bieżący panel").tag(false)
                }
                .pickerStyle(.segmented)

                Text(destinationPreview)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            HStack {
                Spacer()
                Button("Anuluj", role: .cancel) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button("Spakuj") {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 420)
        .onAppear {
            archiveName = prompt.defaultArchiveName
            useOppositePane = prompt.oppositeDirectory != prompt.sourceDirectory
            DispatchQueue.main.async {
                isNameFocused = true
            }
        }
    }

    private func submit() {
        if let err = onConfirm(archiveName, useOppositePane) {
            errorMessage = err
        }
    }
}

struct UnpackArchiveSheet: View {
    let prompt: UnpackArchivePrompt
    let onConfirm: (Bool) -> Void
    let onCancel: () -> Void

    @State private var intoSubfolder: Bool = true

    private var destinationPreview: String {
        let dir = intoSubfolder
            ? prompt.destinationDirectory.appendingPathComponent(prompt.defaultSubfolderName, isDirectory: true)
            : prompt.destinationDirectory
        return BookmarkFormatting.shortPath(dir.path)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Rozpakuj archiwum \(prompt.format.badgeLabel) (⌥F9)")
                    .font(.headline)
                Text("Archiwum: „\(prompt.archiveURL.lastPathComponent)”")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Toggle("Rozpakuj do podfolderu „\(prompt.defaultSubfolderName)/”", isOn: $intoSubfolder)
                .font(.system(size: 12))

            VStack(alignment: .leading, spacing: 2) {
                Text("Katalog docelowy:")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(destinationPreview)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            HStack {
                Spacer()
                Button("Anuluj", role: .cancel) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button("Rozpakuj") {
                    onConfirm(intoSubfolder)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 420)
    }
}
