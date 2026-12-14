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
# ansible-module: bash.user
# description: Manage users on Linux systems
# options:
#   name:
#     description: Username
#     required: true
#     type: str
#   state:
#     description: Whether the user should be present or absent
#     required: false
#     type: str
#     default: present
#     choices: [present, absent]
#   uid:
#     description: User ID
#     required: false
#     type: int
#   group:
#     description: Primary group name or GID
#     required: false
#     type: str
#   groups:
#     description: Supplementary group names (comma-separated)
#     required: false
#     type: list
#   home:
#     description: Home directory path
#     required: false
#     type: str
#   shell:
#     description: Login shell path
#     required: false
#     type: str
#   system:
#     description: Create as a system user
#     required: false
#     type: bool
#     default: false
#   comment:
#     description: GECOS field (full name, etc.)
#     required: false
#     type: str
#   password:
#     description: Pre-hashed password (crypt string); applied with chpasswd -e, compared with the shadow hash
#     required: false
#     type: str
#   remove:
#     description: Remove home directory and mail spool on state=absent
#     required: false
#     type: bool
#     default: false
#   create_home:
#     description: Create home directory for new users
#     required: false
#     type: bool
#     default: true
#   move_home:
#     description: Move home directory when changing home path
#     required: false
#     type: bool
#     default: false
#   non_unique:
#     description: Allow non-unique UID (only applies when uid is specified)
#     required: false
#     type: bool
#     default: false
#   skeleton:
#     description: Skeleton directory for new home
#     required: false
#     type: str
#   force:
#     description: Force removal even if user is logged in
#     required: false
#     type: bool
#     default: false
#   append:
#     description: Append to supplementary groups (don't replace)
#     required: false
#     type: bool
#     default: false
#   use_sudo:
#     description: Whether to use sudo (auto: use if not root)
#     required: false
#     type: str
#     default: auto
#     choices: [auto, true, false]
# Aliases: user (name), createhome (create_home).
# Not supported yet (fail with a message): authorization, expires, generate_ssh_key, hidden, local,
# login_class, password_expire_*, password_lock, profile, role, seuser, ssh_key_*, uid_max, uid_min,
# umask, update_password.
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
MODULE_NAME="bash.user"
CHANGED=false
FAILED=false
MSG=""
RESULTS=()
STDOUT=""
STDERR=""

# ---- Default state vars ----
name=""
state="present"
uid=""
group=""
groups=""
home=""
shell=""
system=false
comment=""
password=""
remove=false
create_home=true
move_home=false
non_unique=false
skeleton=""
force=false
append=false
use_sudo="auto"

# ---- Helper: JSON-safe string quoting ----
jq_safe() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}

