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
# description: Manages iptables rules — pure Bash. Brother: ansible.builtin.iptables.
# options:
#   table: {default: filter, choices: [filter, nat, mangle, raw, security]}
#   chain: {type: str, description: "Required except for flush of a whole table"}
#   state: {default: present, choices: [present, absent]}
#   action: {default: append, choices: [append, insert]}
#   rule_num: {type: int, description: "With action=insert; default position 1"}
#   ip_version: {default: ipv4, choices: [ipv4, ipv6]}   # both: not supported yet (see docs/COVERAGE.md)
#   protocol, source, destination, in_interface, out_interface, jump, gateway, set_counters, to_ports, to_source, to_destination: str
#   destination_port, source_port: {type: str, description: "single port, service name or first:last range"}
#   destination_ports: {type: list, description: "-m multiport --dports; needs protocol"}
#   match: {type: list, description: "-m <name> for each entry"}
#   ctstate: {type: list, description: "-m conntrack --ctstate A,B"}
#   comment: {type: str, description: "-m comment --comment"}
#   fragment: {type: bool, default: false, description: "-f"}
#   policy: {choices: [ACCEPT, DROP, QUEUE, RETURN], description: "iptables -P <chain>"}
#   flush: {type: bool, default: false, description: "iptables -F [chain]"}
#   wait: {type: int}
#   use_sudo: {default: auto, choices: [auto, true, false]}
# Not supported yet (fail with a message): chain_management, dst_range, gid_owner, goto, icmp_type,
#   limit, limit_burst, log_level, log_prefix, match_set, match_set_flags, numeric, reject_with,
#   set_dscp_mark, set_dscp_mark_class, src_range, syn, tcp_flags, uid_owner, ip_version=both.
# Result channel: the module body runs in a background subshell whose stdout
# is /dev/null and appends its JSON result to the private file $_bm_res; this
# parent waits for it and prints exactly one JSON object. No child process
# inherits Ansible's stdout, so sudo's pam_systemd OSC 3008 sequences cannot
# reach the result and a daemon started here cannot hold the task's stdout
# open. The parent removes the file on exit and stops the body on HUP/INT/TERM.
_bm_res="$(mktemp "${TMPDIR:-/tmp}/bash-module.XXXXXX" 2>/dev/null)" || {
  printf '%s\n' '{"changed": false, "failed": true, "msg": "cannot create a temp file for the module result"}'; exit 1; }
_bm_pid=""
trap 'rm -f -- "$_bm_res" >/dev/null 2>&1' EXIT
trap '[ -z "$_bm_pid" ] || kill -TERM "$_bm_pid" 2>/dev/null; exit 129' HUP
trap '[ -z "$_bm_pid" ] || kill -TERM "$_bm_pid" 2>/dev/null; exit 130' INT
trap '[ -z "$_bm_pid" ] || kill -TERM "$_bm_pid" 2>/dev/null; exit 143' TERM
(

set -euo pipefail

# ---- Constants ----
MODULE_NAME="bash.iptables"
CHANGED=false
FAILED=false
MSG=""
RESULTS=()
STDOUT=""
STDERR=""
RC=0
SUDO_PREFIX=""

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
destination_ports=""
source_port=""
to_ports=""
to_source=""
to_destination=""
state="present"
wait=""
use_sudo="auto"
ip_version="ipv4"
match=""
comment=""
ctstate=""
flush=false
policy=""

# ---- Helper: JSON-safe string quoting ----
jq_safe() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}
jq_bool() { case "$1" in true|false) printf '%s' "$1" ;; *) jq_safe "$1" ;; esac; }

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
  out+=",\"state\": $(jq_safe "$state")"
  out+=",\"action\": $(jq_safe "$action")"
  out+=",\"ip_version\": $(jq_safe "$ip_version")"
  local k
  for k in chain rule_num protocol source destination jump in_interface out_interface gateway \
           set_counters destination_port destination_ports source_port to_ports to_source to_destination \
           wait match ctstate comment policy; do
    [ -n "${!k}" ] && out+=",\"$k\": $(jq_safe "${!k}")"
  done
  out+=",\"fragment\": $(jq_bool "$fragment")"
  out+=",\"flush\": $(jq_bool "$flush")"
  out+=",\"use_sudo\": $(jq_safe "$use_sudo")"
  out+="}}}"

  echo "$out" >>"$_bm_res"
  if [ "$FAILED" = true ]; then exit 1; fi
  exit 0
}

