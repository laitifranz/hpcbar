<p align="center">
  <img src="Resources/AppIcon.svg" width="128" height="128" alt="HPCBar icon">
</p>

<h1 align="center">HPCBar</h1>

<p align="center">
  The status of your HPC clusters, in the macOS menu bar.
</p>

<p align="center">
  <a href="https://github.com/laitifranz/hpcbar/actions/workflows/ci.yml"><img src="https://github.com/laitifranz/hpcbar/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20Silicon-blue" alt="macOS 14 or later, Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT licence"></a>
</p>

HPCBar is a small menu bar app that tells you, at a glance, whether the clusters you use are up:

- **Service health, scheduled maintenance and announcements** from each site's public status feed
  (JSC, NAISS and CINECA so far).
- **Your Slurm jobs**, optionally, read over SSH with one `squeue --me` per cluster.
- **SSH certificate expiry**, so a login does not surprise you in the middle of the day.
- **Notifications** for incidents, recovery, new maintenance and expiring certificates.
- **A menu bar item you choose**: one coloured icon, an icon that changes shape, or a dot per
  cluster, with optional text such as job counts or certificate time left.

It is polite by design: public feeds are read at most every 10 minutes, nothing touches a cluster
until you set an SSH host, and it never causes a sign-in prompt. No account, no telemetry, no
dependencies.

## Install

Requires a Mac with Apple Silicon and macOS 14 or later.

### Homebrew

Not available yet. The plan is a cask in a tap, installed with:

```bash
brew install --cask laitifranz/tap/hpcbar
```

Until that exists, build from source.

### Build from source

You need Xcode 16 or later (or a Swift 6 toolchain).

```bash
git clone https://github.com/laitifranz/hpcbar.git && cd hpcbar
```

```bash
./Scripts/bundle.sh
```

```bash
cp -R build/HPCBar.app /Applications/ && open /Applications/HPCBar.app
```

HPCBar has no Dock icon; look for it in the menu bar. A build made on your own Mac opens without
any Gatekeeper warning.

## Settings

Open **More → Settings…** in the menu (⌘,).

- **General**: launch at login, how often feeds are checked (10 minutes to 1 hour), pausing
  updates, whether a cluster's card lists each of its parts (e.g. Booster and Cluster) or only its
  worst status.
- **Menu Bar**: how the menu bar item looks (see [Menu bar item](#menu-bar-item)).
- **Clusters**: add, edit, remove and reorder clusters. The switch on each row hides a cluster
  without deleting it: a hidden cluster is not shown, not notified about, and its feed is not
  requested unless a visible cluster uses the same one.
- **Notifications**: a master switch, one switch per kind of event (incidents, recovery, new
  maintenance, announcements, certificate expiry), one switch per cluster, and how early to warn
  about an expiring certificate.
- **About**: version, supported sites, privacy.

Everything is stored as plain JSON in `~/Library/Application Support/HPCBar/`: `clusters.json`,
`settings.json` and `cache.json`. Hand edits to `clusters.json` are picked up with
**Clusters → More → Reload from Disk**.

A cluster has:

- a **name**;
- a **site** (table below), or none;
- **match** patterns: case-insensitive substrings that select the services, announcements or
  events belonging to this cluster. Several clusters can share one site; the feed is still
  requested once;
- optionally a **status page** to open from the menu, and an **SSH certificate** whose expiry is
  shown. The certificate is read locally with `ssh-keygen -L`.

| Site | `site` in `clusters.json` | Feed | Provides |
|---|---|---|---|
| CINECA | `cineca` | Maintenance calendar events API | Scheduled maintenance |
| JSC (Jülich) | `jsc` | `status.jsc.fz-juelich.de/api/services/` | Per-service health, next maintenance |
| NAISS | `naiss` | Flash news JSON | Announcements from the last 14 days |
| None (jobs only) | left out | No status page | Nothing; the card shows only your jobs and certificate (needs an SSH host) |

## Menu bar item

**Settings → Menu Bar** decides what sits in the menu bar; a preview shows the result as you
change it.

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
| None | No cluster reports health or is in maintenance (NAISS, CINECA and jobs-only clusters never report health) |

The worst health wins; a running maintenance window outranks "operational" only. Maintenance counts
only when the site publishes when it ends, which CINECA does and JSC does not.

**Show status with color** can be switched off. The single icon then stays plain and shows no
status, the shape-changing icon keeps its shapes, and the dots are filled for clusters with a
problem.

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
no status feed and no login node is contacted. The menu bar icon is dimmed (or, in the
shape-changing style, turns into a pause symbol) and the menu shows a banner with a Resume button.
A timed pause ends by itself, and a pause survives a relaunch. Certificate expiry is still shown
and warned about, since reading it is local.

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

## Contributing

Contributions are welcome, and support for a new site's status page is the most useful one. A site
on an already-supported status product is a few lines in one file.
[CONTRIBUTING.md](CONTRIBUTING.md) explains how to build, test and open a pull request.

If you work with a coding agent, [AGENTS.md](AGENTS.md) and the skills in [`.skills/`](.skills)
give it the steps, for example [adding a site](.skills/add-status-site/SKILL.md).

Security issues: see [SECURITY.md](SECURITY.md).

## License

HPCBar is released under the [MIT License](LICENSE).
