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
# ansible-module: bash.apt
# description: Manages packages with the apt package manager — pure Bash.
#   Callable as `bash.apt:` in Ansible playbooks. Mirrors ansible.builtin.apt.
#   Calls sudo -n internally when running as non-root, respecting fine-grained
#   sudoers policies. No reliance on Ansible's become system.
#   Read-only work (dpkg-query, apt -s simulation, stat) runs without sudo.
# options:
#   name:            (aliases: pkg, package) package names / name=version, list or comma string
#   state:           present (default) | absent | latest   (build-dep, fixed: not supported yet (see docs/COVERAGE.md))
#   update_cache:    bool (alias update-cache)
#   cache_valid_time: int seconds; implies update_cache, updates only when older
#   upgrade:         no (default) | yes | safe | full | dist
#   deb:             absolute path of a local .deb (URLs: not supported yet (see docs/COVERAGE.md))
#   autoremove:      bool; remove unused dependencies (may be used alone)
#   purge:           bool
#   only_upgrade:    bool
#   force_apt_get:   bool
#   default_release: str (alias default-release)
#   install_recommends: bool (alias install-recommends); unset = apt default
#   allow_unauthenticated / allow_downgrade / allow_change_held_packages: bool (+ brother aliases)
#   dpkg_options:    str, default force-confdef,force-confold
#   fail_on_autoremove: bool  (--no-remove)
#   lock_timeout:    int, default 60 (-o DPkg::Lock::Timeout=N)
#   auto_install_module_deps: bool, accepted and ignored (n/a for bash modules)
#   use_sudo:        auto (default) | true | false
#   Rejected with "<option> is not supported yet (see docs/COVERAGE.md)":
#   autoclean, clean, force, policy_rc_d, update_cache_retries, update_cache_retry_max_delay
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
MODULE_NAME="bash.apt"
CHANGED=false
FAILED=false
CACHE_UPDATED=false
MSG=""
RC=0
RESULTS=()
STDOUT=""
STDERR=""
SIM_OUT=""
FLAGS=()
SUDO_PREFIX=""
APT_BIN="apt-get"
PKG_ST=""
PKG_VER=""
declare -A SUPPLIED=()

# ---- Defaults (brother defaults) ----
state="present"
update_cache=false
cache_valid_time=""
upgrade="no"
deb=""
autoremove=false
purge=false
only_upgrade=false
force_apt_get=false
default_release=""
install_recommends=""
allow_unauthenticated=false
allow_downgrade=false
allow_change_held_packages=false
dpkg_options="force-confdef,force-confold"
fail_on_autoremove=false
lock_timeout=60
auto_install_module_deps=true
use_sudo="auto"
names=()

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

# ---- Helper: emit JSON result and exit ----
_json_scalar() {  # bare true/false/integer, otherwise a quoted string
  case "$1" in
    true|false) printf '%s' "$1" ;;
    ''|*[!0-9]*) jq_safe "$1" ;;
    *) printf '%s' "$1" ;;
  esac
}