# ---- Helper: emit JSON result and exit ----
emit_result() {
  local out
  out="{"
  out+="\"changed\": $CHANGED,"
  out+="\"failed\": $FAILED,"
  out+="\"msg\": $(jq_safe "$MSG")"
  out+=",\"rc\": 0"

  if [ ${#RESULTS[@]} -gt 0 ]; then
    out+=",\"results\": ["
    local first=true
    for r in "${RESULTS[@]}"; do
      $first || out+=", "
      first=false
      out+=$(jq_safe "$r")
    done
    out+="]"
  fi

  if [ -n "$STDOUT" ]; then
    out+=",\"stdout\": $(jq_safe "$STDOUT")"
  fi
  if [ -n "$STDERR" ]; then
    out+=",\"stderr\": $(jq_safe "$STDERR")"
  fi

  out+=",\"invocation\": {\"module_args\": {"
  local first=true
  # name
  [ -n "$name" ] && { $first || out+=", "; first=false; out+="\"name\": $(jq_safe "$name")"; }
  # state
  [ -n "$state" ] && { $first || out+=", "; first=false; out+="\"state\": $(jq_safe "$state")"; }
  # uid
  if [ -n "$uid" ]; then
    $first || out+=", "; first=false
    out+="\"uid\": $(jq_safe "$uid")"
  fi
  # group
  if [ -n "$group" ]; then
    $first || out+=", "; first=false
    out+="\"group\": $(jq_safe "$group")"
  fi
  # groups
  if [ -n "$groups" ]; then
    $first || out+=", "; first=false
    out+="\"groups\": $(jq_safe "$groups")"
  fi
  # home
  if [ -n "$home" ]; then
    $first || out+=", "; first=false
    out+="\"home\": $(jq_safe "$home")"
  fi
  # shell
  if [ -n "$shell" ]; then
    $first || out+=", "; first=false
    out+="\"shell\": $(jq_safe "$shell")"
  fi
  # system
  $first || out+=", "; first=false
  if [ "$system" = true ]; then out+="\"system\": true"; else out+="\"system\": false"; fi
  # comment
  if [ -n "$comment" ]; then
    $first || out+=", "; first=false
    out+="\"comment\": $(jq_safe "$comment")"
  fi
  # password (secret: always masked)
  if [ -n "$password" ]; then
    $first || out+=", "; first=false
    out+="\"password\": \"********\""
  fi
  # remove
  $first || out+=", "; first=false
  if [ "$remove" = true ]; then out+="\"remove\": true"; else out+="\"remove\": false"; fi
  # create_home
  $first || out+=", "; first=false
  if [ "$create_home" = true ]; then out+="\"create_home\": true"; else out+="\"create_home\": false"; fi
  # move_home
  $first || out+=", "; first=false
  if [ "$move_home" = true ]; then out+="\"move_home\": true"; else out+="\"move_home\": false"; fi
  # non_unique
  $first || out+=", "; first=false
  if [ "$non_unique" = true ]; then out+="\"non_unique\": true"; else out+="\"non_unique\": false"; fi
  # skeleton
  if [ -n "$skeleton" ]; then
    $first || out+=", "; first=false
    out+="\"skeleton\": $(jq_safe "$skeleton")"
  fi
  # force
  $first || out+=", "; first=false
  if [ "$force" = true ]; then out+="\"force\": true"; else out+="\"force\": false"; fi
  # append
  $first || out+=", "; first=false
  if [ "$append" = true ]; then out+="\"append\": true"; else out+="\"append\": false"; fi
  # use_sudo
  $first || out+=", "; first=false
  out+="\"use_sudo\": $(jq_safe "$use_sudo")"
  out+="}}}"

  echo "$out" >>"$_bm_res"
  if [ "$FAILED" = true ]; then exit 1; fi
  exit 0
}

# ---- Helper: check command existence ----
command_exists() {
  command -v "$1" >/dev/null 2>&1
}

# ---- Helper: detect sudo prefix ----
detect_sudo() {
  SUDO_PREFIX=""
  case "$use_sudo" in
    auto)
      if [ "$(id -u)" -ne 0 ]; then
        if command_exists sudo; then
          SUDO_PREFIX="sudo -n"
        else
          FAILED=true
          MSG="Running as non-root but sudo is not available."
          emit_result
        fi
      fi
      ;;
    true)
      if command_exists sudo; then
        SUDO_PREFIX="sudo -n"
      else
        FAILED=true
        MSG="use_sudo=true but sudo is not installed."
        emit_result
      fi
      ;;
  esac
  # use_sudo=false → SUDO_PREFIX stays empty
}

# ---- Helper: run command with capture ----
# Uses global RC variable to avoid set -e trap
run_cmd() {
  local args=()
  # Check mode: every run_cmd call changes the system, so skip it.
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
    STDOUT=""; STDERR=""; RC=0
    return 0
  fi
  if [ -n "$SUDO_PREFIX" ]; then
    # shellcheck disable=SC2086
    args+=($SUDO_PREFIX)
  fi
  args+=("$@")

  set +e
  local tmp_stderr
  tmp_stderr=$(mktemp)
  STDOUT=$( "${args[@]}" 2>"$tmp_stderr" )
  local rc=$?
  STDERR=$(cat "$tmp_stderr")
  rm -f "$tmp_stderr"
  RC=$rc
  return 0
}

# ---- Helper: boolean parsing ----
bool_true() {
  case "$1" in
    1|yes|true|True|TRUE) return 0 ;;
    *) return 1 ;;
  esac
}

# ---- Helper: get current user info (returns via CURRENT_* globals) ----
get_current_user() {
  if getent passwd "$name" >/dev/null 2>&1; then
    # Parse: username:password:uid:gid:gecos:home:shell
    local entry
    entry=$(getent passwd "$name")
    CURRENT_UID=$(echo "$entry" | cut -d: -f3)
    CURRENT_GID=$(echo "$entry" | cut -d: -f4)
    CURRENT_COMMENT=$(echo "$entry" | cut -d: -f5)
    CURRENT_HOME=$(echo "$entry" | cut -d: -f6)
    CURRENT_SHELL=$(echo "$entry" | cut -d: -f7)
    CURRENT_PRIMARY_GROUP_NAME=$(getent group "$CURRENT_GID" 2>/dev/null | cut -d: -f1)
    # Get supplementary groups
    CURRENT_GROUPS=$(id -Gn "$name" 2>/dev/null || echo "")
  else
    CURRENT_UID=""
    CURRENT_GID=""
    CURRENT_COMMENT=""
    CURRENT_HOME=""
    CURRENT_SHELL=""
    CURRENT_PRIMARY_GROUP_NAME=""
    CURRENT_GROUPS=""
  fi
}

