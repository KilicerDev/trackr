import { describe, expect, test } from 'bun:test';
import { freeSlot, nextWorkday, snapDuration, validateTiming, weekOf } from './schedule-rules';

describe('weekOf', () => {
	test('snaps any day to its Monday and lists seven dates', () => {
		const week = weekOf('2026-11-26'); // a Thursday
		expect(week.start).toBe('2026-11-23');
		expect(week.dates).toHaveLength(7);
		expect(week.dates[6]).toBe('2026-11-29');
	});

	test('a Sunday belongs to the week before', () => {
		expect(weekOf('2026-11-29').start).toBe('2026-11-23');
	});

	test('crosses month and year ends', () => {
		expect(weekOf('2027-01-01').dates).toEqual([
			'2026-12-28',
			'2026-12-29',
			'2026-12-30',
			'2026-12-31',
			'2027-01-01',
			'2027-01-02',
			'2027-01-03'
		]);
	});
});

describe('validateTiming', () => {
	test('accepts a block inside the day on the 5-minute grid', () => {
		expect(() => validateTiming('2026-11-26', 9 * 60, 90)).not.toThrow();
		expect(() => validateTiming('2026-11-26', 23 * 60, 60)).not.toThrow();
	});

	test.each([
		['bad date', '26.11.2026', 540, 60],
		['negative start', '2026-11-26', -15, 60],
		['too short', '2026-11-26', 540, 10],
		['too long', '2026-11-26', 0, 13 * 60],
		['off the grid', '2026-11-26', 542, 60],
		['past midnight', '2026-11-26', 23 * 60 + 30, 60],
		['not a number', '2026-11-26', '540', 60]
	])('rejects %s', (_label, date, start, duration) => {
		expect(() => validateTiming(date, start, duration)).toThrow();
	});
});

describe('finishing a block: rest placement', () => {
	test('the next work day skips the weekend', () => {
		expect(nextWorkday('2026-11-26')).toBe('2026-11-27'); // Thu → Fri
		expect(nextWorkday('2026-11-27')).toBe('2026-11-30'); // Fri → Mon
		expect(nextWorkday('2026-11-28')).toBe('2026-11-30'); // Sat → Mon
		expect(nextWorkday('2026-12-31')).toBe('2027-01-01'); // year end
	});

	test('durations snap to the 15-minute grid within 15 min … 12 h', () => {
		expect(snapDuration(118)).toBe(120);
		expect(snapDuration(5)).toBe(15);
		expect(snapDuration(20 * 60)).toBe(12 * 60);
	});

	test('the rest goes into the first free slot of the working day', () => {
		const taken = [
			{ startMinute: 8 * 60, durationMinutes: 90 }, // 08:00–09:30
			{ startMinute: 10 * 60, durationMinutes: 60 } // 10:00–11:00
		];
		expect(freeSlot([], 120)).toBe(8 * 60);
		expect(freeSlot(taken, 30)).toBe(9 * 60 + 30);
		expect(freeSlot(taken, 120)).toBe(11 * 60);
		// Nothing fits: it lands at the start and overlaps.
		expect(freeSlot([{ startMinute: 8 * 60, durationMinutes: 600 }], 60)).toBe(8 * 60);
	});
});
