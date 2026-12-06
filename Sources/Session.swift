// mREVIEW — session en direct entre le prestataire (hôte) et le client, en pair-à-pair, chiffrée de bout en bout.
// Transport : Network.framework (TCP) sur le réseau local ou par adresse directe ; annonce Bonjour pour la découverte.
// Chiffrement : AES-GCM, clé dérivée (HKDF) du secret de l'invitation ; chaque message porte un compteur croissant (anti-rejeu).
// Coupure : le client se reconnecte seul (délais croissants) ; à chaque connexion, les deux côtés échangent ce qu'ils ont (`have`)
// et n'envoient que les opérations manquantes. Le prototype transporte aussi la position de lecture (« Suivez-moi »).
import Foundation
import Network
import CryptoKit

enum Wire: Codable {
    case hello(Hello)
    case ops([Op])
    case cursor(Cursor)
    case projects([ProjectInfo])       // hôte → client : ce qu'il peut voir (projets, versions, fichiers proposés)
    case fileRequest(FileRequest)      // client → hôte : « envoie-moi ce fichier à partir du bloc n » (reprise après coupure)
    case fileDone(UUID)                // hôte → client : tous les blocs sont envoyés
    case bye
}

/// Fichier proposé au client : le proxy léger (jamais l'original).
struct FileOffer: Codable, Equatable {
    var versionID: UUID
    var name: String
    var size: Int
    var sha256: String
    var chunkSize: Int
    var fps: Double? = nil      // vidéo : images par seconde (timecodes du client)

    /// Une offre vient d'une autre machine : tailles et empreinte plausibles seulement (jamais de division par zéro ni de fichier sans fin).
    var isValid: Bool { chunkSize == SessionEngine.chunkSize && size > 0 && size <= 50_000_000_000 && sha256.count == 64 && !name.isEmpty }
}
struct VersionInfo: Codable, Equatable { var id: UUID; var number: Int; var date: Date; var file: FileOffer? }
struct ProjectInfo: Codable, Equatable { var id: UUID; var name: String; var client: String; var kind: MediaKind; var versions: [VersionInfo] }
struct FileRequest: Codable { var versionID: UUID; var fromChunk: Int }

struct Hello: Codable {
    var peer: PeerInfo
    var have: [String: Int]
}


/// Invitation : code lisible (6 chiffres) + secret aléatoire (dans le lien) d'où vient la clé.
struct Invitation: Equatable {
    var code: String
    var secret: Data
    var host: String?
    var port: UInt16?
    var publicHost: String?     // adresse vue d'Internet (UPnP ou STUN) : permet la connexion directe hors du réseau local
    var relay: String?          // relais (hôte:port) : le client n'a rien à régler
    var webPort: UInt16?        // serveur web de l'hôte (client navigateur)

    /// Lien pour le navigateur : le secret reste dans le fragment (#…), que le navigateur n'envoie jamais au serveur.
    func webLink(host: String, port: UInt16? = nil) -> String {
        let k = secret.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "http://\(host):\(port ?? webPort ?? 0)/#c=\(code)&k=\(k)"
    }

