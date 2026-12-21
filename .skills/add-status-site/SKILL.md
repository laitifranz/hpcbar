---
name: add-status-site
description: Add support for a new HPC site's status feed to HPCBar - a status page with service health, a scheduled-maintenance calendar, or an announcement feed. Use when asked to add a cluster, site, centre, status page or maintenance calendar that HPCBar cannot read yet.
---

# Add a status site

Three words to keep apart:

- A **format** is one way of publishing status, such as the JSC status API or an Atlassian
  Statuspage. It is a Swift type in `Sources/HPCBarCore/Feeds/Formats` that turns the raw feed
  into `ClusterStatus`, the one model the rest of the app understands.
- A **site** is a place that uses a format: a name, a feed URL, a status page and the clusters
  it runs. Sites are the entries of `Catalog.builtIn` in `Sources/HPCBarCore/Feeds/Catalog.swift`.
  The clusters listed there are what users tick in **Settings → Clusters → +**.
- A **cluster** is a user's entry that points at a site and selects its own lines from the feed
  with `match` patterns. Many clusters share one site, and the feed is downloaded once for all.

Nothing outside `Feeds/` and the tests changes when a site or a format is added. If you find
yourself editing `StatusStore`, a view or `Models.swift`, stop: the design is being bypassed.

## 1. Decide what is needed

| Situation | What to do |
|---|---|
| The site is in the catalog and the user wants another machine there | For themselves: no code, they add a custom cluster in **Settings → Clusters** with its own `match`. For everyone: add it to the site's `clusters` (steps 6 to 8). |
| The site has no feed at all | No code. A custom cluster with site "None (jobs only)" shows jobs and certificate. |
| The site uses a format that exists (same product as a site in the catalog) | Add a catalog entry and its fixture: steps 2, 3 and 6 to 8. |
| The site publishes a feed no format can read | Write a format too: all steps. |

## 2. Check the feed

Find the URL the site's status page loads its data from (browser developer tools, network tab).
The feed must be:

- **public**: no login, token or cookie;
- **for the whole site**: a fixed, small set of URLs (one is best, two or three are fine) that
  cover every cluster there. A feed that needs one request per cluster does not fit;
- **machine-readable**, preferably JSON. Scraping HTML is a last resort and needs the maintainer's
  agreement first, because it breaks silently when the page changes.

If any of these fails, stop and report it instead of building something fragile.

## 3. Save real responses as fixtures

Every site has its own fixtures, also on a format that exists, because they prove that the
site's cluster names match its feed. Download each URL once and save it unmodified in
`Tests/HPCBarCoreTests/Fixtures/`, named after the site id: `pawsey.json`, or `lumi-1.json`,
`lumi-2.json`, `lumi-3.json` in request order for a format with several requests. Note the date
and time you saved them; the tests need a fixed `now` close to it.

- Fetch once. Do not poll the site while developing; work from the files.
- Check that they contain no personal data.
- An RSS or Atom feed is saved as `.xml`. The `fixture(_:)` helper in
  `Tests/HPCBarCoreTests/HPCBarCoreTests.swift` loads `.json` and `.xml`; for any other kind, save
  it with its real extension and extend the helper.

## 4. Write the format (skip if it exists)

Create `Sources/HPCBarCore/Feeds/Formats/<Name>Format.swift` with a struct conforming to
`FeedFormat`. Copy the existing format closest to your feed:

| The feed has | Copy | Fill in `ClusterStatus` |
|---|---|---|
| Health per service | `JSCFormat` | `services`, and `maintenances` if present |
| Scheduled maintenance | `CinecaFormat`, or use `ICalendarFormat` as it is for an `.ics` calendar | `maintenances` |
| Announcements | `NAISSFormat` | `news` |

A feed with several of these fills several fields. The protocol asks for:

| Member | What to write |
|---|---|
| `summary` | What the feed provides, e.g. `String(localized: "Scheduled maintenance")` |
| `matchTarget` | What `match` is compared against, e.g. `String(localized: "service names")` |
| `emptyText` | What a card says when nothing matches, e.g. `String(localized: "No maintenance scheduled")` |
| `requests(for:)` | Only if the format needs more than the site's feed URL: return every URL, derived from it |
| `parse(_:for:now:)` | The documents, in the order of `requests(for:)`, turned into `ClusterStatus` |

These three are read by the user, so they are wrapped in `String(localized:)`. Reuse the wording
of an existing format where it fits: it is already translated. A new wording goes into every
`Resources/Localization/*.lproj/Localizable.strings`, as does a message of a `FeedError` you add;
`swift Scripts/check_strings.swift` says what is missing.

A format used by several sites (a hosted status product) must contain nothing about one site:
no host names, no cluster names. Everything site-specific comes from the feed URL.

Requirements for `parse`:

- It is pure: no network, no `Date()`. Use the `now` argument.
- Read documents with `documents.document(0)`, which throws a `FeedError` if one is missing.
- Keep only what belongs to the cluster with `cluster.matches(text)`. Match against the field a
  user would recognise (service name, event title, category).
- Decode with private `Decodable` structs that declare only the fields you use. Property names
  mirror the JSON keys, as in the existing formats.
- A field that was `null` or an empty list when you saved the fixture has an unknown shape. Wrap
  it in `Lenient<…>` so a surprise there is skipped instead of failing the feed, and say in a
  comment that it is assumed.
- Follow the standard mapping below.

## 5. The standard mapping

Every format reports the same thing for the same situation.

**Health.** Use `Health(keyword:)` for status words; it already knows the common ones. Extend it
(with a test) rather than writing a private word list. For a numeric scale, write a `static func`
and test it value by value, as `JSCFormat.health` does.

