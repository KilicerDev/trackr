// Projects for the app — the same access scoping and row shape as the web
// /projects page (internal team sees everything, others their memberships),
// trimmed to display fields.
//   GET   the list
//   POST  { name, key, description?, color?, status?, orgId?, leadId?, memberIds?, tags?,
//           templateId? }
//         → 201 { id, key } — createProject (project.create): key normalised
//         and unique (409), the creator becomes a member, a published template
//         (GET ./templates) seeds its starter tasks, audited, webhook.
import { desc, eq, inArray } from 'drizzle-orm';
import { db } from '$lib/server/db';
import { project, projectMember } from '$lib/server/db/app.schema';
import { user } from '$lib/server/db/auth.schema';
import { accessibleProjectIds } from '$lib/server/permissions';
import { createProject } from '$lib/server/projects';
import { json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals }) => {
	requireUser(locals);

	const access = accessibleProjectIds(locals);
	if (!access.all && access.ids.size === 0) return json({ projects: [] });
	const accessFilter = access.all ? undefined : inArray(project.id, [...access.ids]);

	const rows = await db
		.select({
			id: project.id,
			key: project.key,
			name: project.name,
			description: project.description,
			color: project.color,
			icon: project.icon,
			status: project.status,
			tags: project.tags,
			leadId: project.leadId,
			updatedAt: project.updatedAt
		})
		.from(project)
		.where(accessFilter)
		.orderBy(desc(project.createdAt));

	const projectIds = rows.map((r) => r.id);
	const memberRows = projectIds.length
		? await db
				.select({
					projectId: projectMember.projectId,
					userId: projectMember.userId,
					name: user.name
				})
				.from(projectMember)
				.innerJoin(user, eq(user.id, projectMember.userId))
				.where(inArray(projectMember.projectId, projectIds))
		: [];
	const membersByProject = new Map<string, { id: string; name: string }[]>();
	for (const m of memberRows) {
		const list = membersByProject.get(m.projectId) ?? [];
		list.push({ id: m.userId, name: m.name });
		membersByProject.set(m.projectId, list);
	}

	return json({
		projects: rows.map((r) => ({
			id: r.id,
			key: r.key,
			name: r.name,
			description: r.description,
			color: r.color,
			icon: r.icon,
			status: r.status,
			tags: r.tags ?? [],
			leadId: r.leadId,
			members: membersByProject.get(r.id) ?? [],
			updatedAt: r.updatedAt.toISOString()
		}))
	});
};

export const POST: RequestHandler = async ({ locals, request }) => {
	requireUser(locals);
	const body = await readJson<{
		name?: unknown;
		key?: unknown;
		description?: unknown;
		color?: unknown;
		status?: unknown;
		orgId?: unknown;
		leadId?: unknown;
		memberIds?: unknown;
		tags?: unknown;
		templateId?: unknown;
	}>(request);
	const text = (v: unknown) => (typeof v === 'string' ? v : undefined);
	const list = (v: unknown) =>
		Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : undefined;
	const created = await createProject(
		locals,
		{
			name: text(body.name) ?? '',
			key: text(body.key) ?? '',
			description: text(body.description) ?? null,
			color: text(body.color),
			status: text(body.status),
			orgId: text(body.orgId) ?? null,
			leadId: text(body.leadId) ?? null,
			memberIds: list(body.memberIds),
			tags: list(body.tags),
			templateId: text(body.templateId) ?? null
		},
		{ origin: request.headers.get('origin'), via: 'api.v1' }
	);
	return json(created, { status: 201 });
};
