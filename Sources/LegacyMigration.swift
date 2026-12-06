// mREVIEW — reprise des données de l'ancienne appli mFRAMES (renommée en mREVIEW) : dossier de données, préférences.
// La clé du Trousseau est reprise dans LocalKey.load (ancien service). Rien n'est supprimé : l'ancien dossier est déplacé, pas copié.
import Foundation

enum LegacyMigration {
    static let legacyID = "fr.stephan.mframes"
    static let legacyName = "mFRAMES"

    static func run() {
        let env = ProcessInfo.processInfo.environment
        if env["MREVIEW_DATA_DIR"] != nil || env["MREVIEW_DEMO"] != nil { return }
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dev = AppModel.isDev
        let old = base.appendingPathComponent(legacyName + (dev ? " DEV" : ""))
        let new = base.appendingPathComponent(AppModel.appName)
        if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) { try? fm.moveItem(at: old, to: new) }
        let ud = UserDefaults.standard
        if let o = ud.persistentDomain(forName: legacyID + (dev ? ".dev" : "")) {
            for (k, v) in o where ud.object(forKey: k) == nil { ud.set(v, forKey: k) }
        }
    }
}
