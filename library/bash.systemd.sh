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
# ansible-module: bash.systemd
# description: Manages systemd units — pure Bash replacement for ansible.builtin.systemd_service.
# Lifecycle via state (started/stopped/restarted/reloaded) plus enabled, masked and daemon_reload.
# Handles privilege escalation internally via sudo -n — no Ansible become required.
# auto-detects non-root → prefixes sudo -n for commands needing it.
#
# options:
# name:
#   description: Unit name (e.g., "httpd.service", "sshd", "cron.service").
#   required: true
#   type: str
# state:
#   description: Desired state of the unit.
#   required: false
#   choices:
#     - started
#     - stopped
#     - restarted
#     - reloaded
#   type: str
# enabled:
#   description: Whether unit should start at boot.
#   required: false
#   type: bool
# daemon_reload:
#   description: Run daemon-reload before any unit operations.
#   required: false
#   default: false
#   type: bool
# masked:
#   description: Whether unit should be masked.
#   required: false
#   type: bool
# scope:
#   description: Scope of the unit (system or user; global is not supported yet (see docs/COVERAGE.md)).
#   required: false
#   default: system
#   choices: [system, user]
#   type: str
# no_block:
#   description: Non-blocking operation.
#   required: false
#   default: false
#   type: bool
# force:
#   description: Pass --force to systemctl (overwrites existing symlinks on enable/mask).
#   required: false
#   default: false
#   type: bool
# use_sudo:
#   description: Whether to prefix systemctl commands with sudo.
#   required: false
#   default: auto
#   choices: [auto, true, false]
#   type: str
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
MODULE_NAME="bash.systemd"
CHANGED=false
FAILED=false
MSG=""
RESULTS=()
STDOUT=""
STDERR=""

# ---- State vars (defaults) ----
state=""
enabled=""
daemon_reload=false
masked=""
scope="system"
no_block=false
force=false
use_sudo="auto"

# Initialize name to empty string to avoid 'unbound variable' with set -u
name=""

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

    # Include invocation info for debugging
    out+=",\"invocation\": {\"module_args\": {\"name\": $(jq_safe "$name")"
    [ -n "$state" ] && out+=", \"state\": $(jq_safe "$state")"
    [ -n "$enabled" ] && out+=", \"enabled\": $(jq_bool "$enabled")"
    out+=", \"daemon_reload\": $(jq_bool "$daemon_reload")"
    [ -n "$masked" ] && out+=", \"masked\": $(jq_bool "$masked")"
    out+=", \"scope\": $(jq_safe "$scope")"
    out+=", \"no_block\": $(jq_bool "$no_block")"
    out+=", \"force\": $(jq_bool "$force")"
    out+=", \"use_sudo\": $(jq_safe "$use_sudo")}}"

    out+="}"

    echo "$out" >>"$_bm_res"
    if [ "$FAILED" = true ]; then
        exit 1
    fi
    exit 0
}

# ---- Helper: JSON-safe string quoting (Bash-native, no jq dependency) ----
jq_safe() {
    local s="$1"
    # Escape backslashes, newlines, tabs, and double-quotes
    s="${s//\\/\\\\}"
    s="${s//$'\n'/\\n}"
    s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
    s="${s//$'\r'/\\r}"
    s="${s//\"/\\\"}"
    printf '"%s"' "$s"
}
# Emit true/false as JSON literals; anything else (e.g. an invalid bool) as a quoted string.
jq_bool() { case "$1" in true|false) printf '%s' "$1" ;; *) jq_safe "$1" ;; esac; }

# ---- Helper: check if a command exists ----
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# ---- Helper: detect sudo prefix based on use_sudo param and EUID ----
detect_sudo() {
    SUDO_PREFIX=""
    # The user manager belongs to the calling user: never escalate for scope=user.
    [ "$scope" = "user" ] && return 0
    if [ "$use_sudo" = "auto" ]; then
        if [ "$(id -u)" -ne 0 ]; then
            if command_exists sudo; then
                SUDO_PREFIX="sudo -n"
            else
                FAILED=true
                MSG="Running as non-root but sudo is not available. Install sudo or set 'use_sudo=false'."
                emit_result
            fi
        fi
    elif [ "$use_sudo" = "true" ]; then
        if command_exists sudo; then
            SUDO_PREFIX="sudo -n"
        else
            FAILED=true
            MSG="use_sudo=true but sudo is not installed on the target system."
            emit_result
        fi
    fi
    # use_sudo=false → SUDO_PREFIX stays empty
}

