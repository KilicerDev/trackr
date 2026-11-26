// Collab token for the app. The web mints the same token from a cookie session
// (routes/(app)/collab-token); the app authenticates with its bearer token, so
// it gets its own route. The token is short-lived and only opens the Hocuspocus
// socket at /collab — per-document access is still decided in onAuthenticate.
import { signCollabToken } from '$lib/server/collab/auth';
import { isTrackrTeam } from '$lib/server/permissions';
import { apiError, json, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, 'Collaboration is internal.');
	return json({ token: signCollabToken(user.id), path: '/collab' });
};
