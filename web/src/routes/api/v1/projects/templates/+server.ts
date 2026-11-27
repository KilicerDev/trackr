// Published project templates for the app's "Neues Projekt" picker — the same
// list the web create modal offers. Templates are authored on the web
// (/admin/templates); drafts never show up here.
//   GET → { templates: [{ id, name, description, color, icon, taskCount }] }
import { listPublishedTemplates } from '$lib/server/project-templates';
import { json, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals }) => {
	requireUser(locals);
	const templates = (await listPublishedTemplates()).map((t) => ({
		id: t.id,
		name: t.name,
		description: t.description,
		color: t.color,
		icon: t.icon,
		taskCount: t.taskCount
	}));
	return json({ templates });
};
