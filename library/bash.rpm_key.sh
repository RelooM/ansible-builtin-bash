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
# ansible-module: bash.rpm_key
# description: Pure-Bash replacement for ansible.builtin.rpm_key. Imports or
#   removes an RPM GPG key. `key` is a URL, a key file or (for state=absent) a
#   key ID / fingerprint. The key ID is read from the key itself with
#   `gpg --show-keys` (no keyring is modified) and compared with the installed
#   gpg-pubkey packages, so both states are idempotent. Downloads run as the
#   connecting user; only `rpm --import` / `rpm --erase` (or `rpmkeys --delete`
#   on RPM 6) run through sudo -n.
# options: key, state, fingerprint, validate_certs, use_sudo (see docs/bash.rpm_key.md)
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

KEY="" STATE="present" FPRS="" VALIDATE_CERTS=true USE_SUDO="auto" S="" RC=""

_jstr() {
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}
_mask_url() { local u="$1"; [[ "$u" =~ ^([a-z]+://[^/@:]*):[^/@]*@(.*)$ ]] && u="${BASH_REMATCH[1]}:********@${BASH_REMATCH[2]}"; printf '%s' "$u"; }
_emit() {  # _emit <changed> <failed> <msg>
  local out="{\"changed\": $1, \"failed\": $2, \"msg\": $(_jstr "$3")"
  [ -z "$RC" ] || out+=", \"rc\": $RC"
  out+=", \"invocation\": {\"module_args\": {\"key\": $(_jstr "$(_mask_url "$KEY")"), \"state\": $(_jstr "$STATE")"
  out+=", \"fingerprint\": $([ -n "$FPRS" ] && _jstr "$FPRS" || printf null)"
  out+=", \"validate_certs\": $VALIDATE_CERTS, \"use_sudo\": $(_jstr "$USE_SUDO")}}}"
  printf '%s\n' "$out" >>"$_bm_res"
  [ "$2" = true ] && exit 1
  exit 0
}
_fail() { _emit false true "$1"; }
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# ---- Parse + validate (before any host access) ----
_unknown="" _err=""
for arg in "$@"; do
  case "$arg" in *=*) k="${arg%%=*}"; v="${arg#*=}" ;; *) continue ;; esac
  case "$k" in
    key) KEY="$v" ;;
    state) STATE="$v" ;;
    fingerprint) FPRS="$v" ;;
    validate_certs) VALIDATE_CERTS="$(_norm_bool "$v")"
      [ "$VALIDATE_CERTS" != INVALID ] || { VALIDATE_CERTS=true; _err="validate_certs must be a boolean (true/false/yes/no); got '$v'"; } ;;
    use_sudo) USE_SUDO="$v" ;;
    *) _unknown+="${_unknown:+, }$k" ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"
[ -z "$_err" ] || _fail "$_err"
case "$STATE" in present|absent) ;; *) _fail "state must be one of: present, absent; got '$STATE'" ;; esac
case "${USE_SUDO,,}" in
  auto|true|false) USE_SUDO="${USE_SUDO,,}" ;; yes) USE_SUDO=true ;; no) USE_SUDO=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$USE_SUDO'" ;;
esac
[ -n "$KEY" ] || _fail "key is required"
case "$KEY$FPRS" in *$'\n'*) _fail "key and fingerprint must be single-line values" ;; esac
# fingerprint: list (comma separated from the args bridge); spaces ignored, upper-cased
WANT_FPRS=""
if [ -n "$FPRS" ]; then
  IFS=, read -r -a _fl <<<"$FPRS"
  for f in "${_fl[@]}"; do
    f="${f//[[:space:]]/}"; f="${f^^}"
    [[ "$f" =~ ^[0-9A-F]{40}$|^[0-9A-F]{64}$ ]] || _fail "fingerprint must be a 40 or 64 hex-digit key fingerprint; got '$f'"
    WANT_FPRS+=" $f"
  done
fi

case "$USE_SUDO" in
  true) S="sudo -n" ;;
  auto) [ "$(id -u)" -eq 0 ] || S="sudo -n" ;;
esac
command -v rpm >/dev/null 2>&1 || _fail "The 'rpm' command is required but not found on this system."

W="$(mktemp -d "${TMPDIR:-/tmp}/bash.rpm_key.XXXXXX")" || _fail "cannot create a temp directory"
trap 'rm -rf "$W"' EXIT

