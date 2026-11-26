// Note templates for the app's "new meeting" form (system + everyone's own).
import { isTrackrTeam } from '$lib/server/permissions';
import { listTemplates } from '$lib/server/notes';
import { m } from '$lib/paraglide/messages';
import { apiError, json, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals }) => {
	requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, m.notes_err_restricted());
	const templates = await listTemplates();
	return json({
		templates: templates.map((t) => ({
			id: t.id,
			name: t.name,
			icon: t.icon,
			isSystem: t.isSystem,
			ownerId: t.ownerId
		}))
	});
};
