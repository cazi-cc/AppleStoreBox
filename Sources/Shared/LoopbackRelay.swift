import Foundation
import Network

final class TCPBridge {
    let id: Int
    private let client: NWConnection
    private let server: NWConnection
    private let queue: DispatchQueue
    private let onClosed: (Int) -> Void
    private var isClosed = false

    init(
        id: Int,
        client: NWConnection,
        targetPort: UInt16 = 5900,
        queue: DispatchQueue,
        onClosed: @escaping (Int) -> Void
    ) {
        self.id = id
        self.client = client
        self.server = NWConnection(
            host: NWEndpoint.Host("127.0.0.1"),
            port: NWEndpoint.Port(rawValue: targetPort)!,
            using: .tcp
        )
        self.queue = queue
        self.onClosed = onClosed
    }

    func start() {
        client.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.close() }
            if case .cancelled = state { self?.close() }
        }
        server.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.pump(from: self.client, to: self.server)
                self.pump(from: self.server, to: self.client)
            case .failed, .cancelled:
                self.close()
            default:
                break
            }
        }
        client.start(queue: queue)
        server.start(queue: queue)
    }

    private func pump(from src: NWConnection, to dst: NWConnection) {
        src.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !self.isClosed else { return }
            if let data, !data.isEmpty {
                dst.send(content: data, completion: .contentProcessed { [weak self] sendErr in
                    guard let self, !self.isClosed else { return }
                    if sendErr != nil || isComplete || error != nil {
                        self.close()
                    } else {
                        self.pump(from: src, to: dst)
                    }
                })
            } else if isComplete || error != nil {
                self.close()
            } else {
                self.pump(from: src, to: dst)
            }
        }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        client.cancel()
        server.cancel()
        onClosed(id)
    }
}

/// Manages a strictly loopback-only (`127.0.0.1:<listenPort> -> 127.0.0.1:5900`)
/// TCP relay for a single sandbox user's native macOS Screen Sharing virtual session.
final class ProfileLoopbackRelay {
    let username: String
    let listenPort: UInt16
    private let queue: DispatchQueue
    private var listener: NWListener?
    private var bridges: [Int: TCPBridge] = [:]
    private var nextBridgeID = 0
    private var hadAnyConnection = false
    private var pendingCloseWorkItem: DispatchWorkItem?
    private var stopped = false

    var onReady: (() -> Void)?
    var onActive: (() -> Void)?
    var onAllClosed: (() -> Void)?
    var onFailed: ((Error) -> Void)?

    init(username: String, listenPort: UInt16) {
        self.username = username
        self.listenPort = listenPort
        self.queue = DispatchQueue(label: "dev.applestorebox.relay.\(username).\(listenPort)")
    }

    func start() throws {
        let params = NWParameters.tcp
        guard let port = NWEndpoint.Port(rawValue: listenPort) else {
            throw NSError(
                domain: "AppleStoreBoxRelay",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("无效的中继端口：\(listenPort)", "Invalid relay port: \(listenPort)")]
            )
        }
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        let listener = try NWListener(using: params)
        self.listener = listener

        listener.stateUpdateHandler = { [weak self] state in
            guard let self, !self.stopped else { return }
            switch state {
            case .ready:
                self.onReady?()
            case .failed(let error):
                self.stop()
                self.onFailed?(error)
            default:
                break
            }
        }

        listener.newConnectionHandler = { [weak self] conn in
            guard let self, !self.stopped else {
                conn.cancel()
                return
            }
            self.pendingCloseWorkItem?.cancel()
            self.pendingCloseWorkItem = nil
            self.hadAnyConnection = true
            self.nextBridgeID += 1
            let id = self.nextBridgeID
            let bridge = TCPBridge(id: id, client: conn, targetPort: 5900, queue: self.queue) { [weak self] closedID in
                guard let self else { return }
                self.bridges.removeValue(forKey: closedID)
                if !self.stopped && self.hadAnyConnection && self.bridges.isEmpty {
                    let work = DispatchWorkItem { [weak self] in
                        guard let self, !self.stopped, self.bridges.isEmpty else { return }
                        self.stop()
                        self.onAllClosed?()
                    }
                    self.pendingCloseWorkItem = work
                    // Debounce 2.5s so Screen Sharing's probe -> virtual-session reconnect never triggers false close
                    self.queue.asyncAfter(deadline: .now() + 2.5, execute: work)
                }
            }
            self.bridges[id] = bridge
            bridge.start()
            self.onActive?()
        }

        listener.start(queue: queue)
    }

    func stop() {
        queue.async { [weak self] in
            guard let self, !self.stopped else { return }
            self.stopped = true
            self.pendingCloseWorkItem?.cancel()
            self.pendingCloseWorkItem = nil
            self.listener?.cancel()
            self.listener = nil
            let currentBridges = Array(self.bridges.values)
            self.bridges.removeAll()
            for bridge in currentBridges {
                bridge.close()
            }
        }
    }
}
