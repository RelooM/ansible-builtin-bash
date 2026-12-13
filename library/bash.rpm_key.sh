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
# description: Manage RPM GPG keys (import / remove) — pure Bash replacement for
#   ansible.builtin.rpm_key. Works on any RPM-based distro (RHEL, Fedora, CentOS,
#   Rocky, Alma, Amazon Linux). Calls sudo -n internally when running as non-root,
#   respecting fine-grained sudoers policies. No reliance on Ansible's become.
# options:
#   key:
#     description: URL or local path of the GPG key to import (http/https/file).
#     required: true (when state=present)
#     type: str
#   state:
#     description: Whether the key should be present or absent.
#     required: false
#     type: str
#     default: "present"
#     choices: ["present", "absent"]
#   key_id:
#     description: Key ID / fingerprint used to locate the key for removal when
#       'key' is not supplied, or to verify the imported key matches expectations.
#     required: false
#     type: str
#   validate_certs:
#     description: Validate TLS certificates when fetching an https key URL.
#     required: false
#     type: bool
#     default: true
#   use_sudo:
#     description: Sudo policy — auto (sudo -n when non-root), true (force), false (never).
#     required: false
#     type: str
#     default: "auto"
#
# Output (stdout): single JSON object with changed/failed/msg/rc/invocation.args.
set -uo pipefail

MODULE_NAME="bash.rpm_key"
CHANGED=false
FAILED=false
MSG=""
RC=0
KEY_URL=""
STATE="present"
KEY_ID=""
TARGET_ID=""
VALIDATE_CERTS=true
USE_SUDO="auto"

# ---- Helpers (shared boilerplate, no jq dependency) ----
jq_safe() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"
  printf '"%s"' "$s"
}
# Emit true/false as JSON literals; anything else (e.g. an invalid bool) as a quoted string.
jq_bool() { case "$1" in true|false) printf '%s' "$1" ;; *) jq_safe "$1" ;; esac; }
command_exists() { command -v "$1" >/dev/null 2>&1; }

# Detect sudo prefix from use_sudo + EUID. Uses passwordless sudo (-n) to avoid
# blocking on a password prompt; falls back to plain sudo only when forced.
detect_sudo() {
  SUDO_PREFIX=""
  case "$USE_SUDO" in
    false) SUDO_PREFIX="" ;;
    true)  SUDO_PREFIX="sudo" ;;
    auto|*)
      if [ "$(id -u)" -ne 0 ]; then
        if command_exists sudo; then
          if sudo -n true >/dev/null 2>&1; then SUDO_PREFIX="sudo -n"; else SUDO_PREFIX="sudo"; fi
        else
          FAILED=true; MSG="Running as non-root but sudo is unavailable. Install sudo or set use_sudo=false."; emit_result
        fi
      fi ;;
  esac
}

# Run a command, capturing stdout/stderr and exit code into globals.
run_cmd() {
  # Check mode: every run_cmd call changes the system, so skip it.
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then RUN_STDOUT=""; RUN_RC=0; return 0; fi
  RUN_STDOUT="$("$@" 2>&1)"; RUN_RC=$?
}

emit_result() {
  local out
  out="{"
  out+="\"changed\": $CHANGED,"
  out+="\"failed\": $FAILED,"
  out+="\"msg\": $(jq_safe "$MSG")"
  out+=",\"rc\": $RC"
  out+=",\"invocation\": {\"args\": {"
  out+="\"key\": $(jq_safe "$KEY_URL")"
  out+=",\"state\": $(jq_safe "$STATE")"
  out+=",\"key_id\": $(jq_safe "$KEY_ID")"
  out+=",\"validate_certs\": $(jq_bool "$VALIDATE_CERTS")"
  out+=",\"use_sudo\": $(jq_safe "$USE_SUDO")"
  out+="}}"
  out+="}"
  printf '%s\n' "$out"
  [ "$FAILED" = true ] && exit 1
  exit 0
}

_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# ---- Parse arguments (positional key=value) ----
for arg in "$@"; do
  case "$arg" in
    *=*) key="${arg%%=*}"; val="${arg#*=}" ;;
    *) continue ;;
  esac
  case "$key" in
    key)  KEY_URL="$val" ;;
    state) STATE="$val" ;;
    key_id) KEY_ID="$val" ;;
    validate_certs) VALIDATE_CERTS="$val" ;;
    use_sudo) USE_SUDO="$val" ;;
  esac
done

