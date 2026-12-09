# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). This project does
not use semantic versioning: every published tag is date-versioned (for example
`v2026.09.15.91-nightly`), using the build date plus a run number rather than major.minor.patch
numbers. Entries below are grouped by the date-versioned tag they shipped in rather than by a
semantic version.

## [Unreleased]

### Changed

- **ScriptDom moved to 180.140.0**, the version OmadaSql.PS bundles. Both modules can be loaded into
  one PowerShell session, where .NET keeps a single copy of the parser: ScriptDom carries assembly
  version 18.0.0.0 in every 180.x package, so whichever module loaded first decided, without an error,
  which parser the other one ran on. The pin stamp makes an existing 180.117.0 download be replaced on
  the next start.

- The query manager's buttons that act on a query are greyed out until one query is selected.
- Creating a query in the query manager asks where to open it: in this tab, in a new tab, or not.
- The history window opens on the Diff View; its tabs are Diff View, New Value, Old Value, Details.
- A selected row in a grid that does not have the focus stays clearly highlighted (it was a light
  grey that was hard to see), in every grid built on the theme.

- **Query manager columns** are now a fixed set, the same as the query details' Properties tab: Id,
  Display name, Connection, Created, Created by, Changed, Changed by, Is Deleted, Deleted, UId. Created
  by and Changed by come from the tenant's SQL Troubleshooting view; Created and Changed from OData
  (CreateTime, ChangeTime), with the history only as a fallback.
- **Grid column widths** no longer jump while scrolling. Each column gets a fixed width from its widest
  value over the rows - not only those on screen - capped at 400 px and still resizable by hand. Result
  grids and the query manager, details, history and help windows. The longest values are found by a
  small helper compiled on first use, so a result of thousands of rows is measured in milliseconds.
- **Toolbar buttons keep their width** when their label changes (Execute / Cancel, Connect /
  Disconnect, Grid / Text): the widest label is reserved.
- The history window's export of every version is now **Export all**, with the default name
  `SQL_History_<query name>_<change date>_all`.
- The history window's Diff View compares lines case-sensitively, so a change that only changes case is
  shown as a change.

- **Toolbar and menu bar, laid out like SQL Server Management Studio.** The row of wide buttons
  that ran off-screen on lower resolutions is replaced by a grouped toolbar (Query, Queries, Run,
  Results, Session) with separators and icon-only buttons except New query, Execute, Grid/Text and
  Connect; it wraps on a narrow window. The *Only my queries* filters (Created / Last updated) moved
  onto the toolbar and the connection selector moved up next to *Save password*. A new menu bar
  (File, Query, Results, Window, Tools, Help) holds every toolbar command plus the result grid and tab
  context menu commands, and acts on the active tab; Help > About shows the startup screen's logo,
  version and copyright in a window. The toolbar is a lighter band with a line under and over it,
  and its groups are packed to the left. The main window's minimum width went from 1461 to 1340
  pixels.
- The query manager, query details and history windows use the main window's background and the
  log and schema windows' buttons (glyph and text).
- **One shared look** (`src/Lib/ui/Theme.xaml`, documented in `docs/UI-THEME.md`): colours, fonts,
  tabs, the toolbar band, dialog buttons and data grids are defined once and merged into every window
  as it is loaded (`Merge-XamlTheme`), and a test resolves every `StaticResource` of every window
  against it. The toolbar is now a band in the tabs' colours (`#E4E8EC`, border `#8A97A6`). The tabs
  in the query details and the history window look like the main window's Results / Messages tabs.
- The history window's version list selects as the result grid does (rows, cells, ranges; Ctrl+C
  copies); the panes show the version the selection is in, and are cleared when it spans several.
  Its Details tab is a Property / Value grid instead of labels and text boxes.
- Restoring a version from the history now marks the tab as changed, so closing it offers to save
  the restored version. It used to leave the tab clean on purpose (a programmatic load is not an
  edit), which with the new close prompts would let a restored version be lost without a word.
