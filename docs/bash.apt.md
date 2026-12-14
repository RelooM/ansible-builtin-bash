# bash.apt

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.apt` |
| **Distros** | 🟢 Debian/Ubuntu |
| **Option coverage** | 18 of 24 options (75%) ([details](COVERAGE.md#bashapt)) |
| **Needs** | `bash`, coreutils, `apt`, `dpkg-query`, `sed` |
| **Test playbook** | [`playbooks/test_apt.yml`](../playbooks/test_apt.yml) |

Pure Bash replacement for `ansible.builtin.apt` (Debian, Ubuntu and other apt systems). Callable as `bash.apt:`. Privilege escalation is internal (`sudo -n`), no `become` needed. Reading and simulating (`dpkg-query`, `apt -s`, `stat`) runs without sudo; only the real transaction goes through sudo.

Original module: `ansible.builtin.apt`. Unsupported options are rejected with `<option> is not supported yet (see docs/COVERAGE.md)` (failed=true, exit 1) instead of being ignored.

## Examples

```yaml
- bash.apt:
    name: [curl, jq]
    state: present
    update_cache: true
    cache_valid_time: 3600      # only refresh when older than an hour

- bash.apt:
    name: nginx=1.24.0-2ubuntu7   # idempotent: compared with the installed version
    state: present

- bash.apt:
    name: openssl
    state: latest               # installs when missing, upgrades when newer

- bash.apt:
    upgrade: dist               # no / yes / safe / full / dist
    autoremove: true

- bash.apt:
    deb: /tmp/foo_1.0_amd64.deb # skipped when that exact version is installed
```

## Parameters

| Option | Type | Default (original) | Status |
|---|---|---|---|
| `name` (aliases `pkg`, `package`) | list | - | ✅ specs `pkg`, `pkg=version`, globs (decided by `apt -s`) |
| `state` | str | `present` | ⚠ `present`, `absent`, `latest`; `build-dep`, `fixed` ⏳ |
| `update_cache` (alias `update-cache`) | bool | - | ✅ |
| `cache_valid_time` | int | `0` | ✅ implies `update_cache`; age = mtime of `/var/lib/apt/periodic/update-success-stamp`, else `/var/lib/apt/lists` |
| `upgrade` | str | `no` | ✅ `no`, `yes`, `safe` (`upgrade`), `full`, `dist` (`dist-upgrade`); YAML `true`/`false` map to `yes`/`no` |
| `deb` | path | - | ⚠ absolute local path only; URLs ⏳ |
| `autoremove` | bool | `false` | ✅ may be used alone; `changed` only when `apt -s autoremove` lists removals |
| `purge` | bool | `false` | ✅ |
| `only_upgrade` | bool | `false` | ✅ `install --only-upgrade`; packages that are not installed are skipped |
| `fail_on_autoremove` | bool | `false` | ✅ `--no-remove` on install/upgrade (not for `absent`) |
| `force_apt_get` | bool | `false` | ✅ (default backend is `apt`, else `apt-get`) |
| `default_release` (alias `default-release`) | str | - | ✅ `-t` |
| `install_recommends` (alias `install-recommends`) | bool | unset | ✅ unset = apt default, else `--install-recommends` / `--no-install-recommends` |
| `allow_unauthenticated` (alias `allow-unauthenticated`) | bool | `false` | ✅ |
| `allow_downgrade` (aliases `allow-downgrade`, `allow_downgrades`, `allow-downgrades`) | bool | `false` | ✅ `--allow-downgrades` |
| `allow_change_held_packages` | bool | `false` | ✅ |
| `dpkg_options` | str | `force-confdef,force-confold` | ✅ emitted as `-o Dpkg::Options::=--force-confdef` ... |
| `lock_timeout` | int | `60` | ✅ `-o DPkg::Lock::Timeout=N` |
| `auto_install_module_deps` | bool | `true` | n/a for bash modules (accepted, ignored) |
| `autoclean`, `clean`, `force`, `policy_rc_d`, `update_cache_retries`, `update_cache_retry_max_delay` | | | ⏳ not supported yet |
| `use_sudo` | str | `auto` | ✅ repo-wide: `auto` (sudo -n if not root) / `true` / `false` |

## Return values

Real output of `name: hello` with `use_sudo: true` (fake apt, harness):

```json
{"changed": true, "failed": false, "msg": "apt: changes applied", "rc": 0, "cache_updated": false,
 "results": ["Installed: hello"],
 "invocation": {"module_args": {"name": ["hello"], "use_sudo": true}}}
