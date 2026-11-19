<script lang="ts">
	import { SvelteMap } from 'svelte/reactivity';
	import Icon from '../Icon.svelte';
	import { formatBytes } from '$lib/config/attachments';
	import { m } from '$lib/paraglide/messages';

	interface Props {
		files: File[];
		onremove: (index: number) => void;
		disabled?: boolean;
		/** `chips`: compact pills that wrap, for inside a composer box. */
		variant?: 'list' | 'chips';
	}

	let { files, onremove, disabled = false, variant = 'list' }: Props = $props();

	// Object URLs for every staged file: images use theirs for the thumbnail, and
	// all files use theirs so the name can be opened before the upload happens.
	// Created lazily and revoked when their file leaves the staged set or the
	// component unmounts — otherwise they leak.
	const urls = new SvelteMap<File, string>();

	const isImage = (f: File) => f.type.startsWith('image/') && f.type !== 'image/svg+xml';

	// Types a browser can show in a tab without running anything. A blob URL is
	// same-origin, so HTML/SVG/XML opened inline would execute in the app's
	// origin; anything outside this list is downloaded under its own name.
	const opensInline = (f: File) =>
		isImage(f) ||
		f.type === 'application/pdf' ||
		f.type === 'text/plain' ||
		f.type.startsWith('audio/') ||
		f.type.startsWith('video/');

	// Reconcile URLs with the current files: add new files, drop gone ones.
	$effect(() => {
		for (const file of files) {
			if (!urls.has(file)) urls.set(file, URL.createObjectURL(file));
		}
		for (const [file, url] of [...urls]) {
			if (!files.includes(file)) {
				URL.revokeObjectURL(url);
				urls.delete(file);
			}
		}
	});

	// Revoke any remaining URLs on unmount (this effect reads nothing reactive, so
	// its teardown runs only on destroy).
	$effect(() => () => {
		for (const url of urls.values()) URL.revokeObjectURL(url);
	});
</script>

{#if files.length && variant === 'chips'}
	<ul class="flex flex-wrap gap-1.5">
		{#each files as file, i (file.name + file.size + i)}
			<li
				class="relative flex h-8 max-w-[260px] min-w-0 items-center gap-2 rounded-lg border border-border bg-surface-2/60 pr-0.5 pl-1 transition-colors hover:border-border-strong hover:bg-surface-2"
			>
				{#if isImage(file) && urls.get(file)}
					<img
						src={urls.get(file)}
						alt=""
						class="h-6 w-6 shrink-0 rounded-md border border-border object-cover"
					/>
				{:else}
					<span
						class="grid h-6 w-6 shrink-0 place-items-center rounded-md bg-surface-2 text-text-3"
					>
						<Icon name="file" size={13} />
					</span>
				{/if}
				<!-- Stretched link: the whole chip opens the file; the remove button sits above it. -->
				<a
					href={urls.get(file)}
					target={opensInline(file) ? '_blank' : undefined}
					rel="noopener"
					download={opensInline(file) ? undefined : file.name}
					title={m.attach_open({ filename: file.name })}
					class="min-w-0 truncate text-[13px] leading-none text-text after:absolute after:inset-0 after:rounded-lg"
				>
					{file.name}
				</a>
				<span class="shrink-0 text-[12px] leading-none text-text-4">{formatBytes(file.size)}</span>
				<button
					type="button"
					{disabled}
					onclick={() => onremove(i)}
					aria-label={m.attach_remove_file({ filename: file.name })}
					class="relative grid h-6 w-6 shrink-0 place-items-center rounded-md text-text-3 transition-colors hover:bg-border hover:text-text disabled:opacity-50"
				>
					<Icon name="x" size={12} />
				</button>
			</li>
		{/each}
	</ul>
{:else if files.length}
	<ul class="flex flex-col gap-1.5">
		{#each files as file, i (file.name + file.size + i)}
			<li
				class="group relative flex items-center gap-2.5 rounded-lg border border-border bg-surface px-2 py-1.5 transition-colors hover:border-border-strong hover:bg-surface-2"
			>
				{#if isImage(file) && urls.get(file)}
					<img
						src={urls.get(file)}
						alt=""
						class="h-8 w-8 shrink-0 rounded-md border border-border object-cover"
					/>
				{:else}
					<span
						class="grid h-8 w-8 shrink-0 place-items-center rounded-md bg-surface-2 text-text-3 group-hover:bg-surface"
					>
						<Icon name="file" size={16} />
					</span>
				{/if}
				<div class="min-w-0 flex-1">
					<!-- Stretched link: the whole row opens the file; the remove button sits above it. -->
					<a
						href={urls.get(file)}
						target={opensInline(file) ? '_blank' : undefined}
						rel="noopener"
						download={opensInline(file) ? undefined : file.name}
						title={m.attach_open({ filename: file.name })}
						class="block truncate text-[14px] text-text group-hover:underline after:absolute after:inset-0 after:rounded-lg"
					>
						{file.name}
					</a>
					<div class="text-[12px] text-text-3">{formatBytes(file.size)}</div>
				</div>
				<button
					type="button"
					{disabled}
					onclick={() => onremove(i)}
					aria-label={m.attach_remove_file({ filename: file.name })}
					class="relative grid h-7 w-7 place-items-center rounded-md text-text-3 transition-colors hover:bg-border hover:text-text disabled:opacity-50"
				>
					<Icon name="x" size={14} />
				</button>
			</li>
		{/each}
	</ul>
{/if}
