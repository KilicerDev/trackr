// One member of a project (`project.members.manage`).
//   PATCH { role } — change the role
//   DELETE        — remove them (clears the lead when it was them)
import { removeProjectMember, setProjectMemberRole } from '$lib/server/projects';
import { json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const PATCH: RequestHandler = async ({ locals, params, request }) => {
	requireUser(locals);
	const body = await readJson<{ role?: string }>(request);
	await setProjectMemberRole(locals, params.id, params.userId, String(body.role ?? ''), {
		via: 'api.v1'
	});
	return json({ ok: true });
};

export const DELETE: RequestHandler = async ({ locals, params, url }) => {
	requireUser(locals);
	await removeProjectMember(locals, params.id, params.userId, {
		origin: url.origin,
		via: 'api.v1'
	});
	return json({ ok: true });
};
