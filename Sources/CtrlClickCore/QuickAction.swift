import Foundation

/// Fabrique les actions rapides du Finder dans `~/Library/Services`.
/// Elles ne contiennent qu'un appel vers l'app, avec l'identifiant de la commande.
public struct QuickActions {
    static let marker = "CtrlClickCommandID"
    public let directory: URL
    public let executable: URL

    public init(directory: URL = AppInfo.servicesDirectory,
                executable: URL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])) {
        self.directory = directory
        self.executable = executable
    }

    public func install(_ command: Command) throws {
        guard Validator.isValidID(command.id) else { throw ValidationError.identifier }
        try remove(id: command.id)
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        // On construit à côté puis on déplace : `moveItem` échoue si le nom existe, donc rien n'est écrasé.
        let staging = try JobDirectory.make()
        defer { try? fm.removeItem(at: staging) }
        let bundle = staging.appending(path: "action.workflow"), contents = bundle.appending(path: "Contents")
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        try plist(info(for: command)).write(to: contents.appending(path: "Info.plist"))
        try plist(document(for: command)).write(to: contents.appending(path: "document.wflow"))

        for title in [command.name, "\(command.name) (\(AppInfo.name))"] {
            let target = directory.appending(path: "\(title).workflow")
            if fm.fileExists(atPath: target.path) { continue }
            try fm.moveItem(at: bundle, to: target)
            return
        }
        throw EngineError.system(tr("Une autre action rapide porte déjà ce nom.", "Another quick action already uses this name."))
    }

    /// Ne retire que les actions créées par l'app, reconnues à leur marque.
    public func remove(id: String) throws {
        for (url, found) in installed() where found == id { try FileManager.default.removeItem(at: url) }
    }

    public func installed() -> [(url: URL, id: String)] {
        let items = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return items.filter { $0.pathExtension == "workflow" }.compactMap { url in
            guard let data = try? Data(contentsOf: url.appending(path: "Contents/Info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let id = info[Self.marker] as? String else { return nil }
            return (url, id)
        }
    }

    // MARK: Contenu

    func shellCommand(for command: Command) -> String {
        let app = "'" + executable.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return command.manifest.kind == .script
            ? "\(app) run \(command.id) -- \"$@\" >/dev/null 2>&1"
            // Même si l'app a disparu, l'action se termine sans erreur : sinon l'app appelante resterait bloquée.
            : "\(app) text \(command.id) || true"
    }

    private func info(for command: Command) -> [String: Any] {
        var service: [String: Any] = [
            "NSMenuItem": ["default": command.name],
            "NSMessage": "runWorkflowAsService",
            "NSIconName": "NSActionTemplate",
            "NSBackgroundColorName": "background",
        ]
        if command.manifest.kind == .script {
            service["NSSendFileTypes"] = command.manifest.accepts
            service["NSRequiredContext"] = ["NSApplicationIdentifier": "com.apple.finder"]
        } else {
            service["NSSendTypes"] = ["public.utf8-plain-text"]
            service["NSReturnTypes"] = ["public.utf8-plain-text"]
            // Une IA peut dépasser les 30 secondes prévues par défaut.
            service["NSTimeout"] = "180000"
        }
        return ["CFBundleIdentifier": "\(AppInfo.bundleID).action.\(command.id)", "CFBundleName": command.name,
                "CFBundleShortVersionString": command.manifest.version, Self.marker: command.id, "NSServices": [service]]
    }

    private func document(for command: Command) -> [String: Any] {
        let isFile = command.manifest.kind == .script
        let text = "com.apple.cocoa.string"
        let action: [String: Any] = [
            "AMAccepts": ["Container": "List", "Optional": true, "Types": [text]],
            "AMProvides": ["Container": "List", "Types": [text]],
            "AMActionVersion": "2.0.3", "AMApplication": ["Automator"],
            "AMParameterProperties": ["COMMAND_STRING": [:], "CheckedForUserDefaultShell": [:], "inputMethod": [:], "shell": [:], "source": [:]] as [String: Any],
            "ActionBundlePath": "/System/Library/Automator/Run Shell Script.action",
            "ActionName": "Run Shell Script",
            "ActionParameters": ["COMMAND_STRING": shellCommand(for: command), "CheckedForUserDefaultShell": true,
                                 "inputMethod": isFile ? 1 : 0, "shell": "/bin/bash", "source": ""] as [String: Any],
            "BundleIdentifier": "com.apple.RunShellScript", "CFBundleVersion": "2.0.3",
            "CanShowSelectedItemsWhenRun": false, "CanShowWhenRun": true, "Category": ["AMCategoryUtilities"],
            "Class Name": "RunShellScriptAction",
            "InputUUID": UUID().uuidString, "OutputUUID": UUID().uuidString, "UUID": UUID().uuidString,
            "UnlocalizedApplications": ["Automator"], "arguments": [:] as [String: Any], "isViewVisible": 1,
        ]
        let input = isFile ? "com.apple.Automator.fileSystemObject" : "com.apple.Automator.text"
        let output = isFile ? "com.apple.Automator.nothing" : "com.apple.Automator.text"
        var meta: [String: Any] = [
            "inputTypeIdentifier": input, "outputTypeIdentifier": output,
            "serviceInputTypeIdentifier": input, "serviceOutputTypeIdentifier": output,
            "presentationMode": 15, "processesInput": false, "serviceProcessesInput": false,
            "systemImageName": "NSActionTemplate", "useAutomaticInputType": false,
            "workflowTypeIdentifier": "com.apple.Automator.servicesMenu",
        ]
        if isFile {
            meta["serviceApplicationBundleID"] = "com.apple.finder"
            meta["serviceApplicationPath"] = "/System/Library/CoreServices/Finder.app"
        }
        return ["AMApplicationBuild": "531", "AMApplicationVersion": "2.10", "AMDocumentVersion": "2",
                "actions": [["action": action, "isViewVisible": 1] as [String: Any]],
                "connectors": [:] as [String: Any], "workflowMetaData": meta]
    }

    private func plist(_ value: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
    }
}