command_exists() {
  command -v "$1" >/dev/null 2>&1
}

# Always sudo -n.
detect_sudo() {
  SUDO_PREFIX=""
  if [ "$use_sudo" = true ] || { [ "$use_sudo" = auto ] && [ "$(id -u)" -ne 0 ]; }; then
    if command_exists sudo; then SUDO_PREFIX="sudo -n"; else FAILED=true; MSG="sudo is required (use_sudo=$use_sudo) but not found."; emit_result; fi
  fi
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

# Read-only query (needs root too): sets STDOUT/STDERR/RC, ignores check mode.
run_query() {
  local args=()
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

_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }
_fail() { FAILED=true; MSG="$1"; emit_result; }

# ---- Parse and validate input (before any host access) ----
_unknown=""
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  _v="${_a#*=}"
  case "${_a%%=*}" in
    table) table="$_v" ;;
    chain) chain="$_v" ;;
    rule_num) rule_num="$_v" ;;
    action) action="$_v" ;;
    protocol) protocol="$_v" ;;
    source) source="$_v" ;;
    destination) destination="$_v" ;;
    jump) jump="$_v" ;;
    in_interface) in_interface="$_v" ;;
    out_interface) out_interface="$_v" ;;
    fragment) fragment="$_v" ;;
    gateway) gateway="$_v" ;;
    set_counters) set_counters="$_v" ;;
    destination_port) destination_port="$_v" ;;
    destination_ports) destination_ports="$_v" ;;
    source_port) source_port="$_v" ;;
    to_ports) to_ports="$_v" ;;
    to_source) to_source="$_v" ;;
    to_destination) to_destination="$_v" ;;
    state) state="$_v" ;;
    wait) wait="$_v" ;;
    use_sudo) use_sudo="$_v" ;;
    ip_version) ip_version="$_v" ;;
    match) match="$_v" ;;
    comment) comment="$_v" ;;
    ctstate) ctstate="$_v" ;;
    flush) flush="$_v" ;;
    policy) policy="$_v" ;;
    chain_management|dst_range|gid_owner|goto|icmp_type|limit|limit_burst|log_level|log_prefix|\
    match_set|match_set_flags|numeric|reject_with|set_dscp_mark|set_dscp_mark_class|src_range|syn|\
    tcp_flags|uid_owner)
      _fail "${_a%%=*} is not supported yet (see docs/COVERAGE.md)" ;;
    *) case ", $_unknown, " in *", ${_a%%=*}, "*) ;; *) _unknown+="${_unknown:+, }${_a%%=*}" ;; esac ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"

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
  ipv4|ipv6) ;;
  both) _fail "ip_version=both is not supported yet (see docs/COVERAGE.md)" ;;
  *) _fail "ip_version must be one of: ipv4, ipv6; got '$ip_version'" ;;
esac
case "$policy" in
  ""|ACCEPT|DROP|QUEUE|RETURN) ;;
  *) _fail "policy must be one of: ACCEPT, DROP, QUEUE, RETURN; got '$policy'" ;;
esac

for _b in fragment flush; do
  _v="${!_b}"
  if [ -n "$_v" ]; then
    _n="$(_norm_bool "$_v")"
    [ "$_n" != INVALID ] || _fail "$_b must be a boolean (true/false/yes/no); got '$_v'"
    printf -v "$_b" '%s' "$_n"
  fi
done
[ -n "$fragment" ] || fragment=false
[ -n "$flush" ] || flush=false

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
if [ -n "$rule_num" ] && { [ "$action" != insert ] || [ "$state" != present ]; }; then
  _fail "rule_num is only used with action=insert and state=present"
fi

_check_port() {  # _check_port <param> <value>
  local p="$1" v="$2" n
  # A port, service name, or first:last range, optionally negated with '!'. No commas: use destination_ports.
  [[ "$v" =~ ^!?[A-Za-z0-9_.+:-]+$ ]] || _fail "$p must be a single port, service name or range (e.g. 80, 80:443, http); got '$v' (for a list use destination_ports)"
  while IFS= read -r n; do
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    [ "${#n}" -le 5 ] && [ "$((10#$n))" -le 65535 ] || _fail "$p must be between 0 and 65535; got '$v'"
  done < <(printf '%s\n' "${v#!}" | tr ':' '\n')
}
[ -z "$source_port" ] || _check_port source_port "$source_port"
[ -z "$destination_port" ] || _check_port destination_port "$destination_port"
if [ -n "$destination_ports" ]; then
  [ -z "$destination_port" ] || _fail "destination_ports and destination_port are mutually exclusive"
  IFS=',' read -r -a _dps <<< "$destination_ports"
  for _d in "${_dps[@]}"; do _check_port destination_ports "$_d"; done
  [ -n "$protocol" ] || _fail "destination_ports requires protocol (tcp, udp, ...)"
