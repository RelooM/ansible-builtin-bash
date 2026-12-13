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
# ansible-module: bash.dpkg
# description: Manages dpkg package selections and installs/removes .deb files — pure Bash.
#   Callable as `bash.dpkg:` in Ansible playbooks.
#   Calls sudo -n internally when running as non-root, respecting fine-grained
#   sudoers policies. No reliance on Ansible's become system.
# options:
#   name:
#     description: Package name for selection state operations (install/hold/deinstall/purge).
#     required: false
#     type: str
#   selection:
#     description: Selection state for the package.
#     required: false
#     choices: ["install", "hold", "deinstall", "purge"]
#     type: str
#   state:
#     description: Whether the selection state should be present or absent.
#     required: false
#     default: "present"
#     choices: ["present", "absent"]
#     type: str
#   deb:
#     description: Path to a local .deb file to install or remove.
#     required: false
#     type: str
#   force:
#     description: Force flags for dpkg operations (e.g., "force-confold", "force-confnew", "force-architecture").
#     required: false
#     type: str
#   use_sudo:
#     description: Whether to sudo the operations. 'auto' (default) sudo if not root.
#     required: false
#     default: "auto"
#     choices: ["auto", true, false]
#     type: str

set -euo pipefail

# ---- Constants ----
MODULE_NAME="bash.dpkg"
CHANGED=false
FAILED=false
MSG=""
RESULTS=()
STDOUT=""
STDERR=""
RC=0

# ---- Default state vars (defaults) ----
name=""
selection=""
state="present"
deb=""
force=""
use_sudo="auto"
SUDO_PREFIX=""

# ---- Helper: emit JSON result and exit ----
emit_result() {
  local out
  out="{"
  out+="\"changed\": $CHANGED,"
  out+="\"failed\": $FAILED,"
  out+="\"msg\": $(jq_safe "$MSG")"
  out+=",\"rc\": $RC"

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
  [ -n "$name" ] && { $first || out+=", "; first=false; out+="\"name\": $(jq_safe "$name")"; }
  [ -n "$selection" ] && { $first || out+=", "; first=false; out+="\"selection\": $(jq_safe "$selection")"; }
  [ -n "$state" ] && { $first || out+=", "; first=false; out+="\"state\": $(jq_safe "$state")"; }
  [ -n "$deb" ] && { $first || out+=", "; first=false; out+="\"deb\": $(jq_safe "$deb")"; }
  [ -n "$force" ] && { $first || out+=", "; first=false; out+="\"force\": $(jq_safe "$force")"; }
  [ "$use_sudo" != "auto" ] && { $first || out+=", "; first=false; out+="\"use_sudo\": $(jq_safe "$use_sudo")"; }
  out+="}}}"

  echo "$out"
  if [ "$FAILED" = true ]; then exit 1; fi
  exit 0
}

# ---- Helper: JSON-safe string quoting (Bash-native, no jq dependency) ----
jq_safe() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  printf '"%s"' "$s"
}

# ---- Helper: check if a command exists ----
command_exists() {
  command -v "$1" >/dev/null 2>&1
}

# ---- Helper: detect sudo prefix ----
detect_sudo() {
  SUDO_PREFIX=""
  if [ "$use_sudo" = "auto" ]; then
    if [ "$(id -u)" -ne 0 ]; then
      if command_exists sudo; then
        SUDO_PREFIX="sudo -n"
      else
        FAILED=true
        MSG="Running as non-root but sudo is not available. Install sudo or set 'use_sudo=false' if running as root."
        emit_result
      fi
    fi
  elif [ "$use_sudo" = "true" ]; then
    if command_exists sudo; then
      SUDO_PREFIX="sudo -n"
    else
      FAILED=true
      MSG="use_sudo=true but sudo is not installed."
      emit_result
    fi
  fi
  # use_sudo=false -> SUDO_PREFIX stays empty
}

# ---- Helper: run command with sudo prefix ----
# Sets global STDOUT, STDERR, RC
run_cmd() {
  local cmd=("$@")
  local full_cmd=()

  # Check mode: every run_cmd call changes the system, so skip it.
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
    STDOUT=""; STDERR=""; RC=0
    return 0
  fi
  
  if [ -n "$SUDO_PREFIX" ]; then
    # shellcheck disable=SC2086
    full_cmd+=($SUDO_PREFIX)
  fi
  full_cmd+=("${cmd[@]}")
  
  set +e
  local tmp_stderr
  tmp_stderr=$(mktemp)
  STDOUT=$("${full_cmd[@]}" 2>"$tmp_stderr")
  RC=$?
  STDERR=$(cat "$tmp_stderr")
  rm -f "$tmp_stderr"
  set -e
  return $RC
}

# ---- Helper: run dpkg query (no sudo unless forced) ----
run_dpkg_query() {
  local cmd=("$@")
  local full_cmd=()
  
  if [ -n "$SUDO_PREFIX" ]; then
    # shellcheck disable=SC2086
    full_cmd+=($SUDO_PREFIX)
  fi
  full_cmd+=("${cmd[@]}")
  
  set +e
  "${full_cmd[@]}" 2>/dev/null
  local rc=$?
  set -e
  return $rc
}

