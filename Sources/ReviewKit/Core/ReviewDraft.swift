//
//  ReviewDraft.swift
//  ReviewKit
//
//  A batch of review notes accumulated across files during one review pass, then
//  emitted as a single structured markdown block for a terminal agent to act on.
//
//  Created by David Sherlock on 7/9/26.
//  Copyright © 2026 ArrayPress Limited. MIT licence.
//

import Foundation
import FoundationExtensions

/// A batch of review notes accumulated across files during one review pass, then emitted as
/// a single structured markdown block into the terminal for the agent to act on: the app
/// composes precise feedback, the terminal agent does the editing. Main-actor UI state.
@MainActor
public final class ReviewDraft {

    /// The draft of no project: notes made with no folder open.
    public static let shared = ReviewDraft()

    /// One draft per project, by the project folder's path. Notes name their file relative to their
    /// project, so one queue for every project would count a project's notes in another's window,
    /// mark the other's `README.md`, and send them with its batch.
    private static var byProject: [String: ReviewDraft] = [:]

    /// The folder each project's notes are kept in, one file per project (the host names it, in its Application
    /// Support); nil keeps notes only while the process runs. ``shared`` is never kept.
    public static var storeDirectory: URL?

    /// The draft of the project at `path`; ``shared`` for nil or an empty path. The same draft every time. The first
    /// time a project is asked for, its kept notes are read back (``storeDirectory``) as they were kept; the host then
    /// has them follow the files as they are now with ``reanchor(readingFrom:)`` from the folder their paths are
    /// relative to, which it knows and this does not.
    public static func draft(forProject path: String?) -> ReviewDraft {
        guard let path, !path.isEmpty else { return shared }
        if let existing = byProject[path] { return existing }
        let made = ReviewDraft()
        byProject[path] = made
        if let directory = storeDirectory {
            made.fileURL = directory.appendingPathComponent(ReviewDraftFile.name(forProject: path))
            if let record = made.fileURL.flatMap(ReviewDraftFile.read) {
                made.comments = record.notes
                made.sent = record.sent
            }
        }
        return made
    }

    /// Forgets every project's draft as a new process would, so the next ask reads its file again.
    static func forgetDraftsForTesting() { byProject = [:] }

    /// Where this draft is kept, or nil when it is not.
    private var fileURL: URL?

    /// The notes sent from this draft, newest first, at most ``sentLimit``.
    public private(set) var sent: [ReviewSentNote] = []
    /// How many sent notes are kept.
    public static let sentLimit = 100

    /// Fired with the draft whenever ANY draft changes, after its own ``onChange``: one place for a
    /// host with several windows to hear every project's queue.
    public static var onAnyChange: ((ReviewDraft) -> Void)?

    /// Tells this draft's listener and the listener for every draft.
    private func changed() {
        if let fileURL {
            ReviewDraftFile.write(ReviewDraftRecord(version: ReviewDraftFile.version, notes: comments, sent: sent), to: fileURL)
        }
        onChange?()
        Self.onAnyChange?(self)
    }

    /// The accumulated comments, in the order they were added.
    public private(set) var comments: [ReviewComment] = []

    /// Fired whenever ``comments`` changes, so a UI can refresh.
    public var onChange: (() -> Void)?

    private init() {}

    /// Appends a comment and notifies ``onChange``.
    public func add(_ c: ReviewComment) { comments.append(c); changed() }

    /// Removes the comment at index `i` (a no-op if out of range) and notifies ``onChange``.
    public func remove(at i: Int) { guard comments.indices.contains(i) else { return }; comments.remove(at: i); changed() }

    /// The note with this id, or nil once it was removed or sent.
    public func comment(_ id: UUID) -> ReviewComment? { comments.first { $0.id == id } }

    /// Replaces the text of the note with this id (a no-op when it is gone or the text is the same) and
    /// notifies ``onChange``. Its place, its quoted source and its outdated mark stay as they were.
    public func edit(_ id: UUID, note: String) {
        guard let i = comments.firstIndex(where: { $0.id == id }), comments[i].note != note else { return }
        comments[i].note = note
        changed()
    }

    /// Removes the note with this id (a no-op when it is gone) and notifies ``onChange``.
    public func remove(id: UUID) {
        guard let i = comments.firstIndex(where: { $0.id == id }) else { return }
        comments.remove(at: i)
        changed()
    }

