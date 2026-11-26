import { describe, expect, test } from 'bun:test';
import { validateTiming, weekOf } from './schedule-rules';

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
