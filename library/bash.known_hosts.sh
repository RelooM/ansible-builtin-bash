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
# ansible-module: bash.known_hosts
# description: Pure-Bash replacement for ansible.builtin.known_hosts. Adds,
#   replaces or removes host keys in an SSH known_hosts file. Host lookup uses
#   `ssh-keygen -F` (exact host match incl. comma lists, [host]:port and hashed
#   entries), like the brother module. Writes go to a temp file next to the
#   target (same mode/owner) that is renamed over it; sudo -n when needed.
# options (see docs/bash.known_hosts.md): name (alias host), key, path, hash_host, state, use_sudo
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

name="" key="" state="present" path_file="~/.ssh/known_hosts" hash_host=false use_sudo="auto"
have_key=false S=""

_jstr() {
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}
_emit() {  # _emit <changed> <failed> <msg>
  local k=null; [ "$have_key" = true ] && k="$(_jstr "$key")"
  printf '{"changed": %s, "failed": %s, "msg": %s, "name": %s, "path": %s, "state": %s, "invocation": {"module_args": {"name": %s, "key": %s, "path": %s, "hash_host": %s, "state": %s, "use_sudo": %s}}}\n' \
    "$1" "$2" "$(_jstr "$3")" "$(_jstr "$name")" "$(_jstr "$path_file")" "$(_jstr "$state")" \
    "$(_jstr "$name")" "$k" "$(_jstr "$path_file")" "$hash_host" "$(_jstr "$state")" "$(_jstr "$use_sudo")" >>"$_bm_res"
  [ "$2" = true ] && exit 1
  exit 0
}
_fail() { _emit false true "$1"; }
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# ---- Parse + validate (before any host access) ----
_unknown="" _hh=""
for arg in "$@"; do
  case "$arg" in *=*) k="${arg%%=*}"; v="${arg#*=}" ;; *) continue ;; esac
  case "$k" in
    name|host) name="$v" ;;
    key) key="$v"; have_key=true ;;
    path) path_file="$v" ;;
    hash_host) _hh="$v" ;;
    state) state="$v" ;;
    use_sudo) use_sudo="$v" ;;
    *) _unknown+="${_unknown:+, }$k" ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"
if [ -n "$_hh" ]; then
  hash_host="$(_norm_bool "$_hh")"
  [ "$hash_host" != INVALID ] || { hash_host=false; _fail "hash_host must be a boolean (true/false/yes/no); got '$_hh'"; }
