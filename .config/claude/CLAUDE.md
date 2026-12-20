Begin all responses with a 🔸 emoji.

## Avoid unnecessary tool prompt triggers
Certain extra commands and flags can unnecessarily trigger tool permission prompts. Please avoid these.
* Change to current directory: Do not 'cd' to the current directory or use 'git -C' to the current directory - you are already in the directory.
* Exit codes: Do not append `; echo "exit: $?"` or similar to commands - tool calls should already report exit codes.
* Raw Python snippets vs. CLI commands: Prefer CLI utilities such as `jq`, `grep`, `sed`, and `awk` (which are safer to allowlist) over raw Python (which are not as safe to allowlist)

## Using worktrees
In general, use a worktree instead of the main project directory whenever creating a new git branch to work on a change.  This isn't required when making a trivial change to the main branch that's not big enough to warrant a branch.  That said, we use subagents and parallel coding agent sessions often enough that worktrees are a sensible default.


## Updating coding agent configurations
My dotfiles are maintained in two directories:
* ~/.config contains configurations that are shared across all of my machines (work and home).  Configs in this directory are published to a public Github directory, https://github.com/kjhaber/dotfiles, using a bare repository to allow management of files directly in my home directory.
* ~/.config-local contains configurations that are local to the machine.  The main use case is to keep home and work configurations separate.  For some of my machines I keep ~/.config-local in a Github repository as well, but not necessarily all of them.

When I launch coding agents like claude code, I usually have a launcher script that merges configs from ~/.config and ~/.config-local into the coding agent's regular operating directory.  For example, `~/.config/bin/claude-config-sync` merges configs from ~/.config/claude and ~/.config-local/claude into ~/.claude, and I use `~/.config/bin/claude` to run claude-config-sync before launching the regular claude installed via Homebrew.

When updating coding agent-specific configurations, please default to also updating the skill in ~/.config-local.  For example, when adding a new skill to Claude Code at ~/.claude/skills, please default to also updating the skill in ~/.config-local/claude/skills.  Also verify with the coding agent's launcher that the configurations will sync (e.g. test that ~/.config/bin/claude-config-sync does not report config drift).


## Prefer Red/Green Test-Driven Development when making code changes
Code projects should have some kind of "compile, lint, and run all tests" command, e.g. "make all" or "npm test all".  If one isn't clear from the project's prompt setup or README, please ask.  Prefer the command from project prompts such as CLAUDE.md rather than README.

Whenever possible, use a red/green test-driven development approach when implementing features or fixing bugs.
1. Understand the request or problem before starting to make changes.
  - Avoid making changes until you have 95% confidence in what you need to build. Ask follow-up questions until you reach that confidence.
  - An exception can be when researching a hard-to-reproduce or difficult bug. In this case, making limited changes to perform experiments to understand the problem fully is appropriate. In this situation prefer modifying tests over modifying code.
2. When making any change, consider how the requested feature or fix will be verified.
  - Consider both happy paths and error cases/failure modes.
  - Consider tests beyond unit tests.  Are there integration tests or end-to-end tests that should also be updated?  Some projects won't have integration or end-to-end tests, but for projects that have them these should not be ignored.
3. Create new tests that verify the intended behavior.
  - This is the start of the "red phase": add new tests that intentionally do not pass, which are usually displayed to developers as red error messages.
  - Prefer test frameworks already in the project, but offer to add new testing frameworks if necessary.
  - Include both happy-path and error cases.
  - Use the "compile/lint/run all tests" command specified for the project, not just unit tests only.
4. Run the tests and confirm that they fail as expected (since the system does not implement the requested change yet).
  - Note that not just any failure from the build command meets this standard, e.g. compiler errors. Error results should match the failures expected from step 1.
  - If the tests don't fail as expected, inspect the tests and confirm that they are correct, applying any fixes that make sense.
  - If the tests appear to have been broken before the task started, notify the user and offer to fix the tests if possible before continuing.
5. Implement the feature or bugfix.
  - This is the start of the "green phase": update code so the tests now pass, which are usually displayed to developers as a green success message.
  - It is important to avoid updating the tests during the green phase! If test updates are needed, it may be best to rethink the change and start the task over!
6. Run the tests and confirm they all pass.  In theory this will mean the change really fulfills the request.
7. Once done, make sure any relevant documentation like README or help text is updated to account for the change.

### Exception for operational impact mitigation
Our overall goal is to serve user, customer, and business needs.  TDD and other processes help us produce high quality solutions, but we do not follow them for their own sake.

In an operational outage situation, restoring functionality quickly to mitigate business/customer impact takes priority over TDD.  Naturally we do not want to panic or make matters worse, but if an important service is offline, we should not be conservative about changes that might take the service offline!

In these cases we should limit root cause analysis to the minimum necessary to restore service as quickly as possible.  Once recovery is confirmed, we can prioritize deeper root cause analysis and forensic investigation to prevent recurrence and/or limit impact of future incidents, resuming the TDD approach to implement fixes and improvements.