- Selecting a saved query marks the tab clean. The unsaved-changes flag used to be cleared only by a
  save, so typing in a tab and then picking a query left that freshly loaded query flagged as changed.
- The Monaco editor reports its text to the host with every change, so the host knows what the editor
  holds without an asynchronous round-trip. The text is never logged.
- The query-name check on "save as new" escapes quotes in the name as OData requires; a name such as
  `Bob's query` used to break the check.

- Releases are now drafted first and published by a maintainer. The release workflow builds the
  package, pushes the tag and creates the GitHub release as a **draft** with the package attached,
  so the generated release notes can be reviewed and edited before anything is public; the run
  summary links to the draft. Publishing the draft notifies followers and starts the new
  `Publish to PSGallery` workflow, which publishes that exact package to the PowerShell Gallery -
  nothing is rebuilt. Before publishing it checks that the tag is a stable release tag, that the
  package was uploaded by the release workflow and matches GitHub's SHA-256 digest of it, and that
  its manifest carries the tag's version (`build/ReleasePackage.ps1`). Nightly pre-releases are
  unchanged.
- **Requires OmadaWeb.PS 2026.09.23.47 or higher** (was 2026.07.09.9). That release is the first with
  sign-in without a password, which the passwordless credential below depends on. Update with
  `Update-Module OmadaWeb.PS`; older versions are no longer supported.
