# Changelog

## Unreleased

This release aligns every module with the Ansible module it mirrors (its "brother"). Options that are not implemented now fail with `<option> is not supported yet (see docs/COVERAGE.md)` (a single unsupported choice value: `<option>=<value> is not supported yet ...`) instead of being silently ignored; the per-option status is in [docs/COVERAGE.md](docs/COVERAGE.md). Options that never existed in the brother were removed and now fail with `Unsupported parameter(s): <name>`. Every module's output carries `invocation.module_args`. Each module doc has the details.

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
- `acquire_*` options renamed to the brother names (`by_hash`, `check_date`, `check_valid_until`, `date_max_future`, `pdiffs`, `languages`, `allow_insecure`, `allow_weak`, `allow_downgrade_to_insecure`).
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
- Many brother options are not supported yet (`insertafter`, `insertbefore`, `backrefs`, `backup`, `validate`, ownership options, ...).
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
- `permanent` and `immediate` default to `false`; when `permanent` is not true, `immediate` is switched on (as in the brother), so neither set means runtime only.
- `offline` requires `permanent: true` (brother message). `firewall-offline-cmd` is used only when the daemon is not running, and only then is `immediate` dropped; with a running daemon `offline` + `immediate` behaves like the online path.
- `firewall-cmd --state` is retried through `sudo -n` when `use_sudo` is `auto` or `true` (polkit denies it for non-root, which was reported as "firewalld is not running"). The daemon counts as down only for rc 252 or output "not running"; any other `--state` failure is reported with its real message.
- Deviation: with `permanent: true`, `offline: false` and the daemon down the module fails; see docs/COVERAGE.md.
- `state` is required (`enabled` or `disabled`); `present`/`absent` are not supported yet.
- `masquerade`/`icmp_block_inversion`: the value is combined with `state` as in the brother (`masquerade: false` + `state: enabled` disables it).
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
