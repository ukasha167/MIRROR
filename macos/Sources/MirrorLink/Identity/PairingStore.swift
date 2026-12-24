import Foundation

/// What the Mac keeps about the phone it is paired with.
public struct PairedPhone: Sendable, Equatable, Codable {
    /// adb's name for the phone. Only used to find it on the cable.
    public var serial: String
    public var model: String
    /// DER. A phone that shows any other certificate is a stranger.
    public var certificate: Data
    /// The helper's port on the phone.
    public var port: UInt16
    /// Addresses that worked, latest first.
    public var addresses: [String]
    public var lastSeen: Date?

    static let mostAddresses = 4

    public init(serial: String, model: String, certificate: Data, port: UInt16, addresses: [String] = [], lastSeen: Date? = nil) {
        self.serial = serial
        self.model = model
        self.certificate = certificate
        self.port = port
        self.addresses = addresses
        self.lastSeen = lastSeen
    }

    /// Puts `address` first and forgets the oldest ones.
    mutating func remember(_ address: String) {
        addresses = Array(([address] + addresses.filter { $0 != address }).prefix(Self.mostAddresses))
    }
}

/// Keeps the Mac's identity and the paired phone.
public protocol PairingStore: Sendable {
    func identity() async throws -> MacIdentity?
    func save(_ identity: MacIdentity) async throws
    func phone() async throws -> PairedPhone?
    /// Nil forgets the phone.
    func save(_ phone: PairedPhone?) async throws
}

extension PairingStore {
    /// The saved identity, or a new one that is now saved.
    public func identityOrNew() async throws -> MacIdentity {
        if let identity = try await identity() { return identity }
        let identity = try MacIdentity()
        try await save(identity)
        return identity
    }
}

/// Forgets everything when the process ends. For tests.
public actor MemoryPairingStore: PairingStore {
    private var savedIdentity: MacIdentity?
    private var savedPhone: PairedPhone?

    public init(identity: MacIdentity? = nil, phone: PairedPhone? = nil) {
        savedIdentity = identity
        savedPhone = phone
    }

    public func identity() -> MacIdentity? { savedIdentity }
    public func save(_ identity: MacIdentity) { savedIdentity = identity }
    public func phone() -> PairedPhone? { savedPhone }
    public func save(_ phone: PairedPhone?) { savedPhone = phone }
}
