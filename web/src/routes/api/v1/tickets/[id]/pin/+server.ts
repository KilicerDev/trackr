// Pin a ticket for the caller (the "Beobachtet" / watched segment), mirroring
// the web `pinAdd` / `pinRemove` actions. Pins are personal rows in
// `ticket_favorite`.
//
//   PUT    → { pinned: true }   pin (needs view access)
//   DELETE → { pinned: false }  unpin (no view check: the delete is scoped to
//                               the caller's own row, so a ticket they lost
//                               access to can still be unpinned)
import { and, eq } from 'drizzle-orm';
import { db } from '$lib/server/db';
import { ticketFavorite } from '$lib/server/db/app.schema';
import { canViewTicket } from '$lib/server/permissions';
import { getTicket } from '$lib/server/tickets';
import { m } from '$lib/paraglide/messages';
import { apiError, json, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const PUT: RequestHandler = async ({ locals, params }) => {
	const user = requireUser(locals);
	const ticket = await getTicket(params.id);
	if (!ticket) apiError(404, m.tickets_not_found());
	if (!(await canViewTicket(locals, ticket))) apiError(403, m.tickets_no_access());

	await db
		.insert(ticketFavorite)
		.values({ userId: user.id, ticketId: ticket.id })
		.onConflictDoNothing();
	return json({ pinned: true });
};

export const DELETE: RequestHandler = async ({ locals, params }) => {
	const user = requireUser(locals);
	await db
		.delete(ticketFavorite)
		.where(and(eq(ticketFavorite.userId, user.id), eq(ticketFavorite.ticketId, params.id)));
	return json({ pinned: false });
};
