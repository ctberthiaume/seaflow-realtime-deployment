"""Operate on individual SeaFlow LaunchAgents in the login user's GUI domain."""

import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys


DOMAIN = f"gui/{os.getuid()}"
PLISTS = {p.stem[6:]: p for p in sorted(Path(__file__).with_name("launchd").glob("local.*.plist"))}


def read_plist(path):
    with path.open("rb") as stream:
        return plistlib.load(stream)


def launchctl(*args):
    subprocess.run(["launchctl", *args], check=True)


def service_info(target):
    result = subprocess.run(["launchctl", "print", target], capture_output=True, text=True)
    if result.returncode == 0:
        return result.stdout
    if result.returncode == 113 or "Could not find service" in result.stderr:
        return None
    raise RuntimeError(result.stderr.strip() or f"Cannot inspect {target}")


def show_status(directory, job):
    # launchctl's text format varies by release. Keep the raw single-job
    # report available even when summary fields aren't present.
    output = subprocess.check_output(["launchctl", "print-disabled", DOMAIN], text=True)
    overrides = dict(re.findall(r'"([^"]+)"\s*=>\s*(enabled|disabled|true|false)', output))
    print(f"{'JOB':29} {'OVERRIDE':10} {'STATE':15} LAST EXIT")
    for name in ([job] if job else PLISTS):
        path = directory / PLISTS[name].name
        label = read_plist(path if path.exists() else PLISTS[name])["Label"]
        info = service_info(f"{DOMAIN}/{label}")
        fields = dict(re.findall(r"^\s*(state|last exit code|last terminating signal) = (.+)$",
                                 info or "", re.MULTILINE))
        state = fields.get("state", "loaded" if info else "unloaded")
        last = fields.get("last exit code", fields.get("last terminating signal", "-"))
        override = overrides.get(label, "default")
        print(f"{name:29} {override:10} {state:15} {last}")
        if not path.exists():
            print(f"  Missing installed plist {path}")
        if job and info:
            print(info, end="")


def main(action, directory, job):
    if action == "jobs":
        for name, path in PLISTS.items():
            print(f"{name:29} {read_plist(path)['Label']}")
        return
    if not job and action != "status":
        raise ValueError(f"Specify one job, e.g. make {action} JOB=seaflow-transfer")
    if job and job not in PLISTS:
        raise ValueError(f"Unknown job {job!r}. Run make jobs to list available names.")
    if action == "status":
        show_status(directory, job)
        return

    path = directory / PLISTS[job].name
    config = read_plist(path)
    if action == "logs":
        paths = [config[k] for k in ("StandardOutPath", "StandardErrorPath") if k in config]
        if not paths:
            raise ValueError(f"No logs configured for {job}")
        os.execvp("tail", ["tail", "-n", "30", "-F", *paths])

    target = f"{DOMAIN}/{config['Label']}"
    loaded = service_info(target) is not None
    if action == "run":
        if not loaded:
            raise ValueError(f"{job} is unloaded. Use make enable JOB={job} first.")
        launchctl("kickstart", target)
        return
    if action == "enable":
        launchctl("enable", target)
    if action in ("disable", "unload", "reload") and loaded:
        launchctl("bootout", target)
        loaded = False
    if action == "disable":
        launchctl("disable", target)
    if action in ("enable", "load", "reload") and not loaded:
        launchctl("bootstrap", DOMAIN, str(path))
        loaded = True
    print(f"{target} is {'loaded' if loaded else 'unloaded'}")


if __name__ == "__main__":
    try:
        main(sys.argv[1], Path(sys.argv[2]), sys.argv[3])
    except (OSError, ValueError, KeyError, RuntimeError, plistlib.InvalidFileException,
            subprocess.CalledProcessError) as error:
        sys.exit(f"LaunchAgent operation failed: {error}")
