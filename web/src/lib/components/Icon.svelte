<script lang="ts">
	import type { Component } from 'svelte';
	import {
		Calendar,
		Ticket,
		Folder,
		Check,
		SquareCheckBig,
		Book,
		File,
		Download,
		Upload,
		Building2,
		Shield,
		Users,
		SlidersVertical,
		List,
		Menu,
		LayoutGrid,
		Kanban,
		ChartGantt,
		Search,
		Bell,
		Plus,
		ChevronsUpDown,
		ChevronDown,
		Ellipsis,
		ChevronRight,
		ChevronsLeft,
		ChevronsRight,
		PanelLeft,
		Funnel,
		Bookmark,
		Logs,
		X,
		Star,
		Settings,
		Link,
		MessageCircle,
		Paperclip,
		ArrowUp,
		ArrowLeft,
		ArrowRight,
		Copy,
		User,
		House,
		RefreshCw,
		Repeat,
		Minus,
		Pause,
		Play,
		LogOut,
		Trash2,
		Pencil,
		Square,
		Bug,
		Triangle,
		TriangleAlert,
		Sparkles
	} from '@lucide/svelte';

	interface Props {
		name: string;
		size?: number;
		stroke?: number;
		class?: string;
	}
	let { name, size = 17, stroke = 1.6, class: cls = '' }: Props = $props();

	// Local name -> lucide component. Keeps the `<Icon name="..." />` API stable
	// so call sites don't need to know about lucide's export names.
	const icons: Record<string, Component> = {
		calendar: Calendar,
		ticket: Ticket,
		folder: Folder,
		more: Ellipsis,
		check: Check,
		'check-square': SquareCheckBig,
		book: Book,
		file: File,
		download: Download,
		upload: Upload,
		org: Building2,
		shield: Shield,
		users: Users,
		sliders: SlidersVertical,
		list: List,
		menu: Menu,
		grid: LayoutGrid,
		board: Kanban,
		timeline: ChartGantt,
		search: Search,
		bell: Bell,
		plus: Plus,
		chevron: ChevronDown,
		'chevrons-vertical': ChevronsUpDown,
		'chevron-r': ChevronRight,
		'chevrons-left': ChevronsLeft,
		'chevrons-right': ChevronsRight,
		sidebar: PanelLeft,
		filter: Funnel,
		bookmark: Bookmark,
		logs: Logs,
		x: X,
		star: Star,
		settings: Settings,
		link: Link,
		msg: MessageCircle,
		paperclip: Paperclip,
		// No paper plane anywhere: sending is the arrow (as in the task comments).
		send: ArrowRight,
		'arrow-up': ArrowUp,
		'arrow-left': ArrowLeft,
		'arrow-right': ArrowRight,
		copy: Copy,
		user: User,
		home: House,
		refresh: RefreshCw,
		repeat: Repeat,
		minus: Minus,
		pause: Pause,
		play: Play,
		logout: LogOut,
		trash: Trash2,
		pencil: Pencil,
		square: Square,
		bug: Bug,
		triangle: Triangle,
		'alert-triangle': TriangleAlert,
		sparkle: Sparkles,
		gear: Settings
	};

	const Cmp = $derived(icons[name]);
</script>

{#if Cmp}
	<Cmp {size} strokeWidth={stroke} class={cls} aria-hidden="true" />
{/if}
