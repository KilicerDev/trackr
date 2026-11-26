// Create a note from the app (internal team only, like all notes).
//   quick:   { title, body?, parentId? } — `body` is plain text, seeded as
//            paragraphs into the read model (the collab document is built from
//            it on first open — same path as templates/legacy HTML).
//   meeting: { kind: 'meeting', title?, projectId, taskId?, meetingDate?, templateId? }
// → 201 { id, documentId }
import { eq } from 'drizzle-orm';
import { db } from '$lib/server/db';
import { document, note } from '$lib/server/db/app.schema';
import { createNote } from '$lib/server/notes';
import { isTrackrTeam } from '$lib/server/permissions';
import { m } from '$lib/paraglide/messages';
import { apiError, json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

function escapeHtml(s: string): string {
	return s
		.replaceAll('&', '&amp;')
		.replaceAll('<', '&lt;')
		.replaceAll('>', '&gt;')
		.replaceAll('"', '&quot;');
}

export const POST: RequestHandler = async ({ locals, request }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, m.notes_err_restricted());
	const body = await readJson<{
		kind?: string;
		title?: string;
		body?: string;
		parentId?: string | null;
		projectId?: string;
		taskId?: string | null;
		meetingDate?: string;
		templateId?: string | null;
	}>(request);
	const title = typeof body.title === 'string' ? body.title.trim() : '';
	if (title.length > 120) apiError(400, m.notes_err_title_too_long());

	let id: string;
	if (body.kind === 'meeting') {
		if (typeof body.projectId !== 'string' || !body.projectId)
			apiError(400, m.notes_err_project_required());
		const date = body.meetingDate ? new Date(body.meetingDate) : new Date();
		if (isNaN(date.getTime())) apiError(400, 'meetingDate must be a date.');
		id = await createNote({
			kind: 'meeting',
			title,
			ownerId: user.id,
			projectId: body.projectId,
			taskId: typeof body.taskId === 'string' && body.taskId ? body.taskId : null,
			templateId: typeof body.templateId === 'string' && body.templateId ? body.templateId : null,
			meetingDate: date
		});
	} else {
		if (body.kind !== undefined && body.kind !== 'quick')
			apiError(400, 'kind must be quick or meeting.');
		if (!title) apiError(400, 'Title is required.');
		try {
			id = await createNote({
				kind: 'quick',
				title,
				ownerId: user.id,
				parentId: typeof body.parentId === 'string' && body.parentId ? body.parentId : null,
				templateId: typeof body.templateId === 'string' && body.templateId ? body.templateId : null
			});
		} catch {
			apiError(400, m.notes_err_parent_not_found());
		}
	}

	const text = body.kind === 'meeting' ? undefined : body.body?.trim();
	if (text) {
		// Seed the freshly created document with the captured text so it isn't
		// lost before the first desktop edit.
		const [row] = await db
			.select({ documentId: note.documentId })
			.from(note)
			.where(eq(note.id, id))
			.limit(1);
		if (row?.documentId) {
			const html = text
				.split(/\n+/)
				.map((p) => `<p>${escapeHtml(p)}</p>`)
				.join('');
			await db.update(document).set({ bodyHtml: html }).where(eq(document.id, row.documentId));
		}
	}
	const [created] = await db
		.select({ documentId: note.documentId })
		.from(note)
		.where(eq(note.id, id))
		.limit(1);
	return json({ id, documentId: created?.documentId ?? null }, { status: 201 });
};
