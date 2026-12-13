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
#   pure-Bash replacement for ansible.builtin.service.
#   Callable as `bash.service:` in Ansible playbooks. Calls sudo -n internally
#   when running as non-root (no Ansible become needed).
# options:
#   name:
#     description: Unit name, e.g. "nginx.service".
#     required: true
#     type: str
#   state:
#     description: Desired runtime state.
#     required: false
#     type: str
#     choices: [started, stopped, restarted, reloaded]
#     aliases: [start, stop, restart, reload]
#   enabled:
#     description: Whether the unit should be enabled/disabled at boot.
#     required: false
#     type: bool
#   daemon_reload:
#     description: Run `systemctl daemon-reload` before other operations.
#     required: false
#     type: bool
#     default: false
#   use_sudo:
#     description: Sudo policy — auto (sudo -n when non-root), true (force), false (never).
#     required: false
#     type: str
#     default: "auto"
#
# Output (stdout): single JSON object with changed/failed/msg/rc/invocation.args.
set -uo pipefail

MODULE_NAME="bash.service"
CHANGED=false
FAILED=false
MSG=""
RC=0
NAME=""
STATE=""
ENABLED=""
DAEMON_RELOAD=false
STATE_CHANGED=false
ENABLE_CHANGED=false
USE_SUDO="auto"
SUDO_PREFIX=""

# ---- Helpers (shared boilerplate, no jq dependency) ----
jq_safe() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"
  printf '"%s"' "$s"
}

command_exists() { command -v "$1" >/dev/null 2>&1; }

# Detect sudo prefix from use_sudo + EUID. Uses passwordless sudo (-n) to avoid
# blocking on a password prompt; falls back to plain sudo only when forced.
detect_sudo() {
  SUDO_PREFIX=""
  case "$USE_SUDO" in
    false) SUDO_PREFIX="" ;;
    true)  SUDO_PREFIX="sudo" ;;
    auto|*)
      if [ "$(id -u)" -ne 0 ]; then
        if command_exists sudo; then
          if sudo -n true >/dev/null 2>&1; then SUDO_PREFIX="sudo -n"; else SUDO_PREFIX="sudo"; fi
        else
          FAILED=true; MSG="Running as non-root but sudo is unavailable. Install sudo or set use_sudo=false."; emit_result
        fi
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
  out+=",\"invocation\": {\"args\": {"
  out+="\"name\": $(jq_safe "$NAME")"
  out+=",\"state\": $(jq_safe "$STATE")"
  out+=",\"enabled\": $(jq_safe "$ENABLED")"
  out+=",\"daemon_reload\": $(jq_safe "$DAEMON_RELOAD")"
  out+=",\"use_sudo\": $(jq_safe "$USE_SUDO")"
  out+="}}"
  out+="}"
  printf '%s\n' "$out"
  [ "$FAILED" = true ] && exit 1
  exit 0
}

# ---- Parse arguments ----
# Dual contract: prefer positional key=value ($@); if ARGS_JSON env is set and
# no positional args were given, parse the JSON object as key=value pairs.
if [ "$#" -eq 0 ] && [ -n "${ARGS_JSON:-}" ]; then
  # Best-effort JSON->kv using jq if available, else a tolerant grep fallback.
  if command_exists jq; then
    while IFS== read -r k v; do
      [ -n "$k" ] || continue
      set -- "$@" "$k=$v"
    done < <(printf '%s' "$ARGS_JSON" | jq -r 'to_entries[] | "\(.key)=\(.value)"' 2>/dev/null)
  else
    for kv in $(printf '%s' "$ARGS_JSON" | grep -o '"[a-zA-Z_]*"[[:space:]]*:[[:space:]]*"[^"]*"' | sed -E 's/"([a-zA-Z_]*)"[[:space:]]*:[[:space:]]*"([^"]*)"/\1=\2/'); do
      set -- "$@" "$kv"
    done
  fi
fi

for arg in "$@"; do
  case "$arg" in
    *=*) key="${arg%%=*}"; val="${arg#*=}" ;;
    *) continue ;;
  esac
  case "$key" in
    name) NAME="$val" ;;
    state) STATE="$val" ;;
    enabled) ENABLED="$val" ;;
    daemon_reload) DAEMON_RELOAD="$val" ;;
    use_sudo) USE_SUDO="$val" ;;
  esac
done

# ---- Validate input (before any host access) ----
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

_unknown=""
for _a in "$@"; do
  case "${_a%%=*}" in
    name|state|enabled|daemon_reload|use_sudo) ;;
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
if [ -n "$_unknown" ]; then
  FAILED=true; MSG="Unsupported parameter(s): $_unknown"; emit_result
fi

