<script lang="ts">
	// "Move to wiki": pick a folder, say plainly that the note becomes team-visible,
	// then post the note page's `publish` action (which redirects to the new page).
	import { enhance } from '$app/forms';
	import { goto } from '$app/navigation';
	import Icon from '$lib/components/Icon.svelte';
	import Modal from '$lib/components/Modal.svelte';
	import Select from '$lib/components/Select.svelte';
	import { showToast } from '$lib/stores/toast.svelte';
	import { m } from '$lib/paraglide/messages';

	type Folder = { id: string; title: string; depth: number };

	let {
		open = $bindable(false),
		noteId,
		folders,
		subNoteCount = 0
	}: { open: boolean; noteId: string; folders: Folder[]; subNoteCount?: number } = $props();

	let parentId = $state('');
	let submitting = $state(false);

	// Indent nested folders with figure spaces so the hierarchy reads in a flat list.
	const options = $derived([
		{ value: '', label: m.notes_publish_top_level() },
		...folders.map((f) => ({ value: f.id, label: `${'  '.repeat(f.depth)}${f.title}` }))
	]);

	function close() {
		open = false;
		parentId = '';
	}
</script>

<Modal {open} onclose={close} maxWidth={460}>
	<div class="flex items-center justify-between border-b border-border/70 px-5 py-4">
		<h2 class="text-[15px] font-semibold text-text">{m.notes_publish_title()}</h2>
		<button
			type="button"
			onclick={close}
			class="grid h-7 w-7 place-items-center rounded-md text-text-3 hover:bg-surface-2 hover:text-text"
			aria-label={m.common_cancel()}
		>
			<Icon name="x" size={16} />
		</button>
	</div>
	<form
		method="POST"
		action="/notes/{noteId}?/publish"
		use:enhance={() => {
			submitting = true;
			return async ({ result }) => {
				submitting = false;
				if (result.type === 'redirect') {
					close();
					showToast('ok', m.notes_toast_published());
					await goto(result.location, { invalidateAll: true });
				} else {
					const message =
						result.type === 'failure' ? (result.data?.message as string | undefined) : undefined;
					showToast('err', message ?? m.notes_toast_publish_failed());
				}
			};
		}}
		class="grid gap-4 px-5 py-4"
	>
		<div class="grid gap-2 text-[14px] leading-relaxed text-text-2">
			<p>{m.notes_publish_message()}</p>
			{#if subNoteCount > 0}
				<p>{m.notes_publish_message_subnotes({ count: subNoteCount })}</p>
			{/if}
		</div>
		<div class="grid gap-1.5">
			<span class="text-[13px] font-medium text-text-3">{m.notes_publish_folder()}</span>
			<Select bind:value={parentId} {options} ariaLabel={m.notes_publish_folder()} maxWidth={420} />
			<input type="hidden" name="parentId" value={parentId} />
		</div>
		<div class="flex justify-end gap-2 pt-1">
			<button
				type="button"
				onclick={close}
				class="rounded-lg px-3.5 py-1.5 text-[14px] text-text-2 hover:bg-surface-2"
			>
				{m.common_cancel()}
			</button>
			<button
				type="submit"
				disabled={submitting}
				class="rounded-lg bg-accent px-3.5 py-1.5 text-[14px] font-medium text-white hover:opacity-90 disabled:opacity-50"
			>
				{m.notes_publish_confirm()}
			</button>
		</div>
	</form>
</Modal>
