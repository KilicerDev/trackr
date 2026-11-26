// The caller's week for the app's time grid ("Meine Woche").
//   GET ?start=YYYY-MM-DD — the week containing that day (Monday first;
//       default: this week): its seven dates, the caller's schedule blocks,
//       the tasks those blocks point at (full task shape, same as
//       GET /api/v1/tasks, only ones the caller may read) and the day
//       capacity the grid measures load against.
import { accessibleProjectIds } from '$lib/server/permissions';
import { loadTasks } from '$lib/server/tasks';
import { blockTaskIds, listBlocks, weekOf } from '$lib/server/schedule';
import { json, requireUser } from '$lib/server/api/guard';
import type { RequestHandler } from './$types';

/** Working minutes per weekday the grid fills up against (Mon–Fri 8h). */
const CAPACITY = { minutesPerDay: 8 * 60, workDays: [1, 2, 3, 4, 5] };

export const GET: RequestHandler = async ({ locals, url }) => {
	const user = requireUser(locals);
	const { start, dates } = weekOf(
		url.searchParams.get('start') ?? new Date().toISOString().slice(0, 10)
	);
	const blocks = await listBlocks(user.id, dates[0], dates[6]);

	const ids = blockTaskIds(blocks);
	const access = accessibleProjectIds(locals);
	const tasks =
		ids.length === 0
			? []
			: await loadTasks(
					access.all
						? { ids, plannerUserId: user.id }
						: { ids, projectIds: [...access.ids], plannerUserId: user.id }
				);
	// Blocks of tasks the caller can no longer read are left out.
	const readable = new Set(tasks.map((t) => t.uuid));
	return json({
		start,
		dates,
		blocks: blocks.filter((b) => !b.taskId || readable.has(b.taskId)),
		tasks,
		capacity: CAPACITY
	});
};
