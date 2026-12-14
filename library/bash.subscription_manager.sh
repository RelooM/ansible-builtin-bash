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
# ansible-module: bash.subscription_manager
# description: Registers/unregisters a system with Red Hat Subscription Management — pure Bash.
#   Callable as `bash.subscription_manager:` in Ansible playbooks. Mirrors
#   community.general.redhat_subscription (subset, see docs/COVERAGE.md).
#   Calls sudo -n internally when running as non-root (every subscription-manager
#   call goes through it, including the read-only identity/list/release --show).
# options:
#   state: present (default; register) | absent (unregister)
#   username, password: credentials. password is REFUSED when the module runs
#     through sudo (it would be visible in ps and sudo logs): use activationkey+org_id.
#   activationkey, org_id: key based registration
#   auto_attach: bool;  force_register: bool (unregister first);  release: str
#   pool_ids: list of "<id>" or "<id>:<quantity>" to attach
#   server_hostname: host[:port] -> register --serverurl=https://host[:port]/subscription
#   use_sudo: auto (default) | true | false
#   Rejected with "<option> is not supported yet (see docs/COVERAGE.md)":
#   token, server_insecure, server_prefix, server_port, rhsm_baseurl, rhsm_repo_ca_cert,
#   server_proxy_hostname, server_proxy_scheme, server_proxy_port, server_proxy_user,
#   server_proxy_password, environment, consumer_type, consumer_name, consumer_id, syspurpose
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

MODULE_NAME="bash.subscription_manager"
CHANGED=false
FAILED=false
MSG=""
RC=0
RESULTS=()
SUDO_PREFIX=""
declare -A SUPPLIED=()

state="present"
username=""
password=""
activationkey=""
org_id=""
auto_attach=false
force_register=false
release=""
pool_ids=""
server_hostname=""
use_sudo="auto"

_STR_KEYS=" state username password activationkey org_id release pool_ids server_hostname use_sudo "
_BOOL_KEYS=" auto_attach force_register "

jq_safe() {
  local s="$1" LC_ALL=C
  # never echo secrets
  [ -n "$password" ] && s="${s//"$password"/********}"
  [ -n "$activationkey" ] && s="${s//"$activationkey"/********}"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}

emit_result() {
  local out first=true k r
  out="{\"changed\": $CHANGED, \"failed\": $FAILED, \"msg\": $(jq_safe "$MSG"), \"rc\": $RC"
  if [ ${#RESULTS[@]} -gt 0 ]; then
    out+=", \"results\": ["
    for r in "${RESULTS[@]}"; do
      $first || out+=", "
      first=false
      out+="$(jq_safe "$r")"
    done
    out+="]"
  fi
  out+=", \"invocation\": {\"module_args\": {"
  first=true
  for k in $_STR_KEYS $_BOOL_KEYS; do
    [ -n "${SUPPLIED[$k]:-}" ] || continue
    $first || out+=", "
    first=false
    case "$k" in
      password|activationkey) out+="\"$k\": \"********\"" ;;
      auto_attach|force_register) if [[ "${!k}" == true || "${!k}" == false ]]; then out+="\"$k\": ${!k}"; else out+="\"$k\": $(jq_safe "${!k}")"; fi ;;
      *) out+="\"$k\": $(jq_safe "${!k}")" ;;
    esac
  done
  out+="}}}"
  printf '%s\n' "$out" >>"$_bm_res"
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
    token|server_insecure|server_prefix|server_port|rhsm_baseurl|rhsm_repo_ca_cert|server_proxy_hostname|\
    server_proxy_scheme|server_proxy_port|server_proxy_user|server_proxy_password|environment|\
    consumer_type|consumer_name|consumer_id|syspurpose)
      _notyet+=("$_k") ;;
    _ansible_*) ;;
    *)
      if [[ "$_STR_KEYS$_BOOL_KEYS" == *" $_k "* ]]; then
        printf -v "$_k" '%s' "$_v"
        SUPPLIED[$_k]=1
      else
        _unknown+=("$_k")
      fi
      ;;
  esac
done

# ---- Validate input (before any host access) ----
if [ ${#_unknown[@]} -gt 0 ]; then
  _u="${_unknown[*]}"
  fail "Unsupported parameter(s): ${_u// /, }"
fi
if [ ${#_notyet[@]} -gt 0 ]; then
  fail "${_notyet[0]} is not supported yet (see docs/COVERAGE.md)"
fi

case "$state" in
  present|absent) ;;
  *) fail "state must be one of: present, absent; got '$state'" ;;
esac
case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac
for _b in $_BOOL_KEYS; do
  case "${!_b,,}" in
    true|yes|on|1) printf -v "$_b" true ;;
    false|no|off|0|"") printf -v "$_b" false ;;
    *) fail "$_b must be a boolean (true/false/yes/no); got '${!_b}'" ;;
  esac
done
for _b in username password activationkey org_id release pool_ids server_hostname; do
  case "${!_b}" in
    *$'\n'*) fail "$_b must be a single line without newlines" ;;
  esac
done

if [ "$state" = present ]; then
  if [ -n "$activationkey" ]; then
    [ "$force_register" != true ] || [ -n "$org_id" ] || fail "activationkey requires org_id"
  elif [ "$force_register" = true ]; then
    [ -n "$username" ] || fail "username is required when force_register=true (unless activationkey is set)"
    [ -n "$password" ] || fail "password is required when force_register=true (unless activationkey is set)"
  fi
fi

