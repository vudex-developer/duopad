#if canImport(Network) && canImport(CryptoKit)
import Foundation
import Network
import CryptoKit

/// Network parameters shared by the phone and the desktop: WebSocket over
/// TLS 1.2 with a pre-shared key derived from the pairing secret. Only a
/// device that scanned the QR code can complete the TLS handshake, and
/// everything after it is encrypted.
public enum PadTransport {
    public static func parameters(secret: String) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let security = tls.securityProtocolOptions

        let key = SymmetricKey(data: Data(Hex.decode(secret) ?? Array(secret.utf8)))
        let psk = Data(HMAC<SHA256>.authenticationCode(for: Data("duopad-tls-psk-v1".utf8), using: key))
        let pskData = psk.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data("duopad".utf8).withUnsafeBytes { DispatchData(bytes: $0) }

        sec_protocol_options_add_pre_shared_key(security, pskData as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(
            security, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(security, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(security, .TLSv12)

        // Key presses are tiny messages. Without noDelay, Nagle's algorithm
        // can hold one back until the previous segment is acknowledged,
        // which on Wi-Fi with delayed ACKs is a noticeable lag.
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let parameters = NWParameters(tls: tls, tcp: tcp)
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        parameters.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        return parameters
    }
}
#endif
