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
# ansible-module: bash.yum_repository
# description: Pure-Bash replacement for ansible.builtin.yum_repository. Writes
#   (state=present) or removes (state=absent) one [section] in
#   <reposdir>/<file>.repo. Like the brother, the section is rebuilt from the
#   given parameters (keys sorted, booleans as 1/0); other sections in the same
#   file are kept, and the file is deleted when its last section is removed.
#   Writes: temp file created via sudo -n in reposdir, renamed over the target.
# options: see docs/bash.yum_repository.md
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

# Repo keys written verbatim as "key = value": s=string b=bool l=list (newline
# separated in the file) w=list (space separated).
declare -A T=(
  [bandwidth]=s [cost]=s [deltarpm_percentage]=s [include]=s [metadata_expire]=s
  [metalink]=s [mirrorlist]=s [password]=s [priority]=s [proxy]=s [proxy_password]=s
  [proxy_username]=s [retries]=s [sslcacert]=s [sslclientcert]=s [sslclientkey]=s
  [throttle]=s [timeout]=s [username]=s [failovermethod]=s [ip_resolve]=s
  [countme]=b [enabled]=b [enablegroups]=b [gpgcheck]=b [module_hotfixes]=b
  [repo_gpgcheck]=b [s3_enabled]=b [skip_if_unavailable]=b [sslverify]=b
  [baseurl]=l [gpgkey]=l [exclude]=w [includepkgs]=w
)
declare -A ALIAS=([excludepkgs]=exclude [ca_cert]=sslcacert [client_cert]=sslclientcert
  [client_key]=sslclientkey [validate_certs]=sslverify [attr]=attributes)
NS_OPTS=" attributes group mode owner selevel serole setype seuser unsafe_writes "
SECRET=" password proxy_password "

declare -A P=()   # given repo keys -> value
name="" description="" have_desc=false file="" reposdir="/etc/yum.repos.d" state="present" use_sudo="auto"
S="" dest=""

_jstr() {
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"; [[ "$s" == *[[:cntrl:]]* ]] && { local _i _x _c; for _i in {1..8} 11 12 {14..31} 127; do printf -v _x %02x "$_i"; printf -v _c "\\x$_x"; s="${s//$_c/\\u00$_x}"; done; }
  printf '"%s"' "$s"
}
_emit() {  # _emit <changed> <failed> <msg>
  local a k v
  a="\"name\": $(_jstr "$name"), \"state\": $(_jstr "$state"), \"reposdir\": $(_jstr "$reposdir")"
  [ -z "$file" ] || a+=", \"file\": $(_jstr "$file")"
  [ "$have_desc" = false ] || a+=", \"description\": $(_jstr "$description")"
  for k in $(printf '%s\n' "${!P[@]}" | LC_ALL=C sort); do
    v="${P[$k]}"; [[ "$SECRET" == *" $k "* ]] && v="********"
    case "${T[$k]}" in b) a+=", \"$k\": $v" ;; *) a+=", \"$k\": $(_jstr "$v")" ;; esac
  done
  a+=", \"use_sudo\": $(_jstr "$use_sudo")"
  printf '{"changed": %s, "failed": %s, "msg": %s, "repo": %s, "state": %s, "dest": %s, "invocation": {"module_args": {%s}}}\n' \
    "$1" "$2" "$(_jstr "$3")" "$(_jstr "$name")" "$(_jstr "$state")" "$(_jstr "$dest")" "$a" >>"$_bm_res"
  [ "$2" = true ] && exit 1
  exit 0
}
_fail() { _emit false true "$1"; }
_norm_bool() { case "${1,,}" in true|yes|on|1) echo true;; false|no|off|0) echo false;; *) echo INVALID;; esac; }

