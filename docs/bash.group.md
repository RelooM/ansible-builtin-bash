# bash.group

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.group` |
| **Distros** | 🔀 Cross-distro |
| **Option coverage** | 6 of 9 options (67%) ([details](COVERAGE.md#bashgroup)) |
| **Needs** | `bash`, coreutils, `groupadd`, `groupmod`, `groupdel` |
| **Test playbook** | [`playbooks/test_group.yml`](../playbooks/test_group.yml) |

Creates, modifies and removes local groups with `groupadd`/`groupmod`/`groupdel`, callable as **`bash.group:`**. Original module: `ansible.builtin.group`.

## Parameters

Status: ✅ implemented, ⏳ not supported yet (module fails with `<option> is not supported yet (see docs/COVERAGE.md)`).

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `name` | str | — (required) | ✅ |
| `state` | str | `present` | ✅ `present`, `absent` |
| `gid` | int | — | ✅ create with `-g`; an existing group with a different GID gets `groupmod -g` |
| `non_unique` | bool | `false` | ✅ `-o` (create and GID change); requires `gid` |
| `system` | bool | `false` | ✅ `groupadd -r` on create. Ignored for existing groups (earlier versions failed when the group was outside the system GID range; there are no more range checks, `groupadd` decides) |
| `force` | bool | `false` | ✅ `groupdel -f` |
| `local` | bool | `false` | ⏳ |
| `gid_min`, `gid_max` | int | — | ⏳ |
| `use_sudo` | str | `auto` | module-specific: `auto` (sudo only when not root), `true`, `false` |

## Examples

```yaml
- bash.group: { name: app, gid: 1500 }
- bash.group: { name: svc, system: true }
- bash.group: { name: oldgroup, state: absent }
```

## Return values

Real output (commands stubbed):

```json
{"changed": true,"failed": false,"msg": "Group operation(s) completed successfully","rc": 0,"results": ["Created group app"],"invocation": {"module_args": {"name": "app", "state": "present", "gid": 1500, "system": false, "non_unique": false, "force": false, "use_sudo": "auto"}}}
```

When nothing is to do: `changed: false`, `msg: "Nothing to do — group is already in desired state"`. When a command fails: `failed: true`, `msg: "Failed to create group <name> (exit code N): <stderr>"`.

## Sudo

The existence query (`getent group`) runs without sudo. Changes run as `sudo -n groupadd|groupmod|groupdel ...`.

```sudo
deploy ALL=(root) NOPASSWD: /usr/sbin/groupadd *, /usr/sbin/groupmod *, /usr/sbin/groupdel *
```

WARNING: `groupmod *` and `groupadd *` let the holder rename or renumber groups (for example set a group's GID to 0, or take over `sudo`/`wheel`'s role) and are effectively root-equivalent. Prefer fixed entries such as `groupadd app`.

## Limitations

- Only local groups (no `local`, no LDAP/NIS handling).
- Renaming a group is not supported.
- `gid_min`/`gid_max` are not supported.
