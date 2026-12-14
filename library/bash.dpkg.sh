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
# ansible-module: bash.dpkg
# description: Sets dpkg package selections (hold/unhold, ...) — pure Bash.
#   Callable as `bash.dpkg:` in Ansible playbooks. Mirrors ansible.builtin.dpkg_selections.
#   Calls sudo -n internally when running as non-root. Reading the current
#   selection (dpkg --get-selections) runs without sudo; only
#   `dpkg --set-selections` is escalated. Installing .deb files is NOT part of
#   this module: use bash.apt with `deb:`.
# options:
#   name:
#     description: Name of the package.
#     required: true
#     type: str
#   selection:
#     description: The selection state to set the package to.
#     required: true
#     choices: ["install", "hold", "deinstall", "purge"]
#     type: str
#   use_sudo:
#     description: Whether to sudo the operations. 'auto' (default) sudo if not root.
#     required: false
#     default: "auto"
#     choices: ["auto", true, false]
#     type: str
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

# ---- Constants ----
MODULE_NAME="bash.dpkg"
CHANGED=false
FAILED=false
MSG=""
RC=0
STDOUT=""
STDERR=""
BEFORE=""

# ---- Defaults ----
name=""
selection=""
use_sudo="auto"
SUDO_PREFIX=""
declare -A SUPPLIED=()

# ---- Helper: JSON-safe string quoting (Bash-native, no jq dependency) ----
jq_safe() {
  local s="$1" LC_ALL=C
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}

# ---- Helper: emit JSON result and exit ----
emit_result() {
  local out k
  out="{\"changed\": $CHANGED, \"failed\": $FAILED, \"msg\": $(jq_safe "$MSG"), \"rc\": $RC"
  [ -n "$BEFORE" ] && out+=", \"selection_before\": $(jq_safe "$BEFORE")"
  [ -n "$STDOUT" ] && out+=", \"stdout\": $(jq_safe "$STDOUT")"
  [ -n "$STDERR" ] && out+=", \"stderr\": $(jq_safe "$STDERR")"
  out+=", \"invocation\": {\"module_args\": {"
  local first=true
  for k in name selection use_sudo; do
    [ -n "${SUPPLIED[$k]:-}" ] || continue
    $first || out+=", "
    first=false
    out+="\"$k\": $(jq_safe "${!k}")"
  done
  out+="}}}"
  echo "$out" >>"$_bm_res"
  [ "$FAILED" = true ] && exit 1
  exit 0
}

fail() {
  FAILED=true
  MSG="$1"
  [ "$RC" -eq 0 ] && RC=1
  emit_result
}

# ---- Parse arguments ----
_unknown=()
for _arg in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  _k="${_arg%%=*}"
  case "$_k" in
    name|selection|use_sudo) SUPPLIED[$_k]=1; printf -v "$_k" '%s' "${_arg#*=}" ;;
    _ansible_*) ;;
    *) _unknown+=("$_k") ;;
  esac
done

# ---- Validate input (before any host access) ----
if [ ${#_unknown[@]} -gt 0 ]; then
  _u="${_unknown[*]}"
  fail "Unsupported parameter(s): ${_u// /, }"
fi

case "${use_sudo,,}" in
  auto) use_sudo=auto ;;
  true|yes) use_sudo=true ;;
  false|no) use_sudo=false ;;
  *) fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

[ -n "$name" ] || fail "name is required"
[ -n "$selection" ] || fail "selection is required"
if [[ "$name" =~ [[:space:]] ]]; then
  fail "name must be a package name without whitespace; got '$name'"
fi
case "$selection" in
  install|hold|deinstall|purge) ;;
  *) fail "selection must be one of: install, hold, deinstall, purge; got '$selection'" ;;
esac

# ---- Current selection (read-only, no sudo) ----
BEFORE="$(LC_ALL=C dpkg --get-selections "$name" 2>/dev/null | awk 'NR==1 {print $2}' || true)"
[ -n "$BEFORE" ] || fail "Package '$name' is not known to dpkg (dpkg --get-selections returned nothing)"

if [ "$BEFORE" = "$selection" ]; then
  MSG="Package $name already has selection '$selection'"
  emit_result
fi

CHANGED=true
if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
  MSG="check mode: would set selection of $name from '$BEFORE' to '$selection'"
  emit_result
fi

# ---- Set selection (needs root) ----
if [ "$use_sudo" = true ] || { [ "$use_sudo" = auto ] && [ "$(id -u)" -ne 0 ]; }; then
  command -v sudo >/dev/null 2>&1 || { CHANGED=false; fail "sudo is required (use_sudo=$use_sudo, not root) but is not installed. Run as root or set use_sudo=false."; }
  SUDO_PREFIX="sudo -n"
fi

_errf="$(mktemp)"
# shellcheck disable=SC2086
$SUDO_PREFIX dpkg --set-selections <<< "$name $selection" >/dev/null 2>"$_errf" || RC=$?
STDERR="$(cat "$_errf")"
rm -f "$_errf"
if [ "$RC" -ne 0 ]; then
  CHANGED=false
  fail "Failed to set selection for $name to $selection (exit code $RC): $STDERR"
fi
MSG="Selection of $name changed from '$BEFORE' to '$selection'"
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
