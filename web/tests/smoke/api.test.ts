// Smoke tests for the /api/v1 JSON surface (the native app's API), run
// against a live server — see helpers.ts for the target/credentials and
// `bun run test:smoke:api`. Walks auth, the read endpoints, and a full
// create → read → update → delete lifecycle for tasks and tickets, cleaning
// up everything it creates.

import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import {
	api,
	BASE_URL,
	formAction,
	signInForCookie,
	requireServer,
	signInForBearerToken,
	SMOKE_PREFIX,
	stamp,
	USER_EMAIL,
	USER_PASSWORD
} from './helpers';

type Me = {
	user: { id: string; name: string; email: string };
	capabilities: { userType: string; isAdmin: boolean; surfaces: Record<string, boolean> };
	orgs: { id: string; slug: string; name: string }[];
	unreadCount: number;
};
type ProjectRow = { id: string; key: string; name: string; status: string };
type TaskDetail = {
	task: {
		uuid: string;
		id: string;
		title: string;
		status: string;
		priority: string;
		comments?: { id: string; body: string }[];
		timeLogs?: { id: string; minutes: number }[];
	};
	canEdit: boolean;
	canComment: boolean;
};
type TicketDetail = {
	ticket: {
		id: string;
		displayId: string;
		subject: string;
		status: string;
		priority: string;
		customerId: string | null;
		createdBy: string | null;
	};
	messages: unknown[];
	canEdit: boolean;
};

const run = stamp();
let me: Me;
let projectKey: string;
let orgId: string;

// Ids of rows created below; deleted in afterAll even when a test failed
// half-way, so a red run never leaves smoke rows behind.
const created = {
	tasks: new Set<string>(),
	tickets: new Set<string>(),
	notes: new Set<string>(),
	wiki: new Set<string>()
};

beforeAll(async () => {
	await requireServer();
	const res = await api<Me>('GET', '/api/v1/me');
	if (res.status !== 200) {
		throw new Error(
			`GET /api/v1/me answered ${res.status} — is the smoke API key seeded? ` +
				'Run `bun run scripts/db/seed/test-fixtures.ts` (or `bun run db:seed --all`).'
		);
	}
	me = res.body;
	const projects = await api<{ projects: ProjectRow[] }>('GET', '/api/v1/projects');
	const active = projects.body.projects.filter((p) => p.status === 'active');
	projectKey = (active.find((p) => p.key === 'TRACKR') ?? active[0] ?? projects.body.projects[0])
		?.key;
	if (!projectKey) throw new Error('No project visible to the smoke user — seed the demo data.');
	orgId = (me.orgs.find((o) => o.slug === 'siweb') ?? me.orgs[0])?.id;
	if (!orgId) throw new Error('No organization visible to the smoke user — seed the demo data.');
});

afterAll(async () => {
	for (const id of created.tasks) await api('DELETE', `/api/v1/tasks/${id}`);
	for (const id of created.tickets) await api('DELETE', `/api/v1/tickets/${id}`);
	for (const id of created.notes) await api('DELETE', `/api/v1/notes/${id}`);
	for (const id of created.wiki) await api('DELETE', `/api/v1/wiki/${id}`);
});

describe('handshake + auth', () => {
	test('GET /api/v1/instance identifies as trackr', async () => {
		const res = await api<{ name: string; version: string; api: number }>(
			'GET',
			'/api/v1/instance',
			undefined,
			{ token: null }
		);
		expect(res.status).toBe(200);
		expect(res.body.name).toBe('trackr');
		expect(res.body.api).toBe(1);
	});

	test('no Authorization header → 401 JSON', async () => {
		const res = await api<{ message?: string }>('GET', '/api/v1/me', undefined, { token: null });
		expect(res.status).toBe(401);
	});

	test('unknown trk_ key → 401', async () => {
		const res = await api('GET', '/api/v1/me', undefined, {
			token: 'trk_not-a-real-key-000000000000000000000000000'
		});
		expect(res.status).toBe(401);
	});

	test('email + password sign-in yields a bearer session token that works', async () => {
		const token = await signInForBearerToken();
		const res = await api<Me>('GET', '/api/v1/me', undefined, { token });
		expect(res.status).toBe(200);
		expect(res.body.user.email).toBe(USER_EMAIL);
	});
});

