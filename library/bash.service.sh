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
# ansible-module: bash.service
# description: Manages a systemd unit's runtime state and/or enablement —
#   pure-Bash replacement for ansible.builtin.service (systemd only).
#   Callable as `bash.service:`. Calls sudo -n internally when running as
#   non-root (no Ansible become needed).
# options:
#   name:
#     description: Unit name, e.g. "nginx" or "nginx.service".
#     required: true
#     type: str
#   state:
#     description: Desired runtime state.
#     required: false
#     type: str
#     choices: [started, stopped, restarted, reloaded]
#   enabled:
#     description: Whether the unit should be enabled/disabled at boot.
#     required: false
#     type: bool
#   use_sudo:
#     description: Sudo policy — auto (sudo -n when non-root), true (force), false (never).
#     required: false
#     type: str
#     default: "auto"
# Not supported yet (fail with a message): arguments (args), pattern, runlevel, sleep, use.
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

MODULE_NAME="bash.service"
CHANGED=false
FAILED=false
MSG=""
RC=0
NAME=""
STATE=""
ENABLED=""
STATE_CHANGED=false
ENABLE_CHANGED=false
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
jq_bool() { case "$1" in true|false) printf '%s' "$1" ;; *) jq_safe "$1" ;; esac; }

command_exists() { command -v "$1" >/dev/null 2>&1; }

# Always passwordless sudo (-n): never blocks on a password prompt.
detect_sudo() {
  SUDO_PREFIX=""
  case "$USE_SUDO" in
    false) ;;
    true|auto)
      if [ "$USE_SUDO" = true ] || [ "$(id -u)" -ne 0 ]; then
        if command_exists sudo; then SUDO_PREFIX="sudo -n"
        else FAILED=true; MSG="sudo is required (use_sudo=$USE_SUDO) but not found. Install sudo or set use_sudo=false."; emit_result; fi
      fi ;;
  esac
}

run_cmd() {  # captures stdout/stderr+rc into RUN_STDOUT/RUN_RC
  # Check mode: every run_cmd call changes the system, so skip it.
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then RUN_STDOUT=""; RUN_RC=0; return 0; fi
  RUN_STDOUT="$("$@" 2>&1)"; RUN_RC=$?
}

emit_result() {
  local out
  out="{"
  out+="\"changed\": $CHANGED,"
  out+="\"failed\": $FAILED,"
  out+="\"msg\": $(jq_safe "$MSG")"
  out+=",\"rc\": $RC"
  out+=",\"state_changed\": $STATE_CHANGED"
  out+=",\"enabled_changed\": $ENABLE_CHANGED"
  out+=",\"invocation\": {\"module_args\": {"
  out+="\"name\": $(jq_safe "$NAME")"
  [ -n "$STATE" ] && out+=",\"state\": $(jq_safe "$STATE")"
  [ -n "$ENABLED" ] && out+=",\"enabled\": $(jq_bool "$ENABLED")"
  out+=",\"use_sudo\": $(jq_safe "$USE_SUDO")"
  out+="}}"
  out+="}"
  printf '%s\n' "$out" >>"$_bm_res"
  [ "$FAILED" = true ] && exit 1
  exit 0
}

# ---- Parse and validate input (before any host access) ----
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

_unknown=""
for arg in "$@"; do
  case "$arg" in
    *=*) key="${arg%%=*}"; val="${arg#*=}" ;;
    *) continue ;;
  esac
  case "$key" in
    name) NAME="$val" ;;
    state) STATE="$val" ;;
    enabled) ENABLED="$val" ;;
    use_sudo) USE_SUDO="$val" ;;
    # Brother options not implemented (this module is systemd-only).
    arguments|args|pattern|runlevel|sleep|use)
      FAILED=true; MSG="$key is not supported yet (see docs/COVERAGE.md)"; emit_result ;;
    *) _unknown+="${_unknown:+, }$key" ;;
  esac
done
if [ -n "$_unknown" ]; then
  FAILED=true; MSG="Unsupported parameter(s): $_unknown"; emit_result
fi

if [ -n "$ENABLED" ]; then
  _n="$(_norm_bool "$ENABLED")"
  if [ "$_n" = INVALID ]; then
    FAILED=true; MSG="enabled must be a boolean (true/false/yes/no); got '$ENABLED'"; emit_result
  fi
  ENABLED="$_n"
