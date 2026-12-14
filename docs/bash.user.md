# bash.user

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.user` |
| **Distros** | 🔀 Cross-distro |
| **Option coverage** | 17 of 40 options (42%) ([details](COVERAGE.md#bashuser)) |
| **Needs** | `bash`, coreutils, `useradd`, `usermod`, `userdel`, `chpasswd`, `getent` (glibc) |
| **Test playbook** | [`playbooks/test_user.yml`](../playbooks/test_user.yml) |

Creates, modifies and removes local users with `useradd`/`usermod`/`userdel`, callable as **`bash.user:`**. Original module: `ansible.builtin.user`.

## Parameters

Status: ✅ implemented, ⚠ partial, ⏳ not supported yet (module fails with `<option> is not supported yet (see docs/COVERAGE.md)`).

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `name` (alias `user`) | str | — (required) | ✅ |
| `state` | str | `present` | ✅ `present`, `absent` |
| `uid` | int | — | ✅ |
| `non_unique` | bool | `false` | ✅ `-o`, requires `uid` |
| `group` | str | — | ✅ name or numeric GID, compared by GID. Unset on create: `useradd` default (usually creates a group named like the user; no `-N` any more) |
| `groups` | list | — | ✅ exact set (primary group implied), order-insensitive; idempotent |
| `append` | bool | `false` | ✅ only adds missing groups; idempotent |
| `comment` | str | — | ✅ no `:` |
| `home` | path | — | ✅ absolute |
| `move_home` | bool | `false` | ✅ |
| `shell` | path | — | ✅ absolute |
| `skeleton` | path | — | ✅ create only |
| `create_home` (alias `createhome`) | bool | `true` | ✅ `-m` / `-M` |
| `system` | bool | `false` | ✅ `useradd -r` (no extra UID range check any more) |
| `password` | str | — | ⚠ a **pre-hashed** crypt string. Compared with the `/etc/shadow` hash (read with `sudo -n getent shadow`); applied via `chpasswd -e` on stdin (not in `ps`). Always "update_password: always" semantics |
| `remove` | bool | `false` | ✅ `userdel -r` |
| `force` | bool | `false` | ✅ `userdel -f` |
| `update_password`, `password_lock`, `password_expire_max`, `password_expire_min`, `password_expire_warn`, `password_expire_account_disable`, `expires` | | | ⏳ |
| `generate_ssh_key`, `ssh_key_bits`, `ssh_key_comment`, `ssh_key_file`, `ssh_key_passphrase`, `ssh_key_type` | | | ⏳ |
| `uid_min`, `uid_max`, `umask`, `local`, `hidden`, `seuser`, `authorization`, `role`, `profile`, `login_class` | | | ⏳ |
| `use_sudo` | str | `auto` | module-specific: `auto` (sudo only when not root), `true`, `false` |

Removed (not in the original module): `uid_range`.

## Examples

```yaml
- bash.user:
    name: deploy
    shell: /bin/bash
    groups: [docker, adm]
    append: true
- bash.user:
    name: deploy
    password: "{{ 'S3cret!' | password_hash('sha512') }}"   # a hash, never plaintext
  no_log: true
- bash.user: { name: olduser, state: absent, remove: true }
```

## Return values

Real output (commands stubbed):

```json
{"changed": true,"failed": false,"msg": "User operation(s) completed successfully","rc": 0,"results": ["Created user bob", "Set password for bob"],"invocation": {"module_args": {"name": "bob", "state": "present", "groups": "dev", "shell": "/bin/bash", "system": false, "password": "********", "remove": false, "create_home": true, "move_home": false, "non_unique": false, "force": false, "append": false, "use_sudo": "auto"}}}
```

The password hash is never echoed; it is `********` in `invocation`. Still use `no_log: true` on the task, because Ansible itself logs the task arguments.

## Sudo

Queries run without sudo: `getent passwd|group`, `id`. The shadow hash read needs root: `sudo -n getent shadow <user>` (only when `password` is set). Changes: `sudo -n useradd|usermod|userdel ...` and `sudo -n chpasswd -e`.

```sudo
deploy ALL=(root) NOPASSWD: /usr/sbin/useradd *, /usr/sbin/usermod *, /usr/sbin/userdel *, /usr/sbin/chpasswd -e, /usr/bin/getent shadow *
```

WARNING: `usermod *`, `useradd *` and `chpasswd` are **root-equivalent**: the holder can change the UID of any account to 0, set root's password or shell, or add themselves to `sudo`/`wheel`. Grant them only to fully trusted automation accounts; there is no safe wildcard form. Narrow per-user entries (`usermod -aG docker deploy`) cover only fixed argument sets.

## Limitations

- Linux shadow-utils only. Passwords must be pre-hashed.
- `update_password` is not supported: an existing different hash is always replaced.
- No SSH key generation, no password ageing, no `local`.
