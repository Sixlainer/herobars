import Foundation
import Network

enum BarStatus: Equatable {
    case notFound
    case appMissing
    case locked
    case linked
    case elsewhere(String)
}

final class BarLink: @unchecked Sendable {
    static let appID = "io.github.sixlainer.herobars"
    static let field = "source_url"
    private static let writtenKey = "addressWritten"

    private let browser: NWBrowser
    private let queue = DispatchQueue(label: "bars")
    private let lock = NSLock()
    private var endpoints: [String: NWEndpoint] = [:]
    private var hosts: [String: String] = [:]
    private var resolving: Set<String> = []
    private var takeOver = false

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    init() {
        browser = NWBrowser(for: .bonjour(type: "_http._tcp", domain: nil), using: NWParameters())
    }

    func start() {
        browser.browseResultsChangedHandler = { [weak self] results, _ in self?.found(results) }
        browser.start(queue: queue)
    }

    func useThisMac() {
        lock.lock()
        takeOver = true
        lock.unlock()
    }

    private func found(_ results: Set<NWBrowser.Result>) {
        var present: [String: NWEndpoint] = [:]
        for result in results {
            if case .service(let name, _, _, _) = result.endpoint, name.lowercased().hasPrefix("busybar") {
                present[name] = result.endpoint
            }
        }
        lock.lock()
        endpoints = present
        hosts = hosts.filter { present[$0.key] != nil }
        lock.unlock()
        resolveMissing()
    }

    private func resolveMissing() {
        lock.lock()
        let pending = endpoints.filter { hosts[$0.key] == nil && !resolving.contains($0.key) }
        for name in pending.keys { resolving.insert(name) }
        lock.unlock()

        for (name, endpoint) in pending {
            let parameters = NWParameters.tcp
            (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
            let connection = NWConnection(to: endpoint, using: parameters)
            let finish: (String?) -> Void = { [weak self] host in
                guard let self else { return }
                self.lock.lock()
                self.resolving.remove(name)
                if let host { self.hosts[name] = host }
                self.lock.unlock()
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    var address: String?
                    if case .hostPort(let host, let port)? = connection.currentPath?.remoteEndpoint {
                        let name = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
                        address = port.rawValue == 80 ? name : "\(name):\(port.rawValue)"
                    }
                    finish(address)
                    connection.cancel()
                case .failed, .waiting:
                    finish(nil)
                    connection.cancel()
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    private func pending() -> ([String: String], Bool) {
        lock.lock()
        defer { lock.unlock() }
        let force = takeOver
        takeOver = false
        return (hosts, force)
    }

    private func forget(_ name: String) {
        lock.lock()
        hosts[name] = nil
        lock.unlock()
    }

    func sync(address: String?) async -> BarStatus {
        resolveMissing()
        let (known, force) = pending()

        var result = BarStatus.notFound
        for (name, host) in known {
            let status = await sync(host: host, address: address, force: force)
            guard let status else {
                forget(name)
                continue
            }
            switch (result, status) {
            case (.linked, _): break
            case (_, .linked): result = status
            case (.elsewhere, _): break
            case (_, .elsewhere): result = status
            default: result = status
            }
        }
        return result
    }

    private func sync(host: String, address: String?, force: Bool) async -> BarStatus? {
        guard let url = URL(string: "http://\(host)/api/apps/settings?app_id=\(Self.appID)") else { return nil }
        guard let (data, response) = try? await session.data(from: url),
            let code = (response as? HTTPURLResponse)?.statusCode
        else { return nil }
        if code == 404 { return .appMissing }
        if code == 401 || code == 403 { return .locked }
        guard code == 200,
            var document = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            var values = document["values"] as? [String: Any]
        else { return nil }

        let current = values[Self.field] as? String ?? ""
        guard let address else { return .elsewhere(current) }
        if current == address { return .linked }

        let written = UserDefaults.standard.string(forKey: Self.writtenKey)
        guard force || current.isEmpty || current == written else { return .elsewhere(current) }

        values[Self.field] = address
        document["values"] = values
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: document)
        guard let (_, answer) = try? await session.data(for: request),
            (answer as? HTTPURLResponse)?.statusCode == 200
        else { return .elsewhere(current) }
        UserDefaults.standard.set(address, forKey: Self.writtenKey)
        return .linked
    }
}
