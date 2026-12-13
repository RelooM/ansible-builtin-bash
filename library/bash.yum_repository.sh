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
# Ansible-compatible pure-bash replacement for ansible.builtin.yum_repository
# Manages YUM/DNF repository definition files — pure Bash.
set -uo pipefail

REPO_DIR="${REPO_DIR:-/etc/yum.repos.d}"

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

_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# ---- Validate input (before any host access) ----
_jesc() {
  local m="${1//\\/\\\\}"; m="${m//\"/\\\"}"; m="${m//$'\n'/\\n}"; m="${m//$'\r'/\\r}"; m="${m//$'\t'/\\t}"
  printf '%s' "$m"
}
_fail() {
  local m="$1"
  m="${m//\\/\\\\}"; m="${m//\"/\\\"}"; m="${m//$'\n'/\\n}"; m="${m//$'\r'/\\r}"; m="${m//$'\t'/\\t}"
  echo "{\"failed\":true,\"msg\":\"$m\"}"
  exit 1
}

# Keys the module understands. Only name, description, baseurl, gpgcheck,
# enabled, state and use_sudo are written to the .repo file; the rest are
# accepted, not implemented.
_known_keys=" name repoid state file description baseurl mirrorlist metalink gpgcheck repo_gpgcheck gpgkey sslverify sslcacert sslclientkey sslclientcert exclude includepkgs priority module_hotfixes enabled proxy username password cost timeout async throttle use_sudo "
_unknown=""
_seen=()
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do _seen+=("${_a%%=*}"); done
# Keys given through the legacy ARGS_JSON env var (top-level "key": pairs).
_jre='"([A-Za-z_][A-Za-z0-9_-]*)"[[:space:]]*:'
_jrest="${ARGS_JSON:-}"
while [[ "$_jrest" =~ $_jre ]]; do
  _seen+=("${BASH_REMATCH[1]}")
  _jrest="${_jrest#*"${BASH_REMATCH[0]}"}"
done
for _k in ${_seen[@]+"${_seen[@]}"}; do
  case "$_known_keys" in
    *" $_k "*) ;;
    *) case ", $_unknown, " in *", $_k, "*) ;; *) _unknown+="${_unknown:+, }$_k" ;; esac ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"

_name="$(_get name "")"
[ -n "$_name" ] || _fail "name is required"
_re='^[A-Za-z0-9._:-]+$'
[[ "$_name" =~ $_re ]] || _fail "name must be a repo id of letters, digits, '.', '_', ':' or '-' without whitespace or '/'; got '$_name'"

_v="$(_get state present)"
case "$_v" in present|absent) ;; *) _fail "state must be one of: present, absent; got '$_v'" ;; esac

_v="${USE_SUDO:-$(_get use_sudo auto)}"
case "${_v,,}" in auto|true|false|yes|no|0|1) ;; *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$_v'" ;; esac

for _k in name description baseurl mirrorlist metalink gpgkey exclude includepkgs proxy username password throttle sslcacert sslclientkey sslclientcert file; do
  _v="$(_get "$_k" "")"
  case "$_v" in *$'\n'*|*$'\r'*) _fail "$_k must be a single line without newlines" ;; esac
done

_v="$(_get file "")"
if [ -n "$_v" ]; then
  _re='^[A-Za-z0-9._-]+$'
  [[ "$_v" =~ $_re ]] || _fail "file must be a filename (letters, digits, '.', '_', '-') without path separators or whitespace; got '$_v'"
fi

for _k in gpgcheck repo_gpgcheck sslverify module_hotfixes enabled async; do
  _v="$(_get "$_k" "")"
  if [ -n "$_v" ] && [ "$(_norm_bool "$_v")" = INVALID ]; then
    _fail "$_k must be a boolean (true/false/yes/no); got '$_v'"
  fi
done

for _k in priority cost timeout; do
  _v="$(_get "$_k" "")"
  if [ -n "$_v" ]; then
    _re='^[0-9]+$'
    [[ "$_v" =~ $_re ]] || _fail "$_k must be a non-negative integer; got '$_v'"
  fi
done

_url_re='^(https?|ftp|file)://[^[:space:]]+$'
for _k in mirrorlist metalink; do
  _v="$(_get "$_k" "")"
  if [ -n "$_v" ]; then
    [[ "$_v" =~ $_url_re ]] || _fail "$_k must be a URL (http, https, ftp or file); got '$_v'"
  fi
