# trackr iOS (new)

SwiftUI app for iPhone, iPhone Duo and iPad — one universal target, custom UI throughout.
Successor of `../trackr-mobile-ios/`; both coexist until this one ships.

Open `Trackr.xcodeproj`, pick the **Trackr** scheme and any simulator.
For the Mac (Mac Catalyst, same target) pick **My Mac** as destination.
Mac-only code sits behind `#if targetEnvironment(macCatalyst)`; the Mac's
sandbox entitlements are in `Trackr.macos.entitlements`.

## Layout

```
Trackr.xcodeproj           one app target, synchronized folders (no file lists)
Trackr/                    the app — UI only, fully custom ("Light Mono")
  App/                     entry point, RootView (launch → sign-in → shell)
  Shell/                   AppShell (top bar, icon rail on wide windows,
                           floating dock on phones, detail panel placement,
                           modal layer), ShellModel (section, search, open
                           task/ticket, modals), AccountViews (account menu,
                           settings, "coming soon" sections)
  Features/<Name>/         one folder per feature (SignIn, Tasks, Tickets, …);
                           boards share the generic `Board` (TaskBoard.swift)
  Design/                  the design system: Theme (palette, Geist type,
                           radii, motion), Controls (buttons, pills, chips,
                           List/Board switch, toggles, check circle,
                           progress), Avatar + LogoMark, Overlays (anchored
                           popups + toasts), Pickers (calendar, duration,
                           tags, FlowLayout), Formatting
  Resources/               assets, Info.plist, Fonts (Geist, OFL)
Packages/TrackrKit/        everything that isn't UI — builds/tests without a simulator
  Networking/              APIClient (bearer auth, token rotation, multipart),
                           APIError
  API/                     one file per domain: `API.*` shapes + endpoints
  Taxonomy/                web taxonomy mirror (task/ticket/project), dates
  Session/                 AuthSession, accounts, Keychain, server address
  Workspace/               per-server state: Workspace, one store per domain
                           (TaskStore, TicketStore, ProjectStore), TaskTimer,
                           Grouping (BoardItem, Bucket), LoadState
```

Rules of thumb:

- **No native chrome.** No system tab bars, navigation bars, sheets, menus,
  alerts or pickers — everything is drawn by `Design/`: dropdowns are
  `.popup(isPresented:)` (rendered by `OverlayHost` at the window root, so
  they're never clipped), errors are `OverlayCenter.error(_:)` toasts,
  modals go through `ModalLayer`. System UI only where there's no custom
  way in: browser sign-in, the photo/file pickers (`FilePickerButton`),
  Quick Look for non-image attachments and the share sheet.
- **Look:** colors, fonts, radii and springs only from `Theme.swift`
  (`Palette`, `.geist(…)`, `Radius`, `Motion`). Animate with
  `animate(…)` / `Motion.respecting(…)` so Reduce Motion is honored.
  Light and dark: every `Palette` color has both (`Color(light:dark:)`);
  never hard-code `.white`/hex for surfaces or text. The choice (System /
  Hell / Dunkel, Einstellungen) is put on the window (`Appearance.swift`).
- **No device checks.** Layout follows the window width:
  `AppShell.wideMinWidth` switches rail/side panel ↔ dock/bottom sheet;
  screens read `\.isWide`.
- **New section** → `Trackr/Features/<Name>/`, case in `AppSection`, route
  it in `AppShell.sectionScreen`; a detail panel is a `PanelItem` case.
- **Attachments:** files come with the task/ticket detail (and per
  comment/message); bytes load through `AttachmentCache` (bearer-auth
  `GET /api/attachments/:id[?thumb]`). Adding to an existing item posts
  to `/api/attachments`; comments and replies send files multipart.
- **Week:** `WeekStore` holds one week of `schedule_block`s (tasks at a
  time, own meetings/breaks/focus) from `GET /api/v1/week`; the tasks they
  point at go into `TaskStore`. The grid's drag engine (`WeekDrag`) works
  in the `weekSpace` coordinate space: long-press → drag moves, the bottom
  grip resizes, cards from "Nicht eingeplant" drop in as new blocks.
- **Island:** the pill in the top bar (`Shell/Island*.swift`). Compact it
  shows one thing — auto-start prompt › fresh notification (5 s) › running
  timer › today's progress; a tap opens a card (timer, notifications,
  today) in the window's overlay layer, morphing out of the pill, so the
  page never moves. `IslandModel.tick` (every 10 s while active) raises
  "Jetzt geplant" when a task block of today begins and starts the timer
  after 2 minutes without an answer (never over a running one).