# ---- Helpers for idempotence ----
# GID of a group given by name or number (empty if unknown).
gid_of() {
  if [[ "$1" =~ ^[0-9]+$ ]]; then echo "$((10#$1))"; else getent group "$1" 2>/dev/null | cut -d: -f3; fi
}
# Group name for a name or number (the input if unknown).
gname_of() {
  local n
  if [[ "$1" =~ ^[0-9]+$ ]]; then n=$(getent group "$1" 2>/dev/null | cut -d: -f1); echo "${n:-$1}"; else echo "$1"; fi
}
# Sorted unique lines from the comma/space separated words on stdin.
norm_set() { tr ', ' '\n\n' | grep . | sort -u; }
# 0 when the user's current groups already satisfy groups= (append: superset; else exact set, primary group implied).
groups_match() {
  local want="" g cur
  IFS=',' read -r -a _gl2 <<< "$groups"
  for g in "${_gl2[@]}"; do want+="$(gname_of "$g")"$'\n'; done
  cur="$(printf '%s\n' "$CURRENT_GROUPS" | norm_set)"
  if [ "$append" = true ]; then
    want="$(printf '%s' "$want" | norm_set)"
    [ -z "$(comm -23 <(printf '%s\n' "$want") <(printf '%s\n' "$cur"))" ]
  else
    want="$(printf '%s\n%s\n' "$want" "$CURRENT_PRIMARY_GROUP_NAME" | norm_set)"
    [ "$want" = "$cur" ]
  fi
}
# Current password hash (reading shadow needs root; empty when unreadable).
current_hash() { $SUDO_PREFIX getent shadow "$name" 2>/dev/null | cut -d: -f2; }
# Apply the hash with chpasswd -e (hash goes through stdin, never argv/ps).
set_password() {
  if [ "${ANSIBLE_CHECK_MODE:-false}" != true ]; then
    local err
    err=$(printf '%s:%s\n' "$name" "$password" | $SUDO_PREFIX chpasswd -e 2>&1 >/dev/null) || {
      FAILED=true; MSG="Failed to set password for $name: ${err}"; emit_result; }
  fi
  RESULTS+=("Set password for $name")
  CHANGED=true
}

# ---- Aliases and options not supported yet (see docs/COVERAGE.md) ----
_args=()
for _a in "$@"; do
  case "${_a%%=*}" in
    user) _a="name=${_a#*=}" ;;
    createhome) _a="create_home=${_a#*=}" ;;
    authorization|expires|generate_ssh_key|hidden|local|login_class|password_expire_account_disable|password_expire_max|password_expire_min|password_expire_warn|password_lock|profile|role|seuser|ssh_key_bits|ssh_key_comment|ssh_key_file|ssh_key_passphrase|ssh_key_type|uid_max|uid_min|umask|update_password)
      FAILED=true; MSG="${_a%%=*} is not supported yet (see docs/COVERAGE.md)"; emit_result ;;
  esac
  _args+=("$_a")
done
set -- ${_args[@]+"${_args[@]}"}

# ---- Argument parsing ----
for arg in "$@"; do
  case "${arg}" in
    *=*)
      key="${arg%%=*}"
      val="${arg#*=}"
      ;;
    *) continue ;;
  esac
  case "$key" in
    name)        name="$val" ;;
    state)       state="$val" ;;
    uid)         uid="$val" ;;
    group)       group="$val" ;;
    groups)      groups="$val" ;;
    home)        home="$val" ;;
    shell)       shell="$val" ;;
    system)
      if bool_true "$val"; then system=true; else system=false; fi ;;
    comment)     comment="$val" ;;
    password)    password="$val" ;;
    remove)
      if bool_true "$val"; then remove=true; else remove=false; fi ;;
    create_home)
      if bool_true "$val"; then create_home=true; else create_home=false; fi ;;
    move_home)
      if bool_true "$val"; then move_home=true; else move_home=false; fi ;;
    non_unique)
      if bool_true "$val"; then non_unique=true; else non_unique=false; fi ;;
    skeleton)    skeleton="$val" ;;
    force)
      if bool_true "$val"; then force=true; else force=false; fi ;;
    append)
      if bool_true "$val"; then append=true; else append=false; fi ;;
    use_sudo)    use_sudo="$val" ;;
    *)
      # unknown keys are reported by the validation block below
      ;;
  esac
