import Foundation

enum L10n {
    static let resourceBundle: Bundle = {
        if Bundle.main.url(forResource: "Localizable", withExtension: "strings") != nil {
            return .main
        }
        return .module
    }()

    static func text(_ key: String) -> String {
        resourceBundle.localizedString(forKey: key, value: nil, table: "Localizable")
    }

    static func format(_ key: String, _ args: CVarArg...) -> String {
        let template = text(key)
        return String(format: template, locale: Locale.current, arguments: args)
    }

    static func bundle(forLanguage code: String) -> Bundle? {
        guard let path = resourceBundle.path(forResource: code, ofType: "lproj") else {
            return nil
        }
        return Bundle(path: path)
    }

    static func text(_ key: String, language: String) -> String {
        guard let langBundle = bundle(forLanguage: language) else {
            return key
        }
        return langBundle.localizedString(forKey: key, value: nil, table: "Localizable")
    }
}
