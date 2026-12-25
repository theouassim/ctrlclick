import CtrlClickCore
import Foundation

// Le même programme sert d'app (sans argument) et d'outil appelé par le clic droit.
let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "run": MainActor.assumeIsolated { CLI.run(Array(arguments.dropFirst())) }
case "text": MainActor.assumeIsolated { CLI.text(Array(arguments.dropFirst())) }
case "notice": MainActor.assumeIsolated { CLI.notice(arguments.count > 1 ? arguments[1] : "") }
#if DEBUG
case "activate", "deactivate": MainActor.assumeIsolated { CLI.setActive(arguments[1], arguments[0] == "activate") }
#endif
default: CtrlClickApp.main()
}
