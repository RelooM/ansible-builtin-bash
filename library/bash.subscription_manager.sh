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
# description: Manage Red Hat Subscription Manager registration — pure Bash
#   replacement for community.general.redhat_subscription. Registers/unregisters
#   with RHSM, optionally attaches pools, sets release, and enables repos. Calls
#   sudo -n internally when running as non-root. No reliance on Ansible become.
# options:
#   state:
#     description: present = register (and optionally attach/repos/release), absent = unregister.
#     required: false
#     type: str
#     default: "present"
#     choices: ["present", "absent"]
#   username:
#     description: RHSM account username (for password-based registration).
#     required: false
#     type: str
#   password:
#     description: RHSM account password.
#     required: false
#     type: str
#   activationkey:
#     description: Activation key (used with org_id instead of user/pass).
#     required: false
#     type: str
#   org_id:
#     description: Organization ID (required with activationkey, optional otherwise).
#     required: false
#     type: str
#   pool:
#     description: Pool ID to attach (comma-separated list supported).
#     required: false
#     type: str
#   auto_attach:
#     description: Auto-attach compatible subscriptions.
#     required: false
#     type: bool
#     default: false
#   release:
#     description: Set the OS release version (e.g. 9.2).
#     required: false
#     type: str
#   repos:
#     description: Comma-separated list of repo ids to enable.
#     required: false
#     type: str
#   server_hostname:
#     description: Subscription server hostname.
#     required: false
#     type: str
#   force_register:
#     description: Re-register even if already registered.
#     required: false
#     type: bool
#     default: false
#   use_sudo:
#     description: Sudo policy — auto (sudo -n when non-root), true (force), false (never).
#     required: false
#     type: str
#     default: "auto"
#
# Output (stdout): single JSON object with changed/failed/msg/rc/invocation.args.
set -uo pipefail

MODULE_NAME="bash.subscription_manager"
CHANGED=false
FAILED=false
MSG=""
RC=0
STATE="present"
USERNAME=""
PASSWORD=""
ACTIVATIONKEY=""
ORG_ID=""
POOL=""
AUTO_ATTACH=false
RELEASE=""
REPOS=""
SERVER_HOSTNAME=""
FORCE_REGISTER=false
SERVER_INSECURE=false # accepted, not implemented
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
  out+="\"state\": $(jq_safe "$STATE")"
  out+=",\"username\": $(jq_safe "$USERNAME")"
  out+=",\"activationkey\": $(jq_safe "$ACTIVATIONKEY")"
  out+=",\"org_id\": $(jq_safe "$ORG_ID")"
  out+=",\"pool\": $(jq_safe "$POOL")"
  out+=",\"auto_attach\": $(jq_bool "$AUTO_ATTACH")"
  out+=",\"release\": $(jq_safe "$RELEASE")"
  out+=",\"repos\": $(jq_safe "$REPOS")"
  out+=",\"server_hostname\": $(jq_safe "$SERVER_HOSTNAME")"
  out+=",\"force_register\": $(jq_bool "$FORCE_REGISTER")"
  out+=",\"use_sudo\": $(jq_safe "$USE_SUDO")"
  out+="}}"
  out+="}"
  printf '%s\n' "$out"
  [ "$FAILED" = true ] && exit 1
  exit 0
}

# Same mapping as before validation existed: only 1/yes/true/True/TRUE are true
# (so 'on', 'Yes', 'YES' stay false); other recognisable booleans are false; garbage is INVALID.
_norm_bool() {
  case "$1" in 1|yes|true|True|TRUE) echo true; return ;; esac
  case "${1,,}" in false|no|off|on|yes|true|0) echo false;; *) echo INVALID;; esac
}

# ---- Parse arguments (positional key=value) ----
for arg in "$@"; do
  case "$arg" in
    *=*) key="${arg%%=*}"; val="${arg#*=}" ;;
    *) continue ;;
  esac
  case "$key" in
    state) STATE="$val" ;;
    username) USERNAME="$val" ;;
    password) PASSWORD="$val" ;;
    activationkey) ACTIVATIONKEY="$val" ;;
    org_id) ORG_ID="$val" ;;
    pool) POOL="$val" ;;
    auto_attach) AUTO_ATTACH="$val" ;;
    release) RELEASE="$val" ;;
    repos) REPOS="$val" ;;
    server_hostname) SERVER_HOSTNAME="$val" ;;
    force_register) FORCE_REGISTER="$val" ;;
    server_insecure) SERVER_INSECURE="$val" ;; # accepted, not implemented
    use_sudo) USE_SUDO="$val" ;;
  esac
