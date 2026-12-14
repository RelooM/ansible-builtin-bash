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
# ansible-module: bash.deb822_repository
# description: Manages deb822-style .sources files in /etc/apt/sources.list.d/ — pure Bash.
#   Callable as `bash.deb822_repository:` in Ansible playbooks. Mirrors ansible.builtin.deb822_repository.
#   Calls sudo -n internally when running as non-root. The desired file is built
#   as the current user; only `install` (file/dir/key) and `rm -f` run through sudo.
#   The .sources file is owned by this module and is rewritten with exactly the
#   supplied options.
# options:
#   name: repository name (file stem; also the key file stem /etc/apt/keyrings/<name>.asc)
#   state: present (default) | absent
#   types (deb|deb-src, default deb), uris, suites, components, architectures: lists
#   signed_by: absolute keyring path | fingerprint(s) | URL (http/https) | inline armored key
#   enabled, by_hash, check_date, check_valid_until, pdiffs, allow_insecure, allow_weak,
#   allow_downgrade_to_insecure: bool (written as yes/no);  date_max_future: int;  languages: list
#   mode: file mode, default 0644;  install_python_debian: accepted, n/a for bash modules
#   use_sudo: auto (default) | true | false
#   Rejected with "<option> is not supported yet (see docs/COVERAGE.md)":
#   exclude, include, inrelease_path, targets, trusted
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
MODULE_NAME="bash.deb822_repository"
CHANGED=false
FAILED=false
MSG=""
RC=0
RESULTS=()
STDOUT=""
STDERR=""
SUDO_PREFIX=""
SB_KIND=""
SOURCES_DIR="/etc/apt/sources.list.d"
KEYRINGS_DIR="/etc/apt/keyrings"
DEST=""
KEY_DEST=""
declare -A SUPPLIED=()

# ---- Defaults ----
name=""
state="present"
types="deb"
uris=""
suites=""
components=""
architectures=""
languages=""
signed_by=""
enabled=""
by_hash=""
check_date=""
check_valid_until=""
pdiffs=""
allow_insecure=""
allow_weak=""
allow_downgrade_to_insecure=""
date_max_future=""
mode="0644"
install_python_debian=false
use_sudo="auto"

_LIST_KEYS=" types uris suites components architectures languages "
_BOOL_KEYS=" enabled by_hash check_date check_valid_until pdiffs allow_insecure allow_weak allow_downgrade_to_insecure install_python_debian "
_STR_KEYS=" name state signed_by date_max_future mode use_sudo "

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

_json_list() {
  local out="[" first=true i items
  IFS=',' read -ra items <<< "$1"
  for i in ${items[@]+"${items[@]}"}; do
    $first || out+=", "
    first=false
    out+="$(jq_safe "$i")"
  done
  printf '%s]' "$out"
}