fi

if [ -n "$ctstate" ]; then
  IFS=',' read -r -a _cts <<< "$ctstate"
  for _c in "${_cts[@]}"; do
    case "$_c" in
      NEW|ESTABLISHED|RELATED|INVALID|UNTRACKED|SNAT|DNAT) ;;
      *) _fail "ctstate must be a list of: NEW, ESTABLISHED, RELATED, INVALID, UNTRACKED, SNAT, DNAT; got '$ctstate'" ;;
    esac
  done
fi
if [ -n "$match" ]; then
  IFS=',' read -r -a _ms <<< "$match"
  for _m in "${_ms[@]}"; do
    [[ "$_m" =~ ^[a-z0-9_]+$ ]] || _fail "match must be a list of iptables match module names (letters, digits, _); got '$match'"
  done
fi
if [ -n "$comment" ]; then
  [[ "$comment" != *$'\n'* ]] || _fail "comment must be a single line"
  [ "${#comment}" -le 256 ] || _fail "comment must be at most 256 characters"
fi

if [ -n "$to_destination" ] && [ "$jump" != "DNAT" ]; then _fail "to_destination requires jump=DNAT"; fi
if [ -n "$to_source" ] && [ "$jump" != "SNAT" ]; then _fail "to_source requires jump=SNAT"; fi

case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

# What is being asked for?
rule_opts=""
for _k in protocol source destination jump in_interface out_interface gateway set_counters \
          destination_port destination_ports source_port to_ports to_source to_destination match ctstate comment; do
  [ -z "${!_k}" ] || rule_opts+="${rule_opts:+, }$_k"
done
[ "$fragment" = false ] || rule_opts+="${rule_opts:+, }fragment"

if [ "$flush" = true ] || [ -n "$policy" ]; then
  [ -z "$rule_opts" ] || _fail "flush/policy cannot be combined with rule options ($rule_opts)"
  [ "$flush" = false ] || [ -z "$policy" ] || _fail "flush and policy cannot be combined"
  [ -n "$policy" ] && [ -z "$chain" ] && _fail "policy requires chain"
else
  [ -n "$chain" ] || _fail "chain is required"
fi

detect_sudo

# sbin tools are not on non-root PATH on Debian/RHEL; append fallbacks (lowest priority).
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
IPT=iptables; [ "$ip_version" = ipv6 ] && IPT=ip6tables
command_exists "$IPT" || _fail "$IPT command not found"

base=("$IPT")
[ -n "$wait" ] && base+=(--wait "$wait")
base+=(-t "$table")

# ---- flush ----
if [ "$flush" = true ]; then
  run_query "${base[@]}" -S ${chain:+"$chain"}
  [ "$RC" -eq 0 ] || _fail "iptables -S failed: $STDERR"
  if ! grep -q '^-A ' <<< "$STDOUT"; then
    RESULTS+=("Nothing to flush in table '$table'${chain:+ chain '$chain'}")
  else
    run_cmd "${base[@]}" -F ${chain:+"$chain"}
    [ "$RC" -eq 0 ] || _fail "Failed to flush: $STDERR"
    CHANGED=true; RESULTS+=("Flushed table '$table'${chain:+ chain '$chain'}")
  fi
# ---- policy ----
elif [ -n "$policy" ]; then
  run_query "${base[@]}" -S "$chain"
  [ "$RC" -eq 0 ] || _fail "iptables -S $chain failed: $STDERR"
  _cur=""
  while IFS= read -r _l; do [[ "$_l" == "-P $chain "* ]] && _cur="${_l##* }"; done <<< "$STDOUT"
  [ -n "$_cur" ] || _fail "chain '$chain' has no policy (only built-in chains do)"
  if [ "$_cur" = "$policy" ]; then
    RESULTS+=("Policy of chain '$chain' is already $policy")
  else
    run_cmd "${base[@]}" -P "$chain" "$policy"
    [ "$RC" -eq 0 ] || _fail "Failed to set policy: $STDERR"
    CHANGED=true; RESULTS+=("Set policy of chain '$chain' to $policy")
  fi
