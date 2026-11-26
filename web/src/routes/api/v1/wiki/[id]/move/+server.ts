// Reparent/reorder a wiki page or folder. POST { parentId: <folder id> | null, orderedIds: string[] }
// (orderedIds = the siblings under parentId in their final order, including this item).
import { isTrackrTeam } from '$lib/server/permissions';
import { moveWikiPage } from '$lib/server/wiki';
import { apiError, json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const POST: RequestHandler = async ({ locals, params, request }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, 'Wiki is restricted to the internal team.');
	const body = await readJson<{ parentId?: string | null; orderedIds?: unknown }>(request);
	const orderedIds = Array.isArray(body.orderedIds)
		? body.orderedIds.filter((x): x is string => typeof x === 'string')
		: [params.id];
	try {
		await moveWikiPage({
			id: params.id,
			parentId: typeof body.parentId === 'string' && body.parentId ? body.parentId : null,
			orderedIds,
			updatedById: user.id
		});
	} catch (e) {
		apiError(400, e instanceof Error ? e.message : 'Could not move the page.');
	}
	return json({ ok: true });
};
