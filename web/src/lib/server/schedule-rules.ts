// Pure rules for schedule blocks (no database), shared by the routes and
// unit-tested on their own.
import { error } from '@sveltejs/kit';

const DATE_ONLY = /^\d{4}-\d{2}-\d{2}$/;
const DAY_MINUTES = 24 * 60;
/** Blocks snap to 5 minutes; the app's grid uses 15. */
const STEP = 5;
const MIN_DURATION = 15;
const MAX_DURATION = 12 * 60;

/** Monday of the week containing `day` (YYYY-MM-DD), and its seven dates. */
export function weekOf(day: string): { start: string; dates: string[] } {
	const anchor = new Date(day + 'T00:00:00Z');
	const base = Number.isNaN(anchor.getTime()) ? new Date() : anchor;
	base.setUTCHours(0, 0, 0, 0);
	base.setUTCDate(base.getUTCDate() - ((base.getUTCDay() + 6) % 7));
	const dates = Array.from({ length: 7 }, (_, i) => {
		const d = new Date(base);
		d.setUTCDate(base.getUTCDate() + i);
		return d.toISOString().slice(0, 10);
	});
	return { start: dates[0], dates };
}

/**
 * Validates the time fields of a block (create: all present; update: the
 * merged result). Throws a 400 with a readable message.
 */
export function validateTiming(
	date: unknown,
	startMinute: unknown,
	durationMinutes: unknown
): void {
	if (typeof date !== 'string' || !DATE_ONLY.test(date)) error(400, 'date must be YYYY-MM-DD.');
	if (
		!Number.isInteger(startMinute) ||
		(startMinute as number) < 0 ||
		(startMinute as number) >= DAY_MINUTES
	) {
		error(400, 'startMinute must be a whole minute of the day (0–1439).');
	}
	if (
		!Number.isInteger(durationMinutes) ||
		(durationMinutes as number) < MIN_DURATION ||
		(durationMinutes as number) > MAX_DURATION
	) {
		error(400, `durationMinutes must be between ${MIN_DURATION} and ${MAX_DURATION}.`);
	}
	if ((startMinute as number) % STEP !== 0 || (durationMinutes as number) % STEP !== 0) {
		error(400, `Times snap to ${STEP} minutes.`);
	}
	if ((startMinute as number) + (durationMinutes as number) > DAY_MINUTES) {
		error(400, 'A block must end by midnight.');
	}
}
