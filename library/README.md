# Module Library

Each file in this directory is an executable Ansible module written in Bash. Ansible runs it as `bash <path> <args_file>` and expects one JSON object on stdout. The modules need no Python and no `jq`; they do use ordinary command-line tools (see [Requirements](../docs/how-it-works.md#requirements)).

The files are named `bash.<name>.sh`. Ansible finds them by file name in the module path, so a task calls `bash.<name>:`. There is no collection.

## All Modules

| Module | File | Distro | Replaces | Description |
|--------|------|--------|----------|-------------|
| `bash.dnf` | `bash.dnf.sh` | 🔴 RHEL | `ansible.builtin.dnf` | Install, remove, latest, groups, security/bugfix filters, autoremove, download-only; dnf5/dnf4 auto-detection |
| `bash.yum` | `bash.yum.sh` | 🔴 RHEL | `ansible.builtin.yum` (ansible-core ≤ 2.16; now redirects to `dnf`) | Same engine as `bash.dnf` with the 2.16 `yum` option set; picks dnf5, dnf, then legacy yum |
| `bash.apt` | `bash.apt.sh` | 🟢 Debian | `ansible.builtin.apt` | Install, remove, purge, latest, upgrade, local `.deb`, autoremove, cache, lock timeout |
| `bash.dpkg` | `bash.dpkg.sh` | 🟢 Debian | `ansible.builtin.dpkg_selections` only | Package selections (`install`/`hold`/`deinstall`/`purge`) |
| `bash.deb822_repository` | `bash.deb822_repository.sh` | 🟢 Debian | `ansible.builtin.deb822_repository` | `.sources` files in `/etc/apt/sources.list.d/`, signing keys in `/etc/apt/keyrings` |
| `bash.debconf` | `bash.debconf.sh` | 🟢 Debian | `ansible.builtin.debconf` | Pre-seed debconf values |
| `bash.systemd` | `bash.systemd.sh` | 🔀 systemd | `ansible.builtin.systemd_service` | Unit state, enable/disable, mask/unmask, daemon-reload |
| `bash.service` | `bash.service.sh` | 🔀 systemd | `ansible.builtin.service` (systemd only) | `state` and `enabled` through `systemctl` |
| `bash.user` | `bash.user.sh` | 🔀 Cross | `ansible.builtin.user` | Create, modify, remove users; groups, shell, home, pre-hashed password |
| `bash.group` | `bash.group.sh` | 🔀 Cross | `ansible.builtin.group` | Create, modify GID, remove groups |
| `bash.hostname` | `bash.hostname.sh` | 🔀 systemd | `ansible.builtin.hostname` (systemd only) | Set hostname via `hostnamectl` |
| `bash.timezone` | `bash.timezone.sh` | 🔀 systemd | `community.general.timezone` | Set timezone via `timedatectl set-timezone` |
| `bash.reboot` | `bash.reboot.sh` | 🔀 Cross | `ansible.builtin.reboot` (remote part only) | `shutdown -r +N`, returns without waiting |
| `bash.sysctl` | `bash.sysctl.sh` | 🔀 Cross | `ansible.posix.sysctl` | Kernel parameters in a sysctl file, `sysctl -w` / `-p` |
| `bash.known_hosts` | `bash.known_hosts.sh` | 🔀 Cross | `ansible.builtin.known_hosts` | Host keys in `known_hosts` via `ssh-keygen` |
| `bash.get_url` | `bash.get_url.sh` | 🔀 Cross | `ansible.builtin.get_url` | Download with `curl`, checksum, atomic `mv`, mode |
| `bash.lineinfile` | `bash.lineinfile.sh` | 🔀 Cross | `ansible.builtin.lineinfile` | Line present/absent in a file |
| `bash.firewalld` | `bash.firewalld.sh` | 🔴 RHEL | `ansible.posix.firewalld` | Services, ports, rich rules, masquerade via `firewall-cmd` |
| `bash.selinux` | `bash.selinux.sh` | 🔴 RHEL | `ansible.posix.selinux` | SELinux mode and policy type (no booleans) |
| `bash.iptables` | `bash.iptables.sh` | 🔀 Cross | `ansible.builtin.iptables` | Rules, `policy`, `flush`; ipv4/ipv6 |
| `bash.rpm_key` | `bash.rpm_key.sh` | 🔴 RHEL | `ansible.builtin.rpm_key` | RPM GPG key import/remove (needs `gpg`) |
| `bash.yum_repository` | `bash.yum_repository.sh` | 🔴 RHEL | `ansible.builtin.yum_repository` | `.repo` files |
| `bash.subscription_manager` | `bash.subscription_manager.sh` | 🔴 RHEL | `community.general.redhat_subscription` | RHSM register/unregister, pools, release |
| `bash.tuned` | `bash.tuned.sh` | 🔴 RHEL | none (no Ansible equivalent) | Tuned profiles via `tuned-adm` |

Which options of each original module are implemented: [`../docs/COVERAGE.md`](../docs/COVERAGE.md).

## Per-Module Documentation

| Module | Doc File | Module | Doc File |
|--------|----------|--------|----------|
| `bash.dnf` | [`bash.dnf.md`](../docs/bash.dnf.md) | `bash.apt` | [`bash.apt.md`](../docs/bash.apt.md) |
| `bash.yum` | [`bash.yum.md`](../docs/bash.yum.md) | | |
| `bash.systemd` | [`bash.systemd.md`](../docs/bash.systemd.md) | `bash.service` | [`bash.service.md`](../docs/bash.service.md) |
| `bash.group` | [`bash.group.md`](../docs/bash.group.md) | `bash.user` | [`bash.user.md`](../docs/bash.user.md) |
| `bash.dpkg` | [`bash.dpkg.md`](../docs/bash.dpkg.md) | `bash.deb822_repository` | [`bash.deb822_repository.md`](../docs/bash.deb822_repository.md) |
| `bash.debconf` | [`bash.debconf.md`](../docs/bash.debconf.md) | `bash.firewalld` | [`bash.firewalld.md`](../docs/bash.firewalld.md) |
| `bash.selinux` | [`bash.selinux.md`](../docs/bash.selinux.md) | `bash.iptables` | [`bash.iptables.md`](../docs/bash.iptables.md) |
| `bash.hostname` | [`bash.hostname.md`](../docs/bash.hostname.md) | `bash.reboot` | [`bash.reboot.md`](../docs/bash.reboot.md) |
| `bash.sysctl` | [`bash.sysctl.md`](../docs/bash.sysctl.md) | `bash.timezone` | [`bash.timezone.md`](../docs/bash.timezone.md) |
| `bash.tuned` | [`bash.tuned.md`](../docs/bash.tuned.md) | `bash.yum_repository` | [`bash.yum_repository.md`](../docs/bash.yum_repository.md) |
| `bash.rpm_key` | [`bash.rpm_key.md`](../docs/bash.rpm_key.md) | `bash.subscription_manager` | [`bash.subscription_manager.md`](../docs/bash.subscription_manager.md) |
| `bash.known_hosts` | [`bash.known_hosts.md`](../docs/bash.known_hosts.md) | `bash.get_url` | [`bash.get_url.md`](../docs/bash.get_url.md) |
| `bash.lineinfile` | [`bash.lineinfile.md`](../docs/bash.lineinfile.md) | | |

## Writing a Module

There is no template to copy: start from a small existing module, **`bash.timezone.sh`**, and keep its structure. A module has these parts, in this order:

1. **Shebang and header** — `#!/usr/bin/bash`, the licence lines, and a comment block (`# ansible-module: <name>`, `# description:`, `# options:`) that lists the options and the ones that are not supported yet (see docs/COVERAGE.md).
2. **Args bridge, copied verbatim** — the block between `# ---- Ansible-native args bridge ----` and `# ---- end args bridge ----`. It must stay byte-identical in every module (the first 110 lines of each file are the same).
3. **Defaults and helpers** — `set -uo pipefail` (some modules also use `-e`), the result variables (`CHANGED`, `FAILED`, `MSG`, `RC`), a Bash-only JSON string quoter, and `emit_result`. Never build the arguments into shell code with `eval`; read them with `key="${arg%%=*}"` / `val="${arg#*=}"` in a `case`.
4. **Argument parsing** — loop over `"$@"`, set one variable per option, and fail with `<option> is not supported yet (see docs/COVERAGE.md)` for an option of the original module that is not implemented (`<option>=<value> is not supported yet ...` for one unsupported choice value).
5. **Validation** — before any host access: unknown parameters (`Unsupported parameter(s): ...`), required options, choices, booleans, integers, paths.
6. **Sudo helper** — `use_sudo` is `auto`/`true`/`false` (`yes`/`no` accepted); the prefix is always `sudo -n`, never plain `sudo`; read-only queries run without it.
7. **Check-mode gate** — every mutating command is skipped when `[ "${ANSIBLE_CHECK_MODE:-false}" = true ]`, while `changed` is still computed as well as possible.
8. **JSON output** — one object with `changed`, `failed`, `msg` and `invocation.module_args`, printed by a single `emit_result`; exit 1 when `failed` is true. The module body runs in a background subshell: after the header the module creates a private result file (`_bm_res="$(mktemp ...)"`), sets traps (EXIT removes the file; HUP/INT/TERM stop the body and exit 129/130/143) and opens `(`. At the end of the file `) >/dev/null &` closes the subshell; the parent waits for it, reads the result file with a builtin, prints it and exits with the body's exit code. `emit_result` appends to `>>"$_bm_res"`. If the file is empty, holds more than one line or is not a `{...}` object, the parent prints a `failed` result ("module produced no result", "multiple results" or "an invalid result") instead and exits non-zero. Only the result reaches the real stdout. Anything else a command prints goes to `/dev/null`, and no child process inherits Ansible's stdout. Stderr (fd 2), and stdin (fd 0) under `ssh -tt`, are still the pty, as before. Never call the emit or fail function (`emit_result`/`_emit`, `fail`/`_fail`) from a subshell, a command substitution or a pipeline: the exit only leaves that inner shell, so the body would carry on and could write a second result (which the parent then rejects).

Add the module's doc `docs/bash.<name>.md` (parameter table with a status column, return values, a "Sudo" section with the exact commands), a test playbook `playbooks/test_<name>.yml`, and a table in `docs/COVERAGE.md`.

## Input Validation

Every `bash.*` module validates its arguments right after parsing, before any sudo, package manager or file access. A bad value fails fast with `{"failed": true, "msg": "..."}` and exit code 1; unknown parameters are rejected (`Unsupported parameter(s): k1, k2`). Messages follow one grammar: `<p> is required`, `<p> must be one of: a, b; got 'x'`, `<p> must be a boolean (true/false/yes/no); got 'x'`, `<p> must be a non-negative integer; got 'x'`, `<a> requires <b>`, `<a> and <b> are mutually exclusive`, `one of a, b is required`. Each test playbook has `NEG` tasks that assert the rejections.

## Args Bridge and Check Mode

Every module starts with the same *args bridge* block (between `# ---- Ansible-native args bridge ----` and `# ---- end args bridge ----`). Keep it identical across modules. It turns the args file ansible-core passes into `key=value` arguments in `$@`, and it also does the following:

- Python `True`/`False` become `true`/`false`.
- Python lists (`['a', 'b']`) become `a,b`.
- `None` options are dropped.
- `ANSIBLE_CHECK_MODE` is set to `true` or `false`.
- The final arguments are copied into the `ANSIBLE_ARGS` array.

In check mode a module must not modify the host. Gate every mutating command on `[ "${ANSIBLE_CHECK_MODE:-false}" = true ]`, usually inside the module's `run_cmd`-style helper, and still report `changed: true` when a change would happen.

## Output Convention

- **Always** output a single JSON object on stdout, and nothing else. Every module runs its body with stdout on `/dev/null` and hands the result to the parent shell through a private file (see "JSON output" above); no child process inherits Ansible's stdout. Never call the emit or fail function from a subshell, a command substitution or a pipeline. Reasons: a daemon that a module starts must not inherit Ansible's stdout (a pty or pipe), or it can keep the task open; and on Fedora 45 (systemd 262), `pam_systemd` in sudo's PAM stack prints OSC 3008 terminal sequences to sudo's stdout when that is a tty, and Ansible runs modules on a pty, so a `sudo -n` call with an uncaptured stdout corrupted the JSON.
- **Always** set `"changed"` and `"failed"` to `true` or `false`, and give a `"msg"`.
- On failure, exit with 1. On success, exit 0.
- Include `"invocation": {"module_args": {...}}` with the arguments the module used (secrets masked).
- `"rc"` is included by most modules (not by get_url, hostname, known_hosts, lineinfile, sysctl, yum_repository).
- Include `"results": [...]` with per-item outcome messages where applicable.
