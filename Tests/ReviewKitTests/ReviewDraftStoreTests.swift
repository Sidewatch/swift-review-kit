//
//  ReviewDraftStoreTests.swift
//  ReviewKit
//
//  Tests for keeping a project's notes across launches, and for the sent notes.
//
//  Created by David Sherlock on 12/12/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import XCTest

@testable import ReviewKit

/// Tests for keeping a project's notes across launches (``ReviewDraft/storeDirectory``), and for the sent notes.
@MainActor
final class ReviewDraftStoreTests: XCTestCase {

    private var store = URL(fileURLWithPath: "/")
    private var project = URL(fileURLWithPath: "/")
    private let fm = FileManager.default

    override func setUpWithError() throws {
        try super.setUpWithError()
        let scratch = fm.temporaryDirectory.appendingPathComponent("review-draft-store-\(UUID().uuidString)", isDirectory: true)
        store = scratch.appendingPathComponent("Notes", isDirectory: true)
        project = scratch.appendingPathComponent("project", isDirectory: true)
        try fm.createDirectory(at: project, withIntermediateDirectories: true)
        try "let a = 1\nlet b = 2\nlet c = 3\n".write(to: project.appendingPathComponent("main.swift"), atomically: true, encoding: .utf8)
        ReviewDraft.storeDirectory = store
        ReviewDraft.forgetDraftsForTesting()
    }

    override func tearDown() {
        ReviewDraft.storeDirectory = nil
        ReviewDraft.forgetDraftsForTesting()
        try? fm.removeItem(at: store.deletingLastPathComponent())
        super.tearDown()
    }

    private var draft: ReviewDraft { ReviewDraft.draft(forProject: project.path) }

    /// As a new launch: every draft forgotten, so the project's is read from its file.
    private func relaunch() -> ReviewDraft {
        ReviewDraft.forgetDraftsForTesting()
        return draft
    }

    private func note(_ line: Int, _ hunk: String?, _ text: String) -> ReviewComment {
        ReviewComment(file: "main.swift", line: line, endLine: nil, hunk: hunk, severity: .suggestion, note: text)
    }

    func testQueuedNotesComeBackAfterALaunch() {
        let first = note(2, "let b = 2", "rename b")
        let second = note(3, nil, "why three?")
        draft.add(first)
        draft.add(second)
        let back = relaunch()
        XCTAssertFalse(back === ReviewDraft.shared)
        XCTAssertEqual(back.comments, [first, second])
    }

    func testANotesTimeIsKeptThroughALaunchAMoveAndAnEdit() throws {
        let written = Date(timeIntervalSince1970: 1_780_000_000.7)
        let kept = Date(timeIntervalSince1970: 1_780_000_000)
        let a = ReviewComment(
            file: "main.swift", line: 2, endLine: nil, hunk: "let b = 2", severity: .suggestion, note: "rename b", createdAt: written)
        draft.add(a)
        XCTAssertEqual(relaunch().comments.map(\.createdAt), [kept], "through a launch, to the second")
        draft.remapLines(inFile: "main.swift", editLine: 1, spanEndLine: 1, lineDelta: 4)
        XCTAssertEqual(draft.comments.map(\.line), [6])
        XCTAssertEqual(draft.comments.map(\.createdAt), [kept], "through an edit above it")
        draft.reanchor(readingFrom: project)
        XCTAssertEqual(draft.comments.map(\.line), [2])
        XCTAssertEqual(draft.comments.map(\.createdAt), [kept], "through a move on disk")
        draft.edit(a.id, note: "rename it")
        XCTAssertEqual(draft.comments.map(\.createdAt), [kept], "through a change to its words")
        XCTAssertNotNil(note(1, nil, "now").createdAt, "a new note is written now")
    }

    /// Notes kept before they had a time are still read, with none.
    func testANoteKeptWithoutATimeIsStillRead() throws {
        draft.add(note(2, "let b = 2", "rename b"))
        let file = try XCTUnwrap(fm.contentsOfDirectory(at: store, includingPropertiesForKeys: nil).first)
        var record = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var notes = try XCTUnwrap(record["notes"] as? [[String: Any]])
        XCTAssertNotNil(notes[0].removeValue(forKey: "createdAt"))
        record["notes"] = notes
        try JSONSerialization.data(withJSONObject: record).write(to: file)
        XCTAssertEqual(relaunch().comments.map(\.note), ["rename b"])
        XCTAssertEqual(draft.comments.map(\.createdAt), [nil])
    }

