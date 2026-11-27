---
name: add-status-source
description: Add support for a new HPC site's status feed to HPCBar - a status page with service health, a scheduled-maintenance calendar, or an announcement feed. Use when asked to add a cluster, site, centre, status page or maintenance calendar that HPCBar cannot read yet.
---

# Add a status source

A **source** is one feed format at one URL, such as the JSC status API. A **cluster** is a user's
entry that points at a source and selects its own lines from the feed with `match` patterns. Many
clusters share one source, and the feed is downloaded once for all of them.

So first decide which of these the request is:

- The site already has a source (`jsc`, `naiss`, `cineca`) and the user wants another machine
  there. That needs no code: they add a cluster in **Settings → Clusters** with a different `match`.
  Say so and stop.
- The site has no feed at all. That also needs no code: the `none` source shows jobs and
  certificate only.
- The site publishes a feed HPCBar cannot read. Continue below.

## 1. Check the feed

Find the URL the site's status page loads its data from (browser developer tools, network tab).
The feed must be:

- **public**: no login, token or cookie;
- **one URL** for the whole site. `FeedClient` requests `provider.url` once per source, so a feed
  that needs one request per cluster does not fit; raise that in the issue instead of working
  around it;
- **machine-readable**, preferably JSON. Scraping HTML is a last resort and needs the maintainer's
  agreement first, because it breaks silently when the page changes.

If any of these fails, stop and report it instead of building something fragile.

## 2. Save a real response as a fixture

Download the feed once and save it unmodified as
`Tests/HPCBarCoreTests/Fixtures/<source>.json`. Note the date and time you saved it; the tests need
a fixed `now` close to it.

- Fetch it once. Do not poll the site while developing; work from the file.
- Check that it contains no personal data.
- If the feed is not JSON, save it with its real extension and extend the `fixture(_:)` helper in
  `Tests/HPCBarCoreTests/HPCBarCoreTests.swift`, which loads `.json` only.

## 3. Add the `Source` case

In `Sources/HPCBarCore/Models.swift`, add a case to `enum Source` and fill in every switch in it:

| Property | What to write |
|---|---|
| `displayName` | The site's name as its users say it, e.g. `"CINECA"` |
| `summary` | What the feed provides, e.g. `"Scheduled maintenance"` |
| `matchHint` | What `match` is compared against, with real examples from the fixture |
| `defaultStatusPage` | The human-readable status page, not the feed URL |

The raw value (the case name) is written to users' `clusters.json` and used as the cache key. Pick
a short lowercase name and never rename an existing one.

## 4. Write the provider

In `Sources/HPCBarCore/Providers.swift`, add a `StatusProvider` struct under its own `// MARK:`
with the status page URL, and return it from the `Source.provider` switch. Copy the existing
provider closest to your feed:

| The feed has | Copy | Fill in `ClusterStatus` |
|---|---|---|
| Health per service | `JSCProvider` | `services`, and `maintenances` if present |
| Scheduled maintenance | `CinecaProvider` | `maintenances` |
| Announcements | `NAISSProvider` | `news` |

A feed with several of these fills several fields.

Requirements for `parse(_:for:now:)`:

- It is pure: no network, no `Date()`. Use the `now` argument.
- Keep only what belongs to the cluster with `cluster.matches(text)`. Match against the field a
  user would recognise (service name, event title, category).
- Decode with private `Decodable` structs that declare only the fields you use. Property names
  mirror the JSON keys, as in the existing providers.
- **Health**: map the site's scale to `Health` (`ok`, `degraded`, `major`, `down`) in a `static
  func` so it can be tested value by value. Leave `services` empty if the feed has no health; the
  card then shows a neutral grey dot rather than a false "Operational".
- **Maintenance**: drop windows that are over (`(end ?? start) > now`), keep one that is running,
  sort by `start`. Set `end` when the feed has it; without it the menu bar cannot show
  "maintenance in progress". Set `url` when the event has its own page.
- **Dates**: convert to `Date` with the right time zone. `parseISODate` handles ISO 8601 with a
  zone; `parseUTCDate` handles `2026-12-15 07:00:00` in UTC. If the feed gives local times without
  a zone, prefer a UTC field when there is one, otherwise add a helper with the site's zone.
- **News**: limit by age and count like `NAISSProvider`, newest first.

## 5. Finish the UI text

`swift build` now fails on every switch over `Source` that lacks the new case. Fix each one. The
one outside `HPCBarCore` is `emptyText` in `Sources/HPCBar/MenuView.swift`: what the card says when
nothing matches, e.g. `"No maintenance scheduled"`.

Settings lists sources from `Source.allCases`, so the new one appears there by itself. Do not add
it to `Cluster.defaults`.

## 6. Test against the fixture

Add a `@Suite struct <Name>ProviderTests` to `Tests/HPCBarCoreTests/HPCBarCoreTests.swift`. The
file's shared `now` is 2026-11-27T12:00:00Z; if your fixture was saved on another day, define a
`now` inside your suite. Cover at least:

- only items matching the cluster are kept, and another cluster on the same feed is excluded;
- the values parsed from the fixture (names, health, dates compared with `date("…")`);
- past maintenance is dropped and a running one is kept, by calling `parse` with a later `now`;
- every step of the health mapping, as a parameterised test;
- `health == nil` if the feed has no health.

## 7. Document it

Add a row to the source table in `README.md` (section "Settings"): the `source` value, the feed and
what it provides. Mention the new source in the first bullet of the introduction.

## 8. Verify

```bash
swift build && swift test
```

```bash
swift format lint --strict --recursive Sources Tests Scripts Package.swift
```

All must pass. In the pull request, say which site and feed URL this adds, when the fixture was
saved, and anything the feed cannot tell (no health, no end times).

## Do not

- Add a dependency (an HTML, RSS or iCalendar parser included) without the maintainer's agreement.
- Change `FeedClient`, `RefreshPolicy` or the request limits to suit one feed.
- Request the live feed from tests, or repeatedly while developing.
- Edit or trim another source's fixture.
