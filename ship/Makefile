# The plists use absolute paths under /Users/seaflow.
SHIP_HOME := /Users/seaflow
CC = clang
CFLAGS = -O2
WRAPPER := aux/bin/fda-wrapper
LAUNCHD_DIR ?= $(HOME)/Library/LaunchAgents
SCRIPTS := $(wildcard aux/bin/*.sh)
PLISTS := $(wildcard aux/launchd/*.plist)
BIN := $(DESTDIR)$(SHIP_HOME)/bin
WRAPPER_PATH ?= $(BIN)/fda-wrapper
BACKUP_DIR ?= $(DESTDIR)$(SHIP_HOME)/realtime-backups/fda-wrapper
WRAPPER_TOOL = python3 aux/wrapper.py "$@" "$(WRAPPER_PATH)" "$(BACKUP_DIR)" "$(WRAPPER)"
JOBS := $(DESTDIR)$(LAUNCHD_DIR)
AGENT_TARGETS := jobs status enable disable load unload reload run logs
# Ignore unrelated JOB variables inherited from the login shell.
ifeq ($(origin JOB),command line)
export AGENT_JOB := $(value JOB)
else
export AGENT_JOB :=
endif

# Only system-wide installation requires privilege. DESTDIR stages a local copy.
ifeq ($(DESTDIR),)
ifneq ($(filter /Library/%,$(LAUNCHD_DIR)),)
PRIVILEGE := sudo
OWNERSHIP := -o root -g wheel
endif
endif

.DELETE_ON_ERROR:
.PHONY: backup-wrapper restore-wrapper check-wrapper protect-wrapper replace-wrapper test-wrapper standby-wrapper
.PHONY: $(AGENT_TARGETS) help fda-wrapper install-wrapper install install-scripts install-launchd check check-installed clean

help:
	@echo "  fda-wrapper      Build and sign the macOS wrapper"
	@echo "  install-wrapper  Install only if missing"
	@echo "  backup-wrapper   Save the installed binary and SHA-256 once"
	@echo "  restore-wrapper  Restore verified backup only if the installed file is missing"
	@echo "  check-wrapper    Verify signature and backup integrity"
	@echo "  standby-wrapper  Copy the backup to bin/fda-wrapper-backup"
	@echo "  protect-wrapper  Set the user immutable flag on the installed wrapper"
	@echo "  test-wrapper     Test Desktop read/write through a temporary LaunchAgent"
	@echo "  replace-wrapper  Replace explicitly (may invalidate Full Disk Access)"
	@echo "  install          Install shell scripts and launchd plists"
	@echo "  install-scripts  Install shell scripts into $(BIN)"
	@echo "  install-launchd  Copy plists to $(JOBS) without loading them"
	@echo "  check            Check shell syntax and parse plists"
	@echo "  check-installed  Compare installed scripts and plists with this checkout"
	@echo "  clean            Remove the local wrapper build"
	@echo "  jobs             List available LaunchAgents"
	@echo "  status           Show all jobs or details with JOB=sync"
	@echo "  enable/disable   Persistently enable and load or unload and disable JOB=sync"
	@echo "  load/unload      Load or unload JOB=sync for this login"
	@echo "  reload           Reload the installed plist for JOB=sync"
	@echo "  run              Trigger a loaded job, e.g. make run JOB=sync"
	@echo "  logs             Follow the configured logs for JOB=sync"

$(AGENT_TARGETS):
	@python3 aux/agents.py "$@" "$(JOBS)" "$$AGENT_JOB"

fda-wrapper: $(WRAPPER)

$(WRAPPER): $(WRAPPER).c
	$(CC) $(CFLAGS) -o "$@" "$<"
	codesign --force --sign - "$@"

install-wrapper:
	@test ! -e "$(WRAPPER_PATH)" && test ! -L "$(WRAPPER_PATH)" || { echo "Wrapper already exists. Leaving it untouched."; exit 1; }
	@$(MAKE) fda-wrapper
	@$(WRAPPER_TOOL)

replace-wrapper: $(WRAPPER)
	@$(WRAPPER_TOOL)

backup-wrapper restore-wrapper check-wrapper protect-wrapper test-wrapper standby-wrapper:
	@$(WRAPPER_TOOL)

# Routine deployments must preserve the authorized wrapper.
install: install-scripts install-launchd

clean:
	$(RM) "$(WRAPPER)"

check:
	@set -e; for script in $(SCRIPTS); do /bin/bash -n "$$script"; done
	@python3 -c 'import pathlib, plistlib, sys; [plistlib.loads(pathlib.Path(p).read_bytes()) for p in sys.argv[1:]]' $(PLISTS)
	@echo "Checked shell syntax and launchd property lists."

install-scripts: check
	mkdir -p "$(BIN)" "$(DESTDIR)$(SHIP_HOME)/log"
	install -m 0755 $(SCRIPTS) "$(BIN)/"

install-launchd: check
	$(PRIVILEGE) mkdir -p "$(JOBS)"
	$(PRIVILEGE) install $(OWNERSHIP) -m 0644 $(PLISTS) "$(JOBS)/"

check-installed: check
	@set -e; for src in $(SCRIPTS); do \
		dst="$(BIN)/$${src##*/}"; cmp "$$src" "$$dst"; test -x "$$dst"; \
	done
	@set -e; for src in $(PLISTS); do cmp "$$src" "$(JOBS)/$${src##*/}"; done
	@echo "Installed scripts and plists match this checkout."
