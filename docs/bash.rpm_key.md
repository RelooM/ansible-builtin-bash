# bash.rpm_key

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.rpm_key` |
| **Distros** | 🔴 RHEL/Fedora |
| **Option coverage** | 4 of 4 options (100%) ([details](COVERAGE.md#bashrpm_key)) |
| **Needs** | `bash`, coreutils, `rpm`, `gpg`, `awk`, `curl` (for URLs) |
| **Test playbook** | [`playbooks/test_rpm_key.yml`](../playbooks/test_rpm_key.yml) |

Pure-Bash `ansible.builtin.rpm_key`, callable as `bash.rpm_key:`. Imports or removes an RPM GPG public key. The key ID is read from the key itself with `gpg --show-keys`, which modifies no keyring, and compared with the installed `gpg-pubkey` packages. Both states are therefore idempotent, also when the key is given as a URL or file. Downloads run as the connecting user; only `rpm --import` / `rpm --erase` run through `sudo -n`. Needs `bash`, `rpm`, `gpg`, `awk` and `curl` (for URLs).

## Examples

Exercised by `playbooks/test_rpm_key.yml` or the harness (with a throwaway test key).

```yaml
- name: Import a key from a local file (no change when it is already imported)
  bash.rpm_key:
    key: /etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release

- name: Import a key from a URL, only if it has this fingerprint
  bash.rpm_key:
    key: https://www.redhat.com/security/data/fd431d51.txt
    fingerprint: 567E347AD0044ADE55BA8A5F199E2F91FD431D51

- name: Remove a key by key ID (short, long or fingerprint; 0x prefix allowed)
  bash.rpm_key:
    key: 0xDEADBEEF0BADF00D
    state: absent

- name: Remove the key contained in a file or URL
  bash.rpm_key:
    key: /etc/pki/rpm-gpg/RPM-GPG-KEY-old
    state: absent
```

## Parameters

Every option of `ansible.builtin.rpm_key` is implemented.

| Name | Type | Default | Status |
|---|---|---|---|
| `key` | str | — (required) | ✅ supported: URL (`http`, `https`, `ftp`, `file`), path of an armored key file, or a key ID (8 or 16 hex digits, or a 40-hex fingerprint; only for `state=absent`) |
| `state` | str | `present` | ✅ supported (`present`, `absent`) |
| `fingerprint` | list | — | ✅ supported (every given fingerprint must be in the key file, including subkeys; spaces ignored) |
| `validate_certs` | bool | `true` | ✅ supported (`curl -k` when false) |
| `use_sudo` (repo extension) | str | `auto` | `auto` = `sudo -n` when not root; `true` = always; `false` = never |

`key_id` was removed (it is not an option of the original module): use `key: <id>` with `state: absent`.

Matching: installed keys are listed with `rpm -q gpg-pubkey --qf '%{VERSION}'`, which needs no sudo. On RPM 4 the VERSION is the last 8 hex digits of the key ID; on RPM 6 (Fedora 45) it is the full fingerprint in lower case. A key matches when one value is a suffix of the other, so short IDs, long IDs and fingerprints all work. Removal runs `rpm --erase --allmatches gpg-pubkey-<version>`, or `rpmkeys --delete <version>` when the version is longer than 8 digits (RPM 6).

## Return values

Real output of an import and of a removal by long key ID:

```json
{"changed": true, "failed": false, "msg": "key 2BE20DF0866B580D imported", "invocation": {"module_args": {"key": "/tmp/demo/keys/one.asc", "state": "present", "fingerprint": null, "validate_certs": true, "use_sudo": "false"}}}
{"changed": true, "failed": false, "msg": "key 2BE20DF0866B580D removed", "invocation": {"module_args": {"key": "0x2BE20DF0866B580D", "state": "absent", "fingerprint": null, "validate_certs": true, "use_sudo": "false"}}}
```

When an `rpm` command fails, `failed: true`, `msg` (with rpm's output) and `rc` (rpm's exit code) are returned; exit code 1.

## Sudo

Only these commands run as root (`<file>` = the key file, or a private temp file holding the downloaded key):

```
sudo -n rpm --import <file>
sudo -n rpm --erase --allmatches gpg-pubkey-<8 hex>
sudo -n rpmkeys --delete <fingerprint>        # RPM 6 only
```

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/rpm --import *, /usr/bin/rpm --erase --allmatches gpg-pubkey-*
```

> ⚠ **Root-equivalent.** `rpm --import *` lets the user trust any signing key, after which packages they sign install as root. The `*` also matches extra arguments, so further `rpm` options can be passed. Treat this as full root access.

## Limitations

- RPM 6 import, idempotency and removal (`rpmkeys --delete`) were tested on Fedora 45 (rpm 6.1) with a v4 key. A v6 key (64-digit fingerprint) has not been tested.
- Subkey IDs are only checked through `fingerprint`; the key ID used for matching is the primary key's.
- No "not supported yet" options: every option of the original module is implemented.

## Input validation

Checked before any host access; failures return `failed: true` and exit 1.

- `key` is required. `state` must be `present`/`absent`, `validate_certs` a boolean, and `use_sudo` one of `auto`/`true`/`false`/`yes`/`no`.
- `fingerprint` entries must be 40 or 64 hex digits.
- A `key` that is not a URL, an existing file or a key ID fails with `Not a valid key <key>`.
- A key ID with `state=present` fails with `When importing a key, a valid file must be given`.
- Unknown parameters (including `key_id`) fail with `Unsupported parameter(s): …`.