emit_result() {
  local out first=true k r
  out="{\"changed\": $CHANGED, \"failed\": $FAILED, \"msg\": $(jq_safe "$MSG"), \"rc\": $RC"
  [ -n "$DEST" ] && out+=", \"dest\": $(jq_safe "$DEST")"
  [ -n "$KEY_DEST" ] && out+=", \"key_dest\": $(jq_safe "$KEY_DEST")"
  if [ ${#RESULTS[@]} -gt 0 ]; then
    out+=", \"results\": ["
    for r in "${RESULTS[@]}"; do
      $first || out+=", "
      first=false
      out+="$(jq_safe "$r")"
    done
    out+="]"
  fi
  [ -n "$STDOUT" ] && out+=", \"stdout\": $(jq_safe "$STDOUT")"
  [ -n "$STDERR" ] && out+=", \"stderr\": $(jq_safe "$STDERR")"
  out+=", \"invocation\": {\"module_args\": {"
  first=true
  for k in $_STR_KEYS $_LIST_KEYS $_BOOL_KEYS; do
    [ -n "${SUPPLIED[$k]:-}" ] || continue
    $first || out+=", "
    first=false
    if [[ "$_LIST_KEYS" == *" $k "* ]]; then
      out+="\"$k\": $(_json_list "${!k}")"
    elif [ "$k" = signed_by ]; then
      if [[ "$signed_by" == *"BEGIN PGP"* ]]; then out+="\"$k\": \"<inline key>\""; else out+="\"$k\": $(jq_safe "$signed_by")"; fi
    elif [[ "${!k}" == true || "${!k}" == false ]]; then
      out+="\"$k\": ${!k}"
    else
      out+="\"$k\": $(jq_safe "${!k}")"
    fi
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
_notyet=()
for _arg in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  _k="${_arg%%=*}"
  _v="${_arg#*=}"
  case "$_k" in
    exclude|include|inrelease_path|targets|trusted) _notyet+=("$_k") ;;
    _ansible_*) ;;
    *)
      if [[ "$_STR_KEYS$_LIST_KEYS$_BOOL_KEYS" == *" $_k "* ]]; then
        [[ "$_LIST_KEYS" == *" $_k "* ]] && _v="${_v// /}"
        printf -v "$_k" '%s' "$_v"
        SUPPLIED[$_k]=1
      else
        _unknown+=("$_k")
      fi
      ;;
  esac
done

# ---- Validate input (before any host access) ----
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

if [ ${#_unknown[@]} -gt 0 ]; then
  _u="${_unknown[*]}"
  fail "Unsupported parameter(s): ${_u// /, }"
fi
if [ ${#_notyet[@]} -gt 0 ]; then
  fail "${_notyet[0]} is not supported yet (see docs/COVERAGE.md)"
fi

[ -n "$name" ] || fail "name is required"
[[ "$name" =~ ^[A-Za-z0-9._+-]+$ ]] || fail "name must be letters, digits, '.', '_', '+' or '-' only; got '$name'"

case "$state" in
  present|absent) ;;
  *) fail "state must be one of: present, absent; got '$state'" ;;
esac
case "${use_sudo,,}" in
  auto) use_sudo=auto ;;
  true|yes) use_sudo=true ;;
  false|no) use_sudo=false ;;
  *) fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

for _b in $_BOOL_KEYS; do
  _v="${!_b}"
  [ -z "$_v" ] && continue
  _n="$(_norm_bool "$_v")"
  [ "$_n" = INVALID ] && fail "$_b must be a boolean (true/false/yes/no); got '$_v'"
  printf -v "$_b" '%s' "$_n"
done
if [ -n "$date_max_future" ]; then
  [[ "$date_max_future" =~ ^[0-9]+$ ]] || fail "date_max_future must be a non-negative integer; got '$date_max_future'"
  date_max_future="$((10#$date_max_future))"
fi
[[ "$mode" =~ ^0?[0-7]{3,4}$ ]] || fail "mode must be an octal file mode such as 0644; got '$mode'"

IFS=',' read -ra _types <<< "$types"
IFS=',' read -ra _uris <<< "$uris"
IFS=',' read -ra _suites <<< "$suites"
IFS=',' read -ra _components <<< "$components"
IFS=',' read -ra _archs <<< "$architectures"
IFS=',' read -ra _langs <<< "$languages"