done
for _k in baseurl gpgkey; do
  _v="$(_get "$_k" "")"
  if [ -n "$_v" ]; then
    # may be a comma- and/or space-separated list of URLs
    for _u in ${_v//,/ }; do
      [[ "$_u" =~ $_url_re ]] || _fail "$_k must be a URL (http, https, ftp or file) or a list of them; got '$_v'"
    done
  fi
done

_v="$(_get proxy "")"
if [ -n "$_v" ] && [ "$_v" != "_none_" ]; then
  _re='^[A-Za-z][A-Za-z0-9+.-]*://[^[:space:]]+$'
  [[ "$_v" =~ $_re ]] || _fail "proxy must be a URL (scheme://host) or _none_; got '$_v'"
fi

_v="$(_get throttle "")"
if [ -n "$_v" ]; then
  _re='^[0-9]+(\.[0-9]+)?[kKmMgG]?$'
  [[ "$_v" =~ $_re ]] || _fail "throttle must be a number with optional k, M or G suffix (e.g. 1.5M); got '$_v'"
fi

for _k in sslcacert sslclientkey sslclientcert; do
  _v="$(_get "$_k" "")"
  if [ -n "$_v" ] && [[ "$_v" != /* ]]; then
    _fail "$_k must be an absolute path; got '$_v'"
  fi
done

# sudo-aware: honour use_sudo. Default 'auto' escalates via sudo -n when the
# connecting user is non-root (no Ansible become needed — matches rest of repo).
case "${USE_SUDO:-$(_get use_sudo auto)}" in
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

name="$(_get name "")"
description="$(_get description "$name")"
baseurl="$(_get baseurl "")"
gpgcheck="$(_get gpgcheck "1")"
enabled="$(_get enabled "1")"
state="$(_get state "present")"

repo_file="$REPO_DIR/$name.repo"
tmp_file="$(mktemp)"

if [ "$state" = "absent" ]; then
  if [ -f "$repo_file" ]; then
    if ! run rm -f "$repo_file"; then
      echo "{\"failed\":true,\"msg\":\"cannot remove $repo_file (permission denied)\",\"path\":\"$repo_file\",\"invocation\":{\"module_args\":{\"name\":\"$name\",\"state\":\"$state\"}}}"
      exit 1
    fi
    echo "{\"changed\":true,\"repo\":\"$name\",\"state\":\"absent\",\"path\":\"$(_jesc "$repo_file")\",\"invocation\":{\"module_args\":{\"name\":\"$name\",\"state\":\"$state\"}}}"
  else
    echo "{\"changed\":false,\"repo\":\"$name\",\"state\":\"absent\",\"path\":\"$(_jesc "$repo_file")\",\"invocation\":{\"module_args\":{\"name\":\"$name\",\"state\":\"$state\"}}}"
  fi
  exit 0
fi

# Build desired file content (written as the connecting user into a temp file)
{
  echo "[$name]"
  echo "name=$description"
  [ -n "$baseurl" ] && echo "baseurl=$baseurl"
  echo "enabled=$enabled"
  echo "gpgcheck=$gpgcheck"
} > "$tmp_file"

if [ -f "$repo_file" ] && diff -q "$tmp_file" "$repo_file" >/dev/null 2>&1; then
  rm -f "$tmp_file"
  echo "{\"changed\":false,\"repo\":\"$name\",\"state\":\"present\",\"path\":\"$(_jesc "$repo_file")\",\"invocation\":{\"module_args\":{\"name\":\"$name\",\"state\":\"$state\"}}}"
elif [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
  rm -f "$tmp_file"
  echo "{\"changed\":true,\"repo\":\"$name\",\"state\":\"present\",\"path\":\"$(_jesc "$repo_file")\",\"invocation\":{\"module_args\":{\"name\":\"$name\",\"state\":\"$state\"}}}"
else
  if ! ( run mkdir -p "$REPO_DIR" 2>/dev/null && run mv "$tmp_file" "$repo_file" ); then
    rm -f "$tmp_file"
    echo "{\"failed\":true,\"msg\":\"cannot write $repo_file (permission denied)\",\"path\":\"$repo_file\",\"invocation\":{\"module_args\":{\"name\":\"$name\",\"state\":\"$state\"}}}"
    exit 1
  fi
  echo "{\"changed\":true,\"repo\":\"$name\",\"state\":\"present\",\"path\":\"$(_jesc "$repo_file")\",\"invocation\":{\"module_args\":{\"name\":\"$name\",\"state\":\"$state\"}}}"
fi