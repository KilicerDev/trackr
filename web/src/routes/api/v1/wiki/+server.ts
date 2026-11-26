// The wiki for the app, internal team only (mirrors the web route guard).
//   GET   the flat tree (id, parentId, title, icon, folder flag, sortOrder)
//   POST  { title, parentId?, isFolder?, icon? } → 201 { id, documentId }
//         (only folders hold children, like the web sidebar)
import { isTrackrTeam } from '$lib/server/permissions';
import { createWikiPage, getWikiPage, loadWikiTree } from '$lib/server/wiki';
import { apiError, json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals }) => {
	requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, 'Wiki is internal.');
	const pages = await loadWikiTree();
	return json({ pages });
};

export const POST: RequestHandler = async ({ locals, request }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, 'Wiki is internal.');
	const body = await readJson<{
		title?: unknown;
		parentId?: unknown;
		isFolder?: unknown;
		icon?: unknown;
	}>(request);
	const title = typeof body.title === 'string' ? body.title.trim() : '';
	if (!title) apiError(400, 'Title is required.');
	if (title.length > 120) apiError(400, 'Title is too long (max 120).');
	const parentId = typeof body.parentId === 'string' && body.parentId ? body.parentId : null;
	if (parentId) {
		const parent = await getWikiPage(parentId);
		if (!parent) apiError(400, 'Parent folder not found.');
		if (!parent.isFolder) apiError(400, 'Only folders can contain pages.');
	}
	const id = await createWikiPage({
		title,
		parentId,
		isFolder: body.isFolder === true,
		icon: typeof body.icon === 'string' && body.icon.trim() ? body.icon.trim() : undefined,
		authorId: user.id
	});
	const page = await getWikiPage(id);
	return json({ id, documentId: page?.documentId ?? null }, { status: 201 });
};