emit_result() {
  local out first=true k n r
  out="{\"changed\": $CHANGED, \"failed\": $FAILED, \"msg\": $(jq_safe "$MSG"), \"rc\": $RC"
  out+=", \"cache_updated\": $CACHE_UPDATED"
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
  if [ -n "${SUPPLIED[name]:-}" ]; then
    out+="\"name\": ["
    for n in ${names[@]+"${names[@]}"}; do
      $first || out+=", "
      first=false
      out+="$(jq_safe "$n")"
    done
    out+="]"
  fi
  for k in state update_cache cache_valid_time upgrade deb autoremove purge only_upgrade \
           force_apt_get default_release install_recommends allow_unauthenticated allow_downgrade \
           allow_change_held_packages dpkg_options fail_on_autoremove lock_timeout \
           auto_install_module_deps use_sudo; do
    [ -n "${SUPPLIED[$k]:-}" ] || continue
    [ "$first" = true ] || out+=", "
    first=false
    out+="\"$k\": $(_json_scalar "${!k}")"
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

# ---- Argument parsing: brother aliases are mapped to the canonical name ----
_unknown=()
_notyet=()
for _arg in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  _k="${_arg%%=*}"
  _v="${_arg#*=}"
  case "$_k" in
    package|pkg) _k=name ;;
    allow-downgrade|allow_downgrades|allow-downgrades) _k=allow_downgrade ;;
    allow-unauthenticated) _k=allow_unauthenticated ;;
    default-release) _k=default_release ;;
    install-recommends) _k=install_recommends ;;
    update-cache) _k=update_cache ;;
  esac
  case "$_k" in
    name)
      SUPPLIED[name]=1
      IFS=',' read -ra _items <<< "$_v"
      for _i in ${_items[@]+"${_items[@]}"}; do names+=("$_i"); done
      ;;
    state|update_cache|cache_valid_time|upgrade|deb|autoremove|purge|only_upgrade|force_apt_get|\
    default_release|install_recommends|allow_unauthenticated|allow_downgrade|\
    allow_change_held_packages|dpkg_options|fail_on_autoremove|lock_timeout|\
    auto_install_module_deps|use_sudo)
      SUPPLIED[$_k]=1
      printf -v "$_k" '%s' "$_v"
      ;;
    autoclean|clean|force|policy_rc_d|update_cache_retries|update_cache_retry_max_delay)
      _notyet+=("$_k")
      ;;
    _ansible_*) ;;
    *) _unknown+=("$_k") ;;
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

case "$state" in
  present|absent|latest) ;;
  build-dep|fixed) fail "state=$state is not supported yet (see docs/COVERAGE.md)" ;;
  *) fail "state must be one of: present, absent, latest, build-dep, fixed; got '$state'" ;;
esac

case "$use_sudo" in
  auto|true|false) ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac

for _b in update_cache autoremove purge only_upgrade force_apt_get install_recommends \
          allow_unauthenticated allow_downgrade allow_change_held_packages fail_on_autoremove \
          auto_install_module_deps; do
  _v="${!_b}"
  [ -z "$_v" ] && continue
  _n="$(_norm_bool "$_v")"
  [ "$_n" = INVALID ] && fail "$_b must be a boolean (true/false/yes/no); got '$_v'"
  printf -v "$_b" '%s' "$_n"
done

for _i in cache_valid_time lock_timeout; do
  _v="${!_i}"
  [ -z "$_v" ] && continue
  [[ "$_v" =~ ^[0-9]+$ ]] || fail "$_i must be a non-negative integer; got '$_v'"
  printf -v "$_i" '%s' "$((10#$_v))"
done
[ -z "$lock_timeout" ] && lock_timeout=60

# ansible sends YAML yes/no as true/false
case "$upgrade" in
  true) upgrade=yes ;;
  false|"") upgrade=no ;;
esac
case "$upgrade" in
  no|yes|safe|full|dist) ;;
  *) fail "upgrade must be one of: no, yes, safe, full, dist; got '$upgrade'" ;;
esac

