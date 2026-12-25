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
    /// Nil until a helper of version 1.3 or later has told it.
    public var screen: ScreenSize?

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

/// The size of a phone's own screen, held upright.
public struct ScreenSize: Sendable, Equatable, Codable {
    /// In dp, Android's unit of length.
    public let width: Double
    public let height: Double
    /// Pixels for each 160 dp. Nil in what an older Mirror saved.
    public let dpi: Double?

    /// Nil for a size that no phone has: windows are made from it.
    init?(_ screen: PhoneScreen) {
        guard screen.dpi > 0 else { return nil }
        dpi = Double(screen.dpi)
        width = Double(screen.width) * 160 / Double(screen.dpi)
        height = Double(screen.height) * 160 / Double(screen.dpi)
        guard (240...1200).contains(width), (240...1800).contains(height) else { return nil }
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
