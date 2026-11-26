// Wiki page for the app: the `body_html` read model for a quick first paint,
// plus the `documentId` the native editor opens over /collab (see
// api/v1/collab-token). Internal team only, mirroring the web wiki routes.
//   PATCH  { title?, icon? }    DELETE  page or folder (with everything in it)
import { isTrackrTeam } from '$lib/server/permissions';
import { loadBodyHtml } from '$lib/server/collab/derive';
import {
	deleteWikiPage,
	ensureDocumentForPage,
	getWikiPage,
	updateWikiPage
} from '$lib/server/wiki';
import { apiError, json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals, params }) => {
	requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, 'Wiki is restricted to the internal team.');

	const page = await getWikiPage(params.id);
	if (!page) apiError(404, 'Page not found.');

	// Prefer the collaborative document's derived HTML — re-deriving from
	// the Yjs state when the read model is empty (store-time derivation is
	// best-effort) — and fall back to the legacy inline body for pages never
	// opened in the editor.
	let bodyHtml = page.body;
	if (page.documentId) {
		bodyHtml = (await loadBodyHtml(page.documentId)) || page.body;
	}
	// Like opening it in the web editor: pages that predate collaboration get
	// their document now (seeded from the legacy body on first collab load).
	const documentId = page.isFolder
		? null
		: (page.documentId ?? (await ensureDocumentForPage(page.id)));

	return json({
		page: {
			id: page.id,
			title: page.title,
			icon: page.icon,
			isFolder: page.isFolder,
			bodyHtml,
			documentId,
			updatedAt: page.updatedAt.toISOString()
		}
	});
};

export const PATCH: RequestHandler = async ({ locals, params, request }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, 'Wiki is restricted to the internal team.');
	if (!(await getWikiPage(params.id))) apiError(404, 'Page not found.');
	const body = await readJson<{ title?: unknown; icon?: unknown }>(request);
	const patch: { title?: string; icon?: string } = {};
	if (body.title !== undefined) {
		const title = typeof body.title === 'string' ? body.title.trim() : '';
		if (!title) apiError(400, 'Title cannot be empty.');
		if (title.length > 120) apiError(400, 'Title is too long (max 120).');
		patch.title = title;
	}
	if (body.icon !== undefined) {
		if (typeof body.icon !== 'string' || !body.icon.trim()) apiError(400, 'icon must be a name.');
		patch.icon = body.icon.trim();
	}
	if (Object.keys(patch).length) await updateWikiPage(params.id, patch, user.id);
	return json({ ok: true });
};

export const DELETE: RequestHandler = async ({ locals, params }) => {
	const user = requireUser(locals);
	if (!isTrackrTeam(locals)) apiError(403, 'Wiki is restricted to the internal team.');
	if (!(await getWikiPage(params.id))) apiError(404, 'Page not found.');
	await deleteWikiPage(params.id, user.id);
	return json({ ok: true });
};