case "$deb" in
  *://*) fail "deb=<url> is not supported yet (see docs/COVERAGE.md)" ;;
  "") ;;
  /*) ;;
  *) fail "deb must be an absolute path; got '$deb'" ;;
esac

if [ -n "$dpkg_options" ] && ! [[ "$dpkg_options" =~ ^[A-Za-z0-9_,-]+$ ]]; then
  fail "dpkg_options must be a comma separated list of dpkg force options (e.g. force-confdef,force-confold); got '$dpkg_options'"
fi

for _p in ${names[@]+"${names[@]}"}; do
  if [ -z "$_p" ] || [[ "$_p" =~ [[:space:]] ]]; then
    fail "name must be a package name without whitespace; got '$_p'"
  fi
  [[ "$_p" != -* ]] || fail "name must not start with '-' (it would be read as an option); got '$_p'"
done

if [ -z "${SUPPLIED[name]:-}${SUPPLIED[deb]:-}${SUPPLIED[update_cache]:-}${SUPPLIED[upgrade]:-}${SUPPLIED[autoremove]:-}" ]; then
  fail "one of name, deb, update_cache, upgrade, autoremove is required"
fi

# ---- Backend + sudo ----
_command_exists() { command -v "$1" >/dev/null 2>&1; }

if [ "$force_apt_get" = true ]; then
  _command_exists apt-get || fail "Requested backend 'apt-get' (force_apt_get=true) but apt-get is not installed on the target system."
  APT_BIN="apt-get"
elif _command_exists apt; then
  APT_BIN="apt"
fi

if [ "$use_sudo" = true ] || { [ "$use_sudo" = auto ] && [ "$(id -u)" -ne 0 ]; }; then
  _command_exists sudo || fail "sudo is required (use_sudo=$use_sudo, not root) but is not installed. Run as root or set use_sudo=false."
  SUDO_PREFIX="sudo -n"
fi

# ---- apt flags shared by every apt invocation ----
FLAGS=()
if [ -n "$default_release" ]; then FLAGS+=(-t "$default_release"); fi
if [ "$allow_unauthenticated" = true ]; then FLAGS+=(--allow-unauthenticated); fi
if [ "$allow_downgrade" = true ]; then FLAGS+=(--allow-downgrades); fi
if [ "$allow_change_held_packages" = true ]; then FLAGS+=(--allow-change-held-packages); fi
if [ -n "$dpkg_options" ]; then
  IFS=',' read -ra _dopts <<< "$dpkg_options"
  for _o in "${_dopts[@]}"; do
    if [ -n "$_o" ]; then FLAGS+=(-o "Dpkg::Options::=--$_o"); fi
  done
fi
case "$install_recommends" in
  true) FLAGS+=(--install-recommends) ;;
  false) FLAGS+=(--no-install-recommends) ;;
esac
FLAGS+=(-o "DPkg::Lock::Timeout=$lock_timeout")
# apt must never prompt (brother APT_ENV_VARS: DEBIAN_FRONTEND=noninteractive,
# DEBIAN_PRIORITY=critical). Through sudo they are passed as NAME=value
# arguments, because env_reset drops the caller's environment; the command sudo
# runs stays apt/apt-get. needrestart (Ubuntu's apt hook) also honours
# DEBIAN_FRONTEND=noninteractive and then does not open its whiptail dialog.
APT_ENV=(DEBIAN_FRONTEND=noninteractive DEBIAN_PRIORITY=critical)

# ---- run_apt <args...>: real (sudo) run; appends STDOUT/STDERR; returns apt's rc ----
run_apt() {
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
    RESULTS+=("check mode: would run ${SUDO_PREFIX:+$SUDO_PREFIX }${APT_ENV[*]} $APT_BIN $*")
    return 0
  fi
  local errf out rc=0
  errf="$(mktemp)"
  # shellcheck disable=SC2086
  if [ -n "$SUDO_PREFIX" ]; then
    out="$($SUDO_PREFIX "${APT_ENV[@]}" "$APT_BIN" -y "${FLAGS[@]}" "$@" 2>"$errf")" || rc=$?
  else
    out="$(export "${APT_ENV[@]}"; "$APT_BIN" -y "${FLAGS[@]}" "$@" 2>"$errf")" || rc=$?
  fi
  STDOUT+="$out"
  STDERR+="$(cat "$errf")"
  rm -f "$errf"
  [ "$rc" -eq 0 ] || RC="$rc"
  return "$rc"
}

# ---- sim_apt <args...>: `apt -s` simulation, no sudo; result in SIM_OUT ----
sim_apt() {
  local errf rc=0
  errf="$(mktemp)"
  SIM_OUT="$(LC_ALL=C "$APT_BIN" -s -y "${FLAGS[@]}" "$@" 2>"$errf")" || rc=$?
  if [ "$rc" -ne 0 ]; then
    STDERR+="$(cat "$errf")"
    rm -f "$errf"
    RC="$rc"
    fail "apt simulation failed ($APT_BIN -s $*): ${STDERR:-no output}"
  fi
  rm -f "$errf"
}
sim_changes() { grep -qE '^(Inst|Remv|Purg) ' <<< "$SIM_OUT"; }

# ---- pkg_info <name>: sets PKG_ST (i installed, c config-files, "" unknown) and PKG_VER ----
pkg_info() {
  local line st
  PKG_ST=""
  PKG_VER=""
  while IFS= read -r line; do
    st="${line:1:1}"
    if [ "$st" = i ] || [ -z "$PKG_ST" ] || [ "$PKG_ST" = n ]; then
      PKG_ST="$st"
      PKG_VER="${line#*|}"
    fi
  done < <(LC_ALL=C dpkg-query -W -f='${db:Status-Abbrev}|${Version}\n' "$1" 2>/dev/null || true)
}

# ---- age of the apt cache in seconds (brother: update-success-stamp, else lists dir) ----
cache_age() {
  local f m
  for f in /var/lib/apt/periodic/update-success-stamp /var/lib/apt/lists; do
    if [ -e "$f" ] && m="$(stat -c %Y "$f" 2>/dev/null)"; then
      echo $(( $(date +%s) - m ))
      return 0
    fi
  done
  return 1
}

_glob_re='[]*?[/]'

# ---- 1. cache update ----
_want_update=false
[ "$update_cache" = true ] && _want_update=true
if [ -n "$cache_valid_time" ] && [ "$cache_valid_time" -gt 0 ]; then
  _want_update=true
  if _age="$(cache_age)" && [ "$_age" -le "$cache_valid_time" ]; then _want_update=false; fi
fi
if [ "$_want_update" = true ]; then
  run_apt update || fail "Failed to update apt cache (exit code $RC): $STDERR"
  CACHE_UPDATED=true
fi

# ---- 2. local .deb ----
if [ -n "$deb" ]; then
  [ "$state" = present ] || fail "deb only supports state=present"
  [ -f "$deb" ] || fail "Local .deb file not found: $deb"
  _dname="$(dpkg-deb -f "$deb" Package 2>/dev/null | sed 's/^Package: *//' || true)"
  _dver="$(dpkg-deb -f "$deb" Version 2>/dev/null | sed 's/^Version: *//' || true)"
  _same=false
  if [ -n "$_dname" ] && [ -n "$_dver" ]; then
    pkg_info "$_dname"
    [ "$PKG_ST" = i ] && [ "$PKG_VER" = "$_dver" ] && _same=true
  fi
  if [ "$_same" = true ]; then
    RESULTS+=("Already installed: $_dname $_dver")
  else
    run_apt install "$deb" || fail "Failed to install .deb: $STDERR"
    CHANGED=true
    RESULTS+=("Installed local .deb: $deb")
  fi
