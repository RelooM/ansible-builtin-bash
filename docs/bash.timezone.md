# bash.timezone

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `community.general.timezone` |
| **Distros** | 🔀 systemd hosts |
| **Option coverage** | 1 of 2 options (50%) ([details](COVERAGE.md#bashtimezone)) |
| **Needs** | `bash`, coreutils, `timedatectl` |
| **Test playbook** | [`playbooks/test_timezone.yml`](../playbooks/test_timezone.yml) |

Sets the system timezone with `timedatectl` (systemd hosts), callable as **`bash.timezone:`**. Original module: `community.general.timezone`.

## Parameters

Status: ✅ implemented, ⏳ not supported yet (module fails with `<option> is not supported yet (see docs/COVERAGE.md)`).

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `name` | str | — | ✅ required here (original: `name` or `hwclock`). Letters, digits, `_ + . / -`, no `..` |
| `hwclock` (alias `rtc`) | str | — | ⏳ |
| `use_sudo` | str | `auto` | module-specific: `auto` (sudo only when not root), `true`, `false` |

The earlier invented alias `timezone:` was removed (it is not an option of the original module); use `name:`.

## Examples

```yaml
- bash.timezone:
    name: Europe/Berlin
```

The name is passed to `timedatectl set-timezone`, which rejects names missing from the tz database (the module then fails with timedatectl's message).

## Return values

Real output (timedatectl stubbed, current zone UTC):

```json
{"changed": true,"failed": false,"msg": "Set timezone to 'Europe/Berlin'","rc": 0,"invocation": {"module_args": {"name": "Europe/Berlin","use_sudo": "auto"}}}
```

Already set: `changed: false`, `msg: "Timezone already set to '<name>'"`. Check mode reports the change without applying it.

## Sudo

The current zone is read with `timedatectl show --property=Timezone --value` **without** sudo. Only the change uses `sudo -n timedatectl set-timezone <name>`.

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/timedatectl set-timezone *
```

`set-timezone *` can only change the timezone (and fails for unknown zones); it is not root-equivalent.

## Limitations

- Needs `timedatectl` (systemd); no `/etc/localtime` symlink fallback.
- `hwclock` is not supported.
