// Finish a task block ("Abschließen" in the app's week grid).
//   POST { minutes, rest: 'carry' | 'pool' | 'done', restMinutes? }
//        → { block, created }
//   Logs `minutes` on the task for the block's day, marks the block finished
//   (shrunk to what was worked) and then: carry — a block of `restMinutes` on
//   the next work day; pool — the task stays planned without a day; done —
//   the task is done (its blocks after today go). See $lib/server/schedule.
import { finishBlock } from '$lib/server/schedule';
import { json, readJson, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

export const POST: RequestHandler = async ({ locals, params, request, url }) => {
	requireUser(locals);
	const body =
		(await readJson<{ minutes?: unknown; rest?: unknown; restMinutes?: unknown } | null>(
			request
		)) ?? {};
	const result = await finishBlock(locals, params.id, body, { origin: url.origin, via: 'api.v1' });
	return json(result);
};
