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
# ansible-module: bash.sysctl
# description: Pure-Bash replacement for ansible.posix.sysctl. Manages one
#   key in a sysctl file and optionally the live kernel value. Calls sudo -n
#   internally when running as non-root (no Ansible become needed).
# options (see docs/bash.sysctl.md):
#   name (alias key), value (alias val), state, sysctl_file (/etc/sysctl.conf),
#   sysctl_set (false), reload (true), ignoreerrors (false), use_sudo
# The file is edited with awk (key compared as a string, never as a regex) into
# a temp file next to the target (same mode/owner), then renamed over it.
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

name="" value="" state="present" sysctl_file="/etc/sysctl.conf"
sysctl_set=false reload=true ignoreerrors=false use_sudo="auto"
have_value=false S=""

_jstr() {
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}
_emit() {  # _emit <changed> <failed> <msg>
  local v=null; [ "$have_value" = true ] && v="$(_jstr "$value")"
  printf '{"changed": %s, "failed": %s, "msg": %s, "invocation": {"module_args": {"name": %s, "value": %s, "state": %s, "sysctl_file": %s, "sysctl_set": %s, "reload": %s, "ignoreerrors": %s, "use_sudo": %s}}}\n' \
    "$1" "$2" "$(_jstr "$3")" "$(_jstr "$name")" "$v" "$(_jstr "$state")" "$(_jstr "$sysctl_file")" \
    "$sysctl_set" "$reload" "$ignoreerrors" "$(_jstr "$use_sudo")" >>"$_bm_res"
  [ "$2" = true ] && exit 1
  exit 0
}
_fail() { _emit false true "$1"; }
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# ---- Parse + validate (before any host access) ----
_unknown="" _badbool=""
for arg in "$@"; do
  case "$arg" in *=*) k="${arg%%=*}"; v="${arg#*=}" ;; *) continue ;; esac
  case "$k" in
    name|key) name="$v" ;;
    value|val) value="$v"; have_value=true ;;
    state) state="$v" ;;
    sysctl_file) sysctl_file="$v" ;;
    sysctl_set|reload|ignoreerrors)
      b="$(_norm_bool "$v")"
      if [ "$b" = INVALID ]; then [ -n "$_badbool" ] || _badbool="$k must be a boolean (true/false/yes/no); got '$v'"
      else printf -v "$k" '%s' "$b"; fi ;;
    use_sudo) use_sudo="$v" ;;
    *) _unknown+="${_unknown:+, }$k" ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"
[ -z "$_badbool" ] || _fail "$_badbool"