fi
[ -n "$name" ] || _fail "name is required"
name="${name,,}"   # the brother lower-cases the host name
[[ ! "$name" =~ [[:space:]] ]] || _fail "name must be a host name without whitespace; got '$name'"
case "$state" in present|absent) ;; *) _fail "state must be one of: present, absent; got '$state'" ;; esac
case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;; yes) use_sudo=true ;; no) use_sudo=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac
if [[ "$path_file" != /* && "$path_file" != "~/"* ]]; then
  _fail "path must be an absolute path or start with '~/'; got '$path_file'"
fi
case "$path_file" in "~/"*) path_file="${HOME:-/root}/${path_file#\~/}" ;; esac
[[ "$path_file" != *$'\n'* ]] || _fail "path must be a single line"

[ "$state" = absent ] || [ -n "$key" ] || _fail "key is required when state=present"
if [ -n "$key" ]; then
  [[ "$name" != *,* ]] || _fail "Comma separated list of names is not supported. Please pass a single name to lookup in the known_hosts file."
  # A bare '<type> <base64> [comment]' key gets the host field prepended
  # (convenience; the brother expects '<host> <type> <base64>').
  [[ "$key" =~ ^(ssh-|ecdsa-sha2-|sk-) ]] && key="$name $key"
  if [[ "$key" == *$'\n'* ]] || ! [[ "$key" =~ ^[^[:space:]]+\ (ssh-|ecdsa-sha2-|sk-)[A-Za-z0-9@._-]+\ [A-Za-z0-9+/]{16,}={0,3}(\ .*)?$ ]]; then
    _fail "key must be a single-line known_hosts entry '[<host>] <type> <base64> [comment]'; got '$key'"
  fi
fi

command -v ssh-keygen >/dev/null 2>&1 || _fail "ssh-keygen is required (package openssh-client / openssh-clients)"
case "$use_sudo" in
  true) S="sudo -n" ;;
  auto) [ "$(id -u)" -eq 0 ] || [ -w "$(dirname -- "$path_file")" ] || S="sudo -n" ;;
esac

W="$(mktemp -d "${TMPDIR:-/tmp}/bash.known_hosts.XXXXXX")" || _fail "cannot create a temp directory"
trap 'rm -rf "$W"' EXIT

entry="$key"
if [ -n "$key" ]; then
  if [ "$hash_host" = true ]; then
    printf '%s\n' "$key" > "$W/h"
    ssh-keygen -H -f "$W/h" >/dev/null 2>&1 || _fail "ssh-keygen -H failed to hash the host name"
    entry="$(cat "$W/h")"
  fi
  printf '%s\n' "$entry" > "$W/k"
  [ -n "$(ssh-keygen -F "$name" -f "$W/k" 2>/dev/null)" ] || _fail "Host parameter does not match hashed host field in supplied key"
fi

# ---- Read the file (as user when readable) and look the host up ----
exists=false
if [ -e "$path_file" ] || { [ -n "$S" ] && $S test -e "$path_file" 2>/dev/null; }; then
  exists=true
  if [ -r "$path_file" ]; then cat -- "$path_file" > "$W/src" || _fail "Failed to read $path_file"
  else $S cat -- "$path_file" > "$W/src" 2>"$W/err" || _fail "Failed to read $path_file: $(cat "$W/err")"; fi
else
  : > "$W/src"
fi
found=false replace=false found_line="" all_lines=""
ssh-keygen -F "$name" -f "$W/src" > "$W/f" 2>"$W/err"; rc=$?
if [ -s "$W/f" ]; then
  found=true
  # new entry normalised to "host type key" (comment dropped)
  read -r nh nt nk _ <<<"$entry"
  ln=""
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    if [[ "$l" =~ ^#\ Host\ .*\ found:\ line\ ([0-9]+) ]]; then ln="${BASH_REMATCH[1]}"; all_lines+=" $ln"; continue; fi
    [ -n "$key" ] && [ -z "$found_line" ] || continue
    read -r fh ft fk _ <<<"$l"
    [[ "$nh" == "|1|"* && "$fh" == "|1|"* ]] && nh="$fh"   # keep an existing hash
    if [ "$nh $nt $nk" = "$fh $ft $fk" ]; then found_line="$ln"; replace=false; break
    elif [ "$nt" = "$ft" ]; then found_line="$ln"; replace=true; fi
  done < "$W/f"
  if [ -n "$key" ] && [ -z "$found_line" ]; then replace=true; fi
elif [ "$rc" -gt 1 ] || [ -s "$W/err" ]; then
  _fail "ssh-keygen failed (rc=$rc, stderr='$(cat "$W/err")')"
fi

# ---- Decide ----
drop=""
if [ "$state" = present ]; then
  if [ "$found" = true ] && [ "$replace" = false ]; then _emit false false ""; fi
  drop="$found_line"
elif [ -n "$key" ]; then
  [ -n "$found_line" ] || _emit false false ""
  drop="$found_line"
else
  [ "$found" = true ] || _emit false false ""
  drop="$all_lines"
fi
[ "${ANSIBLE_CHECK_MODE:-false}" = true ] && _emit true false ""

# ---- Write: temp file next to the target, same mode/owner, atomic rename ----
DROP="$drop" awk 'BEGIN { n = split(ENVIRON["DROP"], a, " "); for (i = 1; i <= n; i++) d[a[i]] = 1 }
  !(FNR in d)' "$W/src" > "$W/new" || _fail "awk failed"
[ "$state" = present ] && printf '%s\n' "$entry" >> "$W/new"

real="$(readlink -f -- "$path_file" 2>/dev/null || printf '%s' "$path_file")"
dir="$(dirname -- "$real")" base="$(basename -- "$real")"
t="$($S mktemp "$dir/.$base.XXXXXX" 2>"$W/err")" || _fail "Failed to write to file $path_file: $(cat "$W/err")"
_wfail() { $S rm -f -- "$t" 2>/dev/null; _fail "Failed to write to file $path_file: $1"; }
if [ "$exists" = true ]; then
  $S cp -p -- "$real" "$t" 2>"$W/err" || _wfail "$(cat "$W/err")"
else
  $S chmod "$(printf '%04o' $((0666 & ~$(umask))))" -- "$t" 2>"$W/err" || _wfail "$(cat "$W/err")"
fi
$S tee -- "$t" < "$W/new" > /dev/null 2>"$W/err" || _wfail "$(cat "$W/err")"
$S mv -f -- "$t" "$real" 2>"$W/err" || _wfail "$(cat "$W/err")"
_emit true false ""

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