# ---- Helper: check if package is installed ----
package_installed() {
  local pkg="$1"
  if dpkg -l "$pkg" 2>/dev/null | grep -q '^ii'; then
    return 0
  fi
  return 1
}

# ---- Helper: get current dpkg selection for a package ----
get_selection() {
  local pkg="$1"
  dpkg --get-selections "$pkg" 2>/dev/null | awk '{print $2}'
}

# ---- Helper: check if .deb file is installed ----
deb_installed() {
  local deb_path="$1"
  local pkg_name
  pkg_name=$(dpkg-deb -f "$deb_path" Package 2>/dev/null || true)
  if [ -n "$pkg_name" ]; then
    package_installed "$pkg_name"
    return $?
  fi
  return 1
}

# ---- Helper: get package name from .deb file ----
get_deb_package_name() {
  local deb_path="$1"
  dpkg-deb -f "$deb_path" Package 2>/dev/null || true
}

# ---- Helper: validate boolean parameter ----
validate_bool() {
  local val="$1"
  local param_name="$2"
  case "$val" in
    true|false) ;;
    *)
      FAILED=true
      MSG="$param_name must be 'true' or 'false'"
      emit_result
      ;;
  esac
}

# ---- Helper: validate selection parameter ----
validate_selection() {
  local val="$1"
  case "$val" in
    install|hold|deinstall|purge) ;;
    *)
      FAILED=true
      MSG="Invalid selection: $val. Valid values: install, hold, deinstall, purge"
      emit_result
      ;;
  esac
}

# ---- Helper: validate state parameter ----
validate_state() {
  local val="$1"
  case "$val" in
    present|absent) ;;
    *)
      FAILED=true
      MSG="Invalid state: $val. Valid values: present, absent"
      emit_result
      ;;
  esac
}

# ---- Helper: validate use_sudo parameter ----
validate_use_sudo() {
  local val="$1"
  # Normalize to lowercase for case-insensitive comparison
  val=$(echo "$val" | tr '[:upper:]' '[:lower:]')
  case "$val" in
    auto|true|false) ;;
    *)
      FAILED=true
      MSG="Invalid use_sudo: $val. Valid values: auto, true, false"
      emit_result
      ;;
  esac
}

# ---- Main: parse arguments ----
while [ $# -gt 0 ]; do
  case "$1" in
    name=*)
      name="${1#*=}"
      ;;
    selection=*)
      selection="${1#*=}"
      ;;
    state=*)
      state="${1#*=}"
      ;;
    deb=*)
      deb="${1#*=}"
      ;;
    force=*)
      force="${1#*=}"
      ;;
    use_sudo=*)
      use_sudo="${1#*=}"
      ;;
    *)
      # Unknown parameter: rejected by the allow-list in the validation block
      ;;
  esac
  shift
done

# ---- Validate input (before any host access) ----
_vfail() { FAILED=true; MSG="$1"; emit_result; }

_unknown=()
for _a in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  case "${_a%%=*}" in
    name|selection|state|deb|force|use_sudo|_ansible_*) ;;
    *) _unknown+=("${_a%%=*}") ;;
  esac
done
if [ ${#_unknown[@]} -gt 0 ]; then
  _u="${_unknown[*]}"
  _vfail "Unsupported parameter(s): ${_u// /, }"
fi

case "$state" in
  present|absent) ;;
  *) _vfail "state must be one of: present, absent; got '$state'" ;;
esac

case "${use_sudo,,}" in
  auto) use_sudo=auto ;;
  true|yes) use_sudo=true ;;
  false|no) use_sudo=false ;;
  *) _vfail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

if [ -n "$selection" ]; then
  case "$selection" in
    install|hold|deinstall|purge) ;;
    *) _vfail "selection must be one of: install, hold, deinstall, purge; got '$selection'" ;;
  esac
fi

if [ -n "$deb" ] && [ -n "$selection" ]; then
  _vfail "deb and selection are mutually exclusive"
fi

