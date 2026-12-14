# bash.lineinfile

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.lineinfile` |
| **Distros** | 🔀 Cross-distro |
| **Option coverage** | 7 of 22 options (32%) ([details](COVERAGE.md#bashlineinfile)) |
| **Needs** | `bash`, coreutils, `awk` |
| **Test playbook** | [`playbooks/test_lineinfile.yml`](../playbooks/test_lineinfile.yml) |

**Contents:** [Examples](#examples) · [Parameters](#parameters) · [Return values](#return-values) · [How the file is written](#how-the-file-is-written) · [Sudo](#sudo) · [Limitations](#limitations) · [Input validation](#input-validation)

Pure-Bash `ansible.builtin.lineinfile`, callable as `bash.lineinfile:`. Ensures a line is present in a file, replaces the last line matching a regular expression, or removes lines. Runs as the connecting user and escalates single commands with `sudo -n` when needed, so no Ansible `become` is required. Needs `bash`, `awk` and coreutils (`mktemp`, `cp`, `tee`, `mv`).

## Examples

All of these are exercised by `playbooks/test_lineinfile.yml` or the harness.

```yaml
- name: Ensure a line is present (appended at EOF when missing)
  bash.lineinfile:
    path: /etc/myapp.conf
    line: "managed_by = bash.lineinfile"

- name: Replace the LAST line matching ^foo= in place (append if none matches)
  bash.lineinfile:
    path: /etc/myapp.conf
    regexp: '^foo='
    line: 'foo=9'

- name: Remove every line matching a regular expression
  bash.lineinfile:
    path: /etc/myapp.conf
    regex: '^x/y='          # alias of regexp
    state: absent

- name: Remove an exact line (compared literally, special characters are safe)
  bash.lineinfile:
    path: /etc/myapp.conf
    line: 'cmd ( a | b ) /p $HOME'
    state: absent

- name: Create the file (and missing parent directories) when it does not exist
  bash.lineinfile:
    path: /etc/myapp.d/custom.conf
    line: "include /etc/myapp.d/extra.conf"
    create: true
