# Playbook Test Suite — `ansible-bash-modules`

This folder contains **one self-reverting test playbook per module** (24 files). Every playbook exercises a module's arguments and use cases, asserts idempotency (changed on first apply, not changed on re-apply), checks that invalid and not-supported-yet options are rejected, and **cleans up its own changes** — created users/groups/files are removed, and stateful changes (hostname, timezone, tuned profile, SELinux mode, sysctl) are restored to their original value at the end (via a `block`/`always` cleanup).

> **The `bash.*` module tasks never use `become:` / `become_user:`.** The modules escalate internally with `sudo -n` when run as non-root, so the connecting user only needs passwordless sudo on the target (or root). A few **fixture and cleanup tasks** (plain `shell`/`copy`/`file` tasks that create a root-owned scratch directory, read root-only state or remove a file) do use `become: true`. See [Privilege escalation](../docs/privilege-escalation.md).

## Negative (input-validation) tests

Every test playbook also contains a `# ---- Negative tests ----` block of `NEG` task pairs: a `NEG bash.<module> — rejects …` task passes one clearly invalid value (bad choice, missing required parameter, malformed value, unknown parameter, an option that is not supported yet, …) with `ignore_errors: true`, then a `NEG ASSERT` task checks that the module failed, did not report `changed`, and that `msg` contains the expected text (for example `state must be one of:`, `Unsupported parameter(s): bogus_param` or `headers is not supported yet (see docs/COVERAGE.md)`). The modules validate before touching the host, so these tasks make no change and need no sudo. All playbooks call the modules as normal `bash.<name>:` tasks; no playbook uses `ARGS_JSON` or invokes a script directly.

## How to run

Run them from a **checkout on a Linux controller** (ansible-core installed). The repository's `ansible.cfg` already points at `./library` and `./inventory`; copy `inventory.example` to `inventory` and edit it (groups `redhat` and `debian`; `all` is every host).

Windows checkouts must keep LF line endings in the module scripts and playbooks; `.gitattributes` enforces `eol=lf` for `*.sh`, `*.yml` and `*.md`. A script with CRLF line endings fails on the target.

```bash
# One module:
ansible-playbook -i inventory playbooks/test_dnf.yml --module-path library --limit redhat

# All playbooks except the gated reboot test:
for p in playbooks/test_*.yml; do
  [ "$p" = "playbooks/test_reboot.yml" ] && continue
  ansible-playbook -i inventory "$p" --module-path library
done
```

The `hosts:` line of each playbook selects the family (`redhat`, `debian` or `all`), so `--limit` is only needed to narrow the run. Playbooks skip gracefully on hosts without the tool they test (for example no `systemctl`, `iptables`, `firewall-cmd`, `tuned-adm`).

Facts are gathered (`gather_facts: true`), so the targets need Python for ansible-core itself; the `bash.*` modules do not.

## Test index