for _b in ENABLED DAEMON_RELOAD; do
  _v="${!_b}"
  if [ -n "$_v" ] && [ "$_v" != "null" ]; then
    _n="$(_norm_bool "$_v")"
    if [ "$_n" = INVALID ]; then
      FAILED=true; MSG="${_b,,} must be a boolean (true/false/yes/no); got '$_v'"; emit_result
    fi
    printf -v "$_b" '%s' "$_n"
  fi
done
[ "$ENABLED" = "null" ] && ENABLED=""
[ -z "$DAEMON_RELOAD" ] && DAEMON_RELOAD=false

case "${USE_SUDO,,}" in
  auto|true|false) USE_SUDO="${USE_SUDO,,}" ;;
  yes) USE_SUDO=true ;;
  no) USE_SUDO=false ;;
  *) FAILED=true; MSG="use_sudo must be one of: auto, true, false, yes, no; got '$USE_SUDO'"; emit_result ;;
esac

case "$STATE" in
  started|start) STATE="started" ;;
  stopped|stop) STATE="stopped" ;;
  restarted|restart) STATE="restarted" ;;
  reloaded|reload) STATE="reloaded" ;;
  "") STATE="" ;;
  *) FAILED=true; MSG="state must be one of: started, stopped, restarted, reloaded, start, stop, restart, reload; got '$STATE'"; emit_result ;;
esac

# daemon_reload is a global command and does not require a name.
if [ -z "$NAME" ] && [ "$DAEMON_RELOAD" != "true" ]; then
  FAILED=true; MSG="name is required"; emit_result
fi
if [[ "$NAME" =~ [[:space:]] ]]; then
  FAILED=true; MSG="name must be a unit name without whitespace; got '$NAME'"; emit_result
fi

if [ -z "$STATE" ] && [ -z "$ENABLED" ] && [ "$DAEMON_RELOAD" != "true" ]; then
  FAILED=true; MSG="one of state, enabled, daemon_reload is required"; emit_result
fi

detect_sudo

if ! command_exists systemctl; then
  FAILED=true; MSG="The 'systemctl' command is required but not found on this system."; emit_result
fi

# ---- Apply ----
if [ "$DAEMON_RELOAD" = "true" ]; then
  run_cmd $SUDO_PREFIX systemctl daemon-reload
  [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="daemon-reload failed: $RUN_STDOUT"; emit_result; }
  CHANGED=true
fi

case "$STATE" in
  started)
    if ! $SUDO_PREFIX systemctl is-active --quiet "$NAME"; then
      run_cmd $SUDO_PREFIX systemctl start "$NAME"
      [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="start failed: $RUN_STDOUT"; emit_result; }
      STATE_CHANGED=true; CHANGED=true
    fi
    ;;
  stopped)
    if $SUDO_PREFIX systemctl is-active --quiet "$NAME"; then
      run_cmd $SUDO_PREFIX systemctl stop "$NAME"
      [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="stop failed: $RUN_STDOUT"; emit_result; }
      STATE_CHANGED=true; CHANGED=true
    fi
    ;;
  restarted)
    run_cmd $SUDO_PREFIX systemctl restart "$NAME"
    [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="restart failed: $RUN_STDOUT"; emit_result; }
    STATE_CHANGED=true; CHANGED=true
    ;;
  reloaded)
    run_cmd $SUDO_PREFIX systemctl reload-or-restart "$NAME"
    [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="reload failed: $RUN_STDOUT"; emit_result; }
    STATE_CHANGED=true; CHANGED=true
    ;;
  "") : ;;  # no runtime change requested
esac

if [ -n "$ENABLED" ] && [ "$ENABLED" != "null" ]; then
  norm_enabled=false
  case "$ENABLED" in true|True|TRUE|1|yes) norm_enabled=true ;; esac
  is_enabled="$($SUDO_PREFIX systemctl is-enabled "$NAME" 2>/dev/null || echo disabled)"
  if [ "$norm_enabled" = true ] && [ "$is_enabled" != "enabled" ]; then
    run_cmd $SUDO_PREFIX systemctl enable "$NAME"
    [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="enable failed: $RUN_STDOUT"; emit_result; }
    ENABLE_CHANGED=true; CHANGED=true
  elif [ "$norm_enabled" = false ] && [ "$is_enabled" = "enabled" ]; then
    run_cmd $SUDO_PREFIX systemctl disable "$NAME"
    [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="disable failed: $RUN_STDOUT"; emit_result; }
    ENABLE_CHANGED=true; CHANGED=true
  fi
fi

if [ "$CHANGED" = false ]; then
  MSG="Service $NAME is already in the desired state"
else
  MSG="Service $NAME state updated"
fi

emit_result