describe('me', () => {
	test('GET /api/v1/me describes the demo staff user', () => {
		expect(me.user.email).toBe(USER_EMAIL);
		expect(me.capabilities.userType).toBe('staff');
		expect(me.capabilities.surfaces.tasks).toBe(true);
		expect(me.orgs.length).toBeGreaterThan(0);
		expect(typeof me.unreadCount).toBe('number');
	});

	test('GET /api/v1/inbox/badge returns an unread count', async () => {
		const res = await api<{ unread: number }>('GET', '/api/v1/inbox/badge');
		expect(res.status).toBe(200);
		expect(typeof res.body.unread).toBe('number');
	});

	test('GET /api/v1/inbox lists notifications', async () => {
		const res = await api<Record<string, unknown>>('GET', '/api/v1/inbox');
		expect(res.status).toBe(200);
		expect(typeof res.body).toBe('object');
	});
});

describe('projects', () => {
	test('GET /api/v1/projects lists projects with members', async () => {
		const res = await api<{ projects: (ProjectRow & { members: unknown[] })[] }>(
			'GET',
			'/api/v1/projects'
		);
		expect(res.status).toBe(200);
		expect(res.body.projects.length).toBeGreaterThan(0);
		const p = res.body.projects.find((x) => x.key === projectKey)!;
		expect(p).toBeDefined();
		expect(Array.isArray(p.members)).toBe(true);
	});
});

describe('tasks lifecycle', () => {
	const title = `${SMOKE_PREFIX} api task ${run}`;
	let taskId: string;
	let displayId: string;

	test('POST /api/v1/tasks creates a task', async () => {
		const res = await api<{ id: string; displayId: string }>('POST', '/api/v1/tasks', {
			title,
			projectKey,
			description: 'created by tests/smoke/api.test.ts',
			priority: 'low',
			tags: ['smoke']
		});
		expect(res.status).toBe(201);
		expect(res.body.id).toBeString();
		expect(res.body.displayId).toStartWith(`${projectKey}-`);
		taskId = res.body.id;
		displayId = res.body.displayId;
		created.tasks.add(taskId);
	});

	test('POST /api/v1/tasks rejects a missing title', async () => {
		const res = await api('POST', '/api/v1/tasks', { projectKey });
		expect(res.status).toBe(400);
	});

	test('GET /api/v1/tasks/:id returns the detail', async () => {
		const res = await api<TaskDetail>('GET', `/api/v1/tasks/${taskId}`);
		expect(res.status).toBe(200);
		expect(res.body.task.title).toBe(title);
		expect(res.body.task.id).toBe(displayId);
		expect(res.body.task.status).toBe('todo');
		expect(res.body.task.priority).toBe('low');
		expect(res.body.canEdit).toBe(true);
	});

	test('GET /api/v1/tasks?scope=mine includes it', async () => {
		const res = await api<{ tasks: { uuid: string }[] }>('GET', '/api/v1/tasks?scope=mine');
		expect(res.status).toBe(200);
		expect(res.body.tasks.some((t) => t.uuid === taskId)).toBe(true);
	});

	test('PATCH /api/v1/tasks/:id changes status', async () => {
		const res = await api<{ ok: boolean }>('PATCH', `/api/v1/tasks/${taskId}`, {
			status: 'in_progress'
		});
		expect(res.status).toBe(200);
		expect(res.body.ok).toBe(true);
		const after = await api<TaskDetail>('GET', `/api/v1/tasks/${taskId}`);
		expect(after.body.task.status).toBe('in_progress');
	});

	test('PATCH with an invalid status → 400', async () => {
		const res = await api('PATCH', `/api/v1/tasks/${taskId}`, { status: 'nope' });
		expect(res.status).toBe(400);
	});

	test('POST /api/v1/tasks/:id/comments adds a comment', async () => {
		const res = await api<{ id: string }>('POST', `/api/v1/tasks/${taskId}/comments`, {
			body: `${SMOKE_PREFIX} comment ${run}`
		});
		expect(res.status).toBe(201);
		const after = await api<TaskDetail>('GET', `/api/v1/tasks/${taskId}`);
		expect((after.body.task.comments ?? []).some((c) => c.id === res.body.id)).toBe(true);
	});

	test('POST /api/v1/tasks/:id/time logs time', async () => {
		const res = await api('POST', `/api/v1/tasks/${taskId}/time`, {
			minutes: 15,
			date: new Date().toISOString().slice(0, 10),
			note: 'smoke'
		});
		expect(res.status).toBe(201);
		const after = await api<TaskDetail>('GET', `/api/v1/tasks/${taskId}`);
		expect((after.body.task.timeLogs ?? []).some((l) => l.minutes === 15)).toBe(true);
	});

	test('GET /api/v1/search finds it by its unique title token', async () => {
		const res = await api<{ results: { type: string; id: string; title: string }[] }>(
			'GET',
			`/api/v1/search?q=${encodeURIComponent(run)}&types=task`
		);
		expect(res.status).toBe(200);
		expect(res.body.results.some((r) => r.type === 'task' && r.title === title)).toBe(true);
	});

	test('DELETE /api/v1/tasks/:id soft-deletes; a second GET is 404', async () => {
		const res = await api<{ ok: boolean }>('DELETE', `/api/v1/tasks/${taskId}`);
		expect(res.status).toBe(200);
		created.tasks.delete(taskId);
		const after = await api('GET', `/api/v1/tasks/${taskId}`);
		expect(after.status).toBe(404);
	});

	test('GET of a random uuid → 404', async () => {
		const res = await api('GET', `/api/v1/tasks/${crypto.randomUUID()}`);
		expect(res.status).toBe(404);
	});
});

