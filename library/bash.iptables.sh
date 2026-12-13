#!/usr/bin/bash
# Copyright (C) 2026 ansible-bash-modules contributors
# This program is free software under the GNU GPL v3.0+ (see LICENSE).
# SPDX-License-Identifier: GPL-3.0-or-later
# ---- Ansible-native args bridge ----
# ansible-core runs old-style (non-Python) modules as `<module> <args_file>`.
# The file holds `key=value` pairs separated by spaces, each value quoted with
# Python's shlex.quote() (e.g. `line='a b'`, and `'"'"'` for a literal ').
# Tokenise it like a POSIX shell so values with spaces, globs or quotes arrive
# intact, then load the tokens into $@ for the module's key=value parser.
# Conversions:
#   _ansible_check_mode=True -> ANSIBLE_CHECK_MODE=true (other _ansible_* dropped)
#   True / False             -> true / false   (Python str() of a bool)
#   None                     -> option dropped, so the module default applies
#   ['a', 'b']               -> a,b            (Python str() of a list)
# The final argument list is also kept in ANSIBLE_ARGS for helper functions.
# Pure Bash (>= 4.2), no external dependencies.
ANSIBLE_CHECK_MODE=false
_ans_value() {
  local v="$1" out="" item q rest
  _ans_out="$v"
  case "$v" in
    True) _ans_out=true; return ;;
    False) _ans_out=false; return ;;
  esac
  if [ "$v" = "[]" ]; then _ans_out=""; return; fi
  local re_str="^\[['\"].*['\"]\]\$" re_num='^\[-?[0-9.]+(, -?[0-9.]+)*\]$'
  if [[ "$v" =~ $re_str ]] || [[ "$v" =~ $re_num ]]; then
    rest="${v:1:${#v}-2}"
    while [ -n "$rest" ]; do
      q="${rest:0:1}"
      item=""
      if [ "$q" = "'" ] || [ "$q" = '"' ]; then
        rest="${rest:1}"
        while [ -n "$rest" ]; do
          if [ "${rest:0:1}" = "\\" ]; then
            item+="${rest:1:1}"; rest="${rest:2}"
          elif [ "${rest:0:1}" = "$q" ]; then
            rest="${rest:1}"; break
          else
            item+="${rest:0:1}"; rest="${rest:1}"
          fi
        done
      else
        item="${rest%%, *}"
        rest="${rest:${#item}}"
        case "$item" in True) item=true ;; False) item=false ;; esac
      fi
      out+="${out:+,}$item"
      rest="${rest#, }"
    done
    _ans_out="$out"
  fi
}
if [ -n "${1:-}" ] && [ -f "$1" ] && [ -r "$1" ]; then
  _ans_line="$(cat "$1"; printf x)"; _ans_line="${_ans_line%x}"
  set --
  _ans_tok=""; _ans_have=false
  while [ -n "$_ans_line" ]; do
    _ans_c="${_ans_line:0:1}"
    case "$_ans_c" in
      "'")
        _ans_line="${_ans_line:1}"
        _ans_seg="${_ans_line%%\'*}"
        _ans_tok+="$_ans_seg"; _ans_have=true
        _ans_line="${_ans_line:${#_ans_seg}}"; _ans_line="${_ans_line:1}"
        ;;
      '"')
        _ans_line="${_ans_line:1}"; _ans_have=true
        while [ -n "$_ans_line" ]; do
          _ans_c="${_ans_line:0:1}"
          if [ "$_ans_c" = '"' ]; then _ans_line="${_ans_line:1}"; break; fi
          if [ "$_ans_c" = "\\" ]; then
            case "${_ans_line:1:1}" in
              '"'|"\\"|'$'|'`') _ans_c="${_ans_line:1:1}"; _ans_line="${_ans_line:1}" ;;
            esac
          fi
          _ans_tok+="$_ans_c"; _ans_line="${_ans_line:1}"
        done
        ;;
      "\\")
        _ans_tok+="${_ans_line:1:1}"; _ans_have=true; _ans_line="${_ans_line:2}"
        ;;
      ' '|$'\t'|$'\n'|$'\r')
        if [ "$_ans_have" = true ]; then set -- "$@" "$_ans_tok"; fi
        _ans_tok=""; _ans_have=false; _ans_line="${_ans_line:1}"
        ;;
      *)
        _ans_seg="${_ans_line%%[\'\"\\[:space:]]*}"
        _ans_tok+="$_ans_seg"; _ans_have=true
        _ans_line="${_ans_line:${#_ans_seg}}"
        ;;
    esac
  done
  if [ "$_ans_have" = true ]; then set -- "$@" "$_ans_tok"; fi
  _ans_n=$#
  for ((_ans_i = 0; _ans_i < _ans_n; _ans_i++)); do
    _ans_tok="$1"; shift
    case "$_ans_tok" in
      _ansible_check_mode=*)
        [ "${_ans_tok#*=}" = True ] && ANSIBLE_CHECK_MODE=true ;;
      _ansible_*) ;;
      *=None) ;;
      *=*) _ans_value "${_ans_tok#*=}"; set -- "$@" "${_ans_tok%%=*}=$_ans_out" ;;
    esac
  done
  unset _ans_out _ans_line _ans_tok _ans_have _ans_c _ans_seg _ans_n _ans_i