if [ -n "$deb" ] && [[ "$deb" != /* ]]; then
  _vfail "deb must be an absolute path; got '$deb'"
fi

if [ -n "$name" ] && [[ "$name" =~ [[:space:]] ]]; then
  _vfail "name must be a package name without whitespace; got '$name'"
fi

if [ -z "$deb" ]; then
  [ -n "$name" ] || _vfail "name is required when deb is not set"
  [ -n "$selection" ] || _vfail "selection is required when deb is not set"
fi

# force: comma-separated list of dpkg force-* options
_force_ok="force-confold force-confnew force-confdef force-confmiss force-architecture force-depends force-depends-version force-overwrite force-overwrite-dir force-overwrite-diverted force-bad-path force-bad-verify force-triggers force-configure-any force-remove-reinstreq force-all"
if [ -n "$force" ]; then
  IFS=',' read -ra FORCE_OPTS <<< "$force"
  for opt in "${FORCE_OPTS[@]}"; do
    case " $_force_ok " in
      *" $opt "*) [[ "$opt" =~ [[:space:]] ]] && _vfail "force must be one of: ${_force_ok// /, }; got '$opt'" ;;
      *) _vfail "force must be one of: ${_force_ok// /, }; got '$opt'" ;;
    esac
  done
fi

# ---- Detect sudo ----
detect_sudo

# Mode detection: deb file mode vs selection mode
if [ -n "$deb" ]; then
  # Deb file mode
  if [ ! -f "$deb" ]; then
    FAILED=true
    MSG="Deb file not found: $deb"
    emit_result
  fi
  
  # For deb file mode, name is optional (for removal)
  if [ "$state" = "absent" ] && [ -z "$name" ]; then
    name=$(get_deb_package_name "$deb")
    if [ -z "$name" ]; then
      FAILED=true
      MSG="Could not determine package name from .deb file and 'name' parameter not provided for state=absent"
      emit_result
    fi
  fi
  
  validate_state "$state"
  validate_use_sudo "$use_sudo"
  
  # ---- Main: handle deb file mode ----
  case "$state" in
    present)
      # Install .deb file
      if deb_installed "$deb"; then
        MSG="Package from $deb is already installed"
        emit_result
      fi
      
      CHANGED=true
      RESULTS+=("Installing $deb")
      
      dpkg_cmd=("dpkg" "-i")
      if [ -n "$force" ]; then
        IFS=',' read -ra FORCE_OPTS <<< "$force"
        for opt in "${FORCE_OPTS[@]}"; do
          dpkg_cmd+=("--force-$opt")
        done
      fi
      dpkg_cmd+=("$deb")
      
      run_cmd "${dpkg_cmd[@]}"
      if [ "$RC" -ne 0 ]; then
        FAILED=true
        MSG="Failed to install $deb (exit code $RC): $STDERR"
        emit_result
      fi
      RESULTS+=("Installed $deb")
      MSG="Successfully installed $deb"
      emit_result
      ;;
    absent)
      # Remove package
      if [ -z "$name" ]; then
        FAILED=true
        MSG="Package name required for removal"
        emit_result
      fi
      
      if ! package_installed "$name"; then
        MSG="Package $name is not installed"
        emit_result
      fi
      
      CHANGED=true
      RESULTS+=("Removing $name")
      
      dpkg_cmd=("dpkg" "-r")
      if [ -n "$force" ]; then
        IFS=',' read -ra FORCE_OPTS <<< "$force"
        for opt in "${FORCE_OPTS[@]}"; do
          dpkg_cmd+=("--force-$opt")
        done
      fi
      dpkg_cmd+=("$name")
      
      run_cmd "${dpkg_cmd[@]}"
      if [ "$RC" -ne 0 ]; then
        FAILED=true
        MSG="Failed to remove $name (exit code $RC): $STDERR"
        emit_result
      fi
      RESULTS+=("Removed $name")
      MSG="Successfully removed $name"
      emit_result
      ;;
  esac
  
else
  # Selection mode
  if [ -z "$name" ]; then
    FAILED=true
    MSG="Parameter 'name' is required for selection mode"
    emit_result
  fi
  
  if [ -z "$selection" ]; then
    FAILED=true
    MSG="Parameter 'selection' is required for selection mode"
    emit_result
  fi
  
  validate_selection "$selection"
  validate_state "$state"
  validate_use_sudo "$use_sudo"
  
  # Get current selection
  current_selection=$(get_selection "$name")
  
  # ---- Main: handle selection mode ----
  case "$state" in
    present)
      # Set selection
      if [ "$current_selection" = "$selection" ]; then
        MSG="Package $name already has selection '$selection'"
        emit_result
      fi
      
      CHANGED=true
      RESULTS+=("Setting selection for $name to $selection")
      
      run_cmd dpkg --set-selections <<< "$name $selection"
      if [ "$RC" -ne 0 ]; then
        FAILED=true
        MSG="Failed to set selection for $name to $selection (exit code $RC): $STDERR"
        emit_result
      fi
      RESULTS+=("Set selection for $name to $selection")
      MSG="Successfully set selection for $name to $selection"
      emit_result
      ;;
    absent)
      # Remove selection (set to deinstall)
      if [ "$current_selection" = "deinstall" ] || [ -z "$current_selection" ]; then
        MSG="Package $name already has no selection (or deinstall)"
        emit_result
      fi
      
      CHANGED=true
      RESULTS+=("Removing selection for $name")
      
      run_cmd dpkg --set-selections <<< "$name deinstall"
      if [ "$RC" -ne 0 ]; then
        FAILED=true
        MSG="Failed to remove selection for $name (exit code $RC): $STDERR"
        emit_result
      fi
      RESULTS+=("Removed selection for $name")
      MSG="Successfully removed selection for $name"
      emit_result
      ;;
  esac
fi