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
# ansible-module: bash.timezone
# description: Manage system timezone (timedatectl set-timezone/show) — pure Bash
#   replacement for ansible.builtin.timezone. Cross-distro (systemd hosts with
#   timedatectl). Calls sudo -n internally when running as non-root, respecting
#   fine-grained sudoers policies. No reliance on Ansible's become.
# options:
#   name:
#     description: Timezone (e.g. America/New_York, UTC).
#     required: true
#     type: str
#   use_sudo:
#     description: Sudo policy — auto (sudo -n when non-root), true (force), false (never).
#     required: false
#     type: str
#     default: "auto"
# Not supported yet (fail with a message): hwclock (alias rtc).
#
# Output (stdout): single JSON object with changed/failed/msg/rc/invocation.module_args.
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
set -uo pipefail

MODULE_NAME="bash.timezone"
CHANGED=false
FAILED=false
MSG=""
RC=0
TZNAME=""
USE_SUDO="auto"
SUDO_PREFIX=""

# ---- Helpers (shared boilerplate, no jq dependency) ----
jq_safe() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}
command_exists() { command -v "$1" >/dev/null 2>&1; }

# Detect sudo prefix from use_sudo + EUID. Always passwordless sudo (-n).
detect_sudo() {
  SUDO_PREFIX=""
  if [ "$USE_SUDO" = true ] || { [ "$USE_SUDO" = auto ] && [ "$(id -u)" -ne 0 ]; }; then
    if command_exists sudo; then SUDO_PREFIX="sudo -n"
    else FAILED=true; MSG="sudo is required (use_sudo=$USE_SUDO) but not found. Install sudo or set use_sudo=false."; emit_result; fi
  fi
}

# Run a command, capturing stdout/stderr and exit code into globals.
# SUDO_PREFIX is prepended internally (and skipped entirely when empty, so the
# command is never an empty-string arg). Callers pass ONLY the real command.
run_cmd() {
  local args=()
  [ -n "$SUDO_PREFIX" ] && args+=($SUDO_PREFIX)   # shellcheck disable=SC2086
  args+=("$@")
  set +e
  RUN_STDOUT="$("${args[@]}" 2>&1)"; RUN_RC=$?
  set -uo pipefail
}

emit_result() {
  local out
  out="{"
  out+="\"changed\": $CHANGED,"
  out+="\"failed\": $FAILED,"
  out+="\"msg\": $(jq_safe "$MSG")"
  out+=",\"rc\": $RC"
  out+=",\"invocation\": {\"module_args\": {"
  out+="\"name\": $(jq_safe "$TZNAME")"
  out+=",\"use_sudo\": $(jq_safe "$USE_SUDO")"
  out+="}}"
  out+="}"
  printf '%s\n' "$out" >>"$_bm_res"
  [ "$FAILED" = true ] && exit 1
  exit 0
}

# ---- Parse arguments (positional key=value) ----
for arg in "$@"; do
  case "$arg" in
    *=*) key="${arg%%=*}"; val="${arg#*=}" ;;
    *) continue ;;
  esac
  case "$key" in
    name)          TZNAME="$val" ;;
    use_sudo)      USE_SUDO="$val" ;;
    hwclock|rtc)   FAILED=true; MSG="$key is not supported yet (see docs/COVERAGE.md)"; emit_result ;;
  esac
done

# ---- Validate input (before any host access) ----
_bad() { FAILED=true; MSG="$1"; emit_result; }

_unknown=""
for _a in "$@"; do
  case "$_a" in
    *=*) ;;
    *) _unknown+="${_unknown:+, }$_a"; continue ;;
  esac
  case "${_a%%=*}" in
    name|use_sudo|hwclock|rtc|_ansible_*) ;;
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
[ -n "$_unknown" ] && _bad "Unsupported parameter(s): $_unknown"

[[ -z "$TZNAME" ]] && _bad "name is required"
if ! [[ "$TZNAME" =~ ^[A-Za-z0-9_+./-]+$ ]] || [[ "/$TZNAME/" == *"/../"* ]]; then
  _bad "name must be a timezone name such as UTC or Europe/Berlin (letters, digits, _ + . / -; no '..'); got '$TZNAME'"
fi
case "${USE_SUDO,,}" in
  auto|true|false) USE_SUDO="${USE_SUDO,,}" ;;
  yes) USE_SUDO=true ;;
  no) USE_SUDO=false ;;
  *) _bad "use_sudo must be one of: auto, true, false, yes, no; got '$USE_SUDO'" ;;
esac

if ! command_exists timedatectl; then
  FAILED=true; MSG="timedatectl not found; is this a systemd host?"; emit_result
fi

detect_sudo

# ---- Read current timezone: "Time zone: America/New_York (...)" ----
# Read-only: no sudo.
CURRENT="$(timedatectl show --property=Timezone --value 2>/dev/null | tr -d '[:space:]')"

# ---- Apply ----
if [[ "$CURRENT" == "$TZNAME" ]]; then
  CHANGED=false
  MSG="Timezone already set to '$TZNAME'"
else
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then RUN_RC=0; RUN_STDOUT=""; else run_cmd timedatectl set-timezone "$TZNAME"; fi
  if [[ $RUN_RC -ne 0 ]]; then
    FAILED=true; RC=$RUN_RC; MSG="timedatectl set-timezone failed: $RUN_STDOUT"; emit_result
  fi
  CHANGED=true
  MSG="Set timezone to '$TZNAME'"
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
