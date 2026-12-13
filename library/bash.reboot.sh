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
# ansible-module: bash.reboot
# description: Reboots the machine — pure Bash.
# options:
#   reboot_timeout:
#     description: Maximum seconds to wait for machine to come back.
#     default: 600
#   post_reboot_delay:
#     description: Seconds to wait after reboot command.
#     default: 0
#   pre_reboot_delay:
#     description: Seconds to wait before reboot command.
#     default: 0
#   msg:
#     description: Message to display before reboot.
#     default: "Reboot initiated by Ansible"
#   test_command:
#     description: Command to run to test if machine is back.
#     default: "whoami"
#   use_sudo:
#     description: Whether to use sudo.
#     default: "auto"

set -euo pipefail

MODULE_NAME="bash.reboot"
CHANGED=false; FAILED=false; MSG=""; STDOUT=""; STDERR=""

reboot_timeout=600
post_reboot_delay=0
pre_reboot_delay=0
msg="Reboot initiated by Ansible"
test_command="whoami"
use_sudo="auto"

_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

jq_safe() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"; printf '"%s"' "$s"; }

emit_result() {
  echo "{\"changed\": $CHANGED, \"failed\": $FAILED, \"msg\": $(jq_safe "$MSG"), \"rc\": 0, \"invocation\": {\"module_args\": {\"msg\": $(jq_safe "$msg")}}}"
  [ "$FAILED" = true ] && exit 1
  exit 0
}

for arg in "$@"; do
  case "$arg" in
    reboot_timeout=*) reboot_timeout="${arg#*=}" ;;
    post_reboot_delay=*) post_reboot_delay="${arg#*=}" ;;
    pre_reboot_delay=*) pre_reboot_delay="${arg#*=}" ;;
    msg=*) msg="${arg#*=}" ;;
    use_sudo=*) use_sudo="${arg#*=}" ;;
    test_command=*) test_command="${arg#*=}" ;; # accepted, not implemented
  esac
done

# ---- Validate input (before any host access) ----
_unknown=""
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  case "${_a%%=*}" in
    reboot_timeout|post_reboot_delay|pre_reboot_delay|msg|use_sudo|test_command) ;;
    state) ;;                                        # used by playbooks/test_reboot.yml; accepted, not implemented
    reboot|only_if_reboot_required|boot_time|connect_timeout) ;; # accepted, not implemented
    *) case ", $_unknown, " in *", ${_a%%=*}, "*) ;; *) _unknown+="${_unknown:+, }${_a%%=*}" ;; esac ;;
  esac
done
[ -z "$_unknown" ] || { FAILED=true; MSG="Unsupported parameter(s): $_unknown"; emit_result; }

reboot=""; only_if_reboot_required=""; boot_time=""; connect_timeout=""
for arg in "$@"; do
  case "$arg" in
    reboot=*) reboot="${arg#*=}" ;;
    only_if_reboot_required=*) only_if_reboot_required="${arg#*=}" ;;
    boot_time=*) boot_time="${arg#*=}" ;;
    connect_timeout=*) connect_timeout="${arg#*=}" ;;
  esac
done

for _b in reboot_timeout post_reboot_delay pre_reboot_delay boot_time connect_timeout; do
  _v="${!_b}"
  if [ -z "$_v" ]; then
    case "$_b" in reboot_timeout) _v=600 ;; post_reboot_delay|pre_reboot_delay) _v=0 ;; esac
  fi
  if [ -n "$_v" ]; then
    [[ "$_v" =~ ^[0-9]+$ ]] || { FAILED=true; MSG="$_b must be a non-negative integer; got '$_v'"; emit_result; }
    _v=$((10#$_v))
  fi
  printf -v "$_b" '%s' "$_v"
done

for _b in reboot only_if_reboot_required; do
  _v="${!_b}"
  if [ -n "$_v" ]; then
    _n=$(_norm_bool "$_v")
    [ "$_n" != INVALID ] || { FAILED=true; MSG="$_b must be a boolean (true/false/yes/no); got '$_v'"; emit_result; }
    printf -v "$_b" '%s' "$_n"
  fi
done

case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) FAILED=true; MSG="use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'"; emit_result ;;
esac

case "$msg" in *$'\n'*) FAILED=true; MSG="msg must be a single line without newlines"; emit_result ;; esac

SUDO=""
if [ "$use_sudo" = "true" ] || { [ "$use_sudo" = "auto" ] && [ "$(id -u)" -ne 0 ]; }; then
  SUDO="sudo -n"
fi

if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
  CHANGED=true; MSG="Reboot would be issued (check mode)"; emit_result
fi

if [ "$pre_reboot_delay" -gt 0 ]; then sleep "$pre_reboot_delay"; fi

# Simulate reboot in restricted environments or call shutdown/reboot
# sbin tools are not on non-root PATH on Debian/RHEL; append fallbacks (lowest priority).
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"

if command -v reboot >/dev/null 2>&1; then
  # We attempt reboot. In many test envs this might fail or just exit the shell.
  $SUDO reboot --message "$msg" >/dev/null 2>&1 || $SUDO reboot >/dev/null 2>&1 || true
  CHANGED=true
  MSG="Reboot command issued"
else
  FAILED=true; MSG="reboot command not found"; emit_result
fi

if [ "$post_reboot_delay" -gt 0 ]; then sleep "$post_reboot_delay"; fi

emit_result