    /// Salle du relais : empreinte du secret (le relais ne voit jamais le secret).
    var room: String {
        let d = SHA256.hash(data: secret + Data("mFRAMES-room".utf8))
        return d.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    static func new() -> Invitation {
        let code = String(format: "%06d", Int.random(in: 0 ... 999_999))
        var s = Data(count: 16); _ = s.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        return Invitation(code: code, secret: s, host: nil, port: nil)
    }
    var key: SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), salt: Data("mFRAMES-session-v1".utf8), info: Data(code.utf8), outputByteCount: 32)
    }
    var link: String {
        var c = URLComponents(); c.scheme = "mreview"; c.host = "join"
        c.queryItems = [URLQueryItem(name: "c", value: code), URLQueryItem(name: "k", value: secret.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")),
                        URLQueryItem(name: "h", value: host), URLQueryItem(name: "p", value: port.map(String.init)), URLQueryItem(name: "ph", value: publicHost), URLQueryItem(name: "r", value: relay)].filter { $0.value != nil }
        return c.url?.absoluteString ?? ""
    }
    init(code: String, secret: Data, host: String?, port: UInt16?, publicHost: String? = nil, relay: String? = nil) { self.code = code; self.secret = secret; self.host = host; self.port = port; self.publicHost = publicHost; self.relay = relay }
    init?(link: String) {
        guard let c = URLComponents(string: link), ["mreview", "mframes"].contains(c.scheme ?? ""), let items = c.queryItems else { return nil }
        func v(_ n: String) -> String? { items.first { $0.name == n }?.value }
        guard let code = v("c"), let k = v("k") else { return nil }
        var b = k.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        guard let secret = Data(base64Encoded: b) else { return nil }
        self.init(code: code, secret: secret, host: v("h"), port: v("p").flatMap { UInt16($0) }, publicHost: v("ph"), relay: v("r"))
    }
}

/// Une liaison TCP chiffrée, avec messages encadrés : 4 octets de longueur + trame scellée (AES-GCM).
/// Trame en clair : type (1 octet : 0 message JSON, 1 bloc de fichier) + compteur (8 octets, anti-rejeu) + contenu.
final class SecureLink {
    let conn: NWConnection
    private let key: SymmetricKey
    private var sendCounter: UInt64 = 0
    private var recvCounter: UInt64 = 0
    var onWire: ((Wire) -> Void)?
    var onChunk: ((UUID, Int, Data) -> Void)?
    var onClose: (() -> Void)?
    private(set) var closed = false
    private(set) var established = false
    /// Vrai dès qu'une première trame valide est arrivée : l'autre côté connaît la clé.
    private(set) var authenticated = false
    /// Hôte : le « nonce » de la première trame (reçue ou envoyée) ne doit jamais avoir été vu, sinon c'est un rejeu ou un renvoi à l'expéditeur.
    var isFreshNonce: ((Data) -> Bool)?
    var noteOwnNonce: ((Data) -> Void)?
    /// Fichiers en cours d'envoi sur cette liaison (un seul envoi à la fois par fichier).
    var streaming = Set<UUID>()
    /// Taille maximale d'une trame : petite tant que l'autre côté n'a pas prouvé qu'il connaît la clé.
    private var maxFrame: Int { authenticated ? 32 * 1024 * 1024 : 256 * 1024 }

    init(_ conn: NWConnection, key: SymmetricKey) { self.conn = conn; self.key = key }

