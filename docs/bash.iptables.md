# bash.iptables

[← Back to overview](../README.md)

| | |
|---|---|
| **Replaces** | `ansible.builtin.iptables` |
| **Distros** | 🔀 Cross-distro |
| **Option coverage** | 27 of 46 options (59%) ([details](COVERAGE.md#bashiptables)) |
| **Needs** | `bash`, coreutils, `iptables` (and `ip6tables` for ipv6) |
| **Test playbook** | [`playbooks/test_iptables.yml`](../playbooks/test_iptables.yml) |

Manages iptables/ip6tables rules, chain policies and flushes, callable as **`bash.iptables:`**. Original module: `ansible.builtin.iptables`.

A rule is only created if all given options are used: nothing is silently ignored any more (earlier versions accepted `ctstate`, `match`, `comment`, ... and dropped them, so an "allow established" rule became `-A INPUT -j ACCEPT`, i.e. **accept everything**).

## Parameters

Status: ✅ implemented, ⚠ partial, ⏳ not supported yet (module fails with `<option> is not supported yet (see docs/COVERAGE.md)`).

| Parameter | Type | Default (original) | Status |
|---|---|---|---|
| `table` | str | `filter` | ✅ `filter`, `nat`, `mangle`, `raw`, `security` |
| `chain` | str | — | ✅ required, except `flush` of a whole table |
| `state` | str | `present` | ✅ `present`, `absent` (now defaults to `present`) |
| `action` | str | `append` | ✅ `append` (`-A`), `insert` (`-I`) |
| `rule_num` | int | — | ✅ with `action: insert`, default position **1** (original). Rejected with `append` or `state: absent` |
| `ip_version` | str | `ipv4` | ⚠ `ipv4` (`iptables`), `ipv6` (`ip6tables`); `both` → `ip_version=both is not supported yet` |
| `protocol` | str | — | ✅ name or number, `!` negation |
| `source`, `destination` | str | — | ✅ |
| `in_interface`, `out_interface` | str | — | ✅ |
| `source_port` | str | — | ✅ `--sport`; one port, service or `first:last` range |
| `destination_port` | str | — | ✅ `--dport`; same. Comma lists are rejected: use `destination_ports` |
| `destination_ports` | list | `[]` | ✅ `-m multiport --dports a,b,c`, needs `protocol`, exclusive with `destination_port` |
| `match` | list | `[]` | ✅ one `-m <name>` per entry |
| `ctstate` | list | `[]` | ✅ `-m conntrack --ctstate A,B` |
| `comment` | str | — | ✅ `-m comment --comment` (≤ 256 chars) |
| `jump` | str | — | ✅ `-j` (placed after all matches) |
| `to_ports`, `to_source`, `to_destination`, `gateway`, `set_counters`, `wait` | | | ✅ (`to_source` needs `jump: SNAT`, `to_destination` needs `jump: DNAT`) |
| `fragment` | bool | — | ⚠ boolean → `-f` (original module takes a string with `!` negation) |
| `policy` | str | — | ✅ `iptables -P <chain> <ACCEPT\|DROP\|QUEUE\|RETURN>`; idempotent (reads `-S`) |
| `flush` | bool | `false` | ✅ `-F [chain]`; idempotent (nothing to flush → unchanged). Cannot be combined with rule options or `policy` |
| `chain_management`, `dst_range`, `src_range`, `gid_owner`, `uid_owner`, `goto`, `icmp_type`, `limit`, `limit_burst`, `log_level`, `log_prefix`, `match_set`, `match_set_flags`, `numeric`, `reject_with`, `set_dscp_mark`, `set_dscp_mark_class`, `syn`, `tcp_flags` | | | ⏳ |
| `use_sudo` | str | `auto` | module-specific: `auto` (sudo only when not root), `true`, `false` |

Removed (not in the original module): `set`, `rule`.

The presence check (`-C`), the add (`-A`/`-I`) and the delete (`-D`) are built by the same code, so the check always matches exactly the rule that is added. `-C` exit 0 = present, 1 = absent, anything else fails the module.

## Examples

```yaml
- name: Allow established and related traffic
  bash.iptables:
    chain: INPUT
    ctstate: [ESTABLISHED, RELATED]
    jump: ACCEPT
    comment: allow established
- name: Allow web ports
  bash.iptables:
    chain: INPUT
    protocol: tcp
    destination_ports: [80, 443]
    jump: ACCEPT
- name: Insert an SSH rule at the top
  bash.iptables:
    chain: INPUT
    action: insert
    protocol: tcp
    destination_port: "22"
    jump: ACCEPT
- name: Default-drop INPUT (do this LAST, after the SSH rule!)
  bash.iptables:
    chain: INPUT
    policy: DROP
```

The rules are not persisted across reboots (use your distribution's save mechanism).

## Return values

Real output (iptables stubbed, rule absent):

```json
{"changed": true,"failed": false,"msg": "iptables updated successfully","rc": 0,"results": ["Added iptables rule in table 'filter' chain 'INPUT'"],"invocation": {"module_args": {"table": "filter","state": "present","action": "append","ip_version": "ipv4","chain": "INPUT","jump": "ACCEPT","ctstate": "ESTABLISHED,RELATED","comment": "established","fragment": false,"flush": false,"use_sudo": "auto"}}}
```

## Sudo

iptables needs root even for queries (`-C`, `-S`), so everything runs as `sudo -n iptables|ip6tables ...`.

```sudo
deploy ALL=(root) NOPASSWD: /usr/sbin/iptables *, /usr/sbin/ip6tables *
```

WARNING: `iptables *` is root-equivalent for the network: the holder can open or close every port, redirect traffic, or lock everybody (including Ansible) out. Wildcards cannot narrow it; if you need less, list full argv lines (for example `/usr/sbin/iptables -t filter -C INPUT -p tcp --dport 22 -j ACCEPT`).

## Limitations

- Rules are not saved to disk.
- Only the options above; the other options of the original module are not supported yet.
- `ip_version: both` is not supported.