# ---- Validate input (before any host access) ----
_unknown=""
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  case "${_a%%=*}" in
    key|state|key_id|validate_certs|use_sudo) ;;
    *) case ", $_unknown, " in *", ${_a%%=*}, "*) ;; *) _unknown+="${_unknown:+, }${_a%%=*}" ;; esac ;;
  esac
done
[ -z "$_unknown" ] || { FAILED=true; MSG="Unsupported parameter(s): $_unknown"; emit_result; }

case "$STATE" in
  present|absent) ;;
  *) FAILED=true; MSG="state must be one of: present, absent; got '$STATE'"; emit_result ;;
esac

case "${USE_SUDO,,}" in
  auto|true|false) USE_SUDO="${USE_SUDO,,}" ;;
  yes) USE_SUDO=true ;;
  no) USE_SUDO=false ;;
  *) FAILED=true; MSG="use_sudo must be one of: auto, true, false, yes, no; got '$USE_SUDO'"; emit_result ;;
esac

_v="$VALIDATE_CERTS"; [ -n "$_v" ] || _v=true
_n=$(_norm_bool "$_v")
[ "$_n" != INVALID ] || { FAILED=true; MSG="validate_certs must be a boolean (true/false/yes/no); got '$_v'"; emit_result; }
VALIDATE_CERTS="$_n"

case "$KEY_URL" in *$'\n'*) FAILED=true; MSG="key must be a single line without newlines"; emit_result ;; esac
case "$KEY_ID" in *$'\n'*) FAILED=true; MSG="key_id must be a single line without newlines"; emit_result ;; esac

if [ "$STATE" = present ]; then
  [ -n "$KEY_URL" ] || { FAILED=true; MSG="key is required when state=present"; emit_result; }
  case "$KEY_URL" in
    http://?*|https://?*|file://?*|/*) ;;
    *) FAILED=true; MSG="key must be an http(s):// or file:// URL or an absolute path; got '$KEY_URL'"; emit_result ;;
  esac
else
  if [ -z "$KEY_ID" ] && [ -z "$KEY_URL" ]; then
    FAILED=true; MSG="one of key_id, key is required when state=absent"; emit_result
  fi
fi

if [ -n "$KEY_ID" ]; then
  _kid="${KEY_ID//[[:space:]]/}" # whitespace inside a fingerprint is tolerated (norm_keyid strips it)
  _re='^(0x)?[0-9A-Fa-f]{8,40}$'
  [[ "$_kid" =~ $_re ]] || { FAILED=true; MSG="key_id must be 8 to 40 hex digits, optionally prefixed with 0x; got '$KEY_ID'"; emit_result; }
fi

detect_sudo

if ! command_exists rpm; then
  FAILED=true; MSG="The 'rpm' command is required but not found on this system."; emit_result
fi

# Normalize key id to lowercase, strip 0x prefix and spaces for comparison.
norm_keyid() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/^0x//; s/[[:space:]]//g'; }

# List currently-imported gpg-pubkey ids (short 8-char + long form), lowercased.
imported_keyids() {
  $SUDO_PREFIX rpm -q gpg-pubkey --qf '%{VERSION}\n' 2>/dev/null \
    | tr '[:upper:]' '[:lower:]' | sed -E 's/[[:space:]]//g' | sort -u
}

# Map a key id to the gpg-pubkey package name rpm uses (gpg-pubkey-<id>).
key_pkgname() {
  local id; id="$(norm_keyid "$1")"
  printf 'gpg-pubkey-%s' "${id:0:8}"
}

