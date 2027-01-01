import Foundation
import Testing
@testable import PaneCommander

@Suite("LocalizationTests")
struct LocalizationTests {
    private static func loadStringsTable(language: String) throws -> [String: String] {
        let langBundle = try #require(L10n.bundle(forLanguage: language))
        let stringsURL = try #require(langBundle.url(forResource: "Localizable", withExtension: "strings"))
        let dict = try #require(NSDictionary(contentsOf: stringsURL) as? [String: String])
        return dict
    }

    private static func formatSpecifiers(in text: String) -> [String] {
        let pattern = #"%(?:\d+\$)?(?:@|lld|ld|d|u|f)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }
    }

    @Test("en.lproj and pl.lproj have 100% key parity, non-empty values, and matching format specifiers")
    func keyAndFormatParity() throws {
        let en = try Self.loadStringsTable(language: "en")
        let pl = try Self.loadStringsTable(language: "pl")

        #expect(!en.isEmpty)
        #expect(Set(en.keys) == Set(pl.keys))

        for (key, enValue) in en {
            let plValue = try #require(pl[key])
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty EN value for \(key)")
            #expect(!plValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty PL value for \(key)")
            #expect(
                Self.formatSpecifiers(in: enValue) == Self.formatSpecifiers(in: plValue),
                "Format specifier mismatch for \(key): en=\(enValue) vs pl=\(plValue)"
            )
        }
    }

    @Test("Spot-check English and Polish translations across core UI domains")
    func spotCheckTranslations() {
        #expect(L10n.text("column.name", language: "en") == "Name")
        #expect(L10n.text("column.name", language: "pl") == "Nazwa")

        #expect(L10n.text("fn.copy", language: "en") == "Copy")
        #expect(L10n.text("fn.copy", language: "pl") == "Kopiuj")

        #expect(L10n.text("fn.delete_permanently", language: "en") == "Delete permanently")
        #expect(L10n.text("fn.delete_permanently", language: "pl") == "Usuń trwale")

        #expect(L10n.text("bookmarks.badge.active", language: "en") == "Active tab")
        #expect(L10n.text("bookmarks.badge.active", language: "pl") == "Aktywna karta")

        #expect(L10n.text("sheet.unpack.button", language: "en") == "Unpack")
        #expect(L10n.text("sheet.unpack.button", language: "pl") == "Rozpakuj")

        #expect(L10n.text("copy.suffix.first", language: "en") == " (copy)")
        #expect(L10n.text("copy.suffix.first", language: "pl") == " (kopia)")
    }
}