describe('completing a task', () => {
	const today = new Date().toISOString().slice(0, 10);

	async function newTask(label: string, estimate?: number): Promise<string> {
		const res = await api<{ id: string }>('POST', '/api/v1/tasks', {
			title: `${SMOKE_PREFIX} ${label} ${run}`,
			projectKey,
			...(estimate ? { estimate } : {})
		});
		expect(res.status).toBe(201);
		created.tasks.add(res.body.id);
		return res.body.id;
	}

	async function logs(id: string) {
		const res = await api<TaskDetail>('GET', `/api/v1/tasks/${id}`);
		return res.body.task.timeLogs ?? [];
	}

	test('done logs the estimate when nobody logged time', async () => {
		const id = await newTask('auto-log', 45);
		expect((await api('PATCH', `/api/v1/tasks/${id}`, { status: 'done' })).status).toBe(200);
		const after = await logs(id);
		expect(after.map((l) => l.minutes)).toEqual([45]);
		// Re-opening and completing again never logs a second time.
		await api('PATCH', `/api/v1/tasks/${id}`, { status: 'in_progress' });
		await api('PATCH', `/api/v1/tasks/${id}`, { status: 'done' });
		expect((await logs(id)).length).toBe(1);
	});

	test('done logs nothing when time was already logged', async () => {
		const id = await newTask('already-logged', 45);
		await api('POST', `/api/v1/tasks/${id}/time`, { minutes: 20, date: today });
		await api('PATCH', `/api/v1/tasks/${id}`, { status: 'done' });
		expect((await logs(id)).map((l) => l.minutes)).toEqual([20]);
	});

	test('done logs nothing without an estimate', async () => {
		const id = await newTask('no-estimate');
		await api('PATCH', `/api/v1/tasks/${id}`, { status: 'done' });
		expect((await logs(id)).length).toBe(0);
	});

	test('cancelled is a valid status and logs nothing', async () => {
		const id = await newTask('cancelled', 30);
		const res = await api('PATCH', `/api/v1/tasks/${id}`, { status: 'cancelled' });
		expect(res.status).toBe(200);
		const after = await api<TaskDetail>('GET', `/api/v1/tasks/${id}`);
		expect(after.body.task.status).toBe('cancelled');
		expect((await logs(id)).length).toBe(0);
	});
});

