#!/bin/sh
# Copyright (C) SonarSource Sàrl
# For more information, see https://sonarsource.com/legal/
# mailto:info AT sonarsource DOT com

# tirion-installer-contract: 2

# The setup helper of a Tirion build, for macOS and Linux. Tirion's installer
# downloads it with the build it installs, a release's from the release's
# tag, and Tirion's update runs it to finish the install. No manifest or
# signature covers this file: the installer trusts it as the repository
# serves it at that tag. To install Tirion, see the options or remove
# Tirion, run that installer, the install command:
#   curl -fsSL https://raw.githubusercontent.com/tirioncode/tirion/main/install.sh | sh -s -- --help
#
# Run for an update, over the tirion already in TIRION_INSTALL_DIR
# (TIRION_INSTALL_CURRENT=1), it checks that this tirion starts and, on
# macOS, carries SonarSource's Developer ID, then makes new terminals find it
# and records the update channel, each where the update asks for it. Run by
# hand, it first downloads Tirion CLI alone, from
# https://github.com/tirioncode/tirion/releases, into $HOME/.local/bin or the
# folder TIRION_INSTALL_DIR names, for the user who runs it, without
# administrator rights, and records the release channel unless a variable
# says otherwise. It installs no Tirion Desktop and keeps no record of the
# install, so the installer's --uninstall leaves that tirion in place.
#
# To make new terminals find tirion it adds a line to your shell's startup
# files, such as .zshrc or .profile, which loads a file it writes under
# $HOME/.config/tirion (fish: a file in its conf.d). It leaves them alone
# with TIRION_INSTALL_PATH_UPDATE=0, or where an installer runs it and does
# not ask for them.
#
# A download is held to its .sha256 file, then, on Linux, to the archive's
# .asc signature by SonarSource's release key, which needs gpg or gpgv; on
# macOS, to SonarSource's Developer ID on tirion, and to that .asc signature
# where gpg or gpgv is installed and it can be downloaded. Releases from
# another address, which TIRION_INSTALL_BASE_URL names, require neither.
#
# --help says what this helper is and installs nothing. It takes no other
# argument: every setting is a variable, listed below.

# For maintainers --------------------------------------------------------------
#
# The rest of this comment, and the comments through the file, are for the
# people who change it.
#
# Tirion's root installer, which the installers run: it installs tirion into
# TIRION_INSTALL_DIR, or with TIRION_INSTALL_CURRENT sets up the tirion
# already there, makes it reachable from new shells, through an environment
# file the shell's startup files source that puts that folder first on PATH,
# and records the update channel.
#
# The installers a person runs are scripts/install-dogfood.sh and
# scripts/install-dogfood.ps1, which the public home also publishes as its
# install.sh and install.ps1, the public install command:
#   curl -fsSL https://raw.githubusercontent.com/tirioncode/tirion/main/install.sh | sh
# They stage the root installer of the build they install, this file as the
# public home serves it at installer/install.sh at the release's tag, and
# Tirion's update runs it once the build is in place. Run by hand, it
# installs Tirion CLI alone from the public releases.
#
# The marker above names the contract this installer keeps with the
# installers that run it: they read the marker before they run this one, and
# hand it only the variables below that its contract names. A contract only
# gains variables; one this installer does not know is ignored.
#
# Honored environment variables:
#   TIRION_INSTALL_DIR   Directory the tirion binary is installed into
#                         (default: $HOME/.local/bin).
#   TIRION_INSTALL_TAG   Release tag to install (default: latest release).
#   TIRION_INSTALL_EXPECTED_VERSION
#                         Optional release version from trusted metadata.
#                         The downloaded tirion must report it before the
#                         installed one is replaced.
#   TIRION_INSTALL_BASE_URL
#                         Base URL releases are downloaded from. Defaults to
#                         https://github.com/tirioncode/tirion/releases/download.
#                         Mainly useful for CI smoke tests against a local
#                         file:// mirror. A download from another base than
#                         the default is trusted as that address is: it
#                         requires neither the release key's signature on
#                         Linux nor, unless
#                         TIRION_INSTALL_REQUIRE_DEVELOPER_ID asks for it,
#                         SonarSource's Developer ID on macOS.
#   TIRION_INSTALL_CHECKSUM_BASE_URL
#                         Base URL the matching .sha256 sidecar is downloaded
#                         from. When set, the checksum is fetched from
#                         ${TIRION_INSTALL_CHECKSUM_BASE_URL}/${tag}/${archive}.sha256
#                         instead of alongside the archive. This lets the
#                         checksum live on a second origin so a single-origin
#                         compromise (e.g. release-publish token theft on
#                         github.com) cannot swap both files.
#   TIRION_GPG_KEY_PATH  Path to a public key the release archive's .asc
#                         signature is checked with in place of SonarSource's
#                         release key, which this script carries. On Linux an
#                         install from the official releases requires that
#                         signature, with gpg or gpgv; elsewhere a published
#                         one is checked where either is installed.
#   TIRION_INSTALL_PATH_UPDATE
#                         1 configures new shells to find tirion; 0 leaves
#                         every shell startup file as it is. It defaults to 1,
#                         and to 0 when another installer runs this one, as
#                         TIRION_INSTALL_EXPECTED_VERSION or TIRION_INSTALL_LABEL
#                         shows: such a caller asks for it.
#   TIRION_INSTALL_ENV   Space-separated NAME=value entries new shells get
#                         too, such as TIRION_TELEMETRY_CONTEXT=dogfood. A name
#                         is upper case; a value holds letters, digits and
#                         _ . , : / @ % + = - alone.
#   TIRION_INSTALL_ENV_ID
#                         A lower-case word naming this installation's
#                         activation: the environment file
#                         $HOME/.config/tirion/ID-env.sh, the fish file
#                         conf.d/tirion-ID.fish and its variable tirion_ID_bin.
#                         Without it they are env.sh, tirion.fish and tirion_bin.
#   TIRION_INSTALL_ENV_LABEL
#                         Words the startup files' comment names the
#                         environment with: `# Tirion LABEL environment`.
#   TIRION_INSTALL_ENV_FILE
#                         The environment file the startup files source.
#   TIRION_INSTALL_FISH_CONFIG
#                         The fish configuration file, for a fish shell.
#   TIRION_INSTALL_MANAGED_BY
#                         Who the generated files say manages them, on their
#                         first line: `# Managed by WHO.` (default install.sh).
#   TIRION_INSTALL_SHELL The shell to configure, by name; by default the one
#                         that launched the installer, else $SHELL.
#   TIRION_INSTALL_SHELL_PROFILE
#                         One POSIX startup file to configure instead of the
#                         shell's own.
#   TIRION_INSTALL_CHANNEL
#                         The update channel the installed tirion records once
#                         it is in place (`tirion update channel NAME`); a
#                         failure is a warning. A person's own run from the
#                         official releases records release where it is
#                         unset, so a copy the dogfood installer put in place
#                         follows the releases from then on; another
#                         installer's run that names none, and an empty
#                         value, record nothing.
#   TIRION_INSTALL_EVENTS_FILE
#                         A file the installer appends its progress to, one
#                         JSON object per line in the update progress format
#                         (crates/asc-core/src/update_progress.rs): its
#                         steps, its warnings, the background service and
#                         a failure. The installer that runs this one reports
#                         the selection and the end itself.
#   TIRION_INSTALL_LABEL The installer that runs this one, as the lines a
#                         person reads name it, such as `Tirion dogfood`. This
#                         installer's own progress then goes to standard
#                         error. Another installer reports the background
#                         service itself, so this one notes it only when a
#                         person runs it.
#   TIRION_INSTALL_CURRENT
#                         1 keeps the tirion already in TIRION_INSTALL_DIR, which
#                         must report TIRION_INSTALL_EXPECTED_VERSION when that
#                         is set, and only sets it up: its macOS signature,
#                         new shells and the update channel.
#   TIRION_INSTALL_OWE_SHELL_SETUP
#                         1 ends a run that left new shells lacking what the
#                         setup gives them, a file it could not change for
#                         any reason or a login shell that reads none of
#                         them, with status 75 once all else is done, after
#                         its warning: a caller that owes the setup until it
#                         is done, as an update does, tries it again later.
#   TIRION_INSTALL_REQUIRE_DEVELOPER_ID
#                         1 requires SonarSource's Developer ID signature on
#                         macOS, as the official release archives carry,
#                         even from another TIRION_INSTALL_BASE_URL.

set -eu

# The marked contract above as docs/product/compatibility.toml registers it,
# `installer-contract`: the marker counts from the root installers without
# one, which keep contract 1, so the registry's revision 1 is contract 2.
# shellcheck disable=SC2034
INSTALLER_CONTRACT_REVISION=1

# The public home the release workflow publishes each release to, the
# publicHome of release-targets.json.
REPO="tirioncode/tirion"
DEFAULT_BASE_URL="https://github.com/${REPO}/releases/download"
LATEST_API_URL="https://api.github.com/repos/${REPO}/releases/latest"
# SonarSource's Apple team. codesign holds a signature to the designated
# requirement, which names the team in the leaf certificate Apple issued, so a
# certificate whose subject merely reads like SonarSource's does not pass; the
# Authority and TeamIdentifier lines codesign displays give the readable
# refusals. The requirement begins with `=`, which codesign reads as
# requirement text rather than a file's path.
MACOS_TEAM_ID="4ZTCVDL4KL"
MACOS_SIGNING_AUTHORITY="Authority=Developer ID Application: SonarSource Sarl (4ZTCVDL4KL)"
MACOS_TEAM_IDENTIFIER="TeamIdentifier=4ZTCVDL4KL"
MACOS_SIGNING_REQUIREMENT="=anchor apple generic and certificate leaf[subject.OU] = \"$MACOS_TEAM_ID\""
# The public home's install command, which installs both apps, and where a
# person reports a release this installer refuses for a fault of its own.
INSTALL_COMMAND="curl -fsSL https://raw.githubusercontent.com/tirioncode/tirion/main/install.sh | sh"
ISSUES_URL="https://github.com/tirioncode/tirion/issues"

# Git Bash, MSYS and Cygwin run this script on Windows, where tirion installs
# from PowerShell, with the public home's PowerShell install command.
case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*)
    printf '%s\n' "install.sh: this installer is for macOS and Linux; on Windows, run in PowerShell: \$installer = (iwr -UseBasicParsing -ErrorAction Stop 'https://raw.githubusercontent.com/tirioncode/tirion/main/install.ps1').Content; & ([scriptblock]::Create([string] \$installer))" >&2
    exit 1
    ;;
  *) ;;
esac

# Without HOME the install folder must be named; new shells are then set up
# by hand.
if [ -z "${HOME:-}" ] && [ -z "${TIRION_INSTALL_DIR:-}" ]; then
  printf '%s\n' 'install.sh: HOME is not set; set TIRION_INSTALL_DIR to the folder tirion goes into' >&2
  exit 1
