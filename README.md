# Ansible Bash Modules

24 Ansible modules written in pure Bash, for minimal hosts where the Python-based builtins cannot run.

24 modules · 66% of original options usable · tested on 6 distros, as root and via sudo

[![License: GPL v3](https://img.shields.io/github/license/RelooM/ansible-builtin-bash)](LICENSE)
![Built with Bash](https://img.shields.io/badge/built%20with-Bash-1f425f)
[![Modules](https://img.shields.io/badge/modules-24%20pure%20Bash-1f425f)](library)
[![Tested on](https://img.shields.io/badge/tested%20on-AlmaLinux%209%2F10%20%C2%B7%20Fedora%2045%20%C2%B7%20Debian%2012%20%C2%B7%20Ubuntu%2022.04%2F24.04-blue)](#tested-on)

## Why

- **No Python needed by the modules.** Bash plus ordinary command-line tools; no `jq` either. (ansible-core's own `gather_facts`, `copy`, `file` and most other builtins still need Python on the target: set `gather_facts: false` on hosts without it.)
- **Sudo is handled internally.** Modules call `sudo -n` themselves, so no `become:` is needed ([details](docs/privilege-escalation.md)).
- **Same options as the original modules.** Each module mirrors the options of the Ansible module it replaces (`ansible.builtin.dnf`, `ansible.posix.sysctl`, ...). Not every option is implemented: see [Coverage](#coverage).
- **Loud on unsupported options.** An option of the original module that is not implemented fails with `<option> is not supported yet (see docs/COVERAGE.md)`; unknown parameters fail with `Unsupported parameter(s): ...`. Unimplemented options are never silently ignored (3 Python-only options are accepted and ignored on purpose, see [COVERAGE](docs/COVERAGE.md)).
- **Check mode** (`--check` / `check_mode: true`) skips every command that would modify the host ([where a change is assumed](docs/how-it-works.md#check-mode)).
- **Not a fit if you need:** non-systemd hosts (`bash.systemd`, `bash.service`, `bash.hostname` and `bash.timezone` are systemd-only), a `reboot` that waits for the host, or full option coverage of `get_url`, `lineinfile` or `user`. Check the Coverage column in the tables below.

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

## Requirements

On the managed host: `bash` (written for 4.2+, only run with 5.x), coreutils, `grep` and `awk`, passwordless `sudo` when the connecting user is not root, and the tool each module drives (`apt`, `dnf`, `systemctl`, `iptables`, ...). The full per-module table (`sed`, `curl`, `gpg`, `ssh-keygen`, checksum tools) is in [docs/how-it-works.md](docs/how-it-works.md#requirements).

## Modules

Every module has a doc page (parameters, return values, the exact commands run through sudo, limitations). Distro column: 🔴 RedHat family (RHEL, Fedora, Alma, Rocky, CentOS), 🟢 Debian family (Debian, Ubuntu), 🔀 any distro (where noted, systemd hosts only).

### Package Management

| Module | Distro | Replaces | Coverage | What it does |
|--------|:------:|----------|:--------:|--------------|
| [`bash.dnf`](docs/bash.dnf.md) | 🔴 | `ansible.builtin.dnf` | 30/31 | Install, remove, latest, groups, security/bugfix filters, autoremove, download-only, repo enable/disable; auto-detects dnf5 / dnf4 |
| [`bash.yum`](docs/bash.yum.md) | 🔴 | `ansible.builtin.yum` (ansible-core ≤ 2.16; current ansible-core redirects `yum` to `dnf`) | 27/28 | Same engine as `bash.dnf` with the 2.16 `yum` option set; picks `dnf5`, then `dnf`, then legacy `yum` (EL7 untested) |
| [`bash.apt`](docs/bash.apt.md) | 🟢 | `ansible.builtin.apt` | 18/24 | Install, remove, purge, latest, upgrade, local `.deb`, autoremove, `update_cache`; check mode simulates with `apt -s` |
| [`bash.dpkg`](docs/bash.dpkg.md) | 🟢 | `ansible.builtin.dpkg_selections` **only** | 2/2 | Package selections (`install`/`hold`/`deinstall`/`purge`); installing a `.deb` is `bash.apt` with `deb:` |
| [`bash.deb822_repository`](docs/bash.deb822_repository.md) | 🟢 | `ansible.builtin.deb822_repository` | 19/24 | Writes `/etc/apt/sources.list.d/<name>.sources`; installs `signed_by` keys into `/etc/apt/keyrings` |
| [`bash.rpm_key`](docs/bash.rpm_key.md) | 🔴 | `ansible.builtin.rpm_key` | 4/4 | Import/remove RPM GPG keys from a URL, file or key ID; fingerprint check (needs `gpg`) |
| [`bash.yum_repository`](docs/bash.yum_repository.md) | 🔴 | `ansible.builtin.yum_repository` | 39/48 | Manage `.repo` files in `/etc/yum.repos.d` or `reposdir` |
| [`bash.subscription_manager`](docs/bash.subscription_manager.md) | 🔴 RHEL | `community.general.redhat_subscription` | 10/26 | Register (activation key or username/password as root) / unregister, attach pools, set release |

### Services

| Module | Distro | Replaces | Coverage | What it does |
|--------|:------:|----------|:--------:|--------------|
| [`bash.systemd`](docs/bash.systemd.md) | 🔀 systemd | `ansible.builtin.systemd_service` | 8/9 | start/stop/restart/reload, enable/disable, mask/unmask, daemon-reload, `force`, `no_block`, `scope: system\|user` |
| [`bash.service`](docs/bash.service.md) | 🔀 systemd | `ansible.builtin.service` (**systemd only**) | 3/8 | `state` and `enabled` through `systemctl`; no sysvinit/OpenRC |

### System

| Module | Distro | Replaces | Coverage | What it does |
|--------|:------:|----------|:--------:|--------------|
| [`bash.group`](docs/bash.group.md) | 🔀 | `ansible.builtin.group` | 6/9 | Create, modify GID, remove groups; `system`, `non_unique`, `force` |
| [`bash.user`](docs/bash.user.md) | 🔀 | `ansible.builtin.user` | 17/40 | Create, modify, remove users: UID, group(s), shell, home, system users, pre-hashed password (`chpasswd -e`) |
| [`bash.hostname`](docs/bash.hostname.md) | 🔀 systemd | `ansible.builtin.hostname` (**systemd only**) | 2/2 | Set the hostname with `hostnamectl`; other `use` strategies not supported yet |
| [`bash.timezone`](docs/bash.timezone.md) | 🔀 systemd | `community.general.timezone` | 1/2 | Set the timezone with `timedatectl set-timezone`; `hwclock` not supported yet |
| [`bash.reboot`](docs/bash.reboot.md) | 🔀 | `ansible.builtin.reboot` (remote part only) | 2/9 | Issues `shutdown -r +N` and returns; **does not wait** for the host (follow with `wait_for_connection`) |
| [`bash.sysctl`](docs/bash.sysctl.md) | 🔀 | `ansible.posix.sysctl` | 7/7 | Kernel parameters in a sysctl file, `sysctl -w` / `sysctl -p` |
| [`bash.tuned`](docs/bash.tuned.md) | 🔴 | none (no Ansible equivalent) | 2/2 | Activate a tuned profile, switch tuned off, or use the recommended profile; own option set |
| [`bash.debconf`](docs/bash.debconf.md) | 🟢 | `ansible.builtin.debconf` | 5/5 | Pre-seed debconf values; passwords are masked in the output |

### Security & Network

| Module | Distro | Replaces | Coverage | What it does |
|--------|:------:|----------|:--------:|--------------|
| [`bash.firewalld`](docs/bash.firewalld.md) | 🔴 | `ansible.posix.firewalld` | 14/18 | Services, ports, protocols, sources, interfaces, rich rules, masquerade, ICMP blocks via `firewall-cmd` |
| [`bash.selinux`](docs/bash.selinux.md) | 🔴 | `ansible.posix.selinux` | 3/4 | `SELINUX=` and `SELINUXTYPE=` in `/etc/selinux/config` and runtime `setenforce`; no booleans |
| [`bash.iptables`](docs/bash.iptables.md) | 🔀 | `ansible.builtin.iptables` | 27/46 | Rules (`ctstate`, `comment`, `match`, multiport, ipv4/ipv6, NAT options), chain `policy` and `flush`; idempotent through `iptables -C` |

### Utilities

| Module | Distro | Replaces | Coverage | What it does |
|--------|:------:|----------|:--------:|--------------|
| [`bash.known_hosts`](docs/bash.known_hosts.md) | 🔀 | `ansible.builtin.known_hosts` | 5/5 | Add, replace and remove entries with `ssh-keygen` (needs `ssh-keygen`) |
| [`bash.get_url`](docs/bash.get_url.md) | 🔀 | `ansible.builtin.get_url` | 8/30 | Download with `curl` into a temp file next to `dest`, verify `checksum`, then `mv` into place (atomic) |
| [`bash.lineinfile`](docs/bash.lineinfile.md) | 🔀 | `ansible.builtin.lineinfile` | 7/22 | Ensure a line is present/absent; `regexp` (POSIX ERE via `awk`) or `search_string` |

## Coverage

The modules implement a subset of the options of the Ansible modules they replace. Across the 24 modules there are 408 options (406 options of the original modules plus the 2 options of `tuned`, which has no original module): **242 supported, 24 partial, 139 not supported yet, 3 not applicable** to a bash module; 266 of the 405 applicable options (66%) can be used. The coverage differs a lot per module (for example `bash.dnf` 30 of 31, `bash.get_url` 8 of 30). Per-option tables, deliberate deviations and a roadmap are in [`docs/COVERAGE.md`](docs/COVERAGE.md).

## Privilege escalation

Modules run escalated commands as `sudo -n` when the user is not root; the `use_sudo` parameter (`auto`, `true`, `false`) overrides this. A sudoers rule for a package manager or file writes is effectively root-equivalent. See [docs/privilege-escalation.md](docs/privilege-escalation.md); each module doc lists the exact sudoers lines it needs.

## Tested on

All applicable test playbooks were run end-to-end against real VMs, in two passes per distro: as root, and as a non-root user with passwordless sudo.

| Distro | root | non-root (sudo) |
|--------|:----:|:---------------:|
| AlmaLinux 9 | ✅ | ✅ |
| AlmaLinux 10 | ✅ | ✅ |
| Debian 12 | ✅ | ✅ |
| Ubuntu 22.04 | ✅ | ✅ |
| Ubuntu 24.04 | ✅ | ✅ |
| Fedora 45 | ✅ (20) | ✅ (20) |

Fedora 45 runs the 20 RedHat-family playbooks (dnf5 5.4.6, rpm 6.1, systemd 262, sudo 1.9.17, SELinux enforcing). Overall: 176 playbook-host runs, 0 failures, with ansible-core 2.22 as controller. Hosts were compared before and after: no leftovers except the harmless empty iptables `filter` table (see [`playbooks/README.md`](playbooks/README.md)). `test_reboot.yml` ran in its default non-rebooting mode only. Test playbooks skip gracefully on hosts that lack the relevant tooling.

**Not tested:** RHEL, Rocky and CentOS 7 (legacy `yum`, bash 4.2; the old-yum paths of `bash.yum` only ran with stubbed commands), non-systemd hosts, `bash.subscription_manager` registration (needs RHSM credentials; the playbook covers the no-op paths only), and the real reboot in `test_reboot.yml` (opt-in).

## Learn more

- [How it works](docs/how-it-works.md): requirements, argument passing, check mode, module output
- [Privilege escalation](docs/privilege-escalation.md): `use_sudo`, sudoers rules
- [Option coverage](docs/COVERAGE.md): per-option status for every module
- [Test suite](playbooks/README.md): one self-reverting playbook per module
- [Writing a module](library/README.md): conventions for `library/`
- [Changelog](CHANGELOG.md)

## License

GPLv3, see [`LICENSE`](LICENSE). Copyright (C) 2026 ansible-bash-modules contributors. Distributed WITHOUT ANY WARRANTY.
