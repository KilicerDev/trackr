// Reparent/reorder one of my quick notes. POST { parentId: string | null, orderedIds: string[] }
// (orderedIds = the siblings under parentId in their final order, including this note).
import { isTrackrTeam } from '$lib/server/permissions';
import { moveNote } from '$lib/server/notes';
import { m } from '$lib/paraglide/messages';
import { apiError, json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const POST: RequestHandler = async ({ locals, params, request }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, m.notes_err_restricted());
	const body = await readJson<{ parentId?: string | null; orderedIds?: unknown }>(request);
	const orderedIds = Array.isArray(body.orderedIds)
		? body.orderedIds.filter((x): x is string => typeof x === 'string')
		: [params.id];
	try {
		await moveNote({
			id: params.id,
			parentId: typeof body.parentId === 'string' && body.parentId ? body.parentId : null,
			orderedIds,
			ownerId: user.id
		});
	} catch (e) {
		apiError(400, e instanceof Error ? e.message : 'Could not move the note.');
	}
	return json({ ok: true });
};
