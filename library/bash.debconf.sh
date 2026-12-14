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
# ansible-module: bash.debconf
# description: Pre-seeds the debconf database — pure Bash replacement for ansible.builtin.debconf.
# options:
#   name:     {required: true, aliases: [pkg], description: "Package the question belongs to"}
#   question: {aliases: [selection, setting], description: "Full question name, e.g. locales/default_environment_locale. Omitted: only report the package's current values"}
#   vtype:    {choices: [boolean, error, multiselect, note, password, seen, select, string, text, title], description: "Required with question (no default)"}
#   value:    {aliases: [answer], description: "Required with question. Single line"}
#   unseen:   {type: bool, default: false, description: "debconf-set-selections -u"}
#   use_sudo: {default: auto}
# Secrets: for vtype=password the value is shown as ******** everywhere in the output.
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
MODULE_NAME="bash.debconf"
CHANGED=false
FAILED=false
MSG=""
STDOUT=""
STDERR=""
RC=0
CURRENT_JSON=""

# ---- Defaults ----
name=""
question=""
value=""
have_value=false
vtype=""
unseen=false
use_sudo="auto"
SUDO_PREFIX=""

# ---- Helper: JSON-safe string quoting ----
jq_safe() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}

# Hide the secret value (vtype=password) in anything we print.
mask() {
  local s="$1"
  if [ "$vtype" = password ] && [ -n "$value" ]; then s="${s//"$value"/********}"; fi
  printf '%s' "$s"
}

# ---- Helper: emit JSON result and exit ----
emit_result() {
  local out shown_value="$value"
  [ "$vtype" = password ] && [ -n "$value" ] && shown_value="********"
  out="{"
  out+="\"changed\": $CHANGED,"
  out+="\"failed\": $FAILED,"
  out+="\"msg\": $(jq_safe "$(mask "$MSG")")"
  out+=", \"rc\": $RC"
  [ -n "$CURRENT_JSON" ] && out+=", \"current\": $CURRENT_JSON"
  [ -n "$STDOUT" ] && out+=", \"stdout\": $(jq_safe "$(mask "$STDOUT")")"
  [ -n "$STDERR" ] && out+=", \"stderr\": $(jq_safe "$(mask "$STDERR")")"
  out+=", \"invocation\": {\"module_args\": {"
  out+="\"name\": $(jq_safe "$name"), "
  [ -n "$question" ] && out+="\"question\": $(jq_safe "$question"), \"value\": $(jq_safe "$shown_value"), \"vtype\": $(jq_safe "$vtype"), "
  out+="\"unseen\": $unseen, "
  out+="\"use_sudo\": $(jq_safe "$use_sudo")"
  out+="}}}"

  echo "$out" >>"$_bm_res"
  [ "$FAILED" = true ] && exit 1 || exit 0
}

command_exists() { command -v "$1" >/dev/null 2>&1; }

# Always sudo -n.
detect_sudo() {
  if [ "$use_sudo" = true ] || { [ "$use_sudo" = auto ] && [ "$(id -u)" -ne 0 ]; }; then
    if command_exists sudo; then SUDO_PREFIX="sudo -n"
    else FAILED=true; MSG="sudo is required (use_sudo=$use_sudo) but not found"; emit_result; fi
  fi
}

# run_cmd <cmd...>: runs with sudo, stdin passed through; sets STDOUT/STDERR/RC.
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
  local tmp_err
  tmp_err=$(mktemp)
  STDOUT=$("${cmd[@]}" 2>"$tmp_err")
  RC=$?
  STDERR=$(cat "$tmp_err")
  rm -f "$tmp_err"
  set -e
  return $RC
}

_bad() { FAILED=true; MSG="$1"; emit_result; }
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# ---- Parse and validate input (before any host access) ----
_unknown=""
for _a in "$@"; do
  case "$_a" in
    *=*) ;;
    *) _unknown+="${_unknown:+, }$_a"; continue ;;
  esac
  _v="${_a#*=}"
  case "${_a%%=*}" in
    name|pkg) name="$_v" ;;
    question|selection|setting) question="$_v" ;;
    value|answer) value="$_v"; have_value=true ;;
    vtype) vtype="$_v" ;;
    unseen)
      _n="$(_norm_bool "$_v")"
      [ "$_n" = INVALID ] && _bad "unseen must be a boolean (true/false/yes/no); got '$_v'"
      unseen="$_n" ;;
    use_sudo) use_sudo="$_v" ;;
    _ansible_*) ;;
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
[ -n "$_unknown" ] && _bad "Unsupported parameter(s): $_unknown"

