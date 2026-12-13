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
# bash.debconf — Pure Bash replacement for ansible.builtin.debconf
# pre-seeds the debconf database with values.

set -euo pipefail

# ---- Constants ----
MODULE_NAME="bash.debconf"
CHANGED=false
FAILED=false
MSG=""
STDOUT=""
STDERR=""
RC=0

# ---- Defaults ----
name=""
question=""
value=""
vtype="string"
unseen=false
use_sudo="auto"
SUDO_PREFIX=""

# ---- Helper: emit JSON result and exit ----
emit_result() {
  local out
  out="{"
  out+="\"changed\": $CHANGED,"
  out+="\"failed\": $FAILED,"
  out+="\"msg\": $(jq_safe "$MSG")"
  out+=", \"rc\": $RC"
  [ -n "$STDOUT" ] && out+=", \"stdout\": $(jq_safe "$STDOUT")"
  [ -n "$STDERR" ] && out+=", \"stderr\": $(jq_safe "$STDERR")"
  
  out+=", \"invocation\": {\"module_args\": {"
  out+="\"name\": $(jq_safe "$name"), "
  out+="\"question\": $(jq_safe "$question"), "
  out+="\"value\": $(jq_safe "$value"), "
  out+="\"vtype\": $(jq_safe "$vtype"), "
  out+="\"unseen\": $unseen, "
  out+="\"use_sudo\": $(jq_safe "$use_sudo")"
  out+="}}}"
  
  echo "$out"
  [ "$FAILED" = true ] && exit 1 || exit 0
}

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

command_exists() { command -v "$1" >/dev/null 2>&1; }

detect_sudo() {
  if [ "$use_sudo" = "auto" ]; then
    if [ "$(id -u)" -ne 0 ] && command_exists sudo; then
      SUDO_PREFIX="sudo -n"
    fi
  elif [ "$use_sudo" = "true" ]; then
    if command_exists sudo; then
      SUDO_PREFIX="sudo -n"
    else
      FAILED=true; MSG="sudo requested but not found"; emit_result
    fi
  fi
}

run_cmd() {
  local cmd=("$@")
  # Check mode: every run_cmd call changes the system, so skip it.
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
    cat >/dev/null
    STDOUT=""; STDERR=""; RC=0
    return 0
  fi
  [ -n "$SUDO_PREFIX" ] && cmd=($SUDO_PREFIX "${cmd[@]}")
  set +e
  local tmp_err=$(mktemp)
  STDOUT=$("${cmd[@]}" 2>"$tmp_err")
  RC=$?
  STDERR=$(cat "$tmp_err")
  rm -f "$tmp_err"
  set -e
  return $RC
}

# ---- Argument Parsing ----
for arg in "$@"; do
  case "$arg" in
    name=*) name="${arg#*=}" ;; # Package name
    package=*) name="${arg#*=}" ;; # Alias for name
    question=*) question="${arg#*=}" ;;
    value=*) value="${arg#*=}" ;;
    vtype=*) vtype="${arg#*=}" ;;
    unseen=*) [[ "${arg#*=}" =~ ^(true|yes|1|True|TRUE)$ ]] && unseen=true || unseen=false ;;
    use_sudo=*) use_sudo="${arg#*=}" ;;
    *) # handle name= as package if not already set
       if [[ "$arg" == name=* ]]; then
         name="${arg#*=}"
       fi
       ;;
  esac
done

# ---- Validate input (before any host access) ----
_bad() { FAILED=true; MSG="$1"; emit_result; }
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# Unknown parameters fail. `state` is accepted for ansible.builtin.debconf
# compatibility (used in playbooks) but not implemented.
_unknown=""
for _a in "$@"; do
  case "$_a" in
    *=*) ;;
    *) _unknown+="${_unknown:+, }$_a"; continue ;;
  esac
  case "${_a%%=*}" in
    name|package|question|value|vtype|unseen|use_sudo|_ansible_*) ;;
    state) ;; # accepted, not implemented
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
[ -n "$_unknown" ] && _bad "Unsupported parameter(s): $_unknown"

[ -z "$name" ] && _bad "name is required"
[ -z "$question" ] && _bad "question is required"
if [[ "$question" =~ [[:space:]] ]]; then
  _bad "question must be a debconf question name without whitespace; got '$question'"
fi
case "$vtype" in
  string|boolean|select|multiselect|password|text|note|title|error|seen) ;;
  *) _bad "vtype must be one of: string, boolean, select, multiselect, password, text, note, title, error, seen; got '$vtype'" ;;
esac
for _a in "$@"; do
  case "$_a" in
    unseen=?*)
      _n="$(_norm_bool "${_a#*=}")"
      [ "$_n" = INVALID ] && _bad "unseen must be a boolean (true/false/yes/no); got '${_a#*=}'"
      unseen="$_n" ;;
  esac
done
if [ "$vtype" = boolean ] && [ -n "$value" ]; then
  [ "$(_norm_bool "$value")" = INVALID ] && _bad "value must be a boolean (true/false/yes/no) when vtype=boolean; got '$value'"
fi
case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) _bad "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

detect_sudo

# 1. Get current value via debconf-show. This is reliable even for selections
#    set without a registered template, unlike `debconf-communicate GET` which
#    returns "10 <question> doesn't exist" in that case (so curr_val would stay
#    empty and the module would always report changed).
# debconf-show <package> outputs:
#   * <package>/<question>: <value>   (seen)
#     <package>/<question>: <value>   (unseen)
set +e
curr_line=$(debconf-show "$name" 2>/dev/null | grep -F "$question:" || true)
set -e

curr_val=""
exists=false
if [ -n "$curr_line" ]; then
  exists=true
  # Strip everything up to and including the first ": " to obtain the value.
  curr_val="${curr_line#*: }"
fi

# 2. Check if change needed
if [ "$exists" = true ] && [ "$curr_val" = "$value" ]; then
    MSG="Value already set to '$value'"
    emit_result
fi

# 3. Set value
# Format for debconf-set-selections: <package> <question> <vtype> <value>
# If unseen=true, use debconf-set-selections -u
cmd=("debconf-set-selections")
[ "$unseen" = true ] && cmd+=("-u")

if ! printf "%s %s %s %s\n" "$name" "$question" "$vtype" "$value" | run_cmd "${cmd[@]}"; then
    FAILED=true
    MSG="Failed to set debconf selection"
    emit_result
fi

CHANGED=true
MSG="Successfully set debconf selection $name/$question to $value"
emit_result