| Playbook | Module | Hosts | Covers | Self-reverts by | Notes |
|----------|--------|-------|--------|-----------------|-------|
| `test_apt.yml` | `bash.apt` | debian | `update_cache` + `cache_valid_time`, install (single, multiple, `pkg=version`), idempotency, `latest`, `only_upgrade`, `upgrade: no`, absent, standalone `autoremove` check | removes the test package (`always`) | uses `hello` (not `curl`, which `get_url`/`rpm_key` need) |
| `test_deb822_repository.yml` | `bash.deb822_repository` | debian | enabled and disabled `.sources`, idempotency | removes both repos (`always`) | test repos are disabled; dummy keys |
| `test_debconf.yml` | `bash.debconf` | debian | set a selection, read back, idempotency | restores the original selection or unregisters the question (`always`) | skipped if the debconf tooling is missing |
| `test_dpkg.yml` | `bash.dpkg` | debian | `hold` / `install` selection, idempotency, unknown package | restores the original selection (`always`) | **selections only** (parity with `dpkg_selections`); no `.deb` is installed or removed |
| `test_dnf.yml` | `bash.dnf` | redhat | install (single, multiple), `latest`, `update_cache`, `autoremove`, absent, idempotency | removes the test package + `autoremove` | uses `ed` (not `wget`, which is only a provide on Fedora 45, and not `curl`) |
| `test_yum.yml` | `bash.yum` | redhat | same as dnf; picks `dnf` or legacy `yum` | removes the test package + `autoremove` | dnf-only flags are skipped on legacy yum |
| `test_firewalld.yml` | `bash.firewalld` | redhat | port and service, permanent + immediate, idempotency | removes port and service (`always`) | skipped if `firewall-cmd` is missing |
| `test_selinux.yml` | `bash.selinux` | redhat | `permissive`, idempotency | restores the original mode (`always`) | skipped if SELinux tooling is missing |
| `test_tuned.yml` | `bash.tuned` | redhat | switch profile, idempotency | restores the original profile (`always`) | skipped if `tuned-adm` is missing |
| `test_subscription_manager.yml` | `bash.subscription_manager` | redhat | **safe** no-op paths (`state=absent` when not registered) | n/a | does **not** register (needs RHSM credentials) |
| `test_rpm_key.yml` | `bash.rpm_key` | redhat | remove a missing key (no-op), then import/idempotency/remove of a throwaway key generated on the target with `gpg` | removes the key and the scratch dir (`always`) | needs `gpg` on the target |
| `test_group.yml` | `bash.group` | all | create, idempotency, `system` on an existing group is a no-op | removes the group (`always`) | |
| `test_user.yml` | `bash.user` | all | create, password (hash compared), supplementary and exact group sets, idempotency | removes the user and home (`always`) | throwaway password hash generated at run time |
| `test_sysctl.yml` | `bash.sysctl` | all | live + file value, idempotency, slash-style name, multi-value key | removes the scratch file and restores the live value (`always`) | uses a **scratch `sysctl_file`** under `/tmp`; `/etc/sysctl.conf` is never touched |
| `test_lineinfile.yml` | `bash.lineinfile` | all | present, idempotent, absent, fixed-string match, `regexp` replace and removal | removes the temp file (`always`) | |
| `test_iptables.yml` | `bash.iptables` | all | add a rule and an established-connection rule (`ctstate` + `comment`) on `INPUT`, idempotency; `NEG` tasks for the other options | removes the rules (`always`) | **known harmless residue:** if the filter table was not loaded yet, the first iptables call loads the kernel table, so `iptables-save` afterwards shows an empty `*filter` (ACCEPT policies, no rules); the kernel modules are not unloaded. Skipped if `iptables` is missing |
| `test_service.yml` | `bash.service` | all | start + enable `cron`/`cronie`, idempotency | restores the original enabled/active state (`always`) | asserts success + idempotency only, since cron may already run; skipped without `systemctl` |
| `test_systemd.yml` | `bash.systemd` | all | create + enable a harmless oneshot unit, idempotency | disables and removes the unit (`always`) | unit is `bashmods-test.service`; skipped without `systemctl` |
| `test_timezone.yml` | `bash.timezone` | all | set `UTC`, idempotency | restores the original timezone (`always`) | |
| `test_get_url.yml` | `bash.get_url` | all | download a local fixture through `file://` (no network), idempotency, root-owned destination (sudo path), `mode`, wrong checksum | removes fixture, download and directory (`always`) | |
| `test_hostname.yml` | `bash.hostname` | all | set hostname, idempotency | restores the original hostname (`always`) | |
| `test_known_hosts.yml` | `bash.known_hosts` | all | add, replace a changed key, remove without touching similar names, hashed entry | removes the scratch file (`always`) | works on a scratch file, needs `ssh-keygen` |
| `test_yum_repository.yml` | `bash.yum_repository` | redhat | create repo, idempotency, keys/mode/owner, two repos in one file, remove section and file | removes the scratch reposdir (`always`) | uses a **scratch `reposdir`**, never `/etc/yum.repos.d` |
| `test_reboot.yml` | `bash.reboot` | all | validation, not-supported-yet rejection, check mode; **gated** real reboot + `wait_for_connection` | n/a | see below |

**Fedora 45 note:** as the non-root user, `ansible.builtin` fixture and cleanup tasks with `become: true` print "Module invocation had junk after the JSON data: ESC]3008;end=..." warnings. Ansible's own sudo `become` causes them: `pam_systemd` prints OSC 3008 sequences to the pty after the module's JSON. They are harmless, and `bash.*` tasks do not produce them.

## `test_reboot.yml` is gated

`bash.reboot` is **destructive** (it reboots the host). This playbook does **not** reboot by default:

1. The checks above the gate (validation, not-supported-yet rejection, check mode) never reboot.
2. It prints exactly what it *would* do.
3. It pauses for explicit confirmation (`pause:` prompt) — type `yes` to proceed.
4. Only after confirmation (or `-e proceed=yes`) does it trigger the reboot, then `wait_for_connection` and a post-reboot `uptime` check. `bash.reboot` itself does not wait.

```bash
# Dry run — prints the plan, prompts, does not reboot:
ansible-playbook -i inventory playbooks/test_reboot.yml --module-path library --limit redhat

# Real reboot — confirm at the prompt OR pass the var:
ansible-playbook -i inventory playbooks/test_reboot.yml --module-path library --limit redhat -e proceed=yes
```

## Designing a new test playbook

Follow the same shape so it stays self-reverting:

1. `hosts:` scoped to the right family (`redhat` / `debian` / `all`).
2. `gather_facts: true` (some tests use `ansible_os_family` / `ansible_distribution_release`).
3. **Capture originals first** for stateful modules (hostname, timezone, tuned, SELinux, sysctl live value) into `set_fact` vars.
4. Apply → assert `changed` on first run and `not changed` on the idempotent re-run via an `ansible.builtin.assert` block with `that:`.
5. **Cleanup in an `always`/post block**: delete created users/groups/files, remove rules/repos/keys, and restore captured originals. Mark cleanup tasks `failed_when: false` so a partial failure still tears down.
6. Add `NEG` tasks for invalid input and for an option that is not supported yet, and never put `become:` on a `bash.*` task. Use `become:` only on fixture or cleanup tasks that must act as root.