fi
ANSIBLE_ARGS=("$@")
# ---- end args bridge ----
# ansible-module: bash.iptables
# description: Manages iptables rules — pure Bash.
# options:
#   table:
#     description: The iptables table to operate on.
#     required: false
#     type: str
#     default: "filter"
#     choices: ["filter", "nat", "mangle", "raw", "security"]
#   chain:
#     description: The chain to operate on.
#     required: true
#     type: str
#   rule_num:
#     description: The rule number to delete/insert.
#     required: false
#     type: int
#   action:
#     description: Whether to insert (-I) or append (-A) a rule.
#     required: false
#     type: str
#     default: "append"
#     choices: ["insert", "append"]
#   protocol:
#     description: The protocol to match.
#     required: false
#     type: str
#   source:
#     description: Source specification (address[/mask]).
#     required: false
#     type: str
#   destination:
#     description: Destination specification (address[/mask]).
#     required: false
#     type: str
#   jump:
#     description: Target of the rule (e.g., ACCEPT, DROP, REJECT, RETURN).
#     required: false
#     type: str
#   in_interface:
#     description: Name of the interface via which a packet was received.
#     required: false
#     type: str
#   out_interface:
#     description: Name of the interface via which a packet is going to be sent.
#     required: false
#     type: str
#   fragment:
#     description: Match second and further fragments of fragmented packets.
#     required: false
#     type: bool
#     default: false
#   gateway:
#     description: The gateway to use for the rule.
#     required: false
#     type: str
#   set_counters:
#     description: Set packet and byte counters during insert/delete/append.
#     required: false
#     type: str
#   destination_port:
#     description: Destination port or port range to match.
#     required: false
#     type: str
#   source_port:
#     description: Source port or port range to match.
#     required: false
#     type: str
#   to_ports:
#     description: Destination port range for REDIRECT, DNAT, SNAT, and MASQUERADE.
#     required: false
#     type: str
#   to_source:
#     description: Source address for SNAT, MASQUERADE, REDIRECT.
#     required: false
#     type: str
#   to_destination:
#     description: Destination address for DNAT, SNAT, MASQUERADE, REDIRECT.
#     required: false
#     type: str
#   state:
#     description: Whether the rule should be present or absent.
#     required: true
#     type: str
#     choices: ["present", "absent"]
#   wait:
#     description: Maximum seconds to wait for xtables lock.
#     required: false
#     type: int
#   use_sudo:
#     description: Whether to sudo the operations. 'auto' (default) sudo if not root.
#     required: false
#     type: str
#     default: "auto"
#     choices: ["auto", true, false]

set -euo pipefail

# ---- Constants ----
MODULE_NAME="bash.iptables"
CHANGED=false
FAILED=false
MSG=""
RESULTS=()
STDOUT=""
STDERR=""

