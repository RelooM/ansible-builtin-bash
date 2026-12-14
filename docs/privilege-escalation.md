# Privilege escalation

[← Back to overview](../README.md)

Modules handle `sudo` internally, so no `become:` is needed in your playbooks. Every escalated command is run as `sudo -n` (non-interactive: it fails instead of asking for a password). Read-only queries run without sudo where possible (for example `rpm -q`, `getent`, `systemctl is-active`, `sysctl -n`); some modules retry a refused query with sudo, and `bash.subscription_manager` runs every call through sudo.

Every module supports the `use_sudo` parameter (`yes`/`no` are accepted as `true`/`false`):

| Value | Behavior |
|-------|----------|
| `auto` (default) | Uses `sudo -n` when the user is not root, no sudo when root. `bash.get_url` only escalates when the user cannot write the destination or the staging directory; `bash.known_hosts` only when the directory of the file is not writable |
| `true` | Always uses `sudo -n` |
| `false` | Never uses sudo |

## About sudoers rules

Package managers (`apt`, `dnf`, `yum`, `dpkg`), file writes (`tee`, `mv`, `install`, `cp`) and wildcard `systemctl` / `usermod` rules are effectively root-equivalent: whoever may run them can become root. A narrow sudoers file therefore protects against *mistakes*, not against a malicious user of that account. Each module's doc has a "Sudo"/"Sudoers" section that lists the exact commands it runs through `sudo -n` and a sudoers line that covers them; use those as a starting point and treat them as a privileged grant.
