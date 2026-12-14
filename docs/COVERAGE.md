# Option coverage: bash.* modules vs. the original Ansible modules

This file lists, for every `bash.<name>` module, the options of the Ansible module it mirrors (the "original module") and what the bash module does with each one. It is the target of the `<option> is not supported yet (see docs/COVERAGE.md)` error: a module **fails** when it is given an option of the original module it does not implement, it never silently ignores it.

Legend:

| status | meaning |
|---|---|
| ✅ supported | implemented; behaves like the original module (see the note for details) |
| ⚠ partial | implemented with a different default, narrower input or different semantics (the note says how) |
| ⏳ not supported yet | the module fails with `<option> is not supported yet (see docs/COVERAGE.md)` (a single unsupported choice is reported as `<option>=<value> is not supported yet ...`) |
| n/a for bash | accepted and ignored on purpose: the option only concerns the Python implementation (for example installing `python-apt`) |

`use_sudo` is specific to this repository (it has no original module) and is not counted. Aliases are listed in the module docs. Options that exist only in the earlier versions of the bash modules (not in the original module) were removed; they now fail with `Unsupported parameter(s): <name>` (see CHANGELOG.md).

How the statuses were derived: the option lists of the original modules come from `ansible-doc -j` (ansible-core 2.22.1) or from the collection sources (community.general 14.1.0, ansible.posix 2.2.2); `yum` uses the ansible-core 2.16 spec because 2.22 redirects `yum` to `dnf`. The ⏳ column was produced by running every option of the original module through the module in check mode (`use_sudo=false`): each ⏳ option is rejected with the message above and each other option is accepted. ✅/⚠/n/a come from the status column of the module docs.

## Summary

| module | original module | source | ✅ | ⚠ | ⏳ | n/a | total | usable (✅+⚠) |
|---|---|---|--:|--:|--:|--:|--:|--:|
| [`bash.apt`](bash.apt.md) | `ansible.builtin.apt` | ansible-core 2.22.1 | 16 | 2 | 6 | 1 | 25 | 18/24 (75%) |
| [`bash.dnf`](bash.dnf.md) | `ansible.builtin.dnf` | ansible-core 2.22.1 | 26 | 4 | 1 | 0 | 31 | 30/31 (97%) |
| [`bash.yum`](bash.yum.md) | `ansible.builtin.yum` | ansible-core 2.16 spec | 23 | 4 | 1 | 1 | 29 | 27/28 (96%) |
| [`bash.dpkg`](bash.dpkg.md) | `ansible.builtin.dpkg_selections` | ansible-core 2.22.1 | 2 | 0 | 0 | 0 | 2 | 2/2 (100%) |
| [`bash.deb822_repository`](bash.deb822_repository.md) | `ansible.builtin.deb822_repository` | ansible-core 2.22.1 | 19 | 0 | 5 | 1 | 25 | 19/24 (79%) |
| [`bash.debconf`](bash.debconf.md) | `ansible.builtin.debconf` | ansible-core 2.22.1 | 5 | 0 | 0 | 0 | 5 | 5/5 (100%) |
| [`bash.systemd`](bash.systemd.md) | `ansible.builtin.systemd_service` | ansible-core 2.22.1 | 7 | 1 | 1 | 0 | 9 | 8/9 (89%) |
| [`bash.service`](bash.service.md) | `ansible.builtin.service` | ansible-core 2.22.1 | 3 | 0 | 5 | 0 | 8 | 3/8 (38%) |
| [`bash.user`](bash.user.md) | `ansible.builtin.user` | ansible-core 2.22.1 | 16 | 1 | 23 | 0 | 40 | 17/40 (42%) |
| [`bash.group`](bash.group.md) | `ansible.builtin.group` | ansible-core 2.22.1 | 6 | 0 | 3 | 0 | 9 | 6/9 (67%) |
| [`bash.hostname`](bash.hostname.md) | `ansible.builtin.hostname` | ansible-core 2.22.1 | 1 | 1 | 0 | 0 | 2 | 2/2 (100%) |
| [`bash.timezone`](bash.timezone.md) | `community.general.timezone` | community.general 14.1.0 | 1 | 0 | 1 | 0 | 2 | 1/2 (50%) |
| [`bash.reboot`](bash.reboot.md) | `ansible.builtin.reboot` | ansible-core 2.22.1 | 1 | 1 | 7 | 0 | 9 | 2/9 (22%) |
| [`bash.sysctl`](bash.sysctl.md) | `ansible.posix.sysctl` | ansible.posix 2.2.2 | 7 | 0 | 0 | 0 | 7 | 7/7 (100%) |
| [`bash.tuned`](bash.tuned.md) | none | own spec | 2 | 0 | 0 | 0 | 2 | 2/2 (100%) |
| [`bash.firewalld`](bash.firewalld.md) | `ansible.posix.firewalld` | ansible.posix 2.2.2 | 13 | 1 | 4 | 0 | 18 | 14/18 (78%) |
| [`bash.selinux`](bash.selinux.md) | `ansible.posix.selinux` | ansible.posix 2.2.2 | 3 | 0 | 1 | 0 | 4 | 3/4 (75%) |
| [`bash.iptables`](bash.iptables.md) | `ansible.builtin.iptables` | ansible-core 2.22.1 | 25 | 2 | 19 | 0 | 46 | 27/46 (59%) |
| [`bash.rpm_key`](bash.rpm_key.md) | `ansible.builtin.rpm_key` | ansible-core 2.22.1 | 4 | 0 | 0 | 0 | 4 | 4/4 (100%) |
| [`bash.yum_repository`](bash.yum_repository.md) | `ansible.builtin.yum_repository` | ansible-core 2.22.1 | 39 | 0 | 9 | 0 | 48 | 39/48 (81%) |
| [`bash.subscription_manager`](bash.subscription_manager.md) | `community.general.redhat_subscription` | community.general 14.1.0 | 7 | 3 | 16 | 0 | 26 | 10/26 (38%) |
| [`bash.known_hosts`](bash.known_hosts.md) | `ansible.builtin.known_hosts` | ansible-core 2.22.1 | 4 | 1 | 0 | 0 | 5 | 5/5 (100%) |
| [`bash.get_url`](bash.get_url.md) | `ansible.builtin.get_url` | ansible-core 2.22.1 | 6 | 2 | 22 | 0 | 30 | 8/30 (27%) |
| [`bash.lineinfile`](bash.lineinfile.md) | `ansible.builtin.lineinfile` | ansible-core 2.22.1 | 6 | 1 | 15 | 0 | 22 | 7/22 (32%) |
| **total** | | | **242** | **24** | **139** | **3** | **408** | **266/405 (66%)** |

