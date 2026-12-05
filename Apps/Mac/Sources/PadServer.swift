import Foundation
import Network
import DuoPadKit

/// WebSocket server advertised over Bonjour. A connection can do nothing
/// until it has proved it knows the pairing secret.
@MainActor
final class PadServer {
    var onDevicesChanged: (([String]) -> Void)?
    var onReady: ((Int) -> Void)?
    var onAuthenticated: ((PadSession) -> Void)?
    var onMessage: ((PadMessage) -> Void)?

    private(set) var secret: String
    let serviceName: String
    private var listener: NWListener?
    private var sessions: [ObjectIdentifier: PadSession] = [:]

    init(secret: String) {
        self.secret = secret
        self.serviceName = Host.current().localizedName ?? "Mac"
    }

    func start() {
        let parameters = PadTransport.parameters(secret: secret)

        guard let listener = try? NWListener(using: parameters) else { return }
        listener.service = NWListener.Service(name: serviceName, type: PadProtocol.bonjourType)
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                if case .ready = state, let port = listener.port?.rawValue {
                    self?.onReady?(Int(port))
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.accept(connection) }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    func replaceSecret(_ secret: String) {
        self.secret = secret
        sessions.values.forEach { $0.close() }
        sessions.removeAll()
        publishDevices()
        // The TLS key comes from the secret, so the listener has to be rebuilt.
        listener?.cancel()
        listener = nil
        start()
    }

    func broadcast(_ message: PadMessage) {
        for session in sessions.values where session.isAuthenticated { session.send(message) }
    }

    private func accept(_ connection: NWConnection) {
        let session = PadSession(connection: connection, secret: secret)
        sessions[ObjectIdentifier(session)] = session
        session.onAuthenticated = { [weak self, weak session] in
            guard let self, let session else { return }
            self.publishDevices()
            self.onAuthenticated?(session)
        }
        session.onMessage = { [weak self] message in self?.onMessage?(message) }
        session.onClosed = { [weak self, weak session] in
            guard let self, let session else { return }
            self.sessions[ObjectIdentifier(session)] = nil
            self.publishDevices()
        }
        session.start()
    }

    private func publishDevices() {
        onDevicesChanged?(sessions.values.filter(\.isAuthenticated).map(\.deviceName).sorted())
    }
}

@MainActor
final class PadSession {
    var onAuthenticated: (() -> Void)?
    var onMessage: ((PadMessage) -> Void)?
    var onClosed: (() -> Void)?

    private(set) var isAuthenticated = false
    private(set) var deviceName = "iPhone"
    private let connection: NWConnection
    private let secret: String
    private var serverNonce: String?
    private var closed = false

    init(connection: NWConnection, secret: String) {
        self.connection = connection
        self.secret = secret
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .ready: self?.receive()
                case .failed, .cancelled: self?.finish()
                default: break
                }
            }
        }
        connection.start(queue: .main)
        // Drop connections that never finish the handshake.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if let self, !self.isAuthenticated { self.close() }
        }
    }

    func close() {
        connection.cancel()
        finish()
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        isAuthenticated = false
        onClosed?()
    }

    func send(_ message: PadMessage) {
        guard let text = try? PadCodec.encode(message) else { return }
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "pad", metadata: [metadata])
        connection.send(content: Data(text.utf8), contentContext: context, isComplete: true,
                        completion: .contentProcessed { _ in })
    }

    private func receive() {
        connection.receiveMessage { [weak self] data, _, _, error in
            Task { @MainActor in
                guard let self, !self.closed else { return }
                if error != nil {
                    self.close()
                    return
                }
                if let data, data.count <= 64 * 1024, let text = String(data: data, encoding: .utf8) {
                    do {
                        self.route(try PadCodec.decode(text))
                    } catch PadCodecError.unsupportedVersion {
                        self.send(.reject(.init(reason: .versionMismatch)))
                        self.close()
                        return
                    } catch {
                        // Ignore anything we can't read.
                    }
                }
                self.receive()
            }
        }
    }

    private func route(_ message: PadMessage) {
        switch message {
        case .hello(let hello) where !isAuthenticated && serverNonce == nil:
            deviceName = String(hello.deviceName.prefix(60))
            let nonce = Handshake.randomHex(bytes: 16)
            serverNonce = nonce
            send(.challenge(.init(serverNonce: nonce,
                                  serverProof: Handshake.serverProof(secret: secret, clientNonce: hello.clientNonce))))
        case .auth(let auth) where !isAuthenticated:
            guard let nonce = serverNonce,
                  Handshake.matches(auth.proof, Handshake.clientProof(secret: secret, serverNonce: nonce)) else {
                send(.reject(.init(reason: .badProof)))
                close()
                return
            }
            isAuthenticated = true
            send(.welcome(.init(desktopName: Host.current().localizedName ?? "Mac", platform: "macOS")))
            onAuthenticated?()
        case .keyPress, .dialChange, .tileAction, .plan:
            guard isAuthenticated else {
                close()
                return
            }
            onMessage?(message)
        default:
            break
        }
    }
}
