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
# Ansible-compatible pure-bash replacement for ansible.builtin.known_hosts
# Manages SSH known_hosts entries — pure Bash.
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

name="$(_get name "")"
key="$(_get key "")"
state="$(_get state "present")"
path_file="$(_get path "${HOME:-/root}/.ssh/known_hosts")"
hash_host="$(_get hash_host "false")"

use_sudo="$(_get use_sudo "auto")"

# ---- Validate input (before any host access) ----
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }
_jesc() {
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"
  printf '%s' "$s"
}
_vfail() { echo "{\"failed\":true,\"msg\":\"$(_jesc "$1")\"}"; exit 1; }

# Unknown parameters: key=value args plus keys of the ARGS_JSON env var.
_keys=()
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do _keys+=("${_a%%=*}"); done
if [ -n "${ARGS_JSON:-}" ]; then
  while IFS= read -r _k; do
    [ -n "$_k" ] && _keys+=("$_k")
  done < <(printf '%s' "$ARGS_JSON" | tr '\n\r\t' '   ' | grep -oE '"[A-Za-z_][A-Za-z0-9_-]*"[[:space:]]*:' | sed -E 's/^"//; s/"[[:space:]]*:$//')
fi
_unknown=()
for _k in ${_keys[@]+"${_keys[@]}"}; do
  case "$_k" in
    name|key|state|path|hash_host|use_sudo|_ansible_*) ;;
    *) _unknown+=("$_k") ;;
  esac
done
if [ ${#_unknown[@]} -gt 0 ]; then
  _u="${_unknown[*]}"
  _vfail "Unsupported parameter(s): ${_u// /, }"
fi

[ -n "$name" ] || _vfail "name is required"
if [[ "$name" =~ [[:space:]] ]]; then
  _vfail "name must be a host name without whitespace; got '$name'"
fi

case "$state" in
  present|absent) ;;
  *) _vfail "state must be one of: present, absent; got '$state'" ;;
esac

case "${use_sudo,,}" in
  auto|true|false|yes|no) ;;
  *) _vfail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

_n="$(_norm_bool "$hash_host")"
[ "$_n" = INVALID ] && _vfail "hash_host must be a boolean (true/false/yes/no); got '$hash_host'"
hash_host="$_n"

if [[ "$path_file" != /* && "$path_file" != "~/"* ]]; then
  _vfail "path must be an absolute path or start with '~/'; got '$path_file'"
fi
case "$path_file" in "~/"*) path_file="${HOME:-/root}/${path_file#\~/}" ;; esac

if [ "$state" = "present" ] && [ -z "$key" ]; then
  _vfail "key is required when state=present"
fi
if [ -n "$key" ]; then
  # `ssh-keyscan` output is '<host> <type> <base64>': drop a leading host token
  # equal to name so the entry written below is '<name> <type> <base64>'.
  if [[ "$key" == "$name "* ]] && [[ "${key#"$name "}" =~ ^(ssh-|ecdsa-sha2-|sk-) ]]; then
    key="${key#"$name "}"
  fi
  if [[ "$key" == *$'\n'* ]] || ! [[ "$key" =~ ^(ssh-|ecdsa-sha2-|sk-)[A-Za-z0-9@._-]+\ [A-Za-z0-9+/]{16,}={0,3}(\ .*)?$ ]]; then
    _vfail "key must be an OpenSSH public key line '<type> <base64> [comment]' on a single line; got '$key'"
  fi
fi

[ "${ANSIBLE_CHECK_MODE:-false}" = true ] || mkdir -p "$(dirname "$path_file")" 2>/dev/null

# Build the entry line (optionally hashed host)
entry="$name $key"
if [ "$hash_host" = "true" ]; then
  hashed="$(printf '%s' "$name" | sha1sum | awk '{print $1}')"
  entry="|1|$(printf '%s' "$hashed" | base64 2>/dev/null || printf '%s' "$hashed")| $key"
fi

if [ "$state" = "absent" ]; then
  if grep -qF -- "$name" "$path_file" 2>/dev/null; then
    # grep -v exits 1 when ALL lines are filtered out (empty output); do NOT gate
    # mv on its exit status or the single-line file would never be truncated.
    if ! [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
      grep -vF -- "$name" "$path_file" > "${path_file}.tmp" 2>/dev/null || true
      mv "${path_file}.tmp" "$path_file"
    fi
    echo "{\"changed\":true,\"name\":\"$(_jesc "$name")\",\"state\":\"absent\",\"path\":\"$(_jesc "$path_file")\",\"invocation\":{\"module_args\":{\"name\":\"$(_jesc "$name")\",\"state\":\"$(_jesc "$state")\"}}}"
  else
    echo "{\"changed\":false,\"name\":\"$(_jesc "$name")\",\"state\":\"absent\",\"path\":\"$(_jesc "$path_file")\",\"invocation\":{\"module_args\":{\"name\":\"$(_jesc "$name")\",\"state\":\"$(_jesc "$state")\"}}}"
  fi
else
  if grep -qF "$entry" "$path_file" 2>/dev/null; then
    echo "{\"changed\":false,\"name\":\"$(_jesc "$name")\",\"state\":\"present\",\"path\":\"$(_jesc "$path_file")\",\"invocation\":{\"module_args\":{\"name\":\"$(_jesc "$name")\",\"state\":\"$(_jesc "$state")\"}}}"
  else
    [ "${ANSIBLE_CHECK_MODE:-false}" = true ] || printf '%s\n' "$entry" >> "$path_file"
    echo "{\"changed\":true,\"name\":\"$(_jesc "$name")\",\"state\":\"present\",\"path\":\"$(_jesc "$path_file")\",\"invocation\":{\"module_args\":{\"name\":\"$(_jesc "$name")\",\"state\":\"$(_jesc "$state")\"}}}"
  fi
fi