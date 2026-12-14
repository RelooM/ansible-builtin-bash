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
# ansible-module: bash.lineinfile
# description: Ensure a line is present/absent in a file - pure-Bash replacement
#   for ansible.builtin.lineinfile. Calls sudo -n internally when running as
#   non-root (no Ansible become needed).
# options (see docs/bash.lineinfile.md):
#   path (aliases dest, destfile, name), line (alias value), regexp (alias regex),
#   search_string, state, create, firstmatch, use_sudo
# Matching: `line` is compared as a fixed string (whole line); `regexp` is a
# POSIX ERE evaluated by awk; `search_string` is a fixed substring. No sed.
# Writes: new content is built in a user temp file, then copied into a temp
# file next to the target (same mode/owner) and renamed over it (atomic).
# Output (stdout): single JSON object {changed, failed, msg, ..., invocation.module_args}.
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

PATH_="" LINE="" REGEXP="" SEARCH="" STATE="present" CREATE=false FIRSTMATCH=false USE_SUDO="auto"
HAVE_LINE=false HAVE_RE=false HAVE_SEARCH=false
CHANGED=false FAILED=false MSG="" FOUND="" S=""
NS_OPTS=" attributes backrefs backup encoding group insertafter insertbefore mode owner selevel serole setype seuser unsafe_writes validate "

_jstr() {
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}
_jopt() { if [ "$1" = true ]; then _jstr "$2"; else printf 'null'; fi; }
emit_result() {
  local out="{\"changed\": $CHANGED, \"failed\": $FAILED, \"msg\": $(_jstr "$MSG")"
  [ -z "$FOUND" ] || out+=", \"found\": $FOUND"
  out+=", \"invocation\": {\"module_args\": {\"path\": $(_jstr "$PATH_")"
  out+=", \"line\": $(_jopt "$HAVE_LINE" "$LINE"), \"regexp\": $(_jopt "$HAVE_RE" "$REGEXP")"
  out+=", \"search_string\": $(_jopt "$HAVE_SEARCH" "$SEARCH"), \"state\": $(_jstr "$STATE")"
  out+=", \"create\": $CREATE, \"firstmatch\": $FIRSTMATCH, \"use_sudo\": $(_jstr "$USE_SUDO")}}}"
  printf '%s\n' "$out" >>"$_bm_res"
  [ "$FAILED" = true ] && exit 1
  exit 0
}
_fail() { FAILED=true; CHANGED=false; MSG="$1"; emit_result; }
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# ---- Parse + validate (before any host access) ----
_unknown="" _ns="" _bad_create="" _bad_first=""
for arg in "$@"; do
  case "$arg" in *=*) key="${arg%%=*}"; val="${arg#*=}" ;; *) continue ;; esac
  case "$key" in
    path|dest|destfile|name) PATH_="$val" ;;
    line|value) LINE="$val"; HAVE_LINE=true ;;
    regexp|regex) REGEXP="$val"; HAVE_RE=true ;;
    search_string) SEARCH="$val"; HAVE_SEARCH=true ;;
    state) STATE="$val" ;;
    create) CREATE="$(_norm_bool "$val")"; [ "$CREATE" != INVALID ] || { _bad_create="$val"; CREATE=false; } ;;
    firstmatch) FIRSTMATCH="$(_norm_bool "$val")"; [ "$FIRSTMATCH" != INVALID ] || { _bad_first="$val"; FIRSTMATCH=false; } ;;
    use_sudo) USE_SUDO="$val" ;;
    attr) [ -n "$_ns" ] || _ns=attributes ;;
    *) if [[ "$NS_OPTS" == *" $key "* ]]; then [ -n "$_ns" ] || _ns="$key"
       else _unknown+="${_unknown:+, }$key"; fi ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"
[ -z "$_ns" ] || _fail "$_ns is not supported yet (see docs/COVERAGE.md)"
[ -z "$_bad_create" ] || _fail "create must be a boolean (true/false/yes/no); got '$_bad_create'"
[ -z "$_bad_first" ] || _fail "firstmatch must be a boolean (true/false/yes/no); got '$_bad_first'"

