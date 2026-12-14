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
#   Callable as `bash.firewalld:`. Brother: ansible.posix.firewalld.
#   Calls sudo -n internally when running as non-root.
# options:
#   zone:        {type: str, description: "Zone to manage; default zone when omitted"}
#   service:     {type: str}
#   port:        {type: str, description: "<port>[-<port>]/<tcp|udp|sctp|dccp>"}
#   protocol:    {type: str}
#   source:      {type: str}
#   interface:   {type: str}
#   rich_rule:   {type: str}
#   masquerade:  {type: bool, description: "state x value as in the brother: enabled iff (state==enabled)==masquerade"}
#   icmp_block:  {type: str}
#   icmp_block_inversion: {type: bool, description: "same as masquerade"}
#   state:       {required: true, choices: [enabled, disabled]}   # present/absent (zone ops) not supported yet (see docs/COVERAGE.md)
#   permanent:   {type: bool, default: false}
#   immediate:   {type: bool, default: false}   # becomes true when permanent is not true (as in the brother)
#   offline:     {type: bool, default: false}   # firewall-offline-cmd; permanent config only
#   use_sudo:    {type: str, default: auto, choices: [auto, true, false]}
# Not supported yet (fail with a message): timeout, target, forward, port_forward, state=present|absent.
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
MODULE_NAME="bash.firewalld"
CHANGED=false
FAILED=false
MSG=""
RESULTS=()
STDOUT=""
STDERR=""
RC=0
SUDO_PREFIX=""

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
state=""
permanent="false"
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
  s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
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

  echo "$out" >>"$_bm_res"
  [ "$FAILED" = true ] && exit 1
  exit 0
}

command_exists() { command -v "$1" >/dev/null 2>&1; }
_fail() { FAILED=true; MSG="$1"; emit_result; }
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# Always sudo -n.
detect_sudo() {
  SUDO_PREFIX=""
  if [ "$use_sudo" = true ] || { [ "$use_sudo" = auto ] && [ "$(id -u)" -ne 0 ]; }; then
    if command_exists sudo; then SUDO_PREFIX="sudo -n"; else _fail "sudo is required (use_sudo=$use_sudo) but not found."; fi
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

# Read-only firewall-cmd query. Returns 0 (yes) or 1 (no); any other exit code is an
# error and fails the module (it must NOT be read as "absent"). Tried without sudo
# first; retried with sudo -n when that is refused (polkit), so no root is needed
# where the system allows unprivileged queries.
fw_query() {
  local rc err
  set +e
  err=$("$@" 2>&1 >/dev/null); rc=$?
  if [ "$rc" -gt 1 ] && [ -n "$SUDO_PREFIX" ]; then err=$($SUDO_PREFIX "$@" 2>&1 >/dev/null); rc=$?; fi
  set -e
  if [ "$rc" -gt 1 ]; then _fail "$* failed (rc=$rc): ${err:-no output}"; fi
  return "$rc"
}

# ---- Parse and validate input (before any host access) ----
_unknown=""
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  _v="${_a#*=}"
  case "${_a%%=*}" in
    zone) zone="$_v" ;;
    service) service="$_v" ;;
    port) port="$_v" ;;
    protocol) protocol="$_v" ;;
    source) source_addr="$_v" ;;
    interface) interface="$_v" ;;
    rich_rule) rich_rule="$_v" ;;
    masquerade) masquerade="$_v" ;;
    icmp_block) icmp_block="$_v" ;;
    icmp_block_inversion) icmp_block_inversion="$_v" ;;
    state) state="$_v" ;;
    permanent) permanent="$_v" ;;
    immediate) immediate="$_v" ;;
    offline) offline="$_v" ;;
    use_sudo) use_sudo="$_v" ;;
    timeout|target|forward|port_forward) _fail "${_a%%=*} is not supported yet (see docs/COVERAGE.md)" ;;
    *) case ", $_unknown, " in *", ${_a%%=*}, "*) ;; *) _unknown+="${_unknown:+, }${_a%%=*}" ;; esac ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"

[ -n "$state" ] || _fail "state is required (enabled or disabled)"
case "$state" in
  enabled|disabled) ;;
  present|absent) _fail "state=$state is not supported yet (see docs/COVERAGE.md)" ;;
  *) _fail "state must be one of: enabled, disabled; got '$state'" ;;