else
  # ---- rule ----
  # One builder for -C, -A/-I and -D so the check always sees exactly the rule that is added.
  rule=()
  [ -n "$protocol" ] && rule+=(-p "$protocol")
  [ -n "$source" ] && rule+=(-s "$source")
  [ -n "$destination" ] && rule+=(-d "$destination")
  [ -n "$in_interface" ] && rule+=(-i "$in_interface")
  [ -n "$out_interface" ] && rule+=(-o "$out_interface")
  [ "$fragment" = true ] && rule+=(-f)
  if [ -n "$match" ]; then IFS=',' read -r -a _ms <<< "$match"; for _m in "${_ms[@]}"; do rule+=(-m "$_m"); done; fi
  [ -n "$ctstate" ] && rule+=(-m conntrack --ctstate "$ctstate")
  [ -n "$comment" ] && rule+=(-m comment --comment "$comment")
  [ -n "$source_port" ] && rule+=(--sport "$source_port")
  [ -n "$destination_port" ] && rule+=(--dport "$destination_port")
  [ -n "$destination_ports" ] && rule+=(-m multiport --dports "$destination_ports")
  [ -n "$set_counters" ] && rule+=(--set-counters "$set_counters")
  [ -n "$jump" ] && rule+=(-j "$jump")
  [ -n "$gateway" ] && rule+=(--gateway "$gateway")
  [ -n "$to_ports" ] && rule+=(--to-ports "$to_ports")
  [ -n "$to_source" ] && rule+=(--to-source "$to_source")
  [ -n "$to_destination" ] && rule+=(--to-destination "$to_destination")

  # iptables -C: 0 = rule exists, 1 = no such rule, anything else is an error.
  run_query "${base[@]}" -C "$chain" "${rule[@]}"
  case "$RC" in
    0) exists=true ;;
    1) exists=false ;;
    *) _fail "iptables -C failed (rc=$RC): $STDERR" ;;
  esac

  if [ "$state" = present ]; then
    if [ "$exists" = true ]; then
      RESULTS+=("iptables rule already present in table '$table' chain '$chain'")
    else
      if [ "$action" = insert ]; then pos=(-I "$chain" "${rule_num:-1}"); else pos=(-A "$chain"); fi
      run_cmd "${base[@]}" "${pos[@]}" "${rule[@]}"
      [ "$RC" -eq 0 ] || _fail "Failed to add iptables rule: $STDERR"
      CHANGED=true
      RESULTS+=("Added iptables rule in table '$table' chain '$chain'")
    fi
  else
    if [ "$exists" = true ]; then
      run_cmd "${base[@]}" -D "$chain" "${rule[@]}"
      [ "$RC" -eq 0 ] || _fail "Failed to delete iptables rule: $STDERR"
      CHANGED=true
      RESULTS+=("Deleted iptables rule from table '$table' chain '$chain'")
    else
      RESULTS+=("iptables rule already absent from table '$table' chain '$chain'")
    fi
  fi
fi

if [ "$CHANGED" = false ]; then
  MSG="Nothing to do — iptables is already in the desired state"
else
  MSG="iptables updated successfully"
fi
emit_result

) >/dev/null &
_bm_pid=$!
wait "$_bm_pid"; _bm_rc=$?
_bm_out=""; IFS= read -r -d '' _bm_out < "$_bm_res" 2>/dev/null
_bm_doc="${_bm_out%$'\n'}"
if [ -z "$_bm_doc" ]; then _bm_err="module produced no result (rc=$_bm_rc); see stderr"
elif [[ "$_bm_doc" == *$'\n'* ]]; then _bm_err="module produced multiple results (rc=$_bm_rc)"
elif [[ "$_bm_doc" != "{"*"}" ]]; then _bm_err="module produced an invalid result (rc=$_bm_rc); see stderr"
else printf '%s\n' "$_bm_doc"; exit "$_bm_rc"; fi
printf '{"changed": false, "failed": true, "msg": "%s"}\n' "$_bm_err"
[ "$_bm_rc" -ne 0 ] && exit "$_bm_rc"
exit 1