# ---- Helper: run systemctl and capture output ----
run_systemctl() {
    local cmd="$1"
    shift
    local extra_args=("$@")

    # Check mode: report what would run, change nothing.
    if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
        STDOUT=""; STDERR=""
        RESULTS+=("check mode: would run systemctl $cmd $name")
        return 0
    fi

    local systemctl_args=()

    # Build systemctl command
    if [ -n "$SUDO_PREFIX" ]; then
        systemctl_args+=($SUDO_PREFIX)
    fi

    systemctl_args+=("systemctl")

    # Add scope if not system
    if [ "$scope" = "user" ]; then
        systemctl_args+=("--user")
    fi

    # Add no_block
    if [ "$no_block" = true ]; then
        systemctl_args+=("--no-block")
    fi

    # Same as ansible.builtin.systemd_service: --force on every systemctl call.
    if [ "$force" = true ]; then
        systemctl_args+=("--force")
    fi

    systemctl_args+=("$cmd")
    # daemon-reload doesn't take a unit name
    if [ "$cmd" != "daemon-reload" ]; then
        systemctl_args+=("$name")
    fi
    systemctl_args+=("${extra_args[@]}")

    # Run command, capture stderr, return exit code
    set +e
    local tmp_stderr
    tmp_stderr=$(mktemp)
    STDOUT=$("${systemctl_args[@]}" 2>"$tmp_stderr")
    local rc=$?
    STDERR=$(cat "$tmp_stderr")
    rm -f "$tmp_stderr"
    set -e

    RESULTS+=("$cmd $name: exit=$rc")
    return $rc
}

# ---- Helper: run read-only systemctl query ----
run_systemctl_query() {
    local cmd="$1"
    shift

    local query_args=()

    # Read-only queries never need root: no sudo.
    query_args+=("systemctl")

    # Add scope if not system
    if [ "$scope" = "user" ]; then
        query_args+=("--user")
    fi

    query_args+=("$cmd")
    query_args+=("$name")
    query_args+=("$@")

    set +e
    "${query_args[@]}" 2>/dev/null
    local rc=$?
    set -e
    return $rc
}

# ---- Check unit active state ----
is_active() {
    run_systemctl_query is-active >/dev/null 2>&1
    return $?
}

# ---- Check unit enabled state ----
is_enabled() {
    run_systemctl_query is-enabled >/dev/null 2>&1
    return $?
}

# ---- Check unit masked state ----
is_masked() {
    run_systemctl_query is-enabled 2>&1 | grep -q "masked"
    return $?
}

# ======== MAIN ========

# ---- Parse arguments ----
for arg in "$@"; do
    case "${arg}" in
        *=*)
            key="${arg%%=*}"
            val="${arg#*=}"
            ;;
        *)
            continue
            ;;
    esac

    case "$key" in
        name|service|unit)
            name="$val"
            ;;
        state)
            state="$val"
            ;;
        enabled)
            enabled="$val"
            ;;
        daemon_reload|daemon-reload)
            daemon_reload="$val"
            ;;
        masked)
            masked="$val"
            ;;
        scope)
            scope="$val"
            ;;
        no_block)
            no_block="$val"
            ;;
        force)
            force="$val"
            ;;
        use_sudo)
            use_sudo="$val"
            ;;
    esac
done

# ---- Validate input (before any host access) ----
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

_unknown=""
for _a in "$@"; do
    case "${_a%%=*}" in
        name|service|unit|state|enabled|daemon_reload|daemon-reload|masked|scope|no_block|force|use_sudo) ;;
        daemon_reexec|daemon-reexec) FAILED=true; MSG="daemon_reexec is not supported yet (see docs/COVERAGE.md)"; emit_result ;;
        *) _unknown+="${_unknown:+, }${_a%%=*}" ;;
    esac
done
if [ -n "$_unknown" ]; then
    FAILED=true
    MSG="Unsupported parameter(s): $_unknown"
    emit_result
fi

for _b in enabled daemon_reload masked no_block force; do
    _v="${!_b}"
    if [ -n "$_v" ]; then
        _n="$(_norm_bool "$_v")"
        if [ "$_n" = INVALID ]; then
            FAILED=true
            MSG="$_b must be a boolean (true/false/yes/no); got '$_v'"
            emit_result
        fi
        printf -v "$_b" '%s' "$_n"
    fi
done

case "${use_sudo,,}" in
    auto|true|false) use_sudo="${use_sudo,,}" ;;
    yes) use_sudo=true ;;
    no) use_sudo=false ;;
    *)
        FAILED=true
        MSG="use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'"
        emit_result
        ;;
esac

case "$scope" in
    system|user) ;;
    global) FAILED=true; MSG="scope=global is not supported yet (see docs/COVERAGE.md)"; emit_result ;;
    *)
        FAILED=true
        MSG="scope must be one of: system, user; got '$scope'"
        emit_result
        ;;