    /// Liaison par un relais : envoie la ligne d'accueil, attend la réponse attendue, puis la liaison est transparente.
    func startRelay(queue: DispatchQueue, preamble: String, expect: String, onReady: @escaping () -> Void) {
        conn.stateUpdateHandler = { [weak self] st in
            guard let self else { return }
            switch st {
            case .ready:
                self.conn.send(content: Data(preamble.utf8), completion: .contentProcessed { e in if e != nil { self.close() } })
                self.readLine { line in
                    guard line == expect else { self.close(); return }
                    self.established = true; onReady(); self.receiveLength()
                }
            case .failed, .cancelled: self.close()
            default: break
            }
        }
        conn.start(queue: queue)
    }
    private func readLine(_ done: @escaping (String?) -> Void, _ acc: [UInt8] = []) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] d, _, _, e in
            guard let self, let b = d?.first, e == nil, acc.count < 16 else { done(nil); return }
            if b == 10 { done(String(decoding: acc, as: UTF8.self) + "\n") } else { self.readLine(done, acc + [b]) }
        }
    }

    func start(queue: DispatchQueue, onReady: @escaping () -> Void) {
        conn.stateUpdateHandler = { [weak self] st in
            switch st {
            case .ready: self?.established = true; onReady(); self?.receiveLength()
            case .failed, .cancelled: self?.close()
            default: break
            }
        }
        conn.start(queue: queue)
    }

    /// Mode navigateur : chaque trame scellée voyage dans un message WebSocket binaire (au lieu de 4 octets de longueur).
    private var wsParser: WSParser?
    var isWebSocket: Bool { wsParser != nil }

    private func frame(type: UInt8, _ body: Data) -> Data? {
        sendCounter += 1
        var plain = Data([type])
        var n = sendCounter.bigEndian
        plain.append(Data(bytes: &n, count: 8)); plain.append(body)
        guard let sealed = try? AES.GCM.seal(plain, using: key).combined else { return nil }
        if sendCounter == 1 { noteOwnNonce?(Data(sealed.prefix(12))) }
        if wsParser != nil { return WS.frame(sealed) }
        var len = UInt32(sealed.count).bigEndian
        var f = Data(bytes: &len, count: 4); f.append(sealed)
        return f
    }

    /// Reprend une connexion WebSocket déjà négociée (poignée de main HTTP faite par le serveur web) et lit les messages.
    func startWebSocket(leftover: Data, onReady: @escaping () -> Void) {
        wsParser = WSParser()
        established = true
        // l'état « .ready » est déjà passé (poignée de main HTTP) : seules la panne et la fermeture restent à suivre
        conn.stateUpdateHandler = { [weak self] st in if case .failed = st { self?.close() } else if case .cancelled = st { self?.close() } }
        onReady()
        if !leftover.isEmpty { feedWS(leftover) }
        receiveWS()
    }
    private func receiveWS() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] d, _, done, e in
            guard let self, let d, e == nil else { self?.close(); return }
            self.feedWS(d)
            if !self.closed { self.receiveWS() }
        }
    }
    private func feedWS(_ d: Data) {
        guard wsParser != nil else { return }
        wsParser!.feed(d)
        while let m = wsParser!.next() {
            switch m {
            case .binary(let sealed): process(sealed)
            case .ping(let p): conn.send(content: WS.frame(p, opcode: 0xA), completion: .idempotent)
            case .close: close(); return
            case .invalid: close(); return
            }
            if closed { return }
        }
    }

    func send(_ wire: Wire) {
        guard let body = try? JSON.encoder.encode(wire), let f = frame(type: 0, body) else { return }
        conn.send(content: f, completion: .contentProcessed { [weak self] e in if e != nil { self?.close() } })
    }

    /// Bloc de fichier ; `done` est appelé quand il est parti (pour envoyer le suivant sans saturer la mémoire).
    func sendChunk(version: UUID, index: Int, data: Data, done: @escaping () -> Void) {
        var body = Data()
        var u = version.uuid; body = Data(bytes: &u, count: 16)
        var i = UInt32(index).bigEndian; body.append(Data(bytes: &i, count: 4)); body.append(data)
        guard let f = frame(type: 1, body) else { return }
        conn.send(content: f, completion: .contentProcessed { [weak self] e in if e != nil { self?.close() } else { done() } })
    }

    private func receiveLength() {
        conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] d, _, _, e in
            guard let self, let d, d.count == 4, e == nil else { self?.close(); return }
            let n = Int(UInt32(bigEndian: d.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }))
            guard n >= 28 + 9, n <= self.maxFrame else { self.close(); return }   // taille raisonnable seulement
            self.receiveBody(n)
        }
    }
    private func receiveBody(_ n: Int) {
        conn.receive(minimumIncompleteLength: n, maximumLength: n) { [weak self] d, _, _, e in
            guard let self, let d, d.count == n, e == nil else { self?.close(); return }
            // une clé fausse ou un message modifié : la liaison est coupée, rien n'est lu
            self.process(d)
            if !self.closed { self.receiveLength() }
        }
    }

    /// Ouvre une trame scellée (clé fausse ou message modifié : la liaison est coupée, rien n'est lu) et la remet à l'écoute.
    private func process(_ sealed: Data) {
        guard let plain = try? AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key), plain.count >= 9 else { close(); return }
        let type = plain[plain.startIndex]
        let counter = plain[plain.startIndex + 1 ..< plain.startIndex + 9].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard counter == recvCounter + 1 else { close(); return }
        if !authenticated {
            if let fresh = isFreshNonce, !fresh(Data(sealed.prefix(12))) { close(); return }
            authenticated = true
        }
        recvCounter = counter
        let body = plain.dropFirst(9)
        if type == 0 {
            guard let w = try? JSON.decoder.decode(Wire.self, from: body) else { close(); return }
            onWire?(w)
        } else if type == 1, body.count >= 20 {
            let b = Data(body)
            let id = b.prefix(16).withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
            let idx = Int(UInt32(bigEndian: b[16 ..< 20].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }))
            onChunk?(id, idx, b.dropFirst(20))
        } else { close() }
    }

    func close() {
        guard !closed else { return }
        closed = true
        conn.cancel()
        onClose?()
    }
}