done

# ---- Validate input (before any host access) ----
_unknown=""
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  case "${_a%%=*}" in
    state|username|password|activationkey|org_id|pool|auto_attach|release|repos|server_hostname|force_register|use_sudo) ;;
    server_insecure) ;; # accepted, not implemented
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

for _b in AUTO_ATTACH FORCE_REGISTER SERVER_INSECURE; do
  _v="${!_b}"
  [ -n "$_v" ] || _v=false
  _n=$(_norm_bool "$_v")
  if [ "$_n" = INVALID ]; then
    _p="${_b,,}"
    FAILED=true; MSG="$_p must be a boolean (true/false/yes/no); got '$_v'"; emit_result
  fi
  printf -v "$_b" '%s' "$_n"
done

for _b in USERNAME PASSWORD ACTIVATIONKEY ORG_ID POOL RELEASE REPOS SERVER_HOSTNAME; do
  case "${!_b}" in
    *$'\n'*) FAILED=true; MSG="${_b,,} must be a single line without newlines"; emit_result ;;
  esac
done

if [ "$STATE" = present ]; then
  if [ -n "$ACTIVATIONKEY" ]; then
    # Without force_register an already-registered host never registers, so the
    # org_id requirement is enforced later (after the registered check).
    if [ "$FORCE_REGISTER" = true ]; then
      [ -n "$ORG_ID" ] || { FAILED=true; MSG="activationkey requires org_id"; emit_result; }
    fi
  elif [ "$FORCE_REGISTER" = true ]; then
    # Credentials are only needed when a registration will happen. Without
    # force_register an already-registered host just reconciles release/repos,
    # so the requirement is enforced later (after the registered check).
    [ -n "$USERNAME" ] || { FAILED=true; MSG="username is required when force_register=true (unless activationkey is set)"; emit_result; }
    [ -n "$PASSWORD" ] || { FAILED=true; MSG="password is required when force_register=true (unless activationkey is set)"; emit_result; }
  fi
fi

for _b in POOL REPOS; do
  if [ -n "${!_b}" ]; then
    IFS=',' read -ra _items <<< "${!_b}"
    for _i in "${_items[@]}"; do
      _i="${_i#"${_i%%[![:space:]]*}"}"; _i="${_i%"${_i##*[![:space:]]}"}"
      case "$_i" in
        *[[:space:]]*) FAILED=true; MSG="${_b,,} must be a comma-separated list of items without whitespace; got '${!_b}'"; emit_result ;;
      esac
    done
  fi
done

if [ -n "$RELEASE" ]; then
  _re='^[0-9A-Za-z.]+$'
  [[ "$RELEASE" =~ $_re ]] || { FAILED=true; MSG="release must be a version such as 9, 9.2 or 7Server; got '$RELEASE'"; emit_result; }
fi

if [ -n "$SERVER_HOSTNAME" ]; then
  _re='^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$'
  _sh_host="${SERVER_HOSTNAME%:*}"; _sh_port=""
  case "$SERVER_HOSTNAME" in *:*) _sh_port="${SERVER_HOSTNAME##*:}" ;; *) _sh_host="$SERVER_HOSTNAME" ;; esac
  [[ "$_sh_host" =~ $_re ]] || { FAILED=true; MSG="server_hostname must be a valid hostname (RFC 1123) with optional :port; got '$SERVER_HOSTNAME'"; emit_result; }
  if [ -n "$_sh_port" ]; then
    { [[ "$_sh_port" =~ ^[0-9]{1,5}$ ]] && [ "$((10#$_sh_port))" -ge 1 ] && [ "$((10#$_sh_port))" -le 65535 ]; } || { FAILED=true; MSG="server_hostname port must be 1-65535; got '$SERVER_HOSTNAME'"; emit_result; }
  fi
fi

detect_sudo

if ! command_exists subscription-manager; then
  FAILED=true; MSG="The 'subscription-manager' command is required but not found on this system."; emit_result
fi

# Is the system currently registered?
registered=false
if $SUDO_PREFIX subscription-manager status >/dev/null 2>&1; then
  registered=true
fi

# =====================================================================
# State: absent — unregister
# =====================================================================
if [ "$STATE" = "absent" ]; then
  if [ "$registered" = "false" ]; then
    CHANGED=false; MSG="System already unregistered."; emit_result
  fi
  run_cmd $SUDO_PREFIX subscription-manager unregister
  if [ "$RUN_RC" -ne 0 ]; then
    FAILED=true; RC="$RUN_RC"; MSG="subscription-manager unregister failed: $RUN_STDOUT"; emit_result
  fi
  CHANGED=true; MSG="System unregistered from RHSM."; emit_result