esac

case "$state" in
    ""|started|stopped|restarted|reloaded) ;;
    *)
        FAILED=true
        MSG="state must be one of: started, stopped, restarted, reloaded; got '$state'"
        emit_result
        ;;
esac

# daemon_reload is a global command that does not require a unit name.
if [ -z "$name" ] && [ "$daemon_reload" != true ]; then
    FAILED=true
    MSG="name is required"
    emit_result
fi
if [[ "$name" =~ [[:space:]] ]]; then
    FAILED=true
    MSG="name must be a unit name without whitespace; got '$name'"
    emit_result
fi

if [ -z "$state" ] && [ -z "$enabled" ] && [ -z "$masked" ] && [ "$daemon_reload" != true ]; then
    FAILED=true
    MSG="one of state, enabled, masked, daemon_reload is required"
    emit_result
fi

# ---- Detect sudo prefix ----
detect_sudo

# ---- Check if systemctl exists ----
if ! command_exists systemctl; then
    FAILED=true
    MSG="systemctl command not found on target system"
    emit_result
fi

# ---- Daemon reload ----
if [ "$daemon_reload" = true ]; then
    # daemon-reload is a global command - no unit name
    if run_systemctl "daemon-reload"; then
        CHANGED=true
        RESULTS+=("daemon-reload: executed")
    else
        FAILED=true
        MSG="daemon-reload failed: $STDERR"
        emit_result
    fi
fi

# ---- Mask/unmask ----
if [ -n "$masked" ]; then
    case "$masked" in
        "true")
            if ! is_masked; then
                if run_systemctl "mask"; then
                    CHANGED=true
                    RESULTS+=("masked unit")
                else
                    FAILED=true
                    MSG="mask failed: $STDERR"
                    emit_result
                fi
            else
                RESULTS+=("unit already masked — no change")
            fi
            ;;
        "false")
            if is_masked; then
                if run_systemctl "unmask"; then
                    CHANGED=true
                    RESULTS+=("unit unmasked")
                else
                    FAILED=true
                    MSG="unmask failed: $STDERR"
                    emit_result
                fi
            else
                RESULTS+=("unit already unmasked — no change")
            fi
            ;;
    esac
fi

# ---- Enable/disable ----
if [ -n "$enabled" ]; then
    case "$enabled" in
        "true")
            if ! is_enabled; then
                if run_systemctl "enable"; then
                    CHANGED=true
                    RESULTS+=("enabled unit")
                else
                    FAILED=true
                    MSG="enable failed: $STDERR"
                    emit_result
                fi
            else
                RESULTS+=("unit already enabled — no change")
            fi
            ;;
        "false")
            if is_enabled; then
                if run_systemctl "disable"; then
                    CHANGED=true
                    RESULTS+=("disabled unit")
                else
                    FAILED=true
                    MSG="disable failed: $STDERR"
                    emit_result
                fi
            else
                RESULTS+=("unit already disabled — no change")
            fi
            ;;
    esac
fi

# ---- State management ----
# States that require current state lookup
case "$state" in
    started|restarted|reloaded)
        if ! is_active; then
            state="started"  # not running: start (also for restart/reload, as the brother module does)
        elif [ "$state" = started ]; then
            state=""
            RESULTS+=("unit already started — no change")
        fi
        ;;
    stopped)
        if is_active; then
            :  # State is correct; proceed
        else
            state=""  # Skip state handling if not running
            RESULTS+=("unit already stopped — no change")
        fi
        ;;
esac

# Execute state operations
case "$state" in
    started)
        if run_systemctl "start"; then
            CHANGED=true
            RESULTS+=("started unit")
        else
            FAILED=true
            MSG="start failed: $STDERR"
            emit_result
        fi
        ;;
    stopped)
        if run_systemctl "stop"; then
            CHANGED=true
            RESULTS+=("stopped unit")
        else
            FAILED=true
            MSG="stop failed: $STDERR"
            emit_result
        fi
        ;;
    restarted)
        if run_systemctl "restart"; then
            CHANGED=true
            RESULTS+=("restarted unit")
        else
            FAILED=true
            MSG="restart failed: $STDERR"
            emit_result
        fi
        ;;
    reloaded)
        if run_systemctl "reload"; then
            CHANGED=true
            RESULTS+=("reloaded unit")
        else
            FAILED=true
            MSG="reload failed: $STDERR"
            emit_result
        fi
        ;;
esac

# ---- Final result ----
if [ -z "$MSG" ]; then
    if [ "$CHANGED" = true ]; then
        MSG="Unit $name state changed successfully"
    else
        MSG="Unit $name is already in the desired state"
    fi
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
