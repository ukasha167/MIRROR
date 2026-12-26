import Foundation

/// Why a file or a folder did not get to the phone, apart from what `LinkFailure` tells.
public enum FileTransferFailure: Error, Equatable, Sendable {
    /// The name on the Mac.
    case cannotRead(String)
    /// The words are the phone's.
    case noSpace(String)
    /// Not one file of the item arrived. The reason belongs to the first one.
    case nothingArrived(String)
    /// The phone has the files and could not put the item in place.
    case notSaved(String)
}

extension FileTransferFailure: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .cannotRead(let name): "This Mac could not read \(name)."
        case .noSpace: "The phone has too little free space."
        case .nothingArrived(let reason): "The phone took nothing of it. \(reason)"
        case .notSaved(let reason): "The phone could not save it in Download. \(reason)"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .cannotRead: "Check that it still exists and that you may open it."
        case .noSpace: "Delete something on the phone and drop it again. Mirror goes on where it stopped."
        case .nothingArrived, .notSaved: "Drop it again."
        }
    }
}
