// mFRAMES — fenêtre « À propos », d'après le modèle de Socle (swift/AboutWindow.swift) : même structure, mêmes mesures,
// même ordre de contenu, couleurs des jetons Socle.
import AppKit
import SwiftUI

/// Aplat de couleur dynamique (suit le thème clair/sombre de l'appli).
private final class FillView: NSView {
    let fill: NSColor
    init(_ fill: NSColor) { self.fill = fill; super.init(frame: .zero); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = fill.cgColor } }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

@MainActor
enum About {
    private static var window: NSWindow?
    private static var language: L.Lang?
    private static let sideMargin: CGFloat = 28
    private static let textWidth: CGFloat = 300

    static func show() {
        if window == nil || language != L.lang { window?.close(); window = makeWindow(); language = L.lang }
        guard let w = window else { return }
        // centrée sur la fenêtre de l'appli ; sans fenêtre visible, sur l'écran du pointeur
        if NSApp.activationPolicy() == .regular, let host = NSApp.windows.first(where: { $0 !== w && $0.isVisible && $0.canBecomeMain }) {
            w.setFrameOrigin(NSPoint(x: host.frame.midX - w.frame.width / 2, y: host.frame.midY - w.frame.height / 2))
        } else {
            let mouse = NSEvent.mouseLocation
            let v = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            w.setFrameOrigin(NSPoint(x: v.midX - w.frame.width / 2, y: v.midY - w.frame.height / 2))
        }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    private static func label(_ text: String, size: CGFloat = 12, bold: Bool = false, secondary: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center
        let a = NSMutableAttributedString(string: text, attributes: [
            .font: bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size), .paragraphStyle: paragraph,
            .foregroundColor: secondary ? NSColor(Socle.C.textMuted) : (bold ? NSColor(Socle.C.textStrong) : NSColor(Socle.C.text))])
        let r = (text as NSString).range(of: "mFRAMES")      // lettre minuscule du nom en couleur de marque
        if r.location != NSNotFound { a.addAttribute(.foregroundColor, value: Theme.brandNS, range: NSRange(location: r.location, length: 1)) }
        field.attributedStringValue = a
        field.alignment = .center
        field.preferredMaxLayoutWidth = textWidth
        field.isSelectable = false
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(lessThanOrEqualToConstant: textWidth).isActive = true
        return field
    }

    private final class SupportOpener: NSObject {
        @objc func go() { if let u = URL(string: "https://github.com/sponsors/starbudweiser") { NSWorkspace.shared.open(u) } }
    }
    private static let supportOpener = SupportOpener()

    private static func supportLink() -> NSButton {
        let b = NSButton(title: "", target: supportOpener, action: #selector(SupportOpener.go))
        b.isBordered = false
        b.attributedTitle = NSAttributedString(string: "♥ " + L.t("about.support"), attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor(Socle.C.text), .underlineStyle: NSUnderlineStyle.single.rawValue])
        return b
    }

    private static func makeWindow() -> NSWindow {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?", build = info["CFBundleVersion"] as? String ?? "?"
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 84).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 84).isActive = true

        let views: [NSView] = [
            icon,
            label("mFRAMES", size: 17, bold: true),
            label(L.t("about.version", version, build), secondary: true),
            label(L.t("app.tagline")),
            label("Starbudweiser & Claude Code (Anthropic)", bold: true),
            label(L.t("about.license")),
            label(L.t("about.disclaimer"), secondary: true),
            label(L.t("about.collection"), secondary: true),
            supportLink(),
        ]
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.setCustomSpacing(6, after: views[1])
        stack.setCustomSpacing(18, after: views[2])
        stack.edgeInsets = NSEdgeInsets(top: 28, left: sideMargin, bottom: 28, right: sideMargin)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(equalToConstant: textWidth + 2 * sideMargin).isActive = true

        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = L.t("menu.about")
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true   // bouton de fermeture seul
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.backgroundColor = NSColor(Socle.C.bg)
        let content = FillView(NSColor(Socle.C.bg))
        // barre de titre Socle : 30 px `surfaceRaised`, filet `border` dessous
        let bar = FillView(NSColor(Socle.C.surfaceRaised)); bar.translatesAutoresizingMaskIntoConstraints = false
        let rule = FillView(NSColor(Socle.C.border)); rule.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack); content.addSubview(bar); bar.addSubview(rule)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: content.topAnchor), bar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor), bar.heightAnchor.constraint(equalToConstant: 30),
            rule.leadingAnchor.constraint(equalTo: bar.leadingAnchor), rule.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            rule.bottomAnchor.constraint(equalTo: bar.bottomAnchor), rule.heightAnchor.constraint(equalToConstant: 1),
            stack.topAnchor.constraint(equalTo: bar.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
        content.layoutSubtreeIfNeeded()
        content.layoutSubtreeIfNeeded()   // les textes à la ligne ne connaissent leur hauteur qu'après une première passe
        window.setContentSize(content.fittingSize)
        return window
    }
}
