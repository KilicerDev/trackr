// @-mention directories for the app's composers (GET /api/v1/tasks/[id] and
// /api/v1/tickets/[id] return them as `mentionUsers`). They mirror what the
// web composers offer, so the app never suggests someone the server would
// silently drop — or someone the viewer isn't allowed to know about:
//
//   - Task comments: people who can read the project (explicit project
//     members + internal Trackr staff — `projectMentionRecipients`), and for
//     non-staff viewers only those they share an org or project with (the web
//     layout directory's rule, so clients never learn every staff member).
//   - Ticket replies: the ticket's notify audience (`loadTicketMentionUsers`).
//     `internal` marks Trackr staff; the app offers only those for internal
//     notes, and the server re-intersects either way.
//
// Name + color only — no emails, same contract as the display directories.
import { eq, inArray } from 'drizzle-orm';
import { db } from './db';
import { organization, organizationMember, projectMember } from './db/app.schema';
import { user as userTable } from './db/auth.schema';
import { isTrackrTeam } from './permissions';
import { loadTicketMentionUsers } from './tickets';

export type MentionUser = { id: string; name: string; color: string; internal: boolean };

// Same hash as tickets.ts `assigneeColor`, so avatars match everywhere.
function mentionColor(id: string): string {
	let h = 0;
	for (const c of id) h = (h * 31 + c.charCodeAt(0)) >>> 0;
	return `hsl(${h % 360} 55% 60%)`;
}

function byName(a: MentionUser, b: MentionUser): number {
	return (
		a.name.localeCompare(b.name, undefined, { sensitivity: 'base' }) || a.id.localeCompare(b.id)
	);
}

export async function loadTaskMentionUsers(
	locals: App.Locals,
	projectId: string
): Promise<MentionUser[]> {
	const viewerId = locals.user?.id;
	const [memberRows, internalRows] = await Promise.all([
		db
			.select({ userId: projectMember.userId })
			.from(projectMember)
			.where(eq(projectMember.projectId, projectId)),
		db
			.select({ userId: organizationMember.userId })
			.from(organizationMember)
			.innerJoin(organization, eq(organization.id, organizationMember.orgId))
			.where(eq(organization.isInternal, true))
	]);
	const internal = new Set(internalRows.map((r) => r.userId));
	let allowed = new Set<string>([...memberRows.map((r) => r.userId), ...internal]);

	// Non-staff only see people they share an org or project with.
	if (!isTrackrTeam(locals)) {
		const orgIds = (locals.memberships?.orgs ?? []).map((m) => m.orgId);
		const projectIds = (locals.memberships?.projects ?? []).map((m) => m.projectId);
		const shared = new Set<string>();
		if (orgIds.length || projectIds.length) {
			const [orgPeers, projectPeers] = await Promise.all([
				orgIds.length
					? db
							.select({ userId: organizationMember.userId })
							.from(organizationMember)
							.where(inArray(organizationMember.orgId, orgIds))
					: Promise.resolve([]),
				projectIds.length
					? db
							.select({ userId: projectMember.userId })
							.from(projectMember)
							.where(inArray(projectMember.projectId, projectIds))
					: Promise.resolve([])
			]);
			for (const r of [...orgPeers, ...projectPeers]) shared.add(r.userId);
		}
		allowed = new Set([...allowed].filter((id) => shared.has(id)));
	}
	if (viewerId) allowed.delete(viewerId);
	if (allowed.size === 0) return [];

	const rows = await db
		.select({
			id: userTable.id,
			name: userTable.name,
			email: userTable.email,
			banned: userTable.banned
		})
		.from(userTable)
		.where(inArray(userTable.id, [...allowed]));
	return rows
		.filter((u) => !u.banned)
		.map((u) => ({
			id: u.id,
			name: u.name ?? u.email,
			color: mentionColor(u.id),
			internal: internal.has(u.id)
		}))
		.sort(byName);
}

export async function loadTicketMentionDirectory(
	locals: App.Locals,
	ticket: { orgId: string; customerId: string | null; assignees: string[] }
): Promise<MentionUser[]> {
	const users = await loadTicketMentionUsers({
		orgId: ticket.orgId,
		customerId: ticket.customerId,
		assigneeIds: ticket.assignees
	});
	const viewerId = locals.user?.id;
	return users
		.filter((u) => u.id !== viewerId)
		.map((u) => ({ id: u.id, name: u.name, color: u.color, internal: !!u.internal }))
		.sort(byName);
}
