// mREVIEW — client navigateur : serveur web intégré (pages statiques + WebSocket) pour les clients sans installation.
// La page et le protocole sont les mêmes que pour l'app cliente : trames AES-GCM, clé dérivée du secret de l'invitation (dans le fragment du lien,
// jamais envoyé au serveur). Sans le secret, le WebSocket ne donne rien : la première trame est refusée et la liaison coupée.
import Foundation
import Network
import CryptoKit

enum WS {
    /// Trame serveur → navigateur (jamais masquée).
    static func frame(_ payload: Data, opcode: UInt8 = 0x2) -> Data {
        var f = Data([0x80 | opcode])
        let n = payload.count
        if n < 126 { f.append(UInt8(n)) }
        else if n < 65536 { f.append(126); f.append(UInt8(n >> 8)); f.append(UInt8(n & 0xff)) }
        else { f.append(127); var b = UInt64(n).bigEndian; f.append(Data(bytes: &b, count: 8)) }
        f.append(payload)
        return f
    }
    static func accept(key: String) -> String {
        Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
    }
}

/// Lit des trames WebSocket client → serveur (toujours masquées), y compris fragmentées. Tailles bornées : le port peut être exposé à Internet.
struct WSParser {
    enum Message { case binary(Data), ping(Data), close, invalid }
    static let maxMessage = 8 * 1024 * 1024
    private var buf = Data()
    private var partial = Data()
    mutating func feed(_ d: Data) { buf.append(d) }
    mutating func next() -> Message? {
        while true {
            guard buf.count >= 2 else { return nil }
            let b0 = buf[buf.startIndex], b1 = buf[buf.startIndex + 1]
            let fin = b0 & 0x80 != 0, op = b0 & 0x0f, masked = b1 & 0x80 != 0
            var len = UInt64(b1 & 0x7f), off = 2
            if len == 126 { guard buf.count >= 4 else { return nil }; len = UInt64(buf[buf.startIndex + 2]) << 8 | UInt64(buf[buf.startIndex + 3]); off = 4 }
            else if len == 127 {
                guard buf.count >= 10 else { return nil }
                len = (2 ..< 10).reduce(UInt64(0)) { $0 << 8 | UInt64(buf[buf.startIndex + $1]) }; off = 10
            }
            guard masked, len <= UInt64(Self.maxMessage), op < 0x8 || (len <= 125 && fin) else { return .invalid }
            let n = Int(len)
            guard buf.count >= off + 4 + n else { return nil }
            let mask = Array(buf[buf.startIndex + off ..< buf.startIndex + off + 4])
            var payload = [UInt8](buf[buf.startIndex + off + 4 ..< buf.startIndex + off + 4 + n])
            for i in payload.indices { payload[i] ^= mask[i & 3] }
            buf = Data(buf.dropFirst(off + 4 + n))
            switch op {
            case 0x8: return .close
            case 0x9: return .ping(Data(payload))
            case 0xA: continue
            case 0x0, 0x1, 0x2:
                guard partial.count + n <= Self.maxMessage else { return .invalid }
                partial.append(contentsOf: payload)
                if fin { defer { partial = Data() }; return .binary(partial) }
            default: return .invalid
            }
        }
    }
}

final class WebServer {
    private var listener: NWListener?
    private let queue: DispatchQueue
    private weak var engine: SessionEngine?
    private let root: URL
    private(set) var port: UInt16 = 0
    var onReady: ((UInt16) -> Void)?
    private var pending: [ObjectIdentifier: NWConnection] = [:]      // requêtes HTTP en cours (pas encore devenues WebSocket)
    static let maxPending = 48

    /// `root` : dossier des pages (dans l'app : Resources/Web). Le serveur travaille sur le fil de la session.
    init(engine: SessionEngine, root: URL) { self.engine = engine; self.root = root; queue = engine.queue }

