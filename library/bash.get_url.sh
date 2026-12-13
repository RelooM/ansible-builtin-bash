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
# bash.get_url — pure-Bash replacement for ansible.builtin.get_url
#
# Downloads a URL to a local dest, optionally verifying a checksum and setting mode.
# Params (strings via ARGS_JSON or $1):
#   url       (required) source URL
#   dest      (required) local destination path
#   checksum  optional "<algo>:<hex>" where algo ∈ sha256|sha1|md5
#   mode      optional octal mode applied on write (default 0644)
#   tmp_dest  optional temp dir for the download staging file
#
# Behaviour:
#   - Skips download when dest exists AND (no checksum, or checksum matches).
#   - Verifies checksum on the staged temp file BEFORE moving into place.
#   - Atomic move via `install` (sudo-aware).
#
# Output: JSON with changed + invocation.args echoing (Phase 2+ convention).
# NOTE: sudo-aware — no Ansible become needed (2b3a2eb).

set -euo pipefail

ARGS_JSON="${ARGS_JSON:-}"
# Read an option: first from the Ansible args file (key=value, loaded by the
# bridge above), then from the legacy ARGS_JSON env var.
_get() {
  local key="$1" def="${2:-}" v="" a
  for a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
    case "$a" in "$key="*) v="${a#*=}" ;; esac
  done
  if [ -z "$v" ] && [ -n "${ARGS_JSON:-}" ]; then
    v="$(printf '%s' "$ARGS_JSON" | grep -o "\"$key\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -1 | sed -E "s/.*:[[:space:]]*\"//; s/\"$//")" || true
  fi
  [ -z "$v" ] && printf '%s' "$def" || printf '%s' "$v"
}

# honour use_sudo: when explicitly false/no, never escalate (run as the
# connecting user). This is required so a non-root user can download into a
# world-writable dest (e.g. /tmp) where root-curl cannot write their temp file.
USE_SUDO="$(_get use_sudo)"
USE_SUDO="${USE_SUDO:-auto}"

run() {
  if [[ "$USE_SUDO" == "no" ]]; then
    "$@"
  elif [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    "$@"
  else
    if sudo -n true 2>/dev/null; then sudo -n "$@"; else sudo "$@"; fi
  fi
}

URL="$(_get url)"
DEST="$(_get dest)"
CHECKSUM="$(_get checksum)"
MODE="$(_get mode)"
TMP_DEST="$(_get tmp_dest)"

# ---- Validate input (before any host access) ----
_fail() {
  local m="${1//\\/\\\\}"; m="${m//\"/\\\"}"; m="${m//$'\n'/\\n}"; m="${m//$'\r'/\\r}"; m="${m//$'\t'/\\t}"
  printf '{"failed":true,"msg":"%s"}\n' "$m"; exit 1
}

_jesc() {
  local m="${1//\\/\\\\}"; m="${m//\"/\\\"}"; m="${m//$'\n'/\\n}"; m="${m//$'\r'/\\r}"; m="${m//$'\t'/\\t}"
  printf '%s' "$m"
}

_unknown=""
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  case "${_a%%=*}" in
    url|dest|checksum|mode|tmp_dest|use_sudo) ;;
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
if [ -n "$ARGS_JSON" ]; then
  while IFS= read -r _k; do
    _k="${_k#[\{,]}"; _k="${_k#"${_k%%[![:space:]]*}"}"; _k="${_k%%\"[[:space:]]*:}"; _k="${_k%:}"; _k="${_k//\"/}"; _k="${_k%%[[:space:]]*}"
    case "$_k" in
      url|dest|checksum|mode|tmp_dest|use_sudo) ;;
      *) _unknown+="${_unknown:+, }$_k" ;;
    esac
  done < <(printf '%s' "$ARGS_JSON" | tr '\n\r\t' '   ' | grep -oE '[{,][[:space:]]*"[A-Za-z0-9_-]+"[[:space:]]*:' || true)
fi
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"

[ -n "$URL" ] || _fail "url is required"
[ -n "$DEST" ] || _fail "dest is required"

