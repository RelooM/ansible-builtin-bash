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
# ansible-module: bash.get_url
# description: Pure-Bash replacement for ansible.builtin.get_url. Downloads a
#   URL with curl (always as the connecting user, never as root) into a temp
#   file in the destination directory (created via sudo -n when needed),
#   verifies the checksum, applies the mode and renames it over dest (atomic).
# options: see docs/bash.get_url.md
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

URL="" DEST="" CHECKSUM="" MODE="" TMP_DEST="" FORCE=false VALIDATE_CERTS=true USE_PROXY=true USE_SUDO="auto"
S="" CHECKSUM_SRC="" CHECKSUM_DEST="" SIZE=""
NS_OPTS=" attributes backup ciphers client_cert client_key decompress force_basic_auth group headers http_agent owner selevel serole setype seuser timeout unredirected_headers unsafe_writes url_password url_username use_gssapi use_netrc "

_jstr() {
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}
# Never echo a password embedded in the URL (scheme://user:pass@host).
_mask_url() { local u="$1"; [[ "$u" =~ ^([a-z]+://[^/@:]*):[^/@]*@(.*)$ ]] && u="${BASH_REMATCH[1]}:********@${BASH_REMATCH[2]}"; printf '%s' "$u"; }
_emit() {  # _emit <changed> <failed> <msg>
  local u; u="$(_mask_url "$URL")"
  local out="{\"changed\": $1, \"failed\": $2, \"msg\": $(_jstr "$3"), \"url\": $(_jstr "$u"), \"dest\": $(_jstr "$DEST")"
  [ -z "$CHECKSUM_SRC" ] || out+=", \"checksum_src\": $(_jstr "$CHECKSUM_SRC")"
  [ -z "$CHECKSUM_DEST" ] || out+=", \"checksum_dest\": $(_jstr "$CHECKSUM_DEST")"
  [ -z "$SIZE" ] || out+=", \"size\": $SIZE"
  out+=", \"invocation\": {\"module_args\": {\"url\": $(_jstr "$u"), \"dest\": $(_jstr "$DEST_ARG")"
  out+=", \"checksum\": $(_jstr "$CHECKSUM"), \"mode\": $([ -n "$MODE" ] && _jstr "$MODE" || printf null)"
  out+=", \"tmp_dest\": $([ -n "$TMP_DEST" ] && _jstr "$TMP_DEST" || printf null), \"force\": $FORCE"
  out+=", \"validate_certs\": $VALIDATE_CERTS, \"use_proxy\": $USE_PROXY, \"use_sudo\": $(_jstr "$USE_SUDO")}}}"
  printf '%s\n' "$out" >>"$_bm_res"
  [ "$2" = true ] && exit 1
  exit 0
}
_fail() { _emit false true "$1"; }
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# ---- Parse + validate (before any host access) ----
_unknown="" _ns="" _err="" DEST_ARG=""
for arg in "$@"; do
  case "$arg" in *=*) k="${arg%%=*}"; v="${arg#*=}" ;; *) continue ;; esac
  case "$k" in attr) k=attributes ;; password) k=url_password ;; username) k=url_username ;; esac
  case "$k" in
    url) URL="$v" ;;
    dest) DEST="$v"; DEST_ARG="$v" ;;
    checksum) CHECKSUM="$v" ;;
    mode) MODE="$v" ;;
    tmp_dest) TMP_DEST="$v" ;;
    use_sudo) USE_SUDO="$v" ;;
    force|validate_certs|use_proxy)
      b="$(_norm_bool "$v")"; u="${k^^}"
      if [ "$b" = INVALID ]; then [ -n "$_err" ] || _err="$k must be a boolean (true/false/yes/no); got '$v'"
      else printf -v "$u" '%s' "$b"; fi ;;
    *) if [[ "$NS_OPTS" == *" $k "* ]]; then [ -n "$_ns" ] || _ns="$k"
       else _unknown+="${_unknown:+, }$k"; fi ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"
[ -z "$_ns" ] || _fail "$_ns is not supported yet (see docs/COVERAGE.md)"
[ -z "$_err" ] || _fail "$_err"

