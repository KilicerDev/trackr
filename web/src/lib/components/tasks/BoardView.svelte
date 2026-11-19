<script lang="ts">
	import type { TaskSummary, ProjectId, StatusId, PriorityId } from '$lib/types';
	import { TRACKR_PRIORITIES, TRACKR_STATUSES } from '$lib/config/taxonomy';
	import { statusLabel, priorityLabel } from '$lib/utils/labels';
	import { m } from '$lib/paraglide/messages';
	import { resolveProject, resolveUser } from '$lib/stores/lookup.svelte';
	import { page } from '$app/state';
	import BoardCard from './BoardCard.svelte';
	import StatusDot from '../StatusDot.svelte';
	import PriorityBars from '../PriorityBars.svelte';
	import Avatar from '../Avatar.svelte';
	import Icon from '../Icon.svelte';
	import { ICON_ACTION, QUIET_ADD } from './panel/styles';
	import { readCollapsed, saveCollapsed } from '$lib/stores/view';
	import { whenVisible } from '$lib/actions/whenVisible';
	import { slide } from 'svelte/transition';
	import { cubicOut } from 'svelte/easing';
	import { sortTasks, DEFAULT_TASK_BOARD_SORT, type TaskSort } from '$lib/utils/sort';

	export type BoardGroup = 'project' | 'status' | 'priority' | 'assignee' | 'none';
	export type BoardSub = 'none' | 'status' | 'priority' | 'assignee';

	interface Props {
		tasks: TaskSummary[];
		group?: BoardGroup;
		sub?: BoardSub;
		// Card order inside each column / subgroup (see $lib/utils/sort).
		sort?: TaskSort;
		onSelect?: (t: TaskSummary) => void;
		onAddInProject?: (pid: ProjectId, statusId?: StatusId) => void;
		// View-state key (e.g. 'tasks') to remember collapsed columns under.
		// Omitted → collapse state is session-only, as before.
		persistKey?: string;
		// Server-persisted snapshot of collapsed ids per grouping, used as the
		// SSR/first-paint fallback when localStorage isn't available yet.
		initialCollapsed?: Record<string, string[]>;
		// Same, for columns folded into a narrow vertical strip.
		initialFolded?: Record<string, string[]>;
	}
	let {
		tasks,
		group = 'project',
		sub = 'status',
		sort = DEFAULT_TASK_BOARD_SORT,
		onSelect,
		onAddInProject,
		persistKey,
		initialCollapsed,
		initialFolded
	}: Props = $props();

	interface ColumnDef {
		key: string;
		label: string;
		color: string;
		project?: ProjectId;
		statusId?: StatusId;
		priorityId?: PriorityId;
		userId?: string;
		tasks: TaskSummary[];
	}

	let columns = $derived.by<ColumnDef[]>(() => {
		if (group === 'project') {
			// Use the projects exposed by the layout load — falls back to
			// keys that only appear on tasks (defensive in case of drift).
			type ProjectMeta = { key: string; name: string; color: string };
			const dbProjects = (page.data as { projects?: ProjectMeta[] }).projects ?? [];
			const fromTasks = Array.from(new Set(tasks.map((t) => t.project)));
			const orderedKeys = [
				...dbProjects.map((p) => p.key),
				...fromTasks.filter((k) => !dbProjects.some((p) => p.key === k))
			];
			return orderedKeys
				.map((key) => {
					const p = resolveProject(key);
					return {
						key,
						label: p?.name ?? key,
						color: p?.color ?? '#7c7c84',
						project: key as ProjectId,
						tasks: tasks.filter((t) => t.project === key)
					};
				})
				.filter((c) => c.tasks.length > 0);
		}
		if (group === 'status') {
			return TRACKR_STATUSES.map((s) => ({
				key: s.id,
				label: statusLabel(s.id),
				color: s.dot,
				statusId: s.id as StatusId,
				tasks: tasks.filter((t) => t.status === s.id)
			}));
		}
		if (group === 'priority') {
			return [...TRACKR_PRIORITIES].reverse().map((p) => ({
				key: p.id,
				label: priorityLabel(p.id),
				color: p.color,
				priorityId: p.id as PriorityId,
				tasks: tasks.filter((t) => t.priority === p.id)
			}));
		}
		if (group === 'assignee') {
			const ids = Array.from(new Set(tasks.flatMap((t) => t.assignees ?? [t.assignee])));
			return ids
				.map((uid) => {
					const u = resolveUser(uid);
					return {
						key: uid,
						label: u?.name ?? uid,
						color: u?.color ?? '#666',
						userId: uid,
						tasks: tasks.filter((t) => (t.assignees ?? [t.assignee]).includes(uid))
					};
				})
				.sort((a, b) => a.label.localeCompare(b.label));
		}
		return [{ key: 'all', label: m.tasks_all_tasks(), color: 'transparent', tasks }];
	});

	const loadCollapsed = () =>
		persistKey
			? readCollapsed(persistKey, 'boardCollapsed', group, initialCollapsed)
			: new Set<string>();
	let collapsed = $state(loadCollapsed());
	// Groups that start collapsed (finished work: Done, Cancelled) remember
	// being opened in their own set, so the default can't be lost.
	const loadExpanded = () =>
		persistKey ? readCollapsed(persistKey, 'boardExpanded', group) : new Set<string>();
	let expanded = $state(loadExpanded());
	// Whole columns folded into a narrow strip with a vertical header; keyed
	// by column key, so remembered per grouping like the sub-groups above.
	const loadFolded = () =>
		persistKey ? readCollapsed(persistKey, 'boardFolded', group, initialFolded) : new Set<string>();
	let folded = $state(loadFolded());
	// Re-hydrate when the grouping changes — each grouping mode has its own
	// key namespace and its own remembered set. (The mount run just re-reads
	// the same initial value.)
	$effect(() => {
		collapsed = loadCollapsed();
		expanded = loadExpanded();
		folded = loadFolded();
	});
	function toggleFold(col: ColumnDef) {
		const n = new Set(
			folded.has(col.key) ? [...folded].filter((k) => k !== col.key) : [...folded, col.key]
		);
		folded = n;
		if (persistKey) saveCollapsed(persistKey, 'boardFolded', group, n);
	}
	const collapsedByDefault = (g: SubGroupDef) =>
		g.statusId === 'done' || g.statusId === 'cancelled';
	function isCollapsed(g: SubGroupDef): boolean {
		return collapsedByDefault(g) ? !expanded.has(g.key) : collapsed.has(g.key);
	}
	function toggle(g: SubGroupDef) {
		const field = collapsedByDefault(g) ? 'boardExpanded' : 'boardCollapsed';
		const current = field === 'boardExpanded' ? expanded : collapsed;
		const n = new Set(
			current.has(g.key) ? [...current].filter((k) => k !== g.key) : [...current, g.key]
		);
		if (field === 'boardExpanded') expanded = n;
		else collapsed = n;
		if (persistKey) saveCollapsed(persistKey, field, group, n);
	}

	// Map a project key to its detail page. resolveProject doesn't expose the DB
	// id, so read it off page.data (where the route id lives).
	function projectHref(key: string | undefined): string | undefined {
		if (!key) return undefined;
		const p = (page.data as { projects?: { id: string; key: string }[] }).projects?.find(
			(x) => x.key === key
		);
		return p ? `/projects/${p.id}` : undefined;
	}

	interface SubGroupDef {
		key: string;
		label: string;
		color?: string;
		statusId?: StatusId;
		priorityId?: PriorityId;
		userId?: string;
		tasks: TaskSummary[];
	}

	// Each sub-group opens with its first FIRST cards so a column stays
	// scannable; "Show N more" opens it, and from then on further pages load
	// as the sentinel nears the viewport. Headers always show the full count.
	const FIRST = 5;
	const PAGE = 40;
	let shown = $state<Record<string, number>>({});
	function limitFor(key: string): number {
		return shown[key] ?? FIRST;
	}
	function showMore(key: string) {
		shown[key] = limitFor(key) + PAGE;
	}
	$effect(() => {
		void group;
		void sub;
		shown = {};
	});

	function subGroupsForColumn(col: ColumnDef): SubGroupDef[] {
		const items = col.tasks;
		if (sub === 'none' || sub === group) {
			return [
				{
					key: `${col.key}:all`,
					label: '',
					tasks: sortTasks(items, sort)
				}
			];
		}
		if (sub === 'status') {
			return TRACKR_STATUSES.map((s) => ({
				key: `${col.key}:${s.id}`,
				label: statusLabel(s.id),
				color: s.dot,
				statusId: s.id as StatusId,
				tasks: sortTasks(
					items.filter((t) => t.status === s.id),
					sort
				)
			})).filter((g) => g.tasks.length > 0);
		}
		if (sub === 'priority') {
			return [...TRACKR_PRIORITIES]
				.reverse()
				.map((p) => ({
					key: `${col.key}:${p.id}`,
					label: priorityLabel(p.id),
					color: p.color,
					priorityId: p.id as PriorityId,
					tasks: sortTasks(
						items.filter((t) => t.priority === p.id),
						sort
					)
				}))
				.filter((g) => g.tasks.length > 0);
		}
		// assignee
		const ids = Array.from(new Set(items.flatMap((t) => t.assignees ?? [t.assignee])));
		return ids
			.map((uid) => {
				const u = resolveUser(uid);
				return {
					key: `${col.key}:${uid}`,
					label: u?.name ?? uid,
					color: u?.color,
					userId: uid,
					tasks: sortTasks(
						items.filter((t) => (t.assignees ?? [t.assignee]).includes(uid)),
						sort
					)
				};
			})
			.filter((g) => g.tasks.length > 0)
			.sort((a, b) => a.label.localeCompare(b.label));
	}
