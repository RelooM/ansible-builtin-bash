# bash.get_url

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.get_url` |
| **Distros** | 🔀 Cross-distro |
| **Option coverage** | 8 of 30 options (27%) ([details](COVERAGE.md#bashget_url)) |
| **Needs** | `bash`, coreutils, `curl`, `awk`; `sha*sum` for `checksum` |
| **Test playbook** | [`playbooks/test_get_url.yml`](../playbooks/test_get_url.yml) |

Pure-Bash `ansible.builtin.get_url`, callable as `bash.get_url:`. Downloads a URL to a file. `curl` always runs as the connecting user, never as root. The data goes into a temp file in the destination directory (created with `sudo -n` when the user cannot write there), the checksum is verified and the mode applied, and then the temp file is renamed over `dest` (atomic). This also works with `fs.protected_regular=2` (Ubuntu default). Needs `bash`, `curl` and coreutils.

## Examples

Exercised by `playbooks/test_get_url.yml` or the harness.

```yaml
- name: Download (skipped when dest exists, like the original module with force=false)
  bash.get_url:
    url: "file:///tmp/bashmods_get_url_src.txt"
    dest: /tmp/bashmods_get_url_test.txt
    mode: "0644"            # also enforced on an existing file

- name: Download into a root-owned directory with a checksum (uses sudo -n for the file ops)
  bash.get_url:
    url: https://example.com/tool.tar.gz
    dest: /opt/tools/tool.tar.gz
    checksum: "sha256:<64 hex digits>"

- name: Re-download every time, replace only when the content changed
  bash.get_url:
    url: https://example.com/data.csv
    dest: /srv/data.csv
    force: true
