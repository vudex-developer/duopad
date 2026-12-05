import Foundation
import Network
import DuoPadKit

/// WebSocket client for the desktop companion. Finds the desktop by its
/// Bonjour name, proves both sides know the pairing secret, then relays
/// messages. Reconnects on its own with a growing delay.
@MainActor
final class PadClient {
    enum State: Equatable {
        case idle
        case connecting
        case connected(desktopName: String)
        case failed(String)
    }

    var onState: ((State) -> Void)?
    var onMessage: ((PadMessage) -> Void)?

    private let info: PairingInfo
    private let deviceID: String
    private let deviceName: String
    private var connection: NWConnection?
    private var clientNonce = ""
    private var authenticated = false
    private var stopped = false
    private var retryDelay: Double = 1
    private var useHostFallback = false

    init(info: PairingInfo, deviceID: String, deviceName: String) {
        self.info = info
        self.deviceID = deviceID
        self.deviceName = deviceName
    }

    func start() {
        stopped = false
        open()
    }

    func stop() {
        stopped = true
        connection?.cancel()
        connection = nil
    }

    func send(_ message: PadMessage) {
        guard authenticated else { return }
        sendRaw(message)
    }

    // MARK: Connection

    private func open() {
        guard !stopped else { return }
        authenticated = false
        onState?(.connecting)

        let parameters = NWParameters.tcp
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        parameters.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)

        let endpoint: NWEndpoint
        if useHostFallback, let port = NWEndpoint.Port(rawValue: UInt16(info.port)) {
            endpoint = .hostPort(host: NWEndpoint.Host(info.host), port: port)
        } else {
            endpoint = .service(name: info.serviceName, type: PadProtocol.bonjourType, domain: "local.", interface: nil)
        }

        let connection = NWConnection(to: endpoint, using: parameters)
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in self?.handle(state, for: connection) }
        }
        connection.start(queue: .main)
    }

    private func handle(_ state: NWConnection.State, for connection: NWConnection) {
        guard connection === self.connection else { return }
        switch state {
        case .ready:
            clientNonce = Handshake.randomHex(bytes: 16)
            sendRaw(.hello(.init(deviceID: deviceID, deviceName: deviceName, clientNonce: clientNonce)))
            receive(on: connection)
        case .failed(let error):
            retry(reason: error.localizedDescription)
        case .waiting(let error):
            // Typically "no route yet". Try the other address form next time.
            retry(reason: error.localizedDescription)
        case .cancelled:
            break
        default:
            break
        }
    }

    private func retry(reason: String) {
        connection?.cancel()
        connection = nil
        authenticated = false
        guard !stopped else { return }
        onState?(.failed(reason))
        useHostFallback.toggle()
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 15)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            self?.open()
        }
    }

    private func receive(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            Task { @MainActor in
                guard let self, connection === self.connection else { return }
                if let error {
                    self.retry(reason: error.localizedDescription)
                    return
                }
                if let data, let text = String(data: data, encoding: .utf8),
                   let message = try? PadCodec.decode(text) {
                    self.route(message)
                }
                self.receive(on: connection)
            }
        }
    }

    private func route(_ message: PadMessage) {
        switch message {
        case .challenge(let challenge):
            let expected = Handshake.serverProof(secret: info.secret, clientNonce: clientNonce)
            guard Handshake.matches(expected, challenge.serverProof) else {
                // Something else is answering on this name. Don't talk to it.
                stopped = true
                connection?.cancel()
                onState?(.failed("페어링 정보가 맞지 않습니다. 다시 페어링해 주세요."))
                return
            }
            sendRaw(.auth(.init(proof: Handshake.clientProof(secret: info.secret, serverNonce: challenge.serverNonce))))
        case .welcome(let welcome):
            authenticated = true
            retryDelay = 1
            onState?(.connected(desktopName: welcome.desktopName))
        case .reject:
            stopped = true
            connection?.cancel()
            onState?(.failed("Mac에서 연결을 거절했습니다. 다시 페어링해 주세요."))
        default:
            guard authenticated else { return }
            onMessage?(message)
        }
    }

    private func sendRaw(_ message: PadMessage) {
        guard let connection, let text = try? PadCodec.encode(message) else { return }
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "pad", metadata: [metadata])
        connection.send(content: Data(text.utf8), contentContext: context, isComplete: true,
                        completion: .contentProcessed { _ in })
    }
}