</script>

<div class="min-h-0 flex-1 overflow-x-auto overflow-y-hidden">
	<div class="flex h-full">
		{#each columns as col (col.key)}
			{#if folded.has(col.key)}
				<!-- Folded column: a narrow strip with the header turned on its
				     side (icon, name, count); clicking anywhere unfolds it. -->
				<button
					type="button"
					onclick={() => toggleFold(col)}
					aria-label={m.tasks_expand_column({ name: col.label })}
					title={m.tasks_expand_column({ name: col.label })}
					class="flex w-12 shrink-0 flex-col items-center gap-2.5 border-r border-border/50 pt-[17px] pb-4 text-text-2 transition-colors last:border-r-0 hover:bg-surface/60 hover:text-text"
				>
					{@render colIcon(col)}
					<span
						class="min-h-0 overflow-hidden text-[14px] font-medium text-ellipsis whitespace-nowrap [writing-mode:vertical-rl]"
						>{col.label}</span
					>
					<span class="font-mono text-[12px] text-text-4">{col.tasks.length}</span>
				</button>
			{:else}
				{@const groups = subGroupsForColumn(col)}
				<!-- Column: a quiet header with a hairline under it (it stays put
			     while the cards scroll), the add button shows on hover, and softer
			     dividers between columns. -->
				<div
					class="group/col flex w-[85vw] max-w-[363px] shrink-0 flex-col border-r border-border/50 last:border-r-0"
				>
					<div class="flex h-12 shrink-0 items-center gap-2 border-b border-border/70 px-4">
						{@render colIcon(col)}
						{#if projectHref(col.project)}
							<a
								href={projectHref(col.project)}
								class="truncate text-[14px] font-medium text-text hover:underline"
								title={m.tasks_open_project({ name: col.label })}
							>
								{col.label}
							</a>
						{:else}
							<span class="truncate text-[14px] font-medium text-text">{col.label}</span>
						{/if}
						<span class="font-mono text-[12px] text-text-4">{col.tasks.length}</span>
						<div class="ml-auto flex items-center gap-0.5">
							<button
								type="button"
								aria-label={m.tasks_collapse_column()}
								title={m.tasks_collapse_column()}
								onclick={() => toggleFold(col)}
								class="{ICON_ACTION} opacity-0 group-hover/col:opacity-100 focus-visible:opacity-100"
							>
								<Icon name="chevrons-left" size={14} />
							</button>
							<button
								type="button"
								aria-label={m.tasks_add_task()}
								title={m.tasks_add_task()}
								onclick={() =>
									onAddInProject?.(col.project ?? ('TRACKR' as ProjectId), col.statusId)}
								class="{ICON_ACTION} opacity-0 group-hover/col:opacity-100 focus-visible:opacity-100"
							>
								<Icon name="plus" size={14} />
							</button>
						</div>
					</div>
					<div class="flex-1 space-y-4 overflow-y-auto px-3.5 pb-3">
						{#each groups as g (g.key)}
							{@const groupCollapsed = isCollapsed(g)}
							<div>
								{#if g.label}
									<!-- Group header: label and count, then a hairline to the
								     column edge so each group visibly starts; sticky, so a
								     long group keeps its header in view while scrolling. -->
									<button
										type="button"
										onclick={() => toggle(g)}
										aria-expanded={!groupCollapsed}
										class="group/g sticky top-0 z-[2] -mx-3.5 flex w-[calc(100%+1.75rem)] items-center gap-2 bg-bg px-[18px] pt-3.5 pb-1.5 text-left text-[13px] leading-5 font-medium text-text-2 transition-colors hover:text-text"
									>
										{#if g.statusId}
											<StatusDot status={g.statusId} size={12} />
										{:else if g.priorityId && g.priorityId !== 'none'}
											<PriorityBars priority={g.priorityId} />
										{:else if g.userId}
											{@const u = resolveUser(g.userId)}
											<Avatar user={u} size={15} />
										{:else if g.color}
											<span class="h-2 w-2 rounded-full" style:background={g.color}></span>
										{/if}
										<span>{g.label}</span>
										<span class="font-mono text-[12px] font-normal text-text-4"
											>{g.tasks.length}</span
										>
										<span class="h-px min-w-4 flex-1 bg-border/70" aria-hidden="true"></span>
										<span
											class="text-text-4 transition-transform group-hover/g:text-text-2 {groupCollapsed
												? '-rotate-90'
												: ''}"
										>
											<Icon name="chevron" size={12} />
										</span>
									</button>
								{/if}
								{#if !groupCollapsed}
									<div
										class="{g.label ? 'mt-1' : 'mt-2'} space-y-2"
										transition:slide={{ duration: 180, easing: cubicOut }}
									>
										{#each g.tasks.slice(0, limitFor(g.key)) as t (t.id)}
											<BoardCard
												task={t}
												showStatus={group !== 'status' && sub !== 'status'}
												onclick={() => onSelect?.(t)}
											/>
										{/each}
										{#if g.tasks.length > limitFor(g.key)}
											{#if limitFor(g.key) <= FIRST}
												<!-- First expansion is a deliberate click. -->
												<button
													type="button"
													onclick={() => showMore(g.key)}
													class="flex w-full items-center justify-center gap-1.5 rounded-lg py-1.5 text-[13px] text-text-3 transition-colors hover:bg-surface hover:text-text"
												>
													<Icon name="chevron" size={13} />
													{m.tasks_show_more({ n: g.tasks.length - limitFor(g.key) })}
												</button>
											{:else}
												<button
													type="button"
													use:whenVisible={() => showMore(g.key)}
													onclick={() => showMore(g.key)}
													class="flex w-full items-center justify-center gap-1.5 rounded-lg py-1.5 text-[13px] text-text-3 transition-colors hover:bg-surface hover:text-text"
												>
													<Icon name="chevron" size={13} />
													{m.tasks_show_more({ n: g.tasks.length - limitFor(g.key) })}
												</button>
											{/if}
										{/if}
									</div>
								{/if}
							</div>
						{/each}
						<button
							type="button"
							onclick={() => onAddInProject?.(col.project ?? ('TRACKR' as ProjectId), col.statusId)}
							class="{QUIET_ADD} w-full"
						>
							<Icon name="plus" size={13} />
							{m.tasks_new_task()}
						</button>
					</div>
				</div>
			{/if}
		{/each}
	</div>
</div>

{#snippet colIcon(col: ColumnDef)}
	{#if col.statusId}
		<StatusDot status={col.statusId} size={12} />
	{:else if col.userId}
		{@const u = resolveUser(col.userId)}
		<Avatar user={u} size={17} />
	{:else if col.priorityId && col.priorityId !== 'none'}
		<PriorityBars priority={col.priorityId} />
	{:else if col.color !== 'transparent'}
		<span class="h-2.5 w-2.5 shrink-0 rounded-full" style:background={col.color}></span>
	{/if}
{/snippet}