final class SessionEngine {
    enum Role { case host, client }
    enum State: Equatable { case idle, listening(UInt16), connecting, connected, reconnecting(Int), refused }

    let role: Role
    let store: ReviewStore
    var invitation: Invitation
    /// Fil unique de la session : écoute, serveur web et liaisons y travaillent (aucun accès concurrent aux liaisons).
    let queue = DispatchQueue(label: "mreview.session")
    private var previousOnLocalOp: ((Op) -> Void)?
    private var seenNonces = Set<Data>()
    static let maxLinks = 24
    /// Partage limité (l'application) : seuls les retours et fichiers des versions annoncées circulent. Faux dans les essais bruts.
    var restrictToShared = false
    private var shared = Set<UUID>()            // versions partagées dans cette session
    private var sharedKnown = false
    private var peerHave: [ObjectIdentifier: [String: Int]] = [:]
    private var pendingOps: [Op] = []           // client : retours arrivés avant la liste des projets
    private var listener: NWListener?
    private var links: [SecureLink] = []
    private var stopped = false
    private var attempt = 0
    private var browser: NWBrowser?

    /// Rappels, toujours sur le fil principal.
    var onState: ((State) -> Void)?
    var onPeer: ((PeerInfo) -> Void)?
    var onPeerLeft: (() -> Void)?
    var onCursor: ((Cursor) -> Void)?
    var onProjects: (([ProjectInfo]) -> Void)?             // client : ce que l'hôte propose (fil principal)
    var onChunk: ((UUID, Int, Data) -> Void)?              // client : un bloc reçu (fil de la session)
    var onFileDone: ((UUID) -> Void)?                      // client : fichier complet (fil principal)
    var projectsProvider: (() -> [ProjectInfo])?           // hôte : projets à montrer
    var fileProvider: ((UUID) -> URL?)?                    // hôte : proxy d'une version
    static let chunkSize = 256 * 1024
    private(set) var state: State = .idle { didSet { let s = state; DispatchQueue.main.async { self.onState?(s) } } }

    init(role: Role, store: ReviewStore, invitation: Invitation) {
        self.role = role; self.store = store; self.invitation = invitation
        let previous = store.onLocalOp
        previousOnLocalOp = previous
        store.onLocalOp = { [weak self] op in previous?(op); self?.share(op) }
    }

    /// Réglages réseau : mode, relais, proxy (lus à chaque connexion).
    var config = NetworkConfig()
    enum Candidate: Equatable { case direct(String, UInt16), relay(String, UInt16) }
    private var candidates: [Candidate] = []
    private var candIndex = 0
    private var idleRelay: [SecureLink] = []

