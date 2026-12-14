# bash.known_hosts

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.known_hosts` |
| **Distros** | 🔀 Cross-distro |
| **Option coverage** | 5 of 5 options (100%) ([details](COVERAGE.md#bashknown_hosts)) |
| **Needs** | `bash`, coreutils, `ssh-keygen`, `awk` |
| **Test playbook** | [`playbooks/test_known_hosts.yml`](../playbooks/test_known_hosts.yml) |

Pure-Bash `ansible.builtin.known_hosts`, callable as `bash.known_hosts:`. Adds, replaces or removes host keys in an SSH `known_hosts` file. Host lookup uses `ssh-keygen -F`, like the original module. It therefore matches the exact host, including comma-separated host lists, `[host]:port` entries and hashed entries. Needs `bash`, `awk`, `ssh-keygen` (openssh-client) and coreutils.

## Examples

Exercised by `playbooks/test_known_hosts.yml` or the harness.

```yaml
- name: Add (or replace a changed) host key
  bash.known_hosts:
    name: example.bashmods.test
    key: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGNOREME000000000000000000000000000000 bashmods-test"
    path: /tmp/bashmods_known_hosts_test

- name: Original key format (host field first) also works
  bash.known_hosts:
    host: h.example                      # alias of name
    key: "h.example ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGNOREME000000000000000000000000000000"

- name: Store the host name hashed (ssh-keygen -H format)
  bash.known_hosts:
    name: hashed.bashmods.test
    key: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGNOREME000000000000000000000000000000"
    hash_host: true

- name: Remove all entries for exactly this host (web10.… and comments stay)
  bash.known_hosts:
    name: web1.bashmods.test
    state: absent
```

## Parameters

Every option of `ansible.builtin.known_hosts` is implemented.

| Name | Type | Default | Status |
|---|---|---|---|
| `name` (alias `host`) | str | — (required) | ✅ supported (lower-cased like the original module; use `[host]:port` for non-22 ports; no comma lists) |
| `key` | str | — | ⚠ partial: `<host> <type> <base64> [comment]` as in the original module; a bare `<type> <base64> [comment]` gets `name` prepended. `@cert-authority`/`@revoked` markers are not accepted |
| `path` | path | `~/.ssh/known_hosts` | ✅ supported (`~/` expanded; the directory must exist, as with the original module) |
| `hash_host` | bool | `false` | ✅ supported (`ssh-keygen -H`; an existing hashed entry with the same key is kept) |
| `state` | str | `present` | ✅ supported (`present`, `absent`) |
| `use_sudo` (repo extension) | str | `auto` | `auto` = `sudo -n` only when not root and the file's directory is not writable; `true` = always; `false` = never |

Behaviour (as in the original module):

- `present`: an identical entry means no change. An entry for the same host with the same key type but a different key is **replaced** at its line. Otherwise the entry is appended.
- `absent` without `key`: every line that `ssh-keygen -F <name>` finds is removed (the whole line, also for `a,name,b` lists).
- `absent` with `key`: only the entry of that key type is removed.
- The host field of `key` must match `name` (`Host parameter does not match hashed host field in supplied key`).

## Return values

Real output of an add:

```json
{
  "changed": true,
  "failed": false,
  "msg": "",
  "name": "example.com",
  "path": "/tmp/demo/kh",
  "state": "present",
  "invocation": {
    "module_args": {
      "name": "example.com",
      "key": "example.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGNOREME000000000000000000000000000000",
      "path": "/tmp/demo/kh",
      "hash_host": false,
      "state": "present",
      "use_sudo": "false"
    }
  }
}
```

A failed write (read-only directory, missing directory, …) returns `failed: true`, `changed: false` and `msg: Failed to write to file <path>: …`; exit code 1.

## How the file is written

The file is read as the user (or `sudo -n cat`) and looked up with `ssh-keygen -F` on that private copy. The new content is built with `awk`. A temp file is created next to the target, its mode/owner copied with `cp -p` (umask default for a new file), filled with `tee` and renamed over the target with `mv -f`.

## Sudo

Only used when needed (see `use_sudo`). Commands run as root (`<f>` = `path`, `<d>` = its directory):

```
sudo -n test -e <f>                      # existence check when the user cannot see <f>
sudo -n cat -- <f>                       # only if <f> is not readable
sudo -n mktemp <d>/.<file>.XXXXXX
sudo -n cp -p -- <f> <d>/.<file>.XXXXXX  # existing file
sudo -n chmod <mode> -- <d>/.<file>.XXXXXX   # new file
sudo -n tee -- <d>/.<file>.XXXXXX
sudo -n mv -f -- <d>/.<file>.XXXXXX <f>
sudo -n rm -f -- <d>/.<file>.XXXXXX      # cleanup after a failed write
```

Example for the system-wide file:

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/mktemp /etc/ssh/.ssh_known_hosts.XXXXXX, \
  /usr/bin/cp -p -- /etc/ssh/ssh_known_hosts /etc/ssh/.ssh_known_hosts.*, \
  /usr/bin/tee -- /etc/ssh/.ssh_known_hosts.*, \
  /usr/bin/mv -f -- /etc/ssh/.ssh_known_hosts.* /etc/ssh/ssh_known_hosts, \
  /usr/bin/rm -f -- /etc/ssh/.ssh_known_hosts.*
```

> ⚠ **Effectively root-equivalent.** In sudoers `*` also matches spaces and extra arguments, so the `tee`, `cp`, `mv` and `rm` lines allow writing or deleting arbitrary files. Treat them as full root access. For a user's own `~/.ssh/known_hosts` no sudo is needed (`use_sudo: auto` does not escalate when the directory is writable).

## Limitations

- `ssh-keygen` is required (the original module requires it too).
- `@cert-authority` / `@revoked` lines cannot be managed.
- No "not supported yet" options: every option of the original module is implemented.

## Input validation

Checked before any host access; failures return `failed: true` and exit 1.

- `name` is required, without whitespace or commas (when `key` is given).
- `key` is required for `state=present` and must be one line matching `[<host>] <type> <base64> [comment]`, where `<type>` starts with `ssh-`, `ecdsa-sha2-` or `sk-`.
- `state` must be `present`/`absent`, `hash_host` a boolean, and `use_sudo` one of `auto`/`true`/`false`/`yes`/`no`.
- `path` must be absolute or start with `~/`.
- Unknown parameters fail with `Unsupported parameter(s): …`.
