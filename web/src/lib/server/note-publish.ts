// "Ins Wiki übernehmen": a quick note grows up into a wiki page.
//
// The note's collaborative document is NOT copied — the new wiki page points at
// the same `document` row, so content, history and embedded files stay intact
// and nothing is re-seeded. Attachments are re-homed (same ids, so the
// /api/attachments/<id> URLs inside the document keep working).
//
// The wiki only lets folders hold children, so a note with sub-notes becomes a
// folder of the same name holding the note's own page first, then its
// sub-notes (recursively, same shape). Visibility changes from "owner + share
// grants" to "the whole internal team" — callers must make that explicit in UI.
import { and, asc, eq, isNull, sql } from 'drizzle-orm';
import { randomUUID } from 'node:crypto';
import { db } from '$lib/server/db';
import { attachment, document, note, wikiPage } from '$lib/server/db/app.schema';
import { recordAudit } from '$lib/server/audit';
import { getRunningHocuspocus } from '$lib/server/collab/hocuspocus';

export class PublishError extends Error {
	constructor(
		message: string,
		readonly status: 400 | 403 | 404
	) {
		super(message);
	}
}

type NoteRow = {
	id: string;
	parentId: string | null;
	title: string;
	icon: string;
	documentId: string | null;
	sortOrder: number;
};

export type PublishResult = {
	/** The wiki page holding the note's own content. */
	pageId: string;
	/** Set when sub-notes made it a folder. */
	folderId: string | null;
	/** Number of notes moved (the note plus its sub-notes). */
	moved: number;
};

export async function publishNoteToWiki(input: {
	noteId: string;
	actorId: string;
	/** Target wiki folder, or null for the top level. */
	parentId: string | null;
}): Promise<PublishResult> {
	const [root] = await db.select().from(note).where(eq(note.id, input.noteId)).limit(1);
	if (!root) throw new PublishError('Note not found.', 404);
	if (root.kind !== 'quick') throw new PublishError('Only quick notes can move to the wiki.', 400);
	if (root.ownerId !== input.actorId)
		throw new PublishError('Only the owner can move a note to the wiki.', 403);

	if (input.parentId) {
		const [parent] = await db
			.select({ isFolder: wikiPage.isFolder })
			.from(wikiPage)
			.where(eq(wikiPage.id, input.parentId))
			.limit(1);
		if (!parent) throw new PublishError('Target folder not found.', 400);
		if (!parent.isFolder) throw new PublishError('Only folders can contain pages.', 400);
	}

	// The owner's notes, to walk the subtree in sidebar order.
	const mine: NoteRow[] = await db
		.select({
			id: note.id,
			parentId: note.parentId,
			title: note.title,
			icon: note.icon,
			documentId: note.documentId,
			sortOrder: note.sortOrder
		})
		.from(note)
		.where(and(eq(note.kind, 'quick'), eq(note.ownerId, input.actorId)))
		.orderBy(asc(note.sortOrder), asc(note.createdAt));
	const childrenOf = (id: string) => mine.filter((n) => n.parentId === id);

	const documentIds: string[] = [];
	let moved = 0;
	let result: PublishResult | null = null;

	await db.transaction(async (tx) => {
		const [{ max }] = await tx
			.select({ max: sql<number>`coalesce(max(${wikiPage.sortOrder}), -1)` })
			.from(wikiPage)
			.where(input.parentId ? eq(wikiPage.parentId, input.parentId) : isNull(wikiPage.parentId));

		const insertPage = async (n: NoteRow, parentId: string | null, sortOrder: number) => {
			let documentId = n.documentId;
			let body = '';
			if (documentId) {
				const [doc] = await tx
					.select({ bodyHtml: document.bodyHtml })
					.from(document)
					.where(eq(document.id, documentId))
					.limit(1);
				body = doc?.bodyHtml ?? '';
			} else {
				documentId = randomUUID();
				await tx.insert(document).values({ id: documentId, bodyHtml: '' });
			}
			const id = randomUUID();
			await tx.insert(wikiPage).values({
				id,
				parentId,
				title: n.title.trim() || 'Untitled',
				icon: n.icon === 'file' ? 'book' : n.icon,
				isFolder: false,
				body,
				documentId,
				authorId: input.actorId,
				updatedById: input.actorId,
				sortOrder
			});
			await tx
				.update(attachment)
				.set({ entityType: 'wiki_page', entityId: id })
				.where(and(eq(attachment.entityType, 'note'), eq(attachment.entityId, n.id)));
			documentIds.push(documentId);
			moved++;
			return id;
		};

		const publish = async (
			n: NoteRow,
			parentId: string | null,
			sortOrder: number
		): Promise<{ pageId: string; folderId: string | null }> => {
			const children = childrenOf(n.id);
			if (children.length === 0)
				return { pageId: await insertPage(n, parentId, sortOrder), folderId: null };

			const folderId = randomUUID();
			await tx.insert(wikiPage).values({
				id: folderId,
				parentId,
				title: n.title.trim() || 'Untitled',
				icon: 'folder',
				isFolder: true,
				authorId: input.actorId,
				updatedById: input.actorId,
				sortOrder
			});
			const pageId = await insertPage(n, folderId, 0);
			for (const [i, child] of children.entries()) await publish(child, folderId, i + 1);
			return { pageId, folderId };
		};

		const placed = await publish(root, input.parentId, max + 1);
		// Sub-notes cascade via parent_id; their documents now belong to wiki
		// pages, so this must not go through deleteNote (which drops documents).
		await tx.delete(note).where(eq(note.id, root.id));
		result = { ...placed, moved };
	});

	// Editors that have the note open authenticated it as a note; make them
	// reconnect so access and store hooks resolve the wiki page from now on.
	const hocuspocus = getRunningHocuspocus();
	if (hocuspocus) for (const id of documentIds) hocuspocus.closeConnections(id);

	const published = result!;
	void recordAudit({
		type: 'note.publish',
		actorId: input.actorId,
		targetType: 'wiki_page',
		targetId: published.pageId,
		targetLabel: root.title,
		meta: { noteId: root.id, folderId: published.folderId, moved: published.moved }
	});
	return published;
}