    static func defaultRoot() -> URL {
        if let e = ProcessInfo.processInfo.environment["MREVIEW_WEB_DIR"] { return URL(fileURLWithPath: e) }
        return (Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")).appendingPathComponent("Web")
    }

    /// Écoute sur le port voulu ; s'il est pris (ou 0), sur un port libre.
    func start(port wanted: UInt16 = 0) throws {
        let l = try NWListener(using: SessionEngine.tcpParams(), on: wanted == 0 ? .any : NWEndpoint.Port(rawValue: wanted)!)
        l.newConnectionHandler = { [weak self] c in self?.handle(c) }
        l.stateUpdateHandler = { [weak self, weak l] st in
            switch st {
            case .ready: if let p = l?.port?.rawValue { self?.port = p; self?.onReady?(p) }
            case .failed: l?.cancel(); if wanted != 0 { try? self?.start() }
            default: break
            }
        }
        l.start(queue: queue); listener = l
    }
    func stop() { listener?.cancel(); listener = nil; queue.async { for c in self.pending.values { c.cancel() }; self.pending.removeAll() } }

    private func handle(_ c: NWConnection) {
        guard pending.count < Self.maxPending else { c.cancel(); return }
        pending[ObjectIdentifier(c)] = c
        c.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 20) { [weak self, weak c] in
            guard let self, let c, self.pending.removeValue(forKey: ObjectIdentifier(c)) != nil else { return }
            c.cancel()          // requête jamais terminée (ou page jamais lue)
        }
        read(c, Data())
    }
    private func finish(_ c: NWConnection) { pending[ObjectIdentifier(c)] = nil; c.cancel() }
    private func read(_ c: NWConnection, _ acc: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] d, _, done, e in
            guard let self else { return }
            var buf = acc; if let d { buf.append(d) }
            if buf.count > 16384 || e != nil { self.finish(c); return }
            if let r = buf.range(of: Data("\r\n\r\n".utf8)) {
                self.route(c, head: String(decoding: buf[..<r.lowerBound], as: UTF8.self), leftover: Data(buf[r.upperBound...]))
            } else if done { self.finish(c) } else { self.read(c, buf) }
        }
    }

    /// La page n'exécute que ses propres fichiers et ne parle qu'à son hôte ; elle ne peut pas être encadrée par un autre site.
    private static let securityHeaders = "Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\nX-Frame-Options: DENY\r\n"
        + "Content-Security-Policy: default-src 'none'; script-src 'self'; worker-src 'self'; style-src 'self'; img-src 'self' blob: data:; media-src blob:; frame-src blob:; connect-src 'self' ws: wss:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\r\n"

    private func respond(_ c: NWConnection, _ status: String, mime: String, body: Data) {
        var out = Data("HTTP/1.1 \(status)\r\nContent-Type: \(mime)\r\nContent-Length: \(body.count)\r\n\(Self.securityHeaders)Connection: close\r\n\r\n".utf8)
        out.append(body)
        c.send(content: out, completion: .contentProcessed { [weak self] _ in self?.finish(c) })
    }

    private func route(_ c: NWConnection, head: String, leftover: Data) {
        let lines = head.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ").map(String.init)
        guard first.count >= 2, first[0] == "GET" else { return respond(c, "405 Method Not Allowed", mime: "text/plain", body: Data("GET seulement".utf8)) }
        func header(_ n: String) -> String? { lines.dropFirst().first { $0.lowercased().hasPrefix(n.lowercased() + ":") }.map { String($0.dropFirst(n.count + 1)).trimmingCharacters(in: .whitespaces) } }
        let path = first[1].split(separator: "?").first.map(String.init) ?? "/"
        if path == "/ws", header("Upgrade")?.lowercased() == "websocket", let key = header("Sec-WebSocket-Key"), let engine {
            let resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(WS.accept(key: key))\r\n\r\n"
            pending[ObjectIdentifier(c)] = nil          // devient une liaison de session : la session la surveille désormais
            c.send(content: Data(resp.utf8), completion: .contentProcessed { [weak self] e in
                guard e == nil else { c.cancel(); return }
                let link = SecureLink(c, key: engine.invitation.key)
                self?.engine?.adopt(link, leftover: leftover)
            })
            return
        }
        let files: [String: (String, String)] = ["/": ("index.html", "text/html; charset=utf-8"), "/index.html": ("index.html", "text/html; charset=utf-8"), "/app.js": ("app.js", "text/javascript; charset=utf-8"),
                                                 "/crypto.js": ("crypto.js", "text/javascript; charset=utf-8"), "/pdf.min.js": ("pdf.min.js", "text/javascript; charset=utf-8"), "/pdf.worker.min.js": ("pdf.worker.min.js", "text/javascript; charset=utf-8"), "/style.css": ("style.css", "text/css; charset=utf-8")]
        guard let (name, mime) = files[path], let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return respond(c, "404 Not Found", mime: "text/plain", body: Data("introuvable".utf8)) }
        respond(c, "200 OK", mime: mime, body: data)
    }
}