describe('tickets lifecycle', () => {
	const subject = `${SMOKE_PREFIX} api ticket ${run}`;
	let ticketId: string;

	test('POST /api/v1/tickets creates a ticket', async () => {
		const res = await api<{ id: string; displayId: string }>('POST', '/api/v1/tickets', {
			orgId,
			subject,
			description: 'created by tests/smoke/api.test.ts',
			priority: 'low',
			// Attribution must come from authentication, never posted identity fields.
			createdBy: 'spoofed-creator',
			customerId: 'spoofed-customer'
		});
		expect(res.status).toBe(201);
		expect(res.body.id).toBeString();
		expect(res.body.displayId).toMatch(/^[A-Z0-9]+-\d+$/);
		ticketId = res.body.id;
		created.tickets.add(ticketId);
	});

	test('POST /api/v1/tickets rejects an invalid priority', async () => {
		const res = await api('POST', '/api/v1/tickets', { orgId, subject, priority: 'urgent!!' });
		expect(res.status).toBe(400);
	});

	test('GET /api/v1/tickets/:id returns the detail', async () => {
		const res = await api<TicketDetail>('GET', `/api/v1/tickets/${ticketId}`);
		expect(res.status).toBe(200);
		expect(res.body.ticket.subject).toBe(subject);
		expect(res.body.ticket.status).toBe('open');
		expect(res.body.ticket.priority).toBe('low');
		expect(res.body.ticket.createdBy).toBe(me.user.id);
		expect(res.body.ticket.customerId).toBe(me.user.id);
		expect(Array.isArray(res.body.messages)).toBe(true);
		expect(res.body.canEdit).toBe(true);
	});

	test('GET /api/v1/tickets?segment=all includes it', async () => {
		const res = await api<{ tickets: { id: string }[] }>('GET', '/api/v1/tickets?segment=all');
		expect(res.status).toBe(200);
		expect(res.body.tickets.some((t) => t.id === ticketId)).toBe(true);
	});

	test('GET /api/v1/tickets?segment=bogus → 400', async () => {
		const res = await api('GET', '/api/v1/tickets?segment=bogus');
		expect(res.status).toBe(400);
	});

	test('PATCH /api/v1/tickets/:id changes status + priority', async () => {
		const res = await api<{ ok: boolean }>('PATCH', `/api/v1/tickets/${ticketId}`, {
			status: 'in_progress',
			priority: 'high'
		});
		expect(res.status).toBe(200);
		expect(res.body.ok).toBe(true);
		const after = await api<TicketDetail>('GET', `/api/v1/tickets/${ticketId}`);
		expect(after.body.ticket.status).toBe('in_progress');
		expect(after.body.ticket.priority).toBe('high');
	});

	test('DELETE /api/v1/tickets/:id soft-deletes; a second GET is 404', async () => {
		const res = await api<{ ok: boolean }>('DELETE', `/api/v1/tickets/${ticketId}`);
		expect(res.status).toBe(200);
		created.tickets.delete(ticketId);
		const after = await api('GET', `/api/v1/tickets/${ticketId}`);
		expect(after.status).toBe(404);
	});
});

describe('notes', () => {
	test('GET /api/v1/notes/list returns the three note buckets', async () => {
		const res = await api<{ quick: unknown[]; meetings: unknown[]; shared: unknown[] }>(
			'GET',
			'/api/v1/notes/list'
		);
		expect(res.status).toBe(200);
		expect(Array.isArray(res.body.quick)).toBe(true);
		expect(Array.isArray(res.body.meetings)).toBe(true);
		expect(Array.isArray(res.body.shared)).toBe(true);
	});

	test('POST /api/v1/notes rejects a missing title', async () => {
		const res = await api('POST', '/api/v1/notes', { body: 'no title' });
		expect(res.status).toBe(400);
	});
});

type NoteDetail = {
	note: {
		id: string;
		kind: string;
		title: string;
		pinned: boolean;
		documentId: string;
		role: string;
	};
};
type NoteItem = { id: string; title: string; pinned: boolean; projectId: string | null };
type WikiNode = { id: string; parentId: string | null; title: string; isFolder: boolean };

