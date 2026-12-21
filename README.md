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

**TL;DR:** a free macOS menu bar app that tells you at a glance whether your HPC clusters are up,
and optionally lists your Slurm jobs. Clone, run `./Scripts/bundle.sh`, copy the app to
`/Applications`.

HPCBar shows whether the HPC clusters you use are up: service health, scheduled maintenance and
announcements from each site's public status feed, and optionally your Slurm jobs and SSH
certificate expiry. Eighteen sites are built in, among them JSC, CINECA, NAISS, LUMI, NERSC, OLCF
and TACC.

<p align="center">
  <img src="docs/readme/menu.png" width="340" alt="The HPCBar menu: JUPITER unavailable with maintenance planned, an announcement for Arrhenius, maintenance for Leonardo, and LUMI operational">
  <img src="docs/readme/menu-jobs.png" width="340" alt="The HPCBar menu with Slurm jobs and SSH certificate expiry on each cluster's card">
</p>

<p align="center">
  <em>Left: status, maintenance and announcements. Right: with an SSH host, your jobs and certificate expiry.</em>
</p>

Public feeds are read every 30 minutes by default, nothing touches a cluster until you set an SSH
host, and there is no account, no telemetry and no dependency.

## Install

Needs a Mac with Apple Silicon, macOS 14 or later, and Xcode 16 or later. There is no download
yet: you build HPCBar on your Mac.

```bash
git clone https://github.com/laitifranz/hpcbar.git && cd hpcbar
```

```bash
./Scripts/bundle.sh
```

```bash
cp -R build/HPCBar.app /Applications/ && open /Applications/HPCBar.app
```

HPCBar has no Dock icon; it lives in the menu bar. The first launch shows three example clusters:
remove the ones you do not use and add your own with **Add Clusters…**.

### Update

Your clusters and settings are kept. From the folder you cloned:

```bash
git pull && ./Scripts/bundle.sh
```

Quit HPCBar with **More → Quit HPCBar**, then replace the installed copy:

```bash
rm -rf /Applications/HPCBar.app && cp -R build/HPCBar.app /Applications/ && open /Applications/HPCBar.app
```

### Uninstall

1. Turn off **Launch at login** in **Settings → General**.
2. Quit HPCBar with **More → Quit HPCBar**.
3. Move `HPCBar.app` to the Trash.
4. Optionally delete your clusters and settings:

   ```bash
   rm -rf ~/Library/Application\ Support/HPCBar
   ```

## Settings

Open **More → Settings…** in the menu (⌘,).

| Pane | What you set there |
|---|---|
| **General** | Launch at login, how often status is checked (10 minutes to 1 hour), pausing |
| **Menu Bar** | The icon (one for all clusters, one that changes shape, or a dot per cluster) and the text beside it |
| **Clusters** | Which clusters are shown. **+** lists every cluster HPCBar knows; **Custom Cluster…** adds any other |
| **Jobs** | How often and when your jobs are read |
| **Notifications** | Which events notify you, and for which clusters. Off until you switch them on |

Built-in sites: ACCESS, Alliance Canada, CHTC, CINECA, CSCS, EuroHPC, GWDG, Harvard FASRC, JSC, LUMI,
NAISS, NERSC, NeSI, OLCF, Pawsey, Sigma2 / NRIS, TACC and UC Davis HPC. CINECA, JSC, LUMI and NAISS
also show the maintenance announced on the EuroHPC allocations portal.

Details: [Clusters and the menu bar item](docs/clusters-and-menu-bar.md).

## Jobs (optional, over SSH)

A cluster's card can list your running and pending Slurm jobs.

**To switch it on:** edit the cluster in **Settings → Clusters** and set its **SSH host**, an alias
from `~/.ssh/config`. **Choose…** lists the aliases found there.

**What HPCBar does on the cluster:**

- It runs one command, `squeue --me`.
- Only when you open the menu or press refresh, never in the background.
- At most every 10 minutes per cluster by default, or every 2 minutes with the refresh button.
- Never with a prompt: if `ssh` would ask for a password or a sign-in, it fails instead.

**With SSH certificates:** set the cluster's **SSH certificate** to a `-cert.pub` file, or to
`agent:<text>` for one held by the SSH agent. The card then shows when it expires, and jobs are
read only while it has more than 2 h 15 min left, so HPCBar never triggers a renewal. After that
the card says to log in.

The limits can be changed in **Settings → Jobs**.

## Command line

`hpcbar` tells a script or a coding agent whether a cluster is ready, before it submits work. It
only reads what the app last saved, so calling it contacts nothing.

**To set it up:** link it into your PATH once.

```bash
sudo mkdir -p /usr/local/bin && sudo ln -sf /Applications/HPCBar.app/Contents/Helpers/hpcbar /usr/local/bin/hpcbar
```

**Commands:**

| Command | Result |
|---|---|
| `hpcbar status` | Your clusters as a table |
| `hpcbar status LUMI --json` | One cluster (or all, without a name) as JSON |
| `hpcbar check LUMI --no-maintenance-within 24h` | One line, and the answer as the exit code |

**In a script:** give `check` the time limit of the job you are about to submit.

```bash
hpcbar check LUMI --no-maintenance-within 24h && sbatch train.sh
```

| Exit code | Meaning |
|---|---|
| 0 | Ready |
| 1 | The cluster is degraded or worse |
| 2 | Maintenance is running, or starts within the given time |
| 3 | Unknown: no such cluster, or the status is out of date (HPCBar not running, or paused) |
| 64 | The command was wrong |

**With a coding agent:** give it
[`.skills/check-cluster-status/SKILL.md`](.skills/check-cluster-status/SKILL.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for development and testing guidelines.

## License

HPCBar is released under the [MIT License](LICENSE).

HPCBar is an independent project. It is not affiliated with, or endorsed by, any of the computing
centres whose status it shows; their names belong to their owners.

---

<p align="center">
  Made with ❤️ by <a href="https://francescolaiti.com">@laitifranz</a>
</p>
