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
# ansible-module: bash.yum
# description: Manages packages with yum — pure Bash. Mirrors ansible.builtin.yum (ansible-core 2.16 spec).
#   Callable as `bash.yum:` in Ansible playbooks.
#   Calls sudo -n internally when running as non-root, respecting fine-grained
#   sudoers policies. No reliance on Ansible's become system.
#   Read-only work (rpm -q, list, group list, check-update) runs without sudo;
#   only the transaction itself (install/upgrade/remove/makecache/autoremove) uses sudo -n.
# options (see docs/bash.yum.md for the full table and status of each option):
#   name (alias pkg), state, enablerepo, disablerepo, exclude, autoremove, update_cache
#   (alias expire-cache), update_only, allow_downgrade (dnf5 only), disable_gpg_check,
#   skip_broken, installroot, download_only, download_dir, cacheonly, bugfix, security,
#   conf_file, validate_certs, sslverify, releasever, install_weak_deps, disable_excludes,
#   disable_plugin, enable_plugin, list, use_backend, use_sudo , install_repoquery (accepted, n/a for bash modules)
#   lock_timeout: rejected ("not supported yet (see docs/COVERAGE.md)")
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
MODULE_NAME="bash.yum"
FLAVOR="yum"
CHANGED=false
FAILED=false
MSG=""
RC=0
RESULTS=()
STDOUT=""
STDERR=""
PREDICT=true
PKG_BIN=""
IS_DNF=true
IS_DNF5=false
SUDO_PREFIX=""
FLAGS=()
RPM=(rpm)
declare -A SUPPLIED=()

# ---- Defaults (brother defaults) ----
name=""
state="present"
enablerepo=""
disablerepo=""
exclude=""
disable_plugin=""
enable_plugin=""
autoremove=false
update_cache=false
update_only=false
allow_downgrade=false
allowerasing=false
best=""
nobest=false
disable_gpg_check=false
skip_broken=false
installroot="/"
download_only=false
download_dir=""
cacheonly=false
bugfix=false
security=false
conf_file=""
validate_certs=true
sslverify=true
releasever=""
install_weak_deps=true
disable_excludes=""
list=""
install_repoquery=true
use_backend="auto"
use_sudo="auto"

_LIST_KEYS=" name enablerepo disablerepo exclude disable_plugin enable_plugin "
_BOOL_KEYS=" autoremove update_cache update_only allow_downgrade allowerasing best nobest disable_gpg_check skip_broken download_only cacheonly bugfix security validate_certs sslverify install_weak_deps install_repoquery "
_STR_KEYS=" state installroot download_dir conf_file releasever disable_excludes list use_backend use_sudo "
_KNOWN="$_LIST_KEYS$_BOOL_KEYS$_STR_KEYS"
_KNOWN="${_KNOWN// allowerasing / }"; _KNOWN="${_KNOWN// best / }"; _KNOWN="${_KNOWN// nobest / }"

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

_json_scalar() {
  case "$1" in
    true|false) printf '%s' "$1" ;;
    *) jq_safe "$1" ;;
  esac
}

_json_list() {  # CSV -> JSON list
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
  for k in $_KNOWN lock_timeout; do
    [ -n "${SUPPLIED[$k]:-}" ] || continue
    $first || out+=", "
    first=false
    if [[ "$_LIST_KEYS" == *" $k "* ]]; then
      out+="\"$k\": $(_json_list "${!k}")"
    else
      out+="\"$k\": $(_json_scalar "${!k}")"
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

# ---- Parse arguments (brother aliases mapped to the canonical name) ----
_unknown=()
_notyet=()
for _arg in ${ANSIBLE_ARGS[@]+"${ANSIBLE_ARGS[@]}"}; do
  _k="${_arg%%=*}"
  _v="${_arg#*=}"
  case "$_k" in
    pkg) _k=name ;;
    expire-cache) _k=update_cache ;;
  esac
  case "$_k" in
    lock_timeout) _notyet+=("$_k") ;;
    _ansible_*) ;;
    *)
      if [[ "$_KNOWN" == *" $_k "* ]]; then
        if [[ "$_LIST_KEYS" == *" $_k "* ]]; then
          # lists accumulate (name + pkg), trimmed, CSV
          [ "$_k" = name ] || _v="${_v// /}"
          if [ -n "${!_k}" ] && [ -n "$_v" ]; then printf -v "$_k" '%s' "${!_k},$_v"; else printf -v "$_k" '%s' "${!_k}$_v"; fi
        else
          printf -v "$_k" '%s' "$_v"
        fi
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

