// "Ins Wiki übernehmen": turn one of my quick notes (with its sub-notes) into
// wiki pages. POST { parentId: <wiki folder id> | null } → { pageId, folderId, moved }
// See $lib/server/note-publish for what moves and how.
import { isTrackrTeam } from '$lib/server/permissions';
import { publishNoteToWiki, PublishError } from '$lib/server/note-publish';
import { m } from '$lib/paraglide/messages';
import { apiError, json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const POST: RequestHandler = async ({ locals, params, request }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, m.notes_err_restricted());
	const body = await readJson<{ parentId?: string | null }>(request);
	try {
		const result = await publishNoteToWiki({
			noteId: params.id,
			actorId: user.id,
			parentId: typeof body.parentId === 'string' && body.parentId ? body.parentId : null
		});
		return json(result);
	} catch (e) {
		if (e instanceof PublishError) apiError(e.status, e.message);
		throw e;
	}
};