if [ "$state" = present ]; then
  for _t in ${_types[@]+"${_types[@]}"}; do
    case "$_t" in
      deb|deb-src) ;;
      *) fail "types must be one of: deb, deb-src; got '$_t'" ;;
    esac
  done
  [ ${#_uris[@]} -gt 0 ] || fail "uris is required when state=present"
  [ ${#_suites[@]} -gt 0 ] || fail "suites is required when state=present"
fi
for _e in ${_uris[@]+"${_uris[@]}"}; do
  if ! [[ "$_e" =~ ^[a-z+]+://[^[:space:]]+$ ]] && ! [[ "$_e" == /* && ! "$_e" =~ [[:space:]] ]]; then
    fail "uris must be URLs like scheme://host/path or absolute paths; got '$_e'"
  fi
done
for _e in ${_suites[@]+"${_suites[@]}"} ${_components[@]+"${_components[@]}"} ${_archs[@]+"${_archs[@]}"} ${_langs[@]+"${_langs[@]}"}; do
  [[ "$_e" =~ ^[^[:space:]]+$ ]] || fail "suites/components/architectures/languages must be names without whitespace; got '$_e'"
done
if [ "$state" = present ]; then
  _flat=false
  for _e in "${_suites[@]}"; do [[ "$_e" == */ ]] && _flat=true; done
  if [ "$_flat" = true ] && [ ${#_components[@]} -gt 0 ]; then
    fail "components must be omitted when a suite is an exact path ending with '/'"
  elif [ "$_flat" = false ] && [ ${#_components[@]} -eq 0 ]; then
    fail "at least one component is required unless every suite is an exact path ending with '/'"
  fi
fi

# signed_by kind: inline key | URL | absolute path | fingerprint(s)
if [ -n "$signed_by" ]; then
  case "$signed_by" in
    *"BEGIN PGP PUBLIC KEY BLOCK"*) SB_KIND=inline ;;
    http://*|https://*) SB_KIND=url ;;
    /*) SB_KIND=path ;;
    *)
      [[ "$signed_by" =~ ^[0-9A-Fa-f!,]+$ ]] || fail "signed_by must be an absolute keyring path, a key URL (http/https), an inline armored key or fingerprint(s); got '${signed_by:0:60}'"
      SB_KIND=fingerprint
      ;;
  esac
fi

# ---- sudo ----
if [ "$use_sudo" = true ] || { [ "$use_sudo" = auto ] && [ "$(id -u)" -ne 0 ]; }; then
  command -v sudo >/dev/null 2>&1 || fail "sudo is required (use_sudo=$use_sudo, not root) but is not installed. Run as root or set use_sudo=false."
  SUDO_PREFIX="sudo -n"
fi

# run_root <cmd...>: privileged command (skipped in check mode)
run_root() {
  [ "${ANSIBLE_CHECK_MODE:-false}" = true ] && return 0
  local errf rc=0
  errf="$(mktemp)"
  # shellcheck disable=SC2086
  $SUDO_PREFIX "$@" >/dev/null 2>"$errf" || rc=$?
  STDERR+="$(cat "$errf")"
  rm -f "$errf"
  [ "$rc" -eq 0 ] || RC="$rc"
  return "$rc"
}

TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT

DEST="$SOURCES_DIR/$name.sources"

# ---- state=absent ----
if [ "$state" = absent ]; then
  for _f in "$DEST" "$KEYRINGS_DIR/$name.asc" "$KEYRINGS_DIR/$name.gpg"; do
    if [ -e "$_f" ]; then
      run_root rm -f "$_f" || fail "Failed to remove $_f: $STDERR"
      CHANGED=true
      RESULTS+=("Removed $_f")
    fi
  done
  if [ "$CHANGED" = true ]; then MSG="Repository $name removed"; else MSG="Repository $name already absent"; fi
  emit_result
fi

# ---- signing key -> keyring file (only inline keys and URLs are installed) ----
_sb_value="$signed_by"
if [ "$SB_KIND" = url ]; then
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --max-time 60 -o "$TMPD/key" -- "$signed_by" 2>"$TMPD/err" || fail "Failed to download signing key: $(cat "$TMPD/err")"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -T 60 -O "$TMPD/key" -- "$signed_by" 2>"$TMPD/err" || fail "Failed to download signing key: $(cat "$TMPD/err")"
  else
    fail "signed_by is a URL but neither curl nor wget is installed"
  fi
elif [ "$SB_KIND" = inline ]; then
  printf '%s\n' "$signed_by" > "$TMPD/key"
fi
if [ "$SB_KIND" = url ] || [ "$SB_KIND" = inline ]; then
  if grep -q "BEGIN PGP PUBLIC KEY BLOCK" "$TMPD/key"; then _ext=asc; else _ext=gpg; fi
  KEY_DEST="$KEYRINGS_DIR/$name.$_ext"
  _sb_value="$KEY_DEST"
  if ! cmp -s "$TMPD/key" "$KEY_DEST" 2>/dev/null; then
    [ -d "$KEYRINGS_DIR" ] || run_root install -d -m 0755 -o root -g root "$KEYRINGS_DIR" || fail "Failed to create $KEYRINGS_DIR: $STDERR"
    run_root install -m 0644 -o root -g root "$TMPD/key" "$KEY_DEST" || fail "Failed to install signing key $KEY_DEST: $STDERR"
    CHANGED=true
    RESULTS+=("Installed signing key $KEY_DEST")
  fi
fi

# ---- desired .sources content ----
_yn() { if [ "$1" = true ]; then echo yes; else echo no; fi; }
_join() { local IFS=' '; echo "$*"; }
content="Types: $(_join "${_types[@]}")"
content+=$'\n'"URIs: $(_join "${_uris[@]}")"
content+=$'\n'"Suites: $(_join "${_suites[@]}")"
[ ${#_components[@]} -gt 0 ] && content+=$'\n'"Components: $(_join "${_components[@]}")"
[ -n "$signed_by" ] && content+=$'\n'"Signed-By: $_sb_value"
[ ${#_archs[@]} -gt 0 ] && content+=$'\n'"Architectures: $(_join "${_archs[@]}")"
[ ${#_langs[@]} -gt 0 ] && content+=$'\n'"Languages: $(_join "${_langs[@]}")"
[ -n "$enabled" ] && content+=$'\n'"Enabled: $(_yn "$enabled")"
[ -n "$by_hash" ] && content+=$'\n'"By-Hash: $(_yn "$by_hash")"
[ -n "$check_date" ] && content+=$'\n'"Check-Date: $(_yn "$check_date")"
[ -n "$check_valid_until" ] && content+=$'\n'"Check-Valid-Until: $(_yn "$check_valid_until")"
[ -n "$date_max_future" ] && content+=$'\n'"Date-Max-Future: $date_max_future"
[ -n "$pdiffs" ] && content+=$'\n'"PDiffs: $(_yn "$pdiffs")"
[ -n "$allow_insecure" ] && content+=$'\n'"Allow-Insecure: $(_yn "$allow_insecure")"
[ -n "$allow_weak" ] && content+=$'\n'"Allow-Weak: $(_yn "$allow_weak")"
[ -n "$allow_downgrade_to_insecure" ] && content+=$'\n'"Allow-Downgrade-To-Insecure: $(_yn "$allow_downgrade_to_insecure")"
printf '%s\n' "$content" > "$TMPD/new"

_want_mode="$((8#$mode))"
_cur_mode=""
[ -f "$DEST" ] && _cur_mode="$((8#$(stat -c %a "$DEST" 2>/dev/null || echo 0)))"
if [ ! -f "$DEST" ] || ! cmp -s "$TMPD/new" "$DEST" || [ "$_cur_mode" != "$_want_mode" ]; then
  [ -d "$SOURCES_DIR" ] || run_root install -d -m 0755 -o root -g root "$SOURCES_DIR" || fail "Failed to create $SOURCES_DIR: $STDERR"
  run_root install -m "$mode" -o root -g root "$TMPD/new" "$DEST" || fail "Failed to write $DEST: $STDERR"
  CHANGED=true
  RESULTS+=("Wrote $DEST")
fi

if [ "$CHANGED" = true ]; then
  MSG="Repository $name configured"
  [ "${ANSIBLE_CHECK_MODE:-false}" = true ] && MSG="check mode: repository $name would be configured"
else
  MSG="Repository $name already in desired state"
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