for _b in $_BOOL_KEYS; do
  _v="${!_b}"
  [ -z "$_v" ] && continue
  _n="$(_norm_bool "$_v")"
  [ "$_n" = INVALID ] && fail "$_b must be a boolean (true/false/yes/no); got '$_v'"
  printf -v "$_b" '%s' "$_n"
done

case "$state" in
  present|installed) state=present ;;
  absent|removed) state=absent ;;
  latest) ;;
  *) fail "state must be one of: absent, present, installed, removed, latest; got '$state'" ;;
esac
case "$use_backend" in
  auto|dnf|dnf4|dnf5|yum|yum4) ;;
  *) fail "use_backend must be one of: auto, dnf, dnf4, dnf5, yum, yum4; got '$use_backend'" ;;
esac
case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;;
  yes) use_sudo=true ;;
  no) use_sudo=false ;;
  *) fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac
for _p in conf_file installroot download_dir; do
  _v="${!_p}"
  if [ -n "$_v" ] && [[ "$_v" != /* ]]; then fail "$_p must be an absolute path; got '$_v'"; fi
done
if [ "$state" = absent ]; then
  for _p in bugfix security; do
    [ "${!_p}" != true ] || fail "$_p requires state=present or latest; got state='$state'"
  done
fi
if [ -z "${SUPPLIED[name]:-}${SUPPLIED[list]:-}${SUPPLIED[update_cache]:-}${SUPPLIED[autoremove]:-}" ]; then
  fail "one of name, list, update_cache, autoremove is required"
fi
if [ "$list" != "" ] && [[ "$list" =~ [[:space:]] ]]; then
  fail "list must be a package name or one of available, installed, updates, upgrades, extras, obsoletes, recent; got '$list'"
fi

# names: comma list, items trimmed, empty dropped (specs may contain spaces: "pkg >= 1.0")
names=()
IFS=',' read -ra _items <<< "$name"
for _i in ${_items[@]+"${_items[@]}"}; do
  _i="${_i#"${_i%%[![:space:]]*}"}"; _i="${_i%"${_i##*[![:space:]]}"}"
  [ -n "$_i" ] && names+=("$_i")
done
# a leading '-' would be read as an option by rpm/dnf
for _i in ${names[@]+"${names[@]}"}; do
  [[ "$_i" != -* ]] || fail "name must not start with '-' (it would be read as an option); got '$_i'"
done
[[ "$list" != -* ]] || fail "list must not start with '-' (it would be read as an option); got '$list'"

# ---- Backend + sudo ----
_command_exists() { command -v "$1" >/dev/null 2>&1; }

case "$use_backend" in
  dnf5) _command_exists dnf5 || fail "Requested backend 'dnf5' but dnf5 is not installed on the target system."; PKG_BIN=dnf5 ;;
  dnf|dnf4|yum4) _command_exists dnf || fail "Requested backend '$use_backend' but dnf is not installed on the target system."; PKG_BIN=dnf ;;
  *)
    if _command_exists dnf5; then PKG_BIN=dnf5
    elif _command_exists dnf; then PKG_BIN=dnf
    elif [ "$FLAVOR" = yum ] && _command_exists yum; then PKG_BIN=yum
    else fail "No supported package manager found on the target system (looked for dnf5, dnf, yum)."
    fi
    ;;
esac
if [ "$PKG_BIN" = yum ]; then
  # yum on EL8+ is a shim for dnf; legacy yum (EL7) lacks the dnf-only flags
  "$PKG_BIN" --version 2>/dev/null | grep -qi dnf || IS_DNF=false
fi
if [ "$PKG_BIN" = dnf5 ] || { [ "$IS_DNF" = true ] && "$PKG_BIN" --version 2>/dev/null | head -3 | grep -qi dnf5; }; then
  IS_DNF5=true
fi
if [ "$allow_downgrade" = true ] && [ "$IS_DNF5" != true ]; then
  fail "allow_downgrade is not supported yet (see docs/COVERAGE.md)"
fi

if [ "$use_sudo" = true ] || { [ "$use_sudo" = auto ] && [ "$(id -u)" -ne 0 ]; }; then
  _command_exists sudo || fail "sudo is required (use_sudo=$use_sudo, not root) but is not installed. Run as root or set use_sudo=false."
  SUDO_PREFIX="sudo -n"
fi
if [ "$installroot" != "/" ]; then RPM=(rpm --root "$installroot"); fi

# ---- Flags shared by every transaction ----
FLAGS=()
if [ "$disable_gpg_check" = true ]; then FLAGS+=(--nogpgcheck); fi
if [ "$skip_broken" = true ]; then FLAGS+=(--skip-broken); fi
if [ "$allowerasing" = true ]; then FLAGS+=(--allowerasing); fi
if [ "$best" = true ]; then FLAGS+=(--best); fi
if [ "$best" = false ] || [ "$nobest" = true ]; then FLAGS+=(--nobest); fi
if [ "$cacheonly" = true ]; then FLAGS+=(-C); fi
if [ -n "$conf_file" ]; then FLAGS+=(-c "$conf_file"); fi
if [ -n "$releasever" ]; then FLAGS+=("--releasever=$releasever"); fi
if [ "$installroot" != "/" ]; then FLAGS+=("--installroot=$installroot"); fi
if [ "$download_only" = true ]; then FLAGS+=(--downloadonly); fi
if [ -n "$download_dir" ]; then FLAGS+=("--downloaddir=$download_dir"); fi
if [ -n "$disable_excludes" ]; then FLAGS+=("--disableexcludes=$disable_excludes"); fi
if [ "$validate_certs" = false ] || [ "$sslverify" = false ]; then FLAGS+=(--setopt=sslverify=0); fi
if [ "$install_weak_deps" = false ] && [ "$IS_DNF" = true ]; then FLAGS+=(--setopt=install_weak_deps=False); fi
if [ "$allow_downgrade" = true ]; then FLAGS+=(--allow-downgrade); fi
_csv_flags() {  # _csv_flags <flag-prefix> <csv>
  local i items
  IFS=',' read -ra items <<< "$2"
  for i in ${items[@]+"${items[@]}"}; do FLAGS+=("$1$i"); done
}
_csv_flags --enablerepo= "$enablerepo"
_csv_flags --disablerepo= "$disablerepo"
_csv_flags --disableplugin= "$disable_plugin"
_csv_flags --enableplugin= "$enable_plugin"
_csv_flags --exclude= "$exclude"
_FILTER=()
if [ "$bugfix" = true ]; then _FILTER+=(--bugfix); fi
if [ "$security" = true ]; then _FILTER+=(--security); fi

# ---- run_pm <cmd> [args]: real run via sudo; appends STDOUT/STDERR; returns rc ----
run_pm() {
  local cmd="$1" out errf rc=0 extra=()
  shift
  case "$cmd" in install|upgrade) extra=(${_FILTER[@]+"${_FILTER[@]}"}) ;; esac
  # Removals drop unneeded dependencies only with autoremove, like the brother
  # (conf.clean_requirements_on_remove = autoremove); the dnf default is true.
  if [ "$cmd" = remove ] || { [ "$cmd" = group ] && [ "${1:-}" = remove ]; }; then
    if [ "$autoremove" = true ]; then extra=(--setopt=clean_requirements_on_remove=True)
    else extra=(--setopt=clean_requirements_on_remove=False); fi
  fi
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
    RESULTS+=("check mode: would run ${SUDO_PREFIX:+$SUDO_PREFIX }$PKG_BIN -y ${FLAGS[*]+${FLAGS[*]} }${extra[*]+${extra[*]} }$cmd $*")
    return 0
  fi
  errf="$(mktemp)"
  # shellcheck disable=SC2086
  out="$($SUDO_PREFIX "$PKG_BIN" -y "${FLAGS[@]+"${FLAGS[@]}"}" ${extra[@]+"${extra[@]}"} "$cmd" "$@" 2>"$errf")" || rc=$?
  STDOUT+="$out"
  STDERR+="$(cat "$errf")"
  rm -f "$errf"
  [ "$rc" -eq 0 ] || RC="$rc"
  return "$rc"
}

# ---- apply <description> <cmd> [args]: run a transaction; changed = installed set differs ----
_snap() { "${RPM[@]}" -qa --qf '%{NEVRA}\n' 2>/dev/null | sort | md5sum; }
apply() {
  local desc="$1" before after
  shift
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
    run_pm "$@"
    [ "$PREDICT" = true ] && CHANGED=true
    return 0
  fi
  before="$(_snap)"
  run_pm "$@" || fail "Failed to $desc (exit code $RC): $STDERR"
  after="$(_snap)"
  if [ "$before" != "$after" ] && [ "$download_only" != true ]; then
    CHANGED=true
    RESULTS+=("$desc: changed")
  else
    RESULTS+=("$desc: nothing to do")
  fi
}

# ---- query helpers (no sudo) ----
pkg_installed() {
  local s="$1"
  if [[ "$s" =~ [*?\[] ]]; then [ -n "$("${RPM[@]}" -qa "$s" 2>/dev/null)" ]; return; fi
  "${RPM[@]}" -q "$s" >/dev/null 2>&1 || "${RPM[@]}" -q --whatprovides "$s" >/dev/null 2>&1
}
group_installed() {
  local out
  if [ "$IS_DNF" = true ]; then out="$("$PKG_BIN" -q group list --installed "$1" 2>/dev/null || true)"
  else out="$("$PKG_BIN" -q group list installed "$1" 2>/dev/null || true)"; fi
  grep -qiF -- "$1" <<< "$out"
}
update_available() {  # rc 100 = updates available
  local rc=0
  "$PKG_BIN" -q check-update ${_FILTER[@]+"${_FILTER[@]}"} "$@" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 100 ]
}

# ---- list mode (no sudo, read-only) ----
if [ -n "$list" ]; then
  _lout=""
  _lrc=0
  _lout="$("$PKG_BIN" -q list "$list" 2>/dev/null)" || _lrc=$?
  if [ "$_lrc" -gt 1 ]; then fail "Failed to list '$list' (exit code $_lrc)"; fi
  while IFS= read -r _line; do
    case "$_line" in
      ""|"Installed Packages"|"Available Packages"|"Available Upgrades"|"Obsoleting Packages"|"Extra Packages"|"Recently Added Packages"|"Last metadata"*) ;;
      *) RESULTS+=("$_line") ;;
    esac
  done <<< "$_lout"
  MSG="${#RESULTS[@]} entries for list '$list'"
  emit_result
fi

# ---- cache refresh ----
if [ "$update_cache" = true ]; then
  PREDICT=false
  apply "update cache" makecache
  CHANGED=false   # refreshing metadata is not a change of the installed set
fi

# ---- packages ----
_groups=()
_pkgs=()
for _spec in ${names[@]+"${names[@]}"}; do
  case "$_spec" in
    @*) _groups+=("${_spec#@}") ;;
    *) _pkgs+=("$_spec") ;;
  esac
done

_todo=()
_upg=()
case "$state" in
  present)
    for _spec in ${_pkgs[@]+"${_pkgs[@]}"}; do
      if pkg_installed "$_spec" && [[ "$_spec" != *.rpm ]] && [[ "$_spec" != *://* ]]; then
        RESULTS+=("Already installed: $_spec")
      else
        _todo+=("$_spec")
      fi
    done
    PREDICT=true
    [ ${#_todo[@]} -gt 0 ] && apply "install ${_todo[*]}" install "${_todo[@]}"
    for _g in ${_groups[@]+"${_groups[@]}"}; do
      if group_installed "$_g"; then RESULTS+=("Group already installed: $_g"); else apply "install group $_g" group install "$_g"; CHANGED=true; fi
    done
    ;;
  latest)
    for _spec in ${_pkgs[@]+"${_pkgs[@]}"}; do
      if [ "$_spec" = "*" ] || pkg_installed "$_spec"; then
        _upg+=("$_spec")
      elif [ "$update_only" = true ]; then
        RESULTS+=("Not installed, skipped (update_only): $_spec")
      else
        _todo+=("$_spec")
      fi
    done
    PREDICT=true
    [ ${#_todo[@]} -gt 0 ] && apply "install ${_todo[*]}" install "${_todo[@]}"
    if [ ${#_upg[@]} -gt 0 ]; then
      PREDICT=false
      if [ "${ANSIBLE_CHECK_MODE:-false}" = true ]; then
        if [ "${_upg[0]}" = "*" ]; then update_available && PREDICT=true
        else update_available "${_upg[@]}" && PREDICT=true; fi
      fi
      if [ "${_upg[0]}" = "*" ]; then apply "upgrade all packages" upgrade
      else apply "upgrade ${_upg[*]}" upgrade "${_upg[@]}"; fi
    fi
    for _g in ${_groups[@]+"${_groups[@]}"}; do
      if [ "$update_only" = true ] && ! group_installed "$_g"; then
        RESULTS+=("Group not installed, skipped (update_only): $_g")
      else
        PREDICT=true
        apply "upgrade group $_g" group upgrade "$_g"
      fi
    done
    ;;
  absent)
    for _spec in ${_pkgs[@]+"${_pkgs[@]}"}; do
      if ! pkg_installed "$_spec"; then RESULTS+=("Already absent: $_spec")
      elif [[ "$_spec" =~ [*?\[] ]] || "${RPM[@]}" -q "$_spec" >/dev/null 2>&1; then _todo+=("$_spec")
      else
        # Only a provide (virtual name or file path, e.g. wget -> wget2-wget on
        # Fedora 45) is installed: remove the providing packages like the
        # brother does; the dnf5 command line would not match the provide.
        while IFS= read -r _p; do [ -n "$_p" ] && _todo+=("$_p"); done \
          < <("${RPM[@]}" -q --whatprovides "$_spec" --qf '%{NEVRA}\n' 2>/dev/null)
      fi
    done
    PREDICT=true
    [ ${#_todo[@]} -gt 0 ] && apply "remove ${_todo[*]}" remove "${_todo[@]}"
    for _g in ${_groups[@]+"${_groups[@]}"}; do
      if group_installed "$_g"; then apply "remove group $_g" group remove "$_g"; CHANGED=true; else RESULTS+=("Group already absent: $_g"); fi
    done
    ;;
esac

# ---- autoremove (alone or after the other steps) ----
if [ "$autoremove" = true ]; then
  PREDICT=false
  if [ "${ANSIBLE_CHECK_MODE:-false}" = true ] && [ "$IS_DNF" = true ]; then
    [ -n "$("$PKG_BIN" -q repoquery --unneeded 2>/dev/null)" ] && PREDICT=true
  fi
  apply "autoremove unneeded packages" autoremove
fi

if [ "$CHANGED" = true ]; then
  MSG="yum: changes applied"
  [ "${ANSIBLE_CHECK_MODE:-false}" = true ] && MSG="yum: check mode, changes would be applied"
else
  MSG="yum: already in the desired state"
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