describe('wissen: notes, meetings, wiki, publish', () => {
	let projectId: string;
	beforeAll(async () => {
		const projects = await api<{ projects: (ProjectRow & { id: string })[] }>(
			'GET',
			'/api/v1/projects'
		);
		projectId = projects.body.projects.find((p) => p.key === projectKey)!.id;
	});

	const createNote = async (body: Record<string, unknown>) => {
		const res = await api<{ id: string; documentId: string }>('POST', '/api/v1/notes', body);
		if (res.status === 201) created.notes.add(res.body.id);
		return res;
	};
	const createWiki = async (body: Record<string, unknown>) => {
		const res = await api<{ id: string; documentId: string | null }>('POST', '/api/v1/wiki', body);
		if (res.status === 201) created.wiki.add(res.body.id);
		return res;
	};
	const wikiTree = async () => (await api<{ pages: WikiNode[] }>('GET', '/api/v1/wiki')).body.pages;

	test('quick notes: create, nest, rename, pin, delete', async () => {
		const parent = await createNote({
			title: `${SMOKE_PREFIX} parent ${run}`,
			body: 'Erste Zeile'
		});
		expect(parent.status).toBe(201);
		expect(typeof parent.body.documentId).toBe('string');
		const child = await createNote({
			title: `${SMOKE_PREFIX} child ${run}`,
			parentId: parent.body.id
		});
		expect(child.status).toBe(201);

		const detail = await api<NoteDetail>('GET', `/api/v1/notes/${parent.body.id}`);
		expect(detail.body.note.role).toBe('write');
		expect(detail.body.note.documentId).toBe(parent.body.documentId);

		const renamed = `${SMOKE_PREFIX} renamed ${run}`;
		expect(
			(await api('PATCH', `/api/v1/notes/${parent.body.id}`, { title: renamed, pinned: true }))
				.status
		).toBe(200);
		const list = await api<{ quick: NoteItem[] }>('GET', '/api/v1/notes/list');
		expect(list.body.quick.find((n) => n.id === parent.body.id)).toMatchObject({
			title: renamed,
			pinned: true
		});

		// Meeting-only fields are refused on quick notes.
		expect(
			(await api('PATCH', `/api/v1/notes/${parent.body.id}`, { meetingDate: '2026-01-01' })).status
		).toBe(400);

		expect((await api('DELETE', `/api/v1/notes/${parent.body.id}`)).status).toBe(200);
		created.notes.delete(parent.body.id);
		// The sub-note went with it.
		expect((await api('GET', `/api/v1/notes/${child.body.id}`)).status).toBe(404);
		created.notes.delete(child.body.id);
	});

	test('meeting notes need a project and carry date + project', async () => {
		expect((await createNote({ kind: 'meeting', title: 'no project' })).status).toBe(400);
		const meeting = await createNote({
			kind: 'meeting',
			title: `${SMOKE_PREFIX} meeting ${run}`,
			projectId,
			meetingDate: '2026-11-20'
		});
		expect(meeting.status).toBe(201);
		const list = await api<{ meetings: (NoteItem & { meetingDate: string })[] }>(
			'GET',
			'/api/v1/notes/list'
		);
		expect(list.body.meetings.find((n) => n.id === meeting.body.id)).toMatchObject({
			projectId,
			meetingDate: '2026-11-20'
		});
		expect(
			(await api('PATCH', `/api/v1/notes/${meeting.body.id}`, { meetingDate: '2026-11-21' })).status
		).toBe(200);
	});

	test('templates are listed', async () => {
		const res = await api<{ templates: { id: string; name: string }[] }>(
			'GET',
			'/api/v1/notes/templates'
		);
		expect(res.status).toBe(200);
		expect(res.body.templates.length).toBeGreaterThan(0);
	});

	test('wiki: folders hold pages, pages hold nothing; rename, move, delete', async () => {
		const folder = await createWiki({ title: `${SMOKE_PREFIX} folder ${run}`, isFolder: true });
		expect(folder.status).toBe(201);
		expect(folder.body.documentId).toBeNull();
		const page = await createWiki({
			title: `${SMOKE_PREFIX} page ${run}`,
			parentId: folder.body.id
		});
		expect(page.status).toBe(201);
		expect(typeof page.body.documentId).toBe('string');
		expect((await createWiki({ title: 'nested', parentId: page.body.id })).status).toBe(400);

		expect(
			(
				await api('PATCH', `/api/v1/wiki/${page.body.id}`, {
					title: `${SMOKE_PREFIX} renamed ${run}`
				})
			).status
		).toBe(200);
		expect(
			(
				await api('POST', `/api/v1/wiki/${page.body.id}/move`, {
					parentId: null,
					orderedIds: [page.body.id]
				})
			).status
		).toBe(200);
		expect((await wikiTree()).find((p) => p.id === page.body.id)?.parentId).toBeNull();

		expect((await api('DELETE', `/api/v1/wiki/${page.body.id}`)).status).toBe(200);
		created.wiki.delete(page.body.id);
		expect((await api('GET', `/api/v1/wiki/${page.body.id}`)).status).toBe(404);
	});

	test('web: the note page offers "move to wiki" and its form action does it', async () => {
		const cookie = await signInForCookie(USER_EMAIL, USER_PASSWORD);
		const target = await createWiki({ title: `${SMOKE_PREFIX} web target ${run}`, isFolder: true });
		const note = await createNote({ title: `${SMOKE_PREFIX} web publish ${run}` });
		await createNote({ title: `${SMOKE_PREFIX} web sub ${run}`, parentId: note.body.id });

		const data = await fetch(`${BASE_URL}/notes/${note.body.id}/__data.json`, {
			headers: { cookie }
		});
		const raw = await data.text();
		expect(raw).toContain('canPublish');
		expect(raw).toContain(target.body.id);

		const result = await formAction(
			`/notes/${note.body.id}`,
			'publish',
			{ parentId: target.body.id },
			{ cookie }
		);
		expect(result.type).toBe('redirect');
		expect(result.location).toMatch(/^\/wiki\//);
		for (const id of [...created.notes])
			if ((await api('GET', `/api/v1/notes/${id}`)).status === 404) created.notes.delete(id);
		expect((await api('GET', `/api/v1/notes/${note.body.id}`)).status).toBe(404);
	});

	test('publish: a note with sub-notes becomes a wiki folder, same documents and files', async () => {
		const target = await createWiki({ title: `${SMOKE_PREFIX} target ${run}`, isFolder: true });
		const note = await createNote({
			title: `${SMOKE_PREFIX} publish ${run}`,
			body: 'Inhalt bleibt'
		});
		const sub = await createNote({ title: `${SMOKE_PREFIX} sub ${run}`, parentId: note.body.id });

		// Uploads take a session (what the app uses) — API keys may only read files.
		const session = await signInForBearerToken(USER_EMAIL, USER_PASSWORD);
		const form = new FormData();
		form.set('entityType', 'note');
		form.set('entityId', note.body.id);
		form.set('file', new File(['hello'], 'smoke.txt', { type: 'text/plain' }));
		const upload = await fetch(`${BASE_URL}/api/attachments`, {
			method: 'POST',
			headers: { authorization: `Bearer ${session}` },
			body: form
		});
		expect(upload.status).toBeLessThan(300);
		const attachmentId = (await upload.json()) as { id?: string; attachment?: { id: string } };
		const fileId = attachmentId.attachment?.id ?? attachmentId.id;

		// Meetings and foreign targets are refused.
		const meeting = await createNote({ kind: 'meeting', title: 'm', projectId });
		expect((await api('POST', `/api/v1/notes/${meeting.body.id}/publish`, {})).status).toBe(400);
		expect(
			(await api('POST', `/api/v1/notes/${note.body.id}/publish`, { parentId: 'nope' })).status
		).toBe(400);

		const res = await api<{ pageId: string; folderId: string; moved: number }>(
			'POST',
			`/api/v1/notes/${note.body.id}/publish`,
			{ parentId: target.body.id }
		);
		expect(res.status).toBe(200);
		expect(res.body.moved).toBe(2);
		created.notes.delete(note.body.id);
		created.notes.delete(sub.body.id);

		expect((await api('GET', `/api/v1/notes/${note.body.id}`)).status).toBe(404);
		expect((await api('GET', `/api/v1/notes/${sub.body.id}`)).status).toBe(404);

		const tree = await wikiTree();
		const folder = tree.find((p) => p.id === res.body.folderId)!;
		expect(folder).toMatchObject({ parentId: target.body.id, isFolder: true });
		const children = tree.filter((p) => p.parentId === folder.id).map((p) => p.title);
		expect(children).toEqual([`${SMOKE_PREFIX} publish ${run}`, `${SMOKE_PREFIX} sub ${run}`]);

		const page = await api<{ page: { documentId: string; bodyHtml: string } }>(
			'GET',
			`/api/v1/wiki/${res.body.pageId}`
		);
		expect(page.body.page.documentId).toBe(note.body.documentId);
		expect(page.body.page.bodyHtml).toContain('Inhalt bleibt');

		// The file moved along with the same id.
		const files = await fetch(
			`${BASE_URL}/api/attachments?entityType=wiki_page&entityId=${res.body.pageId}`,
			{ headers: { authorization: `Bearer ${session}` } }
		);
		const listed = JSON.stringify(await files.json());
		expect(listed).toContain(fileId!);
	});
});

describe('projects: create', () => {
	const made: string[] = [];
	afterAll(async () => {
		const cookie = await signInForCookie(USER_EMAIL, USER_PASSWORD);
		for (const id of made) await formAction(`/projects/${id}`, 'delete', {}, { cookie });
	});

	test('POST /api/v1/projects creates a project with the creator as member', async () => {
		const key = `S${run
			.replace(/[^A-Z0-9]/gi, '')
			.toUpperCase()
			.slice(-4)}`;
		const res = await api<{ id: string; key: string }>('POST', '/api/v1/projects', {
			name: `${SMOKE_PREFIX} project ${run}`,
			key: key.toLowerCase(),
			description: 'from the app',
			color: '#7fc8a9',
			status: 'planned'
		});
		expect(res.status).toBe(201);
		made.push(res.body.id);
		expect(res.body.key).toBe(key);

		const detail = await api<{ project: { key: string; status: string; color: string } }>(
			'GET',
			`/api/v1/projects/${res.body.id}`
		);
		expect(detail.body.project).toMatchObject({ key, status: 'planned', color: '#7fc8a9' });
		const list = await api<{ projects: { id: string; members: { id: string }[] }[] }>(
			'GET',
			'/api/v1/projects'
		);
		expect(
			list.body.projects.find((p) => p.id === res.body.id)?.members.map((m) => m.id)
		).toContain(me.user.id);

		// The key is taken now.
		const again = await api('POST', '/api/v1/projects', { name: 'dupe', key });
		expect(again.status).toBe(409);
	});

	test('POST /api/v1/projects needs a name and a key', async () => {
		expect((await api('POST', '/api/v1/projects', { key: 'NONAME' })).status).toBe(400);
		expect((await api('POST', '/api/v1/projects', { name: 'no key' })).status).toBe(400);
	});
});

describe('search', () => {
	test('GET /api/v1/search?q= with a nonsense types param returns nothing', async () => {
		const res = await api<{ results: unknown[] }>('GET', '/api/v1/search?q=in&types=bogus');
		expect(res.status).toBe(200);
		expect(res.body.results).toEqual([]);
	});

	test('GET /api/v1/search?q=in returns grouped, typed results', async () => {
		const res = await api<{ results: { type: string }[] }>('GET', '/api/v1/search?q=in');
		expect(res.status).toBe(200);
		expect(res.body.results.length).toBeGreaterThan(0);
		for (const r of res.body.results) {
			expect(['ticket', 'task', 'project', 'wiki', 'note']).toContain(r.type);
		}
	});
});
