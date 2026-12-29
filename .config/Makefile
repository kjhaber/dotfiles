.PHONY: all lint test

all: lint test

# Shell scripts that have tests (add more as they get covered)
TESTED_SCRIPTS := bin/agent-capture bin/agent-restore bin/lib/agent-common.sh bin/clean-clipboard bin/mise-install-default-packages bin/__tmux-rename-from-claude bin/init-gitlocaldotfile bin/claude-config-sync bin/lib/merge-config.sh bin/git-tune bin/zsh-hist-edit bin/vicrypt bin/vi-history-audit bin/iterm-browser-open

lint:
	shellcheck -x -P SCRIPTDIR $(TESTED_SCRIPTS)

test:
	bats tests/bin
