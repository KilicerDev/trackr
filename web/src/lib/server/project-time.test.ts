import { describe, expect, test } from 'bun:test';
import { assumedEntries } from './project-time';

const base = { assignees: ['a'], updatedDay: '2026-11-20' };

describe('assumedEntries', () => {
	test('done with nothing logged counts as its estimate', () => {
		const out = assumedEntries(
			[{ id: 't1', status: 'done', estimate: 180, loggedMinutes: 0, ...base }],
			new Map()
		);
		expect(out).toEqual([
			{
				id: 'assumed-t1',
				taskId: 't1',
				userId: 'a',
				minutes: 180,
				note: null,
				date: '2026-11-20',
				assumed: true
			}
		]);
	});

	test('credited to who closed it, on that day', () => {
		const out = assumedEntries(
			[{ id: 't1', status: 'done', estimate: 60, loggedMinutes: null, ...base }],
			new Map([['t1', { userId: 'b', day: '2026-11-18' }]])
		);
		expect(out[0]).toMatchObject({ userId: 'b', date: '2026-11-18' });
	});

	test('logged time wins; open tasks and tasks without estimate count nothing', () => {
		const out = assumedEntries(
			[
				{ id: 'logged', status: 'done', estimate: 60, loggedMinutes: 15, ...base },
				{ id: 'open', status: 'in_progress', estimate: 60, loggedMinutes: 0, ...base },
				{ id: 'noest', status: 'done', estimate: null, loggedMinutes: 0, ...base }
			],
			new Map()
		);
		expect(out).toHaveLength(0);
	});
});
