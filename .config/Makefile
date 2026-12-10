.PHONY: all lint test

all: lint test

# Shell scripts that have tests (add more as they get covered)
TESTED_SCRIPTS := bin/agent-capture bin/agent-restore bin/lib/agent-common.sh bin/clean-clipboard bin/mise-install-default-packages bin/__tmux-rename-from-claude bin/init-gitlocaldotfile bin/claude-config-sync bin/lib/merge-config.sh claude/skills/claude-config-capture/drift-report.sh

lint:
	shellcheck -x -P SCRIPTDIR $(TESTED_SCRIPTS)

test:
	bats tests/bin
