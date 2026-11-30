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

- **Service health, scheduled maintenance and announcements** from each site's public status feed.
  Seventeen sites are built in, among them JSC, CINECA, NAISS, LUMI, NERSC, OLCF and TACC.
- **Your Slurm jobs**, optionally, read over SSH with one `squeue --me` per cluster.
- **SSH certificate expiry**, so a login does not surprise you in the middle of the day.
- **Notifications** for incidents, recovery, new maintenance and expiring certificates.
- **A command-line tool**, `hpcbar`, so a submission script or a coding agent can ask "is the
  cluster up, is maintenance near?" before launching work.
- **A menu bar item you choose**: one coloured icon, an icon that changes shape, or a dot per
  cluster, with optional text such as job counts or certificate time left.

<p align="center">
  <img src="docs/site/screenshots/menu.png" width="340" alt="The HPCBar menu: JUPITER unavailable with maintenance planned, an announcement for Arrhenius, maintenance for Leonardo, and LUMI operational">
  <img src="docs/site/screenshots/menu-jobs.png" width="340" alt="The HPCBar menu with Slurm jobs and SSH certificate expiry on each cluster's card">
</p>

<p align="center">
  <em>Left: status, maintenance and announcements. Right: with an SSH host, your jobs and certificate expiry.</em>
</p>

It is polite by design: public feeds are read at most every 10 minutes, nothing touches a cluster
until you set an SSH host, and it never causes a sign-in prompt. No account, no telemetry, no
dependencies.

## News and roadmap

### News

- **30 November 2026**: ACCESS, CSCS and the Digital Research Alliance of Canada are supported.
  A change to the settings that cannot be saved is now reported instead of being lost quietly.
