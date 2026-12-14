# bash.firewalld

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.posix.firewalld` |
| **Distros** | 🔴 RHEL/Fedora |
| **Option coverage** | 14 of 18 options (78%) ([details](COVERAGE.md#bashfirewalld)) |
| **Needs** | `bash`, coreutils, `firewall-cmd` (or `firewall-offline-cmd`) |
| **Test playbook** | [`playbooks/test_firewalld.yml`](../playbooks/test_firewalld.yml) |

Manages firewalld services, ports, rich rules, sources, interfaces, ICMP blocks and masquerading with `firewall-cmd`, callable as **`bash.firewalld:`**. Original module: `ansible.posix.firewalld`.

**Defaults follow the original module and differ from earlier versions** (see BREAKING below).

## Parameters

Status: ✅ implemented, ⚠ partial, ⏳ not supported yet (module fails with `<option> is not supported yet (see docs/COVERAGE.md)`).

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `state` | str | — (**required**) | ⚠ `enabled`, `disabled`. `present`/`absent` (zone create/delete) → `state=present is not supported yet` |
| `permanent` | bool | `false` | ✅ change the permanent configuration |
| `immediate` | bool | `false` | ✅ change the runtime configuration. As in the original module, **`immediate` becomes `true` when `permanent` is not true** (so neither set = runtime only) |
| `offline` | bool | `false` | ✅ requires `permanent: true` (`offline cannot be enabled unless permanent changes are allowed`). As in the original module it only matters when the daemon is **not** running: then `firewall-offline-cmd` edits the permanent config and `immediate` is dropped. With a running daemon the normal online path is used and `immediate` is honoured |
| `zone` | str | default zone | ✅ |
| `service` | str | — | ✅ |
| `port` | str | — | ✅ `<port>[-<port>]/<tcp\|udp\|sctp\|dccp>` |
| `protocol` | str | — | ✅ |
| `source` | str | — | ✅ |
| `interface` | str | — | ✅ |
| `rich_rule` | str | — | ✅ |
| `icmp_block` | str | — | ✅ |
| `masquerade` | bool | — | ✅ as in the original module the value is combined with `state`: it is enabled iff (`state: enabled`) equals the value, so `masquerade: false` with `state: enabled` disables it |
| `icmp_block_inversion` | bool | — | ✅ same as `masquerade` |
| `port_forward` | list | — | ⏳ |
| `forward` | bool | — | ⏳ |
| `target` | str | — | ⏳ |
| `timeout` | int | `0` | ⏳ |
| `use_sudo` | str | `auto` | module-specific: `auto` (sudo only when not root), `true`, `false` |

Removed (not in the original module): `forward_port` (the original module name is `port_forward`, not yet supported).

## Behaviour

- Each layer (permanent, runtime) is queried and changed independently, so `permanent: true, immediate: true` repairs a host where only one of them is set.
- Query exit codes: `0` = yes, `1` = no, anything else is an **error** and fails the module (an error is never read as "absent").
- Unless `offline` applies: `firewall-cmd --state` must succeed, else the module fails ("firewalld is not running").
- `offline: true` and the daemon is not running: `firewall-offline-cmd` is used for queries and changes (`immediate` is dropped). If the daemon is running, `offline` has no effect on the commands used.
- Queries run without sudo first and are retried with `sudo -n` when refused.

## BREAKING (compared with earlier versions)

- `permanent` now defaults to `false` (was `true`); when `permanent` is not true, `immediate` is enabled (as in the original module), so only the runtime configuration is changed.
- `state` is required (was `enabled`); `present`/`absent` no longer mean enabled/disabled.
- `masquerade`/`icmp_block_inversion`: `state` and the value are combined as in the original module (`masquerade: false` + `state: enabled` disables).
- `forward_port` removed; `timeout`/`target` are rejected instead of being ignored.
- Runtime changes are made whenever `immediate: true`, also without `permanent` and also when the permanent layer was already fine.

## Examples

```yaml
- bash.firewalld:
    service: https
    zone: public
    state: enabled
    permanent: true
    immediate: true
- bash.firewalld:
    port: 8080/tcp
    state: disabled
    permanent: true
- bash.firewalld:
    masquerade: true
    state: enabled
    permanent: true
- bash.firewalld:        # firewalld not running (image build)
    service: ssh
    state: enabled
    permanent: true
    offline: true
```

## Return values

Real output (firewall-cmd stubbed, nothing configured yet):

```json
{"changed": true,"failed": false,"msg": "Firewalld configuration updated successfully","rc": 0,"results": ["Added service http (permanent)", "Added service http (runtime)"],"invocation": {"module_args": {"state": "enabled","permanent": true,"immediate": true,"offline": false,"service": "http","use_sudo": "auto"}}}
```

## Sudo

Changes run as `sudo -n firewall-cmd [--zone=Z] [--permanent] --add-…|--remove-…` (`firewall-offline-cmd …` with `offline`). Queries are tried without sudo, then `sudo -n` if polkit refuses.

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/firewall-cmd *
# offline mode:
deploy ALL=(root) NOPASSWD: /usr/bin/firewall-offline-cmd *
```

WARNING: `firewall-cmd *` is root-equivalent for networking: it can open any port, add rich rules and (with `--runtime-to-permanent`/`--reload`) change the host firewall completely. Sudoers wildcards cannot restrict it to `--add-service=ssh` safely; use explicit full argv entries if you need less.

## Limitations

- No zone creation/deletion, no `port_forward`, `forward`, `target`, `timeout`.
- A missing or non-running firewalld fails (except `offline: true` with `permanent: true`). Unlike the original module, a stopped daemon is not detected automatically: `permanent: true` without `offline: true` fails instead of editing the permanent files (see docs/COVERAGE.md, Deliberate deviations).
- `firewall-cmd --state` is retried with `sudo -n` only when `use_sudo` is `auto` or `true`. The daemon counts as down only for rc 252 or output "not running"; any other failure is reported with its real message.