# =====================================================================
# State: present
# =====================================================================
if [ "$STATE" = "present" ]; then
  # Determine the key id we are about to import (when key_id given, trust it;
  # otherwise we discover it after import via rpm -qi of the new package).
  if [ -n "$KEY_ID" ]; then
    TARGET_ID="$(norm_keyid "$KEY_ID")"
    # Already imported (match short or long id)?
    if imported_keyids | grep -qx "$TARGET_ID"; then
      CHANGED=false; MSG="RPM key $TARGET_ID already present."; emit_result
    fi
  fi

  # Check mode: without key_id the key would have to be fetched to compare it,
  # so assume an import is needed.
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
    CHANGED=true; MSG="RPM key from $KEY_URL would be imported (check mode)."; emit_result
  fi

  # Fetch the key to a temp file (support http/https/file).
  tmpkey="$(mktemp /tmp/rpmkey.XXXXXX)"
  case "$KEY_URL" in
    file://*|/*)
      src="${KEY_URL#file://}"
      if [ ! -r "$src" ]; then
        rm -f "$tmpkey"
        FAILED=true; MSG="Key file not readable: $src"; emit_result
      fi
      cp -f "$src" "$tmpkey" 2>/dev/null || { rm -f "$tmpkey"; FAILED=true; MSG="Failed to copy key file: $src"; emit_result; }
      ;;
    https://*)
      curl_opts=(-fsSL)
      [ "$VALIDATE_CERTS" = "false" ] && curl_opts+=(-k)
      if ! command_exists curl; then
        rm -f "$tmpkey"
        FAILED=true; MSG="curl is required to fetch https key URLs."; emit_result
      fi
      if ! $SUDO_PREFIX curl "${curl_opts[@]}" "$KEY_URL" -o "$tmpkey" 2>/tmp/rpmkey.err.$$; then
        err="$(cat /tmp/rpmkey.err.$$ 2>/dev/null)"; rm -f "$tmpkey" /tmp/rpmkey.err.$$
        FAILED=true; MSG="Failed to fetch key from $KEY_URL: $err"; emit_result
      fi
      rm -f /tmp/rpmkey.err.$$
      ;;
    http://*)
      curl_opts=(-fsSL)
      [ "$VALIDATE_CERTS" = "false" ] && curl_opts+=(-k)
      if ! command_exists curl; then
        rm -f "$tmpkey"
        FAILED=true; MSG="curl is required to fetch http key URLs."; emit_result
      fi
      if ! $SUDO_PREFIX curl "${curl_opts[@]}" "$KEY_URL" -o "$tmpkey" 2>/tmp/rpmkey.err.$$; then
        err="$(cat /tmp/rpmkey.err.$$ 2>/dev/null)"; rm -f "$tmpkey" /tmp/rpmkey.err.$$
        FAILED=true; MSG="Failed to fetch key from $KEY_URL: $err"; emit_result
      fi
      rm -f /tmp/rpmkey.err.$$
      ;;
    *)
      rm -f "$tmpkey"
      FAILED=true; MSG="Unsupported key URL scheme: $KEY_URL (use file://, http://, or https://)."; emit_result
      ;;
  esac

  # Import.
  run_cmd $SUDO_PREFIX rpm --import "$tmpkey"
  rm -f "$tmpkey"

  if [ "$RUN_RC" -ne 0 ]; then
    FAILED=true; RC="$RUN_RC"; MSG="rpm --import failed: $RUN_STDOUT"; emit_result
  fi

  # Discover the imported key id for reporting.
  imported="$(imported_keyids | tail -1)"
  if [ -z "$imported" ]; then
    CHANGED=true; MSG="RPM key imported from $KEY_URL."; emit_result
  fi

  # If a key_id was requested, verify the imported key matches.
  if [ -n "$TARGET_ID" ]; then
    if ! imported_keyids | grep -qx "$TARGET_ID"; then
      FAILED=true; MSG="Imported key does not match requested key_id $TARGET_ID."; emit_result
    fi
  fi

  CHANGED=true
  [ -n "$imported" ] && MSG="RPM key $imported imported from $KEY_URL." || MSG="RPM key imported from $KEY_URL."
  emit_result
fi

# =====================================================================
# State: absent
# =====================================================================
remove_id=""
if [ -n "$KEY_ID" ]; then
  remove_id="$(norm_keyid "$KEY_ID")"
  # Accept either the long id or its 8-char short form.
  if ! imported_keyids | grep -qx "$remove_id"; then
    short="${remove_id:0:8}"
    if imported_keyids | grep -qx "$short"; then remove_id="$short"; fi
  fi
else
  # Derive key id from the key URL basename (e.g. RPM-GPG-KEY-foo -> foo).
  base="$(basename "$KEY_URL")"
  remove_id="$(printf '%s' "$base" | sed -E 's/^RPM-GPG-KEY-//I; s/^GPG-KEY-//I' | tr '[:upper:]' '[:lower:]')"
fi

pkgname="$(key_pkgname "$remove_id")"

if ! $SUDO_PREFIX rpm -q "$pkgname" >/dev/null 2>&1; then
  CHANGED=false; MSG="RPM key $pkgname not present; nothing to remove."; emit_result
fi

run_cmd $SUDO_PREFIX rpm -e "$pkgname"
if [ "$RUN_RC" -ne 0 ]; then
  FAILED=true; RC="$RUN_RC"; MSG="rpm -e $pkgname failed: $RUN_STDOUT"; emit_result
fi

CHANGED=true; MSG="RPM key $pkgname removed."; emit_result