done

# ---- Validate input (before any host access) ----
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }
_unknown=""
for _a in "$@"; do
  case "${_a%%=*}" in
    name|state|uid|group|groups|home|shell|system|comment|password|remove|create_home|move_home|non_unique|skeleton|force|append|use_sudo) ;;
    *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
  esac
done
_vfail() { FAILED=true; MSG="$1"; emit_result; }
[ -z "$_unknown" ] || _vfail "Unsupported parameter(s): $_unknown"

[ -n "$name" ] || _vfail "name is required"
_re_name='^[A-Za-z_][A-Za-z0-9_.-]*\$?$'
[[ "$name" =~ $_re_name ]] || _vfail "name must be a valid user name (letters, digits, _ . -, starting with a letter or _); got '$name'"

case "$state" in
  present|absent) ;;
  *) _vfail "state must be one of: present, absent; got '$state'" ;;
esac

# Re-parse booleans strictly (the parser above is lenient), then normalise.
for _arg in "$@"; do
  case "${_arg%%=*}" in
    system|remove|create_home|move_home|non_unique|force|append)
      _k="${_arg%%=*}"; _v="${_arg#*=}"
      if [ -n "$_v" ]; then
        _b="$(_norm_bool "$_v")"
        [ "$_b" != INVALID ] || _vfail "$_k must be a boolean (true/false/yes/no); got '$_v'"
        printf -v "$_k" '%s' "$_b"
      fi
      ;;
  esac
done

