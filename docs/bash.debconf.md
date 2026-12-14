# bash.debconf

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.debconf` |
| **Distros** | 🟢 Debian/Ubuntu |
| **Option coverage** | 5 of 5 options (100%) ([details](COVERAGE.md#bashdebconf)) |
| **Needs** | `bash`, coreutils, `debconf-show`, `debconf-set-selections` |
| **Test playbook** | [`playbooks/test_debconf.yml`](../playbooks/test_debconf.yml) |

Pre-seeds and queries the debconf database (`debconf-show`, `debconf-set-selections`), callable as **`bash.debconf:`**. Original module: `ansible.builtin.debconf`.

## Parameters

Status: ✅ implemented. (Every option of the original module is implemented; nothing is "not supported yet".)

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `name` (alias `pkg`) | str | — (required) | ✅ package that owns the question |
| `question` (aliases `selection`, `setting`) | str | — | ✅ the **full** question name as shown by `debconf-show` (e.g. `locales/default_environment_locale`); compared exactly (no substring match). Omitted: the module only reports the package's current values (`current`), `changed: false` |
| `vtype` | str | — | ✅ `boolean`, `error`, `multiselect`, `note`, `password`, `seen`, `select`, `string`, `text`, `title`. **Required together with `question` and `value`** (no default; previously defaulted to `string`) |
| `value` | str | — | ✅ (alias `answer`) required with `question`; single line (multi-line values are rejected, they would inject extra selections). `vtype: boolean` accepts true/false/yes/no and sends `true`/`false` |
| `unseen` | bool | `false` | ✅ `debconf-set-selections -u` |
| `use_sudo` | str | `auto` | module-specific: `auto` (sudo only when not root), `true`, `false` |

Removed (not in the original module): `package` (use `name`/`pkg`), `state`.

## Passwords

For `vtype: password` the value is `********` everywhere in the module output (`msg`, `invocation`, `stdout`, `stderr`). The current stored value is read with `sudo -n debconf-communicate` to decide idempotence (`debconf-show` hides it). Ansible itself still logs the task arguments, so also set `no_log: true` on such tasks.

## Examples

```yaml
- bash.debconf:
    name: tzdata
    question: tzdata/Areas
    vtype: select
    value: Europe
- bash.debconf:
    name: mysql-server
    question: mysql-server/root_password
    vtype: password
    value: "{{ db_root_password }}"
  no_log: true
- bash.debconf:            # query only
    name: tzdata
  register: dc
```

## Return values

Real output (commands stubbed):

```json
{"changed": true,"failed": false,"msg": "Successfully set debconf selection pkg/secret to ********", "rc": 0, "invocation": {"module_args": {"name": "pkg", "question": "pkg/secret", "value": "********", "vtype": "password", "unseen": false, "use_sudo": "auto"}}}
```

Query (no `question`):

```json
{"changed": false,"failed": false,"msg": "Current debconf values of pkg", "rc": 0, "current": {"pkg/mode": "auto", "pkg/secret": "********"}, "invocation": {"module_args": {"name": "pkg", "unseen": false, "use_sudo": "auto"}}}
```

## Sudo

`debconf-show` runs **without** sudo. Writing runs `sudo -n debconf-set-selections [-u]` (selection on stdin); password comparison runs `sudo -n debconf-communicate <package>`.

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/debconf-set-selections, /usr/bin/debconf-set-selections -u, /usr/bin/debconf-communicate *
```

WARNING: `debconf-set-selections` can pre-seed any question of any package (e.g. what an installer script does as root) and `debconf-communicate` reads every stored password; treat both entries as privileged.

## Limitations

- Needs the debconf tools (Debian/Ubuntu).
- The previous value is not returned (original module returns `previous`/`current` for changes; here `current` appears only in query mode).