_nl=$'\n'
[ -n "$PATH_" ] || _fail "path is required"
[[ "$PATH_" == /* ]] || _fail "path must be an absolute path; got '$PATH_'"
[[ "$PATH_" != *"$_nl"* ]] || _fail "path must be a single line without newlines"
case "$STATE" in present|absent) ;; *) _fail "state must be one of: present, absent; got '$STATE'" ;; esac
[[ "$LINE" != *"$_nl"* ]] || _fail "line must be a single line without newlines"
[[ "$REGEXP" != *"$_nl"* ]] || _fail "regexp must be a single line without newlines"
[[ "$SEARCH" != *"$_nl"* ]] || _fail "search_string must be a single line without newlines"
if [ "$HAVE_RE" = true ] && [ "$HAVE_SEARCH" = true ]; then
  _fail "parameters are mutually exclusive: regexp|search_string"
fi
if [ "$STATE" = present ] && [ "$HAVE_LINE" = false ]; then
  _fail "line is required with state=present"
fi
if [ "$STATE" = absent ] && [ "$HAVE_LINE$HAVE_RE$HAVE_SEARCH" = falsefalsefalse ]; then
  _fail "one of line, search_string, or regexp is required with state=absent"
fi
case "${USE_SUDO,,}" in
  auto|true|false) USE_SUDO="${USE_SUDO,,}" ;;
  yes) USE_SUDO=true ;;
  no) USE_SUDO=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$USE_SUDO'" ;;
esac

# ---- Sudo: always non-interactive ----
case "$USE_SUDO" in
  true) S="sudo -n" ;;
  auto) if [ "$(id -u)" -ne 0 ]; then
          command -v sudo >/dev/null 2>&1 || _fail "Running as non-root but sudo is unavailable. Install sudo or set use_sudo=false."
          S="sudo -n"
        fi ;;
esac

# Read-only probes run without sudo when the user can see the path.
# sudo test is used only when the parent directory is not searchable by the user.
_visible() { [ -x "$(dirname -- "$1")" ]; }
_exists() { if _visible "$1"; then [ -e "$1" ]; else [ -n "$S" ] && $S test -e "$1" 2>/dev/null; fi; }
_isdir() { if _visible "$1"; then [ -d "$1" ]; else [ -n "$S" ] && $S test -d "$1" 2>/dev/null; fi; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/bash.lineinfile.XXXXXX")" || _fail "cannot create a temp directory"
trap 'rm -rf "$WORK"' EXIT
SRC="$WORK/src" NEW="$WORK/new"

_isdir "$PATH_" && _fail "Path $PATH_ is a directory !"
EXISTS=false; _exists "$PATH_" && EXISTS=true

if [ "$EXISTS" = false ]; then
  if [ "$STATE" = absent ]; then CHANGED=false; MSG="file not present"; emit_result; fi
  [ "$CREATE" = true ] || _fail "Destination $PATH_ does not exist !"
  : > "$SRC"
elif [ -r "$PATH_" ]; then
  cat -- "$PATH_" > "$SRC" || _fail "cannot read $PATH_"
else
  [ -n "$S" ] || _fail "cannot read $PATH_ (permission denied)"
  $S cat -- "$PATH_" > "$SRC" 2>"$WORK/err" || _fail "cannot read $PATH_: $(cat "$WORK/err")"
fi

# ---- Compute new content (awk; values passed via ENVIRON, never as code) ----
# stdout of awk: "<changed 0/1> <found> <kind: r=replaced a=added n=none>"
export LI_LINE="$LINE" LI_RE="$REGEXP" LI_SS="$SEARCH"
export LI_HRE="$HAVE_RE" LI_HSS="$HAVE_SEARCH" LI_FIRST="$FIRSTMATCH" LI_STATE="$STATE" LI_OUT="$NEW"
RES="$(awk '
function strip(s) { sub(/\r$/, "", s); return s }
function hit(s) {
  if (ENVIRON["LI_HRE"] == "true") return (s ~ re)
  if (ENVIRON["LI_HSS"] == "true") return (index(s, ss) > 0)
  return 0
}
BEGIN { re = ENVIRON["LI_RE"]; ss = ENVIRON["LI_SS"]; line = ENVIRON["LI_LINE"]
        out = ENVIRON["LI_OUT"]; absent = (ENVIRON["LI_STATE"] == "absent")
        first = (ENVIRON["LI_FIRST"] == "true"); m = 0; ex = 0; found = 0; ch = 0; printf "" > out }
NR == FNR {                      # pass 1: locate matches
  if (hit($0) && !(first && m)) m = FNR
  if ((strip($0) "") == (line "")) ex = FNR
  next
}
FNR == 1 { if (m) idx = m; else if (ex) idx = -1; else idx = 0 }
{                                # pass 2: write
  if (absent) {
    if (ENVIRON["LI_HRE"] == "true" || ENVIRON["LI_HSS"] == "true") del = hit($0)
    else del = ((strip($0) "") == (line ""))
    if (del) { found++; next }
    print > out; next
  }
  if (FNR == idx && ($0 "") != (line "")) { print line > out; ch = 1; kind = "r"; next }
  print > out
}
END {
  if (absent) { print (found ? 1 : 0), found, "n"; exit }
  if (NR == 0) idx = 0           # empty file: pass 2 never ran
  if (idx == 0) { print line > out; ch = 1; kind = "a" }
  print ch, 0, (kind == "" ? "n" : kind)
}' "$SRC" "$SRC")" || _fail "awk failed to process $PATH_ (invalid regexp?)"
read -r _ch FOUND _kind <<<"$RES"
[ "$STATE" = absent ] || FOUND=""

if [ "$_ch" != 1 ]; then
  CHANGED=false
  MSG=""
  emit_result
fi
CHANGED=true
case "$_kind" in r) MSG="line replaced" ;; a) MSG="line added" ;; *) MSG="$FOUND line(s) removed" ;; esac

[ "${ANSIBLE_CHECK_MODE:-false}" = true ] && emit_result

# ---- Write: temp file in the target directory, same mode/owner, atomic rename ----
REAL="$(readlink -f -- "$PATH_" 2>/dev/null || printf '%s' "$PATH_")"
DIR="$(dirname -- "$REAL")" BASE="$(basename -- "$REAL")"
if [ "$EXISTS" = false ] && ! _isdir "$DIR"; then
  $S mkdir -p -- "$DIR" 2>"$WORK/err" || _fail "Error creating $DIR ($(cat "$WORK/err"))"
fi
T="$($S mktemp "$DIR/.$BASE.XXXXXX" 2>"$WORK/err")" || _fail "cannot create temp file in $DIR: $(cat "$WORK/err")"
_wfail() { $S rm -f -- "$T" 2>/dev/null; _fail "Failed to write $PATH_: $1"; }
if [ "$EXISTS" = true ]; then
  $S cp -p -- "$REAL" "$T" 2>"$WORK/err" || _wfail "$(cat "$WORK/err")"
else
  $S chmod "$(printf '%04o' $((0666 & ~$(umask))))" -- "$T" 2>"$WORK/err" || _wfail "$(cat "$WORK/err")"
fi
$S tee -- "$T" < "$NEW" > /dev/null 2>"$WORK/err" || _wfail "$(cat "$WORK/err")"
$S mv -f -- "$T" "$REAL" 2>"$WORK/err" || _wfail "$(cat "$WORK/err")"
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
