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

/** Working minutes per weekday the grid fills up against (Mon–Fri 8h). */
export const WEEK_CAPACITY = { minutesPerDay: 8 * 60, workDays: [1, 2, 3, 4, 5] };

/** A block length on the grid: whole 15 minutes, 15 min … 12 h. */
export function snapDuration(minutes: number): number {
	const snapped = Math.round(minutes / MIN_DURATION) * MIN_DURATION;
	return Math.min(MAX_DURATION, Math.max(MIN_DURATION, snapped));
}

/** The first work day (ISO weekday 1 = Monday) after `day` (YYYY-MM-DD). */
export function nextWorkday(day: string, workDays: number[] = WEEK_CAPACITY.workDays): string {
	const d = new Date(day + 'T00:00:00Z');
	for (let i = 0; i < 14; i++) {
		d.setUTCDate(d.getUTCDate() + 1);
		const iso = ((d.getUTCDay() + 6) % 7) + 1;
		if (workDays.includes(iso)) break;
	}
	return d.toISOString().slice(0, 10);
}

/**
 * Where a block of `duration` minutes fits on a day with `taken` blocks: the
 * first free start on the 15-minute grid between `from` and `until` (working
 * hours, 08:00–18:00), else `from` (it overlaps; the user moves it).
 */
export function freeSlot(
	taken: { startMinute: number; durationMinutes: number }[],
	duration: number,
	from = 8 * 60,
	until = 18 * 60
): number {
	for (let start = from; start + duration <= until; start += MIN_DURATION) {
		const end = start + duration;
		const clash = taken.some(
			(b) => start < b.startMinute + b.durationMinutes && b.startMinute < end
		);
		if (!clash) return start;
	}
	return from;
}
