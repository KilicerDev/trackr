// Every live file in a project (uploads on its tasks, comments and tickets),
// newest first, with the task it hangs on and an uploader directory.
import { loadProjectFiles } from '$lib/server/project-workspace';
import { json, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals, params }) => {
	requireUser(locals);
	return json(await loadProjectFiles(locals, params.id));
};