# ---- Parse + validate (before any host access) ----
_unknown="" _ns="" _err=""
for arg in "$@"; do
  case "$arg" in *=*) k="${arg%%=*}"; v="${arg#*=}" ;; *) continue ;; esac
  [ -z "${ALIAS[$k]:-}" ] || k="${ALIAS[$k]}"
  case "$k" in
    name) name="$v" ;;
    description) description="$v"; have_desc=true ;;
    file) file="$v" ;;
    reposdir) reposdir="$v" ;;
    state) state="$v" ;;
    use_sudo) use_sudo="$v" ;;
    *)
      if [ -n "${T[$k]:-}" ]; then
        if [ "${T[$k]}" = b ]; then
          b="$(_norm_bool "$v")"
          if [ "$b" = INVALID ]; then [ -n "$_err" ] || _err="$k must be a boolean (true/false/yes/no); got '$v'"
          else P[$k]="$b"; fi
        else P[$k]="$v"; fi
      elif [[ "$NS_OPTS" == *" $k "* ]]; then [ -n "$_ns" ] || _ns="$k"
      else _unknown+="${_unknown:+, }$k"; fi ;;
  esac
done
[ -z "$_unknown" ] || _fail "Unsupported parameter(s): $_unknown"
[ -z "$_ns" ] || _fail "$_ns is not supported yet (see docs/COVERAGE.md)"
[ -z "$_err" ] || _fail "$_err"

[ -n "$name" ] || _fail "name is required"
_re='^[A-Za-z0-9._:-]+$'
[[ "$name" =~ $_re ]] || _fail "name must be a repo id of letters, digits, '.', '_', ':' or '-' without whitespace or '/'; got '$name'"
case "$state" in present|absent) ;; *) _fail "state must be one of: present, absent; got '$state'" ;; esac
case "${use_sudo,,}" in
  auto|true|false) use_sudo="${use_sudo,,}" ;; yes) use_sudo=true ;; no) use_sudo=false ;;
  *) _fail "use_sudo must be one of: auto, true, false, yes, no; got '$use_sudo'" ;;
esac
if [ -n "$file" ]; then
  _re='^[A-Za-z0-9._-]+$'
  [[ "$file" =~ $_re ]] || _fail "file must be a filename (letters, digits, '.', '_', '-') without path separators or whitespace; got '$file'"
