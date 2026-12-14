# bash.yum_repository

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.yum_repository` |
| **Distros** | 🔴 RHEL/Fedora |
| **Option coverage** | 39 of 48 options (81%) ([details](COVERAGE.md#bashyum_repository)) |
| **Needs** | `bash`, coreutils, `awk` |
| **Test playbook** | [`playbooks/test_yum_repository.yml`](../playbooks/test_yum_repository.yml) |

Pure-Bash `ansible.builtin.yum_repository`, callable as `bash.yum_repository:`. Manages one repository section in `<reposdir>/<file>.repo` for yum/dnf. As in the original module, the section is rebuilt from the given parameters: keys are sorted, booleans are written as `1`/`0`, and keys you do not pass are not written. Other sections in the same file are kept, and the file is deleted when its last section is removed. Needs `bash`, `awk` and coreutils.

## Examples

Exercised by `playbooks/test_yum_repository.yml` or the harness.

```yaml
- name: Add EPEL
  bash.yum_repository:
    name: epel
    description: EPEL 9
    baseurl: https://dl.fedoraproject.org/pub/epel/9/Everything/$basearch/
    gpgcheck: true
    gpgkey: https://dl.fedoraproject.org/pub/epel/RPM-GPG-KEY-EPEL-9

- name: Two repos in one file (file = name without .repo)
  bash.yum_repository:
    name: bashmods-test-b
    description: b
    mirrorlist: http://mirrors.example.invalid/list
    file: bashmods-test-multi

- name: Remove one repo (the file is deleted when it has no sections left)
  bash.yum_repository:
    name: bashmods-test-b
    file: bashmods-test-multi
    state: absent
