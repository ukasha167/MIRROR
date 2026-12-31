import Foundation
import MirrorLink
import NearbyShare
import os

/// What the user reads about an error: what happened, and what to do. The errors themselves say what arrived and what was
/// expected, for tests, for the command line tools and for the log.
struct Advice: Equatable {
    let what: String
    let toDo: String

    var text: String { what + " " + toDo }

    private static let log = Logger(subsystem: "dev.mirror.mac", category: "errors")

    init(_ what: String, _ toDo: String) { (self.what, self.toDo) = (what, toDo) }

    /// The kind of the newest error, such as "LinkFailure.tls", for a bug report. What stands in brackets may hold a
    /// serial or an address, so it is left out.
    static var lastKind: String? { last.withLock { $0 } }
    private static let last = OSAllocatedUnfairLock<String?>(initialState: nil)

    /// Also notes the error itself: its kind for a bug report, and the rest in the log, which hides it as private.
    init(_ error: any Error) {
        let kind = Self.kind(of: error)
        let technical = (error as? any LocalizedError)?.errorDescription ?? "\(error)"
        Self.last.withLock { $0 = kind }
        Self.log.error("\(kind, privacy: .public): \(technical, privacy: .private)")
        self = Self.of(error)
    }

    static func kind(of error: any Error) -> String {
        let type = String(describing: Swift.type(of: error))
        guard Mirror(reflecting: error).displayStyle == .enum else { return type }
        return type + "." + (Mirror(reflecting: error).children.first?.label ?? String(String(reflecting: error).split(separator: ".").last ?? ""))
    }

    static func of(_ error: any Error) -> Advice {
        switch error {
        case let error as LinkFailure: of(error)
        case let error as PairingFailure: of(error)
        case let error as FileTransferFailure: of(error)
        case let error as PhoneFetchFailure: of(error)
        case let error as AdbSyncError: of(error)
        case let error as NearbyError: of(error)
        case let error as LinkError: of(LinkFailure.malformed(error))
        case is KeychainPairingStore.Failure:
            Advice(words("macOS did not open the keychain, where Mirror keeps the pairing."), words("Unlock the login keychain in Keychain Access, then open Mirror again."))
        case is TransferTarget.FolderNeedsLink:
            Advice(words("Mirror can send a folder only to a paired phone."), words("Pair the phone, or send a zip file."))
        case CommandError.notFound: installAgain
        case CommandError.failed: Advice(words("The phone did not do what this Mac asked."), words("Unlock the phone, unplug the cable and connect it again."))
        case PhoneLocatorError.noPhone: Advice(words("The phone is out of reach."), comeCloser)
        case PhoneLocatorError.unauthorized: Advice(words("The phone has not allowed this Mac yet."), words("Unlock it and tap Allow."))
        case let error as CocoaError where error.code == .fileWriteOutOfSpace: macIsFull
        default: Advice(words("Something unexpected stopped Mirror."), again)
        }
    }

    // MARK: - Sentences that several errors share

    static var installAgain: Advice { Advice(words("A part of Mirror is missing."), words("Download Mirror and install it again.")) }
    private static var macIsFull: Advice { Advice(words("This Mac has too little free space."), words("Delete something and try again.")) }
    private static var again: String { words("Try again. If it happens again, choose Help, Copy Details for a Bug Report.") }
    private static var cableOnce: String { words("Connect the phone with the cable once.") }
    private static var pairAgain: String { words("Connect the cable and pair the phone again.") }
    private static var comeCloser: String { words("Put the phone in the same Wi-Fi as this Mac, or connect the cable.") }
    private static var dropAgain: String { words("Drop it again. Mirror goes on where it stopped.") }

    // MARK: - The connection

    private static func of(_ failure: LinkFailure) -> Advice {
        switch failure {
        case .wrongPhoneCertificate: Advice(words("Another device answered in place of your phone."), comeCloser)
        case .macCertificateRefused: Advice(words("The phone does not know this Mac any more."), pairAgain)
        case .badMacIdentity: Advice(words("This Mac's key for the phone is damaged."), pairAgain)
        case .notPaired: Advice(words("No phone is paired with this Mac."), words("Connect one with a USB cable."))
        case .tls: Advice(words("The encrypted connection to the phone failed."), words("Try again. If it happens again, connect the cable."))
        case .refused: Advice(words("Mirror does not run on the phone."), cableOnce)
        case .versionMismatch, .notSupported: Advice(words("Mirror on the phone is older than on this Mac."), words("Connect the phone with the cable once. Mirror updates it."))
        case .localNetworkDenied:
            Advice(words("macOS does not let Mirror reach your phone."), words("Turn Mirror on in System Settings, Privacy & Security, Local Network."))
        case .unreachable, .notConnected: Advice(words("The phone is out of reach."), comeCloser)
        case .silent, .closed, .sendQueueFull: Advice(words("The phone stopped answering."), comeCloser)
        case .phone(.tooManySessions, _): Advice(words("The phone shows too many Mirror windows already."), words("Close one and try again."))
        case .phone: Advice(words("The phone could not do that."), again)
        case .unexpected, .malformed: Advice(words("The phone sent something that Mirror does not understand."), words("Connect the phone with the cable once. Mirror updates it."))
        case .helper(let failure): of(failure)
        case .cancelled: Advice(words("It was stopped on this Mac."), words("Try again."))
        }
    }