fi

case "${USE_SUDO,,}" in
  auto|true|false) USE_SUDO="${USE_SUDO,,}" ;;
  yes) USE_SUDO=true ;;
  no) USE_SUDO=false ;;
  *) FAILED=true; MSG="use_sudo must be one of: auto, true, false, yes, no; got '$USE_SUDO'"; emit_result ;;
esac

case "$STATE" in
  started|stopped|restarted|reloaded|"") ;;
  *) FAILED=true; MSG="state must be one of: started, stopped, restarted, reloaded; got '$STATE'"; emit_result ;;
esac

if [ -z "$NAME" ]; then
  FAILED=true; MSG="name is required"; emit_result
fi
if [[ "$NAME" =~ [[:space:]] ]]; then
  FAILED=true; MSG="name must be a unit name without whitespace; got '$NAME'"; emit_result
fi

if [ -z "$STATE" ] && [ -z "$ENABLED" ]; then
  FAILED=true; MSG="one of state, enabled is required"; emit_result
fi

detect_sudo

if ! command_exists systemctl; then
  FAILED=true; MSG="The 'systemctl' command is required but not found on this system."; emit_result
fi

# ---- Apply ----
# Read-only queries (is-active, is-enabled) run without sudo.
is_active=false
systemctl is-active --quiet "$NAME" 2>/dev/null && is_active=true

case "$STATE" in
  started)
    if [ "$is_active" = false ]; then
      run_cmd $SUDO_PREFIX systemctl start "$NAME"
      [ "$RUN_RC" -eq 0 ] || { FAILED=true; RC=$RUN_RC; MSG="start failed: $RUN_STDOUT"; emit_result; }
      STATE_CHANGED=true; CHANGED=true
    fi
    ;;
  stopped)
    if [ "$is_active" = true ]; then
      run_cmd $SUDO_PREFIX systemctl stop "$NAME"
      [ "$RUN_RC" -eq 0 ] || { FAILED=true; RC=$RUN_RC; MSG="stop failed: $RUN_STDOUT"; emit_result; }
      STATE_CHANGED=true; CHANGED=true
    fi
    ;;
  restarted|reloaded)
    # Same as ansible.builtin.service: a unit that is not running is started.
    if [ "$is_active" = false ]; then _act=start
    elif [ "$STATE" = restarted ]; then _act=restart
    else _act=reload; fi
    run_cmd $SUDO_PREFIX systemctl "$_act" "$NAME"
    [ "$RUN_RC" -eq 0 ] || { FAILED=true; RC=$RUN_RC; MSG="$_act failed: $RUN_STDOUT"; emit_result; }
    STATE_CHANGED=true; CHANGED=true
    ;;
  "") : ;;  # no runtime change requested
esac

if [ -n "$ENABLED" ]; then
  # is-enabled prints enabled|enabled-runtime|disabled|static|indirect|masked|...
  # static/indirect/alias/generated units cannot be (dis)abled: no-op, like the brother.
  is_enabled_out="$(systemctl is-enabled "$NAME" 2>/dev/null)"
  case "$is_enabled_out" in enabled|enabled-runtime) cur=true ;; *) cur=false ;; esac
  case "$is_enabled_out" in static|indirect|alias|generated|transient) cur=skip ;; esac
  if [ "$ENABLED" = true ] && [ "$cur" = false ]; then
    run_cmd $SUDO_PREFIX systemctl enable "$NAME"
    [ "$RUN_RC" -eq 0 ] || { FAILED=true; RC=$RUN_RC; MSG="enable failed: $RUN_STDOUT"; emit_result; }
    ENABLE_CHANGED=true; CHANGED=true
  elif [ "$ENABLED" = false ] && [ "$cur" = true ]; then
    run_cmd $SUDO_PREFIX systemctl disable "$NAME"
    [ "$RUN_RC" -eq 0 ] || { FAILED=true; RC=$RUN_RC; MSG="disable failed: $RUN_STDOUT"; emit_result; }
    ENABLE_CHANGED=true; CHANGED=true
  fi
fi

if [ "$CHANGED" = false ]; then
  MSG="Service $NAME is already in the desired state"
else
  MSG="Service $NAME state updated"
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
