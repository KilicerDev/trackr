# trackr iOS (new)

Native SwiftUI app for iPhone, iPhone Duo and iPad — one universal target.
Successor of `../trackr-mobile-ios/`; both coexist until this one ships.

Open `Trackr.xcodeproj`, pick the **Trackr** scheme and any simulator.

## Layout

```
Trackr.xcodeproj           one app target, synchronized folders (no file lists)
Trackr/                    the app — UI only
  App/                     entry point, RootView (launch → sign-in → shell)
  Shell/                   adaptive navigation: AppSection (single list of
                           destinations), AppShell, ListDetailSplit,
                           SectionPlaceholder
  Features/<Name>/         one folder per feature (SignIn, Settings, Tasks,
                           Tickets, …): screen, card, row, detail
  Design/                  trackr details on top of native iOS: taxonomy
                           colors, mono font, StatusDot, PriorityBars,
                           AvatarView, ProjectIcon, DueLabel, RelativeTime,
                           TagChips, MarkdownText, ChecklistSection, errorAlert
    Board/                 generic board + grouped list for any BoardItem,
                           bucket headers, view-options menu, load overlay,
                           InspectorStack, FoldState, ChoiceMenu
  Resources/               assets, Info.plist
Packages/TrackrKit/        everything that isn't UI — builds/tests without a simulator
  Networking/              APIClient (bearer auth, token rotation), APIError
  API/                     one file per domain: `API.*` shapes + endpoints
  Taxonomy/                web taxonomy mirror (task/ticket/project), dates
  Session/                 AuthSession, accounts, Keychain, server address
  Workspace/               per-server state: Workspace, one store per domain
                           (TaskStore, TicketStore, ProjectStore), Grouping
                           (BoardItem, Bucket), LoadState
```

Rules of thumb:

- **No device checks.** Layout follows the available width (size classes,
  `NavigationSplitView`, `.sidebarAdaptable`). iPad windows resize and the
  Duo folds at runtime, so "which device" is never the right question.
- **New screen** → `Trackr/Features/<Name>/`, then route it in
  `SectionScreen` (AppShell.swift). Navigation entries live only in
  `AppSection`. List/detail screens wrap themselves in `ListDetailSplit`,
  not a raw `NavigationSplitView` (it avoids a second sidebar toggle on iPad).
- **New board section** → like Tasks/Tickets:
  `TrackrKit`: `API/<Domain>.swift`, `Workspace/<Domain>Store.swift` (load,
  optimistic edits) and a `BoardItem` conformance (groups, search, urgency;
  tested). App: `<Name>Screen` wires `BoardView` / `GroupedList`,
  `BoardOptionsMenu`, `LoadStateOverlay` and `InspectorStack` from
  `Design/Board` — the domain only adds `<Name>Card`, `<Name>Row`,
  `<Name>Detail`. `ListDetailSplit` is for plain list → detail sections.
- **Look:** native iOS controls and system colors. trackr-specific are only
  the accent, the web taxonomy colors and mono for keys/dates/counts — use
  the `Design/` pieces instead of re-styling per screen.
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
