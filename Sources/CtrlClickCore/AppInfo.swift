import Foundation

/// Le nom et les emplacements de l'app. Tout renommage se fait ici (et dans scripts/build-app.sh).
public enum AppInfo {
    public static let name = "ctrlclick"
    public static let bundleID = "app.ctrlclick.mac"

    /// Adresse du projet public. Vide, l'app ne propose plus de contribuer à la bibliothèque.
    static let publicRepository = "https://github.com/theouassim/ctrlclick"
    public static var contributionPage: URL? {
        let address = env["CTRLCLICK_REPOSITORY"] ?? publicRepository
        return address.isEmpty ? nil : URL(string: "\(address)/blob/main/CONTRIBUTING.md")
    }

    private static let env = ProcessInfo.processInfo.environment
    private static let home = FileManager.default.homeDirectoryForCurrentUser

    /// Dossier de données. `CTRLCLICK_HOME` sert aux essais, pour ne pas toucher aux vraies données.
    public static var supportDirectory: URL {
        if let path = env["CTRLCLICK_HOME"] { return URL(fileURLWithPath: path) }
        return home.appending(path: "Library/Application Support/\(name)")
    }

    public static var servicesDirectory: URL {
        if let path = env["CTRLCLICK_SERVICES"] { return URL(fileURLWithPath: path) }
        return home.appending(path: "Library/Services")
    }

    public static var resourcesDirectory: URL {
        if let path = env["CTRLCLICK_RESOURCES"] { return URL(fileURLWithPath: path) }
        return Bundle.main.resourceURL ?? Bundle.main.bundleURL
    }

    public static var libraryDirectory: URL { resourcesDirectory.appending(path: "library") }
    public static var iconsDirectory: URL { resourcesDirectory.appending(path: "icons") }
}

public enum Lang {
    public static let isFrench: Bool = {
        if let forced = ProcessInfo.processInfo.environment["CTRLCLICK_LANG"] { return forced == "fr" }
        return (Locale.preferredLanguages.first ?? "en").hasPrefix("fr")
    }()
    public static var code: String { isFrench ? "fr" : "en" }
}

/// Texte d'interface dans la langue du système.
public func tr(_ fr: String, _ en: String) -> String { Lang.isFrench ? fr : en }