# ---- Defaults ----
table="filter"
chain=""
rule_num=""
action="append"
protocol=""
source=""
destination=""
jump=""
in_interface=""
out_interface=""
fragment=false
gateway=""
set_counters=""
destination_port=""
source_port=""
to_ports=""
to_source=""
to_destination=""
state=""
wait=""
use_sudo="auto"
# Accepted, not implemented (documented in docs/bash.iptables.md): validated only.
ip_version=""
match=""
comment=""
ctstate=""
v_set=""
v_flush=""
policy=""
rule=""

# ---- Helper: JSON-safe string quoting ----
jq_safe() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  printf '"%s"' "$s"
}

# ---- Helper: emit JSON result and exit ----
emit_result() {
  local out
  out="{"
  out+="\"changed\": $CHANGED,"
  out+="\"failed\": $FAILED,"
  out+="\"msg\": $(jq_safe "$MSG")"
  out+=",\"rc\": 0"

  if [ ${#RESULTS[@]} -gt 0 ]; then
    out+=",\"results\": ["
    local first=true
    for r in "${RESULTS[@]}"; do
      $first || out+=", "
      first=false
      out+=$(jq_safe "$r")
    done
    out+="]"
  fi

  if [ -n "$STDOUT" ]; then out+=",\"stdout\": $(jq_safe "$STDOUT")"; fi
  if [ -n "$STDERR" ]; then out+=",\"stderr\": $(jq_safe "$STDERR")"; fi

  out+=",\"invocation\": {\"module_args\": {"
  out+="\"table\": $(jq_safe "$table")"
  out+=",\"chain\": $(jq_safe "$chain")"
  out+=",\"rule_num\": $(jq_safe "$rule_num")"
  out+=",\"action\": $(jq_safe "$action")"
  out+=",\"protocol\": $(jq_safe "$protocol")"
  out+=",\"source\": $(jq_safe "$source")"
  out+=",\"destination\": $(jq_safe "$destination")"
  out+=",\"jump\": $(jq_safe "$jump")"
  out+=",\"in_interface\": $(jq_safe "$in_interface")"
  out+=",\"out_interface\": $(jq_safe "$out_interface")"
  out+=",\"fragment\": $(jq_safe "$fragment")"
  out+=",\"gateway\": $(jq_safe "$gateway")"
  out+=",\"set_counters\": $(jq_safe "$set_counters")"
  out+=",\"destination_port\": $(jq_safe "$destination_port")"
  out+=",\"source_port\": $(jq_safe "$source_port")"
  out+=",\"to_ports\": $(jq_safe "$to_ports")"
  out+=",\"to_source\": $(jq_safe "$to_source")"
  out+=",\"to_destination\": $(jq_safe "$to_destination")"
  out+=",\"state\": $(jq_safe "$state")"
  out+=",\"wait\": $(jq_safe "$wait")"
  out+=",\"use_sudo\": $(jq_safe "$use_sudo")"
  out+="}}}"

  echo "$out"
  if [ "$FAILED" = true ]; then exit 1; fi
  exit 0
}

command_exists() {
  command -v "$1" >/dev/null 2>&1
}

detect_sudo() {
  SUDO_PREFIX=""
  case "$use_sudo" in
    auto)
      if [ "$(id -u)" -ne 0 ]; then
        if command_exists sudo; then SUDO_PREFIX="sudo -n"; else FAILED=true; MSG="Running as non-root but sudo is not available."; emit_result; fi
      fi
      ;;
    true|True|TRUE|1|yes)
      if command_exists sudo; then SUDO_PREFIX="sudo -n"; else FAILED=true; MSG="use_sudo=true but sudo is not installed."; emit_result; fi
      ;;
  esac
}

run_cmd() {
  local args=()
  # Check mode: every run_cmd call changes the system, so skip it.
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
    STDOUT=""; STDERR=""; RC=0
    return 0
  fi
  if [ -n "$SUDO_PREFIX" ]; then args+=($SUDO_PREFIX); fi
  args+=("$@")
  set +e
  local tmp_stderr
  tmp_stderr=$(mktemp)
  STDOUT=$("${args[@]}" 2>"$tmp_stderr")
  RC=$?
  STDERR=$(cat "$tmp_stderr")
  rm -f "$tmp_stderr"
  return 0
}

