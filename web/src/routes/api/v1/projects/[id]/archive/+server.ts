// POST — archive the project (`project.archive`); same effects as the web.
import { archiveProject } from '$lib/server/projects';
import { json, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const POST: RequestHandler = async ({ locals, params, url }) => {
	requireUser(locals);
	await archiveProject(locals, params.id, { origin: url.origin, via: 'api.v1' });
	return json({ ok: true });
};
