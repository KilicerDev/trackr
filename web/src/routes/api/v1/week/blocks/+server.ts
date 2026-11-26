// Create a block on the caller's week grid.
//   POST { kind: 'task'|'event'|'break'|'focus', taskId? (task), title?
//          (others), location?, date, startMinute, durationMinutes }
//   → 201 { block }. Task blocks also plan the task into the caller's week.
import { createBlock, type ScheduleBlockInput } from '$lib/server/schedule';
import { json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const POST: RequestHandler = async ({ locals, request }) => {
	requireUser(locals);
	const body = await readJson<ScheduleBlockInput>(request);
	const block = await createBlock(locals, body);
	return json({ block }, { status: 201 });
};
