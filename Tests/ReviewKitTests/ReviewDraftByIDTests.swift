//
//  ReviewDraftByIDTests.swift
//  ReviewKit
//
//  Tests for the draft's work on one note or a chosen few by id: edit, remove, send and clear.
//
//  Created by David Sherlock on 12/12/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import XCTest

@testable import ReviewKit

/// Tests for the draft's work on one note or a chosen few by id: edit, remove, send and clear.
@MainActor
final class ReviewDraftByIDTests: XCTestCase {

    private var draft: ReviewDraft { ReviewDraft.draft(forProject: "/tmp/review-draft-by-id") }

    override func setUp() {
        super.setUp()
        draft.onChange = nil
        draft.clear()
    }

    override func tearDown() {
        draft.onChange = nil
        draft.clear()
        super.tearDown()
    }

    private func note(_ file: String, _ line: Int, _ text: String, hunk: String? = nil) -> ReviewComment {
        ReviewComment(file: file, line: line, endLine: nil, hunk: hunk, severity: .suggestion, note: text)
    }

    func testEditChangesOnlyThatNotesTextAndKeepsItsPlace() {
        let a = note("a.swift", 3, "one", hunk: "let x = 1"), b = note("a.swift", 9, "two")
        draft.add(a); draft.add(b)
        var fired = 0
        draft.onChange = { fired += 1 }
        draft.edit(a.id, note: "one, rewritten")
        XCTAssertEqual(draft.comments.map(\.note), ["one, rewritten", "two"])
        XCTAssertEqual(draft.comment(a.id)?.line, 3)
        XCTAssertEqual(draft.comment(a.id)?.hunk, "let x = 1")
        XCTAssertEqual(fired, 1)
    }

    func testEditToTheSameTextOrOfAGoneNoteChangesNothing() {
        let a = note("a.swift", 3, "one")
        draft.add(a)
        var fired = 0
        draft.onChange = { fired += 1 }
        draft.edit(a.id, note: "one")
        draft.edit(UUID(), note: "nobody")
        XCTAssertEqual(draft.comments.map(\.note), ["one"])
        XCTAssertEqual(fired, 0)
    }

    func testRemovingSeveralTakesThoseAndSaysSoOnce() {
        let notes = (1...4).map { note("a.swift", $0, "n\($0)") }
        notes.forEach(draft.add)
        var fired = 0
        draft.onChange = { fired += 1 }
        draft.remove(ids: [notes[0].id, notes[2].id, UUID()])
        XCTAssertEqual(draft.comments.map(\.note), ["n2", "n4"])
        XCTAssertEqual(fired, 1)
        draft.remove(ids: [UUID()])
        XCTAssertEqual(fired, 1, "nothing removed, nothing said")
    }

    func testASendCarriesTheSelectionOrEverythingWithNone() {
        let a = note("a.swift", 1, "a"), b = note("a.swift", 2, "b")
        var old = note("a.swift", 3, "old")
        old.isOutdated = true
        [a, b, old].forEach(draft.add)
        XCTAssertEqual(draft.idsToSend(selected: []), [a.id, b.id], "nothing selected sends every one that can go")
        XCTAssertEqual(draft.idsToSend(selected: [b.id]), [b.id])
        XCTAssertEqual(draft.idsToSend(selected: [b.id, old.id, UUID()]), [b.id])
        XCTAssertEqual(draft.idsToSend(selected: [old.id]), [], "an outdated one alone never sends the rest")
    }

    func testRemoveByIDTakesOnlyThatNote() {
        let a = note("a.swift", 1, "one"), b = note("a.swift", 2, "two"), c = note("b.swift", 1, "three")
        draft.add(a); draft.add(b); draft.add(c)
        draft.remove(id: b.id)
        XCTAssertEqual(draft.comments.map(\.note), ["one", "three"])
        var fired = 0
        draft.onChange = { fired += 1 }
        draft.remove(id: b.id)
        XCTAssertEqual(fired, 0, "a note already gone is not removed twice")
    }

    func testANoteKeepsItsIDWhenItMovesWithAnEditOrItsCode() {
        let a = note("a.swift", 5, "one", hunk: "let y = 2")
        draft.add(a)
        draft.remapLines(inFile: "a.swift", editLine: 1, spanEndLine: 1, lineDelta: 3)
        XCTAssertEqual(draft.comments.first?.id, a.id)
        XCTAssertEqual(draft.comments.first?.line, 8)
        draft.reanchor(inFile: "a.swift", lines: ["", "let y = 2"])
        XCTAssertEqual(draft.comments.first?.id, a.id)
        XCTAssertEqual(draft.comments.first?.line, 2)
        draft.reanchor(inFile: "a.swift", lines: ["gone"])
        XCTAssertEqual(draft.comments.first?.id, a.id)
        XCTAssertEqual(draft.comments.first?.isOutdated, true)
    }

    func testMarkdownOfChosenIDsCarriesOnlyThoseNotes() {
        let a = note("a.swift", 1, "alpha"), b = note("a.swift", 2, "beta"), c = note("b.swift", 4, "gamma")
        draft.add(a); draft.add(b); draft.add(c)
        let md = draft.markdown(ids: [a.id, c.id])
        XCTAssertTrue(md.contains("alpha") && md.contains("gamma"))
        XCTAssertFalse(md.contains("beta"))
        XCTAssertTrue(md.hasPrefix("## Notes"))
        XCTAssertEqual(draft.markdown(ids: []), "")
        XCTAssertEqual(draft.markdown(ids: [a.id, b.id, c.id]), draft.markdown())
    }

    func testMarkdownOfChosenIDsLeavesAnOutdatedNoteOut() {
        let a = note("a.swift", 1, "alpha", hunk: "old code")
        draft.add(a)
        draft.reanchor(inFile: "a.swift", lines: ["new code"])
        XCTAssertEqual(draft.markdown(ids: [a.id]), "")
    }

    func testClearSentByIDKeepsTheNotesLeftOutAndTheOutdatedOnes() {
        let a = note("a.swift", 1, "alpha"), b = note("a.swift", 2, "beta"), old = note("b.swift", 1, "old", hunk: "x")
        draft.add(a); draft.add(b); draft.add(old)
        draft.reanchor(inFile: "b.swift", lines: ["y"])
        var fired = 0
        draft.onChange = { fired += 1 }
        draft.clearSent(ids: [a.id, old.id])
        XCTAssertEqual(draft.comments.map(\.note), ["beta", "old"])
        XCTAssertEqual(fired, 1)
        draft.clearSent(ids: [old.id])
        XCTAssertEqual(fired, 1, "an outdated note is never sent, so nothing was cleared")
    }

    /// A send is the instruction, the message and the chosen notes, in that order; nothing without a note.
    func testASendIsTheInstructionThenTheMessageThenTheChosenNotes() {
        let draft = ReviewDraft.shared
        draft.clear()
        let kept = ReviewComment(file: "a.swift", line: 3, severity: .suggestion, note: "keep me")
        let sent = ReviewComment(file: "a.swift", line: 1, severity: .suggestion, note: "send me")
        draft.add(kept)
        draft.add(sent)
        let text = draft.outgoing(ids: [sent.id], message: "  Please look  ", instruction: "Post these as a review.")
        XCTAssertEqual(text, "Post these as a review.\n\nPlease look\n\n## Notes\n\n### a.swift\n- L1: send me")
        XCTAssertEqual(draft.outgoing(ids: [sent.id], message: " "), "## Notes\n\n### a.swift\n- L1: send me")
        XCTAssertNil(draft.outgoing(ids: [], message: "only words"))
        draft.clear()
    }
}