```

The first example writes `/etc/yum.repos.d/epel.repo` (real output, mode `0644`, owner root):

```ini
[epel]
baseurl = https://dl.fedoraproject.org/pub/epel/9/Everything/$basearch/
gpgcheck = 1
gpgkey = https://dl.fedoraproject.org/pub/epel/RPM-GPG-KEY-EPEL-9
name = EPEL 9
```

## Parameters

Every option of `ansible.builtin.yum_repository`. Options marked ⏳ are rejected with `<option> is not supported yet (see docs/COVERAGE.md)`. Repo keys have no default: they are written only when given.

| Name | Type | Default | Status |
|---|---|---|---|
| `name` | str | — (required) | ✅ supported (repo id and `[section]`) |
| `description` | str | — | ✅ supported (written as `name = …`; required for `state=present`) |
| `baseurl` | list | — | ✅ supported (several URLs become continuation lines) |
| `mirrorlist`, `metalink` | str | — | ✅ supported (`present` needs one of `baseurl`, `mirrorlist`, `metalink`) |
| `file` | str | `<name>` | ✅ supported |
| `reposdir` | path | `/etc/yum.repos.d` | ✅ supported (must exist) |
| `state` | str | `present` | ✅ supported (`present`, `absent`) |
| `enabled`, `gpgcheck`, `repo_gpgcheck`, `countme`, `enablegroups`, `module_hotfixes`, `s3_enabled`, `skip_if_unavailable` | bool | — | ✅ supported |
| `sslverify` (alias `validate_certs`) | bool | — | ✅ supported |
| `gpgkey` | list | — | ✅ supported |
| `exclude` (alias `excludepkgs`), `includepkgs` | list | — | ✅ supported (space separated in the file) |
| `bandwidth`, `cost`, `deltarpm_percentage`, `include`, `metadata_expire`, `priority`, `retries`, `throttle`, `timeout` | str | — | ✅ supported (written verbatim) |
| `failovermethod` | str | — | ✅ supported (`roundrobin`, `priority`) |
| `ip_resolve` | str | — | ✅ supported (`4`, `6`, `IPv4`, `IPv6`, `whatever`) |
| `proxy`, `proxy_username`, `username` | str | — | ✅ supported |
| `password`, `proxy_password` | str | — | ✅ supported (written to the file; masked as `********` in the output) |
| `sslcacert` (alias `ca_cert`), `sslclientcert` (alias `client_cert`), `sslclientkey` (alias `client_key`) | str | — | ✅ supported |
| `mode`, `owner`, `group`, `attributes` (alias `attr`), `selevel`, `serole`, `setype`, `seuser`, `unsafe_writes` | — | — | ⏳ not supported yet (new files are `0644` root:root, existing files keep mode/owner) |
| `use_sudo` (repo extension) | str | `auto` | `auto` = `sudo -n` when not root; `true` = always; `false` = never |

`state=present` reports `changed: false` when the existing section has the same keys and values. The comparison ignores key order, spacing around `=` and comments.

## Return values

Real output of the EPEL example (with `reposdir` pointing to a scratch dir):

```json
{
  "changed": true,
  "failed": false,
  "msg": "repository epel written to /tmp/demo/epel.repo",
  "repo": "epel",
  "state": "present",
  "dest": "/tmp/demo/epel.repo",
  "invocation": {
    "module_args": {
      "name": "epel",
      "state": "present",
      "reposdir": "/tmp/demo",
      "description": "EPEL 9",
      "baseurl": "https://dl.fedoraproject.org/pub/epel/9/Everything/$basearch/",
      "gpgcheck": true,
      "gpgkey": "https://dl.fedoraproject.org/pub/epel/RPM-GPG-KEY-EPEL-9",
      "use_sudo": "false"
    }
  }
}
```

On failure `failed: true` with `msg` and exit code 1.

## Sudo

With `use_sudo: auto` and a non-root user, these commands run as root (`<d>` = `reposdir`, `<f>` = `<file>.repo`). Reading the repo file needs no sudo unless it is unreadable.

```
sudo -n cat -- <d>/<f>                         # only if not readable
sudo -n mktemp <d>/.<f>.XXXXXX
sudo -n cp -p -- <d>/<f> <d>/.<f>.XXXXXX       # existing file
sudo -n chmod 0644 -- <d>/.<f>.XXXXXX          # new file
sudo -n tee -- <d>/.<f>.XXXXXX
sudo -n mv -f -- <d>/.<f>.XXXXXX <d>/<f>
sudo -n rm -f -- <d>/<f>                       # last section removed
sudo -n rm -f -- <d>/.<f>.XXXXXX               # cleanup after a failed write
```

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/mktemp /etc/yum.repos.d/.*.repo.XXXXXX, \
  /usr/bin/cp -p -- /etc/yum.repos.d/*, /usr/bin/chmod 0644 -- /etc/yum.repos.d/*, \
  /usr/bin/tee -- /etc/yum.repos.d/*, /usr/bin/mv -f -- /etc/yum.repos.d/*, \
  /usr/bin/rm -f -- /etc/yum.repos.d/*
```

> ⚠ **Root-equivalent.** Wildcards in sudoers also match spaces and extra arguments (`tee -- /etc/yum.repos.d/x /etc/shadow`), so these rules allow writing or deleting any file. Even without that, being able to add a yum repository means being able to install root-run packages. Treat this as full root access.

## Limitations

- Other sections of a shared file are kept verbatim. The original module instead re-serialises the whole file with configparser, which drops comments.
- Values are written as given; there are no URL or number checks (same as the original module).
- File attribute options are ⏳ (see table).

## Input validation

Checked before any host access; failures return `failed: true` and exit 1. Unknown parameters (including the removed `repoid` and `async`) fail with `Unsupported parameter(s): …`. Other checks:

- `name` is required: letters, digits, `.`, `_`, `:`, `-`. `file` must be a plain file name. `reposdir` must be absolute.
- `state` must be `present`/`absent`, booleans must be booleans, `failovermethod`/`ip_resolve` must be one of their choices, and no value may contain a newline.
- `state=present` requires `description` and one of `baseurl`, `mirrorlist`, `metalink`.