fi

# ---- 3. upgrade ----
if [ "$upgrade" != no ]; then
  case "$upgrade" in full|dist) _ucmd=dist-upgrade ;; *) _ucmd=upgrade ;; esac
  _uextra=()
  [ "$fail_on_autoremove" = true ] && _uextra+=(--no-remove)
  sim_apt "$_ucmd" ${_uextra[@]+"${_uextra[@]}"}
  if sim_changes; then
    run_apt "$_ucmd" ${_uextra[@]+"${_uextra[@]}"} || fail "Upgrade failed: $STDERR"
    CHANGED=true
    RESULTS+=("System upgraded ($upgrade)")
  else
    RESULTS+=("No packages to upgrade")
  fi
fi

# ---- 4. packages ----
if [ ${#names[@]} -gt 0 ]; then
  _want=()
  _simspecs=()
  case "$state" in
    present|latest)
      _extra=()
      [ "$only_upgrade" = true ] && _extra+=(--only-upgrade)
      [ "$fail_on_autoremove" = true ] && _extra+=(--no-remove)
      for _spec in "${names[@]}"; do
        _base="${_spec%%=*}"
        _ver=""
        case "$_spec" in *=*) _ver="${_spec#*=}" ;; esac
        if [[ "$_base" =~ $_glob_re ]]; then _simspecs+=("$_spec"); continue; fi
        pkg_info "$_base"
        if [ "$only_upgrade" = true ] && [ "$PKG_ST" != i ]; then
          RESULTS+=("Skipped (not installed, only_upgrade): $_spec")
        elif [ "$state" = latest ]; then
          _simspecs+=("$_spec")
        elif [ "$PKG_ST" = i ] && { [ -z "$_ver" ] || [[ "$PKG_VER" == $_ver ]]; }; then
          RESULTS+=("Package already installed: $_spec")
        else
          _want+=("$_spec")
        fi
      done
      if [ ${#_simspecs[@]} -gt 0 ]; then
        sim_apt install ${_extra[@]+"${_extra[@]}"} "${_simspecs[@]}"
        if sim_changes; then _want+=("${_simspecs[@]}"); else RESULTS+=("Already up to date: ${_simspecs[*]}"); fi
      fi
      if [ ${#_want[@]} -gt 0 ]; then
        run_apt install ${_extra[@]+"${_extra[@]}"} "${_want[@]}" || fail "Failed to install packages: $STDERR"
        CHANGED=true
        RESULTS+=("Installed: ${_want[*]}")
      fi
      ;;
    absent)
      _rcmd=remove
      [ "$purge" = true ] && _rcmd=purge
      for _spec in "${names[@]}"; do
        _base="${_spec%%=*}"
        if [[ "$_base" =~ $_glob_re ]]; then _simspecs+=("$_base"); continue; fi
        pkg_info "$_base"
        if [ "$PKG_ST" = i ] || { [ "$purge" = true ] && [ "$PKG_ST" = c ]; }; then
          _want+=("$_base")
        else
          RESULTS+=("Package already absent: $_base")
        fi
      done
      if [ ${#_simspecs[@]} -gt 0 ]; then
        sim_apt "$_rcmd" "${_simspecs[@]}"
        if sim_changes; then _want+=("${_simspecs[@]}"); else RESULTS+=("Already absent: ${_simspecs[*]}"); fi
      fi
      if [ ${#_want[@]} -gt 0 ]; then
        run_apt "$_rcmd" "${_want[@]}" || fail "Failed to remove packages: $STDERR"
        CHANGED=true
        RESULTS+=("Removed: ${_want[*]}")
      fi
      ;;
  esac
fi

# ---- 5. autoremove (alone or after the other steps) ----
if [ "$autoremove" = true ]; then
  _aextra=()
  [ "$purge" = true ] && _aextra+=(--purge)
  sim_apt autoremove ${_aextra[@]+"${_aextra[@]}"}
  if sim_changes; then
    run_apt autoremove ${_aextra[@]+"${_aextra[@]}"} || fail "autoremove failed: $STDERR"
    CHANGED=true
    RESULTS+=("Autoremoved unused packages")
  else
    RESULTS+=("No unused packages to autoremove")
  fi
fi

# ---- Result ----
# A cache refresh on its own is reported as a change (as ansible.builtin.apt does).
if [ -z "${SUPPLIED[name]:-}${SUPPLIED[deb]:-}${SUPPLIED[autoremove]:-}" ] && [ "$upgrade" = no ]; then
  CHANGED="$CACHE_UPDATED"
fi

if [ "$CHANGED" = true ]; then
  MSG="apt: changes applied"
  [ "${ANSIBLE_CHECK_MODE:-false}" = true ] && MSG="apt: check mode, changes would be applied"
else
  MSG="apt: already in the desired state"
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