# Whitespace is stripped like the brother; slash-style names (net/ipv4/ip_forward)
# are normalised to dots. Mixed names (net/ipv4/conf/eth0.100/...) are kept as given.
name="${name#"${name%%[![:space:]]*}"}"; name="${name%"${name##*[![:space:]]}"}"
[ -n "$name" ] || _fail "name is required"
[[ "$name" == *.* ]] || name="${name//\//.}"
_re_key='^[A-Za-z0-9_]+([./-][A-Za-z0-9_-]+)*$'
[[ "$name" =~ $_re_key ]] || _fail "name must be a sysctl key like net.ipv4.ip_forward; got '$name'"
case "$state" in present|absent) ;; *) _fail "state must be one of: present, absent; got '$state'" ;; esac
[[ "$value" != *$'\n'* ]] || _fail "value must be a single line without newlines; got a multi-line value"
# Brother value parsing: booleans become 1/0, other values are stripped and
# compared token by token (so "32768 60999" equals "32768<TAB>60999").
case "${value,,}" in y|yes|on|true|t) value=1 ;; n|no|off|false|f) value=0 ;; esac
value="$(printf '%s' "$value" | awk '{$1=$1; printf "%s", $0}')"
if [ "$state" = present ] && [ -z "$value" ]; then _fail "value is required when state=present"; fi
[[ "$sysctl_file" == /* ]] || _fail "sysctl_file must be an absolute path; got '$sysctl_file'"
[[ "$sysctl_file" != *$'\n'* ]] || _fail "sysctl_file must be a single-line path; got a multi-line value"
case "${use_sudo,,}" in
  auto) use_sudo=auto ;; true|yes) use_sudo=true ;; false|no) use_sudo=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac
case "$use_sudo" in
  true) S="sudo -n" ;;
  auto) [ "$(id -u)" -eq 0 ] || S="sudo -n" ;;
esac

# sbin tools are not on non-root PATH on Debian/RHEL; append fallbacks (lowest priority).
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
_norm() { printf '%s' "$1" | awk '{$1=$1; printf "%s", $0}'; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/bash.sysctl.XXXXXX")" || _fail "cannot create a temp directory"
trap 'rm -rf "$WORK"' EXIT

# ---- Read file (as user when readable) ----
exists=false
if [ -e "$sysctl_file" ]; then
  exists=true
  if [ -r "$sysctl_file" ]; then cat -- "$sysctl_file" > "$WORK/src" || _fail "cannot read $sysctl_file"
  else $S cat -- "$sysctl_file" > "$WORK/src" 2>"$WORK/err" || _fail "cannot read $sysctl_file: $(cat "$WORK/err")"; fi
else
  : > "$WORK/src"
fi

# ---- New file content: replace the first `name = ...` line in place, drop
# later duplicates of the key, append if missing; other lines kept verbatim.
# awk prints "<file value or empty> <found 0/1>" on its last stdout line.
export SC_NAME="$name" SC_VALUE="$value" SC_ABSENT="$([ "$state" = absent ] && echo 1 || echo 0)" SC_OUT="$WORK/new"
awk '
function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
BEGIN { n = ENVIRON["SC_NAME"]; out = ENVIRON["SC_OUT"]; found = 0; fv = ""; printf "" > out }
{
  t = trim($0)
  if (t != "" && t !~ /^[#;]/ && index(t, "=") > 0) {
    k = trim(substr(t, 1, index(t, "=") - 1))
    if (index(k, ".") == 0) gsub(/\//, ".", k)
    if (k == n) {
      if (!found) { found = 1; fv = trim(substr(t, index(t, "=") + 1))
                    if (!ENVIRON["SC_ABSENT"]) print n "=" ENVIRON["SC_VALUE"] > out }
      next
    }
  }
  print > out
}
END {
  if (!found && !ENVIRON["SC_ABSENT"]) print n "=" ENVIRON["SC_VALUE"] > out
  gsub(/[ \t]+/, " ", fv); print found, fv
}' "$WORK/src" > "$WORK/res" || _fail "awk failed to process $sysctl_file"
read -r found file_value < "$WORK/res"

changed=false write_file=false set_proc=false
if [ "$state" = present ]; then
  if [ "$found" != 1 ] || [ "$file_value" != "$value" ]; then write_file=true; changed=true; fi
  if [ "$sysctl_set" = true ] || [ "$reload" = true ]; then
    if live="$(sysctl -n "$name" 2>/dev/null)"; then live="$(_norm "$live")"; else live="__unset__"; fi
    if [ "$live" != "$value" ]; then
      changed=true
      [ "$sysctl_set" = true ] && [ "$live" != "__unset__" ] && set_proc=true
    fi
  fi
else
  [ "$found" = 1 ] && { write_file=true; changed=true; }
fi

[ "${ANSIBLE_CHECK_MODE:-false}" = true ] && _emit "$changed" false ""

if [ "$set_proc" = true ]; then
  $S sysctl -w "$name=$value" > "$WORK/out" 2>&1 || _fail "setting $name failed: $(cat "$WORK/out")"
fi

if [ "$write_file" = true ]; then
  real="$(readlink -f -- "$sysctl_file" 2>/dev/null || printf '%s' "$sysctl_file")"
  dir="$(dirname -- "$real")" base="$(basename -- "$real")"
  t="$($S mktemp "$dir/.$base.XXXXXX" 2>"$WORK/err")" || _fail "cannot create temp file in $dir: $(cat "$WORK/err")"
  _wfail() { $S rm -f -- "$t" 2>/dev/null; _fail "Failed to write $sysctl_file: $1"; }
  if [ "$exists" = true ]; then
    $S cp -p -- "$real" "$t" 2>"$WORK/err" || _wfail "$(cat "$WORK/err")"
  else
    $S chmod 0644 -- "$t" 2>"$WORK/err" || _wfail "$(cat "$WORK/err")"
  fi
  $S tee -- "$t" < "$WORK/new" > /dev/null 2>"$WORK/err" || _wfail "$(cat "$WORK/err")"
  $S mv -f -- "$t" "$real" 2>"$WORK/err" || _wfail "$(cat "$WORK/err")"
fi

if [ "$changed" = true ] && [ "$reload" = true ]; then
  if [ "$ignoreerrors" = true ]; then
    $S sysctl -e -p "$sysctl_file" > "$WORK/out" 2>"$WORK/err"; rc=$?
  else
    $S sysctl -p "$sysctl_file" > "$WORK/out" 2>"$WORK/err"; rc=$?
  fi
  if [ "$rc" -ne 0 ] || grep -qE '^sysctl: setting key "[^"]*": (Invalid argument|Read-only file system)$' "$WORK/err"; then
    _fail "Failed to reload sysctl: $(cat "$WORK/out" "$WORK/err")"
  fi
fi

_emit "$changed" false ""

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