# ---- Argument parsing ----
while [ $# -gt 0 ]; do
  case "$1" in
    table=*) table="${1#*=}" ;;
    chain=*) chain="${1#*=}" ;;
    rule_num=*) rule_num="${1#*=}" ;;
    action=*) action="${1#*=}" ;;
    protocol=*) protocol="${1#*=}" ;;
    source=*) source="${1#*=}" ;;
    destination=*) destination="${1#*=}" ;;
    jump=*) jump="${1#*=}" ;;
    in_interface=*) in_interface="${1#*=}" ;;
    out_interface=*) out_interface="${1#*=}" ;;
    fragment=*) fragment="${1#*=}" ;;
    gateway=*) gateway="${1#*=}" ;;
    set_counters=*) set_counters="${1#*=}" ;;
    destination_port=*) destination_port="${1#*=}" ;;
    source_port=*) source_port="${1#*=}" ;;
    to_ports=*) to_ports="${1#*=}" ;;
    to_source=*) to_source="${1#*=}" ;;
    to_destination=*) to_destination="${1#*=}" ;;
    state=*) state="${1#*=}" ;;
    wait=*) wait="${1#*=}" ;;
    use_sudo=*) use_sudo="${1#*=}" ;;
    ip_version=*) ip_version="${1#*=}" ;;  # accepted, not implemented
    match=*) match="${1#*=}" ;;  # accepted, not implemented
    comment=*) comment="${1#*=}" ;;  # accepted, not implemented
    ctstate=*) ctstate="${1#*=}" ;;  # accepted, not implemented
    set=*) v_set="${1#*=}" ;;  # accepted, not implemented
    flush=*) v_flush="${1#*=}" ;;  # accepted, not implemented
    policy=*) policy="${1#*=}" ;;  # accepted, not implemented
    rule=*) rule="${1#*=}" ;;  # accepted, not implemented
  esac
  shift
done

# ---- Validate input (before any host access) ----
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }
_fail() { FAILED=true; MSG="$1"; emit_result; }

_unknown=""
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  case "${_a%%=*}" in
    table|chain|rule_num|action|protocol|source|destination|jump|in_interface|out_interface|\
    fragment|gateway|set_counters|destination_port|source_port|to_ports|to_source|to_destination|\
    state|wait|use_sudo) ;;
    ip_version|match|comment|ctstate|set|flush|policy|rule) ;;  # accepted, not implemented
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"

[ -n "$chain" ] || _fail "chain is required"
[ -n "$state" ] || _fail "state is required"

case "$table" in
  filter|nat|mangle|raw|security) ;;
  *) _fail "table must be one of: filter, nat, mangle, raw, security; got '$table'" ;;
esac

case "$action" in
  insert|append) ;;
  *) _fail "action must be one of: insert, append; got '$action'" ;;
esac

case "$state" in
  present|absent) ;;
  *) _fail "state must be one of: present, absent; got '$state'" ;;
esac

case "$ip_version" in
  ""|ipv4|ipv6) ;;
  *) _fail "ip_version must be one of: ipv4, ipv6; got '$ip_version'" ;;
esac

case "$policy" in
  ""|ACCEPT|DROP|QUEUE|RETURN) ;;
  *) _fail "policy must be one of: ACCEPT, DROP, QUEUE, RETURN; got '$policy'" ;;
esac

