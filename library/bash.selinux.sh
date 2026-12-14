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
# ansible-module: bash.selinux
# description: Configures SELinux state and policy — pure Bash.
# options:
#   policy:
#     description: The SELinux policy name. Required unless state=disabled; SELINUXTYPE is only touched when given.
#     required: false
#     type: str
#     choices: ["targeted", "minimum", "mls"]
#   state:
#     description: The SELinux mode.
#     required: true
#     type: str
#     choices: ["enforcing", "permissive", "disabled"]
#   configfile:
#     description: Path to the SELinux configuration file.
#     required: false
#     type: str
#     default: "/etc/selinux/config"
#     aliases: [conf, file]
#   use_sudo:
#     description: Whether to sudo the operations. 'auto' (default) sudo if not root.
#     required: false
#     type: str
#     default: "auto"
#     choices: ["auto", true, false]
# Not supported yet (fail with a message): update_kernel_param.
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
MODULE_NAME="bash.selinux"
CHANGED=false
FAILED=false
MSG=""
RESULTS=()
STDOUT=""
STDERR=""

# ---- Defaults ----
policy=""
state=""
configfile="/etc/selinux/config"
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
  [ -n "$policy" ] && out+=",\"policy\": $(jq_safe "$policy")"
  out+=",\"configfile\": $(jq_safe "$configfile")"
  out+=",\"use_sudo\": $(jq_safe "$use_sudo")"
  out+="}}}"

  echo "$out" >>"$_bm_res"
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
_unknown=""
while [ $# -gt 0 ]; do
  case "$1" in
    state=*) state="${1#*=}" ;;
    policy=*) policy="${1#*=}" ;;
    configfile=*|conf=*|file=*) configfile="${1#*=}" ;;
    use_sudo=*) use_sudo="${1#*=}" ;;
    update_kernel_param=*) FAILED=true; MSG="update_kernel_param is not supported yet (see docs/COVERAGE.md)"; emit_result ;;
    *) _unknown+="${_unknown:+, }${1%%=*}" ;;
  esac
  shift
done

# ---- Validate input (before any host access) ----
[ -z "$_unknown" ] || { FAILED=true; MSG="Unsupported parameter(s): $_unknown"; emit_result; }

[ -n "$state" ] || { FAILED=true; MSG="state is required"; emit_result; }
case "$state" in
  enforcing|permissive|disabled) ;;
  *) FAILED=true; MSG="state must be one of: enforcing, permissive, disabled; got '$state'"; emit_result ;;
esac
if [ -z "$policy" ] && [ "$state" != disabled ]; then
  FAILED=true; MSG="policy is required if state is not disabled"; emit_result
fi
if [ -n "$policy" ] && [[ ! "$policy" =~ ^[A-Za-z0-9_.-]+$ ]]; then
  FAILED=true; MSG="policy must be a policy name (letters, digits, _ . -); got '$policy'"; emit_result
fi
case "$configfile" in
  /*) ;;
  *) FAILED=true; MSG="configfile must be an absolute path; got '$configfile'"; emit_result ;;
esac
case "$configfile" in
  *$'\n'*) FAILED=true; MSG="configfile must be a single-line path; got a multi-line value"; emit_result ;;
esac
case "${use_sudo,,}" in
  auto) use_sudo=auto ;;
  true|yes) use_sudo=true ;;
  false|no) use_sudo=false ;;
  *) FAILED=true; MSG="use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'"; emit_result ;;
esac

detect_sudo

# 1. Handle persistent state in config file
if [ ! -f "$configfile" ]; then
    FAILED=true; MSG="Config file $configfile not found"; emit_result
fi

# Rewrite the file: replace SELINUX= (and SELINUXTYPE= when policy is given), append when missing.
# The new content is written with "sudo -n tee <configfile>" (no sed -i, fixed argv).
current_file_state=""; current_file_policy=""
new_content=""; saw_state=false; saw_policy=false
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    SELINUX=*)
      [ "$saw_state" = true ] || current_file_state="${line#SELINUX=}"
      saw_state=true; new_content+="SELINUX=$state"$'\n' ;;
    SELINUXTYPE=*)
      [ "$saw_policy" = true ] || current_file_policy="${line#SELINUXTYPE=}"
      saw_policy=true
      if [ -n "$policy" ]; then new_content+="SELINUXTYPE=$policy"$'\n'; else new_content+="$line"$'\n'; fi ;;
    *) new_content+="$line"$'\n' ;;
  esac
done < "$configfile"
current_file_state="${current_file_state//[[:space:]]/}"; current_file_policy="${current_file_policy//[[:space:]]/}"
[ "$saw_state" = true ] || new_content+="SELINUX=$state"$'\n'
[ -z "$policy" ] || [ "$saw_policy" = true ] || new_content+="SELINUXTYPE=$policy"$'\n'

if [ "$current_file_state" != "$state" ] || { [ -n "$policy" ] && [ "$current_file_policy" != "$policy" ]; }; then
    CHANGED=true
    run_cmd tee "$configfile" <<< "${new_content%$'\n'}"
    STDOUT=""   # tee echoes the file; do not return it
    if [ "$RC" -ne 0 ]; then FAILED=true; MSG="Failed to update $configfile: $STDERR"; emit_result; fi
    RESULTS+=("Updated $configfile: SELINUX=$state${policy:+, SELINUXTYPE=$policy}")
fi

# 2. Handle runtime state (cannot set to 'disabled' at runtime if not already)
# sbin tools are not on non-root PATH on Debian/RHEL; append fallbacks (lowest priority).
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"

if command_exists getenforce; then
    current_runtime_state=$(getenforce | tr '[:upper:]' '[:lower:]')
    
    # We can only toggle between enforcing and permissive at runtime
    if [ "$state" != "disabled" ] && [ "$current_runtime_state" != "disabled" ]; then
        if [ "$current_runtime_state" != "$state" ]; then
            CHANGED=true
            case "$state" in
                enforcing)  run_cmd setenforce 1 ;;
                permissive) run_cmd setenforce 0 ;;
            esac
            if [ "$RC" -ne 0 ]; then FAILED=true; MSG="Failed to set runtime SELinux state: $STDERR"; emit_result; fi
            RESULTS+=("Set runtime SELinux state to $state")
        fi
    elif [ "$state" = "disabled" ] && [ "$current_runtime_state" != "disabled" ]; then
        RESULTS+=("Runtime SELinux state cannot be set to 'disabled' without reboot; updated config for next boot")
    elif [ "$state" != "disabled" ] && [ "$current_runtime_state" = "disabled" ]; then
        RESULTS+=("SELinux is disabled at runtime; reboot required to enable to $state")
    fi
fi

if [ "$CHANGED" = false ]; then
    MSG="SELinux is already in the desired state"
else
    MSG="SELinux state updated successfully"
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
