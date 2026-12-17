# server-forge

Sets up a fresh Ubuntu server (24.04 LTS / 26.04 LTS) for production with one command run on the server as root,
a guided TUI, a plan before any change, and `doctor` to check the server later. It turns the owner's Obsidian guide
"Configurações de Servidores - 2026" into code and evolves it (see `docs/ROADMAP.md` for decisions and research).

Sister project: `luispoliveira/server-shell` (the user's shell). server-forge only *runs* its `install.sh` as a
component; never copy its code here.

## Layout

- `tools/install.sh`: bootstrap only (POSIX sh). As root: clones `SERVER_FORGE_REPO` into `/opt/server-forge` (or
  `git pull --ff-only`), links `/usr/local/sbin/server-forge`, runs `server-forge` with its arguments (default `install`).
- `bin/server-forge`: the CLI. `ORDER` is the run order of the components and the list of what exists; `PROTECTED`
  are never uninstalled; `PROFILE_NAMES` the profiles. `install`/`plan` = load answers (saved, then `--config`) →
  wizard on a terminal unless `--yes` → `defaults_*` → `ask_*` → `validate_*` → `plan_*` → confirm → secrets →
  save answers → `apply_*` each in a subshell (`set -eE`, ERR trap, output to `/var/log/server-forge.log`) → state.
  `update` = pull + `install --yes` limited to the components in the state (`SF_ONLY`).
- `lib/common.sh`: `die`, `require_system`, answers file (`load_answers` parses, never sources), state
  (`/var/lib/server-forge/state`: `component <name>`, `ufw-rule <rule>`, `ssh-private` while tailscale closed public
  SSH; `ssh_ufw_rule` gives the SSH rule for either case), secrets (`/etc/server-forge/secrets`,
  0600), validators, `current_ssh_port`, `doctor_check`.
- `lib/ui.sh`: gum v2.0.2 (sha256 pinned per arch, cached in `.cache/`) or plain prompts on `/dev/tty`. Messages go
  to fd 3 (the real stdout) because component output goes to the log. `SF_UI=plain` forces the fallback.
- `components/<name>.sh`: metadata lines `DESCRIPTION="…"`, `PROFILES="…"`, `KEYS="…"` (answer keys saved to the
  answers file; read with `sed`, keep them on one line in double quotes) and functions `defaults_<n>`, `ask_<n>`,
  `validate_<n>` (dies on bad answers, before any change), `plan_<n>` (prints, changes nothing), `apply_<n>`
  (idempotent), `doctor_<n>` (`doctor_check` lines), optional `uninstall_<n>`. `-` in a name becomes `_` in functions.
- `openspec/`: specs per capability (`cli`, `wizard`, `base-system`, `admin-access`, `firewall`) and changes.

## Rules

- Every answer key starts with `SF_`; a key ending in `_PASSWORD` never goes in the answers file (secrets file only).
- A component never changes anything in `validate_*` or `plan_*`. Validation of every selected component runs before
  the first `apply_*`.
- `apply_*` must be idempotent: a second run changes no file content and adds no duplicate rule/key/state line.
  Only firewall rules recorded as `ufw-rule` in the state may be deleted by server-forge.
- Never lock the owner out: the firewall opens the new SSH port before sshd moves; `ssh` checks keys, the firewall
  and `sshd -t` before reloading, and asks for a login test on a terminal.
- Uninstall never reopens access: `base`, `admin-user`, `ufw`, `ssh` stay.
- Pinned downloads always carry a sha256 in the repo. No new runtime dependency besides gum.
- Bash with `set -euo pipefail`: a `cat`/`grep` that may fail at the end of a pipeline or a `$(…)` needs `|| true`.
- `shellcheck -S warning` must be clean (`.shellcheckrc`).

## Validation

```bash
shellcheck -S warning -x -P SCRIPTDIR bin/server-forge lib/*.sh components/*.sh tools/install.sh tests/*.sh
tests/run.sh                                  # every tests/test_*.sh on ubuntu:24.04 (needs Docker + network)
BASE=ubuntu:26.04 tests/run.sh                # same on 26.04
tests/run.sh tests/test_apply.sh              # one file
```

`tests/run.sh` builds `Dockerfile` (systemd as PID 1, the working tree committed into `/src`, so uncommitted changes
are tested) and runs each test file in a fresh `--privileged --cgroupns=host` container; it unmounts Docker's
`/etc/hostname` bind mount so `hostnamectl` works as on a VM. Tests drive the wizard through a pty with `script`;
`script` never sends EOF, so every pty run must get all its answers (and is wrapped in `timeout`).
Run the whole suite on both releases before declaring a change done. CI does the same (`.github/workflows/ci.yml`).

## Git

Main branch: `main`. Conventional Commits in English (`feat:`, `fix:`, `test:`, `docs:`, `chore:`).

## README and roadmap

`README.md` is the manual for whoever installs (English). Update it in the same commit as any change to what the user
runs or sees: commands, options, answer keys, what is changed on the server, supported systems.
When a change is implemented, tick its items in `docs/ROADMAP.md` with `_(change <name>)_`; rewrite an item in one
line if the implementation diverged.

## OpenSpec Explore & Propose

When running OpenSpec explore or propose mode (the `openspec-explore` and `openspec-propose` skills), ask every
clarifying question through the **`AskUserQuestion`** tool — never as plain text in the reply. Keep the skill's
one-focused-question default; group related questions only when they unlock the same decision (max 4 per call),
offer 2–4 concrete options each, and put the recommended option first with `(Recommended)`. Open-ended discussion
and findings stay in normal text; only the questions go through the tool.

## OpenSpec Apply

When running OpenSpec apply mode (the `openspec-apply-change` skill, "openspec apply"), before implementing the
first task ask through the **`AskUserQuestion`** tool whether to launch multiple agents or not. Ask once per apply
run, not once per task. Base the options on `tasks.md`:
- **Single session**: implement every task sequentially in this session. Recommended when the tasks share files or
  depend on each other, or when there are only a few tasks.
- **Multiple agents in parallel**: one subagent per independent task group. Tasks that touch the same files or
  depend on each other stay in the same agent. Each agent keeps the SDD order (tests first) and the BLOCKED rule.
  Recommended only when there are 2+ groups that are truly independent. Name the groups in the option description.

After the agents finish, review their changes together, run shellcheck and the test suite on both releases, and only
then mark the tasks done in `tasks.md`.
