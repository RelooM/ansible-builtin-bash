# Ansible Bash Modules

A set of Ansible modules written entirely in **Bash** — no Python on the managed host for the modules themselves. They are meant for minimal systems where the Python-based builtins cannot run, and they mirror the options of the Ansible modules they replace (see [Coverage](#coverage): not every option is implemented, and an option that is not implemented makes the module fail instead of being ignored).

[![License: GPL v3](https://img.shields.io/github/license/RelooM/ansible-builtin-bash)](LICENSE)
![Built with Bash](https://img.shields.io/badge/built%20with-Bash-1f425f)
![Platform](https://img.shields.io/badge/platform-Linux-lightgrey)
[![Modules](https://img.shields.io/badge/modules-24%20pure%20Bash-1f425f)](library)
![EL7](https://img.shields.io/badge/EL7-untested-lightgrey)
[![Tested on](https://img.shields.io/badge/tested%20on-AlmaLinux%209%2F10%20%C2%B7%20Fedora%2045%20%C2%B7%20Debian%2012%20%C2%B7%20Ubuntu%2022.04%2F24.04-blue)](#verification)

## Features

- **No Python needed by the modules** — Bash plus ordinary command-line tools (see [Requirements](#requirements)). Note that ansible-core's own `gather_facts`, `copy`, `file` and most other builtins still need Python on the target; set `gather_facts: false` on hosts without it.
- **Internal privilege escalation** — modules call `sudo -n` themselves, no Ansible `become` needed
- **No `jq` needed** — JSON output is built with pure Bash string quoting (no module calls `jq`)
- **Ansible-native args bridge** — modules read the args file ansible-core passes to non-Python modules, including quoted values with spaces, YAML lists and booleans
- **Check mode** — `--check` / `check_mode: true` skips every command that would modify the host (see [Check Mode](#check-mode) for the cases where a change is assumed)
- **Loud on unsupported options** — a brother option that is not implemented fails with `<option> is not supported yet (see docs/COVERAGE.md)`; unknown parameters fail with `Unsupported parameter(s): ...`

## Requirements

On the managed host:

| Requirement | Needed by |
|-------------|-----------|
| `bash` at `/usr/bin/bash` (the shebang). The code is written for bash 4.2+ (no namerefs) and was only run with bash 5.x | all modules |
| coreutils (`cat`, `mktemp`, `mv`, `cp`, `chmod`, `tee`, `stat`, `sort`, `tr`, ...), `grep`, `awk` | most modules; `awk` in dpkg, get_url, known_hosts, lineinfile, rpm_key, sysctl, yum_repository |
| `sed` | apt, subscription_manager |
| `sudo` (passwordless) when the connecting user is not root | all modules, unless `use_sudo: false` |
| `curl` | get_url, rpm_key (URL keys), deb822_repository (URL keys; `wget` is used when `curl` is missing) |
| `gpg` | rpm_key (reads the key ID from the key file) |
| `ssh-keygen` | known_hosts |
| `sha1sum` / `sha256sum` / ... (coreutils) | get_url `checksum` |
| the tool a module drives: `apt`/`dpkg`/`debconf`, `dnf`/`yum`/`rpm`, `systemctl`, `hostnamectl`, `timedatectl`, `firewall-cmd`, `iptables`, `sysctl`, `tuned-adm`, `subscription-manager`, `useradd`/`groupadd`, `shutdown`, `getenforce`/`setenforce` | the corresponding module |

## Quick Start

```bash
# Copy into your project or set the module path:
cp -r library/ /path/to/your/project/library/
ansible-playbook -i inventory playbook.yml --module-path /path/to/ansible-bash-modules/library
# or: export ANSIBLE_LIBRARY=/path/to/ansible-bash-modules/library
```

The modules are plain executables named `bash.<name>.sh`; Ansible finds them by file name in the module path and you call them as `bash.<name>:`. There is no collection and no FQCN.

```yaml
- hosts: web_servers
  tasks:
    - bash.apt:
        name: nginx
        state: present
    - bash.systemd:
        name: nginx
        state: started
        enabled: true
    - bash.group:
        name: deploy
        state: present
        gid: 5000
```

## All Modules

Every module is documented in [`docs/bash.<name>.md`](docs/) (parameters, return values, the exact commands run through sudo, limitations). Which options of the original Ansible module each one supports is in [`docs/COVERAGE.md`](docs/COVERAGE.md).

### Package Management

| Module | Distro | Replaces | Description |
|--------|--------|----------|-------------|
| `bash.dnf` | 🔴 RHEL/Fedora | `ansible.builtin.dnf` | Install, remove, latest, groups, security/bugfix filters, autoremove, download-only, repo enable/disable. Auto-detects dnf5 / dnf4. Changes are detected by comparing the installed set |
| `bash.yum` | 🔴 RHEL/CentOS | `ansible.builtin.yum` (ansible-core ≤ 2.16; current ansible-core redirects `yum` to `dnf`) | Same engine as `bash.dnf` with the 2.16 `yum` option set. Picks `dnf5`, then `dnf`, then legacy `yum`. EL7 is untested |
| `bash.apt` | 🟢 Debian/Ubuntu | `ansible.builtin.apt` | Install, remove, purge, latest, upgrade (`yes`/`safe`/`full`/`dist`), local `.deb`, autoremove, `update_cache` with `cache_valid_time`, `lock_timeout`. Check mode simulates with `apt -s` |
| `bash.dpkg` | 🟢 Debian/Ubuntu | `ansible.builtin.dpkg_selections` **only** | Package selections (`install`/`hold`/`deinstall`/`purge`). Installing a `.deb` is `bash.apt` with `deb:` |
| `bash.deb822_repository` | 🟢 Debian/Ubuntu | `ansible.builtin.deb822_repository` | Writes `/etc/apt/sources.list.d/<name>.sources`; installs `signed_by` keys (URL or inline) into `/etc/apt/keyrings` |
| `bash.rpm_key` | 🔴 RHEL/Fedora | `ansible.builtin.rpm_key` | Import/remove RPM GPG keys from a URL, file or key ID; fingerprint check. Needs `gpg` |
| `bash.yum_repository` | 🔴 RHEL/Fedora | `ansible.builtin.yum_repository` | Manage `.repo` files (`key = value` format) in `/etc/yum.repos.d` or `reposdir` |
| `bash.subscription_manager` | 🔴 RHEL | `community.general.redhat_subscription` | Register (activation key or username/password as root) / unregister, attach pools, set release |

### System Services

| Module | Distro | Replaces | Description |
|--------|--------|----------|-------------|
| `bash.systemd` | 🔀 systemd hosts | `ansible.builtin.systemd_service` | start/stop/restart/reload, enable/disable, mask/unmask, daemon-reload, `force`, `no_block`, `scope: system\|user` |
| `bash.service` | 🔀 systemd hosts | `ansible.builtin.service` (**systemd only**) | `state` (started/stopped/restarted/reloaded) and `enabled` through `systemctl`. No sysvinit/OpenRC |

### System Management

| Module | Distro | Replaces | Description |
|--------|--------|----------|-------------|
| `bash.group` | 🔀 Cross-distro | `ansible.builtin.group` | Create, modify GID, remove groups; `system`, `non_unique`, `force` |
| `bash.user` | 🔀 Cross-distro | `ansible.builtin.user` | Create, modify, remove users: UID, group(s), shell, home, comment, system users, pre-hashed password (`chpasswd -e`), `remove`/`force` |
| `bash.hostname` | 🔀 systemd hosts | `ansible.builtin.hostname` (**systemd only**) | Set the hostname with `hostnamectl`; other `use` strategies are not supported yet |
| `bash.timezone` | 🔀 systemd hosts | `community.general.timezone` | Set the timezone with `timedatectl set-timezone`; `hwclock` not supported yet |
| `bash.reboot` | 🔀 Cross-distro | `ansible.builtin.reboot` (remote part only) | Issues `shutdown -r +N` and returns; **does not wait** for the host. Follow it with `wait_for_connection` |
| `bash.sysctl` | 🔀 Cross-distro | `ansible.posix.sysctl` | Kernel parameters in a sysctl file (default `/etc/sysctl.conf`), `sysctl -w` / `sysctl -p` |
| `bash.tuned` | 🔴 RHEL/Fedora | none — no Ansible equivalent | Activate a tuned profile (`tuned-adm profile`), switch tuned off, or use the recommended profile. Own option set |
| `bash.debconf` | 🟢 Debian/Ubuntu | `ansible.builtin.debconf` | Pre-seed debconf values (`vtype` and `value` required with `question`); passwords are masked in the output |

### Security & Network

| Module | Distro | Replaces | Description |
|--------|--------|----------|-------------|
| `bash.firewalld` | 🔴 RHEL/Fedora | `ansible.posix.firewalld` | Services, ports, protocols, sources, interfaces, rich rules, masquerade, ICMP blocks via `firewall-cmd` (or `firewall-offline-cmd`). `state` is `enabled`/`disabled` |
| `bash.selinux` | 🔴 RHEL/Fedora | `ansible.posix.selinux` | `SELINUX=` and `SELINUXTYPE=` in `/etc/selinux/config` (written with `tee`) and runtime `setenforce`. No booleans (that is `seboolean`) |
| `bash.iptables` | 🔀 Cross-distro | `ansible.builtin.iptables` | Rules with `ctstate`, `comment`, `match`, multiport, ipv4/ipv6, `jump`, NAT options; chain `policy` and `flush`. Idempotent through `iptables -C` |

### Utilities

| Module | Distro | Replaces | Description |
|--------|--------|----------|-------------|
| `bash.known_hosts` | 🔀 Cross-distro | `ansible.builtin.known_hosts` | Add, replace and remove entries with `ssh-keygen` (`hash_host` produces valid hashed entries). Needs `ssh-keygen` |
| `bash.get_url` | 🔀 Cross-distro | `ansible.builtin.get_url` | Download with `curl` into a temp file next to `dest`, verify `checksum`, then `mv` into place (atomic); `mode`, `force`, `tmp_dest` |
| `bash.lineinfile` | 🔀 Cross-distro | `ansible.builtin.lineinfile` | Ensure a line is present/absent; `regexp` (POSIX ERE via `awk`) or `search_string`; `create`, `firstmatch` |

## Coverage

The modules implement a subset of the options of the Ansible modules they mirror. Across the 24 modules there are 408 options (406 brother options plus the 2 options of `tuned`, which has no brother): **242 supported, 24 partial, 139 not supported yet, 3 not applicable** to a bash module; 266 of the 405 applicable options (66%) can be used. The coverage differs a lot per module (for example `bash.dnf` 30 of 31, `bash.get_url` 8 of 30). The full per-option tables, the deliberate deviations and a roadmap are in [`docs/COVERAGE.md`](docs/COVERAGE.md); the behaviour changes of this release are in [`CHANGELOG.md`](CHANGELOG.md).

## Privilege Escalation

Modules handle `sudo` internally, so no `become:` is needed in your playbooks. Every escalated command is run as `sudo -n` (non-interactive: it fails instead of asking for a password). Read-only queries run without sudo where possible (for example `rpm -q`, `getent`, `systemctl is-active`, `sysctl -n`); some modules retry a refused query with sudo, and `bash.subscription_manager` runs every call through sudo.

Every module supports the `use_sudo` parameter (`yes`/`no` are accepted as `true`/`false`):

| Value | Behavior |
|-------|----------|
| `auto` (default) | Uses `sudo -n` when the user is not root, no sudo when root. `bash.get_url` only escalates when the user cannot write the destination or the staging directory; `bash.known_hosts` only when the directory of the file is not writable |
| `true` | Always uses `sudo -n` |
| `false` | Never uses sudo |

**About sudoers rules.** Package managers (`apt`, `dnf`, `yum`, `dpkg`), file writes (`tee`, `mv`, `install`, `cp`) and wildcard `systemctl` / `usermod` rules are effectively root-equivalent: whoever may run them can become root. A narrow sudoers file therefore protects against *mistakes*, not against a malicious user of that account. Each module's doc has a "Sudo"/"Sudoers" section that lists the exact commands it runs through `sudo -n` and a sudoers line that covers them; use those as a starting point and treat them as a privileged grant.

## Playbook Test Suite

There is **one self-reverting test playbook per module** in [`playbooks/`](playbooks/) (24 files, `test_<module>.yml`). Each plays through a module's arguments, asserts idempotency, checks the rejections of invalid and not-supported-yet options, and **reverts its own changes** (created users/groups/files are removed; hostname, timezone, SELinux, tuned and sysctl are restored). `test_reboot.yml` is gated: it never reboots unless you confirm.

Full index and how to run them are in [`playbooks/README.md`](playbooks/README.md). Example, from a checkout on a Linux controller:

```bash
ansible-playbook -i inventory playbooks/test_dnf.yml --module-path library --limit redhat
```

## How Arguments Are Passed

ansible-core runs non-Python modules as `<module> <args_file>`. The args file holds `key=value` pairs, with each value quoted by Python's `shlex.quote()`. A shared block at the top of every module (the *args bridge*, identical in all 24 files) parses it like a POSIX shell, so values with spaces, quotes or regex characters arrive intact. It also:

| Ansible sends | Module receives |
|---------------|-----------------|
| `line='a b c'` | `line=a b c` |
| `True` / `False` (YAML booleans) | `true` / `false` |
| `['nginx', 'curl']` (YAML list) | `nginx,curl` |
| `None` (null option) | option omitted, so the module default applies |
| `_ansible_check_mode=True` | `ANSIBLE_CHECK_MODE=true` |

Modules can still be run by hand with plain arguments, e.g. `bash library/bash.group.sh name=deploy state=present`.

## Check Mode

All modules support check mode: they run their read-only queries, skip every command that would modify the host, and return `changed: true` when a change would be made. Most modules predict the result from the current state. These cases **assume a change** because the outcome cannot be known without acting:

- `bash.reboot` always reports `changed: true`.
- `bash.get_url` reports `changed: true` when `dest` is missing, `force: true` is set or the existing file does not match `checksum`; it does not contact the server, so a download that would have produced identical content is still reported as a change.
- `bash.dnf` / `bash.yum` report `changed: true` for `.rpm` file or URL specs, and for `@group` with `state: latest`. On legacy `yum`, `autoremove` is never predicted.
- `bash.apt` with only `update_cache` reports `changed: true` (as the brother does); `bash.systemd` reports `daemon_reload`, `restarted` and `reloaded` as changed, as the brother does (also outside check mode).
- `bash.deb822_repository` still downloads a URL `signed_by` key in check mode to compare it.

## Module Output

All 24 modules print one JSON object on stdout and exit non-zero when `failed` is true. The common shape:

```json
{
  "changed": true,
  "failed": false,
  "msg": "Operation completed successfully",
  "rc": 0,
  "invocation": { "module_args": { } }
}
```

`changed`, `failed`, `msg` and `invocation.module_args` are present in all 24 modules. `rc` is present in all except `bash.get_url`, `bash.hostname`, `bash.known_hosts`, `bash.lineinfile`, `bash.sysctl` and `bash.yum_repository`. Most modules add keys such as `results`, `stdout`/`stderr` or module-specific values; they are listed in each module doc under "Return values". Modules that handle secrets mask them in the output (`password` / `activationkey` in `bash.subscription_manager`, passwords in `bash.debconf` and `bash.yum_repository`, credentials in a `bash.get_url` URL, an inline `signed_by` key in `bash.deb822_repository`); see the module docs.

## Documentation

| Module | Doc | Module | Doc |
|--------|-----|--------|-----|
| `bash.dnf` | [`docs/bash.dnf.md`](docs/bash.dnf.md) | `bash.apt` | [`docs/bash.apt.md`](docs/bash.apt.md) |
| `bash.yum` | [`docs/bash.yum.md`](docs/bash.yum.md) | | |
| `bash.dpkg` | [`docs/bash.dpkg.md`](docs/bash.dpkg.md) | `bash.deb822_repository` | [`docs/bash.deb822_repository.md`](docs/bash.deb822_repository.md) |
| `bash.rpm_key` | [`docs/bash.rpm_key.md`](docs/bash.rpm_key.md) | `bash.yum_repository` | [`docs/bash.yum_repository.md`](docs/bash.yum_repository.md) |
| `bash.subscription_manager` | [`docs/bash.subscription_manager.md`](docs/bash.subscription_manager.md) | `bash.systemd` | [`docs/bash.systemd.md`](docs/bash.systemd.md) |
| `bash.service` | [`docs/bash.service.md`](docs/bash.service.md) | `bash.group` | [`docs/bash.group.md`](docs/bash.group.md) |
| `bash.user` | [`docs/bash.user.md`](docs/bash.user.md) | `bash.hostname` | [`docs/bash.hostname.md`](docs/bash.hostname.md) |
| `bash.timezone` | [`docs/bash.timezone.md`](docs/bash.timezone.md) | `bash.reboot` | [`docs/bash.reboot.md`](docs/bash.reboot.md) |
| `bash.sysctl` | [`docs/bash.sysctl.md`](docs/bash.sysctl.md) | `bash.tuned` | [`docs/bash.tuned.md`](docs/bash.tuned.md) |
| `bash.debconf` | [`docs/bash.debconf.md`](docs/bash.debconf.md) | `bash.firewalld` | [`docs/bash.firewalld.md`](docs/bash.firewalld.md) |
| `bash.selinux` | [`docs/bash.selinux.md`](docs/bash.selinux.md) | `bash.iptables` | [`docs/bash.iptables.md`](docs/bash.iptables.md) |
| `bash.known_hosts` | [`docs/bash.known_hosts.md`](docs/bash.known_hosts.md) | `bash.get_url` | [`docs/bash.get_url.md`](docs/bash.get_url.md) |
| `bash.lineinfile` | [`docs/bash.lineinfile.md`](docs/bash.lineinfile.md) | | |

Also: [`docs/COVERAGE.md`](docs/COVERAGE.md) (option coverage), [`CHANGELOG.md`](CHANGELOG.md) (breaking changes), [`library/README.md`](library/README.md) (conventions for writing a module), [`playbooks/README.md`](playbooks/README.md) (test suite).

## Verification

The modules and their test playbooks (24; `test_reboot.yml` is gated) were run on:

| Host | OS | Run as |
|------|----|--------|
| AlmaLinux 9.9 | EL9 | root, and a non-root user with passwordless sudo |
| AlmaLinux 10.3 | EL10 | root, and a non-root user with passwordless sudo |
| Debian 12 | Debian | root, and a non-root user with passwordless sudo |
| Ubuntu 22.04 and 24.04 | Ubuntu | root, and a non-root user with passwordless sudo |

**Not tested:** RHEL, Rocky and CentOS 7 (legacy `yum`, bash 4.2) — the `bash.yum` paths for old yum are only exercised with stubbed commands; Fedora / dnf5 (only stubbed `dnf5`); non-systemd hosts; `bash.subscription_manager` registration (needs RHSM credentials; the playbook only covers the no-op paths); the real reboot in `test_reboot.yml` is opt-in.

Test playbooks skip gracefully on hosts that lack the relevant tooling (for example `systemctl`, `iptables`, `firewall-cmd`, `tuned-adm`) and leave no artifacts, except the harmless iptables residue noted in [`playbooks/README.md`](playbooks/README.md).

### Tested on

All 24 test playbooks (`playbooks/test_*.yml`) were run end-to-end against real VMs: AlmaLinux 9, AlmaLinux 10, Debian 12, Ubuntu 22.04 and Ubuntu 24.04, and the 20 RedHat-family playbooks against Fedora 45. Each distro had two passes: as root, and as a non-root user with passwordless sudo (modules escalate via `sudo -n`).

| Item | Result |
|------|--------|
| Playbook-host runs | 176, 0 failures (all applicable distros, both passes) |
| Controller | ansible-core 2.22 |
| Leftovers | none; hosts were compared before and after. The only residue is an empty iptables `filter` table, which `iptables-save` shows once the table is loaded |
| `test_reboot.yml` | default non-rebooting mode only |
| Fedora 45 | the 20 RedHat-family playbooks, both passes: 40 runs, 0 failures (dnf5 5.4.6, rpm 6.1, systemd 262, sudo 1.9.17, SELinux enforcing). The final form of the result channel (subshell + result file) and the `-` spec check were verified on a Fedora 45 VM, as root and as non-root with `become`: 20 applicable playbooks per pass, all `failed=0`, no junk-after-JSON warnings from `bash.*` modules and no leftover temp files |

The module logic also has local fake-binary harnesses for the stubbed-command paths.

## License

This project is licensed under the **GNU General Public License v3.0 (GPLv3)** — see the [`LICENSE`](LICENSE) file for the full text.

Copyright (C) 2026 — ansible-bash-modules contributors.

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. This program is distributed WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the LICENSE file for details.