_pools=()
if [ -n "$pool_ids" ]; then
  IFS=',' read -ra _items <<< "$pool_ids"
  for _i in "${_items[@]}"; do
    _i="${_i#"${_i%%[![:space:]]*}"}"; _i="${_i%"${_i##*[![:space:]]}"}"
    [ -z "$_i" ] && continue
    [[ "$_i" =~ ^[0-9A-Za-z]+(:[0-9]+)?$ ]] || fail "pool_ids must be pool ids or id:quantity without whitespace; got '$_i'"
    _pools+=("$_i")
  done
fi

if [ -n "$release" ]; then
  [[ "$release" =~ ^[0-9A-Za-z.]+$ ]] || fail "release must be a version such as 9, 9.2 or 7Server; got '$release'"
fi

if [ -n "$server_hostname" ]; then
  _re='^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$'
  _sh_host="$server_hostname"; _sh_port=""
  case "$server_hostname" in *:*) _sh_host="${server_hostname%:*}"; _sh_port="${server_hostname##*:}" ;; esac
  [[ "$_sh_host" =~ $_re ]] || fail "server_hostname must be a valid hostname (RFC 1123) with optional :port; got '$server_hostname'"
  if [ -n "$_sh_port" ]; then
    { [[ "$_sh_port" =~ ^[0-9]{1,5}$ ]] && [ "$((10#$_sh_port))" -ge 1 ] && [ "$((10#$_sh_port))" -le 65535 ]; } || fail "server_hostname port must be 1-65535; got '$_sh_port'"
  fi
fi

# ---- sudo (always -n) ----
if [ "$use_sudo" = true ] || { [ "$use_sudo" = auto ] && [ "$(id -u)" -ne 0 ]; }; then
  command -v sudo >/dev/null 2>&1 || fail "sudo is required (use_sudo=$use_sudo, not root) but is not installed. Run as root or set use_sudo=false."
  SUDO_PREFIX="sudo -n"
fi
command -v subscription-manager >/dev/null 2>&1 || fail "The 'subscription-manager' command is required but not found on this system."

# sm <args...>: run subscription-manager (via sudo -n); output in SM_OUT, rc returned
SM_OUT=""
sm() {
  local rc=0
  # shellcheck disable=SC2086
  SM_OUT="$($SUDO_PREFIX subscription-manager "$@" 2>&1)" || rc=$?
  return "$rc"
}
# sm_fail <what>: abort with the (masked) tool output
sm_fail() { RC=1; fail "subscription-manager $1 failed: ${SM_OUT:-no output}"; }

check=false
[ "${ANSIBLE_CHECK_MODE:-false}" = true ] && check=true

registered=false
sm identity && registered=true

# ---- state=absent ----
if [ "$state" = absent ]; then
  if [ "$registered" = false ]; then MSG="System already unregistered."; emit_result; fi
  if [ "$check" = false ]; then sm unregister || sm_fail unregister; fi
  CHANGED=true
  MSG="System unregistered from RHSM."
  emit_result
fi

# ---- state=present ----
if [ "$registered" = false ] || [ "$force_register" = true ]; then
  reg=()
  if [ -n "$activationkey" ]; then
    [ -n "$org_id" ] || fail "org_id is required when using activationkey."
    reg=("--activationkey=$activationkey" "--org=$org_id")
  else
    { [ -n "$username" ] && [ -n "$password" ]; } || fail "username and password are required unless activationkey is supplied."
    if [ -n "$SUDO_PREFIX" ]; then
      fail "password authentication is refused when subscription-manager runs through sudo: --password would be visible in the process list and sudo logs. Use activationkey + org_id, or run the module as root (use_sudo=false)."
    fi
    reg=("--username=$username" "--password=$password")
    [ -n "$org_id" ] && reg+=("--org=$org_id")
  fi
  [ -n "$server_hostname" ] && reg+=("--serverurl=https://$server_hostname/subscription")
  [ "$auto_attach" = true ] && reg+=(--auto-attach)

  if [ "$check" = true ]; then
    CHANGED=true
    MSG="System would be registered with RHSM (check mode)."
    emit_result
  fi
  if [ "$registered" = true ]; then
    sm unregister || sm_fail unregister
    RESULTS+=("Unregistered (force_register)")
  fi
  sm register "${reg[@]}" || sm_fail register
  CHANGED=true
  RESULTS+=("Registered")
  registered=true
fi

# ---- pools ----
if [ ${#_pools[@]} -gt 0 ]; then
  sm list --consumed || sm_fail "list --consumed"
  consumed="$SM_OUT"
  for _p in "${_pools[@]}"; do
    _id="${_p%%:*}"
    if grep -qE "^[[:space:]]*Pool ID:[[:space:]]*$_id[[:space:]]*$" <<< "$consumed"; then
      RESULTS+=("Pool already attached: $_id")
      continue
    fi
    att=(attach "--pool=$_id")
    case "$_p" in *:*) att+=("--quantity=${_p#*:}") ;; esac
    if [ "$check" = true ]; then CHANGED=true; continue; fi
    sm "${att[@]}" || sm_fail "attach $_id"
    CHANGED=true
    RESULTS+=("Attached pool $_id")
  done
fi

# ---- release ----
if [ -n "$release" ]; then
  sm release --show || sm_fail "release --show"
  cur_rel="$(sed -n 's/^Release:[[:space:]]*//p' <<< "$SM_OUT")"
  if [ "$cur_rel" != "$release" ]; then
    if [ "$check" = false ]; then sm release "--set=$release" || sm_fail "release --set"; fi
    CHANGED=true
    RESULTS+=("Release set to $release")
  fi
fi

if [ "$CHANGED" = true ]; then MSG="Subscription state updated."; else MSG="System already registered."; fi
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
