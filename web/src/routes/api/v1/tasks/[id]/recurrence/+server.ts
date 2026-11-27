// The recurring series of one task, for the app's "Wiederholen" row — the
// v1 (app token) twin of /api/tasks/[taskId]/recurrence, same rules and
// permissions (see $lib/server/recurring-tasks).
//   GET     → { series } (null when the task doesn't repeat)
//   PUT     { schedule, dueOffsetDays, refreshTemplate? } → set up or edit
//   PATCH   { paused: boolean } → pause / resume
//   DELETE  → stop repeating (created tasks stay)
// `id` is the task uuid.
import { parseSchedule } from '$lib/recurrence';
import {
	getTaskRecurrence,
	setTaskRecurrence,
	setTaskRecurrencePaused,
	stopTaskRecurrence
} from '$lib/server/recurring-tasks';
import { apiError, json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const GET: RequestHandler = async ({ locals, params }) => {
	requireUser(locals);
	return json({ series: await getTaskRecurrence(locals, params.id) });
};

export const PUT: RequestHandler = async ({ locals, params, request, url }) => {
	requireUser(locals);
	const body = (await readJson<Record<string, unknown> | null>(request)) ?? {};
	const parsed = parseSchedule(body.schedule);
	if (!parsed.ok) apiError(400, parsed.error);
	let dueOffsetDays: number | null = null;
	if (body.dueOffsetDays !== null && body.dueOffsetDays !== undefined) {
		dueOffsetDays = Number(body.dueOffsetDays);
		if (!Number.isInteger(dueOffsetDays) || dueOffsetDays < 0 || dueOffsetDays > 365) {
			apiError(400, 'dueOffsetDays must be 0–365 or null.');
		}
	}
	const series = await setTaskRecurrence(
		locals,
		params.id,
		{ schedule: parsed.value, dueOffsetDays, refreshTemplate: body.refreshTemplate === true },
		url.origin
	);
	return json({ series });
};

export const PATCH: RequestHandler = async ({ locals, params, request }) => {
	requireUser(locals);
	const body = (await readJson<{ paused?: unknown } | null>(request)) ?? {};
	if (typeof body.paused !== 'boolean') apiError(400, 'Expected { paused: boolean }.');
	return json({ series: await setTaskRecurrencePaused(locals, params.id, body.paused) });
};

export const DELETE: RequestHandler = async ({ locals, params }) => {
	requireUser(locals);
	await stopTaskRecurrence(locals, params.id);
	return json({ series: null });
};
