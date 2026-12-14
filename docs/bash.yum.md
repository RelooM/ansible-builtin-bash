# bash.yum

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.yum` |
| **Distros** | 🔴 RHEL/CentOS |
| **Option coverage** | 27 of 28 options (96%) ([details](COVERAGE.md#bashyum)) |
| **Needs** | `bash`, coreutils, `dnf5`, `dnf` or legacy `yum`; `rpm` |
| **Test playbook** | [`playbooks/test_yum.yml`](../playbooks/test_yum.yml) |

Pure Bash replacement for `ansible.builtin.yum` (compared with its last real spec, ansible-core 2.16; current ansible-core redirects `yum` to `dnf`) (RHEL family: Fedora, RHEL, Alma, Rocky, CentOS, EL7 yum). Callable as `bash.yum:`. Privilege escalation is internal (`sudo -n`), no `become` needed. Queries (`rpm -q`, `list`, `group list`, `check-update`) run without sudo; only the transaction goes through sudo.

Unsupported options are rejected with `<option> is not supported yet (see docs/COVERAGE.md)` (failed=true, exit 1) instead of being ignored.

## Examples

```yaml
- bash.yum:
    name: [htop, jq]
    state: present

- bash.yum:
    name: htop
    state: latest              # installs when missing, upgrades when an update exists

- bash.yum:
    name: "@Development Tools"  # group; installed state is checked first
    state: present

- bash.yum:
    name: "*"
    state: latest
    security: true

- bash.yum:
    list: updates              # returns the list in `results`, never changes anything

- bash.yum:
    autoremove: true           # changed only when packages were actually removed
```

## Parameters

| Option | Type | Default (original) | Status |
|---|---|---|---|
| `name` (alias `pkg`) | list | `[]` | ✅ names, `name-version`, `"pkg >= 1.0"`, globs, `@group`; `.rpm` paths/URLs are always passed to the package manager |
| `state` | str | present | ✅ `present`/`installed`, `absent`/`removed`, `latest`. `absent` of a name that is only a provide (virtual name or file path, e.g. `wget` -> `wget2-wget` on Fedora 45) removes the providing packages, like the original module |
| `list` | str | - | ⚠ returns the output lines of `list <arg>` as strings in `results` (original module returns dicts) |
| `update_cache` (alias `expire-cache`) | bool | `false` | ✅ `makecache`; a failure now fails the task; never `changed` |
| `update_only` | bool | `false` | ✅ with `state: latest`, skip packages/groups that are not installed |
| `autoremove` | bool | `false` | ✅ may be used alone; `changed` only if the installed set changed. Like the original module, it also sets `clean_requirements_on_remove`: removals pass `--setopt=clean_requirements_on_remove=False` (`True` with `autoremove: true`), so by default only the named packages are removed, not their unneeded dependencies |
| `enablerepo`, `disablerepo` | list | `[]` | ✅ |
| `exclude` | list | `[]` | ✅ `--exclude=` |
| `disable_excludes` | str | - | ✅ |
| `disable_plugin`, `enable_plugin` | list | `[]` | ✅ |
| `disable_gpg_check` | bool | `false` | ✅ `--nogpgcheck` (only this option touches GPG) |
| `validate_certs` | bool | `true` | ✅ `false` -> `--setopt=sslverify=0` (no longer disables GPG checks) |
| `sslverify` | bool | `true` | ✅ `false` -> `--setopt=sslverify=0` |
| `skip_broken` | bool | `false` | ✅ `--skip-broken` |
| `allow_downgrade` | bool | `false` | ⚠ dnf5 only (`--allow-downgrade`); with dnf4/yum: ⏳ not supported yet |
| `download_only`, `download_dir` | bool, str | `false`, - | ✅ `--downloadonly`, `--downloaddir=`; `changed` stays false for downloads |
| `cacheonly` | bool | `false` | ✅ `-C` |
| `conf_file` | str | - | ✅ `-c` (absolute path) |
| `installroot` | str | `/` | ✅ `--installroot=` (rpm queries use `--root`) |
| `releasever` | str | - | ✅ |
| `security`, `bugfix` | bool | `false` | ✅ on install/upgrade; rejected for `state: absent` |
| `install_weak_deps` | bool | `true` | ⚠ `false` -> `--setopt=install_weak_deps=False`; ignored on legacy yum (EL7) |
| `use_backend` | str | `auto` | ⚠ `auto` picks dnf5, then dnf, then `yum`; `dnf`/`dnf4`/`yum4` -> `dnf`; `dnf5` -> `dnf5`; `yum` = `auto` |
| `lock_timeout` | int | `30` | ⏳ not supported yet (dnf has no lock-wait option; it waits for the lock by itself) |
| `install_repoquery` | bool | `true` | n/a for bash modules (accepted, ignored) |
| `use_sudo` | str | `auto` | ✅ repo-wide: `auto` (sudo -n if not root) / `true` / `false` |

## How `changed` is decided

Before and after each transaction the module compares the installed set (`rpm -qa`, sorted, hashed); `changed` is true only when it differs. This is locale independent and does not parse dnf output. In check mode nothing is run: `present`/`absent` predict from `rpm -q`, `latest` from `check-update` (exit 100), `autoremove` from `repoquery --unneeded`.

## Return values

Real output of `name: htop, state: latest, use_sudo: true` (harness with fake `yum`/`rpm`):

```json
{"changed": true, "failed": false, "msg": "yum: changes applied", "rc": 0,
 "results": ["install htop: changed"],
 "invocation": {"module_args": {"name": ["htop"], "state": "latest", "use_sudo": true}}}
