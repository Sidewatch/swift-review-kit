//
//  ReviewDraftRecord.swift
//  ReviewKit
//
//  What a project's notes file holds: the queued notes and the sent ones.
//
//  Created by David Sherlock on 12/12/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import Foundation

/// What a project's notes file holds (ReviewDraft/storeDirectory): the queued notes and the sent ones.
struct ReviewDraftRecord: Codable {
    /// The file's format; a file of another version is not read.
    var version: Int
    /// The notes still queued.
    var notes: [ReviewComment]
    /// The notes sent, newest first.
    var sent: [ReviewSentNote]
}
