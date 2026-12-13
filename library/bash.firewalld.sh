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
# ansible-module: bash.firewalld
# description: Manages firewalld zones, services, ports, and rich rules — pure Bash.
#   Callable as `bash.firewalld:` in Ansible playbooks. Replaces ansible.posix.firewalld.
#   Calls sudo -n internally when running as non-root.
# options:
#   zone:
#     description: The firewalld zone to manage. Defaults to the default zone.
#     required: false
#     type: str
#   service:
#     description: Name of a service to add/remove (e.g. ssh, http).
#     required: false
#     type: str
#   port:
#     description: Port/protocol to add/remove (e.g. 80/tcp, 5000-5100/udp).
#     required: false
#     type: str
#   protocol:
#     description: Protocol to add/remove (e.g. igmp).
#     required: false
#     type: str
#   source:
#     description: Source address (address[/mask]) to add/remove from zone.
#     required: false
#     type: str
#   interface:
#     description: Interface to add/remove from zone.
#     required: false
#     type: str
#   rich_rule:
#     description: A firewalld rich rule string.
#     required: false
#     type: str
#   masquerade:
#     description: Enable/disable masquerading for the zone.
#     required: false
#     type: bool
#   icmp_block:
#     description: ICMP block type to add/remove.
#     required: false
#     type: str
#   icmp_block_inversion:
#     description: Enable/disable ICMP block inversion for the zone.
#     required: false
#     type: bool
#   state:
#     description: Whether to enable/add (enabled/present) or disable/remove (disabled/absent).
#     required: false
#     type: str
#     default: "enabled"
#     choices: ["enabled", "disabled", "present", "absent"]
#   permanent:
#     description: Whether the change should be permanent.
#     required: false
#     type: bool
#     default: true
#   immediate:
#     description: Whether a permanent change should also be applied to the runtime immediately.
#     required: false
#     type: bool
#     default: false
#   offline:
#     description: Use firewall-offline-cmd (when firewalld daemon is stopped).
#     required: false
#     type: bool
#     default: false
#   use_sudo:
#     description: Whether to sudo the operations. 'auto' (default) sudo if not root.
#     required: false
#     type: str
#     default: "auto"
#     choices: ["auto", true, false]

set -euo pipefail

# ---- Constants ----
MODULE_NAME="bash.firewalld"
CHANGED=false
FAILED=false
MSG=""
RESULTS=()
STDOUT=""
STDERR=""
RC=0

# ---- Defaults ----
zone=""
service=""
port=""
protocol=""
source_addr=""
interface=""
rich_rule=""
masquerade=""
icmp_block=""
icmp_block_inversion=""
state="enabled"
permanent="true"
immediate="false"
offline="false"
use_sudo="auto"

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
# Emit true/false as JSON literals; anything else (e.g. an invalid bool) as a quoted string.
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
  out+="\"state\": $(jq_safe "$state")"
  out+=",\"permanent\": $(jq_bool "$permanent")"
  out+=",\"immediate\": $(jq_bool "$immediate")"
  out+=",\"offline\": $(jq_bool "$offline")"
  [ -n "$zone" ] && out+=",\"zone\": $(jq_safe "$zone")"
  [ -n "$service" ] && out+=",\"service\": $(jq_safe "$service")"
  [ -n "$port" ] && out+=",\"port\": $(jq_safe "$port")"
  [ -n "$protocol" ] && out+=",\"protocol\": $(jq_safe "$protocol")"
  [ -n "$source_addr" ] && out+=",\"source\": $(jq_safe "$source_addr")"
  [ -n "$interface" ] && out+=",\"interface\": $(jq_safe "$interface")"
  [ -n "$rich_rule" ] && out+=",\"rich_rule\": $(jq_safe "$rich_rule")"
  [ -n "$masquerade" ] && out+=",\"masquerade\": $(jq_bool "$masquerade")"
  [ -n "$icmp_block" ] && out+=",\"icmp_block\": $(jq_safe "$icmp_block")"
  [ -n "$icmp_block_inversion" ] && out+=",\"icmp_block_inversion\": $(jq_bool "$icmp_block_inversion")"
  out+=",\"use_sudo\": $(jq_safe "$use_sudo")"
  out+="}}}"

  echo "$out"
  [ "$FAILED" = true ] && exit 1
  exit 0
}

