# Changelog

## Unreleased

This release aligns every module with the Ansible module it mirrors (the "original module"). Options that are not implemented now fail with `<option> is not supported yet (see docs/COVERAGE.md)` (a single unsupported choice value: `<option>=<value> is not supported yet ...`) instead of being silently ignored; the per-option status is in [docs/COVERAGE.md](docs/COVERAGE.md). Options that never existed in the original module were removed and now fail with `Unsupported parameter(s): <name>`. Every module's output carries `invocation.module_args`. Each module doc has the details.

### Fedora 45 fixes

Fixes from a Fedora 45 QA run (dnf5 5.4, rpm 6.1, systemd 262, sudo 1.9.17).

**Fixed**

- **All modules: sudo could corrupt the JSON result.** On Fedora 45, `pam_systemd` in sudo's PAM stack writes OSC 3008 terminal sequences (`ESC ]3008;start=...;comm=sudo;...;type=session ESC \` and `...;end=...`) to sudo's stdout when that is a tty and `TERM` is not `dumb`. Ansible runs modules on a pty, so every `sudo -n` call whose stdout was not captured wrote these bytes next to the JSON. Run as a non-root user, `bash.sysctl`, `bash.lineinfile`, `bash.get_url` and `bash.yum_repository` failed with "Module result deserialization failed: No start of json char found". Every module now runs its body in a background subshell whose stdout is `/dev/null`. The body appends the JSON result to a private temp file, and the parent shell waits for it and prints it with a builtin. No child process inherits Ansible's stdout any more: nothing a child prints can reach the result, and a daemon started by a module (for example through `bash.service` or `bash.systemd`) cannot keep the task's stdout open. Stderr (fd 2), and stdin (fd 0) under `ssh -tt`, are still the pty, the same as before. The parent removes the temp file on exit and, on HUP, INT or TERM, stops the body and exits with 129, 130 or 143. If the body leaves no result (for example a full disk, or an exit without `emit_result`), more than one result, or something that is not a JSON object, the parent prints `{"failed": true, ...}` with "module produced no result", "multiple results" or "an invalid result" and exits non-zero. Root runs with the default `use_sudo=auto` were not affected, because they do not call sudo. The args bridge is unchanged.
- **dnf / yum: `state: absent` of a name that is only a provide** (a virtual name or a file path, e.g. `wget`, which is provided by `wget2-wget` on Fedora 45) now removes the providing packages, as the original module does. Before, the name was passed to `dnf5 remove`, which does not match provides ("No packages to remove"), and the task reported `changed: false` with the package still installed. `present` and `latest` were already consistent with the original module.
- **dnf / yum: removals keep unneeded dependencies unless `autoremove: true`**, as in the original module, which sets `clean_requirements_on_remove = autoremove` (`modules/dnf5.py`, `module_utils/_embed/dnf.py`). `remove` and `group remove` now pass `--setopt=clean_requirements_on_remove=False`, or `True` with `autoremove: true`. Before, the dnf default (`true`) also removed dependencies that nothing else needed. Example: removing `wget2-wget` on Fedora 45 also removed `wget2`, `wget2-libs` and `gnutls-dane`. The check-mode "would run" message now shows the full command, including these options.
- **dnf / yum / apt: a package spec starting with `-` is rejected** with `name must not start with '-' (it would be read as an option); got '<spec>'` (dnf/yum: also `list`). Before, it was passed to rpm, dnf or apt-get, which read it as an option.

**Tests and docs**

- `test_dnf.yml` / `test_yum.yml` use `ed` as the test package instead of `wget`. On Fedora 45 `wget` is only a provide of `wget2-wget`, so `rpm -q wget` reported it as not installed, and the test left `wget2` behind. Their cleanup removes the test packages with `autoremove: true` when the host had no unneeded packages before the test, so the dependencies the test pulled in go too.
- `test_rpm_key.yml` checks the gpg-pubkey VERSION of RPM 4 (last 8 hex digits of the key ID) and of RPM 6 (full fingerprint). The cleanup tries `rpmkeys --delete <fingerprint>` before `rpm --erase`. `bash.rpm_key` already handled both formats; it is now tested on RPM 6.
- README: Fedora 45 added to "Tested on".

### apt

**Fixed**

