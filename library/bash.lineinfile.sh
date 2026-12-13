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
# ansible-module: bash.lineinfile
# description: Ensure a line is present/absent in a file — pure-Bash replacement
#   for ansible.builtin.lineinfile. Calls sudo -n internally when running as
#   non-root (no Ansible become needed).
# options:
#   path:
#     description: The file to modify.
#     required: true
#     type: str
#   line:
#     description: The line to insert/ensure present.
#     required: false
#     type: str
#   regex:
#     description: Regex to match existing lines (instead of matching the line literally).
#     required: false
#     type: str
#   state:
#     description: Whether the line should be present or absent.
#     required: false
#     type: str
#     default: "present"
#     choices: [present, absent]
#   create:
#     description: Create the file if it does not exist.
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

MODULE_NAME="bash.lineinfile"
CHANGED=false
FAILED=false
MSG=""
RC=0
PATH_=""
LINE=""
REGEX=""
STATE="present"
CREATE=false
USE_SUDO="auto"
SUDO_PREFIX=""

# ---- Helpers ----
jq_safe() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"
  printf '"%s"' "$s"
}

command_exists() { command -v "$1" >/dev/null 2>&1; }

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
  out+=",\"invocation\": {\"args\": {"
  out+="\"path\": $(jq_safe "$PATH_")"
  out+=",\"line\": $(jq_safe "$LINE")"
  out+=",\"regex\": $(jq_safe "$REGEX")"
  out+=",\"state\": $(jq_safe "$STATE")"
  out+=",\"create\": $(jq_safe "$CREATE")"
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
    path) PATH_="$val" ;;
    line) LINE="$val" ;;
    regex) REGEX="$val" ;;
    state) STATE="$val" ;;
    create) CREATE="$val" ;;
    use_sudo) USE_SUDO="$val" ;;
  esac
done

# ---- Validate input (before any host access) ----
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }
_fail() { FAILED=true; MSG="$1"; emit_result; }
_nl=$'\n'

_unknown=""
for _a in "$@"; do
  case "${_a%%=*}" in
    path|line|regex|state|create|use_sudo) ;;
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"

[ -n "$PATH_" ] || _fail "path is required"
[[ "$PATH_" == /* ]] || _fail "path must be an absolute path; got '$PATH_'"
[[ "$PATH_" != *"$_nl"* ]] || _fail "path must be a single line without newlines"

case "$STATE" in
  present|absent) ;;
  "") STATE="present" ;;
  *) _fail "state must be one of: present, absent; got '$STATE'" ;;
esac

if [ -n "$CREATE" ]; then
  _n="$(_norm_bool "$CREATE")"
  [ "$_n" != INVALID ] || _fail "create must be a boolean (true/false/yes/no); got '$CREATE'"
  CREATE="$_n"
else
  CREATE=false
fi

[[ "$LINE" != *"$_nl"* ]] || _fail "line must be a single line without newlines"
[[ "$REGEX" != *"$_nl"* ]] || _fail "regex must be a single line without newlines"

if [ "$STATE" = present ] && [ -z "$LINE" ]; then
  _fail "line is required when state=present"
fi
if [ "$STATE" = absent ] && [ -z "$LINE" ] && [ -z "$REGEX" ]; then
  _fail "one of line, regex is required when state=absent"
fi

case "${USE_SUDO,,}" in
  auto|true|false) USE_SUDO="${USE_SUDO,,}" ;;
  yes) USE_SUDO=true ;;
  no) USE_SUDO=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$USE_SUDO'" ;;
esac

detect_sudo

if [ ! -f "$PATH_" ]; then
  if [ "$CREATE" = "true" ]; then
    run_cmd $SUDO_PREFIX bash -c ": > $(printf '%q' "$PATH_")"
    [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="Failed to create $PATH_: $RUN_STDOUT"; emit_result; }
  else
    FAILED=true; MSG="Destination $PATH_ does not exist and create=false"; emit_result
  fi
fi

# Match pattern: explicit regex wins for deletion, else literal line.
# When a regex is given, "already present" is judged on the literal LINE
# (regex matches any equivalent line); deletion still targets the regex.
if [ -n "$REGEX" ]; then
  MATCH_RE="$REGEX"
  PRESENT_RE="^$(printf '%s' "$LINE" | sed 's/[][\.^*$/]/\\&/g')\$"
else
  MATCH_RE="^$(printf '%s' "$LINE" | sed 's/[][\.^*$/]/\\&/g')\$"
  PRESENT_RE="$MATCH_RE"
fi

EXISTING="$($SUDO_PREFIX grep -cE "$PRESENT_RE" "$PATH_" 2>/dev/null || true)"
EXISTING="${EXISTING:-0}"

if [ "$STATE" = "present" ]; then
  if [ "${EXISTING:-0}" -eq 0 ]; then
    if [ -n "$REGEX" ]; then
      run_cmd $SUDO_PREFIX sed -i -E "/$MATCH_RE/d" "$PATH_"
      [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="Failed to replace line in $PATH_: $RUN_STDOUT"; emit_result; }
    fi
    run_cmd $SUDO_PREFIX bash -c "printf '%s\n' $(printf '%q' "$LINE") >> $(printf '%q' "$PATH_")"
    [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="Failed to append line to $PATH_: $RUN_STDOUT"; emit_result; }
    CHANGED=true
  fi
elif [ "$STATE" = "absent" ]; then
  if [ "${EXISTING:-0}" -gt 0 ]; then
    run_cmd $SUDO_PREFIX sed -i -E "/$MATCH_RE/d" "$PATH_"
    [ "$RUN_RC" -eq 0 ] || { FAILED=true; MSG="Failed to remove line from $PATH_: $RUN_STDOUT"; emit_result; }
    CHANGED=true
  fi
fi

if [ "$CHANGED" = false ]; then
  MSG="Line already in desired state in $PATH_"
else
  MSG="Line state updated in $PATH_"
fi

emit_result
