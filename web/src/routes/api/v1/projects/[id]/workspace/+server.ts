// The app's project screen in one read — project, members, tasks, logged
// time (per person, per week, latest entries), linked meeting notes (team
// only), file count and the caller's permissions. See project-workspace.ts.
import { loadProjectWorkspace } from '$lib/server/project-workspace';
import { json, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals, params }) => {
	requireUser(locals);
	return json(await loadProjectWorkspace(locals, params.id));
};