# key_info <file>: sets KEYID (16 hex, upper) and FILE_FPRS (all fingerprints incl. subkeys)
key_info() {
  command -v gpg >/dev/null 2>&1 || _fail "gpg is required to read the key ID from $1"
  grep -q -- '-----BEGIN PGP PUBLIC KEY BLOCK-----' "$1" || _fail "Not a public key: $(_mask_url "$KEY")"
  mkdir -m 700 "$W/gnupg" 2>/dev/null
  GNUPGHOME="$W/gnupg" gpg --batch --with-colons --show-keys -- "$1" > "$W/colons" 2>"$W/err" \
    || _fail "Failed to get keyid: $(cat "$W/err")"
  KEYID="$(awk -F: '$1 == "pub" { print toupper($5); exit }' "$W/colons")"
  FILE_FPRS=" $(awk -F: '$1 == "fpr" { printf "%s ", toupper($10) }' "$W/colons")"
  [ -n "$KEYID" ] || _fail "Failed to get keyid"
}

KEYFILE="" KEYID=""
_kid="${KEY//[[:space:]]/}"; _kid="${_kid#0[xX]}"
if [[ "$KEY" == *"://"* ]]; then
  case "$KEY" in http://*|https://*|ftp://*|file://*) ;; *) _fail "Not a valid key $(_mask_url "$KEY")" ;; esac
  command -v curl >/dev/null 2>&1 || _fail "curl is required to fetch $(_mask_url "$KEY")"
  copts=(-fsSL); [ "$VALIDATE_CERTS" = true ] || copts+=(-k)
  curl "${copts[@]}" -o "$W/key" "$KEY" 2>"$W/err" \
    || _fail "failed to fetch key at $(_mask_url "$KEY") , error was: $(_mask_url "$(cat "$W/err")")"
  KEYFILE="$W/key"; key_info "$KEYFILE"
elif [[ "$_kid" =~ ^[0-9A-Fa-f]{8}$|^[0-9A-Fa-f]{16}$|^[0-9A-Fa-f]{40}$ ]]; then
  KEYID="${_kid^^}"
elif [ -f "$KEY" ]; then
  [ -r "$KEY" ] || _fail "Key file not readable: $KEY"
  KEYFILE="$KEY"; key_info "$KEYFILE"
else
  _fail "Not a valid key $(_mask_url "$KEY")"
fi

# Installed keys: VERSION of gpg-pubkey packages (RPM 4: last 8 hex of the key
# ID; RPM 6: longer). Read-only query, no sudo. A key matches when one value
# is a suffix of the other (short ID, long ID and fingerprint all work).
INSTALLED="$(rpm -q gpg-pubkey --qf '%{VERSION}\n' 2>/dev/null | tr '[:lower:]' '[:upper:]')" || INSTALLED=""
MATCH=""
for v in $INSTALLED; do
  [[ "$v" =~ ^[0-9A-F]+$ ]] || continue
  if [[ "$KEYID" == *"$v" || "$v" == *"$KEYID" ]]; then MATCH="$v"; break; fi
done

if [ "$STATE" = present ]; then
  [ -z "$MATCH" ] || _emit false false "key $KEYID is already imported"
  [ -n "$KEYFILE" ] || _fail "When importing a key, a valid file must be given"
  for f in $WANT_FPRS; do
    [[ "$FILE_FPRS" == *" $f "* ]] || _fail "The specified fingerprint, '${WANT_FPRS# }', does not match any key fingerprints in '${FILE_FPRS# }'"
  done
  [ "${ANSIBLE_CHECK_MODE:-false}" = true ] && _emit true false "key $KEYID would be imported"
  out="$($S rpm --import "$KEYFILE" 2>&1)"; rc=$?
  [ "$rc" -eq 0 ] || { RC="$rc"; _fail "rpm --import failed: $out"; }
  _emit true false "key $KEYID imported"
fi

[ -n "$MATCH" ] || _emit false false "key $KEYID is not imported"
[ "${ANSIBLE_CHECK_MODE:-false}" = true ] && _emit true false "key $KEYID would be removed"
if [ "${#MATCH}" -le 8 ]; then
  out="$($S rpm --erase --allmatches "gpg-pubkey-${MATCH,,}" 2>&1)"; rc=$?
else
  out="$($S rpmkeys --delete "$MATCH" 2>&1)"; rc=$?
fi
[ "$rc" -eq 0 ] || { RC="$rc"; _fail "removing key $KEYID failed: $out"; }
_emit true false "key $KEYID removed"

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