- **apt could hang on a dialog.** `bash.apt` did not set `DEBIAN_FRONTEND`, and `sudo`'s `env_reset` drops it from the caller's environment anyway. On Ubuntu 24.04 with a pending kernel upgrade, needrestart's apt hook (`apt-pinvoke`) opened a whiptail "Pending kernel upgrade" dialog under `sudo -n apt ... install hello`, and the task hung until it was killed. Every apt run now gets `DEBIAN_FRONTEND=noninteractive DEBIAN_PRIORITY=critical`, as in the original module's `APT_ENV_VARS` (`modules/apt.py`). Through sudo they are passed as `sudo -n DEBIAN_FRONTEND=noninteractive DEBIAN_PRIORITY=critical apt ...`, so the command sudo runs is still `apt`/`apt-get`. needrestart honours `DEBIAN_FRONTEND=noninteractive` (no dialog; interactive restart mode becomes list-only). `NEEDRESTART_MODE` is not set, as in the original module, so the system's needrestart configuration still decides about service restarts. The check-mode message shows the two variables.

**BREAKING for restrictive sudoers**

- With a sudoers rule that names the apt commands (not `ALL`), sudo now refuses with "sorry, you are not allowed to set the following environment variables: DEBIAN_FRONTEND, DEBIAN_PRIORITY" unless the rule allows them. Add `Defaults!/usr/bin/apt, /usr/bin/apt-get env_keep += "DEBIAN_FRONTEND DEBIAN_PRIORITY"` or tag the rule `SETENV:` (see [docs/bash.apt.md](docs/bash.apt.md#sudoers)). Rules granting `ALL` are not affected.

### Behaviour changes in all modules

- JSON output: control characters other than newline, carriage return and tab (0x01-0x1f, 0x7f) in strings are now escaped as `\u00XX`. Before they were written raw, which made the output invalid JSON.

### BREAKING changes per module

**apt**
- `dpkg_options` defaults to `force-confdef,force-confold` and is passed in the correct `-o Dpkg::Options::=--...` form.
- `lock_timeout` is applied (`-o DPkg::Lock::Timeout=N`).
- `policy_rc_d`, `autoclean`, `clean`, `force`, `update_cache_retries`, `update_cache_retry_max_delay`, `state=build-dep`, `state=fixed` and `deb` URLs are not supported yet.
- `state=latest` installs missing packages and upgrades outdated ones; `only_upgrade` works.
- `fail_on_autoremove` passes `--no-remove`; `autoremove` works standalone.
- `upgrade` accepts `no`/`yes`/`safe`/`full`/`dist`.
- `cache_valid_time` implies `update_cache`.
- `install_recommends: true` passes `--install-recommends`.

**dnf / yum**
- A failed transaction now fails the task.
- `state=latest` installs missing packages.
- `validate_certs: false` sets `sslverify=0` and no longer disables GPG checks.
- `lock_timeout` is not supported yet.
- `allow_downgrade` works with dnf5 only.
- Group handling fixed.
- dnf: `best` added. yum: `allowerasing` and `nobest` removed (they are not in the 2.16 `yum` spec; use `bash.dnf`).

**dpkg**
- `deb`, `state` and `force` removed (install a `.deb` with `bash.apt` `deb:`).
- `name` and `selection` are required.

**deb822_repository**
- `acquire_*` options renamed to the original names (`by_hash`, `check_date`, `check_valid_until`, `date_max_future`, `pdiffs`, `languages`, `allow_insecure`, `allow_weak`, `allow_downgrade_to_insecure`).
- `exclude`, `include`, `inrelease_path`, `targets` and `trusted` are not supported yet.
- A URL or inline `signed_by` key is installed into `/etc/apt/keyrings`.
- The `.sources` file is rewritten exactly from the supplied options.
- `components` is required unless every suite is a flat path.

**subscription_manager**
- Password authentication through sudo is refused (use `activationkey` and `org_id`).
- `pool` renamed to `pool_ids`; `repos` removed.
- `server_insecure` and the other server/proxy/consumer options are not supported yet.
- The output key is `module_args`.

**lineinfile**
- `regexp` is canonical (`regex` is an alias).
- `regexp` with `line` replaces the last match in place.
- `state=absent` on a missing file is `changed: false`.
- An empty `line` is allowed.
- The output keys `rc` and `invocation.args` were removed.
- Many options of the original module are not supported yet (`insertafter`, `insertbefore`, `backrefs`, `backup`, `validate`, ownership options, ...).
- Lines are compared as strings. Before, awk compared numeric-looking lines as numbers (`010`, `1e1` and `10` counted as equal), so `state: absent` with `line: 10` could delete `010` and `1e1`.

**sysctl**
- Defaults are now `sysctl_file=/etc/sysctl.conf`, `sysctl_set=false`, `reload=true` (`sysctl -p` applies the whole file).
- Keys are written as `k=v`; `yes`/`no` become `1`/`0`.
- The parent directory is not created.

**known_hosts**
- `ssh-keygen` is required.
- The parent directory is not created.
- A comma-separated list in `name` is rejected.
- A changed key for the same host and type is replaced.

**yum_repository**
- `description` and one of `baseurl`/`mirrorlist`/`metalink` are required for `state=present`.
- No default for `enabled` or `gpgcheck`; keys are written only when given, as `key = value`.
- `repoid` and `async` removed; the `REPO_DIR` environment variable removed.

**get_url**
- `mode` has no default of `0644`.
- `tmp_dest` defaults to the directory of `dest`.
- Many options are not supported yet (`headers`, `timeout`, `url_username`, `backup`, ownership options, ...).

**rpm_key**
- `key_id` removed (use `key: <id>` with `state: absent`).
- `gpg` is required.
- The output key is `module_args`.

**reboot**
- `state`, `reboot`, `only_if_reboot_required` and `boot_time` removed.
- Controller-side options (`reboot_timeout`, `connect_timeout`, `post_reboot_delay`, `test_command`, `boot_time_command`) are not supported yet and cannot be implemented in a remote module.
- Uses `shutdown -r +N`, fails when the command fails, and does not wait for the host.
- Runs `shutdown -r -- +N <msg>`, so a `msg` that starts with `-` is no longer parsed as an option (sudoers rules must allow `shutdown -r -- +[0-9]* *`).

**systemd**
- `--force` is passed on every call when `force` is set.
- `state=enabled|disabled|masked|unmasked` removed (use `enabled:` / `masked:`).
- `scope=global` is not supported yet.

**service**
- `state` values `start`, `stop`, `restart`, `reload` removed; `reloaded` means reload.
- `daemon_reload` removed (use `bash.systemd`).
- The output key is `module_args`.

**user**
- `uid_range` removed.
- No `-N`: the user private group is created like `useradd` does by default.
- `password` is applied with `chpasswd -e` and masked in the output.

**group**
- `local` is not supported yet.
- `system` on an existing group no longer fails.

**hostname**
- `use` values `static`, `transient`, `pretty` and `both` removed.
- A `hostnamectl` failure fails the task.
- Output shape changed.

**timezone**
- The `timezone:` parameter was removed (use `name`).
- `hwclock` is not supported yet.

**debconf**
- `vtype` and `value` are required with `question` (no default `vtype=string`).
- `package` and `state` removed.
- The question must match exactly.
- Multi-line values are rejected.
- Passwords are masked.

**selinux**
- `policy` is required unless `state: disabled`.
- `booleans` removed.
- The config file is written with `tee`.

**firewalld**
- `permanent` and `immediate` default to `false`; when `permanent` is not true, `immediate` is switched on (as in the original module), so neither set means runtime only.
- `offline` requires `permanent: true` (message of the original module). `firewall-offline-cmd` is used only when the daemon is not running, and only then is `immediate` dropped; with a running daemon `offline` + `immediate` behaves like the online path.
- `firewall-cmd --state` is retried through `sudo -n` when `use_sudo` is `auto` or `true` (polkit denies it for non-root, which was reported as "firewalld is not running"). The daemon counts as down only for rc 252 or output "not running"; any other `--state` failure is reported with its real message.
- Deviation: with `permanent: true`, `offline: false` and the daemon down the module fails; see docs/COVERAGE.md.
- `state` is required (`enabled` or `disabled`); `present`/`absent` are not supported yet.
- `masquerade`/`icmp_block_inversion`: the value is combined with `state` as in the original module (`masquerade: false` + `state: enabled` disables it).
- `forward_port` removed.
- `offline` uses `firewall-offline-cmd`.

**iptables**
- `state` defaults to `present`.
- `ctstate`, `comment`, `match`, `ipv6`, `policy`, `flush` and `destination_ports` are implemented.
- A comma list in `destination_port` is rejected (use `destination_ports`).
- `action: insert` without `rule_num` inserts at position 1.
- `flush` and `policy` cannot be combined with rule options.
- `rule_num` is only valid with `action: insert`.
- `set` and `rule` removed.