    /// Removes the notes with these ids, notifying ``onChange`` once, and not at all when none was queued.
    public func remove(ids: Set<UUID>) {
        let before = comments.count
        comments.removeAll { ids.contains($0.id) }
        if comments.count != before { changed() }
    }

    /// The notes a send carries with `selected` picked in a list: those of them that can be sent, or, with nothing
    /// picked, every one that can. Only outdated notes picked is a send of nothing, never of the rest.
    public func idsToSend(selected: Set<UUID>) -> Set<UUID> {
        let sendable = Set(sendable.map(\.id))
        return selected.isEmpty ? sendable : sendable.intersection(selected)
    }

    /// Moves every note in `file` to follow a text edit, so a note stays on the code it was
    /// written about after lines are inserted or deleted above it. The rule is
    /// ``ReviewComment/remappingLines(editLine:spanEndLine:lineDelta:)``, the same one the
    /// editor applies to its diff bands (lines 1-based). ``onChange`` fires only when
    /// something moved; notes for other files are untouched.
    public func remapLines(inFile file: String, editLine: Int, spanEndLine: Int, lineDelta: Int) {
        guard lineDelta != 0 else { return }
        var moved = false
        comments = comments.map { c in
            guard c.file == file else { return c }
            let next = c.remappingLines(editLine: editLine, spanEndLine: spanEndLine, lineDelta: lineDelta)
            if next.line != c.line || next.endLine != c.endLine { moved = true }
            return next
        }
        if moved { changed() }
    }

    /// The 1-based lines in `file` that carry at least one note — what a gutter draws a marker
    /// for. Empty when the file has none, which is the common case and costs one pass.
    ///
    /// - Parameter file: The file to look up, keyed exactly as the notes were added.
    /// - Returns: The set of lines holding a note.
    public func noteLines(inFile file: String) -> Set<Int> {
        var lines = Set<Int>()
        for c in comments where c.file == file && !c.isOutdated { lines.insert(c.line) }
        return lines
    }

    /// The file `file` changed on disk and `lines` is what it holds now: every note on it that
    /// quotes its source follows that source to where it stands, or is marked outdated when it is
    /// gone (``ReviewComment/reanchored(in:)``). ``onChange`` fires only when a note moved or its
    /// outdated mark changed.
    public func reanchor(inFile file: String, lines: [String]) {
        var changed = false
        comments = comments.map { c in
            guard c.file == file else { return c }
            let next = c.reanchored(in: lines)
            if next.line != c.line || next.endLine != c.endLine || next.isOutdated != c.isOutdated { changed = true }
            return next
        }
        if changed { self.changed() }
    }

    /// The notes that would be sent: every one that is not outdated.
    public var sendable: [ReviewComment] { comments.filter { !$0.isOutdated } }
    /// How many notes are outdated, and so kept back from a send.
    public var outdatedCount: Int { comments.count - sendable.count }

    /// Removes the notes a send carried (``sendable``) and keeps the outdated ones, which were not
    /// sent, for the person to read or remove.
    public func clearSent() {
        guard comments.contains(where: { !$0.isOutdated }) else { return }
        comments.removeAll { !$0.isOutdated }
        changed()
    }

    /// Removes the notes with these ids that a send of them carried (those not outdated) and keeps the
    /// rest: a note left out of a send, and an outdated one, which a send never carries.
    public func clearSent(ids: Set<UUID>) {
        let before = comments.count
        comments.removeAll { ids.contains($0.id) && !$0.isOutdated }
        if comments.count != before { changed() }
    }

    /// Moves the notes with these ids that can be sent (not outdated) out of the queue into ``sent``, recording
    /// `target` and `date`; returns them. An outdated note and one not named stay queued.
    @discardableResult
    public func markSent(ids: Set<UUID>, target: String, at date: Date = Date()) -> [ReviewSentNote] {
        let going = comments.filter { ids.contains($0.id) && !$0.isOutdated }
        guard !going.isEmpty else { return [] }
        let records = going.map { ReviewSentNote(comment: $0, target: target, sentAt: date) }
        comments.removeAll { ids.contains($0.id) && !$0.isOutdated }
        sent = Array((records + sent).prefix(Self.sentLimit))
        changed()
        return records
    }

    /// Takes a send back: the sent notes with these ids go back into the queue as they were, after the notes
    /// queued now, and leave ``sent``.
    public func undoSend(ids: Set<UUID>) {
        // Oldest send first; the sort is stable, so a batch keeps its order.
        let back = sent.filter { ids.contains($0.comment.id) }.sorted { $0.sentAt < $1.sentAt }.map(\.comment)
        guard !back.isEmpty else { return }
        sent.removeAll { ids.contains($0.comment.id) }
        comments += back
        changed()
    }

