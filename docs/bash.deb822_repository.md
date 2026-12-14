# bash.deb822_repository

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.deb822_repository` |
| **Distros** | 🟢 Debian/Ubuntu |
| **Option coverage** | 19 of 24 options (79%) ([details](COVERAGE.md#bashdeb822_repository)) |
| **Needs** | `bash`, coreutils, `curl` (or `wget`) for URL keys |
| **Test playbook** | [`playbooks/test_deb822_repository.yml`](../playbooks/test_deb822_repository.yml) |

Pure Bash replacement for `ansible.builtin.deb822_repository`: manages deb822 `.sources` files in `/etc/apt/sources.list.d/`. Callable as `bash.deb822_repository:`. Privilege escalation is internal (`sudo -n`); the file content is built and compared as the calling user, only the final install/removal is privileged.

The `.sources` file is **owned by the module**: it is rewritten with exactly the options you supply (user-added fields are not merged). Unsupported options are rejected with `<option> is not supported yet (see docs/COVERAGE.md)`.

## Examples

```yaml
- bash.deb822_repository:
    name: docker
    uris: https://download.docker.com/linux/ubuntu
    suites: noble
    components: [stable]
    architectures: [amd64]
    signed_by: https://download.docker.com/linux/ubuntu/gpg   # downloaded, installed as /etc/apt/keyrings/docker.asc

- bash.deb822_repository:
    name: vendor
    uris: https://deb.example.invalid/debian
    suites: ./                    # flat repository: suite is a path ending with /, no components
    signed_by: /usr/share/keyrings/vendor.gpg   # existing keyring path, written verbatim
    enabled: false

- bash.deb822_repository:
    name: docker
    state: absent                 # removes the .sources file and /etc/apt/keyrings/docker.{asc,gpg}
```

## Parameters

| Option | Type | Default (original) | Status |
|---|---|---|---|
| `name` | str | required | ✅ `[A-Za-z0-9._+-]+`; file `/etc/apt/sources.list.d/<name>.sources` |
| `state` | str | `present` | ✅ `present` / `absent` |
| `types` | list | `[deb]` | ✅ `deb`, `deb-src` |
| `uris` | list | - | ✅ required for `present` |
| `suites` | list | - | ✅ required for `present` |
| `components` | list | - | ✅ required unless every suite is an exact path ending with `/` (then it must be omitted) |
| `architectures` | list | - | ✅ `Architectures:` |
| `signed_by` | str | - | ✅ absolute keyring path (verbatim), fingerprint(s) (verbatim; apt resolves them in its trusted keyrings), inline armored key or `http(s)` URL (installed as `/etc/apt/keyrings/<name>.asc`, or `.gpg` if the key is binary) |
| `enabled` | bool | - | ✅ `Enabled: yes/no`, written only when given |
| `by_hash` | bool | - | ✅ `By-Hash: yes/no` |
| `check_date` | bool | - | ✅ `Check-Date:` |
| `check_valid_until` | bool | - | ✅ `Check-Valid-Until:` |
| `date_max_future` | int | - | ✅ `Date-Max-Future:` (seconds) |
| `pdiffs` | bool | - | ✅ `PDiffs:` |
| `languages` | list | - | ✅ `Languages:` (space separated) |
| `allow_insecure`, `allow_weak`, `allow_downgrade_to_insecure` | bool | - | ✅ `Allow-Insecure:`, `Allow-Weak:`, `Allow-Downgrade-To-Insecure:` |
| `mode` | raw | `0644` | ✅ also re-applied when only the mode differs. Quote octal modes: an unquoted YAML `0644` arrives as the integer `420` and is applied as `0420` (the module cannot tell it from a quoted `"420"`) |
| `install_python_debian` | bool | `false` | n/a for bash modules (accepted, ignored) |
| `exclude`, `include`, `inrelease_path`, `targets`, `trusted` | | | ⏳ not supported yet |
| `use_sudo` | str | `auto` | ✅ repo-wide: `auto` (sudo -n if not root) / `true` / `false` |

Field names follow `sources.list(5)` (checked against the Ubuntu man page). The previous invented `acquire_*` options (and their wrong `Acquire::...` output) are gone.

## Return values

Real output (harness, files redirected to a temp dir):

```json
{"changed": true, "failed": false, "msg": "Repository example configured", "rc": 0,
 "dest": "<root>/src/example.sources",
 "results": ["Wrote <root>/src/example.sources"],
 "invocation": {"module_args": {"name": "example", "signed_by": "/usr/share/keyrings/example.gpg",
   "use_sudo": false, "uris": ["https://deb.example.invalid/debian"], "suites": ["stable"], "components": ["main"]}}}
```

generating

```
Types: deb
URIs: https://deb.example.invalid/debian
Suites: stable
Components: main
Signed-By: /usr/share/keyrings/example.gpg
```

`key_dest` is returned when a key file was installed. An inline `signed_by` is never echoed (`<inline key>`). Check mode reports the change without writing (a URL key is still downloaded to compare).

## Sudoers

Exactly what runs through `sudo -n` (all arguments are fixed by the module; only the file names depend on `name`):

```
install -d -m 0755 -o root -g root /etc/apt/sources.list.d      # only when missing
install -d -m 0755 -o root -g root /etc/apt/keyrings            # only when a key is installed and the dir is missing
install -m <mode> -o root -g root <tmpfile> /etc/apt/sources.list.d/<name>.sources
install -m 0644 -o root -g root <tmpfile> /etc/apt/keyrings/<name>.asc|.gpg
rm -f /etc/apt/sources.list.d/<name>.sources /etc/apt/keyrings/<name>.asc /etc/apt/keyrings/<name>.gpg
```

```sudoers
deploy ALL=(root) NOPASSWD: /usr/bin/install -m * -o root -g root /tmp/* /etc/apt/sources.list.d/*, /usr/bin/install -m * -o root -g root /tmp/* /etc/apt/keyrings/*, /usr/bin/rm -f /etc/apt/sources.list.d/*, /usr/bin/rm -f /etc/apt/keyrings/*
```

**Warning:** the right to add an apt repository is effectively root-equivalent (the repository decides which packages and maintainer scripts are installed). Wildcards on `install`/`rm` paths are also unsafe (`..` and symlink tricks). Grant this only to accounts you would trust with root.

## Limitations

- The module needs `curl` or `wget` only for URL `signed_by`; the download runs as the calling user (not root).
- A fingerprint `signed_by` assumes the key is already in a keyring apt trusts; the module does not fetch it.
- Existing `.sources` files are replaced, not merged (the original module edits fields in place).
- `X-Repolib-Name` is not written.
- Validation: `date_max_future` must be a non-negative integer, `mode` an octal mode, names/components/architectures without whitespace.

## Breaking changes

- `acquire_by_hash`, `acquire_check_date`, `acquire_check_valid_until`, `acquire_date_max_future`, `acquire_pdiffs`, `acquire_languages`, `acquire_allow_insecure`, `acquire_allow_weak`, `acquire_allow_downgrade_to_insecure` removed; use the original names (`by_hash`, `check_date`, ...) which now work and write real deb822 fields.
- `signed_by` as URL / inline key now installs a keyring and writes its path (was written verbatim and unusable).
- `exclude`, `include`, `inrelease_path`, `targets`, `trusted` fail with "not supported yet" (were silently ignored or unknown).
- Booleans are written as `yes`/`no`; `Enabled:` is written whenever `enabled` is supplied (it used to be omitted for true).
- File installation uses `install -m -o root -g root` instead of `cp` + `chmod`; `state: absent` also removes the key file the module created.
- Components are required unless every suite is a path ending with `/`.
