---
name: check-cluster-status
description: Check whether an HPC cluster is up and whether maintenance is near, using the hpcbar command-line tool. Use before submitting, resubmitting or scheduling jobs on a cluster (sbatch, srun, a sweep, a long training run), when a job is unexpectedly pending or an SSH connection to a cluster fails, or when the user asks if a cluster is up or when its next maintenance is.
---

# Check cluster status with hpcbar

`hpcbar` reports the status of the user's HPC clusters: health, scheduled maintenance,
announcements and job counts. It reads what the HPCBar menu bar app last saved on this Mac. It
never contacts a status page or a cluster, so calling it is free and safe.

This skill is for agents working on the user's own projects. Copy this folder into your agent's
skills folder, or paste the text into its instructions.

## Find the tool

Try `hpcbar` first. If it is not on the PATH, it is inside the app:

```bash
/Applications/HPCBar.app/Contents/Helpers/hpcbar status
```

If neither exists, HPCBar is not installed. Say so and carry on without it; do not try to get
the same information by connecting to the cluster yourself.

## Before submitting work

Use `check`. The answer is the exit code; one line of explanation is printed.

```bash
hpcbar check JUPITER --no-maintenance-within 24h
```

Set `--no-maintenance-within` to the time limit of the job you are about to submit (`90m`, `24h`,
`2d`). A job whose time limit reaches into a maintenance window will not start until the
maintenance is over, so this catches a job that would sit in the queue for days.

| Exit code | Meaning | What to do |
|---|---|---|
| 0 | Ready | Go ahead. |
| 1 | The cluster is degraded or worse | Do not submit. Tell the user what it printed and ask. |
| 2 | Maintenance is running, or starts within the given time | Tell the user when. Offer a shorter time limit that ends before it, or waiting. |
| 3 | Unknown: no such cluster, or the status is out of date | See below. Do not treat it as ready, and do not treat it as down. |
| 64 | The command was wrong | Fix the command. |

To make a submission conditional in a script:

```bash
hpcbar check JUPITER --no-maintenance-within 12h && sbatch train.sh
```

## Cluster names

Names are the ones the user gave their clusters in HPCBar, matched without regard to case. Only
clusters shown in the app are known. List them with:

```bash
hpcbar status
```

If the cluster you need is not listed, tell the user it is not set up in HPCBar. Do not guess
that a similar name is the same machine.

## Reading the details

```bash
hpcbar status LUMI --json
```

```json
{
  "version": 1,
  "generatedAt": "2026-11-29T10:45:45Z",
  "paused": false,
  "clusters": [
    {
      "name": "LUMI",
      "site": "lumi",
      "health": "ok",
      "maintenanceInProgress": false,
      "nextMaintenance": {
        "title": "Scheduled maintenance",
        "start": "2026-12-07T08:00:00Z",
        "end": "2026-12-07T16:00:00Z"
      },
      "announcements": [{ "title": "…", "date": "2026-11-24T12:19:18Z" }],
      "jobs": { "running": 2, "pending": 4, "checkedAt": "2026-11-29T09:10:00Z" },
      "updatedAt": "2026-11-29T10:37:48Z",
      "stale": false
    }
  ]
}
```

All times are UTC. A field that is not known is left out, not set to null.

| Field | How to read it |
|---|---|
| `health` | `ok`, `degraded`, `major` or `down`. **Absent means the site publishes no health**, not that the cluster is fine. Some sites publish only maintenance or announcements. |
| `maintenanceInProgress` | True only when the site says when the maintenance ends and now is inside it. |
| `nextMaintenance.end` | Absent when the site does not publish it. Then you know when work must stop, not when it can resume. |
| `nextMaintenance.details` | What the window affects and how, as the site words it (for example which partitions, and whether it is a full or partial outage). Absent when the site says nothing more. |
| `jobs` | Counts from the last time the user opened HPCBar's menu; `checkedAt` can be hours old. Never use them to decide whether a job has finished. Absent if jobs are not set up. |
| `stale` | True when the status is too old to act on. Ignore `health` and maintenance when it is true. |
| `paused` | The user has paused updates in HPCBar; every status is stale until they resume. |

## When the status is out of date

Exit code 3 from `check`, or `"stale": true`, means HPCBar is not running, is paused, or could not
reach the site. `hpcbar` cannot refresh anything; only the app does, on its own schedule.

- Tell the user that the status is out of date and suggest opening HPCBar.
- Then ask whether to go ahead without the check. Do not decide that for them.

## Do not

- Call `hpcbar` in a tight loop to wait for a change. The app reads each site about every 30
  minutes, so checking more than once every few minutes shows nothing new.
- Connect to a cluster or fetch a status page yourself to "confirm" what `hpcbar` said, unless the
  user asks. HPCBar exists so that this is done once, politely, for everything on the Mac.
- Edit the files in `~/Library/Application Support/HPCBar/`. Read them through `hpcbar` only.
