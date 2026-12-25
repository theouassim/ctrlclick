import CtrlClickCore
import Foundation

// Le même programme sert d'app (sans argument) et d'outil appelé par le clic droit.
let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "run": CLI.run(Array(arguments.dropFirst()))
case "text": CLI.text(Array(arguments.dropFirst()))
default: CtrlClickApp.main()
}
