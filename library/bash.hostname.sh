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
# Ansible-compatible pure-bash replacement for ansible.builtin.hostname
# Sets the system hostname persistently and live.
set -uo pipefail

ARGS_JSON="${ARGS_JSON:-{}}"

# Read an option: first from the Ansible args file (key=value, loaded by the
# bridge above), then from the legacy ARGS_JSON env var.
_get() {
  local key="$1" def="${2:-}" v="" a
  for a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
    case "$a" in "$key="*) v="${a#*=}" ;; esac
  done
  if [ -z "$v" ] && [ -n "${ARGS_JSON:-}" ]; then
    v="$(printf '%s' "$ARGS_JSON" | grep -o "\"$key\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -1 | sed -E "s/.*:[[:space:]]*\"//; s/\"$//")" || true
  fi
  [ -z "$v" ] && printf '%s' "$def" || printf '%s' "$v"
}

# ---- Validate input (before any host access) ----
_fail() {
  local m="$1"
  m="${m//\\/\\\\}"; m="${m//\"/\\\"}"; m="${m//$'\n'/\\n}"; m="${m//$'\r'/\\r}"; m="${m//$'\t'/\\t}"
  echo "{\"failed\":true,\"msg\":\"$m\"}"
  exit 1
}

_jesc() {
  local m="${1//\\/\\\\}"; m="${m//\"/\\\"}"; m="${m//$'\n'/\\n}"; m="${m//$'\r'/\\r}"; m="${m//$'\t'/\\t}"
  printf '%s' "$m"
}

_unknown=""
for _a in "$@"; do
  case "$_a" in
    *=*) ;;
    *) _unknown+="${_unknown:+, }$_a"; continue ;;
  esac
  case "${_a%%=*}" in
    name|use_sudo|_ansible_*) ;;
    use) ;; # accepted, not implemented
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
# Keys of the legacy ARGS_JSON env var (works on single- and multi-line JSON).
if [ -n "${ARGS_JSON:-}" ]; then
  while IFS= read -r _k; do
    case "$_k" in
      name|use_sudo|use|_ansible_*) ;;
      *) case ", $_unknown, " in *", $_k, "*) ;; *) _unknown+="${_unknown:+, }$_k" ;; esac ;;
    esac
  done < <(printf '%s' "$ARGS_JSON" | tr '\n\r\t' '   ' | grep -oE '"[A-Za-z_][A-Za-z0-9_-]*"[[:space:]]*:' | sed -E 's/^"//; s/"[[:space:]]*:$//')
fi
[ -n "$_unknown" ] && _fail "Unsupported parameter(s): $_unknown"

name="$(_get name "")"
[ -z "$name" ] && _fail "name is required"
_hre='^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$'
if [ "${#name}" -gt 253 ] || ! [[ "$name" =~ $_hre ]]; then
  _fail "name must be a valid RFC 1123 hostname (letters, digits, hyphens; labels up to 63 chars; up to 253 total); got '$name'"
fi
_use="$(_get use both)"
case "$_use" in
  systemd|static|transient|pretty|both) ;;
  *) _fail "use must be one of: systemd, static, transient, pretty, both; got '$_use'" ;;
esac
_us="${USE_SUDO:-$(_get use_sudo auto)}"
case "${_us,,}" in
  auto|true|false|yes|no|0|1) ;; # 0/1 kept for backward compatibility
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$_us'" ;;
esac

# sudo-aware: honour use_sudo. Default 'auto' escalates via sudo -n when the
# connecting user is non-root (no Ansible become needed — matches rest of repo).
case "${_us,,}" in
  no|false|0) USE_SUDO=no ;;
  yes|true|1) USE_SUDO=yes ;;
  *)          USE_SUDO=auto ;;
esac

run() {
  # Check mode: every run call changes the system, so skip it.
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then return 0; fi
  if [[ "$USE_SUDO" == "no" ]]; then
    "$@"
  elif [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    "$@"
  else
    if sudo -n true 2>/dev/null; then sudo -n "$@"; else sudo "$@"; fi
  fi
}

# Determine current effective hostname across工具.
current="$(hostnamectl --static 2>/dev/null)"
[ -z "$current" ] && current="$(hostname 2>/dev/null)"
[ -z "$current" ] && current="$(cat /etc/hostname 2>/dev/null)"

changed=true
if [ "$current" = "$name" ]; then
  changed=false
else
  if ! run hostnamectl set-hostname "$name" 2>/dev/null; then
    if ! run hostname "$name" 2>/dev/null; then
      echo "{\"failed\":true,\"msg\":\"cannot set live hostname (hostnamectl and hostname both failed)\",\"invocation\":{\"args\":{\"name\":\"$name\"}}}"
      exit 1
    fi
  fi
  if ! { [ "${ANSIBLE_CHECK_MODE:-false}" = true ] || printf '%s\n' "$name" | run tee /etc/hostname >/dev/null; }; then
    echo "{\"failed\":true,\"msg\":\"cannot write /etc/hostname (permission denied)\",\"invocation\":{\"args\":{\"name\":\"$name\"}}}"
    exit 1
  fi
fi

echo "{\"changed\":$changed,\"name\":\"$name\",\"previous\":\"$(_jesc "$current")\",\"invocation\":{\"args\":{\"name\":\"$name\"}}}"