fi

# =====================================================================
# State: present — register (+ optional attach/repos/release)
# =====================================================================
if [ "$registered" = "true" ] && [ "$FORCE_REGISTER" = "false" ]; then
  CHANGED=false; MSG="System already registered."
  # Still reconcile release/repos if requested.
  changed_any=false
  if [ -n "$RELEASE" ]; then
    cur_rel="$($SUDO_PREFIX subscription-manager release --show 2>/dev/null | sed -n 's/.*:[[:space:]]*//p')"
    if [ "$cur_rel" != "$RELEASE" ]; then
      if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
        changed_any=true
      else
        $SUDO_PREFIX subscription-manager release --set="$RELEASE" >/dev/null 2>&1 && changed_any=true
      fi
    fi
  fi
  if [ -n "$REPOS" ]; then
    IFS=',' read -ra repo_list <<< "$REPOS"
    for r in "${repo_list[@]}"; do
      r="$(printf '%s' "$r" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
      [ -z "$r" ] && continue
      cur="$($SUDO_PREFIX subscription-manager repos --list-enabled 2>/dev/null | awk -F': ' "/Repo ID:/{print \$2}")"
      if ! printf '%s\n' "$cur" | grep -qx "$r"; then
        if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
          changed_any=true
        else
          $SUDO_PREFIX subscription-manager repos --enable="$r" >/dev/null 2>&1 && changed_any=true
        fi
      fi
    done
  fi
  [ "$changed_any" = "true" ] && CHANGED=true
  emit_result
fi

# Decide credentials form: activationkey+org OR username+password.
if [ -n "$ACTIVATIONKEY" ]; then
  if [ -z "$ORG_ID" ]; then
    FAILED=true; MSG="org_id is required when using activationkey."; emit_result
  fi
  reg_args=(--activationkey="$ACTIVATIONKEY" --org="$ORG_ID")
  [ -n "$SERVER_HOSTNAME" ] && reg_args+=(--serverurl="https://$SERVER_HOSTNAME/subscription")
  [ "$AUTO_ATTACH" = "true" ] && reg_args+=(--auto-attach)
else
  if [ -z "$USERNAME" ] || [ -z "$PASSWORD" ]; then
    FAILED=true; MSG="username and password are required unless activationkey is supplied."; emit_result
  fi
  reg_args=(--username="$USERNAME" --password="$PASSWORD")
  [ -n "$ORG_ID" ] && reg_args+=(--org="$ORG_ID")
  [ -n "$SERVER_HOSTNAME" ] && reg_args+=(--serverurl="https://$SERVER_HOSTNAME/subscription")
  [ "$AUTO_ATTACH" = "true" ] && reg_args+=(--auto-attach)
fi

if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
  CHANGED=true; MSG="System would be registered with RHSM (check mode)."; emit_result
fi

if [ "$FORCE_REGISTER" = "true" ] && [ "$registered" = "true" ]; then
  $SUDO_PREFIX subscription-manager unregister >/dev/null 2>&1 || true
fi

run_cmd $SUDO_PREFIX subscription-manager register "${reg_args[@]}"
if [ "$RUN_RC" -ne 0 ]; then
  FAILED=true; RC="$RUN_RC"; MSG="subscription-manager register failed: $RUN_STDOUT"; emit_result
fi
CHANGED=true; MSG="System registered with RHSM."

# Attach a specific pool if requested.
if [ -n "$POOL" ]; then
  IFS=',' read -ra pool_list <<< "$POOL"
  for p in "${pool_list[@]}"; do
    p="$(printf '%s' "$p" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [ -z "$p" ] && continue
    $SUDO_PREFIX subscription-manager attach --pool="$p" >/dev/null 2>&1 || true
  done
fi

# Set release if requested.
if [ -n "$RELEASE" ]; then
  $SUDO_PREFIX subscription-manager release --set="$RELEASE" >/dev/null 2>&1 || true
fi

# Enable repos if requested.
if [ -n "$REPOS" ]; then
  IFS=',' read -ra repo_list <<< "$REPOS"
  for r in "${repo_list[@]}"; do
    r="$(printf '%s' "$r" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [ -z "$r" ] && continue
    $SUDO_PREFIX subscription-manager repos --enable="$r" >/dev/null 2>&1 || true
  done
fi

emit_result