| The site says | `Health` |
|---|---|
| operational, up, online, available | `.ok` |
| degraded performance, minor, warning | `.degraded` |
| partial outage, major, disrupted | `.major` |
| major outage, critical, down, offline | `.down` |
| under maintenance | none: report a `Maintenance` running now instead |
| a running maintenance with a stated impact (full outage, partial outage, degraded performance) | that impact as the health of what it affects, and the `Maintenance` too. Only when the feed states the impact itself, as the Waldur portal does; "no impact" is no health |
| anything unrecognised | none: leave the service out. Never guess `.ok` |

Leave `services` empty if the feed has no health; the card then shows a neutral grey dot rather
than a false "Operational". Decode a status as `String`, not as an `enum`, so a word the site
adds later does not make the whole feed fail.

**Maintenance.** Drop windows that are over (`(end ?? start) > now`), keep one that is running,
sort by `start`. Set `end` whenever the feed has it; without it the menu bar cannot show
"maintenance in progress". Set `url` when the event has its own page.

**Dates.** Convert to `Date` with the right time zone. `parseISODate` handles ISO 8601 with a
zone; `parseUTCDate` handles `2026-12-15 07:00:00` in UTC. If the feed gives local times without
a zone, prefer a UTC field when there is one, otherwise use `parseLocalDate(_:in:)` with the
site's zone.

**Announcements and incident text.** These are `NewsItem`s: limit by age and count like
`NAISSFormat`, newest first.

## 6. Add the site to the catalog

Add one `Site(...)` to `Catalog.builtIn` in `Sources/HPCBarCore/Feeds/Catalog.swift`, at its
place by name and without moving the sites already there:

| Field | What to write |
|---|---|
| `id` | Short, lowercase, e.g. `"pawsey"`. It is written to users' `clusters.json` |
| `name` | The site's name as its users say it |
| `country` | Where it is, in English; the cluster list can be searched by it. A country not yet in `Resources/Localization/*.lproj/Countries.strings` is added there |
| `format` | An instance of the format |
| `feed` | The feed address handed to the format |
| `fallback` | Optional, and rare: a second format and feed address that tell the same, read when the feed cannot be (CINECA's calendar as JSON and as `.ics`). Save its response as `<id>-fallback.<ext>` and test that both yield the same |
| `supplement` | Optional: a format and feed address that can announce maintenance the site's own feed misses, such as the EuroHPC portal (`Site.euroHPCFeed` with `WaldurFormat`) for a site whose systems it allocates. Use it only when such a feed exists and matches the site's clusters with the same `match` patterns. It is requested after the site's feed or fallback was read, once per refresh however many sites share it. Its windows are added to the site's own, the site's own feed wins when both have one starting within an hour, and when it cannot be read it is passed over in silence. Its health is shown only when the site's own feed tells none for the cluster. Its fixture is the fixture of the site that has it as its feed, so a supplement feed is also a site of the catalog |
| `statusPage` | The page a person opens, not the feed URL |
| `clusters` | The machines users can tick, most used first |

A cluster is written as its name when the name alone selects its lines (`"Setonix"`), or with
patterns when it does not: `KnownCluster("LUMI", match: ["LUMI-C", "LUMI-G", "Login Nodes"])`.
Pick patterns that show what a user of that machine cares about, not everything the site runs;
one part that is down for months must not make the whole cluster look unavailable. Names are
unique across the whole catalog.

Settings and the About pane list sites and clusters from the catalog, so new ones appear by
themselves. Do not add them to `Cluster.defaults`, which is what a new installation starts with.

## 7. Test

`CatalogTests` runs for every site without any change, finding the fixtures by the site id:
unique id, HTTPS only, texts filled in, the fixtures parse and yield something, every known
cluster matches something, a broken feed fails cleanly.

For a new format, also add a `@Suite struct <Name>FormatTests` to
`Tests/HPCBarCoreTests/HPCBarCoreTests.swift`, reading the fixtures with `siteFixtures("<id>")`.
The file has four fixed times, one for each day or hour fixtures were saved: `now` (2026-11-27),
`saved` (2026-11-28), and `savedLater` and `savedXML` (both 2026-11-30). If your fixture was saved
at another time, define your own inside the suite. Cover at least:

- the requests, if the format builds more than one;
- only items matching the cluster are kept, and another cluster on the same feed is excluded;
- the values parsed from the fixture (names, health, dates compared with `date("…")`);
- past maintenance is dropped and a running one is kept, by calling `parse` with a later `now`;
- a status word the format does not know yields no health, not `.ok`;
- `health == nil` if the feed has no health.

## 8. Document and verify

Add a row to the site table in `docs/clusters-and-menu-bar.md` (section "Supported sites"), or
the cluster to its site's row. For a new site, also:

- `README.md`: add its name to the list of built-in sites (section "Settings") and correct the
  count in the first paragraph ("Eighteen sites");
- `docs/site/index.html`: add it to the site table and correct the count, which is written in
  three places (search for "18 " and "Eighteen");
- `docs/site/llms.txt`: add it to "Built-in sites" and correct the count there.

```bash
swift build && swift test
```

```bash
swift format lint --strict --recursive Sources Tests Scripts Package.swift
```

All must pass. In the pull request, say which site and feed URLs this adds, when the fixtures were
saved, and anything the feed cannot tell (no health, no end times).

## Do not

- Add a dependency (an HTML, RSS or iCalendar parser included) without the maintainer's agreement.
- Change `FeedClient`, `RefreshPolicy` or the request limits to suit one feed.
- Request the live feed from tests, or repeatedly while developing.
- Edit or trim another format's fixture.