The reboot row counts the 5 controller-side options of `ansible.builtin.reboot` as ⏳ (they cannot be implemented in a remote module, see below). `tuned` has no original module; its two options are the module's own spec.

## Deliberate deviations

- **firewalld with the daemon down and `offline: false` fails.** The original module (`ansible.posix.firewalld`) detects a stopped daemon itself (module_utils `fw_offline`) and carries on with permanent-only operations, regardless of the `offline` option; it fails only for immediate actions (firewalld.py:934-935). Here a stopped daemon fails with "firewalld is not running" unless `offline: true` and `permanent: true` are given. The original module's module_utils file is not installed in the test environment, so this behaviour is taken from firewalld.py (l.920-935) and not re-checked against `module_utils/firewalld.py`.
- **dnf / yum: `autoremove` alone is accepted.** The original module requires one of `name`, `list`, `update_cache` ('one of the following is required: name, list, update_cache'); here `autoremove` also counts, and the error message lists all four.
- **dpkg = `dpkg_selections` only.** `bash.dpkg` sets package selections (`install`, `hold`, `deinstall`, `purge`). Installing a `.deb` is `bash.apt` with `deb:`; the former `deb`/`state`/`force` options of `bash.dpkg` were removed.
- **reboot controller-side options cannot be implemented.** `ansible.builtin.reboot` is an action plugin: `reboot_timeout`, `connect_timeout`, `post_reboot_delay`, `test_command` and `boot_time_command` make the *controller* wait and reconnect. A module that runs on the host being rebooted cannot do that, so they are rejected. `bash.reboot` runs `shutdown -r +N` and returns without waiting; follow it with `wait_for_connection`.
- **service and hostname are systemd-only.** `bash.service` always uses `systemctl` (`use`, `sleep`, `pattern`, `runlevel`, `arguments` are rejected); `bash.hostname` always uses `hostnamectl` (`use=` other than `systemd` is rejected).
- **yum is compared with the ansible-core 2.16 spec.** ansible-core 2.22 redirects `ansible.builtin.yum` to `dnf`, so there is no 2.22 spec. `allowerasing` and `nobest` are `dnf`-only and were removed from `bash.yum` (use `bash.dnf`).
- **tuned has no Ansible equivalent** (Ansible manages tuned only through the `fedora.linux_system_roles.tuned` role); its options are this repository's own design.
- **Required here, optional in the original module (stricter, never looser):** `bash.timezone` requires `name` (original: `name` or `hwclock`); `bash.debconf` requires `vtype` and `value` with `question`; `bash.selinux` requires `policy` unless `state: disabled`; `bash.firewalld` requires `state`; `bash.yum_repository` requires `description` and one of `baseurl`/`mirrorlist`/`metalink` for `state: present`.
- **Check mode** is assumed-change for some modules (see [How it works](how-it-works.md#check-mode)).

## Roadmap to full coverage

Options that fail with "not supported yet", most useful first (judged by how often they appear in real playbooks). Controller-side `reboot` options are listed last because they cannot be implemented in a remote module.

- **bash.apt** (6 options + partial values): `policy_rc_d`, `update_cache_retries`, `update_cache_retry_max_delay`, `autoclean`, `clean`, `force`; also values: `state=build-dep`, `state=fixed`, `deb=<url>`.
- **bash.dnf** (1 option + partial values): `lock_timeout`; also values: `allow_downgrade` on dnf4 (works on dnf5 only).
- **bash.yum** (1 option + partial values): `lock_timeout`; also values: `allow_downgrade` on legacy yum/dnf4 (works on dnf5 only).
- **bash.deb822_repository** (5 options): `trusted`, `targets`, `include`, `exclude`, `inrelease_path`.
- **bash.systemd** (1 option + partial values): `daemon_reexec`; also values: `scope=global`.
- **bash.service** (5 options): `sleep`, `arguments`, `pattern`, `runlevel`, `use`.
- **bash.user** (23 options): `update_password`, `password_lock`, `expires`, `generate_ssh_key`, `ssh_key_type`, `ssh_key_bits`, `ssh_key_file`, `ssh_key_comment`, `ssh_key_passphrase`, `umask`, `uid_min`, `uid_max`, `local`, `password_expire_max`, `password_expire_min`, `password_expire_warn`, `password_expire_account_disable`, `seuser`, `role`, `authorization`, `profile`, `login_class`, `hidden`.
- **bash.group** (3 options): `local`, `gid_min`, `gid_max`.
- **bash.hostname** (0 options + partial values): also values: `use=` other than `systemd`.
- **bash.timezone** (1 option): `hwclock`.
- **bash.reboot** (7 options): `reboot_command`, `search_paths`, `reboot_timeout`, `post_reboot_delay`, `connect_timeout`, `test_command`, `boot_time_command`.
- **bash.firewalld** (4 options + partial values): `port_forward`, `timeout`, `target`, `forward`; also values: `state=present` / `state=absent` (zone create/delete).
- **bash.selinux** (1 option): `update_kernel_param`.
- **bash.iptables** (19 options + partial values): `reject_with`, `limit`, `limit_burst`, `log_prefix`, `log_level`, `icmp_type`, `tcp_flags`, `syn`, `uid_owner`, `gid_owner`, `goto`, `match_set`, `match_set_flags`, `src_range`, `dst_range`, `set_dscp_mark`, `set_dscp_mark_class`, `numeric`, `chain_management`; also values: `ip_version=both`.
- **bash.yum_repository** (9 options): `owner`, `group`, `mode`, `attributes`, `selevel`, `serole`, `setype`, `seuser`, `unsafe_writes`.
- **bash.subscription_manager** (16 options): `syspurpose`, `consumer_name`, `consumer_type`, `consumer_id`, `environment`, `server_port`, `server_prefix`, `server_insecure`, `rhsm_baseurl`, `rhsm_repo_ca_cert`, `server_proxy_hostname`, `server_proxy_scheme`, `server_proxy_port`, `server_proxy_user`, `server_proxy_password`, `token`.
- **bash.get_url** (22 options + partial values): `timeout`, `headers`, `url_username`, `url_password`, `force_basic_auth`, `backup`, `owner`, `group`, `http_agent`, `client_cert`, `client_key`, `ciphers`, `decompress`, `unredirected_headers`, `use_netrc`, `use_gssapi`, `attributes`, `selevel`, `serole`, `setype`, `seuser`, `unsafe_writes`; also values: `checksum=<algo>:<url>`.
- **bash.lineinfile** (15 options): `insertafter`, `insertbefore`, `backrefs`, `backup`, `validate`, `owner`, `group`, `mode`, `encoding`, `attributes`, `selevel`, `serole`, `setype`, `seuser`, `unsafe_writes`.

## Per-module tables

### bash.apt

- Original module: `ansible.builtin.apt`
- Source: ansible-core 2.22.1
- Coverage: **16 supported, 2 partial, 6 not supported yet, 1 n/a** of 25 options; module doc: [docs/bash.apt.md](bash.apt.md)

| option | status | note |
|---|---|---|
| `allow_change_held_packages` | ✅ supported |  |
| `allow_downgrade` | ✅ supported | `--allow-downgrades` |
| `allow_unauthenticated` | ✅ supported |  |
| `auto_install_module_deps` | n/a for bash | accepted, ignored |
| `autoclean` | ⏳ not supported yet |  |
| `autoremove` | ✅ supported | may be used alone; `changed` only when `apt -s autoremove` lists removals |
| `cache_valid_time` | ✅ supported | implies `update_cache`; age = mtime of `/var/lib/apt/periodic/update-success-stamp`, else `/var/lib/apt/lists` |
| `clean` | ⏳ not supported yet |  |
| `deb` | ⚠ partial | absolute local path only; URLs ⏳ |
| `default_release` | ✅ supported | `-t` |
| `dpkg_options` | ✅ supported | emitted as `-o Dpkg::Options::=--force-confdef` ... |
| `fail_on_autoremove` | ✅ supported | `--no-remove` on install/upgrade (not for `absent`) |
| `force` | ⏳ not supported yet |  |
| `force_apt_get` | ✅ supported | default backend is `apt`, else `apt-get` |
| `install_recommends` | ✅ supported | unset = apt default, else `--install-recommends` / `--no-install-recommends` |
| `lock_timeout` | ✅ supported | `-o DPkg::Lock::Timeout=N` |
| `name` | ✅ supported | specs `pkg`, `pkg=version`, globs (decided by `apt -s`) |
| `only_upgrade` | ✅ supported | `install --only-upgrade`; packages that are not installed are skipped |
| `policy_rc_d` | ⏳ not supported yet |  |
| `purge` | ✅ supported |  |
| `state` | ⚠ partial | `present`, `absent`, `latest`; `build-dep`, `fixed` ⏳ |
| `update_cache` | ✅ supported |  |
| `update_cache_retries` | ⏳ not supported yet |  |
| `update_cache_retry_max_delay` | ⏳ not supported yet |  |
| `upgrade` | ✅ supported | `no`, `yes`, `safe` (`upgrade`), `full`, `dist` (`dist-upgrade`); YAML `true`/`false` map to `yes`/`no` |

### bash.dnf

- Original module: `ansible.builtin.dnf`
- Source: ansible-core 2.22.1
- Coverage: **26 supported, 4 partial, 1 not supported yet, 0 n/a** of 31 options; module doc: [docs/bash.dnf.md](bash.dnf.md)

| option | status | note |
|---|---|---|
| `allow_downgrade` | ⚠ partial | dnf5 only (`--allow-downgrade`); with dnf4/yum: ⏳ not supported yet |
| `allowerasing` | ✅ supported | `--allowerasing` |
| `autoremove` | ✅ supported | may be used alone; `changed` only if the installed set changed; removals pass `--setopt=clean_requirements_on_remove=<autoremove>` like the original module, so unneeded dependencies stay unless `autoremove: true` |
| `best` | ✅ supported | `true` -> `--best`, `false` -> `--nobest` |
| `bugfix` | ✅ supported | on install/upgrade; rejected for `state: absent` |
| `cacheonly` | ✅ supported | `-C` |
| `conf_file` | ✅ supported | `-c` (absolute path) |
| `disable_excludes` | ✅ supported |  |
| `disable_gpg_check` | ✅ supported | `--nogpgcheck` (only this option touches GPG) |
| `disable_plugin` | ✅ supported |  |
| `disablerepo` | ✅ supported |  |
| `download_dir` | ✅ supported | `--downloadonly`, `--downloaddir=`; `changed` stays false for downloads |
| `download_only` | ✅ supported | `--downloadonly`, `--downloaddir=`; `changed` stays false for downloads |
| `enable_plugin` | ✅ supported |  |
| `enablerepo` | ✅ supported |  |
| `exclude` | ✅ supported | `--exclude=` |
| `install_weak_deps` | ⚠ partial | `false` -> `--setopt=install_weak_deps=False`; ignored on legacy yum (EL7) |
| `installroot` | ✅ supported | `--installroot=` (rpm queries use `--root`) |
| `list` | ⚠ partial | returns the output lines of `list <arg>` as strings in `results` (original module returns dicts) |
| `lock_timeout` | ⏳ not supported yet | dnf has no lock-wait option; it waits for the lock by itself |
| `name` | ✅ supported | names, `name-version`, `"pkg >= 1.0"`, globs, `@group`; `.rpm` paths/URLs are always passed to the package manager |
| `nobest` | ✅ supported | `--nobest` |
| `releasever` | ✅ supported |  |
| `security` | ✅ supported | on install/upgrade; rejected for `state: absent` |
| `skip_broken` | ✅ supported | `--skip-broken` |
| `sslverify` | ✅ supported | `false` -> `--setopt=sslverify=0` |
| `state` | ✅ supported | `present`/`installed`, `absent`/`removed`, `latest`; `absent` of a name that is only a provide removes the providing packages (`rpm -q --whatprovides`), like the original module |
| `update_cache` | ✅ supported | `makecache`; a failure now fails the task; never `changed` |
| `update_only` | ✅ supported | with `state: latest`, skip packages/groups that are not installed |
| `use_backend` | ⚠ partial | `auto` picks dnf5, then dnf; `dnf`/`dnf4`/`yum4` -> `dnf`; `dnf5` -> `dnf5`; `yum` = `auto` |
| `validate_certs` | ✅ supported | `false` -> `--setopt=sslverify=0` (no longer disables GPG checks) |

### bash.yum

- Original module: `ansible.builtin.yum`
- Source: ansible-core 2.16 spec (2.22 redirects `yum` to `dnf`, so there is no 2.22 `yum` spec)
- Coverage: **23 supported, 4 partial, 1 not supported yet, 1 n/a** of 29 options; module doc: [docs/bash.yum.md](bash.yum.md)

| option | status | note |
|---|---|---|
| `use_backend` | ⚠ partial | `auto` picks dnf5, then dnf, then `yum`; `dnf`/`dnf4`/`yum4` -> `dnf`; `dnf5` -> `dnf5`; `yum` = `auto` |
| `name` | ✅ supported | names, `name-version`, `"pkg >= 1.0"`, globs, `@group`; `.rpm` paths/URLs are always passed to the package manager |
| `exclude` | ✅ supported | `--exclude=` |
| `list` | ⚠ partial | returns the output lines of `list <arg>` as strings in `results` (original module returns dicts) |
| `state` | ✅ supported | `present`/`installed`, `absent`/`removed`, `latest`; `absent` of a name that is only a provide removes the providing packages (`rpm -q --whatprovides`), like the original module |
| `enablerepo` | ✅ supported |  |
| `disablerepo` | ✅ supported |  |
| `conf_file` | ✅ supported | `-c` (absolute path) |
| `disable_gpg_check` | ✅ supported | `--nogpgcheck` (only this option touches GPG) |
| `skip_broken` | ✅ supported | `--skip-broken` |
| `update_cache` | ✅ supported | `makecache`; a failure now fails the task; never `changed` |
| `validate_certs` | ✅ supported | `false` -> `--setopt=sslverify=0` (no longer disables GPG checks) |
| `sslverify` | ✅ supported | `false` -> `--setopt=sslverify=0` |
| `update_only` | ✅ supported | with `state: latest`, skip packages/groups that are not installed |
| `installroot` | ✅ supported | `--installroot=` (rpm queries use `--root`) |
| `security` | ✅ supported | on install/upgrade; rejected for `state: absent` |
| `bugfix` | ✅ supported | on install/upgrade; rejected for `state: absent` |
| `allow_downgrade` | ⚠ partial | dnf5 only (`--allow-downgrade`); with dnf4/yum: ⏳ not supported yet |
| `enable_plugin` | ✅ supported |  |
| `disable_plugin` | ✅ supported |  |
| `releasever` | ✅ supported |  |
| `autoremove` | ✅ supported | may be used alone; `changed` only if the installed set changed; removals pass `--setopt=clean_requirements_on_remove=<autoremove>` like the original module, so unneeded dependencies stay unless `autoremove: true` |
| `disable_excludes` | ✅ supported |  |
| `download_only` | ✅ supported | `--downloadonly`, `--downloaddir=`; `changed` stays false for downloads |
| `lock_timeout` | ⏳ not supported yet | dnf has no lock-wait option; it waits for the lock by itself |
| `install_weak_deps` | ⚠ partial | `false` -> `--setopt=install_weak_deps=False`; ignored on legacy yum (EL7) |
| `download_dir` | ✅ supported | `--downloadonly`, `--downloaddir=`; `changed` stays false for downloads |
| `install_repoquery` | n/a for bash | accepted, ignored |
| `cacheonly` | ✅ supported | `-C` |

### bash.dpkg

- Original module: `ansible.builtin.dpkg_selections`
- Source: ansible-core 2.22.1
- Coverage: **2 supported, 0 partial, 0 not supported yet, 0 n/a** of 2 options; module doc: [docs/bash.dpkg.md](bash.dpkg.md)

| option | status | note |
|---|---|---|
| `name` | ✅ supported | package known to dpkg; an unknown package fails with `not known to dpkg` |
| `selection` | ✅ supported | `install`, `hold`, `deinstall`, `purge` |

### bash.deb822_repository

- Original module: `ansible.builtin.deb822_repository`
- Source: ansible-core 2.22.1
- Coverage: **19 supported, 0 partial, 5 not supported yet, 1 n/a** of 25 options; module doc: [docs/bash.deb822_repository.md](bash.deb822_repository.md)

| option | status | note |
|---|---|---|
| `allow_downgrade_to_insecure` | ✅ supported | `Allow-Insecure:`, `Allow-Weak:`, `Allow-Downgrade-To-Insecure:` |
| `allow_insecure` | ✅ supported | `Allow-Insecure:`, `Allow-Weak:`, `Allow-Downgrade-To-Insecure:` |
| `allow_weak` | ✅ supported | `Allow-Insecure:`, `Allow-Weak:`, `Allow-Downgrade-To-Insecure:` |
| `architectures` | ✅ supported | `Architectures:` |
| `by_hash` | ✅ supported | `By-Hash: yes/no` |
| `check_date` | ✅ supported | `Check-Date:` |
| `check_valid_until` | ✅ supported | `Check-Valid-Until:` |
| `components` | ✅ supported | required unless every suite is an exact path ending with `/` (then it must be omitted) |
| `date_max_future` | ✅ supported | `Date-Max-Future:` (seconds) |
| `enabled` | ✅ supported | `Enabled: yes/no`, written only when given |
| `exclude` | ⏳ not supported yet |  |
| `include` | ⏳ not supported yet |  |
| `inrelease_path` | ⏳ not supported yet |  |
| `install_python_debian` | n/a for bash | accepted, ignored |
| `languages` | ✅ supported | `Languages:` (space separated) |
| `mode` | ✅ supported | also re-applied when only the mode differs. Quote octal modes: an unquoted YAML `0644` arrives as the integer `420` and is applied as `0420` |
| `name` | ✅ supported | `[A-Za-z0-9._+-]+`; file `/etc/apt/sources.list.d/<name>.sources` |
| `pdiffs` | ✅ supported | `PDiffs:` |
| `signed_by` | ✅ supported | absolute keyring path (verbatim), fingerprint(s) (verbatim; apt resolves them in its trusted keyrings), inline armored key or `http(s)` URL (installed as `/etc/apt/keyrings/<name>.asc`, or `.gpg` if the key is binary) |
| `state` | ✅ supported | `present` / `absent` |
| `suites` | ✅ supported | required for `present` |
| `targets` | ⏳ not supported yet |  |
| `trusted` | ⏳ not supported yet |  |
| `types` | ✅ supported | `deb`, `deb-src` |
| `uris` | ✅ supported | required for `present` |

### bash.debconf

- Original module: `ansible.builtin.debconf`
- Source: ansible-core 2.22.1
- Coverage: **5 supported, 0 partial, 0 not supported yet, 0 n/a** of 5 options; module doc: [docs/bash.debconf.md](bash.debconf.md)

| option | status | note |
|---|---|---|
| `name` | ✅ supported | package that owns the question |
| `question` | ✅ supported | the **full** question name as shown by `debconf-show` (e.g. `locales/default_environment_locale`); compared exactly (no substring match). Omitted: the module only reports the package's current values (`current`), `changed: false` |
| `unseen` | ✅ supported | `debconf-set-selections -u` |
| `value` | ✅ supported | (alias `answer`) required with `question`; single line (multi-line values are rejected, they would inject extra selections). `vtype: boolean` accepts true/false/yes/no and sends `true`/`false` |
| `vtype` | ✅ supported | `boolean`, `error`, `multiselect`, `note`, `password`, `seen`, `select`, `string`, `text`, `title`. **Required together with `question` and `value`** (no default; previously defaulted to `string`) |

### bash.systemd

- Original module: `ansible.builtin.systemd_service`
- Source: ansible-core 2.22.1
- Coverage: **7 supported, 1 partial, 1 not supported yet, 0 n/a** of 9 options; module doc: [docs/bash.systemd.md](bash.systemd.md)

| option | status | note |
|---|---|---|
| `daemon_reexec` | ⏳ not supported yet |  |
| `daemon_reload` | ✅ supported | runs first, always reports `changed` |
| `enabled` | ✅ supported | `systemctl enable`/`disable` (exit 0 of `is-enabled` counts as enabled) |
| `force` | ✅ supported | `--force` on every systemctl call (overwrites symlinks on enable/mask) |
| `masked` | ✅ supported | `systemctl mask`/`unmask` |
| `name` | ✅ supported | no whitespace; required unless only `daemon_reload` is given |
| `no_block` | ✅ supported | `--no-block` |
| `scope` | ⚠ partial | `system`, `user`; `global` ⏳ (`scope=global is not supported yet ...`) |
| `state` | ✅ supported | `started`, `stopped`, `restarted`, `reloaded` |

### bash.service

- Original module: `ansible.builtin.service`
- Source: ansible-core 2.22.1
- Coverage: **3 supported, 0 partial, 5 not supported yet, 0 n/a** of 8 options; module doc: [docs/bash.service.md](bash.service.md)

| option | status | note |
|---|---|---|
| `arguments` | ⏳ not supported yet |  |
| `enabled` | ✅ supported | `systemctl enable`/`disable` |
| `name` | ✅ supported | no whitespace |
| `pattern` | ⏳ not supported yet |  |
| `runlevel` | ⏳ not supported yet |  |
| `sleep` | ⏳ not supported yet |  |
| `state` | ✅ supported | `started`, `stopped`, `restarted`, `reloaded` |
| `use` | ⏳ not supported yet | always systemd |

### bash.user

- Original module: `ansible.builtin.user`
- Source: ansible-core 2.22.1
- Coverage: **16 supported, 1 partial, 23 not supported yet, 0 n/a** of 40 options; module doc: [docs/bash.user.md](bash.user.md)

| option | status | note |
|---|---|---|
| `append` | ✅ supported | only adds missing groups; idempotent |
| `authorization` | ⏳ not supported yet |  |
| `comment` | ✅ supported | no `:` |
| `create_home` | ✅ supported | `-m` / `-M` |
| `expires` | ⏳ not supported yet |  |
| `force` | ✅ supported | `userdel -f` |
| `generate_ssh_key` | ⏳ not supported yet |  |
| `group` | ✅ supported | name or numeric GID, compared by GID. Unset on create: `useradd` default (usually creates a group named like the user; no `-N` any more) |
| `groups` | ✅ supported | exact set (primary group implied), order-insensitive; idempotent |
| `hidden` | ⏳ not supported yet |  |
| `home` | ✅ supported | absolute |
| `local` | ⏳ not supported yet |  |
| `login_class` | ⏳ not supported yet |  |
| `move_home` | ✅ supported |  |
| `name` | ✅ supported |  |
| `non_unique` | ✅ supported | `-o`, requires `uid` |
| `password` | ⚠ partial | a **pre-hashed** crypt string. Compared with the `/etc/shadow` hash (read with `sudo -n getent shadow`); applied via `chpasswd -e` on stdin (not in `ps`). Always "update_password: always" semantics |
| `password_expire_account_disable` | ⏳ not supported yet |  |
| `password_expire_max` | ⏳ not supported yet |  |
| `password_expire_min` | ⏳ not supported yet |  |
| `password_expire_warn` | ⏳ not supported yet |  |
| `password_lock` | ⏳ not supported yet |  |
| `profile` | ⏳ not supported yet |  |
| `remove` | ✅ supported | `userdel -r` |
| `role` | ⏳ not supported yet |  |
| `seuser` | ⏳ not supported yet |  |
| `shell` | ✅ supported | absolute |
| `skeleton` | ✅ supported | create only |
| `ssh_key_bits` | ⏳ not supported yet |  |
| `ssh_key_comment` | ⏳ not supported yet |  |
| `ssh_key_file` | ⏳ not supported yet |  |
| `ssh_key_passphrase` | ⏳ not supported yet |  |
| `ssh_key_type` | ⏳ not supported yet |  |
| `state` | ✅ supported | `present`, `absent` |
| `system` | ✅ supported | `useradd -r` (no extra UID range check any more) |
| `uid` | ✅ supported |  |
| `uid_max` | ⏳ not supported yet |  |
| `uid_min` | ⏳ not supported yet |  |
| `umask` | ⏳ not supported yet |  |
| `update_password` | ⏳ not supported yet |  |

### bash.group

- Original module: `ansible.builtin.group`
- Source: ansible-core 2.22.1
- Coverage: **6 supported, 0 partial, 3 not supported yet, 0 n/a** of 9 options; module doc: [docs/bash.group.md](bash.group.md)

| option | status | note |
|---|---|---|
| `force` | ✅ supported | `groupdel -f` |
| `gid` | ✅ supported | create with `-g`; an existing group with a different GID gets `groupmod -g` |
| `gid_max` | ⏳ not supported yet |  |
| `gid_min` | ⏳ not supported yet |  |
| `local` | ⏳ not supported yet |  |
| `name` | ✅ supported |  |
| `non_unique` | ✅ supported | `-o` (create and GID change); requires `gid` |
| `state` | ✅ supported | `present`, `absent` |
| `system` | ✅ supported | `groupadd -r` on create. Ignored for existing groups (earlier versions failed when the group was outside the system GID range; there are no more range checks, `groupadd` decides) |

### bash.hostname

- Original module: `ansible.builtin.hostname`
- Source: ansible-core 2.22.1
- Coverage: **1 supported, 1 partial, 0 not supported yet, 0 n/a** of 2 options; module doc: [docs/bash.hostname.md](bash.hostname.md)

| option | status | note |
|---|---|---|
| `name` | ✅ supported | RFC 1123 hostname (labels ≤ 63 chars, ≤ 253 total) |
| `use` | ⚠ partial | only `systemd` is implemented (`hostnamectl`). `alpine`, `debian`, `freebsd`, `generic`, `macos`, `macosx`, `darwin`, `openbsd`, `openrc`, `redhat`, `sles`, `solaris` → `use=<value> is not supported yet`. The earlier invented values `static`, `transient`, `pretty`, `both` are removed |

### bash.timezone

- Original module: `community.general.timezone`
- Source: community.general 14.1.0
- Coverage: **1 supported, 0 partial, 1 not supported yet, 0 n/a** of 2 options; module doc: [docs/bash.timezone.md](bash.timezone.md)

| option | status | note |
|---|---|---|
| `name` | ✅ supported | required here (original: `name` or `hwclock`). Letters, digits, `_ + . / -`, no `..` |
| `hwclock` | ⏳ not supported yet |  |

### bash.reboot

- Original module: `ansible.builtin.reboot`
- Source: ansible-core 2.22.1 (an action plugin that runs on the controller)
- Coverage: **1 supported, 1 partial, 7 not supported yet, 0 n/a** of 9 options; module doc: [docs/bash.reboot.md](bash.reboot.md)

| option | status | note |
|---|---|---|
| `boot_time_command` | ⏳ not supported yet | controller-side in `ansible.builtin.reboot` |
| `connect_timeout` | ⏳ not supported yet | controller-side in `ansible.builtin.reboot` |
| `msg` | ✅ supported | passed to `shutdown` (single line) |
| `post_reboot_delay` | ⏳ not supported yet | controller-side in `ansible.builtin.reboot` |
| `pre_reboot_delay` | ⚠ partial | `shutdown -r +N` takes whole minutes: the delay is rounded **up** to full minutes |
| `reboot_command` | ⏳ not supported yet |  |
| `reboot_timeout` | ⏳ not supported yet | controller-side in `ansible.builtin.reboot` |
| `search_paths` | ⏳ not supported yet | `/usr/local/sbin:/usr/sbin:/sbin` are appended to `PATH` |
| `test_command` | ⏳ not supported yet | controller-side in `ansible.builtin.reboot` |

### bash.sysctl

- Original module: `ansible.posix.sysctl`
- Source: ansible.posix 2.2.2
- Coverage: **7 supported, 0 partial, 0 not supported yet, 0 n/a** of 7 options; module doc: [docs/bash.sysctl.md](bash.sysctl.md)

| option | status | note |
|---|---|---|
| `name` | ✅ supported | surrounding whitespace stripped; `a/b/c` becomes `a.b.c` when the name has no dot |
| `value` | ✅ supported | `yes/true/on` → `1`, `no/false/off` → `0`; whitespace normalised, so `32768 60999` equals `32768<TAB>60999` |
| `state` | ✅ supported | `present`, `absent` |
| `ignoreerrors` | ✅ supported | `sysctl -e -p` |
| `reload` | ✅ supported | `sysctl -p <sysctl_file>` after a change |
| `sysctl_file` | ✅ supported |  |
| `sysctl_set` | ✅ supported | `sysctl -w name=value` when the live value differs |

### bash.tuned

- Original module: none (no Ansible module exists)
- Source: own spec
- Coverage: **2 supported, 0 partial, 0 not supported yet, 0 n/a** of 2 options; module doc: [docs/bash.tuned.md](bash.tuned.md)

| option | status | note |
|---|---|---|
| `name` | ✅ supported | profile name (alias `profile`) |
| `state` | ✅ supported | `present`, `absent`, `recommended` |

### bash.firewalld

- Original module: `ansible.posix.firewalld`
- Source: ansible.posix 2.2.2
- Coverage: **13 supported, 1 partial, 4 not supported yet, 0 n/a** of 18 options; module doc: [docs/bash.firewalld.md](bash.firewalld.md)

| option | status | note |
|---|---|---|
| `service` | ✅ supported |  |
| `protocol` | ✅ supported |  |
| `port` | ✅ supported | `<port>[-<port>]/<tcp\|udp\|sctp\|dccp>` |
| `port_forward` | ⏳ not supported yet |  |
| `rich_rule` | ✅ supported |  |
| `source` | ✅ supported |  |
| `interface` | ✅ supported |  |
| `icmp_block` | ✅ supported |  |
| `icmp_block_inversion` | ✅ supported | same as `masquerade` |
| `zone` | ✅ supported |  |
| `permanent` | ✅ supported | change the permanent configuration |
| `immediate` | ✅ supported | change the runtime configuration. As in the original module, `immediate` becomes `true` when `permanent` is not true |
| `state` | ⚠ partial | `enabled`, `disabled`. `present`/`absent` (zone create/delete) → `state=present is not supported yet` |
| `timeout` | ⏳ not supported yet |  |
| `forward` | ⏳ not supported yet |  |
| `masquerade` | ✅ supported | `state` and the value are combined as in the original module: enabled iff (`state: enabled`) equals the value |
| `offline` | ✅ supported | requires `permanent: true`; as in the original module it only applies when the daemon is not running (then `firewall-offline-cmd` edits the permanent config and `immediate` is dropped); with a running daemon the online path is used and `immediate` is honoured |
| `target` | ⏳ not supported yet |  |

### bash.selinux

- Original module: `ansible.posix.selinux`
- Source: ansible.posix 2.2.2
- Coverage: **3 supported, 0 partial, 1 not supported yet, 0 n/a** of 4 options; module doc: [docs/bash.selinux.md](bash.selinux.md)

| option | status | note |
|---|---|---|
| `policy` | ✅ supported | **required unless `state: disabled`** (no more implicit `targeted`). `SELINUXTYPE=` is only touched when `policy` is given |
| `state` | ✅ supported | `enforcing`, `permissive`, `disabled` |
| `update_kernel_param` | ⏳ not supported yet |  |
| `configfile` | ✅ supported | absolute path |

### bash.iptables

- Original module: `ansible.builtin.iptables`
- Source: ansible-core 2.22.1
- Coverage: **25 supported, 2 partial, 19 not supported yet, 0 n/a** of 46 options; module doc: [docs/bash.iptables.md](bash.iptables.md)

| option | status | note |
|---|---|---|
| `action` | ✅ supported | `append` (`-A`), `insert` (`-I`) |
| `chain` | ✅ supported | required, except `flush` of a whole table |
| `chain_management` | ⏳ not supported yet |  |
| `comment` | ✅ supported | `-m comment --comment` (≤ 256 chars) |
| `ctstate` | ✅ supported | `-m conntrack --ctstate A,B` |
| `destination` | ✅ supported |  |
| `destination_port` | ✅ supported | `--dport`; same. Comma lists are rejected: use `destination_ports` |
| `destination_ports` | ✅ supported | `-m multiport --dports a,b,c`, needs `protocol`, exclusive with `destination_port` |
| `dst_range` | ⏳ not supported yet |  |
| `flush` | ✅ supported | `-F [chain]`; idempotent (nothing to flush → unchanged). Cannot be combined with rule options or `policy` |
| `fragment` | ⚠ partial | boolean → `-f` (original module takes a string with `!` negation) |
| `gateway` | ✅ supported | `to_source` needs `jump: SNAT`, `to_destination` needs `jump: DNAT` |
| `gid_owner` | ⏳ not supported yet |  |
| `goto` | ⏳ not supported yet |  |
| `icmp_type` | ⏳ not supported yet |  |
| `in_interface` | ✅ supported |  |
| `ip_version` | ⚠ partial | `ipv4` (`iptables`), `ipv6` (`ip6tables`); `both` → `ip_version=both is not supported yet` |
| `jump` | ✅ supported | `-j` (placed after all matches) |
| `limit` | ⏳ not supported yet |  |
| `limit_burst` | ⏳ not supported yet |  |
| `log_level` | ⏳ not supported yet |  |
| `log_prefix` | ⏳ not supported yet |  |
| `match` | ✅ supported | one `-m <name>` per entry |
| `match_set` | ⏳ not supported yet |  |
| `match_set_flags` | ⏳ not supported yet |  |
| `numeric` | ⏳ not supported yet |  |
| `out_interface` | ✅ supported |  |
| `policy` | ✅ supported | `iptables -P <chain> <ACCEPT\|DROP\|QUEUE\|RETURN>`; idempotent (reads `-S`) |
| `protocol` | ✅ supported | name or number, `!` negation |
| `reject_with` | ⏳ not supported yet |  |
| `rule_num` | ✅ supported | with `action: insert`, default position **1** (original). Rejected with `append` or `state: absent` |
| `set_counters` | ✅ supported | `to_source` needs `jump: SNAT`, `to_destination` needs `jump: DNAT` |
| `set_dscp_mark` | ⏳ not supported yet |  |
| `set_dscp_mark_class` | ⏳ not supported yet |  |
| `source` | ✅ supported |  |
| `source_port` | ✅ supported | `--sport`; one port, service or `first:last` range |
| `src_range` | ⏳ not supported yet |  |
| `state` | ✅ supported | `present`, `absent` (now defaults to `present`) |
| `syn` | ⏳ not supported yet |  |
| `table` | ✅ supported | `filter`, `nat`, `mangle`, `raw`, `security` |
| `tcp_flags` | ⏳ not supported yet |  |
| `to_destination` | ✅ supported | `to_source` needs `jump: SNAT`, `to_destination` needs `jump: DNAT` |
| `to_ports` | ✅ supported | `to_source` needs `jump: SNAT`, `to_destination` needs `jump: DNAT` |
| `to_source` | ✅ supported | `to_source` needs `jump: SNAT`, `to_destination` needs `jump: DNAT` |
| `uid_owner` | ⏳ not supported yet |  |
| `wait` | ✅ supported | `to_source` needs `jump: SNAT`, `to_destination` needs `jump: DNAT` |

### bash.rpm_key

- Original module: `ansible.builtin.rpm_key`
- Source: ansible-core 2.22.1
- Coverage: **4 supported, 0 partial, 0 not supported yet, 0 n/a** of 4 options; module doc: [docs/bash.rpm_key.md](bash.rpm_key.md)

| option | status | note |
|---|---|---|
| `fingerprint` | ✅ supported | every given fingerprint must be in the key file, including subkeys; spaces ignored |
| `key` | ✅ supported | : URL (`http`, `https`, `ftp`, `file`), path of an armored key file, or a key ID (8 or 16 hex digits, or a 40-hex fingerprint; only for `state=absent`) |
| `state` | ✅ supported | `present`, `absent` |
| `validate_certs` | ✅ supported | `curl -k` when false |

### bash.yum_repository

- Original module: `ansible.builtin.yum_repository`
- Source: ansible-core 2.22.1
- Coverage: **39 supported, 0 partial, 9 not supported yet, 0 n/a** of 48 options; module doc: [docs/bash.yum_repository.md](bash.yum_repository.md)

| option | status | note |
|---|---|---|
| `attributes` | ⏳ not supported yet |  |
| `bandwidth` | ✅ supported | written verbatim |
| `baseurl` | ✅ supported | several URLs become continuation lines |
| `cost` | ✅ supported | written verbatim |
| `countme` | ✅ supported |  |
| `deltarpm_percentage` | ✅ supported | written verbatim |
| `description` | ✅ supported | written as `name = …`; required for `state=present` |
| `enabled` | ✅ supported |  |
| `enablegroups` | ✅ supported |  |
| `exclude` | ✅ supported | space separated in the file |
| `failovermethod` | ✅ supported | `roundrobin`, `priority` |
| `file` | ✅ supported |  |
| `gpgcheck` | ✅ supported |  |
| `gpgkey` | ✅ supported |  |
| `group` | ⏳ not supported yet |  |
| `include` | ✅ supported | written verbatim |
| `includepkgs` | ✅ supported | space separated in the file |
| `ip_resolve` | ✅ supported | `4`, `6`, `IPv4`, `IPv6`, `whatever` |
| `metadata_expire` | ✅ supported | written verbatim |
| `metalink` | ✅ supported | `present` needs one of `baseurl`, `mirrorlist`, `metalink` |
| `mirrorlist` | ✅ supported | `present` needs one of `baseurl`, `mirrorlist`, `metalink` |
| `mode` | ⏳ not supported yet |  |
| `module_hotfixes` | ✅ supported |  |
| `name` | ✅ supported | repo id and `[section]` |
| `owner` | ⏳ not supported yet |  |
| `password` | ✅ supported | written to the file; masked as `********` in the output |
| `priority` | ✅ supported | written verbatim |
| `proxy` | ✅ supported |  |
| `proxy_password` | ✅ supported | written to the file; masked as `********` in the output |
| `proxy_username` | ✅ supported |  |
| `repo_gpgcheck` | ✅ supported |  |
| `reposdir` | ✅ supported | must exist |
| `retries` | ✅ supported | written verbatim |
| `s3_enabled` | ✅ supported |  |
| `selevel` | ⏳ not supported yet |  |
| `serole` | ⏳ not supported yet |  |
| `setype` | ⏳ not supported yet |  |
| `seuser` | ⏳ not supported yet |  |
| `skip_if_unavailable` | ✅ supported |  |
| `sslcacert` | ✅ supported |  |
| `sslclientcert` | ✅ supported |  |
| `sslclientkey` | ✅ supported |  |
| `sslverify` | ✅ supported |  |
| `state` | ✅ supported | `present`, `absent` |
| `throttle` | ✅ supported | written verbatim |
| `timeout` | ✅ supported | written verbatim |
| `unsafe_writes` | ⏳ not supported yet |  |
| `username` | ✅ supported |  |

### bash.subscription_manager

- Original module: `community.general.redhat_subscription`
- Source: community.general 14.1.0
- Coverage: **7 supported, 3 partial, 16 not supported yet, 0 n/a** of 26 options; module doc: [docs/bash.subscription_manager.md](bash.subscription_manager.md)

| option | status | note |
|---|---|---|
| `state` | ✅ supported | `present` registers, `absent` unregisters |
| `username` | ⚠ partial | password auth works only when the module runs as root (`use_sudo: false`); through sudo it is refused (see Security) |
| `password` | ⚠ partial | password auth works only when the module runs as root (`use_sudo: false`); through sudo it is refused (see Security) |
| `token` | ⏳ not supported yet |  |
| `server_hostname` | ⚠ partial | `host[:port]` -> `register --serverurl=https://<host>/subscription` (the original module writes `server.hostname` into rhsm.conf) |
| `server_insecure` | ⏳ not supported yet |  |
| `server_prefix` | ⏳ not supported yet |  |
| `server_port` | ⏳ not supported yet |  |
| `rhsm_baseurl` | ⏳ not supported yet |  |
| `rhsm_repo_ca_cert` | ⏳ not supported yet |  |
| `server_proxy_hostname` | ⏳ not supported yet |  |
| `server_proxy_scheme` | ⏳ not supported yet |  |
| `server_proxy_port` | ⏳ not supported yet |  |
| `server_proxy_user` | ⏳ not supported yet |  |
| `server_proxy_password` | ⏳ not supported yet |  |
| `auto_attach` | ✅ supported | `--auto-attach` at registration |
| `activationkey` | ✅ supported | `--activationkey=... --org=...` (`org_id` required with a key) |
| `org_id` | ✅ supported | `--activationkey=... --org=...` (`org_id` required with a key) |
| `environment` | ⏳ not supported yet |  |
| `pool_ids` | ✅ supported | `attach --pool=<id> [--quantity=<n>]` for `id` / `id:quantity`; ids already consumed are skipped |
| `consumer_type` | ⏳ not supported yet |  |
| `consumer_name` | ⏳ not supported yet |  |
| `consumer_id` | ⏳ not supported yet |  |
| `force_register` | ✅ supported | unregister, then register |
| `release` | ✅ supported | `release --set=`; compared with `release --show` first |
| `syspurpose` | ⏳ not supported yet |  |

### bash.known_hosts

- Original module: `ansible.builtin.known_hosts`
- Source: ansible-core 2.22.1
- Coverage: **4 supported, 1 partial, 0 not supported yet, 0 n/a** of 5 options; module doc: [docs/bash.known_hosts.md](bash.known_hosts.md)

| option | status | note |
|---|---|---|
| `hash_host` | ✅ supported | `ssh-keygen -H`; an existing hashed entry with the same key is kept |
| `key` | ⚠ partial | `<host> <type> <base64> [comment]` as in the original module; a bare `<type> <base64> [comment]` gets `name` prepended. `@cert-authority`/`@revoked` markers are not accepted |
| `name` | ✅ supported | lower-cased like the original module; use `[host]:port` for non-22 ports; no comma lists |
| `path` | ✅ supported | `~/` expanded; the directory must exist, as with the original module |
| `state` | ✅ supported | `present`, `absent` |

### bash.get_url

- Original module: `ansible.builtin.get_url`
- Source: ansible-core 2.22.1
- Coverage: **6 supported, 2 partial, 22 not supported yet, 0 n/a** of 30 options; module doc: [docs/bash.get_url.md](bash.get_url.md)

| option | status | note |
|---|---|---|
| `attributes` | ⏳ not supported yet |  |
| `backup` | ⏳ not supported yet |  |
| `checksum` | ⚠ partial | `<algo>:<hex>` with `sha512`, `sha384`, `sha256`, `sha224`, `sha1`, `md5`; the `<algo>:<url>` form is not supported yet |
| `ciphers` | ⏳ not supported yet |  |
| `client_cert` | ⏳ not supported yet |  |
| `client_key` | ⏳ not supported yet |  |
| `decompress` | ⏳ not supported yet | curl does not request compressed transfer, so the file arrives uncompressed |
| `dest` | ⚠ partial | if `dest` is a directory, the file name is the last URL path segment (no `Content-Disposition`) |
| `force` | ✅ supported |  |
| `force_basic_auth` | ⏳ not supported yet |  |
| `group` | ⏳ not supported yet |  |
| `headers` | ⏳ not supported yet |  |
| `http_agent` | ⏳ not supported yet | curl's default user agent is sent |
| `mode` | ✅ supported | octal string such as `"0644"` or symbolic such as `u=rw,g=r,o=r`; enforced on an existing file too. Quote octal modes: an unquoted YAML `0644` arrives as the integer `420` |
| `owner` | ⏳ not supported yet |  |
| `selevel` | ⏳ not supported yet |  |
| `serole` | ⏳ not supported yet |  |
| `setype` | ⏳ not supported yet |  |
| `seuser` | ⏳ not supported yet |  |
| `timeout` | ⏳ not supported yet | no timeout is applied |
| `tmp_dest` | ✅ supported | staging directory; defaults to the directory of `dest` |
| `unredirected_headers` | ⏳ not supported yet |  |
| `unsafe_writes` | ⏳ not supported yet |  |
| `url` | ✅ supported | `http`, `https`, `ftp`, `file`; `file://` is read with the user's permissions; a password in the URL is masked in the output, but it is still an argument of `curl` and visible in `ps` on the managed host |
| `url_password` | ⏳ not supported yet |  |
| `url_username` | ⏳ not supported yet |  |
| `use_gssapi` | ⏳ not supported yet |  |
| `use_netrc` | ⏳ not supported yet |  |
| `use_proxy` | ✅ supported | `curl --noproxy '*'` when false; otherwise the usual proxy environment variables apply |
| `validate_certs` | ✅ supported | `curl -k` when false |

### bash.lineinfile

- Original module: `ansible.builtin.lineinfile`
- Source: ansible-core 2.22.1
- Coverage: **6 supported, 1 partial, 15 not supported yet, 0 n/a** of 22 options; module doc: [docs/bash.lineinfile.md](bash.lineinfile.md)

| option | status | note |
|---|---|---|
| `attributes` | ⏳ not supported yet |  |
| `backrefs` | ⏳ not supported yet |  |
| `backup` | ⏳ not supported yet |  |
| `create` | ✅ supported | also creates missing parent directories, like the original module |
| `encoding` | ⏳ not supported yet | bytes are passed through unchanged |
| `firstmatch` | ✅ supported | applies to `regexp` / `search_string` |
| `group` | ⏳ not supported yet |  |
| `insertafter` | ⏳ not supported yet | new lines are always appended at EOF |
| `insertbefore` | ⏳ not supported yet |  |
| `line` | ✅ supported | compared as a whole line, literally; a trailing `\r` in the file is ignored |
| `mode` | ⏳ not supported yet |  |
| `owner` | ⏳ not supported yet |  |
| `path` | ✅ supported |  |
| `regexp` | ⚠ partial | POSIX ERE evaluated by `awk` (no Python-only syntax such as `\d`, `(?i)`, look-arounds) |
| `search_string` | ✅ supported | literal substring |
| `selevel` | ⏳ not supported yet |  |
| `serole` | ⏳ not supported yet |  |
| `setype` | ⏳ not supported yet |  |
| `seuser` | ⏳ not supported yet |  |
| `state` | ✅ supported | `present`, `absent` |
| `unsafe_writes` | ⏳ not supported yet |  |
| `validate` | ⏳ not supported yet |  |
