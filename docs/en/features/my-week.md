---
title: My Week planning
description: My Week is a personal planning board. Plan tasks onto days and keep a running total of your estimates against an 8-hour day and a 40-hour week.
order: 2
updated: 2026-11-26
---

## How it works

My Week shows seven days (Monday to Sunday) plus an **Unscheduled** section with three tabs: _past_ for planned days that have gone by, _mine_ for your own open tasks, and _others_ for every other open task you can see. Planning is per person: the same task can sit on different days for different people.

Switch between **List** and **Board** in the toolbar. Trackr saves your choice with your view preferences. The board shows a column for each of the seven days, followed by **Unscheduled**. Scroll horizontally to reach the other columns.

- Set a task's planned day from the **Plan for** control in its detail panel, or add a new task directly inside a day with **Add task**.
- Capacity is measured against each task's `estimate`. Tasks with no estimate count as **60 minutes**; when time has been logged, the logged time is used instead.
- Capacity is fixed at **8 hours per day** and **40 hours per week** (Monday to Friday). The header shows planned hours against the week, and each day shows its own load bar.
- When a day exceeds capacity, its bar turns red.

> [!WARNING]
> **Capacity is a soft limit**
>
> Trackr warns but never blocks. You can always over-commit. The goal is visibility, not enforcement.

## Quick capture

In **List** view, the **Add task** composer inside each day understands a little shorthand: type a title, add `+SCM` to pick a project, `!high` for a priority, `@name` to assign someone and `~2h` or `~30m` for an estimate. The task is planned onto the day whose composer you opened.

In **Board** view, choose **Add task** in a day column to open the task form with that day and yourself already selected.

## Navigation

- Move between weeks with the arrows, or jump to a week with `?week=2026-09-07` in the URL. Any date works; it snaps to the Monday of that week.
- Trackr remembers the last week you looked at, so reopening the page brings you back where you were.
- The iOS app plans with times, see below.

## Time grid (iOS app)

In the iOS app, My Week is a time grid: Monday to Friday side by side on iPad (Saturday and Sunday appear when something is planned there), one day at a time on iPhone.

- **Drag a task in.** Long-press a card under **Not scheduled** and drag it onto the grid. It lands as long as what's left of its estimate (1 hour without one), snapped to 15 minutes. Tapping a card offers **Schedule**, which puts it into the next free gap of the day.
- **Move, resize, split.** Long-press a block to drag it to another time or day; pull the grip at its bottom edge to change its length. Releasing a long press without moving opens its menu: open the task, start the timer, **Split** (into two halves you can move separately) or take it off the plan. A task can have several blocks, across days too.
- **Own blocks.** **+ Block** adds a meeting (with a place or link, for example Teams), a break or focus time. These are yours alone; nobody else sees them.
- **Capacity** counts the planned time of task blocks and meetings against 8 hours per day; breaks and focus time don't count. The red line marks the current time.

Placing a task on the grid also plans it onto that day, so the web's day view shows it there. Times are only kept for you: the same task can sit at different times in different people's weeks.

The app reads and writes the grid through `GET /api/v1/week?start=YYYY-MM-DD`, `POST /api/v1/week/blocks` and `PATCH`/`DELETE /api/v1/week/blocks/:id`.