- **29 November 2026**: the [`hpcbar` command](#command-line) and a skill that teaches a coding
  agent to use it. **Settings → Clusters** lists every known cluster to tick, and eight more sites
  are built in.
- **27 November 2026**: first version, with status feeds, notifications, Slurm jobs over SSH,
  certificate expiry, pausing and a menu bar item you can customise.

### Roadmap

- **Homebrew**: a cask in a tap, so that installing and updating is one command
  (`brew install --cask laitifranz/tap/hpcbar`). Until then HPCBar is
  [built from source](#install).
- **Signed and notarized releases**, which the cask needs: an app downloaded by Homebrew must pass
  Gatekeeper, and a build signed only on the machine that made it does not.
- **More sites.** If yours is missing, open a "New site" issue or see
  [Contributing](#contributing).

## Install

Requires a Mac with Apple Silicon and macOS 14 or later.

There is no download or Homebrew cask yet (see the [roadmap](#roadmap)), so HPCBar is installed by
building it on your Mac. It has no dependencies, and a build made on your own Mac opens without
any Gatekeeper warning.

### Build and install

1. Check that you have Xcode 16 or later (or another Swift 6 toolchain). This must print version 6
   or later:

   ```bash
   swift --version
   ```

2. Get the source:

   ```bash
   git clone https://github.com/laitifranz/hpcbar.git && cd hpcbar
   ```

3. Build the app. This makes a release build, wraps it as `build/HPCBar.app` with the `hpcbar`
   command inside, and signs it for this Mac:

   ```bash
   ./Scripts/bundle.sh
   ```

4. Copy it to Applications and open it:

   ```bash
   cp -R build/HPCBar.app /Applications/ && open /Applications/HPCBar.app
   ```

HPCBar has no Dock icon: it lives in the menu bar. The first time it opens, a welcome window says
so and lists the three clusters it starts with (JUPITER, Arrhenius and Leonardo), marked as
examples: remove the ones you do not use and add your own with **Add Clusters…**. Later, the same
list is in **More → Settings… → Clusters**.

The welcome window also shows two switches. **Launch at login** is on, so HPCBar opens at login from
then on; switch it off there or in **Settings → General** if you do not want that.
**Notifications** are off; macOS asks for permission only when you switch them on, there or in
**Settings → Notifications**.

To use `hpcbar` in a terminal or a script, link it into your PATH as described under
[Command line](#command-line).

### Update

Your clusters and settings are kept: they live in `~/Library/Application Support/HPCBar/`, not in
the app.

1. Get the latest source and build it, from the folder you cloned:

   ```bash
   git pull && ./Scripts/bundle.sh
   ```

2. Quit HPCBar with **More → Quit HPCBar**.

3. Replace the installed copy and open it. The old copy is removed first so that no file of an
   earlier version stays behind:

   ```bash
   rm -rf /Applications/HPCBar.app && cp -R build/HPCBar.app /Applications/ && open /Applications/HPCBar.app
   ```

## Settings

Open **More → Settings…** in the menu (⌘,).

- **General**: launch at login, how often feeds are checked (10 minutes to 1 hour), pausing
  updates, whether a cluster's card lists each of its parts (e.g. Booster and Cluster) or only its
  worst status.
- **Menu Bar**: how the menu bar item looks (see [Menu bar item](#menu-bar-item)).
- **Clusters**: the clusters you chose. The + button lists every cluster HPCBar knows, grouped by
  site and searchable by name, site or country; tick the ones you use and they are ready, with
  nothing to type. **Custom Cluster…** in that list adds one that is not listed. The switch on
  each row of the pane hides a cluster without deleting it: a hidden cluster is not shown, not
  notified about, and its feed is not requested unless a visible cluster uses the same one.
- **Jobs**: how often your jobs are checked, how long a connection to a login node may take, how
  long the SSH certificate must still be valid, and how many jobs a card lists (see
  [Jobs](#jobs-optional-over-ssh)).
- **Notifications**: a master switch, one switch per kind of event (incidents, recovery, new
  maintenance, announcements, certificate expiry), one switch per cluster, and how early to warn
  about an expiring certificate.
- **About**: version, supported sites, privacy.

Everything is stored as plain JSON in `~/Library/Application Support/HPCBar/`: `clusters.json`,
`settings.json` and `cache.json`. Hand edits to `clusters.json` are picked up with
**Clusters → More → Reload from Disk**.

A new installation starts with three example clusters, JUPITER, Arrhenius and Leonardo, which the
welcome window of the first launch marks as examples; remove them if they are not yours.

A cluster has:

- a **name**;
- a **site** (table below), or none;
- **match** patterns: case-insensitive substrings that select the services, announcements or
  events belonging to this cluster. Several clusters can share one site; the feed is still
  requested once;
- optionally a **status page** to open from the menu, and an **SSH certificate** whose expiry is
  shown. The certificate is read locally with `ssh-keygen -L`.

| Site | `site` in `clusters.json` | Clusters to tick | Provides |
|---|---|---|---|
| ACCESS (United States) | `access` | Anvil, Bridges-2, Delta, Expanse, Jetstream2, Ookami | Current outages |
| Alliance Canada | `fir`, `killarney`, `narval`, `nibi`, `rorqual`, `tamia`, `trillium`, `vulcan` | Fir, Killarney, Narval, Nibi, Rorqual, tamIA, Trillium, Vulcan | Incidents from the last 14 days |
| CHTC (UW–Madison, United States) | `chtc` | CHTC HTC, CHTC HPC, Tiger | Service health, incidents, maintenance |
| CINECA (Italy) | `cineca` | Leonardo, Pitagora, Galileo100 | Scheduled maintenance |
| CSCS (Switzerland) | `cscs` | Daint, Clariden, Säntis, Eiger, Bristen | Incidents, announcements and maintenance |
| GWDG (Germany) | `gwdg` | Emmy, Grete | Service health, incidents, maintenance |
| Harvard FASRC (United States) | `fasrc` | Cannon | Overall health, incidents, maintenance |
| JSC (Jülich, Germany) | `jsc` | JUPITER, JUWELS, JURECA, JUSUF | Per-service health, next maintenance |
| LUMI (Finland) | `lumi` | LUMI | Service health, incidents, maintenance |
| NAISS (Sweden) | `naiss` | Arrhenius, Dardel | Announcements from the last 14 days |
| NERSC (United States) | `nersc` | Perlmutter | System health, planned outages |
| NeSI (New Zealand) | `nesi` | Mahuika | Service health, incidents, maintenance |
| OLCF (Oak Ridge, United States) | `olcf` | Frontier | System health |
| Pawsey (Australia) | `pawsey` | Setonix | Service health, incidents, maintenance |
| Sigma2 / NRIS (Norway) | `sigma2` | Betzy, Saga, Olivia | Service health, incidents, maintenance |
| TACC (United States) | `tacc` | Stampede3, Vista, Lonestar6 | System health, maintenance |
| UC Davis HPC (United States) | `ucdavis` | Farm, Hive, Franklin | Service health, incidents, maintenance |
| None (jobs only) | left out | Any, as a custom cluster | Nothing; the card shows only your jobs and certificate (needs an SSH host) |

Any other machine at one of these sites works as a custom cluster with its own match patterns.

## Menu bar item

**Settings → Menu Bar** decides what sits in the menu bar; a preview shows the result as you
change it.

The icon is one of:

- **One icon for all clusters** (the default): two stacked units, coloured by the most important
  thing across your clusters when **Show status with color** is on.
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

**Show status with color** is off by default. The single icon then stays plain and shows no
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
and pending Slurm jobs. The editor offers the aliases it finds in that file, and in the files it
includes, under **Choose…**; you can also type one. This is the only part of HPCBar that touches a
cluster, so it is strict:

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

## Command line

`hpcbar` prints what the app last saved. It only reads HPCBar's files: it never contacts a status
page or a cluster, so scripts can call it freely.

The tool is inside the app. Link it into your PATH once:

```bash
sudo mkdir -p /usr/local/bin && sudo ln -sf /Applications/HPCBar.app/Contents/Helpers/hpcbar /usr/local/bin/hpcbar
```

```text
$ hpcbar status
CLUSTER    HEALTH  MAINTENANCE           JOBS                  UPDATED
Leonardo   -       2026-12-15T07:00:00Z  0 running, 0 pending  7m ago
JUPITER    down    2026-12-07T08:00:00Z  -                     7m ago
LUMI       ok      -                     -                     7m ago
```

| Command | Result |
|---|---|
| `hpcbar status` | The clusters shown in HPCBar, as a table |
| `hpcbar status LUMI --json` | One cluster (or all, without a name) as JSON |
| `hpcbar check LUMI --no-maintenance-within 24h` | One line, and the answer as the exit code |

`check` is made for scripts. Give it the time limit of the job you are about to submit:

```bash
hpcbar check LUMI --no-maintenance-within 24h && sbatch train.sh
```

| Exit code | Meaning |
|---|---|
| 0 | Ready |
| 1 | The cluster is degraded or worse |
| 2 | Maintenance is running, or starts within the given time |
| 3 | Unknown: no such cluster, or the status is out of date (HPCBar not running, or paused) |

Health is `ok`, `degraded`, `major` or `down`, and is left out for sites that publish none. A
status older than twice the refresh interval is marked `stale`. The JSON carries a `version`;
fields may be added, and are renamed or removed only with a new version.

To teach a coding agent to use it, give it
[`.skills/check-cluster-status/SKILL.md`](.skills/check-cluster-status/SKILL.md).

## Pausing

**More → Pause Updates** in the menu (for 1 hour, 8 hours, or until you resume) stops every request:
no status feed and no login node is contacted. The menu bar icon is dimmed (or, in the
shape-changing style, turns into a pause symbol) and the menu shows a banner with a Resume button.
A timed pause ends by itself, and a pause survives a relaunch. Certificate expiry is still shown
and warned about, since reading it is local.

## Request policy

All network access goes through `RefreshPolicy`:

- each feed is requested at most once per interval (30 minutes by default, never below 10). A
  site that publishes health and maintenance at separate addresses (LUMI, NERSC) counts as one
  feed and is read in one go;
- only the sites of the clusters you show are requested;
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

If you work on HPCBar with a coding agent, [AGENTS.md](AGENTS.md) and the skills in
[`.skills/`](.skills) give it the steps, for example
[adding a site](.skills/add-status-site/SKILL.md).

Security issues: see [SECURITY.md](SECURITY.md).

## License

HPCBar is released under the [MIT License](LICENSE).

---

<p align="center">
  Made with ❤️ by <a href="https://francescolaiti.com">@laitifranz</a>
</p>
