# Clusters and the menu bar item

The details behind two panes of **More → Settings…**: which clusters HPCBar knows and what a
cluster is made of, and everything the menu bar item can show. The [README](../README.md) has
the overview.

- [Clusters](#clusters)
  - [Adding and hiding clusters](#adding-and-hiding-clusters)
  - [What a cluster is made of](#what-a-cluster-is-made-of)
  - [Supported sites](#supported-sites)
  - [Editing the files by hand](#editing-the-files-by-hand)
- [Menu bar item](#menu-bar-item)
  - [Icon](#icon)
  - [Colours](#colours)
  - [Text](#text)

## Clusters

### Adding and hiding clusters

The + button in **Settings → Clusters** lists every cluster HPCBar knows, grouped by site and
searchable by name, site or country. Tick the ones you use and they are ready, with nothing to
type. **Custom Cluster…** in that list adds one that is not listed.

The switch on each row of the pane hides a cluster without deleting it. A hidden cluster is not
shown, not notified about, and its feed is not requested unless a visible cluster uses the same
one.

A new installation starts with three example clusters, JUPITER, Arrhenius and Leonardo, which the
welcome window of the first launch marks as examples. Remove them if they are not yours.

### What a cluster is made of

A cluster has:

- a **name**;
- a **site** from the [table below](#supported-sites), or none;
- **match** patterns: case-insensitive substrings that select the services, announcements or
  events belonging to this cluster. Several clusters can share one site; the feed is still
  requested once;
- optionally a **status page** to open from the menu, and an **SSH certificate** whose expiry is
  shown. The certificate is read locally with `ssh-keygen -L`.

With an **SSH host**, the card also lists your Slurm jobs; see
[Jobs](../README.md#jobs-optional-over-ssh) in the README.

### Supported sites

| Site | `site` in `clusters.json` | Clusters to tick | Provides |
|---|---|---|---|
| ACCESS (United States) | `access` | Anvil, Bridges-2, Delta, Expanse, Jetstream2, Ookami | Current outages |
| Alliance Canada | `fir`, `killarney`, `narval`, `nibi`, `rorqual`, `tamia`, `trillium`, `vulcan` | Fir, Killarney, Narval, Nibi, Rorqual, tamIA, Trillium, Vulcan | Incidents from the last 14 days |
| CHTC (UW–Madison, United States) | `chtc` | CHTC HTC, CHTC HPC, Tiger | Service health, incidents, maintenance |
| CINECA (Italy) | `cineca` | Leonardo, Pitagora, Galileo100 | Scheduled maintenance, from the calendar's API or, when that cannot be read, from its iCalendar file; also maintenance announced on the EuroHPC portal |
| CSCS (Switzerland) | `cscs` | Daint, Clariden, Säntis, Eiger, Bristen | Incidents, announcements and maintenance |
| EuroHPC (Europe) | `eurohpc` | Deucalion | Maintenance announced on the EuroHPC allocations portal, and the health of what a running one affects |
| GWDG (Germany) | `gwdg` | Emmy, Grete | Service health, incidents, maintenance |
| Harvard FASRC (United States) | `fasrc` | Cannon | Overall health, incidents, maintenance |
| JSC (Jülich, Germany) | `jsc` | JUPITER, JUWELS, JURECA, JUSUF | Per-service health, next maintenance; also maintenance announced on the EuroHPC portal |
| LUMI (Finland) | `lumi` | LUMI | Service health, incidents, maintenance; also maintenance announced on the EuroHPC portal |
| NAISS (Sweden) | `naiss` | Arrhenius, Dardel | Announcements from the last 14 days; also maintenance announced on the EuroHPC portal |
| NERSC (United States) | `nersc` | Perlmutter | System health, planned outages |
| NeSI (New Zealand) | `nesi` | Mahuika | Service health, incidents, maintenance |
| OLCF (Oak Ridge, United States) | `olcf` | Frontier | System health |
| Pawsey (Australia) | `pawsey` | Setonix | Service health, incidents, maintenance |
| Sigma2 / NRIS (Norway) | `sigma2` | Betzy, Saga, Olivia | Service health, incidents, maintenance |
| TACC (United States) | `tacc` | Stampede3, Vista, Lonestar6 | System health, maintenance |
| UC Davis HPC (United States) | `ucdavis` | Farm, Hive, Franklin | Service health, incidents, maintenance |
| None (jobs only) | left out | Any, as a custom cluster | Nothing; the card shows only your jobs and certificate (needs an SSH host) |

Any other machine at one of these sites works as a custom cluster with its own match patterns.

The EuroHPC allocations portal announces maintenance of the systems it allocates, which a
site's own feed can miss, such as an access suspended at short notice. CINECA, JSC, LUMI and
NAISS add those windows to their own, with the same match patterns; a window their own feed
already has is not shown twice. The portal is read once for all of them, and when it cannot be
read the card shows the site's own feed alone, without an error. While an announcement is in progress, the impact it states for a system (full outage,
partial outage, degraded performance) is shown as that system's health, whether the work was
planned or not; a site that publishes its own health keeps it.

### Editing the files by hand

Everything is stored as plain JSON in `~/Library/Application Support/HPCBar/`: `clusters.json`,
`settings.json` and `cache.json`. Hand edits to `clusters.json` are picked up with
**Clusters → More → Reload from Disk**.

## Menu bar item

**Settings → Menu Bar** decides what sits in the menu bar; a preview shows the result as you
change it.

### Icon

The icon is one of:

- **One icon for all clusters** (the default): two stacked units, coloured by the most important
  thing across your clusters when **Show status with color** is on.
- **One icon that changes shape**: a cross when a cluster is unavailable, a warning triangle for an
  incident, a wrench during maintenance, a pause symbol while paused.
- **One dot per cluster**, in menu order (the first 8).

### Colours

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

### Text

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