```

## Parameters

Every option of `ansible.builtin.get_url`. Options marked ⏳ are rejected with `<option> is not supported yet (see docs/COVERAGE.md)`.

| Name | Type | Default | Status |
|---|---|---|---|
| `url` | str | — (required) | ✅ supported (`http`, `https`, `ftp`, `file`; `file://` is read with the user's permissions; a password in the URL is masked in the output, but it is still an argument of `curl` and visible in `ps` on the managed host) |
| `dest` | path | — (required) | ⚠ partial: if `dest` is a directory, the file name is the last URL path segment (no `Content-Disposition`) |
| `checksum` | str | `""` | ⚠ partial: `<algo>:<hex>` with `sha512`, `sha384`, `sha256`, `sha224`, `sha1`, `md5`; the `<algo>:<url>` form is not supported yet |
| `force` | bool | `false` | ✅ supported |
| `mode` | raw | — | ✅ supported (octal string such as `"0644"` or symbolic such as `u=rw,g=r,o=r`; enforced on an existing file too. Quote octal modes: an unquoted YAML `0644` arrives as the integer `420`) |
| `tmp_dest` | path | — | ✅ supported (staging directory; defaults to the directory of `dest`) |
| `validate_certs` | bool | `true` | ✅ supported (`curl -k` when false) |
| `use_proxy` | bool | `true` | ✅ supported (`curl --noproxy '*'` when false; otherwise the usual proxy environment variables apply) |
| `backup` | bool | `false` | ⏳ not supported yet |
| `decompress` | bool | `true` | ⏳ not supported yet (curl does not request compressed transfer, so the file arrives uncompressed) |
| `headers` | dict | — | ⏳ not supported yet |
| `http_agent` | str | `ansible-httpget` | ⏳ not supported yet (curl's default user agent is sent) |
| `timeout` | int | `10` | ⏳ not supported yet (no timeout is applied) |
| `url_username` (alias `username`), `url_password` (alias `password`), `force_basic_auth`, `use_gssapi`, `use_netrc` (`true`) | — | — | ⏳ not supported yet (curl does not read `~/.netrc`) |
| `client_cert`, `client_key`, `ciphers`, `unredirected_headers` | — | — | ⏳ not supported yet |
| `owner`, `group`, `attributes` (alias `attr`), `selevel`, `serole`, `setype`, `seuser`, `unsafe_writes` | — | — | ⏳ not supported yet (a replaced file keeps its mode/owner; a new file gets the umask default, or root:root when sudo was used) |
| `use_sudo` (repo extension) | str | `auto` | `auto` = `sudo -n` for the file operations only when not root and the user cannot write the destination (or `tmp_dest`, or an existing `dest`); `true` = always; `false` = never |

Behaviour (as in the original module):

- An existing `dest` is not downloaded again unless `force: true` or a given `checksum` differs. If `mode` differs, only the mode is changed.
- After a download, `dest` is replaced only when its SHA-1 differs from the download.
- A checksum mismatch fails the task and leaves no file behind.

## Return values

Real output of the first example:

```json
{
  "changed": true,
  "failed": false,
  "msg": "OK",
  "url": "file:///tmp/demo/src.txt",
  "dest": "/tmp/demo/out.txt",
  "checksum_src": "f572d396fae9206628714fb2ce00f72e94f2258f",
  "size": 6,
  "invocation": {
    "module_args": {
      "url": "file:///tmp/demo/src.txt",
      "dest": "/tmp/demo/out.txt",
      "checksum": "",
      "mode": "0644",
      "tmp_dest": null,
      "force": false,
      "validate_certs": true,
      "use_proxy": true,
      "use_sudo": "false"
    }
  }
}
```

`checksum_dest` (SHA-1 of the previous file) is added when `dest` existed. When nothing was downloaded, `msg` is `file already exists`. A checksum mismatch returns `failed: true` and `msg: The checksum for <dest> did not match <expected>; it was <actual>.`

## Sudo

Only the file operations are escalated; `curl` itself never runs as root. Commands (`<d>` = staging directory, i.e. `tmp_dest` or the directory of `dest`):

```
sudo -n mktemp <d>/.get_url.XXXXXX
sudo -n cp -p -- <dest> <d>/.get_url.XXXXXX     # existing dest (keep mode/owner)
sudo -n chmod <umask-mode> -- <d>/.get_url.XXXXXX  # new dest
sudo -n tee -- <d>/.get_url.XXXXXX              # receives curl's output on stdin
sudo -n sha1sum|<algo>sum -- <d>/.get_url.XXXXXX   # only if the temp file is not readable by the user
sudo -n chmod <mode> -- <d>/.get_url.XXXXXX|<dest>
sudo -n mv -f -- <d>/.get_url.XXXXXX <dest>
sudo -n rm -f -- <d>/.get_url.XXXXXX            # cleanup on failure / no change
```

```sudo
deploy ALL=(root) NOPASSWD: /usr/bin/mktemp /opt/tools/.get_url.XXXXXX, \
  /usr/bin/tee -- /opt/tools/.get_url.*, /usr/bin/chmod * -- /opt/tools/*, \
  /usr/bin/cp -p -- /opt/tools/*, /usr/bin/mv -f -- /opt/tools/.get_url.* /opt/tools/*, \
  /usr/bin/rm -f -- /opt/tools/.get_url.*
```

> ⚠ **Root-equivalent.** Wildcards in sudoers match spaces and extra arguments, so `tee`, `cp`, `mv`, `chmod` and `rm` with `*` allow writing, moving or re-permissioning any file. Downloading into a root-owned path (for example a binary later run by root) also hands the URL's owner code execution as root. Treat this as full root access.

## Limitations

- See the ⏳ rows: no authentication, headers, timeouts, backups or owner/group handling yet.
- Check mode does not contact the server. It reports `changed: true` when `dest` is missing (the original module sends a HEAD request).

## Input validation

Checked before any download or sudo; failures return `failed: true` and exit 1.

- `url` and `dest` are required. `url` must match `^(https?|ftp|file)://\S+$`, and `dest`/`tmp_dest` must be absolute paths.
- `checksum` must be `<algo>:<hex>` with the right hex length (upper-case hex is accepted).
- `mode` must be octal (`0644`, `644`) or symbolic (`u=rw,g=r`).
- `force`, `validate_certs`, `use_proxy` must be booleans, and `use_sudo` must be `auto`/`true`/`false`/`yes`/`no`.
- Unknown parameters fail with `Unsupported parameter(s): …`.
