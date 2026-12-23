//
//  ReceivedItem.swift
//  Added by Mirror; not part of NearDrop.
//

import Foundation

/// Checks on what a Quick Share sender controls: file names and links.
enum ReceivedItem {
	/// The name to save a received file under, or nil to refuse it. Only the part after the last
	/// slash counts, so `../x` cannot leave the folder. Names that start with a dot are refused,
	/// since programs read hidden files as settings.
	static func fileName(_ sent: String) -> String? {
		let name = sent.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? ""
		guard !name.isEmpty, !name.hasPrefix(".") else { return nil }
		guard !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
		return name
	}

	/// A path in `folder` that no file has: `a.txt`, then `a (1).txt`. `taken` holds lowercased
	/// paths promised to other files of the same transfer, which are not on disk yet.
	static func destination(for name: String, in folder: URL, taken: Set<String>) -> URL {
		let ext = (name as NSString).pathExtension
		let base = (name as NSString).deletingPathExtension
		var candidate = folder.appendingPathComponent(name)
		var counter = 1
		while taken.contains(candidate.path.lowercased()) || FileManager.default.fileExists(atPath: candidate.path) {
			candidate = folder.appendingPathComponent("\(base) (\(counter))" + (ext.isEmpty ? "" : ".\(ext)"))
			counter += 1
		}
		return candidate
	}

	/// The web address in a link payload, or nil. Other schemes start other programs, so only
	/// `http` and `https` count, and only after the user accepted the transfer.
	static func link(from payload: Data, accepted: Bool) -> URL? {
		guard accepted, let text = String(data: payload, encoding: .utf8),
			let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
			let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
			let host = url.host, !host.isEmpty else { return nil }
		return url
	}
}
