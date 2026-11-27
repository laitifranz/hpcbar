# HPCBar

A small macOS menu bar app that shows the status of the HPC clusters you use.

By default it reads public status feeds only. Reading your jobs over SSH is optional and off until you set a host.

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

The app icon is drawn in Figma and exported to `Resources/AppIcon.svg`. After replacing that file, regenerate `Resources/AppIcon.icns`:

```bash
swift Scripts/make_icon.swift
```

## Settings

Open **More → Settings…** in the menu (⌘,).

- **General**: launch at login, how often feeds are checked (10 minutes to 1 hour), pausing
  updates, whether a cluster's card lists each of its parts (e.g. Booster and Cluster) or only its worst status.
- **Menu Bar**: how the menu bar item looks (see [Menu bar item](#menu-bar-item)).
- **Clusters**: add, edit, remove and reorder clusters. The switch on each row hides a cluster
  without deleting it: a hidden cluster is not shown, not notified about, and its feed is not
  requested unless a visible cluster uses the same one.
- **Notifications**: a master switch, one switch per kind of event (incidents, recovery, new
  maintenance, announcements, certificate expiry), one switch per cluster, and how early to warn
  about an expiring certificate.
- **About**: version, status sources, privacy.

Everything is stored as plain JSON in `~/Library/Application Support/HPCBar/`: `clusters.json`,
`settings.json` and `cache.json`. Hand edits to `clusters.json` are picked up with
**Clusters → More → Reload from Disk**.

A cluster has:

- a **name**;
- a **status source** (table below);
- **match** patterns: case-insensitive substrings that select the services, announcements or
  events belonging to this cluster. Several clusters can share one source; the feed is still
  requested once;
- optionally a **status page** to open from the menu, and an **SSH certificate** whose expiry is
  shown. The certificate is read locally with `ssh-keygen -L`.

| `source` | Feed | Provides |
|---|---|---|
| `jsc` | `status.jsc.fz-juelich.de/api/services/` | Per-service health, next maintenance |
| `naiss` | NAISS flash news JSON | Announcements from the last 14 days |
| `cineca` | CINECA maintenance calendar events API | Scheduled maintenance |
| `none` | No status page | Nothing; the card shows only your jobs and certificate (needs an SSH host) |

## Menu bar item

**Settings → Menu Bar** decides what sits in the menu bar; a preview shows the result as you change it.

The icon is one of:

- **One icon for all clusters** (the default): two stacked units, coloured by the most important
  thing across your clusters.
- **One icon that changes shape**: a cross when a cluster is unavailable, a warning triangle for an
  incident, a wrench during maintenance, a pause symbol while paused.
- **One dot per cluster**, in menu order (the first 8).

| Colour | Meaning |
|---|---|
| Green | Operational |
| Blue | Maintenance in progress |
| Yellow | Degraded |
| Orange | Major incident |
| Red | Unavailable |
| None | The source reports no health (`naiss`, `cineca`, `none`) |

The worst health wins; a running maintenance window outranks "operational" only. Maintenance counts
only when the source publishes when it ends, which CINECA does and JSC does not.

**Show status with color** can be switched off. The single icon then stays plain and shows no
status, the shape-changing icon keeps its shapes, and the dots are filled for clusters with a problem.

Text can be shown beside the icon:

- **Clusters with a problem**: how many are degraded or worse; nothing while all are fine.
- **Certificate time left**: until the first SSH certificate expires, e.g. `1h 40m`.
- **Job counts**: running and queued jobs across all clusters, e.g. `3R 2PD`. They come from the
  last time the menu was opened, because jobs are never checked in the background, and are dimmed
  once they are older than the jobs check interval.
- **Custom**: your own text with these tokens, cut off after 40 characters:

| Token | Replaced by |
|---|---|
| `{status}` | Overall status, e.g. `Degraded` |
| `{problems}` | Number of clusters with a problem |
| `{clusters}` | Number of clusters shown |
| `{worst}` | Name of the cluster in the worst state |
| `{running}`, `{pending}` | Running and queued jobs |
| `{cert}` | Time until a certificate expires |

A token with no value yet shows `–`.

## Jobs (optional, over SSH)

Give a cluster an **SSH host** (an alias from `~/.ssh/config`) and its card also lists your running
and pending Slurm jobs. This is the only part of HPCBar that touches a cluster, so it is strict:

- it runs one command, `squeue --me`, in one connection per cluster;
- only when you open the menu or press refresh, never in the background;
- by default at most every 10 minutes per cluster (2 minutes for the refresh button), with back-off
  after errors;
- by default only while the cluster's certificate has more than 2 h 15 min left. Login helpers that
  renew certificates on `ssh` usually act below 2 hours, so a connection made by HPCBar never causes
  a sign-in. Otherwise the card says to log in;
- `ssh` runs with `BatchMode`, so it fails instead of prompting.

These limits are yours to change in **Settings → Jobs**: the check interval (2 minutes to 1 hour),
the certificate margin (from "not expired" to 4 hours), the connection timeout and how many jobs a
card lists. The refresh-button limit (30 seconds to 5 minutes) is in **General**. **Restore
Defaults** brings back the values above.

The **SSH certificate** can be a `-cert.pub` file or `agent:<text>`, which finds a certificate held
by the SSH agent whose details contain the text (`agent:` alone takes any).

Start times of pending jobs are read in the Mac's time zone, which is right when the Mac and the
cluster share one.

## Pausing

**More → Pause Updates** in the menu (for 1 hour, 8 hours, or until you resume) stops every request:
no status feed and no login node is contacted. The menu bar icon is dimmed (or, in the shape-changing style, turns into a pause symbol) and the
menu shows a banner with a Resume button. A timed pause ends by itself, and a pause survives a
relaunch. Certificate expiry is still shown and warned about, since reading it is local.

## Request policy

All network access goes through `RefreshPolicy`:

- each feed is requested at most once per interval (15 minutes by default, never below 10);
- the refresh button is limited to one request per feed every 2 minutes;
- consecutive failures double the wait, up to 2 hours;
- the last result is cached on disk, so relaunching does not trigger new requests;
- adding or editing a cluster re-reads the feed already in memory instead of requesting it again.

## Uninstall

1. If **Launch at login** is on, turn it off in **Settings → General**.
2. Quit HPCBar with **More → Quit HPCBar** (it has no Dock icon).
3. Move `HPCBar.app` to the Trash.
4. Optionally delete its data. **About → Show Data Folder in Finder** opens the folder, or after quitting:

   ```bash
   rm -rf ~/Library/Application\ Support/HPCBar
   ```

HPCBar installs nothing else: no helpers, background services or changes to your SSH config.
macOS may keep an HPCBar entry in **System Settings → Notifications** for a while, and may have
created `~/Library/Preferences/dev.hpcbar.HPCBar.plist`; both are harmless and can be deleted.

## Layout

- `Sources/HPCBarCore`: models, feed parsers, refresh policy, certificate check, Slurm parsing, SSH runner, storage. No UI.
- `Sources/HPCBar`: the SwiftUI menu bar app (`StatusStore` owns all state and requests).
- `Tests/HPCBarCoreTests`: parser, policy and notification-rule tests against saved feed responses.
- `Tests/HPCBarTests`: store tests (request counting, adding, renaming and removing clusters) with a fake feed.

`build/HPCBar.app/Contents/MacOS/HPCBar --snapshot <folder>` renders the menu and every settings
pane to PNG files from cached data, for checking layout changes. `--selftest-popover` opens the real
popover, hides and shows clusters on a temporary copy of the data folder, and prints its size at each step.

To add a feed: add a case to `Source`, write a `StatusProvider`, save a sample response as a fixture.