fi
INSTALL_DIR="${TIRION_INSTALL_DIR:-$HOME/.local/bin}"
TAG="${TIRION_INSTALL_TAG:-}"
BASE_URL="${TIRION_INSTALL_BASE_URL:-$DEFAULT_BASE_URL}"
CHECKSUM_BASE_URL="${TIRION_INSTALL_CHECKSUM_BASE_URL:-$BASE_URL}"
GPG_KEY_PATH="${TIRION_GPG_KEY_PATH:-}"
LABEL="${TIRION_INSTALL_LABEL:-}"
EVENTS_FILE="${TIRION_INSTALL_EVENTS_FILE:-}"
CHANNEL="${TIRION_INSTALL_CHANNEL:-}"
# The words of a refusal a step already said, which a later step does not
# say again.
REFUSAL_SAID=""
ENV_ID="${TIRION_INSTALL_ENV_ID:-}"
ENV_LABEL="${TIRION_INSTALL_ENV_LABEL:-}"
ENV_ENTRIES="${TIRION_INSTALL_ENV:-}"
MANAGED_BY="${TIRION_INSTALL_MANAGED_BY:-install.sh}"
SHELL_PROFILE="${TIRION_INSTALL_SHELL_PROFILE:-}"
FAILURE_KIND=installer
COLOR=0
if [ "${TERM:-}" != dumb ] && [ -z "${NO_COLOR+x}" ] && [ -t 1 ]; then
  COLOR=1
fi
# Whether the terminal's locale is UTF-8. Elsewhere the lines a person reads
# take ASCII in place of each typographic character, and events keep them.
TERMINAL_UTF8=0
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
  *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) TERMINAL_UTF8=1 ;;
  *)
    case "$(locale charmap 2>/dev/null)" in
      [Uu][Tt][Ff]-8|[Uu][Tt][Ff]8) TERMINAL_UTF8=1 ;;
      *) ;;
    esac
    ;;
esac

# One line of the progress the caller reads, in the update progress format.
emit_event() {
  [ -n "$EVENTS_FILE" ] || return 0
  printf '{"v":1,"event":"%s"%s}\n' "$1" "${2:+,$2}" >> "$EVENTS_FILE" 2>/dev/null || true
}

# $1 as a JSON string, quotes included. Bytes past ASCII pass unchanged, so
# UTF-8 text stays itself.
json_quote() {
  JSON_QUOTE_VALUE="$1" LC_ALL=C awk 'BEGIN {
    for (i = 1; i < 32; i++) escaped[sprintf("%c", i)] = sprintf("\\u%04x", i)
    escaped["\n"] = "\\n"; escaped["\r"] = "\\r"; escaped["\t"] = "\\t"
    escaped["\""] = "\\\""; escaped["\\"] = "\\\\"
    value = ENVIRON["JSON_QUOTE_VALUE"]
    quoted = "\""
    for (i = 1; i <= length(value); i++) {
      c = substr(value, i, 1)
      quoted = quoted ((c in escaped) ? escaped[c] : c)
    }
    printf "%s\"", quoted
  }'
}

# The sed program that writes each typographic character as the ASCII it
# reads as, byte by byte: no-break spaces, the middle dot, the multiplication
# sign, hyphens and dashes, quotes, the ellipsis, bullets, arrows, the warning
# sign, check marks and crosses, blocks, then box drawing's horizontal lines,
# its vertical lines and the rest of it, each as the PowerShell installers
# write it. Letters stay as they are.
terminal_ascii_program() {
  printf 's/\302\240/ /g\ns/\342\200\257/ /g\ns/\302\267/-/g\ns/\303\227/x/g\n'
  printf 's/\342\200[\220-\225]/-/g\ns/\342\200[\230-\233]/\047/g\ns/\342\200[\234-\237]/"/g\n'
  printf 's/\342\200\246/.../g\ns/\342\200\242/*/g\ns/\342\227\217/*/g\n'
  printf 's/\342\206\220/<-/g\ns/\342\206\221/^/g\ns/\342\206\222/->/g\ns/\342\206\223/v/g\n'
  printf 's/\342\207\222/=>/g\ns/\342\232\240/!/g\ns/\342\234[\223\224]/ok/g\ns/\342\234[\225-\230]/x/g\n'
  printf 's/\342\226[\200-\237]/#/g\n'
  printf 's/\342\224[\200\201\204\205\210\211]/-/g\ns/\342\225[\214\215\220\264\266\270\272\274\276]/-/g\n'
  printf 's/\342\224[\202\203\206\207\212\213]/|/g\ns/\342\225[\216\217\221\265\267\271\273\275\277]/|/g\n'
  printf 's/\342\224[\200-\277]/+/g\ns/\342\225[\200-\277]/+/g\n'
}

# $1 as a terminal shows it: as written in a UTF-8 locale, else in ASCII.
terminal_text() {
  if [ "$TERMINAL_UTF8" -eq 1 ]; then
    printf '%s' "$1"
  else
    printf '%s' "$1" | LC_ALL=C sed -e "$TERMINAL_ASCII"
  fi
}
TERMINAL_ASCII=""
[ "$TERMINAL_UTF8" -eq 1 ] || TERMINAL_ASCII="$(terminal_ascii_program)"

# A failure: its sentence, and on a line of its own the raw cause behind
# it, FAILURE_CAUSE, where the step that failed kept one.
FAILURE_CAUSE=""
err() {
  emit_event failed "\"kind\":\"$FAILURE_KIND\",\"text\":$(json_quote "$*")"
  printf 'install.sh: %s\n' "$(terminal_text "$*")" >&2
  [ -z "$FAILURE_CAUSE" ] || printf 'install.sh: cause: %s\n' "$(terminal_text "$FAILURE_CAUSE")" >&2
  exit 1
}

# This installer's own progress: what a person running it alone follows, and
# what a calling installer keeps for a failure's details.
info() {
  if [ -n "$LABEL" ]; then
    printf 'install.sh: %s\n' "$(terminal_text "$*")" >&2
  else
    printf 'install.sh: %s\n' "$(terminal_text "$*")"
  fi
}

warn() {
  printf 'install.sh: %s\n' "$(terminal_text "$*")" >&2
}

# A line the person reads, in the voice of the installer they ran.
say() {
  if [ "$COLOR" -eq 1 ]; then
    printf '\033[36m%s:\033[0m %s\n' "${LABEL:-install.sh}" "$(terminal_text "$*")"
  else
    printf '%s: %s\n' "${LABEL:-install.sh}" "$(terminal_text "$*")"
  fi
}

# A warning the person reads: the install stands, but something needs them.
caution() {
  caution_kind="$1"
  shift
  emit_event warning "\"kind\":\"$caution_kind\",\"text\":$(json_quote "$*")"
  if [ "$COLOR" -eq 1 ]; then
    printf '\033[33m%s: %s\033[0m\n' "${LABEL:-install.sh}" "$(terminal_text "$*")"
  else
    printf '%s: %s\n' "${LABEL:-install.sh}" "$(terminal_text "$*")"
  fi
}

have() {
  command -v "$1" >/dev/null 2>&1
}

require() {
  have "$1" || err "missing required tool: $1"
}

is_true() {
  case "$2" in
    1|true|TRUE|yes|YES|on|ON) return 0 ;;
    0|false|FALSE|no|NO|off|OFF|'') return 1 ;;
    *) err "$1 must be 1 or 0, got: $2" ;;
  esac
}

