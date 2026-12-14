# bash.dpkg

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.dpkg_selections` |
| **Distros** | 🟢 Debian/Ubuntu |
| **Option coverage** | 2 of 2 options (100%) ([details](COVERAGE.md#bashdpkg)) |
| **Needs** | `bash`, coreutils, `dpkg`, `awk` |
| **Test playbook** | [`playbooks/test_dpkg.yml`](../playbooks/test_dpkg.yml) |

Pure Bash replacement for `ansible.builtin.dpkg_selections`: sets the dpkg selection of a package (`install`, `hold`, `deinstall`, `purge`). Callable as `bash.dpkg:`.

Strict parity: this module does **not** install or remove `.deb` files. The former `deb`, `state` and `force` parameters were removed (they are now rejected as `Unsupported parameter(s)`); use `bash.apt` with `deb:` to install a local `.deb`.

## Examples

```yaml
- name: Hold a package
  bash.dpkg:
    name: nginx
    selection: hold

- name: Unhold it (selection install is the unhold)
  bash.dpkg:
    name: nginx
    selection: install
```

## Parameters

| Option | Type | Default (original) | Status |
|---|---|---|---|
| `name` | str | required | ✅ package known to dpkg; an unknown package fails with `not known to dpkg` |
| `selection` | str | required | ✅ `install`, `hold`, `deinstall`, `purge` |
| `use_sudo` | str | `auto` | ✅ repo-wide: `auto` (sudo -n if not root) / `true` / `false` |

The selection is only written when it differs from the current one (`dpkg --get-selections`), so the module is idempotent. Check mode reports `changed` without writing.

## Return values

Real output (harness, fake dpkg, `use_sudo: true`):

```json
{"changed": true, "failed": false, "msg": "Selection of hello changed from 'install' to 'hold'", "rc": 0,
 "selection_before": "install",
 "invocation": {"module_args": {"name": "hello", "selection": "hold", "use_sudo": "true"}}}
```

`selection_before` is the selection found before the change. Errors are valid JSON with `failed: true`, `rc: 1`.

## Sudoers

Only the write needs root; `dpkg --get-selections` runs as the calling user. The module executes exactly:

```
sudo -n dpkg --set-selections        # selection line "<name> <selection>" on stdin
```

```sudoers
deploy ALL=(root) NOPASSWD: /usr/bin/dpkg --set-selections
```

`dpkg-deb` and `dpkg -i`/`-r` are no longer used. **Warning:** a wildcard entry such as `dpkg *`, `apt-get *` or `install *` is effectively root-equivalent (dpkg runs maintainer scripts of arbitrary packages). The exact `--set-selections` entry above is narrower, but it still lets the user change the selection (hold, deinstall, purge) of any package, so treat it as a privileged grant.

## Limitations

- Setting a selection does not install, remove or purge anything by itself; it only changes what dpkg/apt will do next (`hold` is honoured immediately).
- `name` must be a single package name (no whitespace); wildcard names are not handled.

## Breaking changes

- `deb`, `state` and `force` removed (package installation moved out; use `bash.apt` `deb:`).
- `name` and `selection` are always required.
- An unknown package now fails with a clear message (before: the module aborted without JSON).
