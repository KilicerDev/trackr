// Project summary (search hits) and edits from the app's project settings.
//   GET   — the project with its organization and open task count
//   PATCH { name?, description?, status?, color? } — `project.edit`; archiving
//         goes through POST ./archive (needs `project.archive`).
import { and, count, eq, isNull } from 'drizzle-orm';
import { db } from '$lib/server/db';
import { organization, project, task } from '$lib/server/db/app.schema';
import { assertCan } from '$lib/server/permissions';
import { apiError, json, readJson, requireUser } from '$lib/server/api/guard';
import { updateProject } from '$lib/server/projects';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals, params }) => {
	requireUser(locals);
	await assertCan(locals, 'project.tasks.read', { projectId: params.id });

	const [row] = await db
		.select({
			id: project.id,
			key: project.key,
			name: project.name,
			description: project.description,
			color: project.color,
			icon: project.icon,
			status: project.status,
			tags: project.tags,
			orgId: project.orgId,
			orgName: organization.name,
			leadId: project.leadId,
			createdAt: project.createdAt,
			updatedAt: project.updatedAt
		})
		.from(project)
		.leftJoin(organization, eq(organization.id, project.orgId))
		.where(eq(project.id, params.id))
		.limit(1);
	if (!row) apiError(404, 'Project not found.');

	const [open] = await db
		.select({ total: count() })
		.from(task)
		.where(and(eq(task.projectId, params.id), isNull(task.deletedAt), isNull(task.archivedAt)));

	return json({
		project: {
			...row,
			createdAt: row.createdAt.toISOString(),
			updatedAt: row.updatedAt.toISOString(),
			taskCount: Number(open?.total ?? 0)
		}
	});
};

export const PATCH: RequestHandler = async ({ locals, params, request }) => {
	requireUser(locals);
	const body = await readJson<{
		name?: string;
		description?: string | null;
		status?: string;
		color?: string;
	}>(request);
	if (body.status === 'archived')
		apiError(400, 'Use POST /api/v1/projects/:id/archive to archive.');
	const result = await updateProject(
		locals,
		params.id,
		{ name: body.name, description: body.description, status: body.status, color: body.color },
		{ via: 'api.v1' }
	);
	return json({ ok: true, unchanged: !result.changed });
};
