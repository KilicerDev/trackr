import { describe, expect, test } from 'bun:test';
import { mondayOf } from './project-week';

describe('mondayOf', () => {
	test('a Thursday maps to its Monday', () => {
		expect(mondayOf(new Date('2026-11-26T15:00:00Z'))).toBe('2026-11-23');
	});
	test('weeks back', () => {
		expect(mondayOf(new Date('2026-11-26T15:00:00Z'), 7)).toBe('2026-10-05');
	});
	test('Sunday belongs to the week before', () => {
		expect(mondayOf(new Date('2026-11-29T10:00:00Z'))).toBe('2026-11-23');
	});
});