command_exists() { command -v "$1" >/dev/null 2>&1; }

detect_sudo() {
  SUDO_PREFIX=""
  case "$use_sudo" in
    auto)
      if [ "$(id -u)" -ne 0 ]; then
        if command_exists sudo; then SUDO_PREFIX="sudo -n"; else FAILED=true; MSG="Running as non-root but sudo is not available."; emit_result; fi
      fi
      ;;
    true)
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

# Read-only query — returns command exit code
run_query() {
  local args=()
  if [ -n "$SUDO_PREFIX" ]; then args+=($SUDO_PREFIX); fi
  args+=("$@")
  set +e
  "${args[@]}" >/dev/null 2>&1
  local rc=$?
  set -e
  return $rc
}

_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# ---- Argument parsing ----
# Keys are validated below (allow-list); the loop only assigns known ones.
# forward_port, target and timeout are documented but not implemented; they are
# parsed here only so they can be validated.
forward_port=""
target=""
timeout=""
while [ $# -gt 0 ]; do
  case "$1" in
    zone=*) zone="${1#*=}" ;;
    service=*) service="${1#*=}" ;;
    port=*) port="${1#*=}" ;;
    protocol=*) protocol="${1#*=}" ;;
    source=*) source_addr="${1#*=}" ;;
    interface=*) interface="${1#*=}" ;;
    rich_rule=*) rich_rule="${1#*=}" ;;
    masquerade=*) masquerade="${1#*=}" ;;
    icmp_block=*) icmp_block="${1#*=}" ;;
    icmp_block_inversion=*) icmp_block_inversion="${1#*=}" ;;
    state=*) state="${1#*=}" ;;
    permanent=*) permanent="${1#*=}" ;;
    immediate=*) immediate="${1#*=}" ;;
    offline=*) offline="${1#*=}" ;;
    use_sudo=*) use_sudo="${1#*=}" ;;
    forward_port=*) forward_port="${1#*=}" ;; # accepted, not implemented
    target=*) target="${1#*=}" ;;             # accepted, not implemented
    timeout=*) timeout="${1#*=}" ;;           # accepted, not implemented
  esac
  shift
done

# ---- Validate input (before any host access) ----
_unknown=""
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  case "${_a%%=*}" in
    zone|service|port|protocol|source|interface|rich_rule|masquerade|icmp_block|icmp_block_inversion|state|permanent|immediate|offline|use_sudo) ;;
    forward_port|target|timeout) ;; # accepted, not implemented
    *) case ", $_unknown, " in *", ${_a%%=*}, "*) ;; *) _unknown+="${_unknown:+, }${_a%%=*}" ;; esac ;;
  esac
done
[ -z "$_unknown" ] || { FAILED=true; MSG="Unsupported parameter(s): $_unknown"; emit_result; }

case "$state" in
  enabled|disabled|present|absent) ;;
  *) FAILED=true; MSG="state must be one of: enabled, disabled, present, absent; got '$state'"; emit_result ;;
esac

for _b in permanent immediate offline; do
  _v="${!_b}"
  _n=$(_norm_bool "$_v")
  [ "$_n" != "INVALID" ] || { FAILED=true; MSG="$_b must be a boolean (true/false/yes/no); got '$_v'"; emit_result; }
  printf -v "$_b" '%s' "$_n"
done
for _b in masquerade icmp_block_inversion; do
  _v="${!_b}"
  if [ -n "$_v" ]; then
    _n=$(_norm_bool "$_v")
    [ "$_n" != "INVALID" ] || { FAILED=true; MSG="$_b must be a boolean (true/false/yes/no); got '$_v'"; emit_result; }
    printf -v "$_b" '%s' "$_n"
  fi
done

case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) FAILED=true; MSG="use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'"; emit_result ;;
esac

if [ -n "$timeout" ]; then
  [[ "$timeout" =~ ^[0-9]+$ ]] || { FAILED=true; MSG="timeout must be a non-negative integer; got '$timeout'"; emit_result; }
fi
if [ -n "$target" ]; then
  case "$target" in
    default|ACCEPT|DROP|REJECT) ;;
    *) FAILED=true; MSG="target must be one of: default, ACCEPT, DROP, REJECT; got '$target'"; emit_result ;;
  esac
