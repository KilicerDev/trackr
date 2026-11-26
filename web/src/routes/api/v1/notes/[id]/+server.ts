// A note for the app. Access via resolveNoteRole — the same owner/share/meeting
// inheritance the web and the collab websocket use. The body itself is edited
// over /collab (documentId); this route carries the metadata.
//   GET    note + read model + documentId + the caller's role
//   PATCH  { title?, icon?, pinned?, meetingDate?, projectId?, taskId? }
//   DELETE owner only; sub-notes, document and attachments go with it
import { isTrackrTeam } from '$lib/server/permissions';
import { loadBodyHtml } from '$lib/server/collab/derive';
import {
	deleteNote,
	ensureDocumentForNote,
	getNote,
	resolveNoteRole,
	setPinned,
	updateNote,
	type UpdateNoteInput
} from '$lib/server/notes';
import { m } from '$lib/paraglide/messages';
import { apiError, json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals, params }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, m.notes_err_restricted());

	const note = await getNote(params.id);
	if (!note) apiError(404, m.notes_err_not_found());
	const role = await resolveNoteRole(note, user.id, locals.memberships!);
	if (!role) apiError(403, m.notes_err_no_access());

	// loadBodyHtml re-derives an empty read model from the Yjs state — the
	// store-time derivation is best-effort and has failed in prod, leaving
	// notes whose content only exists in the ydoc binary.
	const bodyHtml = note.documentId ? await loadBodyHtml(note.documentId) : '';
	// The native editor connects to this over /collab; created on demand like
	// the web note page does.
	const documentId = note.documentId ?? (await ensureDocumentForNote(note.id));

	return json({
		note: {
			id: note.id,
			kind: note.kind,
			title: note.title,
			icon: note.icon,
			pinned: note.pinned,
			bodyHtml,
			documentId,
			role,
			isOwner: note.ownerId === user.id,
			meetingDate: note.meetingDate?.toISOString() ?? null,
			projectId: note.projectId,
			taskId: note.taskId,
			updatedAt: note.updatedAt.toISOString()
		}
	});
};

export const PATCH: RequestHandler = async ({ locals, params, request }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, m.notes_err_restricted());
	const note = await getNote(params.id);
	if (!note) apiError(404, m.notes_err_not_found());
	const role = await resolveNoteRole(note, user.id, locals.memberships!);
	if (role !== 'write') apiError(403, m.notes_err_no_access());

	const body = await readJson<{
		title?: unknown;
		icon?: unknown;
		pinned?: unknown;
		meetingDate?: unknown;
		projectId?: unknown;
		taskId?: unknown;
	}>(request);

	const patch: UpdateNoteInput = {};
	if (body.title !== undefined) {
		if (typeof body.title !== 'string') apiError(400, 'title must be a string.');
		const title = body.title.trim();
		if (title.length > 120) apiError(400, m.notes_err_title_too_long());
		patch.title = title;
	}
	if (body.icon !== undefined) {
		if (typeof body.icon !== 'string' || !body.icon.trim()) apiError(400, 'icon must be a name.');
		patch.icon = body.icon.trim();
	}
	const meetingOnly = ['meetingDate', 'projectId', 'taskId'] as const;
	if (note.kind !== 'meeting' && meetingOnly.some((k) => body[k] !== undefined)) {
		apiError(400, 'Only meeting notes have a date, project and task.');
	}
	if (body.meetingDate !== undefined) {
		const date = typeof body.meetingDate === 'string' ? new Date(body.meetingDate) : null;
		if (!date || isNaN(date.getTime())) apiError(400, 'meetingDate must be a date.');
		patch.meetingDate = date;
	}
	if (body.projectId !== undefined) {
		if (typeof body.projectId !== 'string' || !body.projectId)
			apiError(400, m.notes_err_project_required());
		patch.projectId = body.projectId;
	}
	if (body.taskId !== undefined) {
		if (body.taskId !== null && typeof body.taskId !== 'string')
			apiError(400, 'taskId must be a string or null.');
		patch.taskId = body.taskId || null;
	}

	if (body.pinned !== undefined) {
		if (typeof body.pinned !== 'boolean') apiError(400, 'pinned must be a boolean.');
		// Pinning orders the owner's own sidebar — not something a share grant covers.
		if (note.ownerId !== user.id) apiError(403, m.notes_err_no_access());
		await setPinned(note.id, body.pinned, user.id);
	}
	if (Object.keys(patch).length) await updateNote(note.id, patch, user.id);
	return json({ ok: true });
};

export const DELETE: RequestHandler = async ({ locals, params }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, m.notes_err_restricted());
	const note = await getNote(params.id);
	if (!note) apiError(404, m.notes_err_not_found());
	if (note.ownerId !== user.id) apiError(403, m.notes_err_no_access());
	await deleteNote(note.id, user.id);
	return json({ ok: true });
};
