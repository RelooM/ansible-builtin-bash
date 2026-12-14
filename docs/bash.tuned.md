# bash.tuned

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | none (no Ansible equivalent) |
| **Distros** | 🔴 RHEL/Fedora |
| **Option coverage** | 2 of 2 options (own spec) ([details](COVERAGE.md#bashtuned)) |
| **Needs** | `bash`, coreutils, `tuned-adm` |
| **Test playbook** | [`playbooks/test_tuned.yml`](../playbooks/test_tuned.yml) |

Manages [tuned](https://tuned-project.org/) profiles through `tuned-adm`, callable as **`bash.tuned:`**.

**There is no Ansible equivalent module** (no builtin, `community.general` or `ansible.posix` module; tuned is only managed by the `fedora.linux_system_roles.tuned` role). `bash.tuned` therefore follows **its own spec**; no parity table with an original module applies.

## Parameters

| Parameter | Type | Default | Description |
|---|---|---|---|
| `name` (alias `profile`) | str | — | Profile name (letters, digits, `_ . -`). Required when `state=present` |
| `state` | str | `present` | `present` activates `name`; `absent` runs `tuned-adm off` (only when a profile is active); `recommended` activates the output of `tuned-adm recommend` |
| `use_sudo` | str | `auto` | `auto` (sudo only when not root), `true`, `false` |

## Behaviour

- Active profile: `tuned-adm active` (no sudo). Only the line `Current active profile: <name>` counts; `No current active profile.` (tuned off) means "none", so `state: absent` is idempotent (earlier versions ran `tuned-adm off` every time).
- Changes: `sudo -n tuned-adm profile <name>` / `sudo -n tuned-adm off`.
- Check mode reports the change without applying it.

## Examples

```yaml
- bash.tuned: { name: throughput-performance }
- bash.tuned: { state: recommended }
- bash.tuned: { state: absent }
```

## Return values

Real output (tuned-adm stubbed, tuned off):

```json
{"changed": true,"failed": false,"msg": "Set active profile to 'balanced'","rc": 0,"invocation": {"module_args": {"name": "balanced","state": "present","use_sudo": "auto"}}}
```

```json
{"changed": false,"failed": false,"msg": "tuned already off (no active profile)","rc": 0,"invocation": {"module_args": {"name": "","state": "absent","use_sudo": "auto"}}}
```

## Sudo

```sudo
deploy ALL=(root) NOPASSWD: /usr/sbin/tuned-adm profile *, /usr/sbin/tuned-adm off
```

`tuned-adm profile *` can load any profile, including user-supplied ones in `/etc/tuned`, whose scripts run as root. That is only a risk if the same user can write there; otherwise it cannot escalate privileges.

## Limitations

- Needs `tuned-adm` (the module fails with a message when missing).
- Profile existence is not checked up front; `tuned-adm` reports unknown profiles as a failure.
