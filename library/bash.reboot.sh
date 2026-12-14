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
# description: Schedules a reboot with shutdown -r (does not wait for the host) — pure Bash.
# brother: ansible.builtin.reboot (action plugin; wait/verify options are controller-side)
# options:
#   pre_reboot_delay:
#     description: Seconds before the reboot (rounded up to whole minutes, shutdown limitation).
#     default: 0
#   msg:
#     description: Message sent to logged-in users.
#     default: "Reboot initiated by Ansible"
#   use_sudo:
#     description: Whether to use sudo -n (auto = only when not root).
#     default: "auto"
# Not supported yet (fail with a message): reboot_timeout, connect_timeout,
# post_reboot_delay, test_command, boot_time_command, reboot_command, search_paths.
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

set -euo pipefail

MODULE_NAME="bash.reboot"
CHANGED=false; FAILED=false; MSG=""; RC=0

pre_reboot_delay=0
msg="Reboot initiated by Ansible"
use_sudo="auto"

jq_safe() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }; printf '"%s"' "$s"; }

emit_result() {
  echo "{\"changed\": $CHANGED, \"failed\": $FAILED, \"msg\": $(jq_safe "$MSG"), \"rc\": $RC, \"invocation\": {\"module_args\": {\"pre_reboot_delay\": \"$pre_reboot_delay\", \"msg\": $(jq_safe "$msg"), \"use_sudo\": $(jq_safe "$use_sudo")}}}" >>"$_bm_res"
  [ "$FAILED" = true ] && exit 1
  exit 0
}

# ---- Parse and validate input (before any host access) ----
_unknown=""
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  case "${_a%%=*}" in
    pre_reboot_delay) pre_reboot_delay="${_a#*=}" ;;
    msg) msg="${_a#*=}" ;;
    use_sudo) use_sudo="${_a#*=}" ;;
    # Controller-side in ansible.builtin.reboot (or not implemented): cannot work in a remote module.
    reboot_timeout|connect_timeout|post_reboot_delay|test_command|boot_time_command|reboot_command|search_paths)
      FAILED=true; MSG="${_a%%=*} is not supported yet (see docs/COVERAGE.md)"; emit_result ;;
    *) case ", $_unknown, " in *", ${_a%%=*}, "*) ;; *) _unknown+="${_unknown:+, }${_a%%=*}" ;; esac ;;
  esac
done
[ -z "$_unknown" ] || { FAILED=true; MSG="Unsupported parameter(s): $_unknown"; emit_result; }

[[ "$pre_reboot_delay" =~ ^[0-9]+$ ]] || { FAILED=true; MSG="pre_reboot_delay must be a non-negative integer; got '$pre_reboot_delay'"; emit_result; }
pre_reboot_delay=$((10#$pre_reboot_delay))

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

# sbin tools are not on non-root PATH on Debian/RHEL; append fallbacks (lowest priority).
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
command -v shutdown >/dev/null 2>&1 || { FAILED=true; MSG="shutdown command not found"; emit_result; }

delay_min=$(( (pre_reboot_delay + 59) / 60 ))

if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
  CHANGED=true; MSG="Reboot would be issued (check mode)"; emit_result
fi

# shutdown only schedules the reboot and returns, so the JSON below is emitted
# before the host goes down. A failing shutdown (e.g. sudo denied) is an error.
_err=""
if _err=$($SUDO shutdown -r -- "+$delay_min" "$msg" 2>&1 >/dev/null); then
  CHANGED=true
  MSG="Reboot scheduled with shutdown -r +$delay_min (the module does not wait; use wait_for_connection)"
else
  RC=$?
  FAILED=true
  MSG="shutdown -r +$delay_min failed (rc=$RC): ${_err:-no output}"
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