[[ "$URL" =~ ^(https?|ftp|file)://[^[:space:]]+$ ]] || _fail "url must be an http(s), ftp or file URL without whitespace; got '$URL'"
[[ "$DEST" == /* && "$DEST" != *$'\n'* ]] || _fail "dest must be an absolute single-line path; got '$DEST'"

if [ -n "$CHECKSUM" ]; then
  if [[ "$CHECKSUM" =~ ^(sha512|sha384|sha256|sha224|sha1|md5):[0-9A-Fa-f]+$ ]]; then
    _calgo="${CHECKSUM%%:*}"; _chex="${CHECKSUM#*:}"
    case "$_calgo" in sha512) _clen=128 ;; sha384) _clen=96 ;; sha256) _clen=64 ;; sha224) _clen=56 ;; sha1) _clen=40 ;; md5) _clen=32 ;; esac
    [ "${#_chex}" -eq "$_clen" ] || _fail "checksum must be <algo>:<hex> with $_clen hex digits for $_calgo; got '$CHECKSUM'"
    CHECKSUM="${_calgo}:${_chex,,}"  # sums print lowercase hex; compare case-insensitively
  else
    _fail "checksum must be <algo>:<hex> with algo one of sha512, sha384, sha256, sha224, sha1, md5; got '$CHECKSUM'"
  fi
fi

[ -z "$MODE" ] || [[ "$MODE" =~ ^0?[0-7]{3,4}$ ]] || _fail "mode must be an octal file mode such as 0644; got '$MODE'"
[ -z "$TMP_DEST" ] || [[ "$TMP_DEST" == /* && "$TMP_DEST" != *$'\n'* ]] || _fail "tmp_dest must be an absolute single-line path; got '$TMP_DEST'"

case "${USE_SUDO,,}" in
  no|false|0) USE_SUDO=no ;;
  yes|true|1) USE_SUDO=yes ;;
  auto) USE_SUDO=auto ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$USE_SUDO'" ;;
esac

MODE="${MODE:-0644}"
TMP_DEST="${TMP_DEST:-${TMPDIR:-/tmp}}"

need_download=true
if [[ -f "$DEST" ]]; then
  need_download=false
  if [[ -n "$CHECKSUM" ]]; then
    algo="${CHECKSUM%%:*}"; hex="${CHECKSUM#*:}"
    actual="$(run "${algo}sum" "$DEST" | awk '{print $1}')"
    [[ "$actual" == "$hex" ]] || need_download=true
  fi
fi

if [[ "$need_download" == true ]] && [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
  :  # check mode: report the download without doing it
elif [[ "$need_download" == true ]]; then
  tmp_dir="${TMP_DEST:-${TMPDIR:-/tmp}}"
  tmp="$(mktemp "$tmp_dir/get_url.XXXXXX")"
  if ! run curl -fsSL "$URL" -o "$tmp"; then
    rm -f "$tmp"
    echo "{\"failed\":true,\"msg\":\"download failed: $URL\"}"; exit 1
  fi
  if [[ -n "$CHECKSUM" ]]; then
    algo="${CHECKSUM%%:*}"; hex="${CHECKSUM#*:}"
    actual="$(run "${algo}sum" "$tmp" | awk '{print $1}')"
    if [[ "$actual" != "$hex" ]]; then
      rm -f "$tmp"
      echo "{\"failed\":true,\"msg\":\"checksum mismatch: expected $hex got $actual\"}"; exit 1
    fi
  fi
  run install -m "$MODE" "$tmp" "$DEST"
  rm -f "$tmp"
fi

cat <<JSON
{"changed": $need_download, "invocation": {"args": {"url": "$(_jesc "$URL")", "dest": "$(_jesc "$DEST")", "checksum": "$(_jesc "$CHECKSUM")", "mode": "$(_jesc "$MODE")"}}, "dest": "$(_jesc "$DEST")", "checksum": "$(_jesc "$CHECKSUM")", "checksum_verified": $([[ -n "$CHECKSUM" ]] && echo true || echo false)}
JSON