    func testANoteFollowsItsLineMovedWhileClosedOrIsOutdated() throws {
        draft.add(note(2, "let b = 2", "rename b"))
        draft.add(note(3, "let c = 3", "drop c"))
        try "// header\n// more\nlet a = 1\nlet b = 2\nlet d = 4\n".write(
            to: project.appendingPathComponent("main.swift"), atomically: true, encoding: .utf8)
        let draft = relaunch()
        XCTAssertEqual(draft.comments.map(\.line), [2, 3], "read back as kept")
        draft.reanchor(readingFrom: project)
        let back = draft.comments
        XCTAssertEqual(back.map(\.line), [4, 3])
        XCTAssertEqual(back.map(\.isOutdated), [false, true])
    }

    func testANoteOnAFileThatIsGoneIsOutdated() throws {
        draft.add(note(1, "let a = 1", "keep"))
        try fm.removeItem(at: project.appendingPathComponent("main.swift"))
        let draft = relaunch()
        draft.reanchor(readingFrom: project)
        XCTAssertEqual(draft.comments.map(\.isOutdated), [true])
    }

    func testProjectsKeepTheirOwnFilesAndTheSharedDraftIsNotKept() throws {
        draft.add(note(1, nil, "here"))
        ReviewDraft.draft(forProject: "/elsewhere/other").add(note(1, nil, "there"))
        ReviewDraft.shared.add(note(1, nil, "nowhere"))
        defer { ReviewDraft.shared.clear() }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: store.path).count, 2)
        XCTAssertEqual(relaunch().comments.map(\.note), ["here"])
        XCTAssertEqual(ReviewDraft.draft(forProject: "/elsewhere/other").comments.map(\.note), ["there"])
        XCTAssertNotEqual(ReviewDraftFile.name(forProject: "/a"), ReviewDraftFile.name(forProject: "/b"))
        XCTAssertFalse(ReviewDraftFile.name(forProject: "/Users/somebody/project").contains("somebody"))
    }

    func testAnEmptiedDraftLeavesNoFile() throws {
        draft.add(note(1, nil, "x"))
        draft.clear()
        XCTAssertEqual((try? fm.contentsOfDirectory(atPath: store.path)) ?? [], [])
    }

    func testSendingMovesTheChosenNotesToSentWithWhereAndWhen() {
        let a = note(1, "let a = 1", "a")
        let b = note(2, "let b = 2", "b")
        var gone = note(3, "let c = 3", "c")
        gone.isOutdated = true
        [a, b, gone].forEach(draft.add)
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let moved = draft.markSent(ids: [a.id, gone.id], target: "zsh", at: when)
        XCTAssertEqual(moved.map(\.comment.id), [a.id])
        XCTAssertEqual(draft.comments.map(\.id), [b.id, gone.id])
        XCTAssertEqual(draft.sent, [ReviewSentNote(comment: a, target: "zsh", sentAt: when)])
        XCTAssertEqual(draft.sentMarkdown(ids: [a.id]), "## Notes\n\n### main.swift\n- L1: a\n\n  ```\n  let a = 1\n  ```")
        draft.markSent(ids: [b.id], target: "claude", at: when.addingTimeInterval(60))
        XCTAssertEqual(draft.sent.map(\.target), ["claude", "zsh"], "newest first")
        XCTAssertEqual(relaunch().sent.map(\.comment.id), [b.id, a.id], "the sent notes are kept too")
    }

    func testUndoPutsASendBackAndClearForgetsTheSentOnly() {
        let a = note(1, nil, "a")
        let b = note(2, nil, "b")
        let c = note(3, nil, "c")
        [a, b, c].forEach(draft.add)
        draft.markSent(ids: [a.id, b.id], target: "zsh")
        draft.undoSend(ids: [a.id, b.id])
        XCTAssertEqual(draft.comments.map(\.id), [c.id, a.id, b.id])
        XCTAssertEqual(draft.sent, [])
        draft.markSent(ids: [c.id], target: "zsh")
        draft.clearSentHistory()
        XCTAssertEqual(draft.sent, [])
        XCTAssertEqual(draft.comments.map(\.id), [a.id, b.id])
    }

    func testTheSentListIsCapped() {
        for i in 0..<(ReviewDraft.sentLimit + 5) {
            let n = note(1, nil, "n\(i)")
            draft.add(n)
            draft.markSent(ids: [n.id], target: "zsh")
        }
        XCTAssertEqual(draft.sent.count, ReviewDraft.sentLimit)
        XCTAssertEqual(draft.sent.first?.comment.note, "n\(ReviewDraft.sentLimit + 4)")
    }
}
