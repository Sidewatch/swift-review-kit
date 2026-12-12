//
//  ReviewDraftFile.swift
//  ReviewKit
//
//  Where a project's notes are kept, and reading and writing them.
//
//  Created by David Sherlock on 12/12/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import CryptoKit
import Foundation

/// Where a project's notes are kept and how they are read and written: one JSON file per project folder, named
/// by a digest of its path, so two projects never share a file and no path is spelled out in a file name.
enum ReviewDraftFile {
    /// The format written; a file of another version is left unread.
    static let version = 1

    /// The file name for the project at `path`: the first 16 bytes of the SHA-256 of its path, in hex.
    static func name(forProject path: String) -> String {
        SHA256.hash(data: Data(path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() + ".json"
    }

    /// The record in `url`, or nil when there is none or it cannot be read as this version.
    static func read(_ url: URL) -> ReviewDraftRecord? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let record = try? decoder.decode(ReviewDraftRecord.self, from: data), record.version == version else { return nil }
        return record
    }

    /// Writes `record` to `url`, the folder made first; an empty record removes the file.
    static func write(_ record: ReviewDraftRecord, to url: URL) {
        let fm = FileManager.default
        guard !record.notes.isEmpty || !record.sent.isEmpty else {
            try? fm.removeItem(at: url)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(record) else { return }
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