esac

for _b in permanent immediate offline; do
  _v="${!_b}"
  _n=$(_norm_bool "$_v")
  [ "$_n" != "INVALID" ] || _fail "$_b must be a boolean (true/false/yes/no); got '$_v'"
  printf -v "$_b" '%s' "$_n"
done
for _b in masquerade icmp_block_inversion; do
  _v="${!_b}"
  if [ -n "$_v" ]; then
    _n=$(_norm_bool "$_v")
    [ "$_n" != "INVALID" ] || _fail "$_b must be a boolean (true/false/yes/no); got '$_v'"
    printf -v "$_b" '%s' "$_n"
  fi
done

# Brother (ansible.posix.firewalld): offline needs permanent; immediate is dropped later,
# only when the daemon is not running. immediate defaults to true when permanent is not enabled.
if [ "$offline" = true ]; then
  [ "$permanent" = true ] || _fail "offline cannot be enabled unless permanent changes are allowed"
elif [ "$permanent" = false ] && [ "$immediate" = false ]; then
  immediate=true
fi

case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

if [ -n "$port" ]; then
  _re='^([0-9]+)(-([0-9]+))?/(tcp|udp|sctp|dccp)$'
  [[ "$port" =~ $_re ]] || _fail "port must be <port>[-<port>]/<tcp|udp|sctp|dccp>; got '$port'"
  _lo=$((10#${BASH_REMATCH[1]})); _hi=$((10#${BASH_REMATCH[3]:-${BASH_REMATCH[1]}}))
  if [ "$_lo" -lt 1 ] || [ "$_lo" -gt 65535 ] || [ "$_hi" -lt 1 ] || [ "$_hi" -gt 65535 ]; then
    _fail "port must be between 1 and 65535; got '$port'"
  fi
  [ "$_lo" -le "$_hi" ] || _fail "port range start must be <= end; got '$port'"
fi
for _b in zone interface; do
  _v="${!_b}"
  case "$_v" in
    *[[:space:]]*) _fail "$_b must be a name without whitespace; got '$_v'" ;;
  esac
done
for _b in service port protocol source_addr interface rich_rule icmp_block zone; do
  _v="${!_b}"
  case "$_v" in
    *$'\n'*) _fail "$_b must be a single line without newlines; got '${_v//$'\n'/\\n}'" ;;
  esac
done

# At least one thing to manage
if [ -z "$service" ] && [ -z "$port" ] && [ -z "$protocol" ] && [ -z "$source_addr" ] \
   && [ -z "$interface" ] && [ -z "$rich_rule" ] && [ -z "$masquerade" ] \
   && [ -z "$icmp_block" ] && [ -z "$icmp_block_inversion" ]; then
  _fail "one of service, port, protocol, source, interface, rich_rule, masquerade, icmp_block, icmp_block_inversion is required"
fi

detect_sudo

# sbin tools are not on non-root PATH on Debian/RHEL; append fallbacks (lowest priority).
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"

# ---- Determine backend ----
# Probe the daemon. As non-root polkit denies --state; retry through sudo -n (use_sudo auto/true)
# like fw_query does. The daemon counts as down only for rc 252 or output "not running"; any other
# failure (polkit denial with use_sudo=false, sudo -n failing, ...) is reported as it is.
_down=false; _st=""; _src=0
if command_exists firewall-cmd; then
  _probe_down() { [ "$_src" -eq 252 ] || [[ "${_st,,}" == *"not running"* ]]; }
  set +e
  _st=$(firewall-cmd --state 2>&1); _src=$?
  if [ "$_src" -ne 0 ] && ! _probe_down && [ -n "$SUDO_PREFIX" ]; then _st=$($SUDO_PREFIX firewall-cmd --state 2>&1); _src=$?; fi
  set -e
  if [ "$_src" -ne 0 ]; then
    _probe_down || _fail "firewall-cmd --state failed (rc=$_src): ${_st:-no output}"
    _down=true
  fi
else
  _down=true; _st="firewall-cmd not found"
fi

# offline (brother): only when the daemon is NOT running edit the files with firewall-offline-cmd
# and drop immediate; a running daemon is handled by the normal online path (immediate honoured).
CMD="firewall-cmd"; _use_offline=false
if [ "$offline" = true ] && [ "$_down" = true ]; then
  CMD="firewall-offline-cmd"; _use_offline=true; immediate=false
