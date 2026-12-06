// mREVIEW — accès d'un client à distance : ouverture de port sur la box (UPnP), adresse publique, détection d'une adresse partagée par l'opérateur.
// Le lien navigateur ne contient une adresse publique que si Internet peut réellement atteindre ce Mac ; sinon l'invitation le dit.
import Foundation

enum RemoteAccess: Equatable {
    case localOnly                              // mode « réseau local » ou « relais seulement »
    case searching
    case disabled                               // ouverture de port désactivée et aucune adresse publique saisie
    case open(host: String, port: UInt16)       // redirection ouverte par mREVIEW : le lien marche depuis Internet
    case manual(host: String, port: UInt16)     // adresse saisie par l'utilisateur (redirection faite par lui)
    case shared                                 // adresse partagée par l'opérateur ou double box : aucune redirection ne peut marcher
    case failed                                 // pas de box UPnP, ou redirection refusée

    var web: (host: String, port: UInt16)? {
        switch self { case .open(let h, let p), .manual(let h, let p): (h, p); default: nil }
    }
}

/// Ports redirigés sur la box pour la session en cours ; renouvelés tant qu'elle dure, retirés à sa fin.
final class PortMappings: @unchecked Sendable {
    private let lock = NSLock()
    private var current: (UPnP.Gateway, [UInt16], String)?
    private var timer: DispatchSourceTimer?
    private var closed = false
    static let lease = 3600

    /// Ouvre les ports (bloquant : à appeler hors du fil principal). Vrai si tous sont ouverts.
    func open(_ gateway: UPnP.Gateway, ports: [UInt16], localIP: String) -> Bool {
        var done: [UInt16] = []
        for p in ports {
            guard UPnP.map(gateway, port: p, localIP: localIP, leaseSeconds: Self.lease) else { break }
            done.append(p)
        }
        lock.lock(); defer { lock.unlock() }
        // session arrêtée entre-temps, ou ouverture incomplète : rien ne reste ouvert sur la box
        if closed || done.count != ports.count { for p in done { UPnP.unmap(gateway, port: p) }; return false }
        current = (gateway, done, localIP)
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now() + 1200, repeating: 1200, leeway: .seconds(60))
        t.setEventHandler { [weak self] in self?.renew() }
        t.resume(); timer = t
        return true
    }
    private func renew() {
        lock.lock(); let c = closed ? nil : current; lock.unlock()
        guard let (g, ports, ip) = c else { return }
        for p in ports { UPnP.map(g, port: p, localIP: ip, leaseSeconds: Self.lease) }
    }
    /// Retire les redirections. `wait` : à la fermeture de l'appli, attendre que la box ait répondu.
    func close(wait: Bool = false) {
        lock.lock(); closed = true; let c = current; current = nil; timer?.cancel(); timer = nil; lock.unlock()
        guard let (g, ports, _) = c else { return }
        let work = { for p in ports { UPnP.unmap(g, port: p) } }
        if wait { work() } else { DispatchQueue.global(qos: .utility).async(execute: work) }
    }

    struct Request { var config: NetworkConfig; var sessionPort: UInt16?; var webPort: UInt16? }

    /// Détermine l'accès à distance (bloquant). Renvoie l'état et l'adresse publique à mettre dans le lien de l'app cliente.
    func discover(_ r: Request) -> (RemoteAccess, String?) {
        let cfg = r.config
        func stun() -> String? { for s in cfg.stunServers { if let a = Stun.publicAddress(server: s) { return a } }; return nil }
        let manual = Address.parsePublic(cfg.publicAddress)
        var upnp: RemoteAccess = .disabled
        var found: String?
        if cfg.useUPnP {
            if let g = UPnP.discover(), let ip = UPnP.externalIP(g), let local = Network.localAddress() {
                let seen = stun()
                if Address.isPrivate(ip) || (seen != nil && seen != ip) { upnp = .shared }
                else {
                    let ports = [r.sessionPort, r.webPort].compactMap { $0 }
                    if !ports.isEmpty, open(g, ports: ports, localIP: local) { found = ip; upnp = .open(host: ip, port: r.webPort ?? ports[0]) }
                    else { upnp = .failed }
                }
            } else { upnp = .failed }
        }
        if let m = manual, let web = r.webPort { return (.manual(host: m.host, port: m.port ?? web), m.host) }
        return (upnp, manual?.host ?? found ?? stun())
    }
}
