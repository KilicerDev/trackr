import { describe, expect, test } from 'bun:test';
import { getSchema } from '@tiptap/core';
import { findCodeSpans } from './inline-code';
import { docToMarkdown, markdownToEditorHtml, messageSchemaExtensions } from './message';

const schema = getSchema(messageSchemaExtensions());
const para = (text: string) =>
	schema.node('doc', null, [schema.node('paragraph', null, text ? [schema.text(text)] : [])]);

describe('findCodeSpans', () => {
	test('finds complete single-tick spans', () => {
		expect(findCodeSpans('Hello `World`!')).toEqual([{ from: 6, to: 13, ticks: 1 }]);
	});

	test('leaves an unclosed tick alone', () => {
		expect(findCodeSpans('it`s fine')).toEqual([]);
	});

	test('a run only closes at a run of the same length', () => {
		expect(findCodeSpans('``a`b``')).toEqual([{ from: 0, to: 7, ticks: 2 }]);
	});

	test('several spans in one line', () => {
		expect(findCodeSpans('`a` and `b`').map((s) => [s.from, s.to])).toEqual([
			[0, 3],
			[8, 11]
		]);
	});
});

describe('message editor inline code', () => {
	test('the code mark is not inclusive, so typing after it leaves it', () => {
		expect(schema.marks.code.spec.inclusive).toBe(false);
	});

	test('typed backtick spans serialize as inline code', () => {
		expect(docToMarkdown(para('Hello `World`!'))).toBe('Hello `World`!');
	});

	test('nothing is escaped inside a code span', () => {
		expect(docToMarkdown(para('run `a*b_c` now'))).toBe('run `a*b_c` now');
	});

	test('a lone backtick stays literal (escaped)', () => {
		expect(docToMarkdown(para('it`s'))).toBe('it\\`s');
	});

	test('the TRACK-152 example keeps text after the span outside it', () => {
		expect(docToMarkdown(para('Beispiel: `6-577487 0` vs `6-577487 01`'))).toBe(
			'Beispiel: `6-577487 0` vs `6-577487 01`'
		);
	});

	test('stored inline code hydrates as literal backtick text', () => {
		const html = markdownToEditorHtml('Hello `World` and `<b>`!');
		expect(html).toContain('Hello `World` and `&lt;b&gt;`!');
		expect(html).not.toContain('<code>');
	});

	test('code blocks are untouched', () => {
		expect(markdownToEditorHtml('```\nx\n```')).toContain('<pre><code>');
	});
});
