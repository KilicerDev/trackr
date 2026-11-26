// Assumed time: nobody has to log time. A task that is done with nothing
// logged counts as having taken its estimate — credited to whoever closed
// it (else its first assignee), on the day it was closed. Pure, unit-tested.

export type AssumedTaskInput = {
	id: string;
	status: string;
	estimate: number | null | undefined;
	loggedMinutes: number | null | undefined;
	assignees: string[] | null | undefined;
	/** "yyyy-mm-dd" of the last update, the fallback close day. */
	updatedDay: string | null | undefined;
};

/** Who closed a task and when, from the activity log. */
export type Completion = { userId: string | null; day: string };

export type AssumedEntry = {
	id: string;
	taskId: string;
	userId: string | null;
	minutes: number;
	note: string | null;
	date: string;
	assumed: true;
};

export function assumedEntries(
	tasks: AssumedTaskInput[],
	completions: Map<string, Completion>
): AssumedEntry[] {
	const out: AssumedEntry[] = [];
	for (const t of tasks) {
		if (t.status !== 'done') continue;
		if ((t.loggedMinutes ?? 0) > 0) continue;
		const estimate = t.estimate ?? 0;
		if (estimate <= 0) continue;
		const closed = completions.get(t.id);
		const day = closed?.day ?? t.updatedDay;
		if (!day) continue;
		out.push({
			id: `assumed-${t.id}`,
			taskId: t.id,
			userId: closed?.userId ?? t.assignees?.[0] ?? null,
			minutes: estimate,
			note: null,
			date: day,
			assumed: true
		});
	}
	return out;
}
