// Schedule blocks — the time grid behind the app's "Meine Woche": tasks and
// the user's own blocks (meetings, lunch, focus) placed at a time on a day.
// Blocks are personal: every read and write is scoped to the caller. A task
// block additionally needs read access to the task, and keeps the caller's
// task_planning row in step so the day-based web week stays right.

import { and, asc, eq, gte, lte } from 'drizzle-orm';
import { error } from '@sveltejs/kit';
import { db } from './db';
import {
	SCHEDULE_BLOCK_KINDS,
	scheduleBlock,
	task,
	taskPlanning,
	type ScheduleBlock,
	type ScheduleBlockKind
} from './db/app.schema';
import { can } from './permissions';
import { validateTiming } from './schedule-rules';

export { weekOf } from './schedule-rules';

const TITLE_MAX = 120;
const LOCATION_MAX = 200;

/** What the API sends for one block. */
export type ScheduleBlockDTO = {
	id: string;
	kind: ScheduleBlockKind;
	taskId: string | null;
	title: string | null;
	location: string | null;
	date: string;
	startMinute: number;
	durationMinutes: number;
};

export type ScheduleBlockInput = {
	kind?: string;
	taskId?: string | null;
	title?: string | null;
	location?: string | null;
	date?: string;
	startMinute?: number;
	durationMinutes?: number;
};

function toDTO(row: ScheduleBlock): ScheduleBlockDTO {
	return {
		id: row.id,
		kind: row.kind,
		taskId: row.taskId,
		title: row.title,
		location: row.location,
		date: typeof row.date === 'string' ? row.date.slice(0, 10) : String(row.date),
		startMinute: row.startMinute,
		durationMinutes: row.durationMinutes
	};
}

function cleanText(value: unknown, max: number): string | null {
	if (value === null || value === undefined) return null;
	const text = String(value).trim();
	return text ? text.slice(0, max) : null;
}

async function assertTaskReadable(locals: App.Locals, taskId: string): Promise<void> {
	const [row] = await db
		.select({ projectId: task.projectId, deletedAt: task.deletedAt })
		.from(task)
		.where(eq(task.id, taskId))
		.limit(1);
	// 404 either way so uuids of invisible tasks don't leak.
	if (
		!row ||
		row.deletedAt ||
		!(await can(locals, 'project.tasks.read', { projectId: row.projectId }))
	) {
		error(404, 'Task not found.');
	}
}

/**
 * Points the caller's planning row for `taskId` at the day of its next
 * block (today or later), else its latest one. No blocks left: the plan
 * stays as it was — taking a block off the grid doesn't unplan the task.
 */
async function syncPlanning(userId: string, taskId: string): Promise<void> {
	const rows = await db
		.select({ date: scheduleBlock.date })
		.from(scheduleBlock)
		.where(and(eq(scheduleBlock.userId, userId), eq(scheduleBlock.taskId, taskId)))
		.orderBy(asc(scheduleBlock.date));
	if (rows.length === 0) return;
	const today = new Date().toISOString().slice(0, 10);
	const dates = rows.map((r) => String(r.date).slice(0, 10));
	const day = dates.find((d) => d >= today) ?? dates[dates.length - 1];
	await db
		.insert(taskPlanning)
		.values({ taskId, userId, plannedFor: day })
		.onConflictDoUpdate({
			target: [taskPlanning.taskId, taskPlanning.userId],
			set: { plannedFor: day, updatedAt: new Date() }
		});
}

/** The caller's blocks on the given days, by day then start. */
export async function listBlocks(
	userId: string,
	from: string,
	to: string
): Promise<ScheduleBlockDTO[]> {
	const rows = await db
		.select()
		.from(scheduleBlock)
		.where(
			and(
				eq(scheduleBlock.userId, userId),
				gte(scheduleBlock.date, from),
				lte(scheduleBlock.date, to)
			)
		)
		.orderBy(asc(scheduleBlock.date), asc(scheduleBlock.startMinute));
	return rows.map(toDTO);
}

export async function createBlock(
	locals: App.Locals,
	input: ScheduleBlockInput
): Promise<ScheduleBlockDTO> {
	const me = locals.user;
	if (!me) error(401, 'Not authenticated.');
	const kind = input.kind as ScheduleBlockKind;
	if (!SCHEDULE_BLOCK_KINDS.includes(kind)) {
		error(400, `kind must be one of ${SCHEDULE_BLOCK_KINDS.join(', ')}.`);
	}
	validateTiming(input.date, input.startMinute, input.durationMinutes);

	let taskId: string | null = null;
	let title: string | null = null;
	if (kind === 'task') {
		if (typeof input.taskId !== 'string' || !input.taskId)
			error(400, 'taskId is required for task blocks.');
		await assertTaskReadable(locals, input.taskId);
		taskId = input.taskId;
	} else {
		title = cleanText(input.title, TITLE_MAX);
		if (!title) error(400, 'title is required.');
	}

	const [row] = await db
		.insert(scheduleBlock)
		.values({
			id: crypto.randomUUID(),
			userId: me.id,
			kind,
			taskId,
			title,
			location: kind === 'task' ? null : cleanText(input.location, LOCATION_MAX),
			date: input.date as string,
			startMinute: input.startMinute as number,
			durationMinutes: input.durationMinutes as number
		})
		.returning();
	if (taskId) await syncPlanning(me.id, taskId);
	return toDTO(row);
}

async function ownBlock(userId: string, id: string): Promise<ScheduleBlock> {
	const [row] = await db
		.select()
		.from(scheduleBlock)
		.where(and(eq(scheduleBlock.id, id), eq(scheduleBlock.userId, userId)))
		.limit(1);
	if (!row) error(404, 'Block not found.');
	return row;
}

/** Move, resize or retitle one of the caller's blocks. */
export async function updateBlock(
	locals: App.Locals,
	id: string,
	input: ScheduleBlockInput
): Promise<ScheduleBlockDTO> {
	const me = locals.user;
	if (!me) error(401, 'Not authenticated.');
	const current = await ownBlock(me.id, id);

	const date = input.date ?? String(current.date).slice(0, 10);
	const startMinute = input.startMinute ?? current.startMinute;
	const durationMinutes = input.durationMinutes ?? current.durationMinutes;
	validateTiming(date, startMinute, durationMinutes);

	const set: Partial<typeof scheduleBlock.$inferInsert> = { date, startMinute, durationMinutes };
	if (current.kind !== 'task') {
		if (input.title !== undefined) {
			const title = cleanText(input.title, TITLE_MAX);
			if (!title) error(400, 'title is required.');
			set.title = title;
		}
		if (input.location !== undefined) set.location = cleanText(input.location, LOCATION_MAX);
	}

	const [row] = await db
		.update(scheduleBlock)
		.set(set)
		.where(and(eq(scheduleBlock.id, id), eq(scheduleBlock.userId, me.id)))
		.returning();
	if (row.taskId) await syncPlanning(me.id, row.taskId);
	return toDTO(row);
}

export async function deleteBlock(locals: App.Locals, id: string): Promise<void> {
	const me = locals.user;
	if (!me) error(401, 'Not authenticated.');
	const current = await ownBlock(me.id, id);
	await db
		.delete(scheduleBlock)
		.where(and(eq(scheduleBlock.id, id), eq(scheduleBlock.userId, me.id)));
	if (current.taskId) await syncPlanning(me.id, current.taskId);
}

/** Distinct task ids referenced by these blocks. */
export function blockTaskIds(blocks: ScheduleBlockDTO[]): string[] {
	return [...new Set(blocks.flatMap((b) => (b.taskId ? [b.taskId] : [])))];
}
