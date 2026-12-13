# Contributing to HPCBar

Thanks for helping. The most useful contribution is support for another site's status page, so
that people at that site can use HPCBar too. Bug reports and fixes are just as welcome.

## Before you start

- For a bug or a small fix, open a pull request directly.
- For a new site or a larger change, open an issue first so we can agree on the approach. The
  "New site" issue form asks for what is needed.

## Set up

You need a Mac with Apple Silicon, macOS 14 or later and Xcode 16 or later (or a Swift 6
toolchain). There are no dependencies to install.

```bash
git clone https://github.com/laitifranz/hpcbar.git && cd hpcbar
```

Build the app bundle and open it:

```bash
./Scripts/bundle.sh
```

```bash
open build/HPCBar.app
```

## Check your change

CI runs these three on every pull request. Run them before you push.

```bash
swift build
```

```bash
swift test
```

```bash
swift format lint --strict --recursive Sources Tests Scripts Package.swift
```

To fix formatting automatically:

```bash
swift format --in-place --recursive Sources Tests Scripts Package.swift
```

The style is in [`.swift-format`](.swift-format): 4 spaces, 120 columns.

Tests never touch the network. Feed parsers are tested against real responses saved in
`Tests/HPCBarCoreTests/Fixtures`.

### Checking the UI

A change to the menu or the settings should be looked at, not only compiled. This renders the menu
and every settings pane to PNG files from cached and sample data, without any network or SSH
connection:

```bash
build/HPCBar.app/Contents/MacOS/HPCBar --snapshot build/snapshots
```

To see it in another language, add the language to the command:

```bash
build/HPCBar.app/Contents/MacOS/HPCBar --snapshot build/snapshots-it -AppleLanguages "(it)"
```

The screenshots of the menu on the website are `menu.png` and `menu-jobs.png` from that folder,
rendered in light appearance (add `-NSRequiresAquaSystemAppearance YES`) and copied to
`docs/site/screenshots`. The README shows them in the website's frame, which is drawn into the
files in `docs/readme`:

```bash
swift Scripts/frame_screenshots.swift docs/readme docs/site/screenshots/menu.png:down,none,none,ok docs/site/screenshots/menu-jobs.png:ok,ok,ok,none
```

### Translations

HPCBar is translated into Italian, French, Spanish and German. The English text in the code is the
key of each translation, and the translations are in `Resources/Localization`, one folder per
language. When you add or reword text, change `en.lproj/Localizable.strings` and the other
languages to match, then check that nothing was left behind:

```bash
swift Scripts/check_strings.swift
```

A correction to a translation, or a new language, is a welcome pull request: copy `en.lproj`,
translate the right-hand side of each line and leave the left-hand side alone.

If you change SwiftUI code with a coding agent, give it the
[`swiftui-pro` skill](https://github.com/twostraws/SwiftUI-Agent-Skill/blob/main/swiftui-pro/SKILL.md)
first, so that views stay consistent whoever writes them. [AGENTS.md](AGENTS.md) tells agents the
same.

`--selftest-popover` opens the real popover, hides and shows clusters on a temporary copy of the
data folder, and prints its size at each step. It requests no feed and runs no SSH.

## Open a pull request

1. Fork the repository and create a branch from `main`.
2. Make the change, with tests for any new parsing or policy logic.
3. Run the three checks above.
4. Open the pull request and fill in the template. Add a screenshot for a UI change.

Keep a pull request to one topic. Name the branch `<your-name>/<meaningful-name>`, a short
kebab-case description of the change such as `ada/add-nesi-site`.

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org):
`<type>(<scope>): <summary>`, imperative and lowercase, like
`feat(feeds): allow clusters without a status page`. The types are `feat`, `fix`, `docs`, `test`,
`refactor`, `perf`, `chore`, `build` and `ci`.

## Ground rules

These keep HPCBar safe to run against shared infrastructure. A change that breaks one of them will
not be merged.

