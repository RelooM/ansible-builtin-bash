# bash.sysctl

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.posix.sysctl` |
| **Distros** | 🔀 Cross-distro |
| **Option coverage** | 7 of 7 options (100%) ([details](COVERAGE.md#bashsysctl)) |
| **Needs** | `bash`, coreutils, `sysctl`, `awk` |
| **Test playbook** | [`playbooks/test_sysctl.yml`](../playbooks/test_sysctl.yml) |

Pure-Bash `ansible.posix.sysctl`, callable as `bash.sysctl:`. Manages one kernel parameter in a sysctl file, and optionally the live value. Runs as the connecting user and escalates single commands with `sudo -n`, so no Ansible `become` is required. Needs `bash`, `awk`, `sysctl` and coreutils.

## Examples

Exercised by `playbooks/test_sysctl.yml` or the harness.

```yaml
- name: Persist in /etc/sysctl.conf and load it (defaults of the original module: reload=true)
  bash.sysctl:
    name: net.ipv4.ip_forward
    value: "1"

- name: Set the live value now, keep it in a drop-in file, no reload
  bash.sysctl:
    name: vm.swappiness
    value: "15"
    sysctl_file: /etc/sysctl.d/90-swappiness.conf
    sysctl_set: true
    reload: false

- name: Slash-style names are normalised (written as net.ipv4.ip_forward=1)
  bash.sysctl:
    name: net/ipv4/ip_forward
    value: "1"
    sysctl_file: /etc/sysctl.d/90-forward.conf
    reload: false

- name: Remove the key from the file
  bash.sysctl:
    name: vm.swappiness
    sysctl_file: /etc/sysctl.d/90-swappiness.conf
    state: absent
    reload: false
```

## Parameters

Every option of `ansible.posix.sysctl` is implemented. Defaults match the original module.

| Name | Type | Default | Status |
|---|---|---|---|
| `name` (alias `key`) | str | — (required) | ✅ supported (surrounding whitespace stripped; `a/b/c` becomes `a.b.c` when the name has no dot) |
| `value` (alias `val`) | str | — | ✅ supported (`yes/true/on` → `1`, `no/false/off` → `0`; whitespace normalised, so `32768 60999` equals `32768<TAB>60999`) |
| `state` | str | `present` | ✅ supported (`present`, `absent`) |
| `sysctl_file` | path | `/etc/sysctl.conf` | ✅ supported |
| `sysctl_set` | bool | `false` | ✅ supported (`sysctl -w name=value` when the live value differs) |
| `reload` | bool | `true` | ✅ supported (`sysctl -p <sysctl_file>` after a change) |
| `ignoreerrors` | bool | `false` | ✅ supported (`sysctl -e -p`) |
| `use_sudo` (repo extension) | str | `auto` | `auto` = `sudo -n` when not root; `true` = always; `false` = never |

Behaviour (as in the original module):

- `state=present` changes the file when the key is missing or has a different value. With `sysctl_set` or `reload`, a different live value also counts as a change.
- The first `name = …` line is replaced in place as `name=value`. Later duplicates of the same key are dropped. If the key is missing, it is appended. Comments (`#`, `;`) and all other lines are kept verbatim (the original module rewrites every line as `k=v`).
- `state=absent` removes the key's lines.
- With `reload: true` (the default) a change runs `sysctl -p <sysctl_file>`, which applies **every** setting in that file. Lines ending in `Invalid argument` / `Read-only file system` on stderr fail the task.

## Return values

Real output (`sysctl_file` in a scratch dir, `reload: false`):

```json
{
  "changed": true,
  "failed": false,
  "msg": "",
  "invocation": {
    "module_args": {
      "name": "net.ipv4.ip_forward",
      "value": "1",
      "state": "present",
      "sysctl_file": "/tmp/demo/sysctl.conf",
      "sysctl_set": false,
      "reload": false,
      "ignoreerrors": false,
      "use_sudo": "false"
    }
  }
}
```

On failure `failed: true` with `msg` and exit code 1.

## How the file is written

The file is read as the connecting user (or `sudo -n cat` if unreadable), then edited with `awk`. The key is compared as a string, never as a regex, so `/` and other characters are safe. If it changed, a temp file is created next to it with the original mode/owner (`cp -p`; `0644` for a new file), filled with `tee` and renamed over the file with `mv -f`. The directory must already exist, as with the original module.

## Sudo

Commands run as root with `use_sudo: auto` for a non-root user (`<f>` = `sysctl_file`, `<d>` = its directory). The live value is read without sudo (`sysctl -n`).

```
sudo -n cat -- <f>                       # only if <f> is not readable
sudo -n sysctl -w <name>=<value>         # sysctl_set=true and the live value differs
sudo -n mktemp <d>/.<file>.XXXXXX
sudo -n cp -p -- <f> <d>/.<file>.XXXXXX  # existing file
sudo -n chmod 0644 -- <d>/.<file>.XXXXXX # new file
sudo -n tee -- <d>/.<file>.XXXXXX
sudo -n mv -f -- <d>/.<file>.XXXXXX <f>
sudo -n rm -f -- <d>/.<file>.XXXXXX      # cleanup after a failed write
sudo -n sysctl -p <f>                    # reload=true (sysctl -e -p <f> with ignoreerrors)
```

Example for a dedicated drop-in file:

```sudo
deploy ALL=(root) NOPASSWD: /usr/sbin/sysctl -w *, /usr/sbin/sysctl -p /etc/sysctl.d/90-ansible.conf, \
  /usr/bin/mktemp /etc/sysctl.d/.90-ansible.conf.XXXXXX, \
  /usr/bin/cp -p -- /etc/sysctl.d/90-ansible.conf /etc/sysctl.d/.90-ansible.conf.*, \
  /usr/bin/tee -- /etc/sysctl.d/.90-ansible.conf.*, \
  /usr/bin/mv -f -- /etc/sysctl.d/.90-ansible.conf.* /etc/sysctl.d/90-ansible.conf, \
  /usr/bin/rm -f -- /etc/sysctl.d/.90-ansible.conf.*
```

> ⚠ **Effectively root-equivalent.** `sysctl -w *` can change any kernel parameter (e.g. `kernel.modprobe`, `kernel.core_pattern`), which is a path to root. The `tee/cp/mv/rm … .*` lines allow writing arbitrary files, because `*` also matches spaces and extra arguments. Treat these rules as full root access.

## Limitations

- Mixed names such as `net/ipv4/conf/eth0.100/forwarding` are used as given, not normalised.
- The file's other lines are not normalised (unlike the original module).
- No "not supported yet" options: every option of the original module is implemented.

## Input validation

Checked before any host access; failures return `failed: true` and exit 1. Unknown parameters fail with `Unsupported parameter(s): …`. Other checks:

- `name` is required and must match `^[A-Za-z0-9_]+([./-][A-Za-z0-9_-]+)*$`.
- `state` must be `present`/`absent`, and `value` is required (non-empty, single line) for `present`.
- `sysctl_set`, `reload`, `ignoreerrors` must be booleans.
- `sysctl_file` must be absolute.
- `use_sudo` must be `auto`/`true`/`false`/`yes`/`no`.
