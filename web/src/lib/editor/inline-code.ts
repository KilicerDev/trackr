// Inline code in the message editor (descriptions, comments, replies).
//
// Backticks are plain, editable characters in the editor — never a mark the
// caret can get stuck in. A decoration styles each complete `…` span as code;
// its ticks are only shown while the editor is focused and the caret is in or
// at the edge of that span (T3-style), otherwise it reads like the rendered
// text. The ticks are still there, so editing them is just editing text.
// On save, `codeSpansToMarks` turns
// those spans into real `code` marks so the markdown serializer writes them
// with correct fences and no escaping inside; on load, codespans are hydrated
// back to literal backtick text (see markdownToEditorHtml).

import { Extension, Mark } from '@tiptap/core';
import type { Node as PMNode } from '@tiptap/pm/model';
import { Plugin, PluginKey, type EditorState } from '@tiptap/pm/state';
import { Transform } from '@tiptap/pm/transform';
import { Decoration, DecorationSet } from '@tiptap/pm/view';

export type CodeSpan = {
	/** Offset of the opening tick run. */
	from: number;
	/** Offset just past the closing tick run. */
	to: number;
	/** Length of each tick run (`a` → 1, ``a`b`` → 2). */
	ticks: number;
};

/**
 * Complete inline code spans in `text`, CommonMark style: a run of n
 * backticks closes only at the next run of exactly n backticks. Unclosed or
 * empty runs are left alone (they stay literal text).
 */
export function findCodeSpans(text: string): CodeSpan[] {
	const spans: CodeSpan[] = [];
	let i = 0;
	while (i < text.length) {
		if (text[i] !== '`') {
			i++;
			continue;
		}
		let open = i;
		while (text[open] === '`') open++;
		const n = open - i;
		let close = -1;
		let k = open;
		while (k < text.length) {
			if (text[k] !== '`') {
				k++;
				continue;
			}
			let end = k;
			while (text[end] === '`') end++;
			if (end - k === n) {
				close = k;
				break;
			}
			k = end;
		}
		if (close < 0 || close === open) {
			i = open;
			continue;
		}
		spans.push({ from: i, to: close + n, ticks: n });
		i = close + n;
	}
	return spans;
}

/**
 * Code spans of every textblock in `doc`, as absolute positions. Spans never
 * cross a non-text inline node (mention, ref pill, line break) and are not
 * looked for inside code blocks.
 */
export function docCodeSpans(doc: PMNode): CodeSpan[] {
	const out: CodeSpan[] = [];
	doc.descendants((node, pos) => {
		if (!node.isTextblock) return true;
		if (node.type.spec.code) return false;
		let runStart = -1;
		let runText = '';
		const flush = () => {
			if (runText) {
				for (const s of findCodeSpans(runText)) {
					out.push({ from: runStart + s.from, to: runStart + s.to, ticks: s.ticks });
				}
			}
			runStart = -1;
			runText = '';
		};
		node.forEach((child, offset) => {
			if (child.isText) {
				if (runStart < 0) runStart = pos + 1 + offset;
				runText += child.text ?? '';
			} else {
				flush();
			}
		});
		flush();
		return false;
	});
	return out;
}

/**
 * Copy of `doc` where each backtick span became `code`-marked text without
 * its ticks — the shape the markdown serializer writes as inline code.
 */
export function codeSpansToMarks(doc: PMNode): PMNode {
	const codeMark = doc.type.schema.marks.code;
	const spans = docCodeSpans(doc);
	if (!codeMark || !spans.length) return doc;
	const tr = new Transform(doc);
	// Back to front, so earlier positions stay valid.
	for (const s of spans.reverse()) {
		const inner = s.from + s.ticks;
		const closing = s.to - s.ticks;
		tr.addMark(inner, closing, codeMark.create());
		tr.delete(closing, s.to);
		tr.delete(s.from, inner);
	}
	return tr.doc;
}

/**
 * The `code` mark. Kept in the schema so pasted `<code>` keeps its meaning
 * and the serializer can write it — but with no input rule or shortcut (the
 * editor never creates it from typing) and not inclusive, so text typed after
 * pasted code doesn't continue it.
 */
export const InlineCodeMark = Mark.create({
	name: 'code',
	code: true,
	excludes: '_',
	inclusive: false,
	parseHTML() {
		return [{ tag: 'code' }];
	},
	renderHTML() {
		return ['code', 0];
	}
});

// Three non-overlapping pieces per span (opening ticks, content, closing
// ticks), so CSS can draw one continuous box whether or not the ticks show.
// `rt-code-active`: the selection is inside or touching the span — the CSS
// reveals the ticks only then, and only while the editor has focus.
function decorate(state: EditorState): DecorationSet {
	const { from: selFrom, to: selTo } = state.selection;
	const decos: Decoration[] = [];
	for (const s of docCodeSpans(state.doc)) {
		const active = selFrom >= s.from && selTo <= s.to ? ' rt-code-active' : '';
		const inner = s.from + s.ticks;
		const closing = s.to - s.ticks;
		decos.push(
			Decoration.inline(s.from, inner, { class: `rt-code rt-code-tick rt-code-open${active}` }),
			Decoration.inline(inner, closing, { class: `rt-code rt-code-inner${active}` }),
			Decoration.inline(closing, s.to, { class: `rt-code rt-code-tick rt-code-close${active}` })
		);
	}
	return DecorationSet.create(state.doc, decos);
}

/** Styles complete `…` spans as code while editing (see module docs). */
export const InlineCodeTicks = Extension.create({
	name: 'inlineCodeTicks',
	addProseMirrorPlugins() {
		return [
			new Plugin({
				key: new PluginKey('inlineCodeTicks'),
				props: { decorations: decorate }
			})
		];
	}
});
