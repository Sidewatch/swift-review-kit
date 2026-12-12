//
//  ReviewSentNote.swift
//  ReviewKit
//
//  A note that was sent: what it said, where it went and when.
//
//  Created by David Sherlock on 12/12/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import Foundation

/// A note that was sent, kept so the person can see where it went, send it again or take the send back.
public struct ReviewSentNote: Codable, Equatable, Sendable {
    /// The note as it was when it was sent.
    public let comment: ReviewComment
    /// Where it was sent: the terminal's name as the person saw it ("zsh", "claude").
    public let target: String
    /// When it was sent.
    public let sentAt: Date

    /// Creates the record of one sent note.
    public init(comment: ReviewComment, target: String, sentAt: Date) {
        self.comment = comment
        self.target = target
        self.sentAt = sentAt
    }
}