```

`stdout` / `stderr` carry the package manager output when present. Failures are valid JSON with `failed: true`, `rc` = exit code of the failing command (or 1), and the (stderr) message.

## Sudoers

Exactly what the module runs through `sudo -n` (the flags you set are inserted between `-y` and the sub-command; `-y` always comes right after the binary):

```
sudo -n dnf -y [flags] install <pkgs>
sudo -n dnf -y [flags] upgrade [<pkgs>]
sudo -n dnf -y [flags] remove <pkgs>
sudo -n dnf -y [flags] autoremove
sudo -n dnf -y [flags] makecache
sudo -n dnf -y [flags] group install|upgrade|remove <group>
```

```sudoers
deploy ALL=(root) NOPASSWD: /usr/bin/dnf -y * install *, /usr/bin/dnf -y * remove *, /usr/bin/dnf -y * upgrade *
```

**Warning:** package-manager wildcards (`install *`, `dnf *`) are effectively root-equivalent: the manager runs scriptlets of arbitrary RPMs and `--setopt`/`-c` can point at a hostile configuration or repository. Because of the `-y [flags]` ordering a restrictive sudoers entry cannot pin the exact argv. Grant it only to accounts you would trust with root.

## Limitations

- `dnf5` differs from dnf4 in some option spellings (`--nogpgcheck`, `--downloaddir`); only the dnf4 spellings plus `--allow-downgrade` for dnf5 are emitted. Verified with fake command harnesses, not on a Fedora 41+ host.
- Group installed-check greps `group list --installed <group>` for the group name; environment groups (`@^env`) are not handled specially.
- `.rpm` paths and URLs are always handed to the package manager; `changed` still comes from the installed-set comparison.
- `lock_timeout` and the other options of the original module not listed as supported are rejected, never ignored.

## Validation

Arguments are validated before any host access; failures are valid JSON with `failed: true` and exit 1: unknown parameters (`Unsupported parameter(s): ...`), a package spec or `list` starting with `-`, bad `state`/`use_backend`/`use_sudo`, non-boolean booleans, relative `conf_file`/`installroot`/`download_dir`, `security`/`bugfix` with `state: absent`, and none of `name`, `list`, `update_cache`, `autoremove` given.

## Breaking changes

- The package-manager exit status is honoured; a failed transaction now fails the task (before, the status was swallowed and groups were always considered installed).
- `state: latest` installs missing packages and only upgrades when an update exists; `autoremove` is no longer always `changed`.
- `validate_certs: false` no longer implies `disable_gpg_check`; it sets `sslverify=0`. `sslverify` works.
- `lock_timeout` no longer maps to the network `timeout` setopt; it is rejected as not supported yet.
- `allow_downgrade` no longer emits the invalid `--setopt=allow_downgrade=True`.
- `update_cache` failure fails the task.
- `allowerasing` and `nobest` were removed (they do not exist in the yum 2.16 spec; use `bash.dnf` for them).
- `use_backend: dnf5|dnf4|yum4` are honoured (before they fell back to auto-detection); `use_backend: yum` means `auto`. On a legacy yum (EL7) the dnf-only `install_weak_deps` is silently not applied.
- In the sudoers lines `dnf` is `yum` on a legacy yum host.
