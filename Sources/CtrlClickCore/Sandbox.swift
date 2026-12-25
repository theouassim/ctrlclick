import Foundation

/// Profil d'isolation macOS. Tout est interdit, puis on rouvre le strict nécessaire :
/// lire les outils et la copie du fichier, écrire dans deux dossiers temporaires.
enum Sandbox {
    static let profile = #"""
    (version 1)
    (deny default)
    (import "system.sb")
    (deny network*)
    (deny appleevent-send)
    (deny mach-lookup
      (global-name "com.apple.coreservices.appleevents")
      (global-name "com.apple.coreservices.launchservicesd")
      (global-name "com.apple.SecurityServer")
      (global-name "com.apple.securityd.xpc"))
    (allow process-fork)
    (allow process-exec
      (subpath "/bin") (subpath "/usr/bin")
      (subpath "/opt/homebrew/bin") (subpath "/opt/homebrew/Cellar") (subpath "/opt/homebrew/opt")
      (subpath "/usr/local/bin") (subpath "/usr/local/Cellar") (subpath "/usr/local/opt"))
    (deny process-exec
      (literal "/usr/bin/osascript") (literal "/usr/bin/open") (literal "/usr/bin/security")
      (literal "/bin/launchctl") (literal "/usr/bin/sudo") (literal "/usr/bin/ssh")
      (literal "/usr/bin/crontab") (literal "/usr/bin/at") (literal "/usr/bin/shortcuts")
      (literal "/usr/bin/automator") (literal "/usr/bin/defaults"))
    (allow file-read-metadata)
    (allow file-read*
      (literal "/") (subpath "/bin") (subpath "/usr/bin") (subpath "/usr/lib") (subpath "/usr/libexec")
      (subpath "/usr/share") (subpath "/System") (subpath "/Library/Fonts") (subpath "/private/etc")
      (subpath "/opt/homebrew/bin") (subpath "/opt/homebrew/Cellar") (subpath "/opt/homebrew/opt")
      (subpath "/opt/homebrew/lib") (subpath "/opt/homebrew/share") (subpath "/opt/homebrew/etc/fonts")
      (subpath "/usr/local/bin") (subpath "/usr/local/Cellar") (subpath "/usr/local/opt")
      (subpath "/usr/local/lib") (subpath "/usr/local/share")
      (subpath (param "JOB")))
    (allow file-write*
      (subpath (string-append (param "JOB") "/out"))
      (subpath (string-append (param "JOB") "/tmp"))
      (literal "/dev/null"))
    ; sips ignore TMPDIR et passe par un fichier au nom aléatoire (UUID) dans le dossier temporaire du compte.
    ; Un script ne peut ni lister ce dossier, ni deviner le nom d'un fichier existant.
    (allow file-read* file-write*
      (regex #"^/private/var/folders/[^/]+/[^/]+/T/\.?[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9A-F]+[^/]*$"))
    (allow sysctl-read)
    """#
}
