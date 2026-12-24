import Foundation

/// Deliberately omits raw payloads, customer IDs and authorization headers.
public enum AttributionError: Error, LocalizedError, Equatable, Sendable {
    case configuration, input, consent, storage, network, response
    case rejected(status: Int)

    public var errorDescription: String? {
        switch self {
        case .configuration: return "Check the public application key and verified domain."
        case .input: return "Check the customer ID, referral code or event name."
        case .consent: return "Tracking authorization is required."
        case .storage: return "Unable to access the installation ID."
        case .network: return "The tracking service is unavailable."
        case .response: return "Unexpected tracking response."
        case .rejected(let status): return "The tracking service rejected the request (HTTP \(status))."
        }
    }
}

/// Attribution evidence from the server. Only the backend can authorize financial rewards.
public struct Receipt: Decodable, Sendable, Equatable {
    public let installId: String
    public let attributed: Bool
    public let clickId: String?
    public let firstOpen: Bool
    public let verified: Bool
}

private struct Event: Encodable, Sendable {
    let type: String
    let installId: String
    let eventId = UUID().uuidString.lowercased()
    let platform = "ios"
    let test: Bool
    var ref: String?
    var clickId: String?
    var customerId: String?
    var name: String?
}

/// A single instance coordinates opens, signups and observations for an iOS app.
public actor SuperMacaw {
    private let key: String
    private let host: String?
    private let test: Bool
    private let transport: any EventTransport
    private let load: @Sendable (String) throws -> String
    private let authorized: @Sendable () -> Bool
    private var pending: Task<Void, Never>?
    private var started: Task<Receipt, Error>?

    /// Supply a dashboard publishable key, an optional HTTPS host (without scheme) and mode.
    public init(publishableKey: String, linkHost: String? = nil, test: Bool = false) throws {
        try self.init(key: publishableKey, host: linkHost, test: test,
                      transport: HTTPTransport(), load: { try Installation.load($0) },
                      authorized: { Installation.authorized() })
    }

    init(key: String, host: String?, test: Bool, transport: any EventTransport,
         load: @escaping @Sendable (String) throws -> String,
         authorized: @escaping @Sendable () -> Bool) throws {
        guard key.matches("smpk_[a-f0-9]{48}") else { throw AttributionError.configuration }
        if let host {
            guard host.utf8.count <= 253,
                  host.matches(#"(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}"#)
            else { throw AttributionError.configuration }
        }
        self.key = key
        self.host = host?.lowercased()
        self.test = test
        self.transport = transport
        self.load = load
        self.authorized = authorized
    }

    /// Supply this app-local identifier to your authenticated backend for verification.
    public func installId() throws -> String {
        guard authorized() else { throw AttributionError.consent }
        do {
            let value = try load((test ? "test-" : "live-") + key)
            guard UUID(uuidString: value) != nil else { throw AttributionError.storage }
            return value
        } catch {
            throw AttributionError.storage
        }
    }

    /// Call once at launch after consent. Pass a cold-start link here when available.
    public func start(url: URL? = nil) async throws -> Receipt {
        guard authorized() else { throw AttributionError.consent }
        if let started { return try await started.value }
        let evidence = url.flatMap { Evidence.parse($0, host: host, key: key, test: test) }
        let task = enqueue("open", evidence: evidence)
        started = task
        do { return try await task.value }
        catch {
            started = nil
            throw error
        }
    }

    /// Pass subsequent Universal Links here. Unrelated routes return nil.
    @discardableResult
    public func handleURL(_ url: URL) async throws -> Receipt? {
        guard let evidence = Evidence.parse(url, host: host, key: key, test: test) else { return nil }
        return try await enqueue("open", evidence: evidence).value
    }

    /// Explicitly entered code or click UUID recovered by the signed-in account.
    @discardableResult
    public func redeem(_ code: String) async throws -> Receipt {
        let value = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.matches("[A-Za-z0-9_-]{2,128}") else { throw AttributionError.input }
        let evidence: Evidence = UUID(uuidString: value) == nil ? .referral(value) : .click(value)
        return try await enqueue("open", evidence: evidence).value
    }

    /// Call after login using an opaque, stable account ID.
    @discardableResult
    public func identify(_ customerId: String) async throws -> Receipt {
        try await customer("identify", id: customerId)
    }

    /// Call only after successful registration of a new account.
    @discardableResult
    public func signup(_ customerId: String) async throws -> Receipt {
        try await customer("signup", id: customerId)
    }

    private func customer(_ type: String, id: String) async throws -> Receipt {
        guard id.matches("[A-Za-z0-9_.:-]{1,128}") else { throw AttributionError.input }
        return try await enqueue(type, customer: id).value
    }

    /// Record an observation without arbitrary user metadata.
    @discardableResult
    public func track(_ name: String) async throws -> Receipt {
        guard name.matches("[A-Za-z][A-Za-z0-9_.-]{0,63}") else { throw AttributionError.input }
        return try await enqueue("event", name: name).value
    }

    // Actor methods are reentrant at await points. Chain deliveries explicitly so
    // an identity cannot overtake an in-flight open or its retry.
    private func enqueue(_ type: String, evidence: Evidence? = nil,
                         customer: String? = nil, name: String? = nil) -> Task<Receipt, Error> {
        let previous = pending
        let current = Task<Receipt, Error> {
            await previous?.value
            var event = Event(type: type, installId: try installId(), test: test)
            event.customerId = customer
            event.name = name
            switch evidence {
            case .click(let value): event.clickId = value
            case .referral(let value): event.ref = value
            case nil: break
            }
            return try await deliver(event)
        }
        pending = Task { _ = await current.result }
        return current
    }

    private func deliver(_ event: Event) async throws -> Receipt {
        let data = try JSONEncoder().encode(event)
        for attempt in 0...1 {
            guard authorized() else { throw AttributionError.consent }
            do {
                let (status, bytes) = try await transport.post(data, key: key)
                if (200..<300).contains(status) {
                    guard let receipt = try? JSONDecoder().decode(Receipt.self, from: bytes),
                          receipt.installId == event.installId,
                          receipt.clickId.map({ UUID(uuidString: $0) != nil }) ?? true
                    else { throw AttributionError.response }
                    return receipt
                }
                if status < 500 || attempt == 1 { throw AttributionError.rejected(status: status) }
            } catch let error as AttributionError {
                throw error
            } catch {
                if attempt == 1 { throw AttributionError.network }
            }
            try await Task.sleep(nanoseconds: UInt64.random(in: 250_000_000...500_000_000))
        }
        throw AttributionError.network
    }
}