[ -z "$name" ] && _bad "name is required"
if [[ "$name" =~ [[:space:]] ]]; then
  _bad "name must be a package name without whitespace; got '$name'"
fi
if [ -n "$question" ]; then
  if [[ "$question" =~ [[:space:]] ]]; then
    _bad "question must be a debconf question name without whitespace; got '$question'"
  fi
  # Same rule as ansible.builtin.debconf (no vtype default).
  if [ -z "$vtype" ] || [ "$have_value" != true ]; then
    _bad "when supplying a question you must supply a valid vtype and value"
  fi
else
  # No question: only report current values; a lone vtype/value would be silently ignored.
  if [ -n "$vtype" ] || [ "$have_value" = true ]; then _bad "vtype and value require question"; fi
fi
case "$vtype" in
  ""|boolean|error|multiselect|note|password|seen|select|string|text|title) ;;
  *) _bad "vtype must be one of: boolean, error, multiselect, note, password, seen, select, string, text, title; got '$vtype'" ;;
esac
case "$value" in *$'\n'*|*$'\r'*) _bad "value must be a single line (debconf-set-selections is line based)" ;; esac
if [ "$vtype" = boolean ]; then
  _n="$(_norm_bool "$value")"
  [ "$_n" = INVALID ] && _bad "value must be a boolean (true/false/yes/no) when vtype=boolean; got '$value'"
  value="$_n"
fi
case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) _bad "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

detect_sudo

# 1. Current values of the package via debconf-show (read-only, no sudo).
#    Lines look like "* pkg/question: value" (seen) or "  pkg/question: value".
#    Keys are compared exactly (no substring match).
declare -A cur=()
cur_order=()
set +e
show_out="$(debconf-show "$name" 2>/dev/null)"
set -e
while IFS= read -r line; do
  [[ "$line" == *": "* || "$line" == *: ]] || continue
  key="${line%%:*}"; key="${key#\* }"; key="${key#"${key%%[![:space:]]*}"}"
  val="${line#*: }"; [ "$line" = "$key:" ] && val=""
  cur["$key"]="$val"; cur_order+=("$key")
done <<< "$show_out"

if [ -z "$question" ]; then
  CURRENT_JSON="{"
  _first=true
  for k in ${cur_order[@]+"${cur_order[@]}"}; do
    $_first || CURRENT_JSON+=", "; _first=false
    CURRENT_JSON+="$(jq_safe "$k"): $(jq_safe "${cur[$k]}")"
  done
  CURRENT_JSON+="}"
  MSG="Current debconf values of $name"
  emit_result
fi

exists=false; curr_val=""
if [ -n "${cur[$question]+x}" ]; then exists=true; curr_val="${cur[$question]}"; fi

# debconf-show hides passwords; read the real one (needs root) to compare.
if [ "$vtype" = password ] && [ "$exists" = true ]; then
  set +e
  pw_out="$(printf 'GET %s\n' "$question" | $SUDO_PREFIX debconf-communicate "$name" 2>/dev/null)"
  pw_rc=$?
  set -e
  if [ "$pw_rc" -eq 0 ] && [[ "$pw_out" == "0 "* || "$pw_out" == "0" ]]; then curr_val="${pw_out#0}"; curr_val="${curr_val# }"; else exists=false; fi
fi
[ "$vtype" = boolean ] && curr_val="${curr_val,,}"

# 2. Check if change needed
if [ "$exists" = true ] && [ "$curr_val" = "$value" ]; then
  MSG="Value already set for $name/$question"
  [ "$vtype" != password ] && MSG="Value already set to '$value'"
  emit_result
fi

# 3. Set value
# Format for debconf-set-selections: <package> <question> <vtype> <value>
cmd=("debconf-set-selections")
[ "$unseen" = true ] && cmd+=("-u")

if ! run_cmd "${cmd[@]}" <<< "$(printf '%s %s %s %s' "$name" "$question" "$vtype" "$value")"; then
  FAILED=true
  MSG="Failed to set debconf selection: $STDERR"
  emit_result
fi

CHANGED=true
MSG="Successfully set debconf selection $question to $value"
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
