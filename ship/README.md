## Install

### Miniforge / conda / mamba

Replace the miniforge installer URL wtih `https://github.com/conda-forge/miniforge/releases/latest/download/Miniforge3-Darwin-arm64.sh` on Apple Silicon Mac, or `https://github.com/conda-forge/miniforge/releases/latest/download/Miniforge3-Darwin-x86_64.sh` for Intel Mac.

```sh
curl -LO https://github.com/conda-forge/miniforge/releases/latest/download/Miniforge3-Linux-x86_64.sh
bash Miniforge3-Linux-x86_64.sh -b -p $PWD/conda
source ./conda/bin/activate
eval "$(mamba shell hook --shell bash)"
```

### Snakemake

Create and activate a new conda/mamba environment and install some useful packages

```sh
conda create -c conda-forge -c bioconda -c nodefaults -n snakemake snakemake
conda activate snakemake
```

### Ship scripts and launchd

Run `make` from `ship/` as the `seaflow` user to list targets. The plists
refer to `/Users/seaflow/bin`. Run the following commands without sudo.

On a new Mac, install the Xcode Command Line Tools and run
`make install-wrapper`. Grant Full Disk Access to
`/Users/seaflow/bin/fda-wrapper` in System Settings → Privacy & Security.
Replacing the wrapper may require renewing this permission.
`make fda-wrapper` builds and signs the local binary, and `make clean`
removes only that build.

For initial installation and routine updates, run

```sh
make install
make check-installed
```

`make install` runs `make check` to validate Bash syntax and parse plists
with Python 3, then runs both installation targets. It preserves the
authorized wrapper and local configuration files.

- `make install-scripts` installs shell scripts in `/Users/seaflow/bin`
  and creates the log directory. Scheduled jobs use the updated scripts
  on their next invocation.
- `make install-launchd` copies plists to `~/Library/LaunchAgents`.
  Load new agents or reload changed plists separately.

`make check-installed` compares the scripts and plists on disk with the
checkout. It does not check running jobs or Full Disk Access.

### Starting one job at a time

Run `make jobs` for the available names and `make status` for a summary.
Use the short name from the first column. The commands read the installed
plists and target the current user's GUI session. The user must be logged
into the Mac, even when administering it over SSH.

```sh
make enable JOB=mount-seaflow
make status JOB=mount-seaflow
make logs JOB=mount-seaflow
```

Press Ctrl+C to stop following logs. Verify the mount, then repeat with
`JOB=seaflow-transfer`. Check that files are arriving before starting
`sync-realtime-repo`, `snakemake-seaflow-analysis`, and finally `sync`.
Start `wancheck` and `cruisemic` independently as needed.

| Target | Effect on the selected job |
| --- | --- |
| `enable` | Persistently enable and load if needed |
| `disable` | Unload and persistently disable |
| `load` / `unload` | Change the current session only |
| `reload` | Unload if loaded, then load the installed plist |
| `run` | Kickstart a loaded job without forcing an active process to restart |
| `logs` | Follow the last 30 lines and new output from configured logs |
| `status` | Show the summary and detailed launchd report for one job |

Loading a job with `RunAtLoad` starts it immediately. Unloading or
reloading can interrupt active work. A persistently disabled job needs
`enable` before it can load. In the status summary, `default` means
launchd reported no explicit enable or disable override.

### Wrapper checks before departure

Run these steps on the Mac while the `seaflow` user is logged into the GUI.
If the wrapper is already installed, skip the initial build and installation.

```sh
make test-wrapper
make backup-wrapper
make check-wrapper
make standby-wrapper
```

The backup in `~/realtime-backups/fda-wrapper/` contains the signed binary
and `SHA256SUMS`. Keep it private. Backup and standby creation refuse to
overwrite existing files. Grant the standby executable Full Disk Access in
System Settings, then test both paths and protect them.

```sh
make test-wrapper WRAPPER_PATH="$HOME/bin/fda-wrapper-backup"
make protect-wrapper
make protect-wrapper WRAPPER_PATH="$HOME/bin/fda-wrapper-backup"
```

`test-wrapper` creates temporary input under `~/Desktop/realtime/` and
loads a uniquely named LaunchAgent in the current user's GUI session.
It checks that the wrapper can read and write there, then unloads the
agent and removes the test files. No cruise data is needed. If creating
the input fails, check the invoking session's Desktop access first.
Success demonstrates Desktop access only. Check Full Disk Access in
System Settings separately. `check-wrapper` checks the signature and
compares the installed binary with the saved backup and checksum.

`make install-wrapper` refuses to overwrite the installed file.
If the file is missing, `make restore-wrapper` copies the verified backup
to the original path without re-signing it. Test access again after recovery.
For a deliberate upgrade with local access, verify the backup, run
`chflags nouchg "$HOME/bin/fda-wrapper"` to remove the immutable flag,
then run `make replace-wrapper` and confirm the prompt. Recheck permissions
and retain the old backup separately before establishing a new baseline.
Neither installation nor restoration guarantees macOS authorization.

### Hourly subsampling

Point `SEAFLOWPYPATH` at seaflowpy 15.4.0. For existing deployments, update
`config/config.yaml` before running. Set `sample_noise_count: 3000` and
`sample_bead_count: 1500`. Both are per EVT file. Remove `tail_hours` and
`sample_full_count`. The first run backfills from the cruise start and
can queue a large transfer if the cruise is already underway.

Leave `exclude_latest_hour: true` while collecting data. EVT and OPP each
skip their newest calendar hour. After acquisition and analysis finish,
run the workflow once with `--config shell_config=$HOME/seaflow-realtime.conf exclude_latest_hour=False`
to include the final partial hour.

Local hourly files live under `noise/`, `beads/`, and `opp/`. The sync
directory retains the timestamp folders and filenames used by shore plots.

### Reference filter parameters

Ship diagnostics and shore plots use the CSVs in `workflow/scripts/filter/`.
The files for instruments 130 and 740 were copied unchanged from
`inst/filter/` in popcycle commit `cec96af1e1db391e337924f6ff37eb091f5bfe43`.
Their historical values are identical. Keep separate files so each instrument
can be calibrated independently. Redeploy the shore role after changes.

### OPP quantile

Set `quantile: 2.5` in `config/config.yaml` for population statistics, SFL
OPP counts and ratios, and the drift reference. The default is 2.5.
The other supported values are 50 and 97.5. On shore, set the Consul key
`subsample-processing/quantile` to the same value for OPP and VCT plots.
It also defaults to 2.5. Ship and shore settings are independent.

Use popcycle 7.5.0 or later in the R library visible to the workflow.
Start each cruise with a fresh analysis database. Popcycle 7.5.0 and
seaflowpy 15.4.0 write q2.5 counts and ratios to `opp2`. The workflow
assumes this convention throughout the cruise. Selecting 50 or 97.5
changes the exported values while keeping `opp2` at q2.5.
