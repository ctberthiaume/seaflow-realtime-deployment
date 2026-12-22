"""Publish hourly samples in the timestamp directories used by shore plots."""

import shutil
import sys
from pathlib import Path
from tempfile import NamedTemporaryFile


def publish(source, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.exists():
        old, new = destination.stat(), source.stat()
        if (old.st_size, old.st_mtime_ns) == (new.st_size, new.st_mtime_ns):
            return
    # Sync runs independently. Replace each final file only after copying it.
    with NamedTemporaryFile(dir=destination.parent, delete=False) as tmp:
        staged = Path(tmp.name)
    try:
        shutil.copy2(source, staged)
        staged.replace(destination)
    finally:
        staged.unlink(missing_ok=True)


def main(root, sync):
    for kind, name in (("noise", "last-1-hours.fullSample.parquet"),
                       ("beads", "last-1-hours.beadSample.parquet"),
                       ("opp", "{hour}.1H.opp.sample.parquet")):
        for source in (root / kind).glob("*.parquet"):
            # Restore the ISO timestamp expected by the shore plotter.
            date, clock = source.name.split(".")[0].split("T")
            hour = date + "T" + clock.replace("-", ":")
            publish(source, sync / hour / name.format(hour=hour))


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
