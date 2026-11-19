// Drafts of the create dialogs (task, ticket) that were dismissed rather than
// cancelled. Clicking outside, Escape or the close button stashes the
// unfinished input here; reopening the same dialog restores it (Spotlight /
// Raycast style). Cancel, Clear and a successful create drop it.
//
// Kept in memory only, so staged File objects survive too and nothing
// lingers past a reload. Keyed by dialog + context (e.g. the ticket a task is
// being created from), so a draft never surfaces in an unrelated dialog.

const drafts = new Map<string, unknown>();

export function stashDraft<T>(key: string, draft: T): void {
	drafts.set(key, draft);
}

/** Return the draft for `key` and remove it (the open dialog now owns it). */
export function takeDraft<T>(key: string): T | undefined {
	const draft = drafts.get(key) as T | undefined;
	drafts.delete(key);
	return draft;
}

export function dropDraft(key: string): void {
	drafts.delete(key);
}
