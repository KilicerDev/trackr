// Web-side peer for TrackrKit's CollabLiveTests: connects with the real
// HocuspocusProvider (what the browser editor uses), waits for the iOS client's
// `ios:<marker>` paragraph, answers with `web:<marker>` through y-prosemirror —
// the same path a keystroke in the web editor takes — and exits.
//
//   bun scripts/collab-live-peer.ts <baseUrl> <bearer> <documentId> <marker>
import { HocuspocusProvider } from '@hocuspocus/provider';
import { getSchema } from '@tiptap/core';
import { Node } from '@tiptap/pm/model';
import { updateYFragment, yXmlFragmentToProseMirrorRootNode } from 'y-prosemirror';
import * as Y from 'yjs';
import { collabSchemaExtensions, COLLAB_FIELD } from '../src/lib/editor/extensions';

const [base, bearer, documentId, marker] = process.argv.slice(2);
const schema = getSchema(collabSchemaExtensions);
const res = await fetch(`${base}/api/v1/collab-token`, {
	headers: { authorization: `Bearer ${bearer}` }
});
const { token, path } = (await res.json()) as { token: string; path: string };

const doc = new Y.Doc();
const fragment = doc.getXmlFragment(COLLAB_FIELD);
const provider = new HocuspocusProvider({
	url: base.replace(/^http/, 'ws') + path,
	name: documentId,
	token,
	document: doc
});

const timeout = setTimeout(() => {
	console.error('web: timed out waiting for ios marker');
	process.exit(1);
}, 45_000);

let answered = false;
const check = () => {
	if (answered) return;
	const pm = yXmlFragmentToProseMirrorRootNode(fragment, schema);
	if (!pm.textContent.includes(`ios:${marker}`)) return;
	answered = true;
	console.log('web: saw ios marker');
	const json = pm.toJSON();
	json.content.push({ type: 'paragraph', content: [{ type: 'text', text: `web:${marker}` }] });
	updateYFragment(doc, fragment, Node.fromJSON(schema, json), {
		mapping: new Map(),
		isOMark: new Map()
	});
	console.log('web: answered');
	setTimeout(() => {
		clearTimeout(timeout);
		provider.destroy();
		process.exit(0);
	}, 1500);
};
fragment.observeDeep(check);
provider.on('synced', () => {
	console.log('web: synced');
	check();
});