    /// What sending the sent notes with these ids again pastes: their block, as ``markdown()`` writes one. Empty
    /// when none of them is in ``sent``.
    public func sentMarkdown(ids: Set<UUID>) -> String { markdown(of: sent.map(\.comment).filter { ids.contains($0.id) }) }

    /// Forgets every sent note and notifies ``onChange``; the queue is untouched.
    public func clearSentHistory() {
        guard !sent.isEmpty else { return }
        sent.removeAll()
        changed()
    }

    /// Every queued note follows its quoted source in its file as it now stands under `root`, or is marked
    /// outdated when the file or the source is gone (``ReviewComment/reanchored(in:)``). ``onChange`` fires only
    /// when something moved or its mark changed.
    public func reanchor(readingFrom root: URL) {
        for file in Set(comments.map(\.file)) {
            let url = file.hasPrefix("/") ? URL(fileURLWithPath: file) : root.appendingPathComponent(file)
            let lines = (try? String(contentsOf: url, encoding: .utf8))?.components(separatedBy: "\n").map {
                $0.hasSuffix("\r") ? String($0.dropLast()) : $0
            }
            reanchor(inFile: file, lines: lines ?? [])
        }
    }

    /// Removes every comment and notifies ``onChange``.
    public func clear() { comments.removeAll(); changed() }

    /// The comments grouped by file, each file's notes sorted by line — the block sent to the agent, under a plain
    /// "Notes" heading. A note is the line (or range) and its words, nothing more: no severity tag, since a note may
    /// be a question, a request or a remark, and a label would tell the agent which.
    ///
    /// A note that carries a ``ReviewComment/hunk`` quotes it as a fenced block indented into
    /// the list item, so the agent sees the exact source the note is about.
    ///
    /// An outdated note is left out: the lines it names and quotes are no longer in the file.
    ///
    /// - Returns: A markdown string, or an empty string when there is nothing to send.
    public func markdown() -> String { markdown(of: sendable) }

    /// The block for only the notes with these ids, as ``markdown()`` writes it: what a send of a chosen
    /// few (or of one note, from its row) carries. An outdated note is left out here too.
    public func markdown(ids: Set<UUID>) -> String { markdown(of: sendable.filter { ids.contains($0.id) }) }

    /// What a send of the notes with these ids pastes: `instruction` first when there is one, then the person's
    /// `message` when it says anything, then the notes (``markdown(ids:)``), a blank line between each. Nil when
    /// none of those notes can be sent (none chosen, or only outdated ones): a message alone is not a send of notes.
    public func outgoing(ids: Set<UUID>, message: String, instruction: String? = nil) -> String? {
        let notes = markdown(ids: ids)
        guard !notes.isEmpty else { return nil }
        let said = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return [instruction, said.isEmpty ? nil : said, notes].compactMap { $0 }.joined(separator: "\n\n")
    }

    private func markdown(of comments: [ReviewComment]) -> String {
        guard !comments.isEmpty else { return "" }
        var byFile: [String: [ReviewComment]] = [:]
        for c in comments { byFile[c.file, default: []].append(c) }
        var out = "## Notes\n\n"
        for file in byFile.keys.sorted() {
            out += "### \(file)\n"
            for c in byFile[file]!.sorted(by: { $0.line < $1.line }) {
                // Indent continuation lines so a multi-line note stays inside its
                // list item instead of escaping into a sibling bullet or file heading.
                let note = c.note.replacingOccurrences(of: "\n", with: "\n  ")
                let span = (c.endLine.map { $0 > c.line } ?? false) ? "L\(c.line)-L\(c.endLine!)" : "L\(c.line)"
                out += "- \(span): \(note)\n"
                if let hunk = c.hunk, !hunk.isEmpty {
                    // Two-space indent (the same one the note's continuation lines use) keeps the
                    // fence inside the list item; the blank line before it is what makes markdown
                    // read it as a code block rather than more paragraph text.
                    let quoted = hunk.components(separatedBy: "\n")
                        .map { $0.isEmpty ? "" : "  " + $0 }
                        .joined(separator: "\n")
                    out += "\n  ```\n\(quoted)\n  ```\n"
                }
            }
            out += "\n"
        }
        return out.trimmed
    }
}