```

`results` lists what was done per step, `stdout`/`stderr` carry the apt output (when present), `cache_updated` says whether `apt update` ran. A cache refresh on its own (no `name`, `deb`, `upgrade`, `autoremove`) reports `changed: true`, as the original module does. Check mode simulates with `apt -s`, so `changed` is predicted accurately and nothing is installed.

## Sudoers

Everything below is exactly what the module executes through `sudo -n` (flags depend on the options you set; `apt` is replaced by `apt-get` with `force_apt_get`):

```
DEBIAN_FRONTEND=noninteractive DEBIAN_PRIORITY=critical apt -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold -o DPkg::Lock::Timeout=60 install <pkgs>
DEBIAN_FRONTEND=noninteractive DEBIAN_PRIORITY=critical apt -y <same -o options> remove|purge <pkgs>
DEBIAN_FRONTEND=noninteractive DEBIAN_PRIORITY=critical apt -y <same -o options> update
DEBIAN_FRONTEND=noninteractive DEBIAN_PRIORITY=critical apt -y <same -o options> upgrade|dist-upgrade [--no-remove]
DEBIAN_FRONTEND=noninteractive DEBIAN_PRIORITY=critical apt -y <same -o options> autoremove [--purge]
```

The two variables are given to sudo as `NAME=value` arguments (`sudo -n DEBIAN_FRONTEND=noninteractive DEBIAN_PRIORITY=critical apt ...`), because `env_reset` drops them from the caller's environment. They keep apt, debconf and needrestart from opening a dialog (the original module sets the same `APT_ENV_VARS`). The command sudo runs is still `apt`/`apt-get`. A rule that grants `ALL` allows the variables. A rule that names commands must allow them too, with `env_keep` or the `SETENV:` tag, or sudo refuses with "sorry, you are not allowed to set the following environment variables". When running as root without sudo, the module sets the variables itself.

```sudoers
Defaults!/usr/bin/apt, /usr/bin/apt-get env_keep += "DEBIAN_FRONTEND DEBIAN_PRIORITY"
deploy ALL=(root) NOPASSWD: /usr/bin/apt -y -o * install *, /usr/bin/apt -y -o * remove *, /usr/bin/apt -y -o * update
```

**Warning:** package-manager wildcards (`install *`, `apt *`, `apt-get *`) are effectively root-equivalent: apt can install any package (including a crafted `.deb` with maintainer scripts), and `-o` accepts arbitrary configuration (for example `-o APT::Update::Pre-Invoke::=...`). Only grant them to accounts you would trust with root. A restrictive sudoers entry cannot pin the option order the module builds.

## Limitations

- `apt` prints "WARNING: apt does not have a stable CLI interface" on stderr; use `force_apt_get: true` to avoid it.
- Change detection for `latest`, `upgrade`, `autoremove` and glob specs reads `Inst`/`Remv`/`Purg` lines of `apt -s`; the simulation runs as the calling user and needs readable apt lists.
- `pkg=version` is compared with the installed version (`dpkg-query`); a version glob (`pkg=1.2*`) is accepted.
- `dpkg_options` accepts only `[A-Za-z0-9_,-]`.
- `deb` is skipped only when `dpkg-deb -f` can read Package/Version and that exact version is installed.

## Validation

Arguments are validated before any host access; every failure is valid JSON with `failed: true` and exit 1: unknown parameters (`Unsupported parameter(s): ...`), a package name starting with `-`, bad `state`/`upgrade`/`use_sudo`, non-boolean booleans, non-integer `cache_valid_time`/`lock_timeout`, relative `deb`, whitespace in package names, and none of `name`, `deb`, `update_cache`, `upgrade`, `autoremove` given.

## Breaking changes (vs. the previous version of this module)

- `dpkg_options` default is now `force-confdef,force-confold`; the option now produces valid apt syntax.
- `lock_timeout` is honoured (default 60); `policy_rc_d`, `autoclean`, `clean`, `force`, `update_cache_retries*` fail with "not supported yet".
- `state: latest` installs missing packages and upgrades outdated ones; `only_upgrade` now works.
- `upgrade: no` is accepted; `upgrade` reports `changed` only when something would be upgraded.
- `state: build-dep|fixed` fail with "not supported yet"; `autoremove` works standalone and reports real changes.
- `install_recommends: true` now passes `--install-recommends` explicitly (unset keeps the apt default).
- `update_cache: true` combined with `cache_valid_time` updates only when the cache is older; a refresh alone is `changed: true`.
- `deb` URLs are rejected; an already installed identical version is no longer reinstalled.
