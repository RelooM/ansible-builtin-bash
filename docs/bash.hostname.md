# bash.hostname

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.hostname` |
| **Distros** | 🔀 systemd hosts |
| **Option coverage** | 2 of 2 options (100%) ([details](COVERAGE.md#bashhostname)) |
| **Needs** | `bash`, coreutils, `hostnamectl` |
| **Test playbook** | [`playbooks/test_hostname.yml`](../playbooks/test_hostname.yml) |

Sets the system hostname (live and persistent), callable as **`bash.hostname:`**. Original module: `ansible.builtin.hostname`.

## Parameters

Status: ✅ implemented, ⚠ partial, ⏳ not supported yet (module fails with `<option>... is not supported yet (see docs/COVERAGE.md)`).

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `name` | str | — (required) | ✅ RFC 1123 hostname (labels ≤ 63 chars, ≤ 253 total) |
| `use` | str | auto-detected | ⚠ only `systemd` is implemented (`hostnamectl`). `alpine`, `debian`, `freebsd`, `generic`, `macos`, `macosx`, `darwin`, `openbsd`, `openrc`, `redhat`, `sles`, `solaris` → `use=<value> is not supported yet`. The earlier invented values `static`, `transient`, `pretty`, `both` are removed |
| `use_sudo` | str | `auto` | module-specific: `auto` (sudo only when not root), `true`, `false` |

## Behaviour

- Current name: `hostnamectl --static` (no sudo), else `hostname`, else `/etc/hostname`. Equal to `name` → `changed: false`.
- With `hostnamectl` installed: only `sudo -n hostnamectl set-hostname <name>` (it updates `/etc/hostname` itself). If it fails, the module fails with its error; there is **no** silent fallback.
- Only when `hostnamectl` is **not installed**: `sudo -n hostname <name>` and `/etc/hostname` written with `sudo -n tee /etc/hostname`.
- The old `ARGS_JSON` environment-variable invocation no longer exists; use normal `bash.hostname:` tasks.

## Examples

```yaml
- bash.hostname:
    name: web01.example.com
- bash.hostname:
    name: web01
    use: systemd
```

## Return values

Real output (hostnamectl stubbed):

```json
{"changed": true, "failed": false, "msg": "Hostname changed from 'oldhost' to 'web01'", "name": "web01", "previous": "oldhost", "invocation": {"module_args": {"name": "web01", "use_sudo": "auto"}}}
```

Validation errors have the same shape with `failed: true` and exit status 1.

## Sudo

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/hostnamectl set-hostname *
# only needed on systems WITHOUT hostnamectl:
deploy ALL=(root) NOPASSWD: /usr/bin/hostname *, /usr/bin/tee /etc/hostname
```

`hostnamectl set-hostname *` only changes names. `tee /etc/hostname` with the fixed path overwrites that one file; do not widen it to `tee *` (root-equivalent).

## Limitations

- systemd strategy only; other `use` strategies of the original module are not supported yet.
- `hostnamectl` pretty/transient names are not managed separately.
