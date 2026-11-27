# HPCBar

A small macOS menu bar app that shows the status of the HPC clusters you use.

It reads public status feeds only: no SSH, no login, nothing sent to a login node.

## Build and run

```bash
./Scripts/bundle.sh
```

```bash
open build/HPCBar.app
```

Run the tests (they use saved responses, never the network):

```bash
swift test
```

## Clusters

Clusters live in `~/Library/Application Support/HPCBar/clusters.json`, created with defaults on
first launch. Use **More → Edit Clusters…** in the menu, then **Reload Clusters**.

```json
{
  "name": "JUPITER",
  "source": "jsc",
  "match": ["JUPITER"],
  "statusPage": "https://status.jsc.fz-juelich.de/",
  "certificate": "~/.ssh/id_example-cert.pub"
}
```

- `source`: which feed to read (table below).
- `match`: case-insensitive substrings that select the services, announcements or events belonging
  to this cluster. Several clusters can share one source; the feed is still requested once.
- `certificate` (optional): an SSH certificate whose expiry is shown. Read locally with
  `ssh-keygen -L`.

| `source` | Feed | Provides |
|---|---|---|
| `jsc` | `status.jsc.fz-juelich.de/api/services/` | Per-service health, next maintenance |
| `naiss` | NAISS flash news JSON | Announcements from the last 14 days |
| `cineca` | CINECA maintenance calendar events API | Scheduled maintenance |

## Request policy

All network access goes through `RefreshPolicy`:

- each feed is requested at most every 15 minutes;
- the refresh button is limited to one request per feed every 2 minutes;
- consecutive failures double the wait, up to 2 hours;
- the last result is cached on disk, so relaunching does not trigger new requests.

## Layout

- `Sources/HPCBarCore`: models, feed parsers, refresh policy, certificate check, storage. No UI.
- `Sources/HPCBar`: the SwiftUI menu bar app (`StatusStore` owns all state and requests).
- `Tests/HPCBarCoreTests`: parser and policy tests against saved feed responses.

To add a feed: add a case to `Source`, write a `StatusProvider`, save a sample response as a fixture.