- **Be polite to status pages.** Every request goes through `RefreshPolicy`: one request per feed
  per interval, which is never below 10 minutes, with back-off after failures. The refresh button
  has its own limit, never below 30 seconds.
- **Public feeds only.** No logins, tokens or cookies for status data.
- **SSH stays minimal.** One `squeue --me` per cluster, only when the user opens the menu or
  presses refresh, always with `BatchMode`. HPCBar must never cause a sign-in prompt.
- **No dependencies and no telemetry.**

## Project layout

- `Sources/HPCBarCore`: models, refresh policy, certificate check, Slurm parsing, SSH runner,
  storage. No UI. Logic goes here, where it can be tested: also what the views say (`Phrases`)
  and how the cluster form becomes a cluster (`ClusterDraft`).
- `Sources/HPCBarCore/Feeds`: status feeds. `FeedFormat` is the protocol, `Formats/` has one file
  per format, and `Catalog.swift` lists the sites.
- `Sources/HPCBar`: the SwiftUI menu bar app, one type per file, in a folder per feature (`App`,
  `Store`, `Menu`, `MenuBar`, `Settings`, `Welcome`, `Support`). `StatusStore` owns all state and
  requests; views only lay out.
- `Sources/HPCBarCLI`: the `hpcbar` command. Its logic lives in the core (`CommandLineTool`,
  `StatusReport`); `Scripts/bundle.sh` puts it in `HPCBar.app/Contents/Helpers`.
- `Tests/HPCBarCoreTests`: tests of the core: parsers against the saved feed responses in
  `Fixtures/`, policy, storage, notification rules, the `hpcbar` command, and the view logic.
- `Tests/HPCBarTests`: store tests (request counting, adding, renaming and removing clusters,
  jobs, pausing, saving settings) with a fake feed and a fake SSH runner.
- `Scripts/bundle.sh`: builds `build/HPCBar.app`.

## Adding a site

HPCBar separates **formats** (a way of publishing status, such as an Atlassian Statuspage) from
**sites** (a place using a format).

- **A site on a format that exists** is one entry in `Catalog.builtIn`
  (`Sources/HPCBarCore/Feeds/Catalog.swift`): an id, a name, the feed URL, the status page and the
  clusters users can tick, plus one saved response as a fixture. The catalog tests check it
  without a test of its own.
- **A new format** is one file in `Sources/HPCBarCore/Feeds/Formats` conforming to `FeedFormat`,
  real responses saved as fixtures, and tests against them.

Neither touches the app's views or `StatusStore`. Every format maps to the same model by the same
rules, so a site's "partial outage" and another's "major" look the same in the menu:

| The site says | HPCBar shows |
|---|---|
| operational, up, online | Operational |
| degraded performance, minor | Degraded |
| partial outage, major | Major incident |
| major outage, critical, down, offline | Unavailable |
| under maintenance | A maintenance window running now, not a health level |
| anything unrecognised | No health information, never "Operational" |

The full steps are in [`.skills/add-status-site/SKILL.md`](.skills/add-status-site/SKILL.md). It
is written for coding agents and reads fine as a checklist for people.

## The app icon

The icon is drawn in Figma and exported to `Resources/AppIcon.svg`. After replacing that file,
regenerate `Resources/AppIcon.icns`:

```bash
swift Scripts/make_icon.swift
```

## Releases

The version is the git tag and is written nowhere else. `Scripts/bundle.sh` reads the latest tag
for the version and counts the commits for the build number, and the app sends that version to
status pages in its `User-Agent`.

Maintainers release from an up-to-date `main`:

```bash
./Scripts/release.sh 0.3.0
```

The script runs the lint and the tests, then creates and pushes the tag `v0.3.0`. The release
workflow checks that the app builds from the tag and publishes a GitHub release with generated
notes. It attaches no app: until releases are signed and notarized, a downloaded build would be
stopped by Gatekeeper, so people build HPCBar from source.

## License

By contributing you agree that your contribution is released under the [MIT License](LICENSE).
