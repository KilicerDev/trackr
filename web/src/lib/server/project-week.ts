// Week arithmetic for the project time chart (no database, unit-tested).

/** Monday (UTC date string) of the week `weeksAgo` before the current one. */
export function mondayOf(date: Date, weeksAgo = 0): string {
	const d = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()));
	d.setUTCDate(d.getUTCDate() - ((d.getUTCDay() + 6) % 7) - weeksAgo * 7);
	return d.toISOString().slice(0, 10);
}