fi
[[ "$reposdir" == /* && "$reposdir" != *$'\n'* ]] || _fail "reposdir must be an absolute path; got '$reposdir'"
for k in description "${!P[@]}"; do
  if [ "$k" = description ]; then v="$description"; else v="${P[$k]}"; fi
  case "$v" in *$'\n'*|*$'\r'*) _fail "$k must be a single line without newlines" ;; esac
done
case "${P[failovermethod]:-roundrobin}" in roundrobin|priority) ;; *) _fail "failovermethod must be one of: roundrobin, priority; got '${P[failovermethod]}'" ;; esac
case "${P[ip_resolve]:-4}" in 4|6|IPv4|IPv6|whatever) ;; *) _fail "ip_resolve must be one of: 4, 6, IPv4, IPv6, whatever; got '${P[ip_resolve]}'" ;; esac
if [ "$state" = present ]; then
  [ -n "${P[baseurl]:-}${P[mirrorlist]:-}${P[metalink]:-}" ] || _fail "state is present but any of the following are missing: baseurl, mirrorlist, metalink"
  [ "$have_desc" = true ] || _fail "state is present but all of the following are missing: description"
fi

[ -d "$reposdir" ] || _fail "Repo directory '$reposdir' does not exist."
dest="$reposdir/${file:-$name}.repo"
case "$use_sudo" in
  true) S="sudo -n" ;;
  auto) [ "$(id -u)" -eq 0 ] || S="sudo -n" ;;
esac

W="$(mktemp -d "${TMPDIR:-/tmp}/bash.yum_repository.XXXXXX")" || _fail "cannot create a temp directory"
trap 'rm -rf "$W"' EXIT

# ---- New section (keys sorted like the brother; bools 1/0; lists joined) ----
if [ "$state" = present ]; then
  P[name]="$description"; T[name]=s
  {
    printf '[%s]\n' "$name"
    for k in $(printf '%s\n' "${!P[@]}" | LC_ALL=C sort); do
      v="${P[$k]}"
      case "${T[$k]}" in
        b) [ "$v" = true ] && v=1 || v=0 ;;
        l) v="${v//,/$'\n\t'}" ;;
        w) v="${v//,/ }" ;;
      esac
      printf '%s = %s\n' "$k" "$v"
    done
  } > "$W/section"
  unset 'P[name]'
fi

# ---- Current file (repo files are world-readable; sudo cat only if not) ----
exists=false
if [ -e "$dest" ]; then
  exists=true
  if [ -r "$dest" ]; then cat -- "$dest" > "$W/src" || _fail "cannot read $dest"
  else $S cat -- "$dest" > "$W/src" 2>"$W/err" || _fail "cannot read $dest: $(cat "$W/err")"; fi
else
  : > "$W/src"
fi

# canon <file>: the [name] section as sorted key=value lines (comments/blank
# lines dropped, keys lower-cased, continuation lines joined) for comparison.
canon() {
  SEC="$name" awk '
    function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
    /^\[/ { s = $0; sub(/^\[/, "", s); sub(/\][ \t\r]*$/, "", s); insec = (s == ENVIRON["SEC"]); last = ""; next }
    !insec || /^[ \t]*$/ || /^[#;]/ { next }
    /^[ \t]/ && last != "" { val[last] = val[last] "|" trim($0); next }
    index($0, "=") { k = tolower(trim(substr($0, 1, index($0, "=") - 1))); val[k] = trim(substr($0, index($0, "=") + 1)); last = k }
    END { for (k in val) print k "=" val[k] }' "$1" | LC_ALL=C sort
}
# rest of the file without the [name] section
SEC="$name" awk '
  /^\[/ { s = $0; sub(/^\[/, "", s); sub(/\][ \t\r]*$/, "", s); skip = (s == ENVIRON["SEC"]) }
  !skip' "$W/src" > "$W/rest"
had_section=false
grep -qxF "[$name]" "$W/src" && had_section=true

if [ "$state" = present ]; then
  if [ "$had_section" = true ] && [ "$(canon "$W/src")" = "$(canon "$W/section")" ]; then _emit false false ""; fi
  { cat "$W/rest"; [ -s "$W/rest" ] && [ -n "$(tail -n 1 "$W/rest")" ] && echo; cat "$W/section"; } > "$W/new"
  msg="repository $name written to $dest"
else
  [ "$had_section" = true ] || _emit false false ""
  cp "$W/rest" "$W/new"
  msg="repository $name removed from $dest"
fi
[ "${ANSIBLE_CHECK_MODE:-false}" = true ] && _emit true false "$msg"

# ---- Write / remove (as root via sudo -n when non-root) ----
if ! grep -q '^\[' "$W/new"; then
  $S rm -f -- "$dest" 2>"$W/err" || _fail "Cannot remove empty repo file $dest: $(cat "$W/err")"
  _emit true false "$msg"
fi
t="$($S mktemp "$reposdir/.${dest##*/}.XXXXXX" 2>"$W/err")" || _fail "cannot create temp file in $reposdir: $(cat "$W/err")"
_wfail() { $S rm -f -- "$t" 2>/dev/null; _fail "Problems handling file $dest: $1"; }
if [ "$exists" = true ]; then
  $S cp -p -- "$dest" "$t" 2>"$W/err" || _wfail "$(cat "$W/err")"
else
  $S chmod 0644 -- "$t" 2>"$W/err" || _wfail "$(cat "$W/err")"
fi
$S tee -- "$t" < "$W/new" > /dev/null 2>"$W/err" || _wfail "$(cat "$W/err")"
$S mv -f -- "$t" "$dest" 2>"$W/err" || _wfail "$(cat "$W/err")"
_emit true false "$msg"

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
