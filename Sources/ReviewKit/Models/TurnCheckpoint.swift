//
//  TurnCheckpoint.swift
//  ReviewKit
//
//  The snapshot taken when an agent turn began.
//
//  Created by David Sherlock on 9/5/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import Foundation

/// The snapshot taken when an agent turn began.
///
/// One checkpoint marks the *start* of a turn; the turn's diff runs from it to the start of the
/// next turn of the same session, or to the live working tree for the turn still in progress.
/// That means one snapshot per turn rather than a pair, and no closing snapshot to miss if the
/// app isn't watching when a turn ends. An agent working across many repositories is the exception: a repository has a
/// checkpoint only for the turns that changed it, so its next one may be many turns later, and ``end`` closes it.
public struct TurnCheckpoint: Equatable, Sendable {

    /// Stable identifier for the turn — also the last component of its git ref.
    public let id: String

    /// The commit captured when the turn began.
    public let commit: String

    /// When the checkpoint was taken.
    public let capturedAt: Date

    /// The prompt that opened the turn, for labelling it in a picker.
    public let prompt: String

    /// The session the turn belongs to (the agent and its transcript), so two agents working in
    /// one repository never close each other's turns. Empty for a checkpoint recorded before
    /// sessions were kept.
    public let session: String

    /// The commit that closed the turn, where one was taken; nil leaves that to the session's next checkpoint.
    public let end: String?

    /// Creates a checkpoint record.
    ///
    /// - Parameters:
    ///   - id: Stable turn identifier, safe to use in a git ref.
    ///   - commit: The commit captured when the turn began.
    ///   - capturedAt: When the snapshot was taken.
    ///   - prompt: The prompt that opened the turn.
    ///   - session: The agent and transcript the turn belongs to.
    ///   - end: The commit that closed the turn, if one was taken.
    public init(id: String, commit: String, capturedAt: Date, prompt: String, session: String = "", end: String? = nil) {
        self.id = id
        self.commit = commit
        self.capturedAt = capturedAt
        self.prompt = prompt
        self.session = session
        self.end = end
    }
}
