# bash.reboot

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.reboot` |
| **Distros** | 🔀 Cross-distro |
| **Option coverage** | 2 of 9 options (22%) ([details](COVERAGE.md#bashreboot)) |
| **Needs** | `bash`, coreutils, `shutdown` |
| **Test playbook** | [`playbooks/test_reboot.yml`](../playbooks/test_reboot.yml) |

Schedules a reboot with `shutdown -r` — callable as **`bash.reboot:`**. Original module: `ansible.builtin.reboot`.

`ansible.builtin.reboot` is an *action plugin*: it waits for the host to go down and come back, on the controller. A remote module cannot do that. `bash.reboot` therefore only **issues** the reboot and returns immediately; follow it with `ansible.builtin.wait_for_connection` (see example).

## Parameters

Status: ✅ implemented, ⚠ partial, ⏳ not supported yet (the module fails with `<option> is not supported yet (see docs/COVERAGE.md)`).

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `msg` | str | `Reboot initiated by Ansible` | ✅ passed to `shutdown` (single line) |
| `pre_reboot_delay` | int (s) | `0` | ⚠ `shutdown -r +N` takes whole minutes: the delay is rounded **up** to full minutes |
| `post_reboot_delay` | int | `0` | ⏳ controller-side in `ansible.builtin.reboot` |
| `reboot_timeout` | int | `600` | ⏳ controller-side in `ansible.builtin.reboot` |
| `connect_timeout` | int | — | ⏳ controller-side in `ansible.builtin.reboot` |
| `test_command` | str | `whoami` | ⏳ controller-side in `ansible.builtin.reboot` |
| `boot_time_command` | str | `cat /proc/sys/kernel/random/boot_id` | ⏳ controller-side in `ansible.builtin.reboot` |
| `reboot_command` | str | OS dependent | ⏳ |
| `search_paths` | list | `/sbin`, `/bin`, `/usr/sbin`, `/usr/bin`, `/usr/local/sbin` | ⏳ (`/usr/local/sbin:/usr/sbin:/sbin` are appended to `PATH`) |
| `use_sudo` | str | `auto` | ✅ module-specific: `auto` (sudo only when not root), `true`/`yes`, `false`/`no` |

Any other parameter (including the former `state`, `reboot`, `only_if_reboot_required`, `boot_time`) fails with `Unsupported parameter(s): <names>`.

## Examples

```yaml
- name: Reboot now and wait for the host to return
  bash.reboot:
    msg: "Rebooting for kernel update"
- name: Wait for the host
  ansible.builtin.wait_for_connection:
    delay: 5
    timeout: 600
```

```yaml
- name: Reboot in about two minutes (90 s is rounded up to 2 min)
  bash.reboot:
    pre_reboot_delay: 90
```

Check mode (`--check`) reports `changed` without issuing anything.

## Return values

Real output (`shutdown` stubbed):

```json
{"changed": true, "failed": false, "msg": "Reboot scheduled with shutdown -r +2 (the module does not wait; use wait_for_connection)", "rc": 0, "invocation": {"module_args": {"pre_reboot_delay": "90", "msg": "Kernel update", "use_sudo": "auto"}}}
```

If `shutdown` (or `sudo`) fails the module fails and reports the error, `changed: false`:

```json
{"changed": false, "failed": true, "msg": "shutdown -r +0 failed (rc=1): Failed to connect to bus", "rc": 1, ...}
```

## Sudo

The only privileged command is `sudo -n shutdown -r -- +<minutes> "<msg>"` (`--` keeps a `msg` that starts with `-` from being parsed as an option).

```sudo
deploy ALL=(root) NOPASSWD: /usr/sbin/shutdown -r -- +[0-9]* *
```

Sudoers wildcards match any characters (including spaces), so this entry also lets `deploy` pass arbitrary text after the delay; it is limited to `shutdown -r`, which can only reboot. Do not widen it to `shutdown *`.

## Limitations

- Does not wait for the reboot and does not verify it happened (no boot-id comparison).
- The delay granularity is one minute.
- The host may drop the connection a moment after the module returns; this is normal.