fi

if [ -n "$port" ]; then
  _re='^([0-9]+)(-([0-9]+))?/(tcp|udp|sctp|dccp)$'
  [[ "$port" =~ $_re ]] || { FAILED=true; MSG="port must be <port>[-<port>]/<tcp|udp|sctp|dccp>; got '$port'"; emit_result; }
  _lo=$((10#${BASH_REMATCH[1]})); _hi=$((10#${BASH_REMATCH[3]:-${BASH_REMATCH[1]}}))
  if [ "$_lo" -lt 1 ] || [ "$_lo" -gt 65535 ] || [ "$_hi" -lt 1 ] || [ "$_hi" -gt 65535 ]; then
    FAILED=true; MSG="port must be between 1 and 65535; got '$port'"; emit_result
  fi
  [ "$_lo" -le "$_hi" ] || { FAILED=true; MSG="port range start must be <= end; got '$port'"; emit_result; }
fi
if [ -n "$forward_port" ]; then
  _re='^port=([0-9]+):proto=(tcp|udp|sctp|dccp):toport=([0-9]+)(:toaddr=[^:[:space:]]+)?$'
  [[ "$forward_port" =~ $_re ]] || { FAILED=true; MSG="forward_port must be port=<port>:proto=<proto>:toport=<port>[:toaddr=<addr>]; got '$forward_port'"; emit_result; }
  for _p in "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}"; do
    if [ "$((10#$_p))" -lt 1 ] || [ "$((10#$_p))" -gt 65535 ]; then
      FAILED=true; MSG="forward_port must be between 1 and 65535; got '$forward_port'"; emit_result
    fi
  done
fi
for _b in zone interface; do
  _v="${!_b}"
  case "$_v" in
    *[[:space:]]*) FAILED=true; MSG="$_b must be a name without whitespace; got '$_v'"; emit_result ;;
  esac
done
for _b in service port protocol source_addr interface rich_rule icmp_block zone; do
  _v="${!_b}"
  case "$_v" in
    *$'\n'*) FAILED=true; MSG="$_b must be a single line without newlines; got '${_v//$'\n'/\\n}'"; emit_result ;;
  esac
done

# At least one thing to manage
if [ -z "$service" ] && [ -z "$port" ] && [ -z "$protocol" ] && [ -z "$source_addr" ] \
   && [ -z "$interface" ] && [ -z "$rich_rule" ] && [ -z "$masquerade" ] \
   && [ -z "$icmp_block" ] && [ -z "$icmp_block_inversion" ]; then
  FAILED=true
  MSG="one of service, port, protocol, source, interface, rich_rule, masquerade, icmp_block, icmp_block_inversion is required"
  emit_result
fi

detect_sudo

# ---- Determine backend ----
CMD="firewall-cmd"
if [ "$offline" = "true" ]; then CMD="firewall-offline-cmd"; fi

if ! command_exists "$CMD"; then
  FAILED=true; MSG="Required command $CMD not found. Please install firewalld.";
  emit_result
fi

# ---- Build base args (zone + permanent) ----
base_args=()
[ -n "$zone" ] && base_args+=("--zone=$zone")
perm_args=()
[ "$permanent" = "true" ] && perm_args+=("--permanent")

# desired: is this an "add/enable" or "remove/disable" operation?
adding=true
case "$state" in
  enabled|present) adding=true ;;
  disabled|absent) adding=false ;;
esac