fi

if ! command_exists "$CMD"; then
  _fail "Required command $CMD not found. Please install firewalld."
fi

if [ "$_use_offline" = false ] && [ "$_down" = true ]; then
  _fail "firewalld is not running (firewall-cmd --state: ${_st:-rc=$_src}); use offline: true with permanent: true to edit the permanent configuration"
fi

base_args=()
[ -n "$zone" ] && base_args+=("--zone=$zone")

# Layers to touch: permanent configuration and/or runtime. offline: its own (permanent) files.
layers=()
if [ "$_use_offline" = true ]; then layers+=(offline)
else
  [ "$permanent" = true ] && layers+=(permanent)
  [ "$immediate" = true ] && layers+=(runtime)
fi

# manage_item <query-flag> <add-flag> <remove-flag> <label>
# Each layer is queried separately and only changed when it differs.
# 5th arg (optional): effective state, default $state.
manage_item() {
  local q="$1" add="$2" rem="$3" label="$4" eff="${5:-$state}" layer largs have
  for layer in "${layers[@]}"; do
    largs=()
    [ "$layer" = permanent ] && largs=(--permanent)
    if fw_query "$CMD" ${base_args[@]+"${base_args[@]}"} ${largs[@]+"${largs[@]}"} "$q"; then have=true; else have=false; fi
    if [ "$eff" = enabled ]; then
      if [ "$have" = true ]; then RESULTS+=("$label already present ($layer)"); continue; fi
      run_cmd "$CMD" ${base_args[@]+"${base_args[@]}"} ${largs[@]+"${largs[@]}"} "$add"
      [ "$RC" -eq 0 ] || _fail "Failed to add $label ($layer): $STDERR"
      RESULTS+=("Added $label ($layer)")
    else
      if [ "$have" = false ]; then RESULTS+=("$label already absent ($layer)"); continue; fi
      run_cmd "$CMD" ${base_args[@]+"${base_args[@]}"} ${largs[@]+"${largs[@]}"} "$rem"
      [ "$RC" -eq 0 ] || _fail "Failed to remove $label ($layer): $STDERR"
      RESULTS+=("Removed $label ($layer)")
    fi
    CHANGED=true
  done
}

# ---- Manage each requested item ----
[ -n "$service" ]   && manage_item "--query-service=$service"    "--add-service=$service"    "--remove-service=$service"    "service $service"
[ -n "$port" ]      && manage_item "--query-port=$port"          "--add-port=$port"          "--remove-port=$port"          "port $port"
[ -n "$protocol" ]  && manage_item "--query-protocol=$protocol"  "--add-protocol=$protocol"  "--remove-protocol=$protocol"  "protocol $protocol"
[ -n "$source_addr" ] && manage_item "--query-source=$source_addr" "--add-source=$source_addr" "--remove-source=$source_addr" "source $source_addr"
[ -n "$interface" ] && manage_item "--query-interface=$interface" "--add-interface=$interface" "--remove-interface=$interface" "interface $interface"
[ -n "$rich_rule" ] && manage_item "--query-rich-rule=$rich_rule" "--add-rich-rule=$rich_rule" "--remove-rich-rule=$rich_rule" "rich rule"
[ -n "$icmp_block" ] && manage_item "--query-icmp-block=$icmp_block" "--add-icmp-block=$icmp_block" "--remove-icmp-block=$icmp_block" "icmp-block $icmp_block"
# Brother: expected state is enabled iff (state == enabled) == value; so false inverts state.
_eff() {
  if { [ "$state" = enabled ] && [ "$1" = true ]; } || { [ "$state" = disabled ] && [ "$1" = false ]; }; then echo enabled; else echo disabled; fi
}
[ -n "$masquerade" ] && manage_item "--query-masquerade" "--add-masquerade" "--remove-masquerade" "masquerade" "$(_eff "$masquerade")"
[ -n "$icmp_block_inversion" ] && manage_item "--query-icmp-block-inversion" "--add-icmp-block-inversion" "--remove-icmp-block-inversion" "icmp-block-inversion" "$(_eff "$icmp_block_inversion")"

if [ "$CHANGED" = false ]; then
  MSG="Nothing to do — firewalld is already in the desired state"
else
  MSG="Firewalld configuration updated successfully"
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