    static func tcpParams() -> NWParameters {
        let t = NWProtocolTCP.Options(); t.enableKeepalive = true; t.keepaliveIdle = 20; t.keepaliveInterval = 5; t.keepaliveCount = 4
        return NWParameters(tls: nil, tcp: t)
    }
    private func makeParams() -> NWParameters {
        let p = SessionEngine.tcpParams()
        if let u = URL(string: config.proxy), let h = u.host, let port = u.port, let pp = NWEndpoint.Port(rawValue: UInt16(port)) {
            let ep = NWEndpoint.hostPort(host: NWEndpoint.Host(h), port: pp)
            let pc = (u.scheme ?? "").hasPrefix("socks") ? ProxyConfiguration(socksv5Proxy: ep) : ProxyConfiguration(httpCONNECTProxy: ep, tlsOptions: nil)
            let ctx = NWParameters.PrivacyContext(description: "mREVIEW"); ctx.proxyConfigurations = [pc]
            p.setPrivacyContext(ctx)
        }
        return p
    }

    private func wire(_ link: SecureLink) {
        link.onWire = { [weak self, weak link] w in if let link { self?.handle(w, from: link) } }
        link.onChunk = { [weak self] id, i, d in if self?.role == .client { self?.onChunk?(id, i, d) } }
        if role == .host {
            link.isFreshNonce = { [weak self] n in self?.seenNonces.insert(n).inserted ?? false }
            link.noteOwnNonce = { [weak self] n in self?.seenNonces.insert(n) }
        }
    }

    /// Une liaison entrante qui ne prouve pas rapidement qu'elle connaît la clé est coupée (port exposé à Internet).
    private func expectAuthentication(_ link: SecureLink) {
        queue.asyncAfter(deadline: .now() + 15) { [weak link] in if let link, !link.authenticated { link.close() } }
    }

    /// Liaison perdue (appelé sur le fil de la session).
    private func drop(_ link: SecureLink) {
        let was = links.contains { $0 === link }
        links.removeAll { $0 === link }
        peerHave[ObjectIdentifier(link)] = nil
        if was, link.authenticated, !links.contains(where: { $0.authenticated }) { DispatchQueue.main.async { self.onPeerLeft?() } }
    }

    // MARK: Hôte

    /// Écoute (port 0 : libre), s'annonce sur le réseau local et, si un relais est réglé, s'y inscrit. Renvoie l'écoute (nil en mode « relais seulement »).
    @discardableResult
    func startHosting(port: UInt16 = 0, bonjour: Bool = true) throws -> NWListener? {
        stopped = false
        var listenerOut: NWListener?
        if config.mode != .relayOnly {
            let l = try NWListener(using: SessionEngine.tcpParams(), on: port == 0 ? .any : NWEndpoint.Port(rawValue: port)!)
            if bonjour { l.service = NWListener.Service(name: "mREVIEW-\(invitation.code)", type: "_mframes._tcp") }
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.stateUpdateHandler = { [weak self, weak l] st in
                if case .ready = st, let p = l?.port?.rawValue { self?.invitation.port = p; self?.state = .listening(p) }
            }
            l.start(queue: queue)
            listener = l; listenerOut = l
        }
        if config.mode != .lanOnly, config.mode != .directOnly, let r = Relay.parse(config.rendezvousURL) {
            invitation.relay = "\(r.host):\(r.port)"
            queue.async { for _ in 0 ..< 2 { self.openIdleRelay(r) } }
            if config.mode == .relayOnly { state = .listening(0) }
        }
        return listenerOut
    }

    private func accept(_ c: NWConnection) {
        guard !stopped, links.count < SessionEngine.maxLinks else { c.cancel(); return }
        let link = SecureLink(c, key: invitation.key)
        wire(link)
        link.onClose = { [weak self, weak link] in
            guard let self, let link else { return }
            self.queue.async { self.drop(link) }
        }
        links.append(link)
        expectAuthentication(link)
        link.start(queue: queue) { [weak self, weak link] in if let link { self?.sendHello(on: link) } }
    }

