// Collab engine for the native iOS editor.
//
// The iOS app edits wiki pages and notes with a native editor, but the shared
// document is a Yjs XmlFragment in exactly the shape y-prosemirror writes for
// the web's Tiptap editor. Rather than porting that mapping to Swift (and
// risking documents the web can no longer open), the app runs THIS file in
// JavaScriptCore: same yjs, same y-prosemirror, same schema as the browser.
//
// The native side talks ProseMirror JSON in and out; Yjs binaries cross the
// bridge as base64. Built by scripts/build-collab-engine.ts into TrackrKit.
//
// Contract (globalThis.TrackrCollab):
//   open()                → doc handle
//   close(h)
//   applyRemote(h, b64)   apply a server update (never echoed back); returns
//                           true when it changed the document — Hocuspocus
//                           echoes every update to its sender too.
//   stateVector(h)        → b64, for sync step 1
//   diff(h, svB64)        → b64 update the peer is missing (sync step 2)
//   read(h)               → ProseMirror doc JSON (string)
//   write(h, json)        → b64 local update, or '' when nothing changed.
//                           The doc is validated against the schema first and
//                           diffed into the fragment in place (y-prosemirror's
//                           updateYFragment — what the browser does per keystroke).
//   undo(h) / redo(h)     → { update, canUndo, canRedo } — only this client's
//                           own writes are undone (Y.UndoManager tracking the
//                           local origin, like the web's yUndoPlugin).
//   stopCapturing(h)      start a new undo step (typing within 500ms merges).
//   schemaInfo()          → { nodes, marks } names, so Swift can assert parity.

import * as Y from 'yjs';
import { updateYFragment, yXmlFragmentToProseMirrorRootNode } from 'y-prosemirror';
import { getSchema } from '@tiptap/core';
import { collabSchemaExtensions, COLLAB_FIELD } from '$lib/editor/extensions';

const REMOTE = 'remote';
const LOCAL = 'local';
const schema = getSchema(collabSchemaExtensions);

type Entry = {
	doc: Y.Doc;
	fragment: Y.XmlFragment;
	pending: Uint8Array[];
	undo: Y.UndoManager;
	remoteChanged: boolean;
};
const docs = new Map<number, Entry>();
let nextHandle = 1;

function entry(h: number): Entry {
	const e = docs.get(h);
	if (!e) throw new Error(`unknown document handle ${h}`);
	return e;
}

const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
const B64_LOOKUP = new Uint8Array(128);
for (let i = 0; i < B64.length; i++) B64_LOOKUP[B64.charCodeAt(i)] = i;

export function toBase64(bytes: Uint8Array): string {
	let out = '';
	let i = 0;
	for (; i + 2 < bytes.length; i += 3) {
		const n = (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
		out += B64[n >> 18] + B64[(n >> 12) & 63] + B64[(n >> 6) & 63] + B64[n & 63];
	}
	const rest = bytes.length - i;
	if (rest === 1) {
		const n = bytes[i] << 16;
		out += B64[n >> 18] + B64[(n >> 12) & 63] + '==';
	} else if (rest === 2) {
		const n = (bytes[i] << 16) | (bytes[i + 1] << 8);
		out += B64[n >> 18] + B64[(n >> 12) & 63] + B64[(n >> 6) & 63] + '=';
	}
	return out;
}

export function fromBase64(s: string): Uint8Array {
	let len = s.length;
	while (len > 0 && s[len - 1] === '=') len--;
	const out = new Uint8Array((len * 3) >> 2);
	let o = 0;
	for (let i = 0; i < len; i += 4) {
		const a = B64_LOOKUP[s.charCodeAt(i)];
		const b = B64_LOOKUP[s.charCodeAt(i + 1)];
		const c = i + 2 < len ? B64_LOOKUP[s.charCodeAt(i + 2)] : 0;
		const d = i + 3 < len ? B64_LOOKUP[s.charCodeAt(i + 3)] : 0;
		const n = (a << 18) | (b << 12) | (c << 6) | d;
		if (o < out.length) out[o++] = n >> 16;
		if (o < out.length) out[o++] = (n >> 8) & 255;
		if (o < out.length) out[o++] = n & 255;
	}
	return out;
}

function takePending(e: Entry): string {
	if (e.pending.length === 0) return '';
	const update = e.pending.length === 1 ? e.pending[0] : Y.mergeUpdates(e.pending);
	e.pending = [];
	return toBase64(update);
}

export const TrackrCollab = {
	open(): number {
		const doc = new Y.Doc();
		const fragment = doc.getXmlFragment(COLLAB_FIELD);
		const undo = new Y.UndoManager(fragment, {
			trackedOrigins: new Set([LOCAL]),
			captureTimeout: 500
		});
		const e: Entry = { doc, fragment, pending: [], undo, remoteChanged: false };
		doc.on('update', (update: Uint8Array, origin: unknown) => {
			if (origin !== REMOTE) e.pending.push(update);
			else e.remoteChanged = true;
		});
		const h = nextHandle++;
		docs.set(h, e);
		return h;
	},

	close(h: number): void {
		docs.get(h)?.doc.destroy();
		docs.delete(h);
	},

	applyRemote(h: number, b64: string): boolean {
		const e = entry(h);
		e.remoteChanged = false;
		Y.applyUpdate(e.doc, fromBase64(b64), REMOTE);
		return e.remoteChanged;
	},

	stateVector(h: number): string {
		return toBase64(Y.encodeStateVector(entry(h).doc));
	},

	diff(h: number, svB64: string): string {
		const sv = svB64 ? fromBase64(svB64) : undefined;
		return toBase64(Y.encodeStateAsUpdate(entry(h).doc, sv));
	},

	read(h: number): string {
		return JSON.stringify(yXmlFragmentToProseMirrorRootNode(entry(h).fragment, schema).toJSON());
	},

	write(h: number, json: string): string {
		const e = entry(h);
		const node = schema.nodeFromJSON(JSON.parse(json));
		// Throws on content the web editor couldn't hold (e.g. a list item
		// outside a list) — a broken shared doc is worse than a failed edit.
		node.check();
		e.doc.transact(() => {
			updateYFragment(e.doc, e.fragment, node, { mapping: new Map(), isOMark: new Map() });
		}, LOCAL);
		return takePending(e);
	},

	undo(h: number): string {
		const e = entry(h);
		e.undo.undo();
		return JSON.stringify({
			update: takePending(e),
			canUndo: e.undo.canUndo(),
			canRedo: e.undo.canRedo()
		});
	},

	redo(h: number): string {
		const e = entry(h);
		e.undo.redo();
		return JSON.stringify({
			update: takePending(e),
			canUndo: e.undo.canUndo(),
			canRedo: e.undo.canRedo()
		});
	},

	stopCapturing(h: number): void {
		entry(h).undo.stopCapturing();
	},

	schemaInfo(): string {
		return JSON.stringify({
			nodes: Object.keys(schema.nodes),
			marks: Object.keys(schema.marks)
		});
	}
};

(globalThis as unknown as { TrackrCollab: typeof TrackrCollab }).TrackrCollab = TrackrCollab;
