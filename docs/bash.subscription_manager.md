# bash.subscription_manager

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `community.general.redhat_subscription` |
| **Distros** | 🔴 RHEL |
| **Option coverage** | 10 of 26 options (38%) ([details](COVERAGE.md#bashsubscription_manager)) |
| **Needs** | `bash`, coreutils, `subscription-manager`, `sed` |
| **Test playbook** | [`playbooks/test_subscription_manager.yml`](../playbooks/test_subscription_manager.yml) |

Pure Bash module that registers or unregisters a host with Red Hat Subscription Management. Callable as `bash.subscription_manager:`. Original module: `community.general.redhat_subscription` (a subset, see below). Privilege escalation is internal (`sudo -n`, never plain `sudo`).

Unsupported options of the original module are rejected with `<option> is not supported yet (see docs/COVERAGE.md)` (failed=true, exit 1) instead of being ignored.

## Examples

```yaml
- name: Register with an activation key (recommended)
  bash.subscription_manager:
    activationkey: "{{ rhsm_key }}"
    org_id: "{{ rhsm_org }}"
    release: "9.4"
    pool_ids:
      - 8a85f99c7d76f2fd017d78fd5d5d4e0a
      - 8a85f99c7d76f2fd017d78fd5d5d4e0b:2     # id:quantity

- name: Re-register
  bash.subscription_manager:
    activationkey: "{{ rhsm_key }}"
    org_id: "{{ rhsm_org }}"
    force_register: true

- name: Unregister
  bash.subscription_manager:
    state: absent
```

## Parameters

| Option | Type | Default (original) | Status |
|---|---|---|---|
| `state` | str | `present` | ✅ `present` registers, `absent` unregisters |
| `username`, `password` | str | - | ⚠ password auth works only when the module runs as root (`use_sudo: false`); through sudo it is refused (see Security) |
| `activationkey`, `org_id` | str | - | ✅ `--activationkey=... --org=...` (`org_id` required with a key) |
| `auto_attach` | bool | - | ✅ `--auto-attach` at registration |
| `force_register` | bool | `false` | ✅ unregister, then register |
| `release` | str | - | ✅ `release --set=`; compared with `release --show` first |
| `pool_ids` | list | `[]` | ✅ `attach --pool=<id> [--quantity=<n>]` for `id` / `id:quantity`; ids already consumed are skipped |
| `server_hostname` | str | - | ⚠ `host[:port]` -> `register --serverurl=https://<host>/subscription` (the original module writes `server.hostname` into rhsm.conf) |
| `token`, `server_insecure`, `server_prefix`, `server_port`, `rhsm_baseurl`, `rhsm_repo_ca_cert`, `server_proxy_hostname`, `server_proxy_scheme`, `server_proxy_port`, `server_proxy_user`, `server_proxy_password`, `environment`, `consumer_type`, `consumer_name`, `consumer_id`, `syspurpose` | | | ⏳ not supported yet |
| `use_sudo` | str | `auto` | ✅ repo-wide: `auto` (sudo -n if not root) / `true` / `false` |

The former `pool` (now `pool_ids`) and `repos` options were removed (`repos` belongs to `community.general.rhsm_repository`).

## Security

- `activationkey` and `password` are masked (`********`) in `invocation.module_args`, `msg` and `results`, including in error output of subscription-manager. Only the module output is masked: both secrets are command-line arguments of `subscription-manager register`, so the activation key (like the password) is visible in `ps` and in sudo logs on the managed host.
- `subscription-manager register` only accepts the password as `--password=...` on the command line, which is visible in `ps` and in sudo logs. The module therefore **refuses password authentication when it would run through sudo** and asks for `activationkey` + `org_id`. As root (`use_sudo: false` or already root) the password is passed, still briefly visible to other local users in `ps`; prefer an activation key.

## Return values

Real output (harness with a fake `subscription-manager`; the key is masked):

```json
{"changed": true, "failed": false, "msg": "Subscription state updated.", "rc": 0,
 "results": ["Registered", "Attached pool abc", "Release set to 9.2"],
 "invocation": {"module_args": {"activationkey": "********", "org_id": "1", "release": "9.2", "pool_ids": "abc"}}}
```

Errors of `register`, `unregister`, `attach` and `release --set` fail the task with the (masked) tool output in `msg` and `rc` 1. Registration is detected with `subscription-manager identity` (exit code 0 = registered), not `status`, so a registered host with an expired or invalid entitlement is not re-registered.

## Sudoers

Exactly what is run through `sudo -n` (every call, including read-only ones, goes through it because subscription-manager needs root). The `register` line, including the activation key, ends up in the sudo log and in `ps`:

```
sudo -n subscription-manager identity
sudo -n subscription-manager register --activationkey=<key> --org=<org> [--serverurl=https://<host>/subscription] [--auto-attach]
sudo -n subscription-manager unregister
sudo -n subscription-manager list --consumed
sudo -n subscription-manager attach --pool=<id> [--quantity=<n>]
sudo -n subscription-manager release --show
sudo -n subscription-manager release --set=<release>
```

```sudoers
deploy ALL=(root) NOPASSWD: /usr/sbin/subscription-manager identity, /usr/sbin/subscription-manager unregister, /usr/sbin/subscription-manager register --activationkey=* --org=*, /usr/sbin/subscription-manager attach *, /usr/sbin/subscription-manager list --consumed, /usr/sbin/subscription-manager release *
```

**Warning:** `register *` and `attach *` wildcards let the user register the host to any account/server and change its subscriptions, and the activation key appears in the sudo log. Do not treat this as a low-privilege grant. The path of `subscription-manager` differs between releases (`/usr/sbin` or `/usr/bin`).

## Limitations

- Idempotency: registration by `identity`; pools by `list --consumed`; release by `release --show`. `auto_attach` is only applied at registration time.
- With `state: present` on an already registered host (and no `force_register`) the credentials are not needed or checked.
- Check mode predicts a change (`register` needed / pool or release differing) without calling any mutating command.
- `identity` is run through sudo: whether it works unprivileged on your RHEL release was not verified.

## Breaking changes

- `pool` renamed to `pool_ids`; `repos` removed; `server_insecure` and all unlisted options of the original module now fail with "not supported yet".
- Password authentication through sudo is refused.
- Errors of attach / release / unregister are no longer swallowed.
- Registration is detected via `identity`; plain `sudo` (without `-n`) is never used any more.
- `invocation.args` is now `invocation.module_args`; secrets are masked and unset options are omitted.