    private static func of(_ failure: PairingFailure) -> Advice {
        switch failure {
        case .adb(let reason) where isFull(reason), .helper(let reason) where isFull(reason):
            Advice(words("The phone has too little free space."), words("Delete something on the phone and try again."))
        case .adb: Advice(words("The phone stopped answering over the cable."), words("Unlock the phone, unplug the cable and connect it again."))
        case .helper, .badAnswer: Advice(words("Mirror did not start on the phone."), words("Unplug the cable and connect it again. If that does not help, restart the phone."))
        case .unpaired: Advice(words("The phone is not paired with this Mac any more."), pairAgain)
        case .otherCertificate: Advice(words("The phone was set up again since you paired it."), pairAgain)
        case .notTrusted: Advice(words("The phone read the code, but Android does not let this Mac in any more."), words("Scan a new code with Android's settings: Mirror on the phone opens them. Or connect the cable."))
        case .oldAndroid: Advice(words("This Android is too old."), words("Mirror needs Android 14 or newer. Look for an update in the phone's Settings, under System."))
        }
    }

    /// Android's words: "No space left on device", or INSTALL_FAILED_INSUFFICIENT_STORAGE.
    private static func isFull(_ reason: String) -> Bool { reason.contains("No space left") || reason.contains("INSUFFICIENT_STORAGE") || reason.contains("ENOSPC") }

    // MARK: - Files

    private static func of(_ failure: FileTransferFailure) -> Advice {
        switch failure {
        case .cannotRead: Advice(words("This Mac could not read it."), words("Check that it still exists and that you may open it."))
        case .noSpace: Advice(words("The phone has too little free space."), words("Delete something on the phone and drop it again. Mirror goes on where it stopped."))
        case .nothingArrived: Advice(words("Nothing of it arrived on the phone."), dropAgain)
        case .notSaved: Advice(words("The phone could not save it in Download."), words("Check the free space on the phone and drop it again."))
        }
    }

    private static func of(_ failure: PhoneFetchFailure) -> Advice {
        switch failure {
        case .refused: Advice(words("The phone could not send it."), words("Check on the phone that the file still exists, then try again."))
        case .damaged: Advice(words("It did not arrive whole, so Mirror deleted it."), words("Try again."))
        case .cannotWrite: Advice(words("This Mac could not save it."), words("Check the free space and that you may write in the folder."))
        }
    }

    private static func of(_ error: AdbSyncError) -> Advice {
        if case .localFile = error { return of(FileTransferFailure.cannotRead("")) }
        return Advice(words("The connection to the phone broke."), dropAgain)
    }

    private static func of(_ error: NearbyError) -> Advice {
        switch error {
        case .canceled(.userRejected): Advice(words("You declined it."), words("Send it again to accept it."))
        case .canceled(.userCanceled): Advice(words("It was stopped on the other device."), words("Send it again."))
        case .canceled(.notEnoughSpace): macIsFull
        case .canceled(.unsupportedType): Advice(words("Mirror cannot take this kind of file."), words("Send it as a zip file."))
        case .canceled(.timedOut): Advice(words("Nobody answered in time."), words("Send it again."))
        case .inputOutput: Advice(words("This Mac could not save it."), words("Check the free space, then send it again."))
        case .protocolError, .requiredFieldMissing, .ukey2:
            Advice(words("The connection to the other device broke."), words("Keep it close to this Mac and send it again."))
        }
    }
}

extension Advice {
    /// For Finder and for alerts, which read the two parts by themselves.
    var error: NSError {
        NSError(domain: "dev.mirror.mac", code: 1, userInfo: [NSLocalizedDescriptionKey: what, NSLocalizedRecoverySuggestionErrorKey: toDo])
    }
}

extension CompanionSetup.Outcome {
    /// For the user, after "Use Wi-Fi on This Network".
    var advice: String {
        switch self {
        case .approved(let network): words("Mirror now also works without the cable in \(network).")
        case .notInstalled: words("Mirror's app is not on the phone yet. Pair the phone with the cable first, then try again.")
        case .notApproved(let reason):
            reason.contains("not on Wi-Fi") ? words("The phone is not in a Wi-Fi. Join one on the phone and try again.")
                : reason.contains("location") ? words("The phone hides the name of its Wi-Fi. Turn Location on in the phone's quick settings and try again.")
                : words("The phone did not allow it. Unplug the cable, connect it again and try once more.")
        case .failed: words("The phone did not answer. Unlock it, connect the cable again and try once more.")
        }
    }
}