    /// L'hôte garde des liaisons « en attente » vers le relais ; quand un client arrive, le relais en réveille une (« GO ») et l'hôte en rouvre une autre.
    private func openIdleRelay(_ r: (host: String, port: UInt16)) {
        guard !stopped else { return }
        let c = NWConnection(host: NWEndpoint.Host(r.host), port: NWEndpoint.Port(rawValue: r.port)!, using: makeParams())
        let link = SecureLink(c, key: invitation.key)
        wire(link)
        idleRelay.append(link)
        link.onClose = { [weak self, weak link] in
            guard let self, let link else { return }
            self.queue.async {
                self.idleRelay.removeAll { $0 === link }
                let wasPaired = link.established && self.links.contains { $0 === link }
                self.drop(link)
                if !wasPaired, !link.established { self.queue.asyncAfter(deadline: .now() + 5) { self.openIdleRelay(r) } }   // relais injoignable : nouvelle tentative
            }
        }
        link.startRelay(queue: queue, preamble: "HOST \(invitation.room)\n", expect: "GO\n") { [weak self, weak link] in
            guard let self, let link else { return }
            self.idleRelay.removeAll { $0 === link }; self.links.append(link); self.openIdleRelay(r)
            self.expectAuthentication(link)
            self.sendHello(on: link)
        }
    }

    private func watch(_ link: SecureLink) {
        link.onClose = { [weak self, weak link] in
            guard let self, let link else { return }
            self.queue.async { self.drop(link) }
        }
    }

    /// Hôte : un navigateur s'est connecté au serveur web (WebSocket) ; il parle le même protocole chiffré.
    func adopt(_ link: SecureLink, leftover: Data) {
        queue.async { [self] in
            guard !stopped, links.count < SessionEngine.maxLinks else { link.conn.cancel(); return }
            wire(link)
            watch(link)
            links.append(link)
            expectAuthentication(link)
            link.startWebSocket(leftover: leftover) { [weak self, weak link] in if let link { self?.sendHello(on: link) } }
        }
    }

    // MARK: Client

    /// Se connecte comme le dit l'invitation et les réglages : adresse locale, adresse publique, puis relais ; chaque échec passe au candidat suivant.
    func connect() {
        var list: [Candidate] = []
        let inv = invitation
        if config.mode != .relayOnly {
            if let h = inv.host, let p = inv.port { list.append(.direct(h, p)) }
            if config.mode != .lanOnly, let h = inv.publicHost, let p = inv.port { list.append(.direct(h, p)) }
        }
        if config.mode != .lanOnly, config.mode != .directOnly, let r = Relay.parse(inv.relay ?? config.rendezvousURL) { list.append(.relay(r.host, r.port)) }
        connect(candidates: list)
    }

    func connect(host: String, port: UInt16) { connect(candidates: [.direct(host, port)]) }

    func connect(candidates list: [Candidate]) {
        stopped = false
        queue.async { self.candidates = list; self.candIndex = 0; self.attempt = 0; self.startAttempt() }
    }

