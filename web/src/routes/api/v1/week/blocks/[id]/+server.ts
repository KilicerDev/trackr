// One of the caller's blocks.
//   PATCH { date?, startMinute?, durationMinutes?, title?, location? } —
//         move / resize (title and location only for own blocks) → { block }
//   DELETE — take it off the grid (a task stays planned for its day).
import { deleteBlock, updateBlock, type ScheduleBlockInput } from '$lib/server/schedule';
import { json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const PATCH: RequestHandler = async ({ locals, params, request }) => {
	requireUser(locals);
	const body = await readJson<ScheduleBlockInput>(request);
	const block = await updateBlock(locals, params.id, body);
	return json({ block });
};

export const DELETE: RequestHandler = async ({ locals, params }) => {
	requireUser(locals);
	await deleteBlock(locals, params.id);
	return json({ ok: true });
};
