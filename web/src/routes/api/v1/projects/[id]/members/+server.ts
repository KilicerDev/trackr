// POST { userId, role? } — add a member (`project.members.manage`).
// role: project.manager | project.member (default) | project.viewer.
import { addProjectMember } from '$lib/server/projects';
import { json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const POST: RequestHandler = async ({ locals, params, request, url }) => {
	requireUser(locals);
	const body = await readJson<{ userId?: string; role?: string }>(request);
	await addProjectMember(
		locals,
		params.id,
		String(body.userId ?? '').trim(),
		body.role ?? 'project.member',
		{
			origin: url.origin,
			via: 'api.v1'
		}
	);
	return json({ ok: true }, { status: 201 });
};
