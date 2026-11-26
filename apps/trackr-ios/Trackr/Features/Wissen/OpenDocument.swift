//
//  One open document: its metadata from /api/v1 (title, role, meeting
//  fields) and its body, live over /collab. The body arrives as a
//  DocumentNode; edits (ticking a checkbox) go back through the same
//  CollabSession, so the web sees them as they happen.
//
//  The stored read model (bodyHtml) is parsed and shown the moment the
//  metadata arrives, so there's no wait; if the live connection can't be
//  made it stays, read-only.
//

import SwiftUI
import TrackrKit

@Observable @MainActor
final class OpenDocument {
    enum Status: Equatable {
        case loading
        case live
        case reconnecting
        /// No live connection — showing the last saved read model.
        case offline(String)
        case failed(String)
    }

    let ref: DocumentRef
    private(set) var status: Status = .loading
    private(set) var note: API.NoteDocument?
    private(set) var page: API.WikiPage?
    private(set) var document: DocumentNode?
    private(set) var readOnly = true

    private var session: CollabSession?
    private var listener: Task<Void, Never>?

    init(ref: DocumentRef) {
        self.ref = ref
    }

    var title: String { note?.title ?? page?.title ?? "" }
    var bodyHtml: String { note?.bodyHtml ?? page?.bodyHtml ?? "" }
    var updatedAt: String? { note?.updatedAt ?? page?.updatedAt }
    var blocks: [DocumentBlock] { document?.blocks ?? [] }
    var canEdit: Bool { !readOnly && status == .live }

    // MARK: Lifecycle

    func open(in workspace: Workspace) async {
        do {
            let documentID: String?
            switch ref {
            case .note(let id):
                let note = try await workspace.client.noteDocument(id: id)
                self.note = note
                documentID = note.documentId
            case .wiki(let id):
                let page = try await workspace.client.wikiPage(id: id)
                self.page = page
                documentID = page.documentId
            }
            // Draw the stored read model at once; the live document replaces
            // it (identically, unless someone changed it since) when it syncs.
            if document == nil {
                let stored = DocumentHTML.parse(bodyHtml)
                if !(stored.content ?? []).isEmpty { document = stored }
            }
            guard let documentID else {
                status = .offline("Kein Dokument")
                return
            }
            try await connect(workspace: workspace, documentID: documentID)
        } catch where error.isCancellation {
        } catch {
            if note == nil && page == nil {
                status = .failed(error.localizedDescription)
            } else {
                status = .offline(error.localizedDescription)
            }
        }
    }

    private func connect(workspace: Workspace, documentID: String) async throws {
        let session = try workspace.collabSession(documentID: documentID)
        self.session = session
        let events = try await session.start()
        listener = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                self.handle(event)
            }
        }
    }

    private func handle(_ event: CollabSession.Event) {
        switch event {
        case .synced(let doc, let readOnly):
            self.readOnly = readOnly || note?.role == .read
            animate(Motion.fade) {
                document = doc
                status = .live
            }
        case .changed(let doc):
            animate(Motion.fade) { document = doc }
        case .disconnected:
            if document != nil { status = .reconnecting }
        case .failed(let reason):
            status = .offline(reason)
        }
    }

    func close() {
        listener?.cancel()
        listener = nil
        if let session {
            Task { await session.stop() }
        }
        session = nil
    }

    // MARK: Edits

    /// Tick or untick the task a block belongs to. Shows at once; the
    /// server's echo confirms it.
    func toggleTask(_ block: DocumentBlock) async throws {
        guard canEdit, let session, let document else { return }
        let toggled = document.togglingTask(forBlockAt: block.path)
        guard toggled != document else { return }
        self.document = toggled
        do {
            try await session.write(toggled)
        } catch {
            self.document = document
            throw error
        }
    }

    /// Keep the header in step after a rename or date change.
    func renamed(to title: String) {
        note = note?.with(title: title)
        page = page?.with(title: title)
    }

    func moved(toDay day: String) {
        note = note?.with(meetingDate: day)
    }
}