- **Projects:** the list and one project with six tabs. `ProjectDetailStore`
  reads `GET /api/v1/projects/:id/workspace` (project, members, tasks, time
  per person/week, entries, meeting notes, permissions) and files/history
  separately; edits go through `PATCH /projects/:id`, `/members`,
  `/archive`. Budget, goal date and per-project feature switches don't
  exist on the server and aren't shown.
- **Wissen** (notes, meetings, wiki): `WissenStore` holds the lists
  (`/api/v1/notes/list`, `/api/v1/wiki`) and patches them in place after
  writes. A document's body is live over Hocuspocus (`/collab`, token from
  `GET /api/v1/collab-token`): `CollabEngine` runs the web's own yjs +
  y-prosemirror + editor schema in JavaScriptCore (no WebView), so what the
  app writes is exactly what the web editor writes; `DocumentBlocks` turns
  the document into native blocks (`Features/Wissen/DocumentBody.swift`).
  The engine bundle is generated — after changing the web editor schema
  run `bun run collab:engine` in `web/` (a web test fails when it's stale).
  "Ins Wiki übernehmen" re-points the note's document to a new wiki page.
  Writable documents open in `DocumentEditor` (one TextKit 2 text view):
  structure rides on the text as attributes (`EditorText`), Return /
  Backspace / toolbar / markdown shortcuts go through `EditorCommands`,
  `BlockFragment` draws bullets, numbers, checkboxes, quote rules and code
  boxes. Every change is written at once *with the version it was made on*;
  if others changed the document meanwhile the session refuses it
  (`CollabSession.Stale`) and the editor replays its change on top (never
  overwriting theirs). Hocuspocus echoes updates to their sender — the
  engine reports whether an update changed anything, so echoes don't count.
  Undo/redo is Yjs' (only this client's own changes).
- **Timer:** the server only stores time-log entries, so the running
  stopwatch lives on the device (`TaskTimer`, per server, survives
  relaunch); stopping logs the minutes via `POST /tasks/:id/time`.
- **Go easy on the server.** Stores send one list request at a time, keep
  details for a minute (reopening or rotating costs nothing), and after a
  write refetch only the touched item — never the whole list. Explicit
  pull to refresh is the only full reload. New screens follow the same
  rules (see `TaskStore`, `RequestThrottle.swift`). Live updates
  (`LiveUpdates.swift`, server-sent events) follow them too: foreground
  only, bursts collected for a second, one detail request per changed item.
- **New endpoint** → `TrackrKit/API/<Domain>.swift` (shapes + `APIClient`
  extension side by side). Map to UI models in the app, not in the DTOs.
- Swift 6 language mode; the app target defaults to `@MainActor`.

## Local server

Use `skali dev` from the repo root (it runs web + worker against a local
cluster at `https://trackr.localhost`). Fresh database:
`skali dev run migrate` and `skali dev run seed-all` (demo users, password
`demo12345`, e.g. `max.muster@trackr.dev`). Simulators need the dev CA once:
`xcrun simctl keychain <udid> add-root-cert ~/.local/state/skali/dev/skali-dev/ca.crt`.
Then sign in with `trackr.localhost`.

## Tests

```sh
cd Packages/TrackrKit && swift test     # fast, macOS
```

Or ⌘U in Xcode (the Trackr scheme runs TrackrKitTests on a simulator).

## Shipping as an update of the old app

Development uses the bundle ID `com.kilicer.trackr` so both apps install side
by side. To ship as an update of trackr-mobile-ios:

1. Set `PRODUCT_BUNDLE_IDENTIFIER` to `com.kilicer.trackr-mobile-ios`.
2. Keep `MARKETING_VERSION` above the old app's (currently 2.0.0 vs 1.1.3).
3. Sessions carry over: Keychain service and UserDefaults keys match the old
   app (see `KeychainStore` / `AccountStore`).
4. Port what the old app has and this one doesn't yet (push, Live Activity
   extension, `aps-environment` entitlement).
