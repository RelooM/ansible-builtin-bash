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
# ansible-module: bash.hostname
# description: Sets the system hostname (persistent + live) — pure Bash replacement for
#   ansible.builtin.hostname. Implements the systemd strategy (hostnamectl); when
#   hostnamectl is not installed it falls back to `hostname` + /etc/hostname.
# options:
#   name:     {required: true, type: str, description: "Hostname (RFC 1123)"}
#   use:      {type: str, description: "Strategy; only systemd is implemented, other brother values are not supported yet (see docs/COVERAGE.md)"}
#   use_sudo: {type: str, default: auto, description: "auto (sudo -n when not root), true, false"}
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

CHANGED=false; FAILED=false; MSG=""
name=""; use=""; use_sudo="auto"; current=""

_jesc() {
  local m="${1//\\/\\\\}"; m="${m//\"/\\\"}"; m="${m//$'\n'/\\n}"; m="${m//$'\r'/\\r}"; m="${m//$'\t'/\\t}"; [[ "$m" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; m="${m//$_c/\\u00$_x}"; done; }
  printf '%s' "$m"
}

emit_result() {
  local use_json=""
  [ -n "$use" ] && use_json=", \"use\": \"$(_jesc "$use")\""
  echo "{\"changed\": $CHANGED, \"failed\": $FAILED, \"msg\": \"$(_jesc "$MSG")\", \"name\": \"$(_jesc "$name")\", \"previous\": \"$(_jesc "$current")\", \"invocation\": {\"module_args\": {\"name\": \"$(_jesc "$name")\"$use_json, \"use_sudo\": \"$(_jesc "$use_sudo")\"}}}" >>"$_bm_res"
  [ "$FAILED" = true ] && exit 1
  exit 0
}
_fail() { FAILED=true; MSG="$1"; emit_result; }

# ---- Parse and validate input (before any host access) ----
_unknown=""
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  case "$_a" in
    *=*) ;;
    *) _unknown+="${_unknown:+, }$_a"; continue ;;
  esac
  case "${_a%%=*}" in
    name) name="${_a#*=}" ;;
    use) use="${_a#*=}" ;;
    use_sudo) use_sudo="${_a#*=}" ;;
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"

[ -n "$name" ] || _fail "name is required"
_hre='^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$'
if [ "${#name}" -gt 253 ] || ! [[ "$name" =~ $_hre ]]; then
  _fail "name must be a valid RFC 1123 hostname (letters, digits, hyphens; labels up to 63 chars; up to 253 total); got '$name'"
fi
case "$use" in
  ""|systemd) ;;
  alpine|debian|freebsd|generic|macos|macosx|darwin|openbsd|openrc|redhat|sles|solaris)
    _fail "use=$use is not supported yet (see docs/COVERAGE.md)" ;;
  *) _fail "use must be one of: systemd, alpine, debian, freebsd, generic, macos, macosx, darwin, openbsd, openrc, redhat, sles, solaris (only systemd is implemented); got '$use'" ;;
esac
case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

SUDO=""
if [ "$use_sudo" = true ] || { [ "$use_sudo" = auto ] && [ "$(id -u)" -ne 0 ]; }; then SUDO="sudo -n"; fi

# Runs a privileged command; sets RUN_ERR on failure. Skipped in check mode.
run() {
  [ "${ANSIBLE_CHECK_MODE:-false}" = true ] && return 0
  RUN_ERR="$($SUDO "$@" 2>&1 >/dev/null)" || return 1
}

# ---- Current hostname (read-only, no sudo) ----
if command -v hostnamectl >/dev/null 2>&1; then
  current="$(hostnamectl --static 2>/dev/null)"
fi
[ -z "$current" ] && current="$(hostname 2>/dev/null)"
[ -z "$current" ] && current="$(cat /etc/hostname 2>/dev/null)"

if [ "$current" = "$name" ]; then
  MSG="Hostname already set to $name"; emit_result
fi

if command -v hostnamectl >/dev/null 2>&1; then
  # hostnamectl sets the live and the persistent (/etc/hostname) name itself.
  run hostnamectl set-hostname "$name" || _fail "hostnamectl set-hostname failed: ${RUN_ERR:-no output}"
else
  run hostname "$name" || _fail "hostname $name failed: ${RUN_ERR:-no output}"
  if [ "${ANSIBLE_CHECK_MODE:-false}" != true ]; then
    RUN_ERR="$(printf '%s\n' "$name" | $SUDO tee /etc/hostname 2>&1 >/dev/null)" || _fail "cannot write /etc/hostname: ${RUN_ERR:-no output}"
  fi
fi
CHANGED=true
MSG="Hostname changed from '$current' to '$name'"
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