validate_absolute_path() {
  case "$2" in
    /*) ;;
    *) err "$1 must be absolute: $2" ;;
  esac
  case "$2" in
    *'
'*) err "$1 must not contain a newline" ;;
    *) ;;
  esac
}

# What --help and -h print: what this helper is, the installer to run for
# anything else, and the variables a person's own run is most likely to set.
usage() {
  # The variables stay as written, for the shell the person sets them in.
  # shellcheck disable=SC2016
  printf '%s\n' \
    'Tirion setup helper' \
    '' \
    'Usage: sh install.sh          Set up Tirion CLI for this user.' \
    '       sh install.sh --help   Show this help without installing.' \
    '' \
    "This is the setup step of a Tirion release. Tirion's installer downloads" \
    'and checks Tirion, and the update it starts runs this helper to finish:' \
    'it checks the tirion in place, sets up new terminals and records the' \
    'update channel. Run by itself, it downloads the latest Tirion CLI, checks' \
    'it and installs it alone, for this user.' \
    '' \
    'To install Tirion CLI and Tirion Desktop, to see the options, or to' \
    "remove Tirion, run Tirion's installer instead:" \
    "  $INSTALL_COMMAND -s -- --help" \
    '' \
    'This helper takes no options. Variables configure it:' \
    '  TIRION_INSTALL_DIR          The folder tirion goes into.' \
    '                              Default: $HOME/.local/bin' \
    '  TIRION_INSTALL_TAG          The tag of the release to install, such as' \
    '                              v0.2.0.952. Default: the latest release' \
    '  TIRION_INSTALL_PATH_UPDATE  0 leaves your shell startup files unchanged.' \
    '' \
    'The comments at the top of this file describe every variable.'
}

# The arguments. This helper takes none: the installers that run it give it
# its settings in variables, and so does a person. --help and -h say what it
# is and end the run. Anything else is refused here, before anything is
# downloaded or changed, so an option meant for the install command, such as
# --uninstall, never installs Tirion CLI.
if [ "$#" -gt 0 ]; then
  given_argument="$1"
  case "$given_argument" in
    --help|-h)
      usage
      exit 0
      ;;
    *) err "Can't run this setup helper with ${given_argument:-an empty argument}, which it doesn't take · nothing changed · run Tirion's installer instead, which lists its options with: $INSTALL_COMMAND -s -- --help" ;;
  esac
fi

validate_absolute_path "TIRION_INSTALL_DIR" "$INSTALL_DIR"
case "$INSTALL_DIR" in
  *:*) err "TIRION_INSTALL_DIR must not contain a colon, which separates the folders on PATH: $INSTALL_DIR" ;;
  *) ;;
esac
[ -z "$EVENTS_FILE" ] || validate_absolute_path "TIRION_INSTALL_EVENTS_FILE" "$EVENTS_FILE"
# Another installer runs this one when it names the version it expects, or
# itself. Such a caller reports the outcome and the background service in its
# own words, and the shell startup files change only when it asks for that:
# a caller that predates this contract configures them itself.
CALLER=0
if [ -n "${TIRION_INSTALL_EXPECTED_VERSION:-}" ] || [ -n "$LABEL" ]; then
  CALLER=1
fi
PATH_UPDATE_ASKED=0
[ -z "${TIRION_INSTALL_PATH_UPDATE+x}" ] || PATH_UPDATE_ASKED=1
if [ "$CALLER" -eq 1 ] && [ "$PATH_UPDATE_ASKED" -eq 0 ]; then
  PATH_UPDATE=0
elif is_true TIRION_INSTALL_PATH_UPDATE "${TIRION_INSTALL_PATH_UPDATE:-1}"; then
  PATH_UPDATE=1
else
  PATH_UPDATE=0
fi
if is_true TIRION_INSTALL_CURRENT "${TIRION_INSTALL_CURRENT:-0}"; then
  KEEP_CURRENT=1
else
  KEEP_CURRENT=0
fi
# A person's own install from the official releases moves the installation to
# the release channel; another installer names the channel it wants.
if [ -z "${TIRION_INSTALL_CHANNEL+x}" ] && [ "$CALLER" -eq 0 ] && [ "$BASE_URL" = "$DEFAULT_BASE_URL" ]; then
  CHANNEL=release
fi
if is_true TIRION_INSTALL_REQUIRE_DEVELOPER_ID "${TIRION_INSTALL_REQUIRE_DEVELOPER_ID:-0}" \
    || [ "$BASE_URL" = "$DEFAULT_BASE_URL" ]; then
  REQUIRE_DEVELOPER_ID=1
else
  REQUIRE_DEVELOPER_ID=0
fi
case "$ENV_ID" in
  *[!a-z0-9]*|[!a-z]*) [ -z "$ENV_ID" ] || err "TIRION_INSTALL_ENV_ID must be a lower-case word: $ENV_ID" ;;
  *) ;;
esac
case "$ENV_LABEL$MANAGED_BY" in
  *[!A-Za-z0-9\ ._/-]*) err "TIRION_INSTALL_ENV_LABEL and TIRION_INSTALL_MANAGED_BY hold letters, digits, spaces and . _ / - alone" ;;
  *) ;;
esac
# The channels an installer names: release, and the one of the internal
# builds, which their installer names. A person who names another is told
# the one the public releases have.
case "$CHANNEL" in
  ''|dogfood|release) ;;
  *) err "Can't record the update channel $CHANNEL · nothing changed · set TIRION_INSTALL_CHANNEL to release, or unset it, then run this command again" ;;
esac

# Whether the dogfood installer's record in INSTALL_DIR names Tirion Desktop,
# which it installed beside the tirion there. Any other line of the record,
# and the record itself, stays as it is: the next update of the installation
# rewrites it.
records_tirion_desktop() {
  dogfood_record="$INSTALL_DIR/.tirion-dogfood-install"
  [ -f "$dogfood_record" ] || return 1
  case "$(sed -n '1p' "$dogfood_record")" in
    '# Managed by scripts/install-dogfood.'*) ;;
    *) return 1 ;;
  esac
  grep -q '^tirion-desktop-path=.' "$dogfood_record"
}

# A person's own run installs Tirion CLI alone, and the app moves with the
# command line, so it leaves an installation that holds the app as it is,
# before anything downloads: the install command updates both. Another
# installer, which runs this one, owns what it installs there.
if [ "$CALLER" -eq 0 ] && [ "$KEEP_CURRENT" -eq 0 ] && records_tirion_desktop; then
  err "Couldn't install Tirion in $INSTALL_DIR · Tirion Desktop is part of the installation there, and this installer installs Tirion CLI alone · nothing changed · update both with: $INSTALL_COMMAND"
fi
for env_entry in $ENV_ENTRIES; do
  case "$env_entry" in
    [A-Z]*=*) ;;
    *) err "TIRION_INSTALL_ENV entries must be NAME=value: $env_entry" ;;
  esac
  case "${env_entry%%=*}" in
    *[!A-Z0-9_]*|PATH|HOME|SHELL|IFS|ENV|PS1|PS2|PS4|CDPATH)
      err "TIRION_INSTALL_ENV cannot set ${env_entry%%=*}" ;;
    *) ;;
  esac
  case "${env_entry#*=}" in
    *[!A-Za-z0-9_.,:/@%+=-]*) err "TIRION_INSTALL_ENV value for ${env_entry%%=*} holds a character a startup file would need to quote" ;;
    *) ;;
  esac
done

require uname
require mkdir
require chmod

# Waited command runs ------------------------------------------------------

# The program a step started and waits for, which ends with this run.
running_pid=""

# Waits for the program a step started in the background, running_pid, to
# end, however long that takes: its status is the answer. A signal that
# stops this run ends the wait at once, and the program with it (cleanup).
wait_for_program() {
  waited_status=0
  wait "$running_pid" || waited_status=$?
  running_pid=""
  return "$waited_status"
}

# Runs the installed tirion with the arguments after $1, its output and errors
# in the file $1 and nothing on its input, without telemetry or an update
# check, and waits for it to end.
run_tirion() {
  tirion_output="$1"
  shift
  (
    export TIRION_DISABLE_TELEMETRY=1 TIRION_DISABLE_UPDATE_CHECK=1
    exec "$INSTALL_DIR/tirion" "$@"
  ) > "$tirion_output" 2>&1 < /dev/null &
  running_pid=$!
  wait_for_program
}

# The macOS signature --------------------------------------------------------

# A macOS binary from the official releases, or from a caller that asks for
# it, must carry SonarSource's Developer ID signature before it replaces an
# installed one. A local mirror's build, as CI's smoke tests install, carries
# the linker's signature alone. $3 is the step where the signature is not
# SonarSource's: a download matched its release's checksum, so it is that
# release's. codesign reads the binary without running it, so the signature is
# checked before anything runs the download.
verify_macos_signature() {
  signed_binary="$1"
  signed_name="$2"
  unsigned_step="$3"
  [ "$(uname -s)" = Darwin ] && [ "$REQUIRE_DEVELOPER_ID" -eq 1 ] || return 0
  require codesign
  codesign --verify --strict --verbose=2 -R "$MACOS_SIGNING_REQUIREMENT" "$signed_binary" >/dev/null 2>&1 \
    || err "Couldn't verify the Apple signature of $signed_name · nothing changed · $unsigned_step"
  signature_details="$(codesign --display --verbose=4 "$signed_binary" 2>&1)" \
    || err "Couldn't read the Apple signature of $signed_name · nothing changed · run this command again"
  printf '%s\n' "$signature_details" | grep -Fq "$MACOS_SIGNING_AUTHORITY" \
    || err "Couldn't install $signed_name, as it isn't signed by SonarSource's Developer ID · nothing changed · $unsigned_step"
  printf '%s\n' "$signature_details" | grep -Fq "$MACOS_TEAM_IDENTIFIER" \
    || err "Couldn't install $signed_name, as it isn't signed by SonarSource's Apple team · nothing changed · $unsigned_step"
  say "Verified SonarSource Developer ID signatures"
}

# The release signature ------------------------------------------------------

# The fingerprint of the primary key of SonarSource's release key, which
# certifies each subkey a release is signed with. A signature this installer
# checks with the block below must name it as the primary key of the key that
# signed (signature_by_listed_subkey). scripts/check_distribution_contract.py
# holds it to that block.
RELEASE_KEY_PRIMARY="679F1EE92B19609DE816FDE81DB198F93525EC1A"

# SonarSource's release key: that primary key and the signing subkeys
# release_key_subkeys lists. In the repository that is the one subkey
# SonarSource signs releases with, as
# https://binaries.sonarsource.com/sonarsource-public.key publishes it. The
# public home's publication (scripts/ci/publish_public_home.py) writes into
# the installers it publishes the block of every subkey a release of the
# public home was signed with, each certified by that primary key, so a
# published installer checks its own release and the earlier ones whichever
# subkey SonarSource signs with by then. The block holds no revocation: a
# subkey that must not be trusted is left out of it, and of the lines
# beside it, at a publication.
release_key() {
  cat <<'RELEASE_KEY'
-----BEGIN PGP PUBLIC KEY BLOCK-----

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
=qrQg
-----END PGP PUBLIC KEY BLOCK-----
RELEASE_KEY
}

# The signing subkeys of the block release_key gives, one a line: a subkey's
# fingerprint, then the second its lifetime ends at as the primary key
# certified it, counted from 1970, or 0 for a subkey that never expires. A
# release's signature is good only by a subkey that has a line here, and by
# these lines a release stays installable after its subkey's expiry date
# (signature_by_listed_subkey). The publication writes them with the block;
# in the repository the publisher's tests hold them to it.
release_key_subkeys() {
  cat <<'RELEASE_KEY_SUBKEYS'
F6584CC541E37D13894E7F88ECAFEC56B7CA31C7 1810474409
RELEASE_KEY_SUBKEYS
}

# The armored key in the file key_path as the binary keyring gpg and gpgv
# read, on standard output: the Base64 lines after the armor's blank line, up
# to its checksum line. A key file that is not armored is one already.
release_keyring() {
  key_path="$1"
  if grep -q '^-----BEGIN PGP PUBLIC KEY BLOCK-----' "$key_path"; then
    tr -d '\r' <"$key_path" | awk '
      /^-----BEGIN PGP PUBLIC KEY BLOCK-----/ { header = 1; next }
      header && /^$/ { header = 0; body = 1; next }
      /^-----END PGP PUBLIC KEY BLOCK-----/ { body = 0 }
      body && !/^=/ { print }
    ' | base64 -d
  else
    cat "$key_path"
  fi
}

# The options that keep gpg, whose home is $1, from coming by a key it was
# not given, on standard output: from a keyserver, by a lookup of the
# signer's address, or out of the signature itself, as the system's
# configuration can tell it to. gpg reads that configuration whatever its
# home is, and calls a signature good by a key it fetched so. Each option is
# named only where this gpg lists it, as a gpg refuses to run with an option
# it lacks. A gpg that does not list its options, or whose list lacks the
# first of them, which every GnuPG 2 has, gives no option: this then ends
# with a failure, having said so on standard error, and its caller runs no
# gpg, as nothing would keep that run from a key it was not given.
gpg_fetches_no_key() {
  listing_home="$1"
  if ! gpg_options="$(gpg --homedir "$listing_home" --dump-options)" \
      || ! printf '%s\n' "$gpg_options" | grep -qx -e --no-auto-key-retrieve; then
    printf '%s\n' "gpg did not list its options, so it was not run: nothing would keep it from fetching a key" >&2
    return 1
  fi
  for gpg_option in --no-auto-key-retrieve --no-auto-key-locate --no-auto-key-import; do
    if printf '%s\n' "$gpg_options" | grep -qx -e "$gpg_option"; then
      printf ' %s' "$gpg_option"
    fi
  done
}

# Whether the status lines in the file $1 tell of one signature, good in
# every other respect, by a subkey of the lines in the file $2, as
# release_key_subkeys gives them, under the primary key whose fingerprint is
# $3. The signer must have a line whatever the tool's verdict is: gpg, unlike
# gpgv, can come by a key the block does not hold, where the system's
# configuration lets it fetch or import a signer's key, and would call that
# key's signature good.
#
# gpgv and gpg judge a key by today's date: past a subkey's expiry date they
# report every signature it ever made as an expired key's (EXPKEYSIG), the
# ones it made while it was valid among them. Such a signature is good where
# the time it says it was made at comes before the time the signer's line
# gives. That time is the signer's word: whoever holds a subkey's secret can
# date a signature before the subkey's expiry. The block carries no
# revocation, and of an expired subkey that was revoked too gpgv says only
# that it expired. So a subkey that must not be trusted is left out of the
# block and of the lines, and nothing here learns it from a download.
#
# The status ends 0 for such a signature. It ends 11 where a signature the
# tool calls good is by a key without a line, or of another primary key,
# with that key's fingerprint on standard output; and 12 where an expired
# key's signature is not shown to be from before its expiry: one made after
# it, one with an expiry of its own, which an expired key's verdict hides,
# one by a subkey without a line or that never expires, and a time or a line
# in another form than the one read here. Any other status is a verdict that
# is not one signature by one key in the form read here, of twelve fields.
#
# awk gets the name of the lines' file through the environment, which it
# takes as it is: in an assignment it reads a backslash as the start of an
# escape, so a folder named with one would name another file.
signature_by_listed_subkey() {
  listed_status="$1"
  listed_subkeys="$2"
  listed_primary="$3"
  LISTED_SUBKEYS="$listed_subkeys" awk -v primary="$listed_primary" '
    BEGIN {
      subkeys = ENVIRON["LISTED_SUBKEYS"]
      while ((getline line < subkeys) > 0) {
        if (split(line, word, " ") == 2) {
          ends[word[1]] = word[2]
        }
      }
    }
    $1 != "[GNUPG:]" { next }
    $2 == "GOODSIG" { good++; signer = $3 }
    $2 == "EXPKEYSIG" { expired++; signer = $3 }
    $2 == "VALIDSIG" { valid++; fields = NF; fingerprint = $3; made = $5; expires = $6; under = $12 }
    $2 == "BADSIG" || $2 == "ERRSIG" || $2 == "EXPSIG" || $2 == "REVKEYSIG" { others++ }
    END {
      if (good + expired != 1 || valid != 1 || others != 0 || fields != 12) exit 10
      if (length(fingerprint) != 40 || fingerprint !~ /^[0-9A-F]+$/) exit 10
      if (signer != substr(fingerprint, 25) && signer != fingerprint) exit 10
      listed = (under == primary && (fingerprint in ends))
      if (good == 1) {
        if (listed) exit 0
        print fingerprint
        exit 11
      }
      if (!listed) exit 12
      ending = ends[fingerprint]
      if (length(made) > 10 || made !~ /^[0-9]+$/ || expires != "0") exit 12
      if (length(ending) > 10 || ending !~ /^[1-9][0-9]*$/) exit 12
      if (made + 0 < ending + 0) exit 0
      exit 12
    }
  ' "$listed_status"
}

# Whether the detached signature in the file $3 of the file $2 is a good one
# by the key in the file $1, as gpgv checks it or, where gpgv is not
# installed, gpg, either against that key alone, as the keyring file
# release_keyring makes of it. Read that way the key is imported nowhere, so
# the check needs no agent of GnuPG's: gpg asks its agent about every key it
# imports, and fails the import where none can start, as on a system that has
# gpg without gpg-agent. gpgv comes first because it reads the keyring it is
# given and no configuration. gpg reads the system's: it is told to fetch no
# key (gpg_fetches_no_key), and a gpg that cannot be told so is not run, which
# leaves the signature one that could not be checked; and where the system
# keeps its keys with GnuPG's key daemon (use-keyboxd) it leaves every
# keyring file out and finds no key.
#
# The verdict is read from the status lines, as either tool ends with
# success for an expired key's signature and for a revoked key's. For the key
# this installer carries, $4 is the file of the lines release_key_subkeys
# gives and $5 the fingerprint of its primary key: the signature must then be
# one signature by a subkey that has a line, and an expired key's is good
# where it was made before the expiry its line gives
# (signature_by_listed_subkey). A key a person names has neither: any key of
# its file signs, and an expired one signs nothing. A key that was revoked
# makes no good signature, and neither does a signature that carries data or
# an expiry of its own.
#
# Where the signature is not good, SIGNATURE_KIND says which of four it is,
# and SIGNATURE_FAULT says it in words: `refused`, it does not hold, by the
# statuses that refuse it; `other`, it is by a key the tool was not given or
# that has no line, as when this installer is older than the subkey a
# release is signed with; `unread`, it could not be checked because gpg did
# not read the keyring; and `unchecked`, it could not be checked for any
# other reason, as when the keyring cannot be made, the tool cannot run, or
# the signature names an algorithm the tool does not know. SIGNATURE_SAID
# holds what was said of it: the last line the tool said, or this
# installer's own words where the tool's would mislead, as gpgv's are the
# words of a good signature for a key that was revoked or has expired.
# shellcheck disable=SC2034 # The calling installer says the fault's words.
signature_good() {
  signature_key="$1"
  signature_signed="$2"
  signature_file="$3"
  signature_subkeys="${4:-}"
  signature_primary="${5:-}"
  SIGNATURE_KIND=unchecked
  SIGNATURE_FAULT="could not be checked"
  SIGNATURE_SAID=""
  signature_home="$tmpdir/gnupg"
  signature_keyring="$signature_home/release-key.gpg"
  signature_said="$tmpdir/gpg-said"
  signature_status="$tmpdir/gpg-status"
  rm -rf "$signature_home"
  : >"$signature_status"
  signature_tool=""
  signature_ran=0
  if mkdir "$signature_home" 2>"$signature_said" && chmod 700 "$signature_home" 2>"$signature_said" \
      && release_keyring "$signature_key" >"$signature_keyring" 2>"$signature_said"; then
    if [ ! -s "$signature_keyring" ]; then
      printf '%s\n' "no public key could be read from $signature_key" >"$signature_said"
    elif have gpgv; then
      signature_tool=gpgv
      gpgv --homedir "$signature_home" --keyring "$signature_keyring" --status-fd 1 \
          "$signature_file" "$signature_signed" >"$signature_status" 2>"$signature_said" \
        && signature_ran=1
    elif signature_locks="$(gpg_fetches_no_key "$signature_home" 2>"$signature_said")"; then
      signature_tool=gpg
      # Each option is a word of its own.
      # shellcheck disable=SC2086
      gpg --homedir "$signature_home" --no-default-keyring --keyring "$signature_keyring" \
          $signature_locks --batch --status-fd 1 --verify "$signature_file" "$signature_signed" \
          >"$signature_status" 2>"$signature_said" \
        && signature_ran=1
    fi
  fi
  SIGNATURE_SAID="$(sed -n '/[^[:space:]]/h; ${x;p;}' "$signature_said" 2>/dev/null)" || SIGNATURE_SAID=""
  signature_verdict=""
  signature_signer=""
  if grep -Eq '^\[GNUPG:\] (BADSIG|EXPSIG|PLAINTEXT)( |$)' "$signature_status"; then
    signature_verdict=refused
  elif grep -Eq '^\[GNUPG:\] (REVKEYSIG|KEYREVOKED)( |$)' "$signature_status"; then
    signature_verdict=revoked
  elif grep -q '^\[GNUPG:\] ERRSIG ' "$signature_status"; then
    # The reason an ERRSIG line gives, before the signer's fingerprint: 9
    # where the tool has no key for the signer, 4 where it does not know the
    # signature's algorithm.
    case "$(awk '$1 == "[GNUPG:]" && $2 == "ERRSIG" { print $8; exit }' "$signature_status" 2>/dev/null)" in
      9)
        signature_verdict=other
        if [ "$signature_tool" = gpg ] \
            && ! gpg --homedir "$signature_home" --no-default-keyring --keyring "$signature_keyring" \
              --batch --with-colons --list-keys 2>/dev/null | grep -q '^pub:'; then
          signature_verdict=unread
        fi
        ;;
      4) ;;
      *) signature_verdict=refused ;;
    esac
  elif grep -Eq '^\[GNUPG:\] (GOODSIG|EXPKEYSIG) ' "$signature_status"; then
    if [ "$signature_ran" -eq 1 ] && [ -n "$signature_subkeys" ]; then
      signature_listed=0
      signature_signer="$(signature_by_listed_subkey "$signature_status" "$signature_subkeys" "$signature_primary")" \
        || signature_listed=$?
      case "$signature_listed" in
        0) return 0 ;;
        11) signature_verdict=unlisted ;;
        12) signature_verdict=expired ;;
        *) signature_verdict=unreadable ;;
      esac
    elif grep -q '^\[GNUPG:\] EXPKEYSIG ' "$signature_status"; then
      signature_verdict=expired
    elif [ "$signature_ran" -eq 1 ] && grep -q '^\[GNUPG:\] VALIDSIG ' "$signature_status"; then
      return 0
    fi
  fi
  case "$signature_verdict" in
    '') ;;
    unread)
      SIGNATURE_KIND=unread
      SIGNATURE_SAID="gpg did not read the key it was given, as it does where GnuPG keeps keys with its key daemon"
      ;;
    other|unlisted)
      SIGNATURE_KIND=other
      if [ -n "$signature_subkeys" ]; then
        SIGNATURE_FAULT="is by a key this installer does not carry"
      else
        SIGNATURE_FAULT="is by another key than the one named"
      fi
      [ "$signature_verdict" = other ] || SIGNATURE_SAID="it is signed by the key $signature_signer"
      ;;
    *)
      SIGNATURE_KIND=refused
      SIGNATURE_FAULT="does not hold"
      case "$signature_verdict" in
        revoked) SIGNATURE_SAID="the key that signed it was revoked" ;;
        expired) SIGNATURE_SAID="the key that signed it has expired" ;;
        unreadable) SIGNATURE_SAID="it is not one signature in the form this installer reads" ;;
        *) ;;
      esac
      ;;
  esac
  return 1
}

# Holds the downloaded archive to its detached signature by the release key:
# SonarSource's, or the one TIRION_GPG_KEY_PATH names. $1 is 1 where the
# install requires that signature: an install from the official releases on
# Linux, where no signature of the platform's holds the download to
# SonarSource as the Developer ID does on macOS. Elsewhere the signature is
# checked where gpg or gpgv is installed and the release publishes one. A
# signature that is there and is not good stops the install either way, each
# kind with the step that goes on from it (signature_good): one that does not
# hold names an earlier version; one by a key this copy does not carry the
# public install command, whose installer carries the key of every release;
# one gpg could not read its key for, gpgv; and one that could not be
# checked a run again.
verify_release_signature() {
  signature_required="$1"
  if [ -n "$GPG_KEY_PATH" ]; then
    key_words="the key at $GPG_KEY_PATH"
  else
    key_words="SonarSource's release key"
  fi
  if ! have gpg && ! have gpgv; then
    if [ "$signature_required" -eq 0 ]; then
      info "(skipping GPG verify -- neither gpg nor gpgv is installed)"
      return 0
    fi
    err "Couldn't check the signature of $archive, as neither gpg nor gpgv is installed · nothing changed · install GnuPG (the gnupg or gpgv package), then run this command again"
  fi
  if ! fetch "$signature_url" "$tmpdir/$archive.asc" 2>/dev/null; then
    if [ "$signature_required" -eq 0 ]; then
      # The download failed, which a signature that is not published and
      # one that could not be reached both look like here.
      info "(skipping GPG verify -- no .asc signature could be downloaded for $tag)"
      return 0
    fi
    FAILURE_KIND=network
    err "Couldn't download $signature_url · nothing changed · check your connection, then run this command again"
  fi
  if [ -z "$GPG_KEY_PATH" ]; then
    key_file="$tmpdir/release-key.asc"
    key_subkeys="$tmpdir/release-key-subkeys"
    key_primary="$RELEASE_KEY_PRIMARY"
    release_key >"$key_file"
    release_key_subkeys >"$key_subkeys"
  elif [ -f "$GPG_KEY_PATH" ]; then
    key_file="$GPG_KEY_PATH"
    key_subkeys=""
    key_primary=""
  else
    err "Couldn't find the key at $GPG_KEY_PATH · nothing changed · set TIRION_GPG_KEY_PATH to a public key's file, or unset it to check with SonarSource's release key"
  fi
  if signature_good "$key_file" "$tmpdir/$archive" "$tmpdir/$archive.asc" "$key_subkeys" "$key_primary"; then
    info "signature ok · signed by $key_words"
  else
    FAILURE_CAUSE="$SIGNATURE_SAID"
    case "$SIGNATURE_KIND" in
      unread)
        err "Couldn't check the signature of $archive with this system's gpg · nothing changed · install gpgv (the gpgv package), then run this command again"
        ;;
      unchecked)
        err "Couldn't check the signature of $archive · nothing changed · run this command again, and if it fails again, report it at $ISSUES_URL"
        ;;
      other)
        [ -z "$GPG_KEY_PATH" ] \
          || err "Couldn't install Tirion from $archive, as it isn't signed by $key_words · nothing changed · set TIRION_GPG_KEY_PATH to the key that signed it, or unset it to check with SonarSource's release key"
        # The command that does with the current installer what this run
        # does: Tirion CLI alone, of the release this run was asked for
        # where its tag is one that command takes as a version.
        current_options="--no-app"
        case "$TAG" in
          ''|*[!0-9.v]*) ;;
          *) current_options="$current_options --version $TAG" ;;
        esac
        err "Couldn't install Tirion from $archive, as it is signed by a key this installer does not carry · nothing changed · install with the current installer: $INSTALL_COMMAND -s -- $current_options, and if that fails too, report it at $ISSUES_URL"
        ;;
      *) ;;
    esac
    err "Couldn't install Tirion from $archive, as it isn't signed by $key_words · nothing changed · run this command again with TIRION_INSTALL_TAG set to the tag of an earlier version, and report it at $ISSUES_URL"
  fi
}

# New shells -------------------------------------------------------------------

shell_quote() {
  printf "'"
  printf '%s' "$1" | sed "s/'/'\\\\''/g"
  printf "'"
}

fish_double_quote() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\$/\\$/g'
}

# $1 as the text of a PowerShell single-quoted string. PowerShell ends such
# a string at the apostrophe and at each of the four typographic single
# quotes, U+2018 to U+201B, and reads any of them written twice as itself,
# so each is doubled. sed reads bytes in the C locale, and a typographic
# quote is the three bytes of its UTF-8 form, the encoding PowerShell reads
# its profile in.
powershell_single_quote() {
  powershell_text="$1"
  printf '%s' "$powershell_text" | LC_ALL=C sed -e "s/'/''/g" -e "$(printf 's/\342\200[\230-\233]/&&/g')"
}

shell_basename() {
  shell_basename_value="${1##*/}"
  printf '%s' "${shell_basename_value#-}"
}

