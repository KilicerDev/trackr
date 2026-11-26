// Everything the app's project screen shows in one read: the project, its
// members (with roles), every task (full shape), logged time per person and
// per week, the latest time entries, the linked meeting notes (team only)
// and what the caller may change. Files and activity load on their own.

import { and, count, desc, eq, gte, inArray, isNull, sql } from 'drizzle-orm';
import { error } from '@sveltejs/kit';
import { db } from './db';
import {
	attachment,
	organization,
	project,
	projectActivity,
	projectMember,
	task,
	taskTimeLog
} from './db/app.schema';
import { user } from './db/auth.schema';
import { assertCan, can, isTrackrTeam } from './permissions';
import { loadTasks } from './tasks';
import { listProjectMeetings } from './notes';
import { loadAssignableUsers, loadTicketDisplayUsers } from './tickets';
import { mondayOf } from './project-week';
import { assumedEntries, type Completion } from './project-time';

/** Weeks of history the time chart shows (this one included). */
const CHART_WEEKS = 8;
const ENTRY_LIMIT = 80;

export async function loadProjectWorkspace(locals: App.Locals, projectId: string) {
	const me = locals.user;
	if (!me) error(401, 'Not authenticated.');
	await assertCan(locals, 'project.tasks.read', { projectId });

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
		.where(eq(project.id, projectId))
		.limit(1);
	if (!row) error(404, 'Project not found.');

	const team = isTrackrTeam(locals);
	const firstWeek = mondayOf(new Date(), CHART_WEEKS - 1);
	const liveTask = and(
		eq(task.projectId, projectId),
		isNull(task.deletedAt),
		isNull(task.archivedAt)
	);

	const [memberRows, tasks, byUser, byWeek, entries, fileCount, canEdit, canArchive, canManage] =
		await Promise.all([
			db
				.select({ userId: projectMember.userId, role: projectMember.role, name: user.name })
				.from(projectMember)
				.innerJoin(user, eq(user.id, projectMember.userId))
				.where(eq(projectMember.projectId, projectId)),
			loadTasks({ projectId, plannerUserId: me.id }),
			db
				.select({
					userId: taskTimeLog.userId,
					minutes: sql<number>`sum(${taskTimeLog.minutes})::int`
				})
				.from(taskTimeLog)
				.innerJoin(task, eq(task.id, taskTimeLog.taskId))
				.where(liveTask)
				.groupBy(taskTimeLog.userId),
			db
				.select({
					week: sql<string>`to_char(date_trunc('week', ${taskTimeLog.loggedAt}), 'YYYY-MM-DD')`,
					minutes: sql<number>`sum(${taskTimeLog.minutes})::int`
				})
				.from(taskTimeLog)
				.innerJoin(task, eq(task.id, taskTimeLog.taskId))
				.where(and(liveTask, gte(taskTimeLog.loggedAt, firstWeek)))
				.groupBy(sql`date_trunc('week', ${taskTimeLog.loggedAt})`),
			db
				.select({
					id: taskTimeLog.id,
					taskId: taskTimeLog.taskId,
					userId: taskTimeLog.userId,
					minutes: taskTimeLog.minutes,
					note: taskTimeLog.note,
					date: taskTimeLog.loggedAt
				})
				.from(taskTimeLog)
				.innerJoin(task, eq(task.id, taskTimeLog.taskId))
				.where(liveTask)
				.orderBy(desc(taskTimeLog.loggedAt), desc(taskTimeLog.createdAt))
				.limit(ENTRY_LIMIT),
			db
				.select({ total: count() })
				.from(attachment)
				.where(and(eq(attachment.projectId, projectId), isNull(attachment.deletedAt))),
			can(locals, 'project.edit', { projectId }),
			can(locals, 'project.archive', { projectId }),
			can(locals, 'project.members.manage', { projectId })
		]);

	// Meeting notes are team-only; for each, the tasks it produced or links.
	const meetings = team
		? await listProjectMeetings(
				projectId,
				tasks.map((t) => t.uuid)
			)
		: [];
	const noteIds = meetings.map((n) => n.id);
	const sourced = noteIds.length
		? await db
				.select({ id: task.id, noteId: task.sourceNoteId })
				.from(task)
				.where(and(inArray(task.sourceNoteId, noteIds), isNull(task.deletedAt)))
		: [];
	const tasksByNote = new Map<string, Set<string>>();
	for (const s of sourced) {
		if (!s.noteId) continue;
		const set = tasksByNote.get(s.noteId) ?? new Set<string>();
		set.add(s.id);
		tasksByNote.set(s.noteId, set);
	}

	// Done tasks with nothing logged count as their estimate (who closed
	// them, the day they did) — see project-time.ts.
	const doneIds = tasks
		.filter((t) => t.status === 'done' && !(t.loggedMinutes > 0))
		.map((t) => t.uuid);
	const closeRows = doneIds.length
		? await db
				.select({
					taskId: projectActivity.taskId,
					actorId: projectActivity.actorId,
					createdAt: projectActivity.createdAt
				})
				.from(projectActivity)
				.where(
					and(
						inArray(projectActivity.taskId, doneIds),
						eq(projectActivity.type, 'task.status'),
						sql`${projectActivity.meta}->>'to' = 'done'`
					)
				)
				.orderBy(desc(projectActivity.createdAt))
		: [];
	const completions = new Map<string, Completion>();
	for (const r of closeRows) {
		if (!r.taskId || completions.has(r.taskId)) continue; // newest first
		completions.set(r.taskId, { userId: r.actorId, day: r.createdAt.toISOString().slice(0, 10) });
	}
	const assumed = assumedEntries(
		tasks.map((t) => ({
			id: t.uuid,
			status: t.status,
			estimate: t.estimate,
			loggedMinutes: t.loggedMinutes,
			assignees: t.assignees,
			updatedDay: t.updated?.slice(0, 10)
		})),
		completions
	);

	const userMinutes = new Map<string, number>();
	for (const u of byUser) if (u.userId) userMinutes.set(u.userId, Number(u.minutes));
	for (const a of assumed)
		if (a.userId) userMinutes.set(a.userId, (userMinutes.get(a.userId) ?? 0) + a.minutes);
	const weekMinutes = new Map<string, number>(byWeek.map((w) => [w.week, Number(w.minutes)]));
	for (const a of assumed) {
		const week = mondayOf(new Date(a.date + 'T12:00:00Z'));
		weekMinutes.set(week, (weekMinutes.get(week) ?? 0) + a.minutes);
	}
	const allEntries = [
		...entries.map((e) => ({
			...e,
			date: typeof e.date === 'string' ? e.date.slice(0, 10) : String(e.date),
			assumed: false
		})),
		...assumed
	]
		.sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0))
		.slice(0, ENTRY_LIMIT);

	// Display directory: members, time loggers and task people.
	const people = await loadTicketDisplayUsers([
		...memberRows.map((m) => m.userId),
		...userMinutes.keys(),
		...allEntries.map((e) => e.userId),
		...tasks.flatMap((t) => [...(t.assignees ?? []), t.createdBy])
	]);
	const candidates = canManage
		? (await loadAssignableUsers(row.orgId ? [row.orgId] : [])).map((u) => ({
				id: u.id,
				name: u.name,
				color: u.color
			}))
		: [];

	return {
		project: {
			...row,
			tags: row.tags ?? [],
			createdAt: row.createdAt.toISOString(),
			updatedAt: row.updatedAt.toISOString()
		},
		members: memberRows.map((m) => ({ id: m.userId, name: m.name, role: m.role })),
		users: Object.fromEntries(people.map((u) => [u.id, { name: u.name, color: u.color }])),
		tasks,
		time: {
			// Logged time plus assumed time (done tasks with nothing logged).
			byUser: [...userMinutes]
				.map(([userId, minutes]) => ({ userId, minutes }))
				.sort((a, b) => b.minutes - a.minutes),
			byWeek: Array.from({ length: CHART_WEEKS }, (_, i) => {
				const week = mondayOf(new Date(), CHART_WEEKS - 1 - i);
				return { week, minutes: weekMinutes.get(week) ?? 0 };
			}),
			/** Total logged + assumed, independent of the chart window. */
			totalMinutes: [...userMinutes.values()].reduce((sum, m) => sum + m, 0),
			assumedMinutes: assumed.reduce((sum, a) => sum + a.minutes, 0),
			entries: allEntries
		},
		meetings: meetings.map((n) => ({
			id: n.id,
			title: n.title,
			meetingDate: n.meetingDate?.toISOString() ?? null,
			updatedAt: n.updatedAt.toISOString(),
			taskIds: [...new Set([...(tasksByNote.get(n.id) ?? []), ...(n.taskId ? [n.taskId] : [])])]
		})),
		fileCount: Number(fileCount[0]?.total ?? 0),
		permissions: { canEdit, canArchive, canManageMembers: canManage, isTeam: team },
		candidates
	};
}

