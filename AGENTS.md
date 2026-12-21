# HPCBar for coding agents

HPCBar is a macOS menu bar app (Swift 6, SwiftUI, Swift Package Manager, no dependencies) that
shows the status of HPC clusters from public status feeds, and optionally the user's Slurm jobs
over SSH.

## Commands

| Task | Command |
|---|---|
| Build | `swift build` |
| Test | `swift test` |
| Lint | `swift format lint --strict --recursive Sources Tests Scripts Package.swift` |
| Format | `swift format --in-place --recursive Sources Tests Scripts Package.swift` |
| Build the app bundle | `./Scripts/bundle.sh` |
| Render the UI to PNG | `build/HPCBar.app/Contents/MacOS/HPCBar --snapshot build/snapshots` |
| Check the translations | `swift Scripts/check_strings.swift` |

Build, test and lint must pass before a change is done; CI runs the same three. After a UI change,
build the bundle, render the snapshots and look at the PNG files.

## Layout

- `Sources/HPCBarCore`: models, refresh policy, certificate check, Slurm parsing, SSH runner,
  SSH config reading, preferences, storage. No UI. Put logic here so it can be tested.
- `Sources/HPCBarCore/Feeds`: everything about status feeds. `FeedFormat` is the protocol,
  `Formats/` has one file per format, `Catalog.swift` lists the sites.
- `Sources/HPCBar`: the SwiftUI app, one type per file, in a folder per feature (`App`, `Store`,
  `Menu`, `MenuBar`, `Settings`, `Welcome`, `Support`). `StatusStore` owns all state and all
  requests. Views only lay out: what they say and how a form becomes a cluster is in the core
  (`Phrases`, `ClusterDraft`, `Catalog.search`, `Welcome`, `MenuBarText`).
- `Sources/HPCBarCLI`: the `hpcbar` command, a few lines. Its logic is `CommandLineTool` and
  `StatusReport` in the core, where it is tested.
- `Resources/Localization`: one `<language>.lproj` folder per language, copied into the app by
  `Scripts/bundle.sh`. `en.lproj/Localizable.strings` is the reference, with a note for the
  translators above each string that needs one.
- `Tests/HPCBarCoreTests`, `Tests/HPCBarTests`: Swift Testing suites. `Fixtures/` holds real feed
  responses.

## Rules

- Tests never touch the network or SSH. Parsers are tested against fixtures; the store is tested
  with a fake feed and a fake SSH runner.
- Parsers are pure. They take `now` as an argument and never call `Date()`.
- All network access goes through `FeedClient` and `RefreshPolicy`. Do not add another path, and do
  not lower the limits: a feed is read at most once per refresh interval, which is never below 10
  minutes, and the refresh button at most once per `manualMinimum`, never below 30 seconds. A
  site's fallback feed is requested only in a refresh where its feed could not be read. A site's
  supplement is requested only in a refresh where its feed or fallback was read, and once per URL
  in that refresh however many sites share it (`SharedRequests` in `FeedClient`).
- The only command run over SSH is `squeue --me`, with `BatchMode`, only on a user action.
  Certificates and `~/.ssh/config` are read on the Mac; reading them connects to nothing.
- No new dependencies, no telemetry.
- Adding a site or a format touches only `Sources/HPCBarCore/Feeds`, the tests and the
  translations of its texts. Views and `StatusStore` never mention a particular site.
- Text the user reads is written in English in the code, and that English is the key of its
  translations. A literal handed to a SwiftUI view is looked up by SwiftUI; any other text is
  wrapped in `String(localized:)`, also in the core. A string added or reworded goes into
  `Resources/Localization/en.lproj/Localizable.strings` and every other language, and
  `swift Scripts/check_strings.swift` must pass. Write whole sentences, not pieces joined in
  code, and where a count changes the wording write one string for 1 and one for more: tests and
  `swift run` have no translations to take a plural from. Text that comes from a feed, from
  Slurm or from ssh is shown as it is, and the `hpcbar` command speaks English only.
- Every format maps to the same model (`ClusterStatus`) by the same rules: use `Health(keyword:)`
  for status words, and never read an unknown status as operational.
- The `hpcbar` command only reads saved files; it never requests, never writes and has no
  refresh. Its JSON field names and exit codes are relied on by scripts: add fields freely, but
  rename or remove one only with a new `StatusReport.currentVersion`.
- Do not run the app against real clusters or real status pages to test a change. Use fixtures and
  `--snapshot`.
- By default work on the main branch. If requested to create a new branch, name it
  `<your-name>/<meaningful-name>`: a short kebab-case description of the change, e.g.
  `claude/run-code-patch`, `claude/fix-rebase-lanes`; never a random or generated name like
  `claude/serene-newton-b80f25`.
- Commit messages follow Conventional Commits: `<type>(<scope>): <summary>`, imperative and
  lowercase, e.g. `feat(web): add graph selector`, `fix(rebase): keep lanes on abort`,
  `docs(readme): explain skill install`.
  - types: `feat`, `fix`, `docs`, `test`, `refactor`, `perf`, `chore`, `build`, `ci`

## Skills

Step-by-step guides for recurring tasks are in `.skills/`. Read the matching one before you start.

- [`.skills/add-status-site/SKILL.md`](.skills/add-status-site/SKILL.md): support a new site's
  status page, maintenance calendar or announcement feed.

One skill is not kept in this repository. Before you write or change SwiftUI code (anything in
`Sources/HPCBar`), read it and follow it, so that views stay consistent whoever writes them:

- [`swiftui-pro`](https://github.com/twostraws/SwiftUI-Agent-Skill/blob/main/swiftui-pro/SKILL.md):
  modern SwiftUI APIs, maintainability and performance. Where it disagrees with the rules above,
  the rules above win.

One skill is not for working on HPCBar but for agents of people who use it:

- [`.skills/check-cluster-status/SKILL.md`](.skills/check-cluster-status/SKILL.md): check a
  cluster with the `hpcbar` command before submitting jobs. Keep it in step with the command.

Human-facing contribution rules are in [CONTRIBUTING.md](CONTRIBUTING.md).