launching_shell() (
  # Start with our PID: PPID is not available in every POSIX interpreter.
  # The download command adds a sh wrapper, and an installer that runs this
  # one another; walk through such launchers to find the user's shell, with a
  # bound for unavailable or unusual process trees.
  shell_pid="$$"
  shell_depth=0
  while [ "$shell_depth" -lt 12 ]; do
    shell_process="$(ps -p "$shell_pid" -o ppid= -o comm= 2>/dev/null)" || return 0
    read -r shell_parent shell_command <<EOF
$shell_process
EOF
    case "$shell_parent" in
      ''|*[!0-9]*) return 0 ;;
      *) ;;
    esac
    if [ "$shell_pid" != "$$" ]; then
      shell_command="$(shell_basename "$shell_command")"
      case "$shell_command" in
        bash|zsh|fish|ksh)
          printf '%s' "$shell_command"
          return 0
          ;;
        csh|tcsh) return 0 ;;
        sh|dash|ash|env|sudo|doas) ;;
        *) return 0 ;;
      esac
    fi
    [ "$shell_parent" -gt 1 ] && [ "$shell_parent" != "$shell_pid" ] || return 0
    shell_pid="$shell_parent"
    shell_depth=$((shell_depth + 1))
  done
)

select_environment_shell() {
  ENV_SHELL="sh"
  if [ "$PATH_UPDATE" -eq 0 ] || [ -n "$SHELL_PROFILE" ]; then
    return
  fi
  if [ -n "${TIRION_INSTALL_SHELL:-}" ]; then
    ENV_SHELL="$(shell_basename "$TIRION_INSTALL_SHELL")"
    case "$ENV_SHELL" in
      ''|*[!A-Za-z0-9._-]*) err "TIRION_INSTALL_SHELL must name a shell: $TIRION_INSTALL_SHELL" ;;
      *) ;;
    esac
    return
  fi
  ENV_SHELL="$(launching_shell)"
  if [ -z "$ENV_SHELL" ]; then
    ENV_SHELL="$(shell_basename "${SHELL:-sh}")"
  fi
}

