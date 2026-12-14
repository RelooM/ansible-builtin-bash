# bash.selinux

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.posix.selinux` |
| **Distros** | 🔴 RHEL/Fedora |
| **Option coverage** | 3 of 4 options (75%) ([details](COVERAGE.md#bashselinux)) |
| **Needs** | `bash`, coreutils, `getenforce`, `setenforce`, `tee` |
| **Test playbook** | [`playbooks/test_selinux.yml`](../playbooks/test_selinux.yml) |

Sets the SELinux mode and policy in the config file and the runtime mode, callable as **`bash.selinux:`**. Original module: `ansible.posix.selinux`.

## Parameters

Status: ✅ implemented, ⏳ not supported yet (module fails with `<option> is not supported yet (see docs/COVERAGE.md)`).

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `state` | str | — (required) | ✅ `enforcing`, `permissive`, `disabled` |
| `policy` | str | — | ✅ **required unless `state: disabled`** (no more implicit `targeted`). `SELINUXTYPE=` is only touched when `policy` is given |
| `configfile` (aliases `conf`, `file`) | path | `/etc/selinux/config` | ✅ absolute path |
| `update_kernel_param` | bool | `false` | ⏳ |
| `use_sudo` | str | `auto` | module-specific: `auto` (sudo only when not root), `true`, `false` |

Removed (not in the original module, it belongs to `seboolean`): `booleans`.

## Behaviour

- Config file: `SELINUX=` (and `SELINUXTYPE=` when `policy` is set) are replaced; a **missing line is appended** (earlier versions reported `changed` on every run in that case).
- Runtime (`getenforce` without sudo): `enforcing`/`permissive` are applied with `setenforce 1|0`. Runtime cannot become `disabled` and a disabled system needs a reboot to be enabled; the module reports this in `results` and only updates the file.
- Check mode changes nothing.

## Examples

```yaml
- bash.selinux:
    state: enforcing
    policy: targeted
- bash.selinux:
    state: disabled        # policy not needed
```

## Return values

Real output (getenforce/setenforce stubbed, scratch config file):

```json
{"changed": true,"failed": false,"msg": "SELinux state updated successfully","rc": 0,"results": ["Updated /etc/selinux/config: SELINUX=enforcing, SELINUXTYPE=targeted", "Set runtime SELinux state to enforcing"],"invocation": {"module_args": {"state": "enforcing","policy": "targeted","configfile": "/etc/selinux/config","use_sudo": "auto"}}}
```

## Sudo

The config file is rewritten with `sudo -n tee <configfile>` (new content on stdin; no `sed -i` any more), the runtime mode with `sudo -n setenforce 0|1`. `getenforce` and reading the config need no sudo.

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/tee /etc/selinux/config, /usr/sbin/setenforce 0, /usr/sbin/setenforce 1
```

WARNING: `tee /etc/selinux/config` lets the holder weaken SELinux (disable it at next boot); that is the purpose of the module. Keep the path fixed: with a custom `configfile` the sudoers path must match exactly, and a wildcard `tee *` would be root-equivalent.

## Limitations

- No `update_kernel_param` (no grubby changes).
- Does not relabel the filesystem when enabling SELinux after a disabled period.
