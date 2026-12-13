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
# library/bash.sysctl.sh
#
# Pure-Bash replacement for ansible.builtin.sysctl.
# Conventions (Phase 2+): pure-bash JSON arg parse (no jq), sudo-aware `run`,
# invocation.args echo, namespaced JSON output.
#
# Params:
#   name         (str, required)  sysctl key, e.g. net.ipv4.ip_forward
#   value        (str)            desired value (required when state=present)
#   state        (present|absent) default present
#   sysctl_set   (true|false)     apply live via `sysctl -w` (default true)
#   sysctl_file  (path)           persistence file (default /etc/sysctl.d/99-ansible.conf)
#   reload       (true|false)     run `sysctl -p <file>` after change (default false)
set -uo pipefail

use_sudo="auto"
run() {
  # Check mode: every run call changes the system, so skip it.
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then return 0; fi
  if [[ "$use_sudo" == "false" ]]; then "$@"
  elif [[ "$use_sudo" == "true" ]]; then sudo "$@"
  elif [[ "$(id -u)" -eq 0 ]]; then "$@"; else sudo "$@"; fi
}

# Canonical positional arg parser (matches all other bash.* modules): name=val ...
name=""
value=""
state="present"
sysctl_set="true"
sysctl_file="/etc/sysctl.d/99-ansible.conf"
reload="false"
ignoreerrors="false"   # accepted, not implemented
for arg in "$@"; do
  case "$arg" in
    name=*)        name="${arg#name=}" ;;
    value=*)       value="${arg#value=}" ;;
    state=*)       state="${arg#state=}" ;;
    sysctl_set=*)  sysctl_set="${arg#sysctl_set=}" ;;
    sysctl_file=*) sysctl_file="${arg#sysctl_file=}" ;;
    reload=*)      reload="${arg#reload=}" ;;
    ignoreerrors=*) ignoreerrors="${arg#ignoreerrors=}" ;;
    use_sudo=*)    use_sudo="${arg#use_sudo=}" ;;
  esac
done

# ---- Validate input (before any host access) ----
_jesc() {
  local m="${1//\\/\\\\}"; m="${m//\"/\\\"}"; m="${m//$'\n'/\\n}"; m="${m//$'\r'/\\r}"; m="${m//$'\t'/\\t}"
  printf '%s' "$m"
}
_fail() {
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"
  printf '{"failed":true,"msg":"%s"}' "$s"; exit 1
}
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }
_unknown=""
for _a in "$@"; do
  case "${_a%%=*}" in
    name|value|state|sysctl_set|sysctl_file|reload|ignoreerrors|use_sudo) ;;
    key) ;; # accepted, not implemented (documented alias of name)
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
[[ -n "$_unknown" ]] && _fail "Unsupported parameter(s): $_unknown"

[[ -z "$name" ]] && _fail "name is required"
_re_key='^[A-Za-z0-9_]+([./-][A-Za-z0-9_-]+)*$'
[[ "$name" =~ $_re_key ]] || _fail "name must be a sysctl key like net.ipv4.ip_forward; got '$name'"
case "$state" in
  present|absent) ;;
  *) _fail "state must be one of: present, absent; got '$state'" ;;
esac
if [[ "$state" == "present" && -z "$value" ]]; then
  _fail "value is required when state=present"
fi
[[ "$value" == *$'\n'* ]] && _fail "value must be a single line without newlines; got a multi-line value"
for _p in sysctl_set reload ignoreerrors; do
  if [[ -n "${!_p}" ]]; then
    _b="$(_norm_bool "${!_p}")"
    [[ "$_b" == INVALID ]] && _fail "$_p must be a boolean (true/false/yes/no); got '${!_p}'"
    printf -v "$_p" '%s' "$_b"
  fi
done
if [[ -n "$sysctl_file" && "$sysctl_file" != /* ]]; then
  _fail "sysctl_file must be an absolute path; got '$sysctl_file'"
fi
[[ "$sysctl_file" == *$'\n'* ]] && _fail "sysctl_file must be a single-line path; got a multi-line value"
case "${use_sudo,,}" in
  auto) use_sudo=auto ;;
  true|yes) use_sudo=true ;;
  false|no) use_sudo=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

# sbin tools are not on non-root PATH on Debian/RHEL; append fallbacks (lowest priority).
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"

changed=false

# current live value (best-effort)
current=""
if command -v sysctl >/dev/null 2>&1; then
  current="$(sysctl -n "$name" 2>/dev/null || true)"
fi

if [[ "$state" == "absent" ]]; then
  if [[ -f "$sysctl_file" ]] && grep -qE "^[[:space:]]*#?[[:space:]]*$name[[:space:]]*=" "$sysctl_file"; then
    run mkdir -p "$(dirname "$sysctl_file")"
    run sed -i -E "/^[[:space:]]*#?[[:space:]]*$name[[:space:]]*=/d" "$sysctl_file"
    changed=true
  fi
else
  run mkdir -p "$(dirname "$sysctl_file")"
  if [[ ! -f "$sysctl_file" ]]; then
    printf '# Managed by bash.sysctl\n' | run tee "$sysctl_file" >/dev/null
    changed=true
  fi
  if ! grep -qxE "[[:space:]]*$name[[:space:]]*=[[:space:]]*$value[[:space:]]*\$" "$sysctl_file"; then
    run sed -i -E "/^[[:space:]]*#?[[:space:]]*$name[[:space:]]*=/d" "$sysctl_file"
    printf '%s = %s\n' "$name" "$value" | run tee -a "$sysctl_file" >/dev/null
    changed=true
  fi
  if [[ "$sysctl_set" == "true" && "$current" != "$value" ]] && [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
    changed=true
  elif [[ "$sysctl_set" == "true" && "$current" != "$value" ]]; then
    if command -v sysctl >/dev/null 2>&1; then
      set +e
      run sysctl -w "$name=$value" >/dev/null 2>&1
      sysctl_rc=$?
      set -e
      # Verify the live value actually took effect; only count as changed if it did.
      live_now="$(sysctl -n "$name" 2>/dev/null || true)"
      if [[ "$sysctl_rc" -eq 0 && "$live_now" == "$value" ]]; then
        changed=true
      else
        printf '{"failed":true,"msg":"Failed to apply sysctl %s=%s live (rc=%s, current=%s)"}' \
          "$name" "$value" "$sysctl_rc" "$live_now"
        exit 1
      fi
    else
      # No sysctl binary on the host — can't apply live; surface instead of
      # silently claiming a change that never happened.
      printf '{"failed":true,"msg":"sysctl binary not found; cannot apply %s=%s live (set sysctl_set=false to persist to file only)"}' \
        "$name" "$value"
      exit 1
    fi
  fi
fi

if [[ "$reload" == "true" ]]; then
  run sysctl -p "$sysctl_file" >/dev/null 2>&1 || true
fi

printf '{"changed":%s,"name":"%s","value":"%s","state":"%s","sysctl_set":"%s","invocation":{"args":{"name":"%s","value":"%s","state":"%s","sysctl_set":"%s","sysctl_file":"%s","reload":"%s"}}}' \
  "$changed" "$name" "$(_jesc "$value")" "$state" "$sysctl_set" \
  "$name" "$(_jesc "$value")" "$state" "$sysctl_set" "$(_jesc "$sysctl_file")" "$reload"