# The spellings of this installation's activation.
activation_spellings() {
  ENV_VARIABLE="tirion_${ENV_ID:+${ENV_ID}_}bin"
  ENV_COMMENT="# Tirion ${ENV_LABEL:+$ENV_LABEL }environment"
  MANAGED_HEADER="# Managed by $MANAGED_BY."
  # Without HOME nothing is written: configure_environment gives the lines.
  [ -n "${HOME:-}" ] || return 0
  ENV_FILE="${TIRION_INSTALL_ENV_FILE:-$HOME/.config/tirion/${ENV_ID:+$ENV_ID-}env.sh}"
  case "${XDG_CONFIG_HOME:-}" in
    /*) fish_config_root="$XDG_CONFIG_HOME" ;;
    *) fish_config_root="$HOME/.config" ;;
  esac
  FISH_CONFIG="${TIRION_INSTALL_FISH_CONFIG:-$fish_config_root/fish/conf.d/tirion${ENV_ID:+-$ENV_ID}.fish}"
  validate_absolute_path "the environment file" "$ENV_FILE"
  validate_absolute_path "the fish configuration" "$FISH_CONFIG"
  [ -z "$SHELL_PROFILE" ] || validate_absolute_path "the shell profile" "$SHELL_PROFILE"
}

# Whether the tirion this environment runs is the one installed here: a PATH a
# person keeps themselves, as Nix and home-manager do, already reaches it.
tirion_resolves_here() {
  resolved_tirion="$(command -v tirion 2>/dev/null)" || return 1
  [ "$resolved_tirion" = "$INSTALL_DIR/tirion" ] || [ "$resolved_tirion" -ef "$INSTALL_DIR/tirion" ]
}

# Whether new shells lack nothing the setup gives them, whatever it could not
# change: PATH already reaches this tirion, and the setup sets nothing more.
shells_lack_nothing() {
  [ "$ALREADY_ON_PATH" -eq 1 ] && [ -z "$ENV_ENTRIES" ]
}

# The file $1 the setup could not change, why, $2, and the step that gives new
# shells what it would have, $3: said wherever new shells lack something, and
# never where they lack nothing.
record_shell_update_failure() {
  unchanged_file="$1"
  unchanged_why="$2"
  unchanged_step="$3"
  SHELL_UPDATE_FAILED=1
  if shells_lack_nothing; then
    return 0
  fi
  caution path "Could not change $unchanged_file to set up new terminals: $unchanged_why · $unchanged_step"
}

# The step that gives new shells what the setup's files would, where none of
# them could be written: their lines, PATH first where it does not reach this
# tirion yet, in the syntax of the shell they are for, as one line to add to its
# configuration.
manual_shell_step() {
  manual_lines=""
  if [ "$ENV_SHELL" = fish ]; then
    if [ "$ALREADY_ON_PATH" -eq 0 ]; then
      manual_lines="contains -- \"$(fish_double_quote "$INSTALL_DIR")\" \$PATH; or set -gx PATH \"$(fish_double_quote "$INSTALL_DIR")\" \$PATH"
    fi
    for env_entry in $ENV_ENTRIES; do
      manual_lines="${manual_lines:+$manual_lines; }set -gx ${env_entry%%=*} ${env_entry#*=}"
    done
    printf '%s' "add \`$manual_lines\` to your fish configuration"
  else
    if [ "$ALREADY_ON_PATH" -eq 0 ]; then
      manual_lines="export PATH=$(shell_quote "$INSTALL_DIR"):\"\$PATH\""
    fi
    for env_entry in $ENV_ENTRIES; do
      manual_lines="${manual_lines:+$manual_lines; }export $env_entry"
    done
    printf '%s' "add \`$manual_lines\` to your shell configuration"
  fi
}

print_environment_lines() {
  # Each shell's variable syntax stays literal for the file the person edits.
  # shellcheck disable=SC2016
  for env_entry in $ENV_ENTRIES; do
    case "$1" in
      fish) printf '  set -gx %s %s\n' "${env_entry%%=*}" "${env_entry#*=}" ;;
      csh) printf '  setenv %s %s\n' "${env_entry%%=*}" "${env_entry#*=}" ;;
      nu) printf '  $env.%s = "%s"\n' "${env_entry%%=*}" "${env_entry#*=}" ;;
      elvish) printf '  set-env %s %s\n' "${env_entry%%=*}" "${env_entry#*=}" ;;
      xonsh) printf "  \$%s = '%s'\n" "${env_entry%%=*}" "${env_entry#*=}" ;;
      pwsh) printf "  \$env:%s = '%s'\n" "${env_entry%%=*}" "${env_entry#*=}" ;;
      *) printf '  export %s\n' "$env_entry" ;;
    esac
  done
}

print_manual_shell_update() {
  manual_syntax=posix
  [ "$ENV_SHELL" != fish ] || manual_syntax=fish
  if [ "$ALREADY_ON_PATH" -eq 1 ]; then
    # PATH already reaches this tirion: only the other variables are missing.
    [ -n "$ENV_ENTRIES" ] || return 0
    say "New terminals already find $INSTALL_DIR/tirion; add these lines to your shell configuration:"
    printf '\n'
    print_environment_lines "$manual_syntax"
    printf '\n'
    return
  fi
  say "Add these lines to your shell configuration:"
  if [ "$manual_syntax" = fish ]; then
    # Keep fish's PATH literal for the configuration the user will edit.
    # shellcheck disable=SC2016
    printf '\n  contains -- "%s" $PATH; or set -gx PATH "%s" $PATH\n' \
      "$(fish_double_quote "$INSTALL_DIR")" "$(fish_double_quote "$INSTALL_DIR")"
  else
    # Keep PATH literal for the shell configuration the user will edit.
    # shellcheck disable=SC2016
    printf '\n  export PATH=%s:"$PATH"\n' "$(shell_quote "$INSTALL_DIR")"
  fi
  print_environment_lines "$manual_syntax"
  printf '\n'
}

append_profile_source() {
  profile="$1"
  # The line loads the environment file only while it is there, so one an
  # uninstall did not reach, as in a file ENV no longer names, does nothing
  # once the file is gone. The plain line earlier installs wrote is the same
  # setup, and the one a person adds by hand.
  plain_source_line=". $(shell_quote "$ENV_FILE")"
  source_line="if [ -f $(shell_quote "$ENV_FILE") ]; then $plain_source_line; fi"
  # The line a later run finds there once a person added it themselves.
  profile_step="add \`$plain_source_line\` to it"
  carriage_return="$(printf '\r')"
  profile_parent="$(dirname "$profile")"
  if ! mkdir -p "$profile_parent" 2>/dev/null; then
    record_shell_update_failure "$profile" "its parent directory could not be created" "$profile_step"
    return
  fi
  if [ -e "$profile" ] && [ ! -f "$profile" ]; then
    record_shell_update_failure "$profile" "the shell profile is not a regular file" "$profile_step"
    return
  fi
  # `:` is a special built-in: dash, ksh and busybox sh exit outright when
  # its redirection fails, so the regular `true` creates the file.
  profile_made=0
  if [ ! -f "$profile" ]; then
    if ! { true > "$profile"; } 2>/dev/null; then
      record_shell_update_failure "$profile" "the shell profile is not writable" "$profile_step"
      return
    fi
    profile_made=1
  fi
  # A line edited on Windows ends in a carriage return, and is the same line.
  if grep -Fqx -e "$source_line" -e "$source_line$carriage_return" \
      -e "$plain_source_line" -e "$plain_source_line$carriage_return" "$profile" 2>/dev/null; then
    say "Configured $profile"
    return
  else
    grep_status=$?
  fi
  if [ "$grep_status" -ne 1 ]; then
    record_shell_update_failure "$profile" "the shell profile could not be read" "$profile_step"
    return
  fi
  added_status=0
  add_to_profile "$profile" "$profile_made" "$ENV_COMMENT" "$source_line" || added_status=$?
  case "$added_status" in
    0) say "Configured $profile" ;;
    1) record_shell_update_failure "$profile" "the shell profile is not writable" "$profile_step" ;;
    *)
      record_shell_update_failure "$profile" "the shell profile could not be replaced whole, so it was left as it was" "$profile_step"
      ;;
  esac
}

# The file the startup file $1 names, through each symbolic link that leads
# to it: a link a person keeps, as into a folder of their dotfiles, stays a
# link, and the file it leads to is what changes.
profile_file() {
  profile_path="$1"
  profile_links=0
  while [ -L "$profile_path" ] && [ "$profile_links" -lt 32 ]; do
    profile_link="$(readlink "$profile_path" 2>/dev/null)" || break
    case "$profile_link" in
      /*) profile_path="$profile_link" ;;
      *) profile_path="${profile_path%/*}/$profile_link" ;;
    esac
    profile_links=$((profile_links + 1))
  done
  printf '%s' "$profile_path"
}

# Adds the lines given after $2 to the startup file $1 as one change, so a
# setup stopped at any moment, its programs ended at once, leaves the file
# as it was or with every line, never part of one: a copy of the file, its
# permissions kept, gets the lines beside it and is renamed over it. It
# never writes the file in place. Where it cannot replace the file whole,
# one other names reach as hard links, one another user owns, or one no
# copy can be made beside or renamed over, it leaves the file as it was and
# answers 2; where the file itself is not writable, 1.
#
# A blank line goes before the lines in a file that was there, and none in
# one this run made, $2 being 1: a file that holds the lines from its first
# line on is one the install made, and the uninstall that finds nothing else
# in it removes the file, where it leaves a person's own file in place.
add_to_profile() {
  added_profile="$1"
  added_made="$2"
  shift 2
  added_file="$(profile_file "$added_profile")"
  [ -w "$added_file" ] || return 1
  added_name="${added_file##*/}"
  case "$added_name" in
    .*) ;;
    *) added_name=".$added_name" ;;
  esac
  if [ -f "$added_file" ] && [ ! -L "$added_file" ] \
      && [ -n "$(find "$added_file" -prune -links 1 -user "$(id -u 2>/dev/null)" 2>/dev/null)" ] \
      && added_copy="$(mktemp "${added_file%/*}/$added_name.tirion.XXXXXX" 2>/dev/null)"; then
    if cp -p "$added_file" "$added_copy" 2>/dev/null \
        && { { [ "$added_made" -eq 1 ] || printf '\n'; printf '%s\n%s\n' "$@"; } >> "$added_copy"; } 2>/dev/null \
        && mv -f "$added_copy" "$added_file" 2>/dev/null; then
      return 0
    fi
    rm -f "$added_copy" 2>/dev/null || true
  fi
  return 2
}

# zsh reads its startup files from ZDOTDIR when it is set, so activation
# written to $HOME/.zshrc would never load for such a user. Only an absolute
# ZDOTDIR is honoured; anything else falls back to HOME.
zsh_profile_directory() {
  case "${ZDOTDIR:-}" in
    /*) printf '%s' "$ZDOTDIR" ;;
    *) printf '%s' "$HOME" ;;
  esac
}

write_posix_environment() {
  env_parent="$(dirname "$ENV_FILE")"
  if ! mkdir -p "$env_parent" 2>/dev/null; then
    record_shell_update_failure "$ENV_FILE" "its parent directory could not be created" "$(manual_shell_step)"
    return
  fi
  if ! env_staged="$(mktemp "$env_parent/.${ENV_ID:+$ENV_ID-}env.XXXXXX" 2>/dev/null)"; then
    record_shell_update_failure "$ENV_FILE" "the environment file could not be staged" "$(manual_shell_step)"
    return
  fi
  # Keep these expansions literal for the future shell that sources the file.
  # shellcheck disable=SC2016
  if {
    printf '%s\n' "$MANAGED_HEADER"
    for env_entry in $ENV_ENTRIES; do
      printf 'export %s\n' "$env_entry"
    done
    printf '%s=%s\n' "$ENV_VARIABLE" "$(shell_quote "$INSTALL_DIR")"
    printf '%s\n' 'case "${PATH:-}" in'
    printf '  "${%s}"|"${%s}":*) ;;\n' "$ENV_VARIABLE" "$ENV_VARIABLE"
    printf '  *) PATH="${%s}${PATH:+:${PATH}}"; export PATH ;;\n' "$ENV_VARIABLE"
    printf '%s\n' 'esac'
    printf 'unset %s\n' "$ENV_VARIABLE"
  } 2>/dev/null > "$env_staged"; then
    :
  else
    rm -f "$env_staged" 2>/dev/null || true
    record_shell_update_failure "$ENV_FILE" "the environment file could not be written" "$(manual_shell_step)"
    return
  fi
  if ! chmod 600 "$env_staged" 2>/dev/null; then
    rm -f "$env_staged" 2>/dev/null || true
    record_shell_update_failure "$ENV_FILE" "the environment file permissions could not be set" "$(manual_shell_step)"
    return
  fi
  if ! mv "$env_staged" "$ENV_FILE" 2>/dev/null; then
    rm -f "$env_staged" 2>/dev/null || true
    record_shell_update_failure "$ENV_FILE" "the environment file could not be installed" "$(manual_shell_step)"
    return
  fi

  if [ -n "$SHELL_PROFILE" ]; then
    append_profile_source "$SHELL_PROFILE"
    return
  fi

  # A terminal's shell reads one file or both: an interactive one reads the
  # rc file and a login one the profile, so each gets the activation. A
  # macOS terminal starts both; `zsh -l -c` and `bash -l -c` read only the
  # login file, and a Linux terminal's interactive shell only the rc file.
  case "$ENV_SHELL" in
    zsh)
      append_profile_source "$(zsh_profile_directory)/.zshrc"
      append_profile_source "$(zsh_profile_directory)/.zprofile"
      ;;
    bash)
      append_profile_source "$HOME/.bashrc"
      if [ -f "$HOME/.bash_profile" ]; then
        append_profile_source "$HOME/.bash_profile"
      elif [ -f "$HOME/.bash_login" ]; then
        append_profile_source "$HOME/.bash_login"
      else
        append_profile_source "$HOME/.profile"
      fi
      ;;
    *)
      append_profile_source "$HOME/.profile"
      # An interactive ksh, mksh, dash or sh reads the file ENV names besides
      # the login .profile, when ENV is a plain path.
      case "$ENV_SHELL:${ENV:-}" in
        ksh:/*|mksh:/*|oksh:/*|loksh:/*|pdksh:/*|sh:/*|dash:/*|ash:/*|yash:/*|posh:/*)
          case "$ENV" in
            *[\$\`]*|"$HOME/.profile") ;;
            *) append_profile_source "$ENV" ;;
          esac
          ;;
        *) ;;
      esac
      ;;
  esac
}

write_fish_environment() {
  fish_parent="$(dirname "$FISH_CONFIG")"
  if ! mkdir -p "$fish_parent" 2>/dev/null; then
    record_shell_update_failure "$FISH_CONFIG" "its parent directory could not be created" "$(manual_shell_step)"
    return
  fi
  if ! fish_staged="$(mktemp "$fish_parent/.tirion${ENV_ID:+-$ENV_ID}.XXXXXX" 2>/dev/null)"; then
    record_shell_update_failure "$FISH_CONFIG" "the fish environment file could not be staged" "$(manual_shell_step)"
    return
  fi
  # Keep the fish variable reference literal for the generated configuration.
  # shellcheck disable=SC2016
  if {
    printf '%s\n' "$MANAGED_HEADER"
    for env_entry in $ENV_ENTRIES; do
      printf 'set -gx %s %s\n' "${env_entry%%=*}" "${env_entry#*=}"
    done
    printf 'set -l %s "%s"\n' "$ENV_VARIABLE" "$(fish_double_quote "$INSTALL_DIR")"
    # fish_add_path came with fish 3.2. --path edits PATH itself, so the
    # folder comes first even where fish_user_paths never reaches PATH, as
    # in a fish started with --no-config.
    printf '%s\n' 'if type -q fish_add_path'
    printf '    fish_add_path --path --prepend --move "$%s"\n' "$ENV_VARIABLE"
    printf '%s\n' 'else'
    printf '    contains -- "$%s" $PATH; or set -gx PATH "$%s" $PATH\n' "$ENV_VARIABLE" "$ENV_VARIABLE"
    printf '%s\n' 'end'
    printf 'set -e %s\n' "$ENV_VARIABLE"
  } 2>/dev/null > "$fish_staged"; then
    :
  else
    rm -f "$fish_staged" 2>/dev/null || true
    record_shell_update_failure "$FISH_CONFIG" "the fish environment file could not be written" "$(manual_shell_step)"
    return
  fi
  if ! chmod 600 "$fish_staged" 2>/dev/null; then
    rm -f "$fish_staged" 2>/dev/null || true
    record_shell_update_failure "$FISH_CONFIG" "the fish environment file permissions could not be set" "$(manual_shell_step)"
    return
  fi
  if ! mv "$fish_staged" "$FISH_CONFIG" 2>/dev/null; then
    rm -f "$fish_staged" 2>/dev/null || true
    record_shell_update_failure "$FISH_CONFIG" "the fish environment file could not be installed" "$(manual_shell_step)"
    return
  fi
  say "Configured $FISH_CONFIG"
}

# The setup lines for a login shell that reads none of the files the installer
# writes, in that shell's own syntax: csh and tcsh, nushell, elvish, xonsh and
# PowerShell, and a sentence for any other. One warning carries them, with the
# file they go in, so an update that runs this setup says them whole. Where
# PATH does not reach this tirion yet, new shells of that login shell do not find
# it, and the setup is left for later (SHELL_SETUP_LEFT): a later run finds
# PATH reaching it once the person added the lines. Nothing, and a failure
# status, for a shell that reads the files, and where new shells lack nothing.
print_unmanaged_shell_update() {
  case "$ENV_SHELL" in
    bash|zsh|fish|sh|dash|ash|ksh|mksh|loksh|oksh|yash|posh) return 1 ;;
    *) ;;
  esac
  ! shells_lack_nothing || return 1
  unmanaged_dir="$INSTALL_DIR"
  unmanaged_name="$ENV_SHELL"
  unmanaged_syntax="$ENV_SHELL"
  # Keep each shell's variables, and the home its files are named from,
  # literal for the configuration the user edits.
  # shellcheck disable=SC2016,SC2088
  case "$ENV_SHELL" in
    csh|tcsh)
      unmanaged_syntax=csh
      unmanaged_config="~/.${ENV_SHELL}rc"
      unmanaged_path="setenv PATH $(shell_quote "$unmanaged_dir")\":\$PATH\""
      ;;
    nu)
      unmanaged_name=nushell
      unmanaged_config="its config.nu"
      case "$unmanaged_dir" in
        *"'"*) nu_dir="\"$(printf '%s' "$unmanaged_dir" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')\"" ;;
        *) nu_dir="'$unmanaged_dir'" ;;
      esac
      unmanaged_path="\$env.PATH = (\$env.PATH | prepend $nu_dir)"
      ;;
    elvish)
      unmanaged_config="~/.config/elvish/rc.elv"
      unmanaged_path="set paths = ['$(printf '%s' "$unmanaged_dir" | sed "s/'/''/g")' \$@paths]"
      ;;
    xonsh)
      unmanaged_config="~/.xonshrc"
      unmanaged_path="\$PATH.insert(0, '$(printf '%s' "$unmanaged_dir" | sed -e 's/\\/\\\\/g' -e "s/'/\\\\'/g")')"
      ;;
    pwsh)
      unmanaged_name=PowerShell
      unmanaged_config="its \$PROFILE"
      unmanaged_path="\$env:PATH = '$(powershell_single_quote "$unmanaged_dir")' + [IO.Path]::PathSeparator + \$env:PATH"
      ;;
    *)
      unmanaged_steps=""
      [ "$ALREADY_ON_PATH" -eq 1 ] || unmanaged_steps="put $unmanaged_dir first on PATH"
      for env_entry in $ENV_ENTRIES; do
        unmanaged_steps="${unmanaged_steps:+$unmanaged_steps and }set ${env_entry%%=*} to ${env_entry#*=}"
      done
      caution path "Your login shell, $ENV_SHELL, reads none of the files this setup writes · in its configuration, $unmanaged_steps"
      [ "$ALREADY_ON_PATH" -eq 1 ] || SHELL_SETUP_LEFT=1
      return 0
      ;;
  esac
  unmanaged_lines=""
  [ "$ALREADY_ON_PATH" -eq 1 ] || unmanaged_lines="$unmanaged_path"
  unmanaged_env="$(print_environment_lines "$unmanaged_syntax" \
    | awk '{ sub(/^  /, ""); printf "%s%s", (NR > 1 ? "; " : ""), $0 }')"
  unmanaged_lines="$unmanaged_lines${unmanaged_lines:+${unmanaged_env:+; }}$unmanaged_env"
  caution path "Your login shell, $unmanaged_name, reads none of the files this setup writes · add \`$unmanaged_lines\` to $unmanaged_config"
  [ "$ALREADY_ON_PATH" -eq 1 ] || SHELL_SETUP_LEFT=1
}

# Makes the installed tirion reachable from new shells. Nothing here can fail
# the install: a file it cannot change is a warning that names it, says why
# and gives the line to add by hand, and none at all where new shells lack
# nothing, PATH already reaching this tirion and nothing more to set.
configure_environment() {
  SHELL_UPDATE_FAILED=0
  SHELL_UPDATE_MANUAL=0
  SHELL_SETUP_LEFT=0
  if [ "$PATH_UPDATE" -eq 0 ]; then
    [ "$CALLER" -eq 0 ] || [ "$PATH_UPDATE_ASKED" -eq 1 ] || return 0
    say "Shell environment update skipped"
    return
  fi
  ALREADY_ON_PATH=0
  if tirion_resolves_here; then ALREADY_ON_PATH=1; fi
  if [ -z "${HOME:-}" ]; then
    record_shell_update_failure "your shell's startup files" "HOME is not set" "$(manual_shell_step)"
  elif [ -n "$SHELL_PROFILE" ]; then
    write_posix_environment
  elif [ "$ENV_SHELL" = fish ]; then
    write_fish_environment
  else
    write_posix_environment
  fi
  # A file left unchanged leaves new shells without what it would give them,
  # unless they lack nothing: the setup is then not done
  # (TIRION_INSTALL_OWE_SHELL_SETUP).
  if [ "$SHELL_UPDATE_FAILED" -eq 1 ] && ! shells_lack_nothing; then
    SHELL_SETUP_LEFT=1
  fi
  if [ "$SHELL_UPDATE_FAILED" -eq 1 ]; then
    print_manual_shell_update
  elif print_unmanaged_shell_update; then
    # The startup files stay configured for a later POSIX login shell.
    SHELL_UPDATE_MANUAL=1
  elif [ -n "$ENV_ENTRIES" ]; then
    say "New terminals will use $ENV_ENTRIES"
  else
    say "New terminals will find $INSTALL_DIR/tirion"
  fi
}

# Says when another tirion comes first for the person: their PATH is theirs to
# keep, so a tirion ahead of this one would run instead of it.
warn_about_another_tirion() {
  [ "$CALLER" -eq 0 ] || [ "$PATH_UPDATE_ASKED" -eq 1 ] || return 0
  [ "$PATH_UPDATE" -eq 0 ] || [ "$SHELL_UPDATE_FAILED" -eq 1 ] || [ "$SHELL_UPDATE_MANUAL" -eq 1 ] \
    || return 0
  other_tirion="$(command -v tirion 2>/dev/null)" || return 0
  case "$other_tirion" in /*) ;; *) return 0 ;; esac
  [ "$other_tirion" != "$INSTALL_DIR/tirion" ] && [ ! "$other_tirion" -ef "$INSTALL_DIR/tirion" ] || return 0
  caution path "$other_tirion comes before $INSTALL_DIR/tirion on PATH · put $INSTALL_DIR first on PATH, or remove $other_tirion"
}

# The words a tirion run left in $1 to say why it stopped: the message of the
# error document a run with --json prints, its escapes read back, or nothing
# where it printed none.
tirion_failure_words() {
  sed -n 's/^    "message": "\(.*\)",\{0,1\}$/\1/p' "$1" 2>/dev/null \
    | head -n 1 \
    | sed 's/\\"/"/g; s/\\\\/\\/g'
}

# The update channel -----------------------------------------------------------

record_update_channel() {
  [ -n "$CHANNEL" ] || return 0
  emit_event step "\"id\":\"channel\",\"text\":$(json_quote "Setting the update channel to $CHANNEL")"
  if ! run_tirion "$tmpdir/update-channel" update channel "$CHANNEL" --json; then
    # A tirion that says why it refused, as one run as another user than the
    # one its home belongs to does, is read in its own words and its own way
    # on.
    REFUSAL_SAID="$(tirion_failure_words "$tmpdir/update-channel")"
    if [ -n "$REFUSAL_SAID" ]; then
      caution channel "Couldn't set the update channel to $CHANNEL · $REFUSAL_SAID"
    else
      caution channel "Couldn't set the update channel to $CHANNEL · run \`tirion update channel $CHANNEL\`"
    fi
  fi
}

# The background service --------------------------------------------------------

# One scalar of the service status's data, as the document writes it.
service_field() {
  # Each comma and brace ends a member.
  # shellcheck disable=SC2020
  tr ',{}' '\n\n\n' < "$tmpdir/service.json" \
    | sed -n "s/^[[:space:]]*\"$1\":[[:space:]]*\"\{0,1\}\([^\"]*\)\"\{0,1\}[[:space:]]*\$/\1/p" \
    | head -n 1
}

read_service_status() {
  service_running=""
  run_tirion "$tmpdir/service.json" service status --json || return 1
  grep -q '"command":"service.status"' "$tmpdir/service.json" || return 1
  service_running="$(service_field running)"
  service_release="$(service_field version)"
  service_pid="$(service_field pid)"
  service_working="$(service_field working)"
  case "$service_pid" in ''|*[!0-9]*) service_pid="" ;; *) ;; esac
  case "$service_working" in ''|*[!0-9]*) service_working="" ;; *) ;; esac
  [ "$service_running" = true ] || [ "$service_running" = false ]
}

emit_service() {
  emit_event service "\"state\":\"$1\"${service_release:+,\"release\":$(json_quote "$service_release")}${service_pid:+,\"pid\":$service_pid}${service_working:+,\"working\":$service_working}"
}

# What the background service runs once tirion is in place, as it stands when
# the note reads it: a service with no work switches to the new build by
# itself, and one with work once that work ends, so the note never asks to
# stop it.
service_note() {
  [ "$CALLER" -eq 0 ] || return 0
  [ -n "${installed_release:-}" ] || return 0
  if ! read_service_status; then
    # A tirion that says why it refused is read in its own words, once.
    service_words="$(tirion_failure_words "$tmpdir/service.json")"
    if [ -n "$service_words" ] && [ "$service_words" != "$REFUSAL_SAID" ]; then
      caution service "Couldn't check the background service · $service_words"
    fi
    return 0
  fi
  [ "$service_running" = true ] || return 0
  if [ "${service_release%%+*}" = "$installed_release" ]; then
    emit_service switched
    say "The background service now runs $installed_release"
    return 0
  fi
  if [ "$service_working" = 0 ]; then
    emit_service switches_when_idle
    say "The background service still runs Tirion $service_release. It switches to $installed_release by itself."
    return 0
  fi
  emit_service runs_old
  if [ -n "$service_working" ]; then
    say "The background service still runs Tirion $service_release for $service_working working sessions. It switches to $installed_release once their work ends."
  else
    say "The background service still runs Tirion $service_release. It keeps that version until restarted: tirion service restart switches it."
  fi
}

# The release -------------------------------------------------------------------

if have curl; then
  fetch() { curl -fsSL "$1" -o "$2"; }
  fetch_stdout() { curl -fsSL "$1"; }
elif have wget; then
  fetch() { wget -q -O "$2" "$1"; }
  fetch_stdout() { wget -q -O - "$1"; }
elif [ "$KEEP_CURRENT" -eq 0 ]; then
  err "need curl or wget on PATH"
fi
if have shasum; then
  sha256_of() { shasum -a 256 "$1" | awk '{print $1}'; }
elif have sha256sum; then
  sha256_of() { sha256sum "$1" | awk '{print $1}'; }
elif [ "$KEEP_CURRENT" -eq 0 ]; then
  err "need shasum or sha256sum on PATH"
fi

# The target triples below mirror release-targets.json;
# scripts/check_distribution_contract.py guards them against drift.
detect_target() {
  os="$(uname -s)"
  arch="$(uname -m)"
  case "$os" in
    Darwin)
      # A shell that Rosetta translates on a Mac with Apple silicon reads as
      # x86_64, and Apple's sysctl.proc_translated, 1 only there, tells it
      # apart: the arm64 build runs natively whatever process starts it.
      case "$arch" in
        x86_64|amd64) [ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" != 1 ] || arch=arm64 ;;
        *) ;;
      esac
      case "$arch" in
        arm64|aarch64) echo "aarch64-apple-darwin" ;;
        # Tirion does not publish an Intel macOS build. Say so here rather
        # than resolving a triple whose archive does not exist and failing on
        # a 404 from the release download.
        x86_64|amd64) FAILURE_KIND=platform; err "Can't install Tirion on an Intel Mac · nothing changed · Tirion runs on Macs with Apple silicon" ;;
        *) FAILURE_KIND=platform; err "Can't install Tirion on macOS $arch · nothing changed · Tirion runs on Macs with Apple silicon" ;;
      esac
      ;;
    Linux)
      case "$arch" in
        x86_64|amd64) echo "x86_64-unknown-linux-musl" ;;
        arm64|aarch64) echo "aarch64-unknown-linux-musl" ;;
        *) FAILURE_KIND=platform; err "Can't install Tirion on Linux $arch · nothing changed · Tirion runs on Linux on x86_64 and arm64" ;;
      esac
      ;;
    *)
      FAILURE_KIND=platform
      err "Can't install Tirion on $os · nothing changed · Tirion runs on macOS and Linux"
      ;;
  esac
}

resolve_tag() {
  if [ -n "$TAG" ]; then
    printf '%s' "$TAG"
    return
  fi
  # Latest-release endpoint returns JSON carrying a "tag_name" field. Extract
  # it without depending on jq.
  body="$(fetch_stdout "$LATEST_API_URL")" \
    || { FAILURE_KIND=network; err "Couldn't look up the latest Tirion version at $LATEST_API_URL · nothing changed · check your connection, then run this command again"; }
  echo "$body" | tr ',' '\n' \
    | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
    | head -n 1
}

if ! tmpdir="$(mktemp -d 2>/dev/null || mktemp -d -t tirion-install 2>&1)"; then
  FAILURE_CAUSE="$tmpdir"
  tmpdir=""
  err "Couldn't make a folder for the download · nothing changed · set TMPDIR to a folder you can write that has free space, then run this command again"
fi
staged=""
# A stop of this run, ctrl+c, a closed terminal or its caller's, ends it with
# the signal's status, the program a step waits for and the files of the
# run with it.
cleanup() {
  if [ -n "$running_pid" ]; then
    kill -9 "$running_pid" 2>/dev/null || true
    wait "$running_pid" 2>/dev/null || true
  fi
  if [ -n "$staged" ]; then
    rm -f "$staged"
  fi
  rm -rf "$tmpdir"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 131' QUIT
trap 'exit 143' TERM

# Whether the tirion at $1 starts: it answers --version, for as long as that
# takes, with `$2 <TIRION_INSTALL_EXPECTED_VERSION>` where that is set, else
# status 65.
health_check_binary() {
  candidate="$1"
  health_program="$2"
  "$candidate" --version > "$tmpdir/health-version" 2> /dev/null < /dev/null &
  running_pid=$!
  wait_for_program || return
  [ -n "${TIRION_INSTALL_EXPECTED_VERSION:-}" ] || return 0
  health_version="$(tr -d '\r' < "$tmpdir/health-version")"
  [ "${health_version%%+*}" = "$health_program $TIRION_INSTALL_EXPECTED_VERSION" ] || return 65
}

# The release the installed tirion reports, without its build metadata.
read_installed_release() {
  installed_release="${TIRION_INSTALL_EXPECTED_VERSION:-}"
  [ -z "$installed_release" ] || return 0
  run_tirion "$tmpdir/installed-version" --version || return 0
  installed_release="$(sed -n 's/^tirion \([0-9][0-9.]*\)\(+.*\)\{0,1\}$/\1/p' "$tmpdir/installed-version" | head -n 1)"
}

install_release() {
  require tar
  target="$(detect_target)"
  tag="$(resolve_tag)"
  [ -n "$tag" ] \
    || err "Couldn't find the tag of the latest Tirion version at $LATEST_API_URL · nothing changed · run this command again with TIRION_INSTALL_TAG set to the tag of the version to install"

  archive="tirion-${target}.tar.gz"
  archive_url="${BASE_URL}/${tag}/${archive}"
  checksum_url="${CHECKSUM_BASE_URL}/${tag}/${archive}.sha256"
  signature_url="${archive_url}.asc"

  if [ "$CHECKSUM_BASE_URL" != "$BASE_URL" ]; then
    info "checksum origin: $CHECKSUM_BASE_URL (split from archive origin)"
  fi

  info "downloading $archive (${tag})"
  fetch "$archive_url" "$tmpdir/$archive" \
    || { FAILURE_KIND=network; err "Couldn't download $archive_url · nothing changed · check your connection, then run this command again"; }
  fetch "$checksum_url" "$tmpdir/$archive.sha256" \
    || { FAILURE_KIND=network; err "Couldn't download $checksum_url · nothing changed · check your connection, then run this command again"; }

  emit_event step "\"id\":\"verify\",\"text\":$(json_quote "Verifying $archive")"
  expected="$(awk '{print $1}' "$tmpdir/$archive.sha256")"
  case "$expected" in
    [A-Fa-f0-9]*) ;;
    *) err "Couldn't check $archive, as $archive.sha256 holds no SHA-256 · nothing changed · run this command again to download both again, and if it fails again, report it at $ISSUES_URL" ;;
  esac
  actual="$(sha256_of "$tmpdir/$archive")"
  if [ "$expected" != "$actual" ]; then
    FAILURE_CAUSE="expected SHA-256 $expected, got $actual"
    err "Couldn't verify $archive, as it does not match its SHA-256 · nothing changed · run this command again to download both again, and if it fails again, report it at $ISSUES_URL"
  fi
  info "checksum ok"

  signature_required=0
  case "$target" in
    *-linux-*) [ "$BASE_URL" != "$DEFAULT_BASE_URL" ] || signature_required=1 ;;
    *) ;;
  esac
  verify_release_signature "$signature_required"

  # The archive matches its published checksum by now, so one that does not
  # unpack is that release's, unless its folder had no room for it. Elsewhere a
  # step's own tool says why it failed, above the sentence that ends the run.
  if ! tar_said="$(tar -xzf "$tmpdir/$archive" -C "$tmpdir" 2>&1)"; then
    FAILURE_CAUSE="$(printf '%s\n' "$tar_said" | sed -n '/[^[:space:]]/{p;q;}')"
    case "$tar_said" in
      *"No space left"*|*"quota"*)
        err "Couldn't unpack $archive · nothing changed · set TMPDIR to a folder you can write that has free space, then run this command again" ;;
      *) err "Couldn't unpack $archive · nothing changed · run this command again with TIRION_INSTALL_TAG set to the tag of an earlier version, and report it at $ISSUES_URL" ;;
    esac
  fi
  if [ ! -f "$tmpdir/tirion" ]; then
    err "Couldn't install Tirion from $archive, as it holds no tirion · nothing changed · run this command again with TIRION_INSTALL_TAG set to the tag of an earlier version, and report it at $ISSUES_URL"
  fi

  install_dir_step="free disk space there, or make it writable for you, then run this command again"
  mkdir -p "$INSTALL_DIR" \
    || err "Couldn't create $INSTALL_DIR · nothing changed · run this command again with TIRION_INSTALL_DIR set to a folder you can write"
  # The binary is staged under a name of this run's own and renamed over
  # tirion whole, so a run that installs beside it leaves one whole tirion too.
  emit_event step "\"id\":\"install\",\"text\":$(json_quote "Installing $INSTALL_DIR/tirion")"
  staged="$(mktemp "$INSTALL_DIR/.tirion-install.XXXXXX")" \
    || err "Couldn't write to $INSTALL_DIR · nothing changed · $install_dir_step"
  mv "$tmpdir/tirion" "$staged" \
    || err "Couldn't write the downloaded tirion to $INSTALL_DIR · nothing changed · $install_dir_step"
  chmod +x "$staged" \
    || err "Couldn't make the downloaded tirion runnable in $INSTALL_DIR · nothing changed · $install_dir_step"
  verify_macos_signature "$staged" "the downloaded tirion" \
    "run this command again with TIRION_INSTALL_TAG set to the tag of an earlier version"
  info "waiting for the downloaded tirion to start · ctrl+c stops the install"
  if health_check_binary "$staged" tirion; then
    :
  else
    health_status=$?
    if [ "$health_status" -eq 65 ]; then
      err "Couldn't install the downloaded tirion, as it says '$health_version', not tirion $TIRION_INSTALL_EXPECTED_VERSION · nothing changed · run this command again with TIRION_INSTALL_TAG set to the tag of tirion $TIRION_INSTALL_EXPECTED_VERSION"
    fi
    FAILURE_CAUSE="tirion --version exited with status $health_status"
    err "Couldn't start the downloaded tirion · nothing changed · run this command again with TIRION_INSTALL_TAG set to the tag of an earlier version, and report it at $ISSUES_URL"
  fi
  mv "$staged" "$INSTALL_DIR/tirion" \
    || err "Couldn't put the downloaded tirion in place in $INSTALL_DIR · nothing changed · $install_dir_step"
  staged=""
  info "installed $INSTALL_DIR/tirion"
}

# The tirion already in place, checked as a download would be.
check_current_release() {
  [ -x "$INSTALL_DIR/tirion" ] || err "TIRION_INSTALL_CURRENT names no tirion in $INSTALL_DIR"
  verify_macos_signature "$INSTALL_DIR/tirion" "$INSTALL_DIR/tirion" "run this command again"
  info "checking that $INSTALL_DIR/tirion starts"
  if health_check_binary "$INSTALL_DIR/tirion" tirion; then
    :
  else
    health_status=$?
    if [ "$health_status" -eq 65 ]; then
      err "the installed tirion reports '$health_version', not tirion $TIRION_INSTALL_EXPECTED_VERSION"
    fi
    err "the installed tirion does not run ($INSTALL_DIR/tirion --version failed)"
  fi
}

if [ "$PATH_UPDATE" -eq 1 ]; then
  activation_spellings
fi
select_environment_shell

if [ "$KEEP_CURRENT" -eq 1 ]; then
  check_current_release
else
  install_release
fi

read_installed_release
configure_environment
warn_about_another_tirion
record_update_channel
service_note

# A caller that owes the shell setup until it is done, as an update does,
# learns by the status that this run left new shells lacking what the setup
# gives them; each warning said which file, why, and the line to add.
if [ "${SHELL_SETUP_LEFT:-0}" -eq 1 ] \
    && is_true TIRION_INSTALL_OWE_SHELL_SETUP "${TIRION_INSTALL_OWE_SHELL_SETUP:-0}"; then
  exit 75
fi

# A calling installer reports the outcome in its own words.
[ -z "$LABEL" ] || exit 0
if tirion_resolves_here; then
  say "installed and ready -- run 'tirion --help' to get started"
elif [ "$PATH_UPDATE" -eq 1 ] && [ "$SHELL_UPDATE_FAILED" -eq 0 ] && [ "$SHELL_UPDATE_MANUAL" -eq 0 ]; then
  say "open a new terminal, then run 'tirion --help' to get started"
elif [ "$PATH_UPDATE" -eq 0 ]; then
  printf '\n' >&2
  warn "Tirion CLI is installed in $INSTALL_DIR, but new terminals don't find it yet. Add its folder to PATH with:"
  # Keep PATH literal for the shell configuration the user will edit.
  # shellcheck disable=SC2016
  printf '\n  export PATH="%s:$PATH"\n\n' "$INSTALL_DIR" >&2
  warn "then run 'tirion --help' to get started"
fi