- The session log file now follows the application log level (#157). The log viewer, the console and
  the file filter on one and the same level and never differ: a line is written to the file exactly
  when the viewer shows it, and changing the level in the log viewer applies to the file from the next
  line on, without a restart. Lines buffered before the file opens are filtered when it opens, against
  the level the application is running at by then. This replaces the file's own log level from #121 /
  PR #124, which defaulted to `DEBUG` on the reasoning that the file should be more detailed than the
  window — it did not cover a viewer set *more* verbose than the file, which silently dropped `VERBOSE`
  and `VERBOSE2` entries from the file that the viewer was showing. The `SessionLogFileLogLevel`
  setting is retired; a configuration file that still contains it loads without error and the value is
  ignored. Redaction is unchanged: the file stays behind the same single gate as the window.

### Added

- **Shared dependency alignment check** (`.github/workflows/shared-dependency-alignment.yml`, daily and
  on demand). It compares the dependency locks of this repository, OmadaWeb.PS and OmadaSql.PS and
  fails when a package they share is pinned at different versions. It then replays every load order
  of each shared assembly in a fresh `pwsh` with each module's own loader code, and fails when a
  module ends up running on a file it did not pin. A scheduled failure opens or updates a tracking
  issue. Run it locally with `./build/Invoke-SharedDependencyAlignment.ps1 -OmadaWebPSRoot <path>
  -OmadaSqlPSRoot <path>`.

- **Restore** a deleted query from the query manager, and a **Show** selector there: queries excluding
  deleted (the default), deleted only, or all. The list is read with deleted queries included
  (`DeletedStatus=Both`) and restored through the same undelete web service the application already
  uses for its temporary query object; the application's own temporary objects are never listed. The
  details of a deleted query are shown from the list (OData does not return a deleted object by id),
  and Open, Rename, Delete, Open in Omada and View OData record are greyed out for it. Its history is
  not asked for (the tenant's history service answers 500 for a deleted object), and Compare / restore
  is greyed out. The query details have **Delete** and **Restore** too; after either they show the
  query as it is now.

- **Only my queries** filters (Created / Last updated) in the query manager.
- **View OData record** in the query manager and the query details: the query object's OData record
  in the browser.
- **SQL syntax highlighting** in the query details' SQL tab and the history window's old and new
  value, with the editor's own word lists (Monaco's T-SQL grammar) and colours.
- The query details' History tab: **double-click a row** to open the history window at that version.
- The history window's Details tab shows the query's **UId**.
- **Export selected query** and **Export selected diff** in the history window, with default names
  `SQL_History_<query name>_<change date>_query` / `_diff`.

- **Ad-hoc queries.** Type SQL and execute it without pressing New first. With no saved query
  selected, the editor runs through the temporary `TMP_<InstanceGuid>` object an executed selection
  already used (created, executed, deleted), and no save is attempted, so nothing the user owns is
  created or changed on the tenant. Execute refuses only an ad-hoc query with an empty editor. Save /
  `Ctrl+S` on an ad-hoc query saves it as a new query and asks for its name.
- **Query commands reworked: New, Save, Save as, Rename, Delete.** New clears the editor for a new
  query (offering to save unsaved work first) and creates nothing on the tenant. Save as saves the
  editor as another query. Names are asked for in a pop-up and the Display name field is removed.
  This also fixes New being left disabled for good after a save under a name that already existed.
- **Query manager** (toolbar: Queries). Lists every `C_P_SQLTROUBLESHOOTING` object on the tenant
  with every field OData returns, filterable, with New (an empty query), Open (in place of the active
  tab's query, offering to save its unsaved changes first), Open in new tab, Rename, Delete and
  Details. Cells and rows are selected as in the result grid, and Ctrl+C copies them. Details shows all fields, created/last changed (from the history, which OData does not
  return), the SQL read-only and the full change history, and opens the history window for that query
  to compare and restore versions; a restored version goes into the query's own tab as an unsaved
  change.
- **Keyboard shortcuts** Ctrl+N (new query), Ctrl+Shift+N (new tab) and Ctrl+Shift+E (export the
  results), from one list (`Get-KeyboardShortcut`) that also feeds the Help window and is held to the
  menu bar's gestures by a test.
- **Help window** (Help > Help and keyboard shortcuts): the shortcuts, links to the GitHub project,
  the PowerShell Gallery and the issues, and Report a bug / Request a feature, which open the
  repository's issue form with the version fields of a bug report filled in.
- **Release notes link** on the Help menu and in the Help window, to the GitHub release of the
  running version (release or nightly). Shown only when GitHub confirms that release exists: asked
  of api.github.com when the Help menu or window opens - never at start-up, never for a development
  build, at most once per session, waited for at most two seconds.
- **Open query in Omada** on the toolbar and the Query menu, for the tab's selected query.
- **Open in Omada** in the query manager and the query details: opens the query object's page in
  Omada (`dataobjdlg.aspx?DOID=<id>`) in the default browser. The address is built only from an
  absolute http(s) tenant URL and a numeric id.

- **Rename and delete a saved query**, from two new toolbar buttons. Rename PUTs the name only - the
  editor text and unsaved edits are untouched - after checking the name locally and with the tenant.
  Delete asks first and keeps the text in the editor as an unsaved ad-hoc query. Both are applied to
  every connected tab of the connection pool. Both buttons are enabled only for a selected saved query
  on a connected tab.
- **Save prompts on close.** Closing a tab or the application offers Save / Don't save / Cancel for
  every tab with unsaved changes to a selected query or an unsaved ad-hoc query; an empty editor is
  never offered. Saving while closing is now synchronous, from the text the editor last reported, so a
  tab is torn down only after its save succeeded (a failed save asks whether to close anyway). Closing
  the application previously never asked at all.
- **Ad-hoc query drafts.** An unsaved ad-hoc query is kept in
  `%APPDATA%\OmadaSqlTroubleshooter\config\adhoc-query-drafts.json` while typing and when executed,
  and offered back at the next start - after a normal close and after a crash. Drafts carry the tab's
  connection settings but never a password; `-Reset` discards them.
- The choice dialog can take a text input and a third button, used by the name prompts and the
  Save / Don't save / Cancel question.

- Results to Text, as in SQL Server Management Studio. A new **Grid/Text** toolbar button, or
  **Ctrl+Shift+D** (grid) and **Ctrl+Shift+T** (text), switches the Results pane between the grid
  stack and one text panel holding every statement's result. Each result in the text has a header
  block (statement number, row count, query name and the query on one line), then the columns
  underlined with dashes and `(N row(s) affected)`. The mode is kept per tab and saved with it; the
  mode chosen last is the default for new tabs. Switching does not run the query again.
- The header above each result grid now shows the statement's query on one line, after the row count:
  `Statement 1 - 3 row(s) - --Test query 1 SELECT * FROM Test WHERE Id = 1`. A comment directly above
  the statement is included, so a statement can be recognised by the name the comment gives it. The
  line is cut off at the window edge; hovering shows all of it.
- A credential without a password. Enter only a username to sign in with that account and complete
  the sign-in passwordless (Windows Hello, FIDO2 security key, Authenticator) or by typing the password
  in the sign-in window. The password field is labelled *Password (optional)* with a tooltip explaining
  that it is only needed for password based authentication. Applies to WebView2, and to Browser when it
  runs on WebView2 (`-UseWebView2Auth`); OAuth keeps requiring the client secret, and Browser on Selenium
  keeps requiring the password, because it would submit an empty one. Clearing the password field also
  clears the saved password. The credential is now built in one place (`Update-TabCredential`) for the username and password
  fields, a switch of authentication option and a restored tab, so they can no longer disagree.

- Auto-merge for Dependabot's GitHub Actions updates, gated on reputation. Auto-merge is enabled on
  such a pull request when every update in it is a semver patch or minor update, its GitHub release
  is at least 3 days old, the action repository's OpenSSF Scorecard (via deps.dev) is at least 7.0
  with a perfect `Dangerous-Workflow` score, and it holds nothing but verified Dependabot commits to
  workflow files. The workflow then starts `PR Validation` itself, and GitHub merges once that and
  `Dependency Review` pass. Everything else - NuGet bumps included - gets a comment explaining why
  and waits for review as before. Policy in `build/DependabotAutoMerge.psd1`; see
  [Dependabot auto-merge](SECURITY.md#dependabot-auto-merge). `PR Validation` can now be dispatched
  for a pull request through its `pr_number` input.

- Complexity and test-strength gates in the build (#109). Pull request validation now measures the
  changed `src/Lib` files with PSComplexity (at most 15 cyclomatic / 15 cognitive per unit, with the
  units already over that recorded in `complexity-baseline.json` and not allowed to get worse) and
  with PSMutant mutation testing (the file's own tests must catch at least 73% of injected faults),
  reported as a **Quality gates (changed code)** check. A weekly workflow measures the whole tree
  and keeps one bug per failing gate up to date. The build modules are now pinned to exact versions
  in `build/BuildModules.psd1`, and the test runner moves to Pester 6.2.0. Nothing about the
  published module changes.
- Every database's schema is loaded on connect, and the connection list is reduced to the databases
  actually in use (#165). The schema window used to fetch a database's schema the first time you
  expanded its node, so every unopened node was a stall and cross-database completion only worked for
  the databases you happened to open. Now the schemas are requested as soon as the connection list is
  known — one background request per connection, reusing the per-pool cache and the in-flight check, so
  nothing is fetched twice and the window never blocks. **Refresh schema** now re-fetches every
  database in the session rather than only the selected one. When background requests are unavailable
  the preload is skipped entirely and the old on-expand fetch still applies, because the alternative
  would be one blocking request per database at connect.
- Data connections that address no deployed database are no longer offered (#165). Not every published
  connection points at a database that exists: with ODW ingestion enabled, `ODWMD`,
  `Source System Data DB` and `ODWS` are published and unused. The tenant's ingestion flag is read from
  the settings Omada embeds in its own pages — one request, no side effects, cached per session — and
  those three are then absent from the data connection dropdown, the schema window and the editor's
  cross-database completion alike. The match is exact and case-insensitive on the connection's name,
  never a substring, so a connection merely *containing* one of those names is kept. If the flag is
  absent, false, or could not be read, nothing is filtered: offering a database that does not work is a
  smaller failure than hiding one you need.

- Every database in the SQL schema window, and completion across databases (#158). The schema window
  now lists one collapsible node per data connection and loads each one's schema **the first time you
  expand it**, so opening the window still costs a single round trip no matter how many connections
  the tenant has; the wildcard filter works across the new level, and a database that has not been
  loaded matches on its own name only. In the editor, `[DatabaseA].` completes that database's
  schemas and `[DatabaseA].[Schema].` its tables — fetched in the background the first time a
  database is named, and served from the per-pool cache with no request after that. Bracketed
  identifiers are now understood by the completion parser generally, so `FROM [dbo].[Person] p`
  resolves its alias where it previously did not. The schema validation pass also checks
  `[DatabaseA].[Schema].[Table]` names once that database's schema is cached, which additionally
  restores the column diagnostics of local tables in a query that joins another database — those
  were previously suppressed for the whole query. It still never makes a request of its own, so a
  database that has not been loaded is left alone exactly as before.

- Explicit database selection inside the SQL query (#152). `SELECT * FROM [Db].[Schema].[Table]`,
  `Db.Schema.Table` and `[Db]..[Table]` now run against the named database whatever the **Data
  connection** dropdown has selected, and `USE [Db]` switches the dropdown, the status bar and the
  loaded schema and sticks for later executions. The name is resolved client-side against the data
  connection list, so nothing changes about what Omada receives: the prefix and the `USE` are
  stripped from the text that is posted, and the query stored on the data object stays the original
  text. The database is resolved **per statement**, on top of #151, so one script may span databases
  — each statement runs against its own connection with its own result grid, and a `USE` applies
  from its own statement onward. An unknown database, a single statement addressing two databases,
  and a four-part linked-server name are all rejected before any request is made. Works identically
  for selection execution, and costs a query with no prefix nothing.

### Fixed

- **No more running silently on another module's older DLL.** When OmadaWeb.PS or OmadaSql.PS had
  already loaded an older WebView2 or ScriptDom into the PowerShell session, loading this module's
  newer copy returned the older one without an error (or failed with "Assembly with same name is
  already loaded", which was ignored). The module now checks what is loaded first, with the same
  Load / Reuse / Conflict rule OmadaWeb.PS uses: a same-or-newer copy is reused, an older one stops
  the start with a message that names the file and asks for a new PowerShell session. For ScriptDom,
  whose assembly version is the same in every 180.x package, the file version decides; a conflict
  there switches syntax validation off and the log warning now says why.

- A warning or error dialog no longer adds "OK" to the output of the function that logged it. Every
  function that logged a warning and then returned nothing returned "OK" instead - the query manager's
  "Select a query first" was followed by its action running without a query ("Cannot bind argument to
  parameter 'DoId' because it is an empty string", and a delete of query '').
- The query manager's "Only my queries" filters did nothing unless one of the main window's filters was
  on: the user name they compare with was only read for those. The query manager now reads it itself
  (`Get-OmadaIdentityUserName`).
- The history window, opened from the query details, got the focus taken away from it by the main
  window.
- The history window's Export all and Restore buttons were cut off.

- The query details showed no Created / Created by: they were taken from a history entry named exactly
  "Create", which a tenant need not have. They now come from OData and the SQL Troubleshooting view,
  and the history fallback also accepts "Created" / "Creation".
- Starting the application again in the same PowerShell session no longer leaves the previous run's
  timers running. The 50 ms completion poll timer (which also drives the session keep-alive) and the
  validation, schema-filter and E2E timers belong to the thread's dispatcher, which outlives a run,
  and were never stopped, so each run added another set ticking against the newest run's state. They
  are now stopped when a run ends and before a run starts (`Stop-ApplicationTimer`).
- The "Password (optional):" label no longer runs under its box.
- The query manager and the history window no longer close when a query cannot be opened in a tab
  because all tabs are in use; the warning is shown and the window stays open.
- The query details' History and Properties tabs scroll horizontally when a row is wider than the
  window, instead of cutting it off.
- The query editor no longer freezes while typing (#185). After every pause in typing, the client-side
  validation (#61) - the T-SQL parse, the schema check and the Omada compatibility rules - ran on the
  UI thread, which held the window for half a second to a second on an ordinary query, and longer on a
  large one. It now runs on a background worker, and only the markers are applied on the UI thread; a
  result for text that has changed since, or for a tab that has closed, is discarded. The first
  validation of a session runs on the UI thread while the worker starts, as does validation when no
  worker can be started. The validation itself is also several times faster: the syntax tree is walked
  once per pass instead of dozens of times, and only the properties that can hold a child are read.
  Typing itself does less on the UI thread as well: no log lines per keystroke, the tab title is only
  rebuilt when the unsaved-changes marker appears, and the validation defaults are read once. The
  markers shown are unchanged.

- Changing the data connection of an existing query now takes effect (#179). Selecting another
  connection without editing the query text left the query executing against the previous one: the
  connection was only written to the saved query object together with a changed text, so an unchanged
  text meant no save at all, and a single statement executes the saved object with the connection
  stored on it. The connection is now compared with the one the server holds and saved whenever it
  differs, on Execute as well as on Save. With no connection selected, the stored one is left as is.

- <kbd>Ctrl</kbd>+<kbd>C</kbd> and the other three copy shortcuts in a result grid (#166). Pressing
  them with cells or rows selected logged `You cannot call a method on a null-valued expression` and
  copied nothing, while the same copy from the context menu worked. The shortcuts re-raised the shared
  menu item's `Click` event, and they do that from inside a `.GetNewClosure()` scriptblock — which runs
  in a detached dynamic module whose scope does not include this module's `$Script:` variables, so
  every one of those menu-item variables read as `$null`. They now call `Copy-DataGridToClipboard`
  directly, exactly as each menu item's own handler does; commands resolve from a closure where
  variables do not. <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>C</kbd>,
  <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>P</kbd> and <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>S</kbd> were
  broken by the same cause and are fixed with it.
- The column-selection anchor is cleared when focus moves to another result grid (#166). The same
  closure-scope detachment silently swallowed the `$null` assignment that clears it, so a
  shift-click in a newly focused grid range-selected from a column in the grid just left. The clear now
  goes through `Clear-DataGridColumnSelectionAnchor`, which owns the write in the scope that owns the
  state. This one failed with no error and no log line, which is why it is called out separately.

## [Baseline] - 2026-09-16

*This changelog was introduced on this date; earlier releases are not itemised here. The
highlights below summarise the feature set as it stands at tag `v2026.09.16.93-nightly`.
Per-release history before this point is on the
[GitHub Releases page](https://github.com/Fortigi/OmadaSqlTroubleshooter/releases).*

### Highlights

- Opt-in session log file, rotated per session and split into 5 MB parts, with an on/off toggle in
  the log window.
- Supply-chain security gate for CI: cooldown period, GitHub Dependency Review, SHA-pinned actions,
  and Harden-Runner.
- Client-side SQL pre-validation covering T-SQL syntax (ScriptDom) and schema-aware, Omada
  compatibility rules.
- Background worker execution for queries, off the UI thread, with progress reporting and
  cancellation.
- Hash-verified, pinned WebView2 SDK download and bundling at build time.
- Central log-redaction layer so credentials, tokens and result data are no longer serialized into
  logs.
- Context-aware SQL auto-completion in the Monaco editor.
- Tabbed multi-connection support.
- Wildcard filter on the SQL schema tree.
- Mock Omada instance for testing without a live tenant.
- Third-party notices and privacy documentation.
- Nightly builds published to the PowerShell Gallery as pre-release packages.
- A status bar and a Messages tab in place of popups and modals; the status bar message can be
  shown in full on hover and reports what an execute did and which query it ran.
- Single-sourced tab connection state, so the UI cannot disagree with itself and a disconnected tab
  cannot be silently reconnected by the startup schema push.
- PR validation reports results against the PR head instead of main, and no longer runs a Windows
  PowerShell 5.1 leg.
- The chosen log level in the log viewer persists across restarts.

[Unreleased]: https://github.com/Fortigi/OmadaSqlTroubleshooter/compare/v2026.09.16.93-nightly...HEAD
[Baseline]: https://github.com/Fortigi/OmadaSqlTroubleshooter/releases/tag/v2026.09.16.93-nightly