# Apply an add/remove for a given query/add/remove flag set.
# $1 = query flag (e.g. --query-service=ssh)
# $2 = add flag    (e.g. --add-service=ssh)
# $3 = remove flag (e.g. --remove-service=ssh)
# $4 = human label
manage_item() {
  local q="$1" add="$2" rem="$3" label="$4"
  if [ "$adding" = true ]; then
    if run_query "$CMD" "${base_args[@]}" "${perm_args[@]}" "$q"; then
      RESULTS+=("$label already present")
    else
      run_cmd "$CMD" "${base_args[@]}" "${perm_args[@]}" "$add"
      if [ "$RC" -ne 0 ]; then FAILED=true; MSG="Failed to add $label: $STDERR"; emit_result; fi
      CHANGED=true
      RESULTS+=("Added $label")
      # apply to runtime too if permanent + immediate
      if [ "$permanent" = "true" ] && [ "$immediate" = "true" ]; then
        run_cmd "firewall-cmd" "${base_args[@]}" "$add"
      fi
    fi
  else
    if run_query "$CMD" "${base_args[@]}" "${perm_args[@]}" "$q"; then
      run_cmd "$CMD" "${base_args[@]}" "${perm_args[@]}" "$rem"
      if [ "$RC" -ne 0 ]; then FAILED=true; MSG="Failed to remove $label: $STDERR"; emit_result; fi
      CHANGED=true
      RESULTS+=("Removed $label")
      if [ "$permanent" = "true" ] && [ "$immediate" = "true" ]; then
        run_cmd "firewall-cmd" "${base_args[@]}" "$rem"
      fi
    else
      RESULTS+=("$label already absent")
    fi
  fi
}

# Boolean toggles (masquerade, icmp_block_inversion) — desired driven by the bool value itself
manage_toggle() {
  local q="$1" add="$2" rem="$3" label="$4" want="$5"
  if [ "$want" = "true" ]; then
    if run_query "$CMD" "${base_args[@]}" "${perm_args[@]}" "$q"; then
      RESULTS+=("$label already enabled")
    else
      run_cmd "$CMD" "${base_args[@]}" "${perm_args[@]}" "$add"
      if [ "$RC" -ne 0 ]; then FAILED=true; MSG="Failed to enable $label: $STDERR"; emit_result; fi
      CHANGED=true
      RESULTS+=("Enabled $label")
      if [ "$permanent" = "true" ] && [ "$immediate" = "true" ]; then
        run_cmd "firewall-cmd" "${base_args[@]}" "$add"
      fi
    fi
  else
    if run_query "$CMD" "${base_args[@]}" "${perm_args[@]}" "$q"; then
      run_cmd "$CMD" "${base_args[@]}" "${perm_args[@]}" "$rem"
      if [ "$RC" -ne 0 ]; then FAILED=true; MSG="Failed to disable $label: $STDERR"; emit_result; fi
      CHANGED=true
      RESULTS+=("Disabled $label")
      if [ "$permanent" = "true" ] && [ "$immediate" = "true" ]; then
        run_cmd "firewall-cmd" "${base_args[@]}" "$rem"
      fi
    else
      RESULTS+=("$label already disabled")
    fi
  fi
}

# ---- Manage each requested item ----
[ -n "$service" ]   && manage_item "--query-service=$service"    "--add-service=$service"    "--remove-service=$service"    "service $service"
[ -n "$port" ]      && manage_item "--query-port=$port"          "--add-port=$port"          "--remove-port=$port"          "port $port"
[ -n "$protocol" ]  && manage_item "--query-protocol=$protocol"  "--add-protocol=$protocol"  "--remove-protocol=$protocol"  "protocol $protocol"
[ -n "$source_addr" ] && manage_item "--query-source=$source_addr" "--add-source=$source_addr" "--remove-source=$source_addr" "source $source_addr"
[ -n "$interface" ] && manage_item "--query-interface=$interface" "--add-interface=$interface" "--remove-interface=$interface" "interface $interface"
[ -n "$rich_rule" ] && manage_item "--query-rich-rule=$rich_rule" "--add-rich-rule=$rich_rule" "--remove-rich-rule=$rich_rule" "rich rule"
[ -n "$icmp_block" ] && manage_item "--query-icmp-block=$icmp_block" "--add-icmp-block=$icmp_block" "--remove-icmp-block=$icmp_block" "icmp-block $icmp_block"
[ -n "$masquerade" ] && manage_toggle "--query-masquerade" "--add-masquerade" "--remove-masquerade" "masquerade" "$masquerade"
[ -n "$icmp_block_inversion" ] && manage_toggle "--query-icmp-block-inversion" "--add-icmp-block-inversion" "--remove-icmp-block-inversion" "icmp-block-inversion" "$icmp_block_inversion"

if [ "$CHANGED" = false ]; then
  MSG="Nothing to do — firewalld is already in the desired state"
else
  MSG="Firewalld configuration updated successfully"
fi

emit_result