    private func startAttempt() {
        guard !stopped, !candidates.isEmpty else { return }
        state = attempt == 0 ? .connecting : .reconnecting(attempt)
        let cand = candidates[candIndex % candidates.count]
        let host: String, port: UInt16
        switch cand { case .direct(let h, let p): (host, port) = (h, p); case .relay(let h, let p): (host, port) = (h, p) }
        let c = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: makeParams())
        let link = SecureLink(c, key: invitation.key)
        wire(link)
        link.onClose = { [weak self, weak link] in
            guard let self, let link else { return }
            self.queue.async {
                self.drop(link)
                if !link.established { self.candIndex += 1 }          // échec de ce chemin : on essaie le suivant
                self.scheduleReconnect()
            }
        }
        links.append(link)
        let ready: () -> Void = { [weak self, weak link] in self?.attempt = 0; if let link { self?.sendHello(on: link) } }
        switch cand {
        case .direct: link.start(queue: queue, onReady: ready)
        case .relay: link.startRelay(queue: queue, preamble: "JOIN \(invitation.room)\n", expect: "OK\n", onReady: ready)
        }
        // un chemin qui ne répond pas en 4 s est abandonné
        queue.asyncAfter(deadline: .now() + 4) { [weak link] in if let link, !link.established { link.close() } }
    }

    private func scheduleReconnect() {
        guard !stopped else { return }
        attempt += 1
        state = .reconnecting(attempt)
        let delay = candidates.count > 1 && attempt <= candidates.count ? 0.3 : min(Double(1 << min(attempt - 1, 4)), 15)   // chaque chemin d'abord, puis 1, 2, 4, 8, 15 s
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in self?.startAttempt() }
    }

    // MARK: Échanges

    private func me() -> PeerInfo { PeerInfo(name: store.author.name, role: role == .host ? "host" : "client", authorID: store.author.id) }

    private func sendHello(on link: SecureLink) {
        let have = store.journal.have()
        link.send(.hello(Hello(peer: me(), have: have)))
    }

    private func allowed(_ ops: [Op]) -> [Op] { restrictToShared ? ops.filter { op in ReviewStore.versionID(of: op).map { shared.contains($0) } ?? false } : ops }

    /// Envoie à une liaison ce qu'elle n'a pas encore, parmi ce qui est partagé.
    private func sendMissing(on link: SecureLink, have: [String: Int]) {
        let missing = allowed(store.journal.ops(after: have))
        if !missing.isEmpty { link.send(.ops(missing)) }
    }

    /// Opération locale : envoyée aux liaisons authentifiées, si sa version est partagée.
    private func share(_ op: Op) {
        queue.async {
            guard !self.allowed([op]).isEmpty else { return }
            for l in self.links where l.authenticated { l.send(.ops([op])) }
        }
    }

    private func setShared(_ infos: [ProjectInfo]) -> Set<UUID> {
        let now = Set(infos.flatMap { $0.versions.map(\.id) })
        let new = now.subtracting(shared)
        shared = now; sharedKnown = true
        return new
    }

    private func take(_ ops: [Op], from link: SecureLink) {
        var list = allowed(ops)
        // personne ne parle au nom du prestataire
        if role == .host { list.removeAll { $0.author == store.author.id } }
        guard !list.isEmpty else { return }
        let fresh = DispatchQueue.main.sync { self.store.receive(list) }
        // l'hôte relaie aux autres clients
        if role == .host, !fresh.isEmpty { for l in links where l !== link && l.authenticated { l.send(.ops(fresh)) } }
    }

    private func handle(_ wire: Wire, from link: SecureLink) {
        guard !stopped else { return }
        switch wire {
        case .hello(var h):
            h.peer.name = String(h.peer.name.prefix(80))
            // l'autre dit ce qu'il a : on lui envoie le reste (rien si tout y est déjà)
            if role == .host {
                if let infos = DispatchQueue.main.sync(execute: { self.projectsProvider?() }) { _ = setShared(infos); link.send(.projects(infos)) }
                sendMissing(on: link, have: h.have)
            } else if restrictToShared {
                sharedKnown = false; peerHave[ObjectIdentifier(link)] = h.have     // on attend la liste des projets
            } else {
                sendMissing(on: link, have: h.have)
            }
            attempt = 0
            let peer = h.peer
            DispatchQueue.main.async { self.state = .connected; self.onPeer?(peer) }
        case .ops(let ops):
            if role == .client, restrictToShared, !sharedKnown { pendingOps.append(contentsOf: ops); return }
            take(ops, from: link)
        case .cursor(var c):
            guard c.time.isFinite else { return }
            c.time = min(max(c.time, 0), 1e7); c.page = c.page.map { min(max($0, 0), 1_000_000) }
            if restrictToShared, let v = c.versionID, !shared.contains(v) { return }
            let cur = c
            DispatchQueue.main.async { self.onCursor?(cur) }
            if role == .host { for l in links where l !== link && l.authenticated { l.send(.cursor(cur)) } }
        case .projects(let infos):
            guard role == .client else { return }
            _ = setShared(infos)
            DispatchQueue.main.async { self.onProjects?(infos) }
            if !pendingOps.isEmpty { let p = pendingOps; pendingOps = []; take(p, from: link) }
            if let have = peerHave.removeValue(forKey: ObjectIdentifier(link)) { sendMissing(on: link, have: have) }
        case .fileRequest(let r):
            guard role == .host, !restrictToShared || shared.contains(r.versionID), !link.streaming.contains(r.versionID),
                  let url = DispatchQueue.main.sync(execute: { self.fileProvider?(r.versionID) }) else { return }
            stream(url: url, version: r.versionID, from: r.fromChunk, on: link)
        case .fileDone(let id):
            if role == .client { DispatchQueue.main.async { self.onFileDone?(id) } }
        case .bye:
            link.close()
        }
    }

    /// Envoie le fichier bloc par bloc, à partir du bloc demandé (reprise), un bloc à la fois pour ne pas saturer la mémoire.
    private func stream(url: URL, version: UUID, from: Int, on link: SecureLink) {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return }
        let count = ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) / Self.chunkSize + 1
        link.streaming.insert(version)
        func next(_ index: Int) {
            guard !link.closed, !stopped else { try? fh.close(); return }
            let d: Data? = autoreleasepool { try? fh.seek(toOffset: UInt64(index * Self.chunkSize)); return try? fh.read(upToCount: Self.chunkSize) }
            guard let d, !d.isEmpty else { try? fh.close(); link.streaming.remove(version); link.send(.fileDone(version)); return }
            link.sendChunk(version: version, index: index, data: d) { self.queue.async { next(index + 1) } }
        }
        queue.async { next(min(max(0, from), count)) }
    }

    /// Hôte : annonce à tous les clients les projets et fichiers à jour (à appeler sur le fil principal).
    func announceProjects() {
        guard role == .host, let infos = projectsProvider?() else { return }
        queue.async {
            let new = self.setShared(infos)
            for l in self.links where l.authenticated {
                l.send(.projects(infos))
                if self.restrictToShared, !new.isEmpty {
                    let ops = self.store.journal.all().filter { op in ReviewStore.versionID(of: op).map { new.contains($0) } ?? false }
                    if !ops.isEmpty { l.send(.ops(ops)) }
                }
            }
        }
    }
    /// Client : demande un fichier (à partir du bloc `fromChunk`).
    func request(_ r: FileRequest) { broadcast(.fileRequest(r)) }

    func broadcast(_ wire: Wire) { queue.async { for l in self.links where l.authenticated { l.send(wire) } } }
    func send(cursor: Cursor) {
        queue.async {
            if self.restrictToShared, let v = cursor.versionID, !self.shared.contains(v) { return }
            for l in self.links where l.authenticated { l.send(.cursor(cursor)) }
        }
    }

    /// Essais : coupe la liaison comme une panne de réseau ; le client se reconnecte seul.
    func simulateDrop() { queue.async { for l in self.links { l.close() } } }

    func stop() {
        guard !stopped else { return }
        stopped = true
        store.onLocalOp = previousOnLocalOp
        queue.async {
            for l in self.links where l.authenticated { l.send(.bye) }
            self.listener?.cancel(); self.listener = nil; self.browser?.cancel(); for l in self.idleRelay { l.close() }
            self.queue.asyncAfter(deadline: .now() + 0.1) { for l in self.links { l.close() }; self.links.removeAll() }
        }
        state = .idle
    }
}
