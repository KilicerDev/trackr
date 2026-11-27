// Schedule blocks — the time grid behind the app's "Meine Woche": tasks and
// the user's own blocks (meetings, lunch, focus) placed at a time on a day.
// Blocks are personal: every read and write is scoped to the caller. A task
// block additionally needs read access to the task, and keeps the caller's
// task_planning row in step so the day-based web week stays right.

import { and, asc, eq, gt, gte, isNull, lte } from 'drizzle-orm';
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
import { freeSlot, nextWorkday, snapDuration, validateTiming } from './schedule-rules';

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
	/** Task blocks: when the session was finished (time logged); null = open. */
	finishedAt: string | null;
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
		durationMinutes: row.durationMinutes,
		finishedAt: row.finishedAt?.toISOString() ?? null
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

// ─── Finishing a task block ──────────────────────────────────────────────────
// "Abschließen" on a task block: the session is over. Its time is logged on
// the task (on the block's day), the block shrinks to what was worked and
// stays as a record. What happens with the rest is the user's call:
//   carry — a block for the rest on the next work day (first free slot)
//   pool  — the task stays in my plan without a day, to be placed later
//   done  — the task is done (which drops its blocks after today)

export type FinishRest = 'carry' | 'pool' | 'done';

export type FinishBlockResult = {
	block: ScheduleBlockDTO;
	/** The rest's new block (carry). */
	created: ScheduleBlockDTO | null;
};

export async function finishBlock(
	locals: App.Locals,
	id: string,
	input: { minutes?: unknown; rest?: unknown; restMinutes?: unknown },
	opts: { origin: string; via: 'api.v1' }
): Promise<FinishBlockResult> {
	const me = locals.user;
	if (!me) error(401, 'Not authenticated.');
	const current = await ownBlock(me.id, id);
	if (current.kind !== 'task' || !current.taskId) error(400, 'Only task blocks can be finished.');
	if (current.finishedAt) error(409, 'This block is already finished.');
	const rest = input.rest as FinishRest;
	if (rest !== 'carry' && rest !== 'pool' && rest !== 'done') {
		error(400, 'rest must be carry, pool or done.');
	}
	const minutes = Math.round(Number(input.minutes ?? 0));
	if (!Number.isFinite(minutes) || minutes < 0 || minutes > 24 * 60) {
		error(400, 'minutes must be 0–1440.');
	}
	let restMinutes = 0;
	if (rest === 'carry') {
		restMinutes = Math.round(Number(input.restMinutes ?? 0));
		if (!Number.isFinite(restMinutes) || restMinutes <= 0) {
			error(400, 'restMinutes is required to carry the rest.');
		}
	}
	const taskId = current.taskId;
	const date = String(current.date).slice(0, 10);

	// Lazy: tasks.ts imports this module (dropping blocks when a task closes).
	const { applyTaskUpdate, logTaskTime } = await import('./tasks');
	if (minutes > 0) await logTaskTime(locals, taskId, { minutes, date }, opts);

	// The block becomes what was worked (on the grid's 15-minute steps).
	const worked = minutes > 0 ? snapDuration(minutes) : current.durationMinutes;
	const [finished] = await db
		.update(scheduleBlock)
		.set({
			finishedAt: new Date(),
			durationMinutes: Math.min(worked, 24 * 60 - current.startMinute)
		})
		.where(and(eq(scheduleBlock.id, id), eq(scheduleBlock.userId, me.id)))
		.returning();

	let created: ScheduleBlockDTO | null = null;
	if (rest === 'carry') {
		const day = nextWorkday(date);
		const duration = snapDuration(restMinutes);
		const taken = await db
			.select({
				startMinute: scheduleBlock.startMinute,
				durationMinutes: scheduleBlock.durationMinutes
			})
			.from(scheduleBlock)
			.where(and(eq(scheduleBlock.userId, me.id), eq(scheduleBlock.date, day)));
		const start = Math.min(freeSlot(taken, duration), 24 * 60 - duration);
		created = await createBlock(locals, {
			kind: 'task',
			taskId,
			date: day,
			startMinute: start,
			durationMinutes: duration
		});
	} else if (rest === 'pool') {
		// In my plan, no day: the app lists it to be placed again.
		await db
			.insert(taskPlanning)
			.values({ taskId, userId: me.id, plannedFor: null })
			.onConflictDoUpdate({
				target: [taskPlanning.taskId, taskPlanning.userId],
				set: { plannedFor: null, updatedAt: new Date() }
			});
	} else {
		await applyTaskUpdate(locals, taskId, { status: 'done' }, opts);
	}

	return { block: toDTO(finished), created };
}

/**
 * A task that is done or cancelled needs no more time: drop its open blocks
 * after today, for everyone who planned it. Today's and past blocks stay as
 * the record of when it was worked on.
 */
export async function dropFutureBlocks(taskId: string): Promise<void> {
	const today = new Date().toISOString().slice(0, 10);
	await db
		.delete(scheduleBlock)
		.where(
			and(
				eq(scheduleBlock.taskId, taskId),
				gt(scheduleBlock.date, today),
				isNull(scheduleBlock.finishedAt)
			)
		);
}
