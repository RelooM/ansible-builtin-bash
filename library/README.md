# Module Library

Each file in this directory is an executable Ansible module written in Bash — no Python, no `jq`, no external dependencies.

## All Modules

| Module | File | Lines | Distro | Replaces | Description |
|--------|------|------:|--------|----------|-------------|
| `bash.dnf` | `bash.dnf.sh` | 1161 | 🔴 RHEL | `ansible.builtin.dnf` | Package management — install, remove, update, repos, groups, security/bugfix filters, autoremove, download-only, dnf4/dnf5 auto-detection |
| `bash.yum` | `bash.yum.sh` | 1205 | 🔴 RHEL | `ansible.builtin.yum` | Install, remove, update, repos, groups, excludes, gpg, cache, autoremove. Auto-detects `yum` (EL7) vs `dnf`; dnf-only flags skipped on legacy yum |
| `bash.apt` | `bash.apt.sh` | 871 | 🟢 Debian | `ansible.builtin.apt` | Package management — install, remove, upgrade, dist-upgrade, local `.deb`, autoremove, purge, cache, lock timeout |
| `bash.dpkg` | `bash.dpkg.sh` | 633 | 🟢 Debian | `ansible.builtin.dpkg_selections` | Package selection state (`hold`/`install`/`deinstall`/`purge`) and `.deb` file install/remove |
| `bash.deb822_repository` | `bash.deb822_repository.sh` | 977 | 🟢 Debian | `ansible.builtin.deb822_repository` | Manage deb822 `.sources` files in `/etc/apt/sources.list.d/` |
| `bash.debconf` | `bash.debconf.sh` | 310 | 🟢 Debian | `ansible.builtin.debconf` | Pre-seed debconf database for non-interactive package install |
| `bash.systemd` | `bash.systemd.sh` | 677 | 🔀 Cross | `ansible.builtin.systemd_service` | systemd unit lifecycle — start, stop, restart, reload, enable, disable, daemon-reload, mask/unmask |
| `bash.service` | `bash.service.sh` | 364 | 🔀 Cross | `ansible.builtin.service` | Service wrapper — delegates to `systemctl` (systemd) or `service` (sysvinit) |
| `bash.user` | `bash.user.sh` | 851 | 🔀 Cross | `ansible.builtin.user` | User management — create, modify, remove, UID, groups, shell, home, password |
| `bash.group` | `bash.group.sh` | 633 | 🔀 Cross | `ansible.builtin.group` | Group management — create, modify, remove, GID, system groups |
| `bash.hostname` | `bash.hostname.sh` | 218 | 🔀 Cross | `ansible.builtin.hostname` | Set hostname via `hostnamectl` |
| `bash.timezone` | `bash.timezone.sh` | 258 | 🔀 Cross | `ansible.builtin.timezone` | Set timezone via `timedatectl set-timezone` |
| `bash.reboot` | `bash.reboot.sh` | 241 | 🔀 Cross | `ansible.builtin.reboot` | Reboot system via `shutdown -r` |
| `bash.sysctl` | `bash.sysctl.sh` | 260 | 🔀 Cross | `ansible.builtin.sysctl` | Kernel parameters — runtime and persistent config |
| `bash.known_hosts` | `bash.known_hosts.sh` | 232 | 🔀 Cross | `ansible.builtin.known_hosts` | SSH host keys in `known_hosts` files |
| `bash.get_url` | `bash.get_url.sh` | 254 | 🔀 Cross | `ansible.builtin.get_url` | Download URL with checksum, atomic move, mode setting |
| `bash.lineinfile` | `bash.lineinfile.sh` | 344 | 🔀 Cross | `ansible.builtin.lineinfile` | Ensure a line is present/absent in a file |
| `bash.firewalld` | `bash.firewalld.sh` | 543 | 🔴 RHEL | `ansible.posix.firewalld` | Firewall management via `firewall-cmd` |
| `bash.selinux` | `bash.selinux.sh` | 327 | 🔴 RHEL | `ansible.posix.selinux` | SELinux mode, policy, booleans |
| `bash.iptables` | `bash.iptables.sh` | 616 | 🔀 Cross | `ansible.builtin.iptables` | iptables rule management — tables, chains, rules, ipv4/ipv6 |
| `bash.rpm_key` | `bash.rpm_key.sh` | 416 | 🔴 RHEL | `ansible.builtin.rpm_key` | RPM GPG key import/remove |
| `bash.yum_repository` | `bash.yum_repository.sh` | 301 | 🔴 RHEL | `ansible.builtin.yum_repository` | Manage `.repo` files in `/etc/yum.repos.d/` |
| `bash.subscription_manager` | `bash.subscription_manager.sh` | 474 | 🔴 RHEL | `community.general.redhat_subscription` | RHSM registration, pools, repos |
| `bash.tuned` | `bash.tuned.sh` | 314 | 🔴 RHEL | `community.general.tuned` | Performance profile management via `tuned-adm` |
| `sample_bash` | `sample_bash.sh` | 33 | — | — | Working example demonstrating the module contract |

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

## Module Template

```bash
#!/usr/bin/env bash
# ansible-module: <module_name>
# description: <one-line description>
# options:
#   param_name:
#     description: <what this param does>
#     required: true/false
#     type: str/bool/int

set -euo pipefail

# ---- Parse arguments ----
for arg in "$@"; do
  case "${arg}" in *=*)
    key="${arg%%=*}"; val="${arg#*=}"
    eval "$key=\"$val\""
  ;; esac
done

# ---- Main logic ----
echo '{"changed": false, "msg": "Module stub — replace with real logic"}'
```

## Input Validation

Every `bash.*` module validates its arguments right after parsing, in a block
marked `# ---- Validate input (before any host access) ----`, before any sudo,
package manager or file access. A bad value fails fast with
`{"failed": true, "msg": "..."}` and exit code 1; unknown parameters are rejected
(`Unsupported parameter(s): k1, k2`). Messages follow one grammar:
`<p> is required`, `<p> must be one of: a, b; got 'x'`,
`<p> must be a boolean (true/false/yes/no); got 'x'`,
`<p> must be a non-negative integer; got 'x'`, `<a> requires <b>`,
`<a> and <b> are mutually exclusive`, `one of a, b is required`. Each module's doc
in `../docs/` has an "Input validation" section, and each test playbook has a `NEG`
block that asserts the rejections.

## Args Bridge and Check Mode

Every module starts with the same *args bridge* block (between
`# ---- Ansible-native args bridge ----` and `# ---- end args bridge ----`). Keep it
identical across modules. It turns the args file ansible-core passes into
`key=value` arguments in `$@`, and it also does the following:

- Python `True`/`False` become `true`/`false`.
- Python lists (`['a', 'b']`) become `a,b`.
- `None` options are dropped.
- `ANSIBLE_CHECK_MODE` is set to `true` or `false`.
- The final arguments are copied into the `ANSIBLE_ARGS` array.

In check mode a module must not modify the host. Gate every mutating command on
`[ "${ANSIBLE_CHECK_MODE:-false}" = true ]`, usually inside the module's
`run_cmd`-style helper, and still report `changed: true` when a change would happen.

## Output Convention

- **Always** output a single JSON object on stdout.
- **Always** set `"changed"` to `true` or `false`, and `"failed"` to `true` or `false`.
- On failure, exit non-zero. On success, exit zero.
- Include `"invocation": {"module_args": {...}}` with the original arguments.
- Include `"results": [...]` with per-item outcome messages where applicable.
