# bash.service

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.service` |
| **Distros** | 🔀 systemd hosts |
| **Option coverage** | 3 of 8 options (38%) ([details](COVERAGE.md#bashservice)) |
| **Needs** | `bash`, coreutils, `systemctl` |
| **Test playbook** | [`playbooks/test_service.yml`](../playbooks/test_service.yml) |

Manages a systemd unit's runtime state and boot enablement, callable as **`bash.service:`**. Original module: `ansible.builtin.service`.

**systemd only.** There is no sysvinit/OpenRC/BSD path (earlier docs claimed a `service` fallback; the code never had one). For systemd-specific options (`masked`, `daemon_reload`, `scope`, ...) use `bash.systemd`.

## Parameters

Status: ✅ implemented, ⏳ not supported yet (module fails with `<option> is not supported yet (see docs/COVERAGE.md)`).

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `name` | str | — (required) | ✅ no whitespace |
| `state` | str | — | ✅ `started`, `stopped`, `restarted`, `reloaded` |
| `enabled` | bool | — | ✅ `systemctl enable`/`disable` |
| `arguments` (alias `args`) | str | `''` | ⏳ |
| `pattern` | str | — | ⏳ |
| `runlevel` | str | `default` | ⏳ |
| `sleep` | int | — | ⏳ |
| `use` | str | `auto` | ⏳ (always systemd) |
| `use_sudo` | str | `auto` | module-specific: `auto` (sudo only when not root), `true`, `false` |

Removed (not in the original module): `daemon_reload` (use `bash.systemd`), and the `start/stop/restart/reload` state values. The old `ARGS_JSON` environment-variable argument path is gone; arguments come only from Ansible.

At least one of `state`, `enabled` is required.

Semantics: `started`/`stopped` act only when needed; `restarted` always restarts; `reloaded` always runs plain `systemctl reload`; both start the unit when it is not running. `enabled` is a no-op for `static`, `indirect`, `alias`, `generated` units (they cannot be enabled/disabled; nothing is re-enabled on every run).

## Examples

```yaml
- bash.service: { name: nginx, state: started, enabled: true }
- bash.service: { name: nginx, state: reloaded }
- bash.service: { name: cups, state: stopped, enabled: false }
```

## Return values

Real output (systemctl stubbed, unit inactive and disabled):

```json
{"changed": true,"failed": false,"msg": "Service nginx state updated","rc": 0,"state_changed": true,"enabled_changed": true,"invocation": {"module_args": {"name": "nginx","state": "started","enabled": true,"use_sudo": "auto"}}}
```

On a failing systemctl call: `failed: true`, `rc` = systemctl's exit code, `msg` includes its output.

## Sudo

Queries (`systemctl is-active`, `systemctl is-enabled`) run **without** sudo. Changes run as `sudo -n systemctl <start|stop|restart|reload|enable|disable> <unit>`.

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/systemctl start nginx, /usr/bin/systemctl stop nginx, /usr/bin/systemctl restart nginx, /usr/bin/systemctl reload nginx, /usr/bin/systemctl enable nginx, /usr/bin/systemctl disable nginx
```

WARNING: `systemctl *` is root-equivalent (arbitrary units can run arbitrary commands as root). List explicit unit names.

## Limitations

systemd only; no `pattern`/`arguments`/`runlevel`/`sleep`/`use`; `masked` is not available (use `bash.systemd`).