_check_id() {  # _check_id <param> <value>
  local re='^[0-9]+$'
  [[ "$2" =~ $re ]] || _vfail "$1 must be a non-negative integer; got '$2'"
  if [ "${#2}" -gt 10 ] || [ "$((10#$2))" -gt 4294967294 ]; then
    _vfail "$1 must be between 0 and 4294967294; got '$2'"
  fi
}
if [ -n "$uid" ]; then
  _check_id uid "$uid"
  uid=$((10#$uid))
fi
if [ "$non_unique" = true ] && [ -z "$uid" ]; then
  _vfail "non_unique requires uid"
fi

if [ -n "$group" ]; then
  if [[ "$group" =~ ^[0-9]+$ ]]; then
    _check_id group "$group"
  else
    [[ "$group" =~ $_re_name ]] || _vfail "group must be a group name or numeric GID; got '$group'"
  fi
fi
if [ -n "$groups" ]; then
  IFS=',' read -r -a _gl <<< "$groups"
  case "$groups" in ,*|*,|*,,*) _vfail "groups must be a comma-separated list of group names; got '$groups'" ;; esac
  for _g in "${_gl[@]}"; do
    if [[ "$_g" =~ ^[0-9]+$ ]]; then continue; fi
    [[ "$_g" =~ $_re_name ]] || _vfail "groups must be a comma-separated list of group names; got '$groups'"
  done
fi
for _p in home shell skeleton; do
  _v="${!_p}"
  if [ -n "$_v" ]; then
    [[ "$_v" == /* ]] || _vfail "$_p must be an absolute path; got '$_v'"
    [[ "$_v" != *$'\n'* ]] || _vfail "$_p must be a single-line path; got a multi-line value"
  fi
done
[[ "$comment" != *$'\n'* && "$comment" != *:* ]] || _vfail "comment must be a single line without ':'; got '$comment'"
[[ "$password" != *$'\n'* && "$password" != *:* ]] || _vfail "password must be a single-line crypt hash without ':' (value hidden)"

case "${use_sudo,,}" in
  auto) use_sudo=auto ;;
  true|yes) use_sudo=true ;;
  false|no) use_sudo=false ;;
  *) _vfail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

# ---- Detect sudo ----
detect_sudo

# ---- Get current user state ----
get_current_user

# ---- MAIN logic ----
case "$state" in
  present)
    if [ -z "$CURRENT_UID" ]; then
      # User does not exist — CREATE
      CMD=("useradd")

      # System user flag
      [ "$system" = true ] && { CMD+=(-r); }

      # UID
      if [ -n "$uid" ]; then
        CMD+=(-u "$uid")
        [ "$non_unique" = true ] && CMD+=(-o)
      fi

      # Primary group
      if [ -n "$group" ]; then
        CMD+=(-g "$group")
      fi

      # Supplementary groups
      if [ -n "$groups" ]; then
        CMD+=(-G "$groups")
      fi

      # Home directory
      if [ -n "$home" ]; then
        CMD+=(-d "$home")
      fi

      # Login shell
      if [ -n "$shell" ]; then
        CMD+=(-s "$shell")
      fi

      # GECOS comment
      if [ -n "$comment" ]; then
        CMD+=(-c "$comment")
      fi

      # Create home flag
      if [ "$create_home" = true ]; then
        CMD+=(-m)
      else
        CMD+=(-M)
      fi

      # Skeleton directory
      if [ -n "$skeleton" ]; then
        CMD+=(-k "$skeleton")
      fi

      # Create the user
      CMD+=("$name")
      run_cmd "${CMD[@]}"
      if [ "$RC" -ne 0 ]; then
        FAILED=true
        MSG="Failed to create user $name: $STDERR"
        emit_result
      fi
      RESULTS+=("Created user $name")
      CHANGED=true

      # Set password if provided
      if [ -n "$password" ]; then
        set_password
      fi

    else
      # User exists — MODIFY
      CMD=("usermod")
      did_modify=false

      # UID change
      if [ -n "$uid" ] && [ "$uid" != "$CURRENT_UID" ]; then
        CMD+=(-u "$uid")
        [ "$non_unique" = true ] && CMD+=(-o)
        did_modify=true
      fi

      # Primary group change
      if [ -n "$group" ] && [ "$(gid_of "$group")" != "$CURRENT_GID" ]; then
        CMD+=(-g "$group")
        did_modify=true
      fi

      # Home change
      if [ -n "$home" ] && [ "$home" != "$CURRENT_HOME" ]; then
        CMD+=(-d "$home")
        [ "$move_home" = true ] && CMD+=(-m)
        did_modify=true
      fi

      # Shell change
      if [ -n "$shell" ] && [ "$shell" != "$CURRENT_SHELL" ]; then
        CMD+=(-s "$shell")
        did_modify=true
      fi

      # Comment change
      if [ -n "$comment" ] && [ "$comment" != "$CURRENT_COMMENT" ]; then
        CMD+=(-c "$comment")
        did_modify=true
      fi

      # Supplementary groups
      if [ -n "$groups" ] && ! groups_match; then
        if [ "$append" = true ]; then
          run_cmd usermod -aG "$groups" "$name"
          if [ "$RC" -ne 0 ]; then
            FAILED=true
            MSG="Failed to append groups for $name: $STDERR"
            emit_result
          fi
          RESULTS+=("Appended groups $groups to $name")
          CHANGED=true
        else
          CMD+=(-G "$groups")
          did_modify=true
        fi
      fi

      # Apply modifications if any
      if [ "$did_modify" = true ]; then
        CMD+=("$name")
        run_cmd "${CMD[@]}"
        if [ "$RC" -ne 0 ]; then
          FAILED=true
          MSG="Failed to modify user $name: $STDERR"
          emit_result
        fi
        RESULTS+=("Modified user $name")
        CHANGED=true
      fi

      # Password
      if [ -n "$password" ] && [ "$(current_hash)" != "$password" ]; then
        set_password
      fi

      if [ "$CHANGED" = false ]; then
        RESULTS+=("User $name already configured")
      fi
    fi
    ;;

  absent)
    if [ -z "$CURRENT_UID" ]; then
      # User does not exist
      RESULTS+=("User $name already absent")
    else
      CMD=("userdel")
      [ "$remove" = true ] && CMD+=(-r)
      [ "$force" = true ] && CMD+=(-f)
      CMD+=("$name")
      run_cmd "${CMD[@]}"
      if [ "$RC" -ne 0 ]; then
        FAILED=true
        MSG="Failed to remove user $name: $STDERR"
        emit_result
      fi
      RESULTS+=("Removed user $name")
      CHANGED=true
    fi
    ;;
esac

# ---- Final emit ----
if [ "$FAILED" != true ] && [ -z "$MSG" ]; then
  MSG="User operation(s) completed successfully"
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
