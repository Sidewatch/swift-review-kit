//
//  ReviewSeverity.swift
//  ReviewKit
//
//  How strongly a single review note wants the terminal agent to act on it.
//
//  Created by David Sherlock on 7/9/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import Foundation

/// How strongly a ``ReviewComment`` wants the terminal agent to act on it.
///
/// The raw value names it; the markdown sent to the agent carries no severity (``ReviewDraft/markdown()``).
public enum ReviewSeverity: String, CaseIterable, Codable, Sendable {

    /// A blocking problem the agent should fix.
    case mustFix = "must-fix"

    /// A non-blocking improvement worth considering.
    case suggestion = "suggestion"

    /// An open question for the agent to answer.
    case question = "question"
}