```

## Parameters

Every option of `ansible.builtin.lineinfile`. Options marked ⏳ are rejected with `<option> is not supported yet (see docs/COVERAGE.md)` when supplied.

| Name | Type | Default | Status |
|---|---|---|---|
| `path` (aliases `dest`, `destfile`, `name`) | path | — (required) | ✅ supported |
| `line` (alias `value`) | str | — | ✅ supported (compared as a whole line, literally; a trailing `\r` in the file is ignored) |
| `regexp` (alias `regex`) | str | — | ⚠ partial: POSIX ERE evaluated by `awk` (no Python-only syntax such as `\d`, `(?i)`, look-arounds) |
| `search_string` | str | — | ✅ supported (literal substring) |
| `state` | str | `present` | ✅ supported (`present`, `absent`) |
| `create` | bool | `false` | ✅ supported (also creates missing parent directories, like the original module) |
| `firstmatch` | bool | `false` | ✅ supported (applies to `regexp` / `search_string`) |
| `insertafter` | str | — (`EOF`) | ⏳ not supported yet (new lines are always appended at EOF) |
| `insertbefore` | str | — | ⏳ not supported yet |
| `backrefs` | bool | `false` | ⏳ not supported yet |
| `backup` | bool | `false` | ⏳ not supported yet |
| `validate` | str | — | ⏳ not supported yet |
| `encoding` | str | `utf-8` | ⏳ not supported yet (bytes are passed through unchanged) |
| `owner`, `group`, `mode` | str/raw | — | ⏳ not supported yet (mode and owner of an existing file are preserved) |
| `attributes` (alias `attr`), `selevel`, `serole`, `setype`, `seuser`, `unsafe_writes` | — | — | ⏳ not supported yet |
| `use_sudo` (repo extension) | str | `auto` | `auto` = `sudo -n` when not root; `true` = always `sudo -n`; `false` = never |

Semantics (same as the original module):

- `state=present` with `regexp`/`search_string`: the last matching line (first with `firstmatch: true`) is replaced in place. If nothing matches and the exact `line` is already in the file, nothing changes; otherwise `line` is appended.
- `state=present` without `regexp`: `line` is appended unless an identical line exists.
- `state=absent`: removes all lines matching `regexp`, containing `search_string`, or equal to `line`. A missing file is reported as `changed: false` (`msg: file not present`).
- `path` must not be a directory. With `create: false` a missing file fails with `Destination <path> does not exist !`.

## Return values

Real output of the "replace the last match" example:

```json
{
  "changed": true,
  "failed": false,
  "msg": "line replaced",
  "invocation": {
    "module_args": {
      "path": "/tmp/demo/app.conf",
      "line": "log_level=debug",
      "regexp": "^log_level=",
      "search_string": null,
      "state": "present",
      "create": false,
      "firstmatch": false,
      "use_sudo": "false"
    }
  }
}
```

`msg` is `line added`, `line replaced`, `<n> line(s) removed` or empty when nothing changed. `found` (int) is added for `state=absent`. On failure `failed: true` and `msg` explain the problem; exit code 1.

## How the file is written

1. The file is read as the connecting user (or with `sudo -n cat` when it is not readable).
2. The new content is built with `awk` into a private temp file. `line`, `regexp` and `search_string` are passed through the environment, so they are never parsed as code. There is no `sed`, `bash -c` or `eval`.
3. If something changed, a temp file is created next to the target, its mode/owner are copied from the original (`cp -p`, or umask-default mode for a new file), the content is written with `tee`, and the temp file is renamed over the target with `mv -f` (atomic). Symlinks are resolved first.

## Sudo

With `use_sudo: auto` and a non-root user, these exact commands run as root (`<dir>`/`<file>` = the target, `XXXXXX` = random suffix):

```
sudo -n test -e|-d <path>                      # only if the parent dir is not searchable by the user
sudo -n cat -- <file>                          # only if the file is not readable by the user
sudo -n mkdir -p -- <dir>                      # create=true and the directory is missing
sudo -n mktemp <dir>/.<file>.XXXXXX
sudo -n cp -p -- <dir>/<file> <dir>/.<file>.XXXXXX
sudo -n chmod <mode> -- <dir>/.<file>.XXXXXX   # new file only
sudo -n tee -- <dir>/.<file>.XXXXXX
sudo -n mv -f -- <dir>/.<file>.XXXXXX <dir>/<file>
sudo -n rm -f -- <dir>/.<file>.XXXXXX          # cleanup after a failed write
```

Example sudoers for one file:

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/mktemp /etc/.myapp.conf.XXXXXX, \
  /usr/bin/cp -p -- /etc/myapp.conf /etc/.myapp.conf.*, \
  /usr/bin/tee -- /etc/.myapp.conf.*, \
  /usr/bin/mv -f -- /etc/.myapp.conf.* /etc/myapp.conf, \
  /usr/bin/rm -f -- /etc/.myapp.conf.*
```

> ⚠ **Effectively root-equivalent.** In sudoers, `*` also matches spaces, so `tee -- /etc/.myapp.conf.*` allows `tee -- /etc/.myapp.conf.x /etc/shadow`. The same applies to the `cp`, `mv` and `rm` lines. Any rule that lets this module write files must be treated as full root access for that user. Rules with wildcard paths (`/etc/*`) are root access without doubt.

## Limitations

- `regexp` is POSIX ERE (awk), not Python `re`.
- A file whose last line has no trailing newline gets one when it is rewritten.
- SELinux contexts are not copied explicitly; the temp file gets the directory default context.
- Options marked ⏳ are rejected, not ignored.

## Input validation

Checked before any host access; failures return `failed: true` and exit 1:

- Unknown parameters fail with `Unsupported parameter(s): <keys>`. Unimplemented options of the original module fail with `<option> is not supported yet (see docs/COVERAGE.md)`.
- `path` is required, absolute and single-line. `state` must be `present` or `absent`. `create`/`firstmatch` must be booleans. `use_sudo` must be `auto`/`true`/`false`/`yes`/`no`.
- `line`, `regexp`, `search_string` must not contain newlines. `regexp` and `search_string` are mutually exclusive.
- `state=present` requires `line`. `state=absent` requires one of `line`, `search_string`, `regexp`.