/** Every live file in the project (task, comment, ticket uploads), newest first. */
export async function loadProjectFiles(locals: App.Locals, projectId: string) {
	await assertCan(locals, 'project.tasks.read', { projectId });
	const rows = await db
		.select()
		.from(attachment)
		.where(and(eq(attachment.projectId, projectId), isNull(attachment.deletedAt)))
		.orderBy(desc(attachment.createdAt))
		.limit(500);
	// Which task each file belongs to, for the "at task" line.
	const taskIds = rows.filter((r) => r.entityType === 'task').map((r) => r.entityId);
	const taskRows = taskIds.length
		? await db
				.select({ id: task.id, title: task.title })
				.from(task)
				.where(inArray(task.id, taskIds))
		: [];
	const titles = new Map(taskRows.map((t) => [t.id, t.title]));
	const uploaders = await loadTicketDisplayUsers(rows.map((r) => r.uploadedBy));
	return {
		files: rows.map((r) => {
			const rest: Record<string, unknown> = { ...r };
			delete rest.thumbhash;
			delete rest.storageKey;
			return {
				...rest,
				createdAt: r.createdAt.toISOString(),
				taskId: r.entityType === 'task' ? r.entityId : null,
				taskTitle: r.entityType === 'task' ? (titles.get(r.entityId) ?? null) : null
			};
		}),
		users: Object.fromEntries(uploaders.map((u) => [u.id, { name: u.name, color: u.color }]))
	};
}
