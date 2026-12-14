# bash.systemd

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.systemd_service` |
| **Distros** | 🔀 systemd hosts |
| **Option coverage** | 8 of 9 options (89%) ([details](COVERAGE.md#bashsystemd)) |
| **Needs** | `bash`, coreutils, `systemctl` |
| **Test playbook** | [`playbooks/test_systemd.yml`](../playbooks/test_systemd.yml) |

Manages systemd units via `systemctl`, callable as **`bash.systemd:`**. Original module: `ansible.builtin.systemd_service`. Privilege escalation is internal (`sudo -n`), no `become` needed.

## Parameters

Status: ✅ implemented, ⚠ partial, ⏳ not supported yet (module fails with `<option> is not supported yet (see docs/COVERAGE.md)`).

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `name` (aliases `service`, `unit`) | str | — | ✅ no whitespace; required unless only `daemon_reload` is given |
| `state` | str | — | ✅ `started`, `stopped`, `restarted`, `reloaded` |
| `enabled` | bool | — | ✅ `systemctl enable`/`disable` (exit 0 of `is-enabled` counts as enabled) |
| `masked` | bool | — | ✅ `systemctl mask`/`unmask` |
| `daemon_reload` (alias `daemon-reload`) | bool | `false` | ✅ runs first, always reports `changed` |
| `daemon_reexec` (alias `daemon-reexec`) | bool | `false` | ⏳ |
| `force` | bool | — | ✅ `--force` on every systemctl call (overwrites symlinks on enable/mask) |
| `no_block` | bool | `false` | ✅ `--no-block` |
| `scope` | str | `system` | ⚠ `system`, `user`; `global` ⏳ (`scope=global is not supported yet ...`) |
| `use_sudo` | str | `auto` | module-specific: `auto` (sudo only when not root), `true`, `false` |

`state: enabled/disabled/masked/unmasked` (never real Ansible values) were removed; use `enabled:` / `masked:`.
At least one of `state`, `enabled`, `masked`, `daemon_reload` is required.

Semantics (same as the original module): `started` starts only if inactive; `stopped` stops only if active; `restarted` always restarts, `reloaded` always reloads (plain `systemctl reload`) — both **start** the unit if it is not running. Order: daemon-reload, masked, enabled, state.

## Examples

```yaml
- bash.systemd: { name: nginx, state: started, enabled: true }
- bash.systemd: { name: nginx, state: reloaded }
- bash.systemd: { name: rsh-server, masked: true }
- bash.systemd: { daemon_reload: true }
- bash.systemd: { name: my-app, state: started, scope: user }   # never uses sudo
```

## Return values

Real output (systemctl stubbed, unit inactive and disabled):

```json
{"changed": true,"failed": false,"msg": "Unit nginx state changed successfully","rc": 0,"results": ["enable nginx: exit=0", "enabled unit", "start nginx: exit=0", "started unit"],"invocation": {"module_args": {"name": "nginx", "state": "started", "enabled": true, "daemon_reload": false, "scope": "system", "no_block": false, "force": false, "use_sudo": "auto"}}}
```

`rc` is always 0 (the module's own); systemctl exit codes appear in `results`. On failure `stderr`/`stdout` carry systemctl output and exit status is 1.

## Sudo

- Read-only queries (`is-active`, `is-enabled`) run **without** sudo.
- Mutating calls run as `sudo -n systemctl [--no-block] [--force] <start|stop|restart|reload|enable|disable|mask|unmask> <unit>` and `sudo -n systemctl daemon-reload`.
- `scope: user` never uses sudo (the user manager belongs to the calling user; it needs a user session / `XDG_RUNTIME_DIR`).

```sudo
# per unit; options such as --force/--no-block come before the subcommand
deploy ALL=(root) NOPASSWD: /usr/bin/systemctl start nginx, /usr/bin/systemctl stop nginx, /usr/bin/systemctl restart nginx, /usr/bin/systemctl reload nginx, /usr/bin/systemctl enable nginx, /usr/bin/systemctl disable nginx
# add "/usr/bin/systemctl daemon-reload" if daemon_reload is used
```

WARNING: `systemctl *` (or `start *`, `enable *` on any unit) is root-equivalent: a user who may start/enable arbitrary units can run arbitrary commands as root (e.g. via a unit file they control). Keep unit names explicit. With `no_block`/`force` the argv gets `--no-block`/`--force` before the subcommand, so those need their own sudoers lines.

## Limitations

- `daemon_reexec` and `scope: global` are not supported yet.
- `daemon_reload` always reports changed.
- Units in `static`/`indirect` state count as enabled; `enabled: false` on them runs `disable` each time.