if [ -n "$protocol" ]; then
  # Any protocol name from /etc/protocols (tcp, sctp, esp, gre, ...) or a number 0-255,
  # optionally negated with a leading '!'.
  _pv="${protocol#!}"; _pv="${_pv#"${_pv%%[![:space:]]*}"}"
  if [[ "$_pv" =~ ^[0-9]+$ ]]; then
    [ "${#_pv}" -le 3 ] && [ $((10#$_pv)) -le 255 ] || _fail "protocol must be a protocol name (e.g. tcp, udp, icmp, all) or a number 0-255; got '$protocol'"
  else
    [[ "$_pv" =~ ^[A-Za-z0-9_-]+$ ]] || _fail "protocol must be a protocol name (e.g. tcp, udp, icmp, all) or a number 0-255; got '$protocol'"
  fi
fi

[ -z "$rule_num" ] || [[ "$rule_num" =~ ^[0-9]+$ ]] || _fail "rule_num must be a non-negative integer; got '$rule_num'"
[ -z "$wait" ] || [[ "$wait" =~ ^[0-9]+$ ]] || _fail "wait must be a non-negative integer; got '$wait'"
if [ "$action" = insert ] && [ "$state" = present ] && [ -z "$rule_num" ]; then
  _fail "rule_num is required when action=insert"
fi

for _b in fragment v_set v_flush; do
  _v="${!_b}"
  if [ -n "$_v" ]; then
    _n="$(_norm_bool "$_v")"
    _label="$_b"; [ "$_b" = v_set ] && _label=set; [ "$_b" = v_flush ] && _label=flush
    [ "$_n" != INVALID ] || _fail "$_label must be a boolean (true/false/yes/no); got '$_v'"
    printf -v "$_b" '%s' "$_n"
  fi
done
[ -n "$fragment" ] || fragment=false

for _p in source_port destination_port; do
  _v="${!_p}"
  if [ -n "$_v" ]; then
    # Ports, service names, ranges (':'), comma lists, optional leading '!'; no whitespace/metacharacters.
    [[ "$_v" =~ ^!?[A-Za-z0-9_.+:,-]+$ ]] || _fail "$_p must be a port, service name or range (e.g. 80, 80:443, 80,443, http); got '$_v'"
    # Purely numeric parts must be valid ports.
    while IFS= read -r _n; do
      [[ "$_n" =~ ^[0-9]+$ ]] || continue
      [ "${#_n}" -le 5 ] && [ "$((10#$_n))" -ge 0 ] && [ "$((10#$_n))" -le 65535 ] || _fail "$_p must be between 0 and 65535; got '$_v'"
    done < <(printf '%s\n' "${_v#!}" | tr ':,' '\n\n')
  fi
done

if [ -n "$ctstate" ]; then
  IFS=',' read -r -a _cts <<< "$ctstate"
  for _c in "${_cts[@]}"; do
    case "$_c" in
      NEW|ESTABLISHED|RELATED|INVALID|UNTRACKED) ;;
      *) _fail "ctstate must be a comma-separated list of: NEW, ESTABLISHED, RELATED, INVALID, UNTRACKED; got '$ctstate'" ;;
    esac
  done
fi

if [ -n "$to_destination" ] && [ "$jump" != "DNAT" ]; then _fail "to_destination requires jump=DNAT"; fi
if [ -n "$to_source" ] && [ "$jump" != "SNAT" ]; then _fail "to_source requires jump=SNAT"; fi

case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

detect_sudo

# Check if rule exists
rule_exists() {
  full_cmd=()
  if [ -n "$SUDO_PREFIX" ]; then full_cmd+=($SUDO_PREFIX); fi
  full_cmd+=(iptables)
  [ -n "$wait" ] && full_cmd+=("--wait" "$wait")
  full_cmd+=("-t" "$table" "-C" "$chain")
  [ -n "$protocol" ] && full_cmd+=("-p" "$protocol")
  [ -n "$source" ] && full_cmd+=("-s" "$source")
  [ -n "$destination" ] && full_cmd+=("-d" "$destination")
  [ -n "$jump" ] && full_cmd+=("-j" "$jump")
  [ -n "$in_interface" ] && full_cmd+=("-i" "$in_interface")
  [ -n "$out_interface" ] && full_cmd+=("-o" "$out_interface")
  [ "$fragment" = true ] && full_cmd+=("-f")
  [ -n "$gateway" ] && full_cmd+=("--gateway" "$gateway")
  [ -n "$set_counters" ] && full_cmd+=("--set-counters" "$set_counters")
  [ -n "$destination_port" ] && full_cmd+=("--dport" "$destination_port")
  [ -n "$source_port" ] && full_cmd+=("--sport" "$source_port")
  [ -n "$to_ports" ] && full_cmd+=("--to-ports" "$to_ports")
  [ -n "$to_source" ] && full_cmd+=("--to-source" "$to_source")
  [ -n "$to_destination" ] && full_cmd+=("--to-destination" "$to_destination")
  set +e
  "${full_cmd[@]}" >/dev/null 2>&1
  local rc=$?
  set -e
  return $rc
}

# Main logic
CMD=()
case "$state" in
  present)
    if ! rule_exists; then
      CHANGED=true
      
      CMD=()
      if [ -n "$SUDO_PREFIX" ]; then CMD+=($SUDO_PREFIX); fi
      CMD+=(iptables)
      [ -n "$wait" ] && CMD+=("--wait" "$wait")
      CMD+=("-t" "$table")
      
      case "$action" in
        insert)
          [ -z "$rule_num" ] && { FAILED=true; MSG="rule_num is required for action=insert"; emit_result; }
          CMD+=("-I" "$chain" "$rule_num")
          ;;
        append|*)
          CMD+=("-A" "$chain")
          ;;
      esac
      
      [ -n "$protocol" ] && CMD+=("-p" "$protocol")
      [ -n "$source" ] && CMD+=("-s" "$source")
      [ -n "$destination" ] && CMD+=("-d" "$destination")
      [ -n "$jump" ] && CMD+=("-j" "$jump")
      [ -n "$in_interface" ] && CMD+=("-i" "$in_interface")
      [ -n "$out_interface" ] && CMD+=("-o" "$out_interface")
      [ "$fragment" = true ] && CMD+=("-f")
      [ -n "$gateway" ] && CMD+=("--gateway" "$gateway")
      [ -n "$set_counters" ] && CMD+=("--set-counters" "$set_counters")
      [ -n "$destination_port" ] && CMD+=("--dport" "$destination_port")
      [ -n "$source_port" ] && CMD+=("--sport" "$source_port")
      [ -n "$to_ports" ] && CMD+=("--to-ports" "$to_ports")
      [ -n "$to_source" ] && CMD+=("--to-source" "$to_source")
      [ -n "$to_destination" ] && CMD+=("--to-destination" "$to_destination")
      
      run_cmd "${CMD[@]}"
      if [ "$RC" -ne 0 ]; then
        FAILED=true
        MSG="Failed to add iptables rule: $STDERR"
        emit_result
      fi
      
      RESULTS+=("Added iptables rule in table '$table' chain '$chain'")
    else
      RESULTS+=("iptables rule already present in table '$table' chain '$chain'")
    fi
    ;;
  
  absent)
    if rule_exists; then
      CHANGED=true
      CMD=()
      if [ -n "$SUDO_PREFIX" ]; then CMD+=($SUDO_PREFIX); fi
      CMD+=(iptables)
      [ -n "$wait" ] && CMD+=("--wait" "$wait")
      CMD+=("-t" "$table")
      CMD+=("-D" "$chain")
      
      [ -n "$protocol" ] && CMD+=("-p" "$protocol")
      [ -n "$source" ] && CMD+=("-s" "$source")
      [ -n "$destination" ] && CMD+=("-d" "$destination")
      [ -n "$jump" ] && CMD+=("-j" "$jump")
      [ -n "$in_interface" ] && CMD+=("-i" "$in_interface")
      [ -n "$out_interface" ] && CMD+=("-o" "$out_interface")
      [ "$fragment" = true ] && CMD+=("-f")
      [ -n "$gateway" ] && CMD+=("--gateway" "$gateway")
      [ -n "$set_counters" ] && CMD+=("--set-counters" "$set_counters")
      [ -n "$destination_port" ] && CMD+=("--dport" "$destination_port")
      [ -n "$source_port" ] && CMD+=("--sport" "$source_port")
      [ -n "$to_ports" ] && CMD+=("--to-ports" "$to_ports")
      [ -n "$to_source" ] && CMD+=("--to-source" "$to_source")
      [ -n "$to_destination" ] && CMD+=("--to-destination" "$to_destination")
      
      run_cmd "${CMD[@]}"
      if [ "$RC" -ne 0 ]; then
        FAILED=true
        MSG="Failed to delete iptables rule: $STDERR"
        emit_result
      fi
      
      RESULTS+=("Deleted iptables rule from table '$table' chain '$chain'")
    else
      RESULTS+=("iptables rule already absent from table '$table' chain '$chain'")
    fi
    ;;
esac

if [ "$CHANGED" = false ]; then
  MSG="Nothing to do — iptables rule is already in the desired state"
else
  MSG="iptables rule updated successfully"
fi

emit_result