[ -n "$URL" ] || _fail "url is required"
[ -n "$DEST" ] || _fail "dest is required"
[[ "$URL" =~ ^(https?|ftp|file)://[^[:space:]]+$ ]] || _fail "url must be an http(s), ftp or file URL without whitespace; got '$(_mask_url "$URL")'"
[[ "$DEST" == /* && "$DEST" != *$'\n'* ]] || _fail "dest must be an absolute single-line path; got '$DEST'"
if [ -n "$CHECKSUM" ]; then
  if [[ "$CHECKSUM" =~ ^(sha512|sha384|sha256|sha224|sha1|md5):[0-9A-Fa-f]+$ ]]; then
    _calgo="${CHECKSUM%%:*}"; _chex="${CHECKSUM#*:}"
    case "$_calgo" in sha512) _clen=128 ;; sha384) _clen=96 ;; sha256) _clen=64 ;; sha224) _clen=56 ;; sha1) _clen=40 ;; md5) _clen=32 ;; esac
    [ "${#_chex}" -eq "$_clen" ] || _fail "checksum must be <algo>:<hex> with $_clen hex digits for $_calgo; got '$CHECKSUM'"
    CHECKSUM="${_calgo}:${_chex,,}"
  elif [[ "$CHECKSUM" =~ ^[A-Za-z0-9]+:[A-Za-z][A-Za-z0-9+.-]*:// ]]; then
    _fail "checksum=<algo>:<url> is not supported yet (see docs/COVERAGE.md)"
  else
    _fail "checksum must be <algo>:<hex> with algo one of sha512, sha384, sha256, sha224, sha1, md5; got '$CHECKSUM'"
  fi
fi
if [ -n "$MODE" ] && ! [[ "$MODE" =~ ^0?[0-7]{3,4}$ || "$MODE" =~ ^[ugoa]*[-+=][rwxXst]*(,[ugoa]*[-+=][rwxXst]*)*$ ]]; then
  _fail "mode must be an octal mode such as 0644 or a symbolic mode such as u=rw,g=r,o=r; got '$MODE'"
fi
[ -z "$TMP_DEST" ] || [[ "$TMP_DEST" == /* && "$TMP_DEST" != *$'\n'* ]] || _fail "tmp_dest must be an absolute single-line path; got '$TMP_DEST'"
case "${USE_SUDO,,}" in
  auto|true|false) USE_SUDO="${USE_SUDO,,}" ;; yes) USE_SUDO=true ;; no) USE_SUDO=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$USE_SUDO'" ;;
esac
command -v curl >/dev/null 2>&1 || _fail "curl is required"

# dest is a directory -> file name from the last URL path segment.
if [ -d "$DEST" ]; then
  _f="${URL%%[?#]*}"; _f="${_f%/}"; _f="${_f##*/}"
  [ -n "$_f" ] && [[ "$_f" != *"://"* ]] || _fail "cannot derive a file name from url for directory dest $DEST"
  DEST="${DEST%/}/$_f"
fi
DIR="$(dirname -- "$DEST")"
STAGE="${TMP_DEST:-$DIR}"
[ -d "$DIR" ] || _fail "Destination $DIR does not exist"
[ -d "$STAGE" ] || _fail "tmp_dest $STAGE does not exist"

# auto: escalate only when the user cannot write the target itself.
case "$USE_SUDO" in
  true) S="sudo -n" ;;
  auto) if [ "$(id -u)" -ne 0 ] && { [ ! -w "$DIR" ] || [ ! -w "$STAGE" ] || { [ -e "$DEST" ] && [ ! -w "$DEST" ]; }; }; then S="sudo -n"; fi ;;
esac

_sum() {  # _sum <algo> <file>: hash as user when readable, else via sudo
  if [ -r "$2" ]; then "${1}sum" -- "$2"; else $S "${1}sum" -- "$2"; fi | awk '{print $1}'
}

W="$(mktemp -d "${TMPDIR:-/tmp}/bash.get_url.XXXXXX")" || _fail "cannot create a temp directory"
T=""
trap 'rm -rf "$W"; [ -z "$T" ] || $S rm -f -- "$T" 2>/dev/null' EXIT
EXISTS=false; [ -e "$DEST" ] && EXISTS=true
_mode_ok() {  # does the existing dest already have MODE?
  [ -z "$MODE" ] && return 0
  local want
  if [[ "$MODE" =~ ^[0-7]+$ ]]; then want="$(printf '%o' "$((8#$MODE))")"
  else  # symbolic: apply to a scratch file with the same mode and compare
    local f; f="$(mktemp)"; chmod "$(stat -c %a -- "$DEST")" "$f"; chmod "$MODE" "$f" 2>/dev/null; want="$(stat -c %a -- "$f")"; rm -f "$f"
  fi
  [ "$(stat -c %a -- "$DEST")" = "$want" ]
}

# ---- Existing file: skip download unless forced or the checksum differs ----
if [ "$EXISTS" = true ] && [ "$FORCE" = false ]; then
  if [ -z "$CHECKSUM" ] || [ "$(_sum "${CHECKSUM%%:*}" "$DEST")" = "${CHECKSUM#*:}" ]; then
    if _mode_ok; then _emit false false "file already exists"; fi
    [ "${ANSIBLE_CHECK_MODE:-false}" = true ] && _emit true false "file already exists but file attributes changed"
    $S chmod "$MODE" -- "$DEST" 2>"$W/err" || _fail "chmod failed: $(cat "$W/err")"
    _emit true false "file already exists but file attributes changed"
  fi
fi
[ "${ANSIBLE_CHECK_MODE:-false}" = true ] && _emit true false "download required (check mode)"

# ---- Download: curl as user -> (sudo) tee into a temp file next to dest ----
T="$($S mktemp "$STAGE/.get_url.XXXXXX" 2>"$W/err")" || { T=""; _fail "cannot create temp file in $STAGE: $(cat "$W/err")"; }
if [ "$EXISTS" = true ]; then
  $S cp -p -- "$DEST" "$T" 2>"$W/err" || _fail "cannot copy attributes of $DEST: $(cat "$W/err")"
else
  $S chmod "$(printf '%04o' $((0666 & ~$(umask))))" -- "$T" 2>"$W/err" || _fail "chmod failed: $(cat "$W/err")"
fi
curl_opts=(-fsSL)
[ "$VALIDATE_CERTS" = true ] || curl_opts+=(-k)
[ "$USE_PROXY" = true ] || curl_opts+=(--noproxy '*')
curl "${curl_opts[@]}" "$URL" 2>"$W/curl.err" | $S tee -- "$T" > /dev/null 2>"$W/err"
rcs=("${PIPESTATUS[@]}")
[ "${rcs[0]}" -eq 0 ] || _fail "Request failed: $(_mask_url "$(cat "$W/curl.err")")"
[ "${rcs[1]}" -eq 0 ] || _fail "failed to write $T: $(cat "$W/err")"

CHECKSUM_SRC="$(_sum sha1 "$T")"
if [ -n "$CHECKSUM" ]; then
  got="$(_sum "${CHECKSUM%%:*}" "$T")"
  [ "$got" = "${CHECKSUM#*:}" ] || _fail "The checksum for $DEST did not match ${CHECKSUM#*:}; it was $got."
fi
[ "$EXISTS" = false ] || CHECKSUM_DEST="$(_sum sha1 "$DEST")"
[ ! -r "$T" ] || SIZE="$(wc -c < "$T" | tr -d ' ')"

changed=false
if [ "$CHECKSUM_SRC" != "$CHECKSUM_DEST" ]; then
  [ -z "$MODE" ] || $S chmod "$MODE" -- "$T" 2>"$W/err" || _fail "chmod failed: $(cat "$W/err")"
  $S mv -f -- "$T" "$DEST" 2>"$W/err" || _fail "failed to move $T to $DEST: $(cat "$W/err")"
  T=""; changed=true
  _emit true false "OK"
fi
if ! _mode_ok; then
  $S chmod "$MODE" -- "$DEST" 2>"$W/err" || _fail "chmod failed: $(cat "$W/err")"
  changed=true
fi
_emit "$changed" false "OK"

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
