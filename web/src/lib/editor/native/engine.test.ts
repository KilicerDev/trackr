// The iOS editor's collab engine must write documents the web editor reads
// back unchanged, and read what the web writes. These tests run the SHIPPED
// bundle (TrackrKit/Resources/collab-engine.js) in a bare VM context — no DOM,
// no crypto, like JavaScriptCore — against the web's own Yjs<->Tiptap path
// (TiptapTransformer, as used by Hocuspocus store/seed and derive.ts).
import { beforeAll, describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { randomInt } from 'node:crypto';
import * as Y from 'yjs';
import { TiptapTransformer } from '@hocuspocus/transformer';
import { generateHTML } from '@tiptap/html';
import { getSchema } from '@tiptap/core';
import { Node } from '@tiptap/pm/model';
import { collabSchemaExtensions, COLLAB_FIELD } from '$lib/editor/extensions';

const schema = getSchema(collabSchemaExtensions);

type Engine = {
	open(): number;
	close(h: number): void;
	applyRemote(h: number, b64: string): boolean;
	stateVector(h: number): string;
	diff(h: number, sv: string): string;
	read(h: number): string;
	write(h: number, json: string): string;
	undo(h: number): string;
	redo(h: number): string;
	stopCapturing(h: number): void;
	schemaInfo(): string;
};

const BUNDLE = path.resolve(
	import.meta.dir,
	'../../../../../apps/trackr-ios/Packages/TrackrKit/Sources/TrackrKit/Resources/collab-engine.js'
);

let C: Engine;
beforeAll(() => {
	const context = vm.createContext({
		__trackrNative: {
			random: (n: number) => Array.from({ length: n }, () => randomInt(2 ** 32 - 1))
		}
	});
	vm.runInContext(readFileSync(BUNDLE, 'utf8'), context);
	C = context.TrackrCollab as Engine;
});

const b64 = (u: Uint8Array) => Buffer.from(u).toString('base64');
const bytes = (s: string) => new Uint8Array(Buffer.from(s, 'base64'));
const text = (t: string, marks?: object[]) =>
	marks ? { type: 'text', text: t, marks } : { type: 'text', text: t };
const p = (...content: object[]) => ({ type: 'paragraph', content });

// One of every node and mark in the schema.
const KITCHEN_SINK = {
	type: 'doc',
	content: [
		{ type: 'heading', attrs: { level: 2 }, content: [text('Runbook')] },
		p(
			text('bold', [{ type: 'bold' }]),
			text(' '),
			text('italic', [{ type: 'italic' }]),
			text(' '),
			text('strike', [{ type: 'strike' }]),
			text(' '),
			text('under', [{ type: 'underline' }]),
			text(' '),
			text('code', [{ type: 'code' }]),
			text(' '),
			text('link', [{ type: 'link', attrs: { href: 'https://trackr.dev' } }]),
			{ type: 'hardBreak' },
			text('after break')
		),
		{ type: 'bulletList', content: [{ type: 'listItem', content: [p(text('bullet'))] }] },
		{
			type: 'orderedList',
			attrs: { start: 3 },
			content: [{ type: 'listItem', content: [p(text('third'))] }]
		},
		{
			type: 'taskList',
			content: [
				{
					type: 'taskItem',
					attrs: { checked: true },
					content: [
						p(text('parent')),
						{
							type: 'taskList',
							content: [
								{ type: 'taskItem', attrs: { checked: false }, content: [p(text('child'))] }
							]
						}
					]
				}
			]
		},
		{ type: 'blockquote', content: [p(text('quoted'))] },
		{ type: 'codeBlock', attrs: { language: 'ts' }, content: [text('const a = 1')] },
		{ type: 'horizontalRule' },
		{
			type: 'table',
			content: [
				{
					type: 'tableRow',
					content: [
						{ type: 'tableHeader', content: [p(text('H'))] },
						{ type: 'tableHeader', content: [p(text('I'))] }
					]
				},
				{
					type: 'tableRow',
					content: [
						{ type: 'tableCell', content: [p(text('1'))] },
						{ type: 'tableCell', content: [p(text('2'))] }
					]
				}
			]
		},
		{ type: 'image', attrs: { src: '/api/attachments/att1', alt: 'diagram' } },
		{ type: 'fileAttachment', attrs: { id: 'att2', filename: 'spec.pdf', size: 2048 } }
	]
};

function webDocFromJSON(json: object): Y.Doc {
	return TiptapTransformer.toYdoc(json, COLLAB_FIELD, collabSchemaExtensions);
}
/** What the web editor would load: the Yjs content through the schema (fills attr defaults). */
function webJSON(doc: Y.Doc) {
	return Node.fromJSON(schema, TiptapTransformer.fromYdoc(doc, COLLAB_FIELD)).toJSON();
}
/** Normalize through the schema so defaults (attrs the input omitted) compare equal. */
function normalized(json: object) {
	const h = C.open();
	C.write(h, JSON.stringify(json));
	const out = JSON.parse(C.read(h));
	C.close(h);
	return out;
}

describe('collab engine ↔ web', () => {
	test('the shipped bundle is built from the current schema and sources', () => {
		const run = Bun.spawnSync(['bun', 'scripts/build-collab-engine.ts', '--check'], {
			cwd: path.resolve(import.meta.dir, '../../../..')
		});
		expect(run.stderr.toString()).toBe('');
		expect(run.exitCode).toBe(0);
	});

	test('schema matches the web editor exactly', () => {
		const info = JSON.parse(C.schemaInfo());
		expect(info.nodes).toEqual(Object.keys(schema.nodes));
		expect(info.marks).toEqual(Object.keys(schema.marks));
	});

	test('a document written natively reads back identically on the web', () => {
		const h = C.open();
		const update = C.write(h, JSON.stringify(KITCHEN_SINK));
		const web = new Y.Doc();
		Y.applyUpdate(web, bytes(update));
		expect(webJSON(web)).toEqual(JSON.parse(C.read(h)));
		const html = generateHTML(webJSON(web), collabSchemaExtensions);
		expect(html).toContain('data-type="taskItem"');
		expect(html).toContain('<table');
		expect(html).toContain('data-file-attachment="att2"');
		C.close(h);
	});

	test('a document written on the web reads identically natively', () => {
		const web = webDocFromJSON(KITCHEN_SINK);
		const h = C.open();
		C.applyRemote(h, b64(Y.encodeStateAsUpdate(web)));
		expect(JSON.parse(C.read(h))).toEqual(webJSON(web));
		expect(JSON.parse(C.read(h))).toEqual(normalized(KITCHEN_SINK));
		C.close(h);
	});

	test('a small edit produces a small update, not a rewrite', () => {
		const big = {
			type: 'doc',
			content: Array.from({ length: 400 }, (_, i) =>
				p(text(`Paragraph ${i} with some ordinary sentence text in it.`))
			)
		};
		const h = C.open();
		const full = C.write(h, JSON.stringify(big));
		const edited = JSON.parse(C.read(h));
		edited.content[200].content[0].text += '!';
		const delta = C.write(h, JSON.stringify(edited));
		expect(delta.length).toBeGreaterThan(0);
		expect(delta.length).toBeLessThan(full.length / 50);
		C.close(h);
	});

	test('concurrent native and web edits converge', () => {
		const web = webDocFromJSON({ type: 'doc', content: [p(text('one')), p(text('two'))] });
		const h = C.open();
		C.applyRemote(h, b64(Y.encodeStateAsUpdate(web)));

		// Native edits the first paragraph…
		const local = JSON.parse(C.read(h));
		local.content[0].content[0].text = 'one (ios)';
		const nativeUpdate = C.write(h, JSON.stringify(local));

		// …while the web appends to the second, without having seen it.
		const second = web.getXmlFragment(COLLAB_FIELD).get(1) as Y.XmlElement;
		(second.get(0) as Y.XmlText).insert(3, ' (web)');
		const webUpdate = Y.encodeStateAsUpdate(web, bytes(C.stateVector(h)));

		Y.applyUpdate(web, bytes(nativeUpdate));
		C.applyRemote(h, b64(webUpdate));

		const expected = { type: 'doc', content: [p(text('one (ios)')), p(text('two (web)'))] };
		expect(webJSON(web)).toEqual(expected);
		expect(JSON.parse(C.read(h))).toEqual(expected);
		C.close(h);
	});

	test('sync handshake: diff against a state vector carries only what is missing', () => {
		const a = C.open();
		const b = C.open();
		C.applyRemote(b, C.write(a, JSON.stringify({ type: 'doc', content: [p(text('base'))] })));
		const more = JSON.parse(C.read(a));
		more.content.push(p(text('more')));
		C.write(a, JSON.stringify(more));
		C.applyRemote(b, C.diff(a, C.stateVector(b)));
		expect(C.read(b)).toEqual(C.read(a));
		C.close(a);
		C.close(b);
	});

	test('a block node inside a paragraph is rejected', () => {
		const h = C.open();
		expect(() =>
			C.write(h, JSON.stringify({ type: 'doc', content: [p({ type: 'horizontalRule' })] }))
		).toThrow();
		C.close(h);
	});

	test('undo reverts only this client, never what others wrote', () => {
		const h = C.open();
		const web = new Y.Doc();
		Y.applyUpdate(
			web,
			bytes(C.write(h, JSON.stringify({ type: 'doc', content: [p(text('basis'))] })))
		);
		C.stopCapturing(h);

		const mine = JSON.parse(C.read(h));
		mine.content.push(p(text('meins')));
		Y.applyUpdate(web, bytes(C.write(h, JSON.stringify(mine))));

		// Someone else appends on the web.
		const frag = web.getXmlFragment(COLLAB_FIELD);
		const theirs = new Y.XmlElement('paragraph');
		theirs.insert(0, [new Y.XmlText('fremd')]);
		frag.insert(frag.length, [theirs]);
		C.applyRemote(h, b64(Y.encodeStateAsUpdate(web, bytes(C.stateVector(h)))));

		const undone = JSON.parse(C.undo(h));
		expect(undone.update.length).toBeGreaterThan(0);
		expect(undone.canRedo).toBe(true);
		Y.applyUpdate(web, bytes(undone.update));
		const texts = (d: { content: { content?: { text: string }[] }[] }) =>
			d.content.map((n) => n.content?.[0]?.text ?? '');
		expect(texts(JSON.parse(C.read(h)))).toEqual(['basis', 'fremd']);
		expect(texts(webJSON(web) as never)).toEqual(['basis', 'fremd']);

		C.redo(h);
		expect(texts(JSON.parse(C.read(h)))).toEqual(['basis', 'meins', 'fremd']);
		C.close(h);
	});

	test('an echoed update is recognised as no change', () => {
		const h = C.open();
		const update = C.write(h, JSON.stringify({ type: 'doc', content: [p(text('eins'))] }));
		expect(C.applyRemote(h, update)).toBe(false);
		const other = C.open();
		expect(C.applyRemote(other, update)).toBe(true);
		C.close(h);
		C.close(other);
	});

	test('invalid structure is rejected and leaves the document untouched', () => {
		const h = C.open();
		C.write(h, JSON.stringify({ type: 'doc', content: [p(text('keep'))] }));
		const before = C.read(h);
		expect(() =>
			C.write(
				h,
				JSON.stringify({ type: 'doc', content: [{ type: 'listItem', content: [p(text('x'))] }] })
			)
		).toThrow();
		expect(C.read(h)).toEqual(before);
		C.close(h);
	});
});
