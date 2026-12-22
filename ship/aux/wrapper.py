"""Manage the ship Mac's signed wrapper independently of routine deployment."""

import hashlib
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
import uuid


def verify(path):
    if path.is_symlink() or not path.is_file() or not os.access(path, os.X_OK):
        raise ValueError(f"Expected an executable file at {path}")
    subprocess.run(["codesign", "--verify", "--strict", str(path)], check=True)
    print(f"Verified signature: {path}")


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def copy_binary(source, dest, replace=False):
    # Stage on the same filesystem. link() refuses even dangling symlinks.
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest.parent) as directory:
        staged = Path(directory) / dest.name
        shutil.copyfile(source, staged)
        staged.chmod(0o700)
        verify(staged)
        if digest(staged) != digest(source):
            raise ValueError("Wrapper copy failed SHA-256 verification")
        if replace:
            staged.replace(dest)
        else:
            os.link(staged, dest)
    print(f"Copied wrapper to {dest}")


def check_backup(backup, checksum):
    verify(backup)
    expected = checksum.read_text().strip()
    if expected != f"{digest(backup)}  fda-wrapper":
        raise ValueError("Backup differs from its SHA-256 record")



def test_access(wrapper):
    domain = f"gui/{os.getuid()}"
    label = "local.seaflow.wrapper-test." + uuid.uuid4().hex
    subprocess.run(["launchctl", "print", domain], stdout=subprocess.DEVNULL, check=True)
    root = Path.home() / "Desktop" / "realtime"
    with tempfile.TemporaryDirectory(dir=root, prefix=".wrapper-test-") as folder, \
         tempfile.TemporaryDirectory() as temp:
        src, dest = Path(folder) / "input", Path(folder) / "output"
        src.write_text(label + "\n")
        plist, log = Path(temp) / (label + ".plist"), Path(temp) / "stderr"
        job = {
            "Label": label, "RunAtLoad": True,
            "ProgramArguments": [str(wrapper), "/bin/bash", "-c",
                                 'IFS= read -r value < "$1" && echo "$value" > "$2"',
                                 label, str(src), str(dest)],
            "StandardErrorPath": str(log),
        }
        plist.write_bytes(plistlib.dumps(job))
        subprocess.run(["launchctl", "bootstrap", domain, str(plist)], check=True)
        try:
            for _ in range(100):
                if dest.exists() and dest.read_bytes() == src.read_bytes():
                    print("LaunchAgent read and wrote synthetic Desktop data successfully")
                    return
                if log.exists() and log.stat().st_size:
                    raise ValueError(log.read_text().strip())
                time.sleep(0.1)
            raise ValueError("No matching result after 10 seconds. Check launchd and Desktop access.")
        finally:
            subprocess.run(["launchctl", "bootout", f"{domain}/{label}"], check=True)


def main(action, installed, directory, build):
    backup = directory / "fda-wrapper"
    checksum = directory / "SHA256SUMS"
    if action == "install-wrapper":
        copy_binary(build, installed)
        print("Grant Full Disk Access to the installed wrapper in System Settings.")
        return

    if action == "restore-wrapper":
        check_backup(backup, checksum)
        copy_binary(backup, installed)
        print("Run make test-wrapper to verify access after restoration.")
        return

    verify(installed)
    if action == "backup-wrapper":
        directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        if checksum.exists() or checksum.is_symlink():
            raise ValueError(f"Refusing to overwrite {checksum}")
        copy_binary(installed, backup)
        with checksum.open("x") as stream:
            stream.write(f"{digest(backup)}  fda-wrapper\n")
    if action != "test-wrapper" or directory.exists():
        check_backup(backup, checksum)
        if digest(installed) != digest(backup):
            raise ValueError("Installed wrapper differs from the saved backup")
        print("Installed wrapper matches verified backup")

    if action == "test-wrapper":
        test_access(installed)
    elif action == "protect-wrapper":
        subprocess.run(["chflags", "uchg", str(installed)], check=True)
    elif action == "standby-wrapper":
        copy_binary(backup, installed.with_name("fda-wrapper-backup"))
        print("Grant the standby Full Disk Access separately and test it before departure.")
    elif action == "replace-wrapper":
        print("WARNING: Replacement may invalidate Full Disk Access. Have local access ready.")
        if input(f"Type REPLACE to overwrite {installed}: ") != "REPLACE":
            raise ValueError("Replacement cancelled")
        copy_binary(build, installed, replace=True)


if __name__ == "__main__":
    try:
        main(sys.argv[1], *(Path(p).absolute() for p in sys.argv[2:]))
    except (OSError, ValueError, EOFError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Wrapper operation failed: {exc}")
