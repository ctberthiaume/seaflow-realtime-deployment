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
