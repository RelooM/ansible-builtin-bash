# How it works

[← Back to overview](../README.md)

Technical background for the `bash.*` modules: what they need on the managed host, how Ansible hands them their arguments, how check mode behaves and what they print.

Contents: [Requirements](#requirements) · [How arguments are passed](#how-arguments-are-passed) · [Check mode](#check-mode) · [Module output](#module-output)

## Requirements

On the managed host:

| Requirement | Needed by |
|-------------|-----------|
| `bash` at `/usr/bin/bash` (the shebang). The code is written for bash 4.2+ (no namerefs) and was only run with bash 5.x | all modules |
| coreutils (`cat`, `mktemp`, `mv`, `cp`, `chmod`, `tee`, `stat`, `sort`, `tr`, ...), `grep`, `awk` | most modules; `awk` in dpkg, get_url, known_hosts, lineinfile, rpm_key, sysctl, yum_repository |
| `sed` | apt, subscription_manager |
| `sudo` (passwordless) when the connecting user is not root | all modules, unless `use_sudo: false` |
| `curl` | get_url, rpm_key (URL keys), deb822_repository (URL keys; `wget` is used when `curl` is missing) |
| `gpg` | rpm_key (reads the key ID from the key file) |
| `ssh-keygen` | known_hosts |
| `sha1sum` / `sha256sum` / ... (coreutils) | get_url `checksum` |
| the tool a module drives: `apt`/`dpkg`/`debconf`, `dnf`/`yum`/`rpm`, `systemctl`, `hostnamectl`, `timedatectl`, `firewall-cmd`, `iptables`, `sysctl`, `tuned-adm`, `subscription-manager`, `useradd`/`groupadd`, `shutdown`, `getenforce`/`setenforce` | the corresponding module |

No module calls `jq`: the JSON output is built with pure Bash string quoting. Note that ansible-core's own `gather_facts`, `copy`, `file` and most other builtins still need Python on the target; set `gather_facts: false` on hosts without it.

## How arguments are passed

ansible-core runs non-Python modules as `<module> <args_file>`. The args file holds `key=value` pairs, with each value quoted by Python's `shlex.quote()`. A shared block at the top of every module (the *args bridge*, identical in all 24 files) parses it like a POSIX shell, so values with spaces, quotes or regex characters arrive intact. It also:

| Ansible sends | Module receives |
|---------------|-----------------|
| `line='a b c'` | `line=a b c` |
| `True` / `False` (YAML booleans) | `true` / `false` |
| `['nginx', 'curl']` (YAML list) | `nginx,curl` |
| `None` (null option) | option omitted, so the module default applies |
| `_ansible_check_mode=True` | `ANSIBLE_CHECK_MODE=true` |

Modules can still be run by hand with plain arguments, e.g. `bash library/bash.group.sh name=deploy state=present`.

## Check mode

All modules support check mode (`--check` / `check_mode: true`): they run their read-only queries, skip every command that would modify the host, and return `changed: true` when a change would be made. Most modules predict the result from the current state. These cases **assume a change** because the outcome cannot be known without acting:

- `bash.reboot` always reports `changed: true`.
- `bash.get_url` reports `changed: true` when `dest` is missing, `force: true` is set or the existing file does not match `checksum`; it does not contact the server, so a download that would have produced identical content is still reported as a change.
- `bash.dnf` / `bash.yum` report `changed: true` for `.rpm` file or URL specs, and for `@group` with `state: latest`. On legacy `yum`, `autoremove` is never predicted.
- `bash.apt` with only `update_cache` reports `changed: true` (as the original module does); `bash.systemd` reports `daemon_reload`, `restarted` and `reloaded` as changed, as the original module does (also outside check mode).
- `bash.deb822_repository` still downloads a URL `signed_by` key in check mode to compare it.

## Module output

All 24 modules print one JSON object on stdout and exit non-zero when `failed` is true. The common shape:

```json
{
  "changed": true,
  "failed": false,
  "msg": "Operation completed successfully",
  "rc": 0,
  "invocation": { "module_args": { } }
}
```

`changed`, `failed`, `msg` and `invocation.module_args` are present in all 24 modules. `rc` is present in all except `bash.get_url`, `bash.hostname`, `bash.known_hosts`, `bash.lineinfile`, `bash.sysctl` and `bash.yum_repository`. Most modules add keys such as `results`, `stdout`/`stderr` or module-specific values; they are listed in each module doc under "Return values". Modules that handle secrets mask them in the output (`password` / `activationkey` in `bash.subscription_manager`, passwords in `bash.debconf` and `bash.yum_repository`, credentials in a `bash.get_url` URL, an inline `signed_by` key in `bash.deb822_repository`); see the module docs.
