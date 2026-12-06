// mREVIEW — version « passerelle » publiée sous l'ancien nom (mFRAMES, fr.stephan.mframes) : c'est elle que l'ancienne mise à jour
// automatique installe. Elle télécharge mREVIEW.zip dans la même release, le contrôle (SHA-256, Developer ID, notarisation), l'installe à côté,
// le lance, puis supprime l'ancienne appli. Les données sont reprises par mREVIEW au premier lancement (LegacyMigration).
// Active seulement quand l'Info.plist porte MReviewTransition (build_app.sh avec BRIDGE=1).
import AppKit

@MainActor enum Transition {
    static var active: Bool { (Bundle.main.object(forInfoDictionaryKey: "MReviewTransition") as? Bool) == true }
    static let newName = "mREVIEW"
    private static var label = NSTextField(labelWithString: "")
    private static var bar = NSProgressIndicator()

    static func run() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 130), styleMask: [.titled], backing: .buffered, defer: false)
        w.title = "mFRAMES → mREVIEW"
        label.frame = NSRect(x: 20, y: 70, width: 380, height: 40); label.maximumNumberOfLines = 3; label.lineBreakMode = .byWordWrapping
        label.stringValue = L.t("transition.working")
        bar.frame = NSRect(x: 20, y: 30, width: 380, height: 12); bar.isIndeterminate = true; bar.startAnimation(nil)
        w.contentView?.addSubview(label); w.contentView?.addSubview(bar)
        w.center(); w.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
        Task { await go() }
        app.run()
        exit(0)
    }

    private static func fail() {
        bar.stopAnimation(nil)
        let a = NSAlert(); a.messageText = L.t("transition.failed"); a.informativeText = L.t("transition.failed.body")
        a.addButton(withTitle: L.t("transition.open")); a.addButton(withTitle: L.t("transition.close"))
        if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(URL(string: "https://github.com/starbudweiser/mREVIEW/releases/latest")!) }
        exit(1)
    }

    private static func fetch(_ url: URL) async -> Data? {
        var r = URLRequest(url: url); r.timeoutInterval = 60
        r.setValue("application/octet-stream", forHTTPHeaderField: "Accept"); r.setValue("mREVIEW-transition", forHTTPHeaderField: "User-Agent")
        guard let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return d
    }

    private static func go() async {
        var api = URLRequest(url: URL(string: "https://api.github.com/repos/starbudweiser/mREVIEW/releases?per_page=30")!)
        api.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept"); api.setValue("mREVIEW-transition", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: api),
              let rel = Updater.newer(Updater.parseReleases(data, prefer: newName + ".zip").filter { $0.zipName == newName + ".zip" }, than: "0").first,
              let zipData = await fetch(rel.zipURL), let shaData = await fetch(rel.shaURL) else { return fail() }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mreview-transition-\(UUID().uuidString).zip")
        guard (try? zipData.write(to: tmp)) != nil else { return fail() }
        let me = Bundle.main.bundleURL
        let staged = await Task.detached { Updater.prepare(zip: tmp, shaText: String(decoding: shaData, as: UTF8.self), version: rel.version, currentApp: me) }.value
        try? FileManager.default.removeItem(at: tmp)
        guard let staged else { return fail() }
        let dest = me.deletingLastPathComponent().appendingPathComponent(newName + ".app")
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let script = """
        #!/bin/sh
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        rm -rf \(q(dest.path))
        if /usr/bin/ditto \(q(staged.path)) \(q(dest.path)); then
            /usr/bin/xattr -cr \(q(dest.path)) 2>/dev/null
            rm -rf \(q(staged.path)) \(q(me.path))
            /usr/bin/open \(q(dest.path))
        fi
        """
        let sf = FileManager.default.temporaryDirectory.appendingPathComponent("mreview-transition-\(UUID().uuidString).sh")
        guard (try? script.write(to: sf, atomically: true, encoding: .utf8)) != nil else { return fail() }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = [sf.path]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return fail() }
        NSApp.terminate(nil)
    }
}
