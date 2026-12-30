#!/bin/sh
# Copyright (C) SonarSource Sàrl
# For more information, see https://sonarsource.com/legal/
# mailto:info AT sonarsource DOT com

# tirion-dogfood-installer-contract: 4

# Installs, updates or removes Tirion CLI and Tirion Desktop on macOS and
# Linux, for the user who runs it, without administrator rights.
#
# Tirion CLI goes into $HOME/.local/bin, or the folder TIRION_INSTALL_DIR
# names; Tirion Desktop, unless you give --no-app or the system cannot run
# it, into ~/Applications on macOS, or beside the CLI on Linux with a menu
# entry in ~/.local/share. Your shell's startup files, such as .zshrc, gain
# a line so new terminals find tirion, unless you give --no-shell-update. An
# update finishes or undoes an earlier update that did not finish, then, once
# you agree, restarts Tirion's background service, sessions and Desktop app.
#
# A public release comes from https://github.com/tirioncode/tirion/releases,
# or the address a variable names. Before any of it is put in place, the
# CLI's archive and Desktop's package are each held to the size and SHA-256
# their manifest names; on Linux each manifest, archive and package to its
# signature by SonarSource's release key, or the key TIRION_GPG_KEY_PATH
# names, which needs gpg or gpgv; on macOS the tirion program and the Desktop
# app to SonarSource's Developer ID, with the Linux checks too where gpg or
# gpgv is installed. The install then runs the release's setup script,
# installer/install.sh at its tag, which no manifest or signature covers: it
# is trusted as the repository, or the address TIRION_RELEASE_RAW_OVERRIDE
# names, serves it, and checked only to hold a line that begins #!/bin/sh.
#
# --dry-run previews an install and changes nothing, --help lists the options,
# and --uninstall --keep-user-data removes Tirion and keeps your data, which
# Tirion holds in $HOME/.tirion. Piped to sh, options go after `sh -s --`.

# For maintainers --------------------------------------------------------------
#
# The rest of this comment, and the comments through the file, are for the
# people who change it.
#
# Install or remove Tirion CLI and Tirion Desktop from the public releases
# of the public home, which anyone reads without signing in: the latest
# release, or the one --version names, its signed manifests, the CLI's
# archive and the Desktop package they name, and the root installer at the
# release's tag. It downloads none of Tirion's help files: the update the
# staged build runs removes those an earlier install left beside the CLI.
# The installer
# checks what it downloaded and stages it in the installation's update
# folder. It changes nothing of an installation itself: the staged build's
# own `tirion update install --from-stage` installs the stage as one update
# transaction.
# Over an installation, that update moves the background service, every
# terminal and Tirion Desktop to the new build together; into a folder with no
# installation, it puts a first install in place the same way, with nothing
# to stop. The staged build decides which of the two it is when it places the
# stage, and refuses a folder it cannot install into before anything changes.
# Removal is offline, under the installation's update lock. It cleans the
# installed executables and environment activation; TIRION_HOME goes only when
# the user explicitly confirms a data purge.
#
# How a build drives it: the installed build's `tirion update install`, usually
# older than this installer, reads the marker above (contract 4: an install
# goes only through the staged build's own update) and runs the installer
# with TIRION_DOGFOOD_DRIVER=tirion-update/1, --stage-only (beside --no-app,
# --app-only or --version), TIRION_DOGFOOD_STAGE_DIR, TIRION_DOGFOOD_EVENTS_FILE,
# TIRION_DOGFOOD_INSTALL_DIR and TIRION_HOME, then reads the events, in the update
# progress format, which end in
# `staged`. A driver that accepts an XZ stage sets TIRION_DOGFOOD_XZ to
# the same fresh folder as TIRION_DOGFOOD_STAGE_DIR.
# An unknown driver, and a driven run without --stage-only or an
# empty folder to stage in, are refused before anything runs, with a
# `failed` event in the words the person reads.

set -eu

# A capability of the driver for this invocation only. Keep it out of the
# environment of every program we start, including the staged build.
unset DRIVER_XZ
DRIVER_XZ="${TIRION_DOGFOOD_XZ:-}"
unset TIRION_DOGFOOD_XZ

# Where this run takes Tirion from: the public releases, the one source
# this copy holds. TIRION_INSTALL_SOURCE, where set, must name release.
DEFAULT_INSTALL_SOURCE=release
INSTALL_SOURCE="${TIRION_INSTALL_SOURCE:-$DEFAULT_INSTALL_SOURCE}"
# The public home: its install command, which a release-mode refusal names
# where only a run of it can go on, its issues, where a person reports a
# release's fault, and its PowerShell command for Windows.
readonly RELEASE_INSTALLER_URL="https://raw.githubusercontent.com/tirioncode/tirion/main/install.sh"
readonly RELEASE_ISSUES_URL="https://github.com/tirioncode/tirion/issues"
readonly RELEASE_POWERSHELL_COMMAND="\$installer = (iwr -UseBasicParsing -ErrorAction Stop 'https://raw.githubusercontent.com/tirioncode/tirion/main/install.ps1').Content; & ([scriptblock]::Create([string] \$installer))"
case "$INSTALL_SOURCE" in
  release)
    SCRIPT_NAME="install.sh"
    SPEAKER="Tirion"
    WINDOWS_COMMAND="$RELEASE_POWERSHELL_COMMAND"
    INSTALL_DIR_VARIABLE=TIRION_INSTALL_DIR
    NO_SHELL_UPDATE_VARIABLE=TIRION_INSTALL_NO_SHELL_UPDATE
    TEMPORARY_NAME="tirion-install"
    ;;
  *)
    # A copy whose default is the public releases names no other source to
    # the person who inherited the variable: without it, the run installs
    # them.
    [ "$DEFAULT_INSTALL_SOURCE" != release ] || source_step="unset it"
    printf '%s\n' "install.sh: Can't install Tirion from TIRION_INSTALL_SOURCE=$INSTALL_SOURCE · nothing changed · $source_step, then run this command again" >&2
    exit 1
    ;;
esac

# Git Bash, MSYS and Cygwin run this script on Windows, whose installer is
# the PowerShell one.
case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*)
    printf '%s\n' "$SCRIPT_NAME: Can't install Tirion with this installer on Windows · nothing changed · run this in PowerShell instead: $WINDOWS_COMMAND" >&2
    exit 1
    ;;
  *) ;;
esac
# The installer keeps Tirion's home under HOME.
if [ -z "${HOME:-}" ]; then
  printf '%s\n' "$SCRIPT_NAME: Can't install Tirion without HOME · nothing changed · set HOME to your home folder, then run this command again" >&2
  exit 1
fi

GITHUB_JSON_MEDIA_TYPE="application/vnd.github+json"
# Where the release source reads the public home (select_release): each
# release's assets under its tag, from TIRION_RELEASE_DOWNLOAD_OVERRIDE where
# a test or a fork names another, as Tirion's own update check and download
# take it; the latest release's assets, which GitHub serves beside them, at
# latest/download in place of the folder's download, so finding the latest
# release asks nothing of GitHub's API, whose limit on requests without a
# sign-in a shared address soon spends; the list of releases a version of
# three parts is found in, the latest release's API endpoint without its
# /latest, from TIRION_RELEASE_API_OVERRIDE where named, which Tirion itself
# never reads; and the public home's files at a release's tag, the root
# installer among them, from TIRION_RELEASE_RAW_OVERRIDE where named. The release's two signed
# manifests, by the names the releases give them, and the format of each
# this installer reads.
RELEASE_LATEST_API="${TIRION_RELEASE_API_OVERRIDE:-https://api.github.com/repos/tirioncode/tirion/releases/latest}"
RELEASE_DOWNLOAD_BASE="${TIRION_RELEASE_DOWNLOAD_OVERRIDE:-https://github.com/tirioncode/tirion/releases/download}"
RELEASE_LATEST_DOWNLOAD="${RELEASE_DOWNLOAD_BASE%/download}/latest/download"
RELEASE_RAW_BASE="${TIRION_RELEASE_RAW_OVERRIDE:-https://raw.githubusercontent.com/tirioncode/tirion}"
readonly RELEASE_MANIFEST="tirion-release-manifest.json"
readonly RELEASE_MANIFEST_FORMAT=1
readonly DESKTOP_MANIFEST="tirion-desktop-manifest.json"
readonly DESKTOP_MANIFEST_FORMAT=1
RELEASE_TAG=""
# The characters tr deletes to read a value without its whitespace.
readonly WHITESPACE_CLASS='[:space:]'
readonly PS_LIST_FAILED_DETAIL="ps could not list the processes that run"
# The previous version of an installation whose tirion doesn't answer
# --version, in the words the PowerShell installer gives it.
readonly INSTALLED_VERSION_UNREAD="present, but its version could not be read"
INSTALL_DIR="${TIRION_DOGFOOD_INSTALL_DIR:-${TIRION_INSTALL_DIR:-$HOME/.local/bin}}"
# The ownership record and its header keep their names whatever the source:
# Tirion reads them and its update
# writes them, and so does the root installer.
DOGFOOD_INSTALL_RECORD="$INSTALL_DIR/.tirion-dogfood-install"
DOGFOOD_MANAGED_HEADER="# Managed by scripts/install-dogfood.sh."
# How the root installer spells this source's activation of new shells
# (install.sh's activation_spellings), which the update writes and an
# uninstall removes, and how the uninstall names what it removes: the root
# installer's defaults, as a person's own run of it writes them.
  ACTIVATION_ID=""
  ACTIVATION_LABEL=""
  ACTIVATION_MANAGED_BY="install.sh"
  ACTIVATION_WORDS="Tirion's terminal setup"
  ACTIVATION_FILE_WORDS="Tirion's shell environment"
  ACTIVATION_FISH_WORDS="Tirion's fish configuration"
ACTIVATION_VARIABLE="tirion_${ACTIVATION_ID:+${ACTIVATION_ID}_}bin"
ACTIVATION_COMMENT="# Tirion ${ACTIVATION_LABEL:+$ACTIVATION_LABEL }environment"
ACTIVATION_MANAGED_HEADER="# Managed by $ACTIVATION_MANAGED_BY."
# The ownership record's format, `dogfood-install-record`: the header
# above, then a `name=value` line
# each, which a reader skips where it does not know the name.
# shellcheck disable=SC2034
DOGFOOD_RECORD_FORMAT=2
# The ownership record's line for an installation whose install left the
# startup files alone, as --no-shell-update asks: every run, repair and
# update after it does too, until a run is given the choice again. Readers
# that predate it skip it, and an update rewrites the record keeping it.
SHELL_UPDATE_RECORD_LINE="tirion-shell-update=0"
# Whether this run was given the shell-update choice, by
# NO_SHELL_UPDATE_VARIABLE or --no-shell-update; one that was not takes the
# installation's, as its ownership record keeps it.
SHELL_UPDATE_CHOSEN=0
  NO_SHELL_UPDATE="${TIRION_INSTALL_NO_SHELL_UPDATE:-0}"
  [ -z "${TIRION_INSTALL_NO_SHELL_UPDATE+set}" ] || SHELL_UPDATE_CHOSEN=1
OPERATION="install"
DRY_RUN=0
APP_REQUESTED=0
NO_APP=0
QUIT_APP=0
# --repair: stage the selected build even when it is current.
REPAIR=0
# --stage-only: fill TIRION_DOGFOOD_STAGE_DIR and end, for a driver that
# drives the update transaction itself; --app-only, beside it, stages Tirion
# Desktop alone, for a CLI that is current beside an older app.
STAGE_ONLY=0
APP_ONLY=0
# How this run ends once the build is staged (read_driver_environment):
# `pasted`, a person's run, hands the stage to the staged build;
# `stage_only` leaves it to the driver.
RUN_MODE=pasted
# The revision of the protocol `tirion update install` drives the installer
# with, which TIRION_DOGFOOD_DRIVER names, the one every build of the update
# transaction speaks, and the contract the marker above names, which the
# stage records of the installer that staged it.
DOGFOOD_DRIVER_VERSION=1
DOGFOOD_INSTALLER_CONTRACT=4
DRIVER=0
DOGFOOD_EVENTS_FILE=""
# What a failure's event says stopped the run, and its words, when the step
# that fails knows better than the installer at large, and the raw cause
# behind it, which goes beside the sentence rather than in it.
FAILURE_KIND=installer
FAILURE_TEXT=""
FAILURE_DETAIL=""
# Events about Tirion Desktop's part come from the app part itself, so a
# failure there is no failure of the update.
EVENT_SCOPE=cli
# The installation's update folder, its journal and its stages
# and the folder this run assembles
# a stage in: TIRION_DOGFOOD_STAGE_DIR for a stage-only run, else one of its
# own among the stages, which goes again unless the staged build placed it.
UPDATE_FOLDER="$INSTALL_DIR/.tirion-update"
UPDATE_JOURNAL="$UPDATE_FOLDER/journal.json"
STAGE_ASSEMBLY=""
STAGE_ASSEMBLY_OWNED=0
INSTALL_DIR_MADE_FROM=""
# The installation's update lock on macOS and Linux: the system's lock on the
# file install.lock in the update folder, which every Tirion process takes with
# flock(2) before it changes the installation, and which goes with its holder
# however that holder ends. An uninstall holds it from before its first
# change through its last, and so does a run that sets a current
# installation up again (hold_update_lock); an install or an update takes
# none, as the staged build's stage step takes it.
UPDATE_LOCK_FILE="$UPDATE_FOLDER/install.lock"
# What is safe where an uninstall stops part way: a run of it again removes
# what is left.
UNINSTALL_PART_WAY="Tirion is partly removed, and the rest of it is still in place"
# What is safe where an uninstall stops before its first removal.
UNINSTALL_NOTHING_REMOVED="nothing was removed"
UPDATE_LOCK_HELD=0
UPDATE_LOCK_TOOL=""
UPDATE_LOCK_WORK=""
UPDATE_LOCK_HOLDER_PID=""
# The documented command that installs Tirion from this run's source, which a
# refusal names where only a run of it can go on (install_command_with), and
# the same command with --uninstall, which removes Tirion.
  INSTALL_COMMAND="curl -fsSL $RELEASE_INSTALLER_URL | sh"

# The install command with the options $@, as a person pastes it: it hands
# them to sh after `-s --`.
install_command_with() {
    printf '%s -s -- %s' "$INSTALL_COMMAND" "$*"
}
# The way on where a step may fail again for a fault of the build itself: a
# run again, and for the public releases, their issues if it fails again.
  RETRY_STEP="run this command again, and if it fails again, report it at $RELEASE_ISSUES_URL"
REQUESTED_VERSION=""
# The options this run was given, as a person wrote them, for a command that
# does again what this run was asked (current_installer_command).
GIVEN_OPTIONS=""
# The build this run selects, which its failures name: the release its tag
# names, then the version its checked manifest names.
promoted_version=""
version=""
# Working names a run may read before it sets them, each empty until the run
# does, so a variable of the same name in the person's environment is never
# taken for one: the root installer this run downloaded and checked, which
# it runs; the process that shows a download's progress, which it ends; and
# the stop of an uninstall, which decides whether a run goes on once its
# update lock is lost.
installer=""
download_progress_pid=""
removal_stopped=0
USER_DATA_CHOICE="prompt"
USER_DATA_SUMMARY_LABEL="User data"
LOCATION_SUMMARY_LABEL="Location"
VERIFIED_SUMMARY_LABEL="Verified"
readonly DESKTOP_SUMMARY_LABEL='Tirion Desktop'
# The words of this installer's runs: the name of what they install and of
# their headings, where their builds run, and what a new terminal drops once
# Tirion is gone, its PATH.
  EDITION_NAME="Tirion"
  HEADING_NAME="Tirion"
  BUILDS_RUN="Tirion runs"
  REMOVED_EXECUTABLE="Removed Tirion CLI from"
  NO_EXECUTABLE="Tirion CLI wasn't installed in"
  TERMINALS_LEFT="open a new terminal to drop Tirion from its PATH"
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
# Tirion Desktop, which the installer puts beside the CLI unless --no-app
# leaves it out (see the desktop block below): asc_brand::identity's name,
# which names its macOS bundle, and how a line names it beside the CLI, its
# bundle identifier and Linux app ID, its release records' format, the
# oldest glibc its Linux packages run
# on, the `glibc` release-targets.json declares for them, and the oldest macOS
# its macOS package runs on, the `minimumMacosVersion` it declares for that
# package and the bundle's LSMinimumSystemVersion.
DESKTOP_APP_NAME="Tirion"
DESKTOP_APP_LABEL="Tirion Desktop"
DESKTOP_BUNDLE_ID="com.SonarSource.tirion.desktop"
DESKTOP_APP_ID="com.SonarSource.tirion.Desktop"
DESKTOP_RECORD_FORMAT=1
DESKTOP_GLIBC_FLOOR="2.31"
DESKTOP_MACOS_FLOOR="12.0"
DESKTOP_RECORDED_SHA256=""
DESKTOP_RECORDED_VERSION=""
DESKTOP_RECORDED_PATH=""
DESKTOP_RECORDED_DATA=""
COLOR_RESET="$(printf '\033[0m')"
COLOR_BOLD="$(printf '\033[1m')"
COLOR_RED="$(printf '\033[31m')"
COLOR_GREEN="$(printf '\033[32m')"
COLOR_YELLOW="$(printf '\033[33m')"
COLOR_CYAN="$(printf '\033[36m')"
COLOR_STDOUT=0
COLOR_STDERR=0
if [ "${TERM:-}" != dumb ] && [ -z "${NO_COLOR+x}" ]; then
  [ -t 1 ] && COLOR_STDOUT=1
  [ -t 2 ] && COLOR_STDERR=1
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
  terminal_text_value="$1"
  if [ "$TERMINAL_UTF8" -eq 1 ]; then
    printf '%s' "$terminal_text_value"
  else
    printf '%s' "$terminal_text_value" | LC_ALL=C sed -e "$TERMINAL_ASCII"
  fi
}
TERMINAL_ASCII=""
[ "$TERMINAL_UTF8" -eq 1 ] || TERMINAL_ASCII="$(terminal_ascii_program)"

# One line of the progress `tirion update install` follows, in the update
# progress format: `v` 1, the event's kind and its fields, $2 being the
# fields' JSON text without braces.
emit_event() {
  [ -n "${DOGFOOD_EVENTS_FILE:-}" ] || return 0
  printf '{"v":1,"event":"%s"%s}\n' "$1" "${2:+,$2}" >> "$DOGFOOD_EVENTS_FILE" 2>/dev/null || true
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

# A step of the install began: $1 its id, $2 the step in words.
emit_step() {
  step_id="$1"
  step_text="$2"
  emit_event step "\"id\":\"$step_id\",\"text\":$(json_quote "$step_text")"
}

err() {
  if [ "$EVENT_SCOPE" = cli ]; then
    emit_event failed "\"kind\":\"$FAILURE_KIND\",\"text\":$(json_quote "${FAILURE_TEXT:-$*}")${FAILURE_DETAIL:+,\"detail\":$(json_quote "$FAILURE_DETAIL")}"
  elif [ -n "$FAILURE_DETAIL" ]; then
    # Tirion Desktop's part says in a line of its own what of it failed and
    # what is kept, so a step it shares with the command line gives that
    # line the raw cause alone.
    set -- "$FAILURE_DETAIL"
    FAILURE_DETAIL=""
  fi
  if [ "$COLOR_STDERR" -eq 1 ]; then
    printf '%s%s:%s %s\n' "$COLOR_RED" "$SCRIPT_NAME" "$COLOR_RESET" "$(terminal_text "$*")" >&2
  else
    printf '%s: %s\n' "$SCRIPT_NAME" "$(terminal_text "$*")" >&2
  fi
  [ -z "$FAILURE_DETAIL" ] || printf '%s: cause: %s\n' "$SCRIPT_NAME" "$(terminal_text "$FAILURE_DETAIL")" >&2
  exit 1
}

info() {
  if [ "$COLOR_STDOUT" -eq 1 ]; then
    printf '%s%s:%s %s\n' "$COLOR_CYAN" "$SPEAKER" "$COLOR_RESET" "$(terminal_text "$*")"
  else
    printf '%s: %s\n' "$SPEAKER" "$(terminal_text "$*")"
  fi
}

heading() {
  heading_text="$(terminal_text "$1")"
  if [ "$COLOR_STDOUT" -eq 1 ]; then
    printf '%s%s%s\n' "$COLOR_BOLD" "$heading_text" "$COLOR_RESET"
  else
    printf '%s\n' "$heading_text"
  fi
}

success() {
  success_text="$(terminal_text "$1")"
  if [ "$COLOR_STDOUT" -eq 1 ]; then
    printf '%s%s%s%s\n' "$COLOR_BOLD" "$COLOR_GREEN" "$success_text" "$COLOR_RESET"
  else
    printf '%s\n' "$success_text"
  fi
}

# A warning: $1 in words, $2 what it is about (the update progress format's
# warning kinds), other by default, and $3 the raw cause behind it, if any,
# which goes on a cause: line of its own and into the event's detail, as a
# failure's does.
warning() {
  warning_text="$1"
  warning_kind="${2:-other}"
  warning_detail="${3:-}"
  emit_event warning "\"kind\":\"$warning_kind\",\"text\":$(json_quote "$warning_text")${warning_detail:+,\"detail\":$(json_quote "$warning_detail")}"
  if [ "$COLOR_STDOUT" -eq 1 ]; then
    printf '%s%s: %s%s\n' "$COLOR_YELLOW" "$SPEAKER" "$(terminal_text "$warning_text")" "$COLOR_RESET"
  else
    printf '%s: %s\n' "$SPEAKER" "$(terminal_text "$warning_text")"
  fi
  [ -z "$warning_detail" ] || printf '%s: cause: %s\n' "$SPEAKER" "$(terminal_text "$warning_detail")"
}

summary_line() {
  summary_label="$1"
  summary_value="$(terminal_text "$2")"
  if [ "$COLOR_STDOUT" -eq 1 ]; then
    printf '  %s%-10s%s %s\n' "$COLOR_CYAN" "$summary_label:" "$COLOR_RESET" "$summary_value"
  else
    printf '  %-10s %s\n' "$summary_label:" "$summary_value"
  fi
}

have() {
  have_tool="$1"
  command -v "$have_tool" >/dev/null 2>&1
}

require() {
  required_tool="$1"
  have "$required_tool" && return 0
  tool_missing "$required_tool"
}

# Stops for want of the tool $1, or of any of the tools $2 names, "a or b",
# naming $1 to install. An uninstall looks for its tools before it removes
# anything, and an install before it changes anything.
tool_missing() {
  missing_tool="$1"
  missing_tools="${2:-$1}"
  if [ "$OPERATION" = uninstall ]; then
    err "Couldn't uninstall Tirion without $missing_tools · nothing was removed · install $missing_tool, then run this command again"
  fi
  err "Couldn't install Tirion without $missing_tools · nothing changed · install $missing_tool, then run this command again"
}

# The build a failure names: Tirion and the version selected, once known.
selected_build() {
  selected_build_version="${version:-${promoted_version:-}}"
  printf 'Tirion%s' "${selected_build_version:+ $selected_build_version}"
}

# The way on where only a build newer than the selected one installs: for a
# version asked for by name, the command that installs the latest instead.
newer_build_step() {
  if [ -n "$REQUESTED_VERSION" ]; then
    printf 'install the latest Tirion with: %s' "$INSTALL_COMMAND"
  elif [ "$INSTALL_SOURCE" = release ]; then
    # A published release stays as it was published, so a fault of its
    # files is the publishers' to hear of.
    printf 'report it at %s' "$RELEASE_ISSUES_URL"
  fi
}

# Stops before the build to install is known, $1 what GitHub returned that
# could not be read: a run again reads it afresh.
selection_failed() {
  FAILURE_DETAIL="$1"
  err "Couldn't find the Tirion version to install · nothing changed · $RETRY_STEP"
}

# Stops where the latest release, or with --version the one of that
# version, holds no build ready to install, $1 why; $2 `latest` holds to the
# newest, for a fault that stops a search for any version alike.
no_ready_build() {
  FAILURE_DETAIL="$1"
  if [ -n "$REQUESTED_VERSION" ] && [ "${2:-}" != latest ]; then
    err "Couldn't find Tirion $REQUESTED_VERSION ready to install · nothing changed · install the latest Tirion with: $INSTALL_COMMAND"
  fi
  err "Couldn't find a Tirion version ready to install · nothing changed · run this command again once a new version is published"
}

# Stops where the public home has published no release yet, $1 how the run
# found that.
no_release_published() {
  FAILURE_DETAIL="$1"
  err "Couldn't find a Tirion release to install · none is published yet · nothing changed · run this command again once one is published"
}

# Stops where the download of the selected build, or its check, failed, $1
# why: a run again downloads it again.
download_failed() {
  FAILURE_DETAIL="$1"
  err "Couldn't download and check $(selected_build) · nothing changed · $RETRY_STEP"
}

# Stops where the selected build's files are not all there, $1 which: only
# a newer build has them.
build_incomplete() {
  FAILURE_DETAIL="$1"
  err "Couldn't download $(selected_build), whose files are incomplete · nothing changed · $(newer_build_step)"
}

# Stops where the download could not be saved where the update installs it
# from, in the install folder, $1 what could not be written.
save_failed() {
  FAILURE_DETAIL="$1"
  err "Couldn't save the download · nothing changed · make sure you can write to the install folder and its disk has room, then run this command again"
}

# The way on where the folder this run downloads into, its temporary
# folder's, has too little room: on Linux another folder, which TMPDIR names
# to mktemp; on macOS, whose mktemp keeps to the person's own temporary
# folder whatever TMPDIR says, and for a run `tirion update install` drives,
# which names the folder itself beside the installation, free space on its
# disk.
temporary_room_step() {
  if [ "$DRIVER" -eq 1 ] || [ "$(uname -s)" = Darwin ]; then
    printf '%s' 'free disk space, then run this command again'
  else
    printf '%s' 'set TMPDIR to a folder with more free space, then run this command again'
  fi
}

# What a download whose client could not write it says, GITHUB_FAILURE_REASON
# the client's exit status: every download goes into the run's temporary
# folder, which could not take it.
download_unsaved_clause() {
  printf '%s' "what it downloaded could not be saved in $(dirname "$tmpdir"), as when its disk is full ($GITHUB_FAILURE_REASON)"
}

# The words of an unpack of a checked download that failed, of the kind $1
# (unpack_failure), by the tool $2: UNPACK_REASON, what happened, and
# UNPACK_STEP, the way on. A run again downloads afresh what changed after
# its check, and where that fails again this computer is at fault, not the
# release; an archive this system's tool cannot read is the release's to
# hear of; and files that could not be written into the run's temporary
# folder go where there is room.
unpack_failure_words() {
  case "$1" in
    changed)
      UNPACK_REASON="the download passed its checks, then changed on this computer"
      UNPACK_STEP="run this command again, and if it fails again, check this computer's memory and disk"
      ;;
    unwritable)
      UNPACK_REASON="what it unpacked could not be saved in $(dirname "$tmpdir"), as when its disk is full"
      UNPACK_STEP="$(temporary_room_step)"
      ;;
    *)
      UNPACK_REASON="the download passed its checks, but this system's $2 could not unpack it"
      UNPACK_STEP="$RETRY_STEP"
      ;;
  esac
}

# Why the unpack of the archive named first, held to the SHA-256 named
# second before it, by the tool named third, which said what is given
# fourth, kept from the terminal, and ended with the status given fifth,
# failed; the argument given sixth and on read the whole archive with the
# same tool, writing nothing. UNPACK_SAID is the first line the tool said,
# or its status where it said nothing, the failure's cause. UNPACK_KIND is
# changed where the archive no longer has the SHA-256 it was checked
# against, as when a fault of this computer's memory, disk or filesystem
# changed it after its check; unwritable where the read alone goes through,
# as when the folder it unpacks into has no room left; and unreadable where
# that read fails too, as when this system's tar or gzip cannot read a
# sound archive. None of it runs until an unpack fails.
unpack_failure() {
  unpack_archive="$1"
  unpack_expected="$2"
  unpack_tool="$3"
  unpack_said_raw="$4"
  unpack_status="$5"
  UNPACK_SAID="$(printf '%s\n' "$unpack_said_raw" | sed -n '/[^[:space:]]/{p;q;}')"
  [ -n "$UNPACK_SAID" ] || UNPACK_SAID="$unpack_tool exited with status $unpack_status"
  shift 5
  if [ "$(sha256_file "$unpack_archive")" != "$unpack_expected" ]; then
    UNPACK_KIND=changed
  elif "$@" > /dev/null 2>&1; then
    UNPACK_KIND=unwritable
  else
    UNPACK_KIND=unreadable
  fi
}

# The room free, in KiB, on the filesystem that holds the given folder, as
# 'df -Pk' says it, which POSIX, BusyBox and macOS's df all take: the
# Available column of its one line, the number before the Capacity column's
# percentage, as a filesystem's name may hold spaces. Fails where df is
# missing or says nothing readable.
free_room_kib() {
  room_folder="$1"
  have df || return 1
  LC_ALL=C df -Pk "$room_folder" 2>/dev/null | LC_ALL=C awk '
    NR == 2 {
      for (i = 5; i <= NF; i++) {
        if ($i ~ /^[0-9]+%$/ && $(i - 1) ~ /^[0-9]+$/) { print $(i - 1); found = 1; exit }
      }
    }
    END { if (!found) exit 1 }
  '
}

# Stops before a download of the given size in bytes, a size the signed
# manifest or the artifact list states, into the given file, where the
# filesystem it goes to has less room free than that: Tirion CLI's run
# stops, and Tirion Desktop's part ends, in words that name the run's
# temporary folder. Where df cannot say, the download goes on, and a write
# that fails says so (describe_github_failure).
require_download_room() {
  room_target="$1"
  room_needed="$2"
  case "$room_needed" in
    ''|0|*[!0-9]*) return 0 ;;
    *) ;;
  esac
  room_free_kib="$(free_room_kib "$(dirname "$room_target")")" || return 0
  [ "$room_free_kib" -lt $(( (room_needed + 1023) / 1024 )) ] || return 0
  room_clause="the download needs $(format_download_bytes "$room_needed") free in $(dirname "$tmpdir"), and $(format_download_bytes "$((room_free_kib * 1024))") is free"
  [ "$EVENT_SCOPE" != app ] || desktop_fail "$room_clause" room
  err "Couldn't download $(selected_build) · nothing changed · $room_clause · $(temporary_room_step)"
}

# Whether the switch $1, which the variable $2 sets, is on.
is_true() {
  boolean_value="$1"
  boolean_variable="${2:-}"
  case "$boolean_value" in
    1|true|TRUE|yes|YES|on|ON) return 0 ;;
    0|false|FALSE|no|NO|off|OFF|'') return 1 ;;
    *) err "Can't read $boolean_variable=$boolean_value · nothing changed · set it to 1 or 0, then run this command again" ;;
  esac
}

# The options, in the words of this run's source: the public installer's
# take a version by its three parts too, and go after "sh -s --" in its
# command.
usage() {
    usage_latest='latest version. Tirion Desktop is skipped, with a warning, where it'
    usage_version='  --version VERSION   Install a specific version, such as 0.2.0.'
    usage_help='  --help, -h          Show these options without installing.'
  printf '%s\n' \
    'Tirion installer' \
    '' \
    "Usage: $SCRIPT_NAME [--no-app | --app] [--version VERSION] [--repair] [options]" \
    "       $SCRIPT_NAME --uninstall [--app] [options]" \
    '' \
    'With no options, install or update Tirion CLI and Tirion Desktop to the' \
    "$usage_latest" \
    'cannot run.' \
    '' \
    '  --no-app            Install or update Tirion CLI without Tirion Desktop;' \
    '                      refused while this installation has Tirion Desktop.' \
    '  --app               Require Tirion Desktop: fail when it cannot be installed.' \
    "$usage_version" \
    '                      You can also choose an older version explicitly.' \
    '  --repair            Reinstall the selected version even when it is current.' \
    '  --quit-app          With --uninstall, quit Tirion Desktop without asking.' \
    '                      Without a terminal, approve the update and everything' \
    '                      it restarts or stops.' \
    '  --no-shell-update   Leave terminal startup settings unchanged, at later' \
    "                      updates too; $NO_SHELL_UPDATE_VARIABLE=0 undoes it." \
    '  --dry-run           Show what would be installed without installing it.' \
    '  --uninstall         Remove Tirion CLI, Tirion Desktop if installed, terminal' \
    '                      setup and the entry that runs your automations while' \
    '                      Tirion is closed. With --app, remove only Tirion Desktop.' \
    '  --remove-user-data  With --uninstall, also delete saved sessions, settings,' \
    '                      and other Tirion data.' \
    '  --keep-user-data    With --uninstall, keep saved data without prompting.' \
    "$usage_help" \
    ''
    printf '%s\n' \
      'Options go after sh -s -- in the install command:' \
      "  $(install_command_with --no-app)" \
      '' \
      'Examples: replace --no-app with one of these combinations.' \
      '  --dry-run' \
      '  --version 0.2.0' \
      '  --uninstall --keep-user-data'
}

parse_arguments() {
  # Every option below is one this installer names or a version of digits
  # and dots, and anything else ends the run here, so the words are safe to
  # show in a command.
  GIVEN_OPTIONS="$*"
  # The versions --version takes: a release by its four parts, or by its
  # three, which name one release alone.
    version_example="0.2.0"
    version_pattern='^[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?$'
    version_unread="Can't read the version given to --version · nothing changed · write it as MAJOR.MINOR.PATCH, such as 0.2.0, or leave out --version for the latest version"
  while [ "$#" -gt 0 ]; do
    current_argument="$1"
    case "$current_argument" in
      --version|--version=*)
        [ -z "$REQUESTED_VERSION" ] || err "Can't install two versions at once · nothing changed · run it again with one --version"
        if [ "$current_argument" = --version ]; then
          [ "$#" -ge 2 ] || err "Can't use --version without a version · nothing changed · give it one, such as --version $version_example"
          shift
          REQUESTED_VERSION="$1"
        else
          REQUESTED_VERSION="${current_argument#--version=}"
        fi
        # A public release may come with the v its tag starts with, as a
        # person copies it from the release: v0.2.0 is 0.2.0.
        [ "$INSTALL_SOURCE" != release ] || REQUESTED_VERSION="${REQUESTED_VERSION#v}"
        case "$REQUESTED_VERSION" in
          *[!0-9.]*) err "$version_unread" ;;
        esac
        printf '%s' "$REQUESTED_VERSION" | grep -Eq "$version_pattern" || err "$version_unread"
        ;;
      --no-shell-update)
        NO_SHELL_UPDATE=1
        SHELL_UPDATE_CHOSEN=1
        ;;
      --dry-run)
        DRY_RUN=1
        ;;
      --app)
        APP_REQUESTED=1
        ;;
      --no-app)
        NO_APP=1
        ;;
      --quit-app)
        QUIT_APP=1
        ;;
      --repair)
        REPAIR=1
        ;;
      --stage-only)
        STAGE_ONLY=1
        ;;
      --app-only)
        APP_ONLY=1
        ;;
      --uninstall)
        [ "$OPERATION" = install ] || err "Can't take --uninstall twice · nothing changed · run it again with one --uninstall"
        OPERATION="uninstall"
        ;;
      --remove-user-data)
        [ "$USER_DATA_CHOICE" = prompt ] \
          || err "Can't both keep and remove your saved data · nothing changed · run it again with --keep-user-data to keep it, or with --remove-user-data to delete it"
        USER_DATA_CHOICE="remove"
        ;;
      --keep-user-data)
        [ "$USER_DATA_CHOICE" = prompt ] \
          || err "Can't both keep and remove your saved data · nothing changed · run it again with --keep-user-data to keep it, or with --remove-user-data to delete it"
        USER_DATA_CHOICE="keep"
        ;;
      --help|-h)
        usage
        exit 0
        ;;
      *) err "Can't run the installer with $current_argument, which it doesn't take · nothing changed · run it with --help for the options it takes" ;;
    esac
    shift
  done
  if [ "$OPERATION" != uninstall ] && [ "$USER_DATA_CHOICE" != prompt ]; then
    err "Can't use --remove-user-data or --keep-user-data while installing · nothing changed · add --uninstall to remove Tirion, or run it again without them"
  fi
  if [ "$OPERATION" = uninstall ] && [ -n "$REQUESTED_VERSION" ]; then
    err "Can't use --version with --uninstall · nothing changed · run it again without --version"
  fi
  if [ "$OPERATION" = uninstall ] && [ "$DRY_RUN" -eq 1 ]; then
    err "Can't preview an uninstall · nothing changed · run it again without --dry-run to remove Tirion"
  fi
  if [ "$OPERATION" = uninstall ] && [ "$APP_REQUESTED" -eq 1 ] && [ "$USER_DATA_CHOICE" != prompt ]; then
    err "Can't use --remove-user-data or --keep-user-data with --uninstall --app, which removes Tirion Desktop alone · nothing changed · run it again without them"
  fi
  if [ "$NO_APP" -eq 1 ] && [ "$APP_REQUESTED" -eq 1 ]; then
    err "Can't use --app and --no-app together · nothing changed · run it again with --app to require Tirion Desktop, or with --no-app to leave it out"
  fi
  if [ "$NO_APP" -eq 1 ] && [ "$OPERATION" = uninstall ]; then
    err "Can't use --no-app with --uninstall · nothing changed · run it again without --no-app, or with --app to remove Tirion Desktop alone"
  fi
  if [ "$REPAIR" -eq 1 ] && [ "$OPERATION" = uninstall ]; then
    err "Can't repair and remove Tirion at once · nothing changed · run it again with --repair to reinstall it, or with --uninstall to remove it"
  fi
  if [ "$REPAIR" -eq 1 ] && [ "$DRY_RUN" -eq 1 ]; then
    err "Can't repair Tirion in a preview · nothing changed · run it again without --dry-run to repair it"
  fi
  if [ "$STAGE_ONLY" -eq 1 ] && { [ "$OPERATION" = uninstall ] || [ "$DRY_RUN" -eq 1 ]; }; then
    err "--stage-only stages an install; it cannot be used with --uninstall or --dry-run"
  fi
  if [ "$APP_ONLY" -eq 1 ] && { [ "$STAGE_ONLY" -eq 0 ] || [ "$NO_APP" -eq 1 ]; }; then
    # The option is the driver's, as --stage-only is: a run of the public
    # releases says whose it is, in the words the PowerShell installer
    # gives it.
    [ "$INSTALL_SOURCE" != release ] \
      || err "Can't use --app-only, which only tirion update passes · nothing changed · run this command again without it"
  fi
}

# What `tirion update install` hands the installer it drives, checked before
# anything else runs. The events file comes first, so that a refusal of what
# the driver hands reaches the driver as a failed event in the same words.
read_driver_environment() {
  if [ -n "${TIRION_DOGFOOD_EVENTS_FILE:-}" ]; then
    validate_absolute_path "TIRION_DOGFOOD_EVENTS_FILE" "$TIRION_DOGFOOD_EVENTS_FILE"
    DOGFOOD_EVENTS_FILE="$TIRION_DOGFOOD_EVENTS_FILE"
  fi
  case "${TIRION_DOGFOOD_DRIVER:-}" in
    '') ;;
    "tirion-update/$DOGFOOD_DRIVER_VERSION")
      DRIVER=1
      ;;
    *) refuse_driven_run "TIRION_DOGFOOD_DRIVER is $TIRION_DOGFOOD_DRIVER, and this installer takes tirion-update/$DOGFOOD_DRIVER_VERSION alone" ;;
  esac
  # The driver drives the transaction itself and asks for a stage alone, in
  # the folder it names.
  if [ "$STAGE_ONLY" -eq 1 ]; then
    # The option is the driver's alone: a run of the public releases a
    # person gives it to says whose it is, and names no variable of the
    # driver's, in the words the PowerShell installer gives it.
    [ "$DRIVER" -eq 1 ] || [ "$INSTALL_SOURCE" != release ] \
      || err "Can't use --stage-only, which only tirion update passes · nothing changed · run this command again without it"
    [ -n "${TIRION_DOGFOOD_STAGE_DIR:-}" ] \
      || refuse_driven_run "TIRION_DOGFOOD_STAGE_DIR names no folder to stage the build in"
    validate_absolute_path "TIRION_DOGFOOD_STAGE_DIR" "$TIRION_DOGFOOD_STAGE_DIR"
    [ -d "$TIRION_DOGFOOD_STAGE_DIR" ] && [ ! -L "$TIRION_DOGFOOD_STAGE_DIR" ] \
      && [ -z "$(ls -A "$TIRION_DOGFOOD_STAGE_DIR" 2>/dev/null)" ] \
      || refuse_driven_run "TIRION_DOGFOOD_STAGE_DIR must name an empty folder: $TIRION_DOGFOOD_STAGE_DIR"
    RUN_MODE=stage_only
    STAGE_ASSEMBLY="$TIRION_DOGFOOD_STAGE_DIR"
  elif [ "$DRIVER" -eq 1 ]; then
    refuse_driven_run "$TIRION_DOGFOOD_DRIVER drives the update itself, so it runs this installer with --stage-only"
  fi
}

# Refuse a run `tirion update install` asks for in a way this installer
# doesn't take, before anything runs. Its person can't tell these apart and
# can do nothing about them but run the install command, so they share one
# sentence, and what was wrong, $1, goes on the cause line and into the
# failed event's detail.
refuse_driven_run() {
  FAILURE_DETAIL="$1"
  err "Couldn't update Tirion · nothing changed · run the install command: $INSTALL_COMMAND"
}

is_current_release_line() {
  installed_version_line="$1"
  expected_release_version="$2"
  case "$installed_version_line" in
    "tirion $expected_release_version"|"tirion $expected_release_version+"*) return 0 ;;
    *) return 1 ;;
  esac
}

shell_quote() {
  shell_quote_value="$1"
  printf "'"
  printf '%s' "$shell_quote_value" | sed "s/'/'\\\\''/g"
  printf "'"
}

# $1 as one word of a command a person pastes into a POSIX shell: as written
# where every shell reads it as one literal word, else in single quotes, as
# Tirion itself writes a path in a command.
command_word() {
  command_word_value="$1"
  case "$command_word_value" in
    ''|-*|'~'*|*[!A-Za-z0-9_./:=+-]*) shell_quote "$command_word_value" ;;
    *) printf '%s' "$command_word_value" ;;
  esac
}

fish_double_quote() {
  fish_quote_value="$1"
  printf '%s' "$fish_quote_value" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\$/\\$/g'
}

validate_absolute_path() {
  path_name="$1"
  path_value="$2"
  case "$path_value" in
    /*) ;;
    *) err "Can't use $path_value for $path_name, which takes a full path · nothing changed · give one that starts with /, then run this command again" ;;
  esac
  case "$path_value" in
    *'
'*) err "Can't use the path given for $path_name, which holds a line break · nothing changed · give it on one line, then run this command again" ;;
    *) ;;
  esac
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

dogfood_environment_file() {
  printf '%s' "${TIRION_DOGFOOD_ENV_FILE:-$HOME/.config/tirion/${ACTIVATION_ID:+$ACTIVATION_ID-}env.sh}"
}

dogfood_fish_config() {
  case "${XDG_CONFIG_HOME:-}" in
    /*) fish_config_root="$XDG_CONFIG_HOME" ;;
    *) fish_config_root="$HOME/.config" ;;
  esac
  printf '%s' "${TIRION_DOGFOOD_FISH_CONFIG:-$fish_config_root/fish/conf.d/tirion${ACTIVATION_ID:+-$ACTIVATION_ID}.fish}"
}

shell_basename() {
  shell_basename_value="${1##*/}"
  printf '%s' "${shell_basename_value#-}"
}

launching_shell() (
  # Start with our PID: PPID is not available in every POSIX interpreter.
  # The download command adds a sh wrapper; walk through such launchers to
  # find the user's shell, with a bound for unavailable or unusual process trees.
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
  DOGFOOD_SHELL="sh"
  if [ "$NO_SHELL_UPDATE" -eq 1 ] || [ -n "${TIRION_DOGFOOD_SHELL_PROFILE:-}" ]; then
    return
  fi
  if [ -n "${TIRION_DOGFOOD_SHELL:-}" ]; then
    DOGFOOD_SHELL="$(shell_basename "$TIRION_DOGFOOD_SHELL")"
    case "$DOGFOOD_SHELL" in
      bash|zsh|fish|sh|dash|ash|ksh) ;;
      *)
        # The run refuses a shell it does not take, and names the variable as
        # the one to unset, which nothing else says.
        [ "$INSTALL_SOURCE" != release ] \
          || err "Can't set new terminals up for $DOGFOOD_SHELL, which TIRION_DOGFOOD_SHELL names · nothing changed · unset TIRION_DOGFOOD_SHELL to set up the shell you run the installer from, or add --no-shell-update to leave your terminal startup settings unchanged, then run this command again"
        ;;
    esac
    return
  fi
  DOGFOOD_SHELL="$(launching_shell)"
  if [ -z "$DOGFOOD_SHELL" ]; then
    DOGFOOD_SHELL="$(shell_basename "${SHELL:-sh}")"
  fi
}

# Calls $1 with each startup file that can hold the activation: the explicit
# profile when one is set, else every file an install writes for zsh, bash or
# another POSIX shell, the file ENV names among them. The root installer
# writes there for ksh, mksh, dash and the like where ENV is an absolute path
# with nothing a shell expands, other than .profile; whatever the shell, a
# file without the activation is left as it is.
for_each_activation_profile() {
  activation_callback="$1"
  if [ -n "${TIRION_DOGFOOD_SHELL_PROFILE:-}" ]; then
    validate_absolute_path "the shell profile" "$TIRION_DOGFOOD_SHELL_PROFILE"
    "$activation_callback" "$TIRION_DOGFOOD_SHELL_PROFILE"
    return
  fi
  for activation_profile in \
    "$(zsh_profile_directory)/.zshrc" \
    "$(zsh_profile_directory)/.zprofile" \
    "$HOME/.zshrc" \
    "$HOME/.zprofile" \
    "$HOME/.bashrc" \
    "$HOME/.bash_profile" \
    "$HOME/.bash_login" \
    "$HOME/.profile"
  do
    "$activation_callback" "$activation_profile"
  done
  case "${ENV:-}" in
    *[\$\`]*|"$HOME/.profile") ;;
    /*) "$activation_callback" "$ENV" ;;
    *) ;;
  esac
}

# 0 when the startup file sources this activation, 1 when it does not or is
# absent, and 2 when it cannot be read. The root installer writes the line
# that loads the environment file only while it is there; earlier ones, and
# a person by hand, wrote the plain `.` of it.
profile_activation_state() {
  activation_state_file="$1"
  [ -f "$activation_state_file" ] || return 1
  activation_state_line=". $(shell_quote "$DOGFOOD_ENV_FILE")"
  grep -Fqx -e "$activation_state_line" -e "if [ -f ${activation_state_line#. } ]; then $activation_state_line; fi" \
    "$activation_state_file" 2>/dev/null && return 0
  [ "$?" -eq 1 ] && return 1
  return 2
}

# The way on where Tirion's terminal setup stays in the startup file $1: the
# line that sources it, as the file holds it, is what matters of it, and
# once the person removed that line, the uninstall finds nothing of Tirion's
# in the file.
activation_line_step() {
  activation_step_profile="$1"
  activation_step_line=". $(shell_quote "$DOGFOOD_ENV_FILE")"
  activation_step_guarded="if [ -f ${activation_step_line#. } ]; then $activation_step_line; fi"
  if grep -Fqx -e "$activation_step_guarded" "$activation_step_profile" 2>/dev/null; then
    activation_step_line="$activation_step_guarded"
  fi
  printf 'remove its line "%s" yourself, then run this command again' "$activation_step_line"
}

# The file the startup file $1 names, through each symbolic link that leads
# to it, as the root installer finds it: a link a person keeps, as into a
# folder of their dotfiles, stays a link, and the file it leads to is what
# changes.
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

# The cleanup never writes a startup file in place: it writes the file
# without Tirion's lines as a copy beside the file a link leads to, its
# permissions kept, and renames the copy over it, so a cleanup stopped at any
# moment leaves the file as it was or without those lines, never part of it.
# So the file and its folder must both be writable, and the file one this
# user owns that no other name reaches as a hard link, which a rename would
# part from it. A file someone made read-only is not forced, and nothing else
# is removed while one would stop the cleanup.
#
# A startup file the install made goes with the lines: the root installer
# writes them from the first line of a file it makes, and after a blank line
# in one that was there (install.sh's add_to_profile). So a file that holds
# the lines from its first line on and nothing else is removed, and a
# person's own file, empty before the install, stays as an empty file.
check_profile_source_removal() {
  removal_profile="$1"
  if profile_activation_state "$removal_profile"; then
    removal_file="$(profile_file "$removal_profile")"
    if [ ! -w "$removal_file" ]; then
      err "Can't remove Tirion's terminal setup from $removal_profile while it isn't writable · nothing was removed · $(activation_line_step "$removal_profile")"
    fi
    if [ ! -w "$(dirname "$removal_file")" ]; then
      err "Can't remove Tirion's terminal setup from $removal_profile while its folder isn't writable · nothing was removed · $(activation_line_step "$removal_profile")"
    fi
    [ -n "$(find "$removal_file" -prune -links 1 -user "$(id -u 2>/dev/null)" 2>/dev/null)" ] \
      || err "Can't remove Tirion's terminal setup from $removal_profile, which can't be replaced whole · nothing was removed · $(activation_line_step "$removal_profile")"
  elif [ "$?" -eq 2 ]; then
    err "Couldn't read $removal_profile to remove Tirion's terminal setup from it · nothing was removed · make it readable, then run this command again"
  fi
}

check_managed_file_removal() {
  removal_managed_file="$1"
  [ -f "$removal_managed_file" ] && [ "$(head -n 1 "$removal_managed_file")" = "$ACTIVATION_MANAGED_HEADER" ] || return 0
  [ -w "$(dirname "$removal_managed_file")" ] \
    || err "Can't remove Tirion's terminal setup file $removal_managed_file while its folder isn't writable · nothing was removed · make $(dirname "$removal_managed_file") writable, then run this command again"
}

check_fish_config_removal() {
  cleanup_fish_config="$1"
  validate_absolute_path "the fish configuration" "$cleanup_fish_config"
  fish_activation_names_another_dir || check_managed_file_removal "$cleanup_fish_config"
}

# Checks, before anything is removed, that the cleanup can remove every
# activation it would: an unwritable file would otherwise stop the uninstall
# halfway, with the executables gone and the activation left behind.
check_dogfood_environment_removal() {
  [ "$NO_SHELL_UPDATE" -eq 0 ] || return 0
  DOGFOOD_ENV_FILE="$(dogfood_environment_file)"
  validate_absolute_path "the environment file" "$DOGFOOD_ENV_FILE"
  if ! posix_activation_names_another_dir; then
    for_each_activation_profile check_profile_source_removal
    check_managed_file_removal "$DOGFOOD_ENV_FILE"
  fi
  check_fish_config_removal "$(dogfood_fish_config)"
}

# Runs $@, whose output goes nowhere, and keeps the first line it says when
# it fails in RUN_CAUSE, the raw cause err_with_cause names on a line of its
# own rather than in the sentence or before it.
run_keeping_cause() {
  run_keeping_cause_program="$1"
  RUN_CAUSE=""
  # Each is one change of a file, which a stop lets end: the person's
  # ctrl+c, a closed terminal or an end from outside reaches the run, which
  # stops before its next change (stop_before_the_next_removal).
  run_keeping_cause_output="$(trap '' HUP INT TERM; "$@" 2>&1)" && return 0
  run_keeping_cause_status=$?
  RUN_CAUSE="$(printf '%s\n' "$run_keeping_cause_output" | sed -n '/[^[:space:]]/{p;q;}')"
  [ -n "$RUN_CAUSE" ] || RUN_CAUSE="$run_keeping_cause_program exited with status $run_keeping_cause_status"
  return 1
}

# Fails with the sentence $1 and, beside it, the cause run_keeping_cause kept.
err_with_cause() {
  err_with_cause_text="$1"
  FAILURE_DETAIL="$RUN_CAUSE"
  err "$err_with_cause_text"
}

remove_profile_source() {
  cleanup_profile="$1"
  # A startup file without the activation is left alone, whatever its mode.
  profile_activation_state "$cleanup_profile" || return 0
  cleanup_file="$(profile_file "$cleanup_profile")"
  cleanup_source_line=". $(shell_quote "$DOGFOOD_ENV_FILE")"
  cleanup_guarded_line="if [ -f ${cleanup_source_line#. } ]; then $cleanup_source_line; fi"
  cleanup_header="$ACTIVATION_COMMENT"
  cleanup_parent="$(dirname "$cleanup_file")"
  # The startup files are cleaned once the command line is gone, and one that
  # stops the cleanup is left as it was.
  cleanup_unchanged="Couldn't remove Tirion's terminal setup from $cleanup_profile · it is unchanged, and Tirion CLI is removed · $(activation_line_step "$cleanup_profile")"
  if ! cleanup_staged="$(mktemp "$cleanup_parent/.tirion-profile.XXXXXX" 2>&1)"; then
    FAILURE_DETAIL="$cleanup_staged"
    err "$cleanup_unchanged"
  fi
  if ! run_keeping_cause cp -p "$cleanup_file" "$cleanup_staged" \
      || ! { true > "$cleanup_staged"; } 2>/dev/null; then
    rm -f "$cleanup_staged"
    [ -n "$RUN_CAUSE" ] || RUN_CAUSE="its copy, $cleanup_staged, is not writable"
    err_with_cause "$cleanup_unchanged"
  fi
  cleanup_removed=0
  cleanup_first_line=""
  IFS= read -r cleanup_first_line < "$cleanup_file" || true
  # Install writes one blank line directly before the activation block, so
  # one blank line is held back until the next line shows whether it belongs
  # to a block being removed; otherwise every install/uninstall cycle would
  # leave a blank line behind.
  cleanup_blank_held=0
  while IFS= read -r cleanup_line || [ -n "$cleanup_line" ]; do
    if [ -z "$cleanup_line" ]; then
      if [ "$cleanup_blank_held" -eq 1 ]; then
        printf '\n' >> "$cleanup_staged"
      fi
      cleanup_blank_held=1
      continue
    fi
    if [ "$cleanup_line" = "$cleanup_header" ]; then
      cleanup_next_line=""
      if IFS= read -r cleanup_next_line || [ -n "$cleanup_next_line" ]; then
        if [ "$cleanup_next_line" = "$cleanup_source_line" ] || [ "$cleanup_next_line" = "$cleanup_guarded_line" ]; then
          cleanup_removed=1
          cleanup_blank_held=0
          continue
        fi
        if [ "$cleanup_blank_held" -eq 1 ]; then
          printf '\n' >> "$cleanup_staged"
          cleanup_blank_held=0
        fi
        printf '%s\n%s\n' "$cleanup_line" "$cleanup_next_line" >> "$cleanup_staged"
        continue
      fi
    elif [ "$cleanup_line" = "$cleanup_source_line" ] || [ "$cleanup_line" = "$cleanup_guarded_line" ]; then
      cleanup_removed=1
      continue
    fi
    if [ "$cleanup_blank_held" -eq 1 ]; then
      printf '\n' >> "$cleanup_staged"
      cleanup_blank_held=0
    fi
    printf '%s\n' "$cleanup_line" >> "$cleanup_staged"
  done < "$cleanup_file"
  if [ "$cleanup_blank_held" -eq 1 ]; then
    printf '\n' >> "$cleanup_staged"
  fi

  if [ "$cleanup_removed" -eq 1 ] && [ "$cleanup_first_line" = "$cleanup_header" ] && [ ! -s "$cleanup_staged" ]; then
    rm -f "$cleanup_staged"
    run_keeping_cause rm -f "$cleanup_file" || err_with_cause "$cleanup_unchanged"
    info "Removed $cleanup_profile, which held only $ACTIVATION_WORDS"
  elif [ "$cleanup_removed" -eq 1 ]; then
    if ! run_keeping_cause mv "$cleanup_staged" "$cleanup_file"; then
      rm -f "$cleanup_staged"
      err_with_cause "$cleanup_unchanged"
    fi
    info "Removed $ACTIVATION_WORDS from $cleanup_profile"
  else
    rm -f "$cleanup_staged"
  fi
}

remove_managed_environment_file() {
  managed_path="$1"
  managed_label="$2"
  if [ -f "$managed_path" ]; then
    managed_first_line="$(head -n 1 "$managed_path")"
    if [ "$managed_first_line" = "$ACTIVATION_MANAGED_HEADER" ]; then
      run_keeping_cause rm -f "$managed_path" \
        || err_with_cause "Couldn't remove $managed_path, Tirion's terminal setup · it is still there, and Tirion CLI is removed · remove it yourself, then run this command again"
      info "Removed $managed_label: $managed_path"
    else
      warning "Kept $managed_path: it doesn't say Tirion's installer manages it, so it may be yours"
    fi
  elif [ -e "$managed_path" ]; then
    warning "Kept $managed_path: it isn't a file, so it isn't Tirion's terminal setup"
  fi
}

# The folder the environment file is in where no variable names that file,
# $HOME/.config/tirion, which the root installer makes for Tirion's terminal
# setup alone: it goes once nothing is left in it, so it is tried after
# every file of this setup went, the fish configuration a variable put there
# included, and another installation's environment file there keeps it. A
# folder TIRION_DOGFOOD_ENV_FILE names may be the person's own, and stays.
remove_empty_environment_folder() {
  [ -z "${TIRION_DOGFOOD_ENV_FILE:-}" ] || return 0
  rmdir "$(dirname "$DOGFOOD_ENV_FILE")" 2>/dev/null || true
}

remove_fish_environment_file() {
  cleanup_fish_config="$1"
  if fish_activation_names_another_dir; then
    warn_foreign_activation "$cleanup_fish_config"
  else
    remove_managed_environment_file "$cleanup_fish_config" "$ACTIVATION_FISH_WORDS"
  fi
}

remove_dogfood_environment() {
  if [ "$NO_SHELL_UPDATE" -eq 1 ]; then
    info "Shell environment cleanup skipped"
    return
  fi

  DOGFOOD_ENV_FILE="$(dogfood_environment_file)"
  cleanup_fish_config="$(dogfood_fish_config)"
  validate_absolute_path "the environment file" "$DOGFOOD_ENV_FILE"
  validate_absolute_path "the fish configuration" "$cleanup_fish_config"

  # Each activation is judged on its own: the POSIX file (with the profile
  # lines that source it) and the fish configuration can belong to different
  # installations, and one written for another directory must not keep the
  # other from being removed.
  if posix_activation_names_another_dir; then
    warn_foreign_activation "$DOGFOOD_ENV_FILE"
  else
    for_each_activation_profile remove_profile_source
    remove_managed_environment_file "$DOGFOOD_ENV_FILE" "$ACTIVATION_FILE_WORDS"
  fi
  remove_fish_environment_file "$cleanup_fish_config"
  remove_empty_environment_folder
}

# The way on that runs this uninstall for the installation in the folder $1,
# written as the person types it, with the options $2: the public command
# pipes the installer to sh, which the folder's variable must reach, so it
# goes before sh, not before curl.
uninstall_folder_step() {
    printf 'run: curl -fsSL %s | %s=%s sh -s -- %s' "$RELEASE_INSTALLER_URL" "$INSTALL_DIR_VARIABLE" "$1" "$2"
}

warn_foreign_activation() {
  foreign_activation_file="$1"
  warning "Kept $foreign_activation_file: it sets up the Tirion in $activation_owner_dir, not the one in $INSTALL_DIR · to uninstall that one too, $(uninstall_folder_step "$(shell_quote "$activation_owner_dir")" --uninstall)"
}

# Whether the managed activation file $1 holds the line $2, which names the
# folder it sets up: Tirion's terminal setup for that folder alone.
managed_file_holds_line() {
  [ -f "$1" ] && [ "$(head -n 1 "$1")" = "$ACTIVATION_MANAGED_HEADER" ] && grep -Fqx "$2" "$1"
}

# Tirion's terminal setup that names this install folder, which a folder the
# person deleted leaves behind: the shell environment, with the startup-file
# lines that source it, and the fish configuration, each checked that it can
# go with $1 = check, or removed with $1 = remove. One that names no folder,
# as an older installer's, may be any installation's, so only a folder that
# holds Tirion takes it for its own (remove_dogfood_environment).
# LEFT_TERMINAL_SETUP is 1 where there is any.
terminal_setup_left_for_folder() {
  LEFT_TERMINAL_SETUP=0
  [ "$NO_SHELL_UPDATE" -eq 0 ] || return 0
  DOGFOOD_ENV_FILE="$(dogfood_environment_file)"
  cleanup_fish_config="$(dogfood_fish_config)"
  validate_absolute_path "the environment file" "$DOGFOOD_ENV_FILE"
  validate_absolute_path "the fish configuration" "$cleanup_fish_config"
  if managed_file_holds_line "$DOGFOOD_ENV_FILE" "$ACTIVATION_VARIABLE=$(shell_quote "$INSTALL_DIR")"; then
    LEFT_TERMINAL_SETUP=1
    if [ "$1" = check ]; then
      for_each_activation_profile check_profile_source_removal
      check_managed_file_removal "$DOGFOOD_ENV_FILE"
    else
      for_each_activation_profile remove_profile_source
      remove_managed_environment_file "$DOGFOOD_ENV_FILE" "$ACTIVATION_FILE_WORDS"
    fi
  fi
  if managed_file_holds_line "$cleanup_fish_config" "set -l $ACTIVATION_VARIABLE \"$(fish_double_quote "$INSTALL_DIR")\""; then
    LEFT_TERMINAL_SETUP=1
    if [ "$1" = check ]; then
      check_managed_file_removal "$cleanup_fish_config"
    else
      remove_managed_environment_file "$cleanup_fish_config" "$ACTIVATION_FISH_WORDS"
    fi
  fi
  if [ "$1" = remove ] && [ "$LEFT_TERMINAL_SETUP" -eq 1 ]; then
    remove_empty_environment_folder
  fi
}

# Whether a managed activation file was written for a different install
# directory. Activation for another directory is the only record of where
# that installation lives, so this uninstall must not delete it. A file with
# no directory line, as an older installer wrote, is taken as this
# installation's.
# On a match, `activation_owner_dir` holds that directory, unescaped.
posix_activation_names_another_dir() {
  activation_owner_dir=""
  [ -f "$DOGFOOD_ENV_FILE" ] \
    && [ "$(head -n 1 "$DOGFOOD_ENV_FILE")" = "$ACTIVATION_MANAGED_HEADER" ] \
    && grep -q "^$ACTIVATION_VARIABLE=" "$DOGFOOD_ENV_FILE" \
    && ! grep -Fqx "$ACTIVATION_VARIABLE=$(shell_quote "$INSTALL_DIR")" "$DOGFOOD_ENV_FILE" \
    || return 1
  # Undo `shell_quote`: strip the outer quotes, then turn each '\'' back
  # into a single quote.
  activation_owner_dir="$(
    sed -n "s/^$ACTIVATION_VARIABLE='\(.*\)'\$/\1/p" "$DOGFOOD_ENV_FILE" \
      | head -n 1 \
      | sed "s/'\\\\''/'/g"
  )"
  return 0
}

fish_activation_names_another_dir() {
  activation_owner_dir=""
  [ -f "$cleanup_fish_config" ] \
    && [ "$(head -n 1 "$cleanup_fish_config")" = "$ACTIVATION_MANAGED_HEADER" ] \
    && grep -q "^set -l $ACTIVATION_VARIABLE " "$cleanup_fish_config" \
    && ! grep -Fqx "set -l $ACTIVATION_VARIABLE \"$(fish_double_quote "$INSTALL_DIR")\"" "$cleanup_fish_config" \
    || return 1
  # Undo `fish_double_quote`: every backslash escapes the character after it.
  activation_owner_dir="$(
    sed -n "s/^set -l $ACTIVATION_VARIABLE \"\(.*\)\"\$/\1/p" "$cleanup_fish_config" \
      | head -n 1 \
      | sed 's/\\\(.\)/\1/g'
  )"
  return 0
}

resolve_tirion_home_for_uninstall() {
  if [ "${TIRION_HOME+x}" = x ]; then
    [ -n "$TIRION_HOME" ] || err "Can't use TIRION_HOME, which is set but empty · nothing was removed · unset it for the usual folder, or set it to the folder Tirion keeps its data in, then run this command again"
    # Tirion refuses a relative TIRION_HOME, so none holds what the uninstall
    # would remove; one taken as given would name paths below this folder.
    validate_absolute_path "TIRION_HOME" "$TIRION_HOME"
    TIRION_USER_DATA_DIR="$TIRION_HOME"
    return
  fi
  # Tirion reads this variable through its one flag grammar
  # (`storage_layout::ephemeral_home_requested`, through `asc_brand::env_flag`):
  # `1`, `true`, `yes` or `on`, in any case and with surrounding whitespace,
  # asks for a throwaway home. Any other value still uses the durable home, so
  # it is the durable home that must be offered here.
  ephemeral_spelling="${TIRION_HOME_EPHEMERAL:-}"
  ephemeral_spelling="${ephemeral_spelling#"${ephemeral_spelling%%[![:space:]]*}"}"
  ephemeral_spelling="${ephemeral_spelling%"${ephemeral_spelling##*[![:space:]]}"}"
  case "$ephemeral_spelling" in
    1|[Tt][Rr][Uu][Ee]|[Yy][Ee][Ss]|[Oo][Nn])
      TIRION_USER_DATA_DIR=""
      return 0
      ;;
    *) ;;
  esac
  TIRION_USER_DATA_DIR="$HOME/.tirion"
}

# Whether the installer may ask the person: a controlling terminal, and no
# `tirion update install` driving it, whose stage-only run asks nothing.
has_controlling_terminal() {
  [ "${DRIVER:-0}" -eq 0 ] && ( : < /dev/tty ) 2>/dev/null
}

# The system's tool this run holds the update lock with: macOS's own
# /usr/bin/lockf, and flock on Linux, util-linux's, which answers 75 for a
# lock another process holds as lockf does, or another, as busybox's, which
# answers 1 for that as for any failure. Nothing, and success, where neither
# is there, or no mkfifo: the run goes on without the lock.
update_lock_tool() {
  have mkfifo || return 0
  if [ "$(uname -s 2>/dev/null)" = Darwin ]; then
    [ ! -x /usr/bin/lockf ] || printf lockf
  elif have flock; then
    if flock --version 2>/dev/null | grep -q util-linux; then
      printf util-linux-flock
    else
      printf flock
    fi
  fi
  return 0
}

# Removes the folder of this run's holder: its fifos and what the tool said.
forget_update_lock_work() {
  [ -n "$UPDATE_LOCK_WORK" ] || return 0
  rm -rf "$UPDATE_LOCK_WORK" 2>/dev/null || true
  UPDATE_LOCK_WORK=""
}

# Takes the update lock for this run before its first change, $1 the run's
# verb, install or uninstall, and $2 what is safe, or stops it, nothing
# changed, where another process holds it. The holder is the system's tool,
# which takes the lock at once or answers that it can't, and runs a shell
# that says `held` and reads its input, from a fifo this run keeps open on
# descriptor 9, until this run says `release` there or the input ends, as
# when this run ends, however it ends. Every other process this run starts
# inherits that descriptor, and one may outlive the run, as the telemetry
# sender a tirion leaves does, holding the input open for as long as it
# lives: so the lock goes on the line, not on the input's end, and each
# tirion this run asks gets the input closed (ask_installed_tirion), so even a
# run that is killed keeps no lock in a process of Tirion's. flock leaves the
# locked file open in the shell it runs, which keeps the lock should flock
# end first; macOS's lockf keeps it to itself, so there the lock lasts as
# long as lockf does. A missing update folder is made for this user alone, and only by the
# installation's owner where the owner can write the install folder: one
# another user made, as under sudo, is a folder the owner's build cannot
# write, and with no folder no process holds the lock, as none holds it in
# an install folder its owner cannot write. Without the folder, or the tool,
# the run goes on without the lock. An uninstall, which removes nothing from
# an install folder it cannot write, stops at once there.
hold_update_lock() {
  hold_verb="$1"
  hold_kept="$2"
  [ "$hold_verb" != uninstall ] || [ -w "$INSTALL_DIR" ] \
    || err "Can't uninstall Tirion while $INSTALL_DIR isn't writable · $hold_kept · make it writable, then run this command again"
  hold_tool="$(update_lock_tool)"
  [ -n "$hold_tool" ] || return 0
  UPDATE_LOCK_TOOL="$hold_tool"
  if [ ! -d "$UPDATE_FOLDER" ]; then
    [ -w "$INSTALL_DIR" ] && [ -n "$(find "$INSTALL_DIR" -prune -user "$(id -u 2>/dev/null)" 2>/dev/null)" ] \
      || return 0
    if ! hold_refused="$(mkdir -p -m 700 "$UPDATE_FOLDER" 2>&1)"; then
      FAILURE_DETAIL="$hold_refused"
      err "Couldn't take Tirion's update lock in $INSTALL_DIR · $hold_kept · run this command again"
    fi
  fi
  if ! UPDATE_LOCK_WORK="$(mktemp -d 2>/dev/null || mktemp -d -t "$TEMPORARY_NAME-lock" 2>&1)"; then
    FAILURE_DETAIL="$UPDATE_LOCK_WORK"
    UPDATE_LOCK_WORK=""
    err "Couldn't take Tirion's update lock in $INSTALL_DIR · $hold_kept · run this command again"
  fi
  if ! hold_refused="$(mkfifo "$UPDATE_LOCK_WORK/input" "$UPDATE_LOCK_WORK/said" 2>&1)"; then
    FAILURE_DETAIL="$hold_refused"
    forget_update_lock_work
    err "Couldn't take Tirion's update lock in $INSTALL_DIR · $hold_kept · run this command again"
  fi
  case "$hold_tool" in
    lockf) set -- /usr/bin/lockf -k -s -w -t 0 "$UPDATE_LOCK_FILE" ;;
    util-linux-flock) set -- flock -n -E 75 "$UPDATE_LOCK_FILE" ;;
    *) set -- flock -n "$UPDATE_LOCK_FILE" ;;
  esac
  # The tool's program, which a lock it could not take is said by.
  hold_program="$1"
  # The holder's fifos open as this run opens their other ends, its input
  # first, so neither waits on the other.
  "$@" sh -c 'echo held; exec > /dev/null; while IFS= read -r line; do [ "$line" != release ] || exit 0; done' \
    < "$UPDATE_LOCK_WORK/input" > "$UPDATE_LOCK_WORK/said" 2> "$UPDATE_LOCK_WORK/refused" &
  UPDATE_LOCK_HOLDER_PID=$!
  exec 9> "$UPDATE_LOCK_WORK/input"
  hold_said=""
  IFS= read -r hold_said < "$UPDATE_LOCK_WORK/said" || true
  if [ "$hold_said" = held ]; then
    UPDATE_LOCK_HELD=1
    return 0
  fi
  exec 9>&-
  hold_status=0
  wait "$UPDATE_LOCK_HOLDER_PID" || hold_status=$?
  hold_refused="$(sed -n '/[^[:space:]]/{p;q;}' "$UPDATE_LOCK_WORK/refused" 2>/dev/null)"
  forget_update_lock_work
  case "$hold_tool:$hold_status" in
    lockf:75|util-linux-flock:75) hold_busy=1 ;;
    flock:1) if [ -n "$hold_refused" ]; then hold_busy=0; else hold_busy=1; fi ;;
    *) hold_busy=0 ;;
  esac
  if [ "$hold_busy" -eq 1 ]; then
    FAILURE_KIND=busy
    err "Can't $hold_verb Tirion while another Tirion update or installer is running · $hold_kept · run this command again once it ends"
  fi
  FAILURE_DETAIL="${hold_refused:-$hold_program exited with status $hold_status}"
  [ -w "$UPDATE_FOLDER" ] \
    || err "Can't $hold_verb Tirion while $UPDATE_FOLDER isn't writable · $hold_kept · make it writable, then run this command again"
  err "Couldn't take Tirion's update lock in $INSTALL_DIR · $hold_kept · run this command again"
}

# Stops this run before its next change where the holder of the update lock
# ended early, as when someone ended its process: the lock went with it. $1
# says what is safe. The person's stop, once recorded (record_removal_stop),
# comes first: it reaches this look too and can cut it short, so a look that
# fails then is left to the stop the run says next, before its next change
# (stop_before_the_next_removal).
keep_update_lock() {
  update_lock_safe="$1"
  [ "$UPDATE_LOCK_HELD" -eq 1 ] || return 0
  # A write to the holder's input fails once nothing reads it. lockf, which
  # holds the lock itself, has ended once its process is gone or ended and
  # not yet reaped.
  if ( trap '' PIPE; printf '\n' >&9 ) 2>/dev/null; then
    [ "$UPDATE_LOCK_TOOL" = lockf ] || return 0
    case "$(ps -o stat= -p "$UPDATE_LOCK_HOLDER_PID" 2>/dev/null | tr -d ' ')" in
      ''|Z*) ;;
      *) return 0 ;;
    esac
  fi
  [ "${removal_stopped:-0}" -eq 0 ] || return 0
  UPDATE_LOCK_HELD=0
  exec 9>&-
  forget_update_lock_work
  FAILURE_DETAIL="the process that held it ended"
  err "Couldn't keep Tirion's update lock in $INSTALL_DIR · $update_lock_safe · run this command again"
}

# Lets the update lock go once the run made its last change: its holder
# is told to, its input ends, and the run waits for the holder, which ends
# on that line whatever else holds its input.
release_update_lock() {
  if [ "$UPDATE_LOCK_HELD" -eq 1 ]; then
    UPDATE_LOCK_HELD=0
    ( trap '' PIPE; printf 'release\n' >&9 ) 2>/dev/null || true
    exec 9>&-
    wait "$UPDATE_LOCK_HOLDER_PID" 2>/dev/null || true
  fi
  forget_update_lock_work
}

# Whether the install folder holds a tirion, which an install, an update or an
# uninstall changes and the update lock guards; a first install has none.
# Whatever is at the name counts, a link included: only an empty name takes
# a first install.
install_folder_holds_tirion() {
  [ -e "$INSTALL_DIR/tirion" ] || [ -L "$INSTALL_DIR/tirion" ]
}

# Whether the install folder holds anything of Tirion's an uninstall removes,
# and holds the update lock to remove: the command line, or what a first
# install cut short can leave without one, this installer's record, the
# folder of Tirion's internal files and the update folder.
install_folder_holds_anything_of_tirion() {
  install_folder_holds_tirion && return 0
  for tirion_remnant in "$DOGFOOD_INSTALL_RECORD" "$INSTALL_DIR/.tirion-internal" "$UPDATE_FOLDER"; do
    [ ! -e "$tirion_remnant" ] && [ ! -L "$tirion_remnant" ] || return 0
  done
  return 1
}

# Where the tirion in place does not answer --version, $1 what it said. The
# tirion the ownership record names by its SHA-256 is the one an install put
# there, so the run installs Tirion again over it, with or without --repair,
# as the advice for a Tirion that doesn't start says: previous_version reads
# INSTALLED_VERSION_UNREAD, which no release line matches, and the staged
# build's update replaces it, its own start check holding the new one to
# starting. Any other file stops the run before anything is downloaded: a
# first install goes only where the name is empty, and the uninstall leaves
# a file no record names alone, as another program's, so the person moves it
# away.
replace_recorded_tirion_or_refuse() {
  refused_tirion="$INSTALL_DIR/tirion"
  refused_recorded=""
  refused_actual=""
  if [ -f "$DOGFOOD_INSTALL_RECORD" ] && [ ! -L "$DOGFOOD_INSTALL_RECORD" ] \
      && [ "$(sed -n '1p' "$DOGFOOD_INSTALL_RECORD")" = "$DOGFOOD_MANAGED_HEADER" ]; then
    refused_recorded="$(sed -n 's/^tirion=//p' "$DOGFOOD_INSTALL_RECORD" | head -n 1)"
  fi
  if [ -n "$refused_recorded" ] && [ -f "$refused_tirion" ] && [ ! -L "$refused_tirion" ]; then
    select_sha256_tool
    if [ "$SHA256_TOOL" = shasum ]; then
      refused_actual="$(shasum -a 256 "$refused_tirion" 2>/dev/null | awk '{ print $1 }')" || refused_actual=""
    else
      refused_actual="$(sha256sum "$refused_tirion" 2>/dev/null | awk '{ print $1 }')" || refused_actual=""
    fi
  fi
  if [ -n "$refused_actual" ] && [ "$refused_actual" = "$refused_recorded" ]; then
    previous_version="$INSTALLED_VERSION_UNREAD"
    return 0
  fi
  FAILURE_DETAIL="$1"
  err "Can't install Tirion over $refused_tirion, which doesn't run · nothing changed · move it out of $INSTALL_DIR, then run this command again"
}

# The person's answer, one line from the terminal, in install_choice.
read_install_choice() {
  install_choice=""
  IFS= read -r install_choice < /dev/tty || true
}

write_install_prompt() {
  for install_prompt_line in "$@"; do
    printf '%s\n' "$(terminal_text "$install_prompt_line")"
  done > /dev/tty
}

record_dogfood_signal() {
  recorded_signal_status="$1"
  if [ "${service_operation_active:-0}" -eq 1 ] || [ "${dogfood_cleanup_running:-0}" -eq 1 ]; then
    [ "${dogfood_pending_signal:-0}" -ne 0 ] || dogfood_pending_signal="$recorded_signal_status"
  else
    exit "$recorded_signal_status"
  fi
}

setup_dogfood_signal_traps() {
  service_operation_active=0
  dogfood_pending_signal=0
  dogfood_cleanup_running=0
  set_dogfood_signal_traps
}

set_dogfood_signal_traps() {
  trap 'record_dogfood_signal 129' HUP
  trap 'record_dogfood_signal 130' INT
  trap 'record_dogfood_signal 131' QUIT
  trap 'record_dogfood_signal 143' TERM
}

# The release's root installer, which the stage carries for the update to
# set up new shells and record the update channel with.
fetch_root_installer() {
    fetch_release_root_installer
    return 0
}

choose_user_data_removal() {
  REMOVE_USER_DATA=0
  case "$USER_DATA_CHOICE" in
    remove) REMOVE_USER_DATA=1 ;;
    keep) ;;
    prompt)
      if [ -z "$TIRION_USER_DATA_DIR" ] || [ ! -e "$TIRION_USER_DATA_DIR" ]; then
        return
      fi
      if ! has_controlling_terminal; then
        info "No interactive terminal; keeping Tirion user data at $TIRION_USER_DATA_DIR"
        return
      fi
      printf '%s\n' \
        "Tirion user data includes credentials, settings, Sessions, memory, and telemetry." \
        "Permanently remove all Tirion user data at $TIRION_USER_DATA_DIR? [y/N]" \
        > /dev/tty
      user_data_answer=""
      IFS= read -r user_data_answer < /dev/tty || true
      case "$user_data_answer" in
        y|Y|yes|YES|Yes) REMOVE_USER_DATA=1 ;;
        *) info "Keeping Tirion user data at $TIRION_USER_DATA_DIR" ;;
      esac
      ;;
    *) err "Couldn't tell whether to remove your Tirion data · nothing was removed · run this command again with --keep-user-data" ;;
  esac
}

# The way on for an uninstall that cannot remove the data it was asked to:
# the same command keeping the data, which removes the rest of Tirion.
keep_user_data_step() {
  if [ "$USER_DATA_CHOICE" = remove ]; then
    printf 'run this command again with --keep-user-data in place of --remove-user-data'
  else
    printf 'run this command again with --keep-user-data'
  fi
}

validate_user_data_removal() {
  [ -n "$TIRION_USER_DATA_DIR" ] || return 0
  validate_absolute_path "TIRION_HOME" "$TIRION_USER_DATA_DIR"
  [ -e "$TIRION_USER_DATA_DIR" ] || return 0
  [ ! -L "$TIRION_USER_DATA_DIR" ] \
    || err "Can't remove your Tirion data at $TIRION_USER_DATA_DIR while it's reached through a link · nothing was removed · $(keep_user_data_step)"
  [ -d "$TIRION_USER_DATA_DIR" ] \
    || err "Can't remove your Tirion data at $TIRION_USER_DATA_DIR while it isn't a folder · nothing was removed · $(keep_user_data_step)"

  if ! canonical_user_data="$(cd "$TIRION_USER_DATA_DIR" 2>&1 && pwd -P)"; then
    FAILURE_DETAIL="$canonical_user_data"
    err "Couldn't open your Tirion data at $TIRION_USER_DATA_DIR · nothing was removed · $(keep_user_data_step)"
  fi
  if ! canonical_home="$(cd "$HOME" 2>&1 && pwd -P)"; then
    FAILURE_DETAIL="$canonical_home"
    err "Couldn't check that your Tirion data at $TIRION_USER_DATA_DIR doesn't hold your home folder · nothing was removed · $(keep_user_data_step)"
  fi
  case "$canonical_home/" in
    "$canonical_user_data/"*)
      err "Can't remove your Tirion data at $canonical_user_data while it's your home folder or holds it · nothing was removed · $(keep_user_data_step)"
      ;;
    *) ;;
  esac
  [ "$canonical_user_data" != / ] \
    || err "Can't remove your Tirion data at / while it's a root folder · nothing was removed · $(keep_user_data_step)"
  # The update lock's file is in the installation's update folder, which the
  # uninstall removes as its last change, after the data: a home that holds
  # the installation would take that folder with it first, and another run
  # could then lock a new file there while this one still holds the old one.
  # With Tirion removed, the data keeps no installation in it.
  if install_folder_holds_anything_of_tirion; then
    if ! canonical_install="$(cd "$INSTALL_DIR" 2>&1 && pwd -P)"; then
      FAILURE_DETAIL="$canonical_install"
      err "Couldn't check that your Tirion data at $canonical_user_data doesn't hold Tirion's installation · nothing was removed · $(keep_user_data_step)"
    fi
    case "$canonical_install/" in
      "$canonical_user_data/"*)
        err "Can't remove your Tirion data at $canonical_user_data while Tirion is installed in it, at $canonical_install · nothing was removed · $(keep_user_data_step)"
        ;;
      *) ;;
    esac
  fi
  # The purge stages TIRION_HOME beside itself and runs only after the
  # executables are gone, so a parent it cannot write stops the uninstall
  # here, before anything is removed.
  user_data_parent="$(dirname "$canonical_user_data")"
  [ -w "$user_data_parent" ] \
    || err "Can't remove your Tirion data at $canonical_user_data while $user_data_parent isn't writable · nothing was removed · $(keep_user_data_step)"
  TIRION_USER_DATA_DIR="$canonical_user_data"
  refuse_unrecorded_user_data_stage "$TIRION_USER_DATA_DIR" "$UNINSTALL_NOTHING_REMOVED"
}

# Whether the process $1, which ps names $2, runs the telemetry sender's
# entrypoint as its first argument, as Tirion itself tells its sender
# (update_roster/helpers.rs, Helper::of_invocation): on Linux by its
# arguments with their bounds kept, which /proc shows of every process, an
# argument's own newlines kept apart from them (proc_arguments); on macOS
# by the whole line ps shows, of a process with no controlling terminal
# (installation_role_as_started).
runs_the_telemetry_sender() {
  if [ -r "/proc/$1/cmdline" ]; then
    [ "$(proc_arguments "$1" | sed -n 2p)" = __tirion_telemetry_sender ]
  else
    [ "$(installation_role_as_started "$1" "$2" "$(ps -o args= -p "$1" 2>/dev/null)")" = sender ]
  fi
}

# The user id the process $1 runs as, from /proc on Linux and from ps
# elsewhere; nothing where the system does not say.
process_owner_uid() {
  if [ -r "/proc/$1/status" ]; then
    awk '/^Uid:/ { print $3; exit }' "/proc/$1/status" 2>/dev/null || true
  else
    ps -o uid= -p "$1" 2>/dev/null | tr -d ' '
  fi
}

# The user id that owns the file or folder at $1, a link's target where it is
# one; nothing where that can't be read, as for a folder already gone.
path_owner_uid() {
  ls -ldnL -- "$1" 2>/dev/null | awk 'NR == 1 { print $3 }'
}

# The user whose processes count for what an uninstall removes at $1: the one
# who owns it, whose Tirion is the one that can use it, whoever runs the
# uninstall, as root does under sudo while the home and the installation are
# the person's; this run's user where no owner can be read.
removal_owner_uid() {
  removal_owner="$(path_owner_uid "$1")"
  [ -n "$removal_owner" ] || removal_owner="$(id -u 2>/dev/null)"
  printf '%s' "$removal_owner"
}

# Refuses while a Tirion process of the home's owner runs, naming each as
# `<name> (pid <id>)`, as an install over an older Tirion does. `ps` names the
# recorded app's processes as Tirion processes too, and this installation's
# background services, their watchdogs and the processes that prepare its
# Help knowledge; those whose id is among `$1` are the uninstall's to end,
# once every check passed (stop_installation_service, end_help_preparations),
# so they are left out. Linux keeps fifteen characters of a command's name,
# and macOS names a command by its whole path. A telemetry sender, of any
# installation or home, is left out too: one of this home reads that its
# store is gone at its next look and ends, writing nothing where the home
# was. Another
# user's process holds nothing of the home: Tirion refuses every launch on a
# home another user owns (storage_layout.rs, AscHome::refusal), root's under
# sudo among them, so the processes that count are those of the home's owner
# (removal_owner_uid), whoever runs this.
assert_no_running_tirion_processes() {
  require ps
  process_list="$(ps -A -o pid= -o comm= 2>/dev/null)" || {
    FAILURE_DETAIL="$PS_LIST_FAILED_DETAIL"
    err "Couldn't check what of Tirion runs before removing your Tirion data · nothing was removed · $(keep_user_data_step)"
  }
  process_user="$(removal_owner_uid "$TIRION_USER_DATA_DIR")"
  tirion_running=""
  while read -r process_pid process_command; do
    case "$process_pid" in
      ''|*[!0-9]*) continue ;;
      *) ;;
    esac
    process_name="${process_command##*/}"
    process_name="${process_name%%[[:space:]]*}"
    case "$process_name" in
      tirion|tirion-*) ;;
      *) continue ;;
    esac
    case " $1 " in
      *" $process_pid "*) continue ;;
      *) ;;
    esac
    # One that has ended, which its parent has yet to reap, holds nothing
    # of the home, and no person can close it.
    ! process_has_ended "$process_pid" || continue
    # One the system says is another user's than the home's owner is left
    # out; one it says nothing of counts while it runs.
    process_uid="$(process_owner_uid "$process_pid")"
    if [ -z "$process_uid" ]; then
      ps -p "$process_pid" -o pid= >/dev/null 2>&1 || continue
    elif [ "$process_uid" != "$process_user" ]; then
      continue
    fi
    # A telemetry sender, of this home or another, is no reason to keep the
    # data: one of this home ends once its store is gone.
    ! runs_the_telemetry_sender "$process_pid" "$process_command" || continue
    tirion_running="${tirion_running:+$tirion_running, }$process_name (pid $process_pid)"
  done <<EOF
$process_list
EOF
  [ -n "$tirion_running" ] || return 0
  err "Can't remove your Tirion data while Tirion runs: $tirion_running · nothing was removed · quit Tirion Desktop, close Tirion's terminals and run \"tirion service stop\", then run this command again"
}

# Whether the process $1, which a look found, has ended, and its parent has
# yet to reap it: it runs nothing and holds no file, and no person can close
# it, so no look counts it. On Linux /proc keeps it with the state Z or X, its
# executable unnamed. On macOS ps describes it as `<defunct>` from the moment
# it begins to exit, and gives a state that begins with Z once it has; $2,
# where given, is what ps said of it a moment before, which already says so
# of one its parent has reaped since. An answer of ps that fails or is empty
# tells nothing, so a process ps cannot describe counts while it is there.
process_has_ended() {
  if [ -r "/proc/$1/status" ]; then
    case "$(awk '/^State:/ { print $2; exit }' "/proc/$1/status" 2>/dev/null)" in
      Z|X) return 0 ;;
      *) return 1 ;;
    esac
  fi
  [ "${2-}" != '<defunct>' ] || return 0
  case "$(ps -o stat= -p "$1" 2>/dev/null | tr -d ' ')" in
    Z*) return 0 ;;
    *) ;;
  esac
  [ "$(ps -o args= -p "$1" 2>/dev/null)" = '<defunct>' ]
}

# When the process $1 started, as the system gives it, which tells it from
# any later process the same id is given to: on Linux the start /proc keeps
# of every process, in clock ticks since the machine started (the 22nd field
# of its stat, counted after its name, which may hold spaces and
# parentheses), and on macOS the start ps names. Nothing once it is gone.
process_start() {
  if [ -r "/proc/$1/stat" ]; then
    awk '{ sub(/.*\) /, ""); print $20; exit }' "/proc/$1/stat" 2>/dev/null || true
  else
    ps -o lstart= -p "$1" 2>/dev/null || true
  fi
}

# The arguments of the process $1 as /proc keeps them, one a line, each
# newline an argument holds shown as the byte 001, so that no argument
# reads as several: a prompt of several lines is one argument.
proc_arguments() {
  tr '\n\000' '\001\n' 2>/dev/null < "/proc/$1/cmdline"
}

# What a process of the installation is, by its arguments, $2 and $3 its
# first and second ones with their bounds kept: `service`, `watchdog`, its
# telemetry `sender` (the sender's entrypoint as its first argument, whole,
# as Tirion tells its sender), the `help` that prepares its Help knowledge
# once an update staged it (that preparation's entrypoint as its first
# argument, whole, as Tirion tells its own helpers), or a `process` of any
# other kind, such as a terminal, whose arguments may hold those words
# anywhere.
installation_process_role() {
  if [ "$2" = __tirion_telemetry_sender ]; then
    printf sender
  elif [ "$2" = __tirion_help_index ]; then
    printf help
  elif [ "$2" = service ] && [ "$3" = run ]; then
    printf service
  elif [ "$2" = service ] && [ "$3" = watch ]; then
    printf watchdog
  else
    printf process
  fi
}

# Whether the started path $1 of a process names this installation's
# tirion: an absolute path whose folder, its links resolved, is the
# installation's.
started_as_installation() {
  case "$1" in
    "$installation_tirion"|"$installation_resolved") return 0 ;;
    /*/tirion) [ "$(cd "${1%/tirion}" 2>/dev/null && pwd -P)/tirion" = "$installation_resolved" ] ;;
    *) return 1 ;;
  esac
}

# The processes that run this installation's tirion, one
# `<pid> <role> <arguments>` a line (installation_process_role), by the
# file each runs, however it was started: on Linux the executable /proc
# names, resolved, and named deleted once an update replaced it; on macOS
# the path ps names where the process was started by one, as the background
# service and its watchdog are, resolved where it names a folder, and
# otherwise the program file lsof names, as for a terminal that found
# tirion on the PATH, which ps names by that word alone. Where the system
# names no file, as for every Tirion process on Linux, which denies its
# inspection (PR_SET_DUMPABLE 0), the path it was started by places it,
# where it is a full one. A process named tirion that nothing places is
# listed as `unplaced` where its user is the installation's owner
# (removal_owner_uid), as under sudo, or the user this run runs as, as in a
# shared folder another user owns: either may be running this
# installation's tirion, so it is never taken as absent while the folder is
# there, and on Linux while it holds a tirion such a process could have been
# started from. With $1, it lists the process whose id that is alone. Fails
# where ps cannot list what runs.
installation_processes() {
  installation_only="${1:-}"
  installation_tirion="$INSTALL_DIR/tirion"
  installation_resolved="$installation_tirion"
  if installation_folder="$(cd "$INSTALL_DIR" 2>/dev/null && pwd -P)"; then
    installation_resolved="$installation_folder/tirion"
  fi
  installation_user="$(removal_owner_uid "$INSTALL_DIR")"
  installation_runner="$(id -u 2>/dev/null)"
  installation_has_program=0
  ! install_folder_holds_tirion || installation_has_program=1
  if [ "$(uname -s 2>/dev/null)" != Darwin ]; then
    for installation_proc in /proc/[0-9]*; do
      [ -z "$installation_only" ] || [ "$installation_proc" = "/proc/$installation_only" ] || continue
      installation_argv="$(proc_arguments "${installation_proc#/proc/}")" || continue
      [ -n "$installation_argv" ] || continue
      installation_arg0="$(printf '%s\n' "$installation_argv" | sed -n 1p)"
      installation_role="$(installation_process_role "$installation_arg0" \
        "$(printf '%s\n' "$installation_argv" | sed -n 2p)" "$(printf '%s\n' "$installation_argv" | sed -n 3p)")"
      if installation_exe="$(readlink "$installation_proc/exe" 2>/dev/null)"; then
        case "$installation_exe" in
          "$installation_tirion"|"$installation_tirion (deleted)"|"$installation_resolved"|"$installation_resolved (deleted)") ;;
          *) continue ;;
        esac
      else
        # A process that denies its inspection: the owner's or this run's
        # user's, named tirion, placed by the full path it was started by,
        # unplaced otherwise.
        installation_proc_user="$(awk '/^Uid:/ { print $3; exit }' "$installation_proc/status" 2>/dev/null)" \
          || installation_proc_user=""
        case "$installation_proc_user" in
          '') continue ;;
          "$installation_user"|"$installation_runner") ;;
          *) continue ;;
        esac
        case "$(sed -n 's/^Name:[[:space:]]*//p' "$installation_proc/status" 2>/dev/null):${installation_arg0##*/}" in
          tirion:*|*:tirion) ;;
          *) continue ;;
        esac
        case "$installation_arg0" in
          /*) started_as_installation "$installation_arg0" || continue ;;
          *)
            # An installation whose folder is gone, or holds no tirion, as
            # once an uninstall finished or a person removed it, has no
            # program a process could be started from by its name, so such a
            # process is another installation's, as on macOS. One that still
            # runs the program the folder held is placed all the same, by its
            # executable /proc names as deleted or by the full path it was
            # started by; one started by its name that hides its executable
            # can't be told from another installation's.
            [ -n "$installation_folder" ] && [ "$installation_has_program" -eq 1 ] || continue
            installation_role=unplaced
            ;;
        esac
      fi
      printf '%s %s %s\n' "${installation_proc#/proc/}" "$installation_role" "$(printf '%s' "$installation_argv" | tr '\n\001' '  ')"
    done
    return 0
  fi
  installation_listing="$(ps -axo pid=,uid=,comm= 2>/dev/null)" || return 1
  installation_unplaced=""
  while read -r installation_pid installation_uid installation_program; do
    case "$installation_pid" in
      ''|*[!0-9]*) continue ;;
      *) ;;
    esac
    [ -z "$installation_only" ] || [ "$installation_pid" = "$installation_only" ] || continue
    if ! started_as_installation "$installation_program"; then
      case "$installation_program" in
        /*) continue ;;
        tirion|*/tirion)
          [ "$installation_uid" = "$installation_user" ] || [ "$installation_uid" = "$installation_runner" ] \
            || continue
          installation_unplaced="${installation_unplaced:+$installation_unplaced,}$installation_pid"
          continue
          ;;
        *) continue ;;
      esac
    fi
    # One that ended since the listing is gone, as one that has ended and
    # waits to be reaped is (process_has_ended); one ps cannot describe
    # while it runs is counted, as a process of the installation.
    if ! installation_arguments="$(ps -o args= -p "$installation_pid" 2>/dev/null)" \
        || [ -z "$installation_arguments" ]; then
      kill -0 "$installation_pid" 2>/dev/null || continue
      installation_arguments="$installation_program"
    fi
    ! process_has_ended "$installation_pid" "$installation_arguments" || continue
    installation_role="$(installation_role_as_started "$installation_pid" "$installation_program" "$installation_arguments")"
    printf '%s %s %s\n' "$installation_pid" "$installation_role" "$installation_arguments"
  done <<EOF
$installation_listing
EOF
  [ -n "$installation_unplaced" ] || return 0
  # An installation whose folder is gone, as once an uninstall finished or
  # a person removed it, has no program a process could run, so a process
  # named tirion is another installation's.
  installation_real_folder="$(cd "$INSTALL_DIR" 2>/dev/null && env pwd -P)" || return 0
  installation_real="$installation_real_folder/tirion"
  # lsof, part of macOS, names the files a process runs as its program
  # (`txt`), the program itself among them, resolved: of this run's user's
  # processes, and of every user's for root, as under sudo. One it names no
  # program for, and which still runs, is unplaced.
  installation_lsof="$(command -v lsof 2>/dev/null)" || installation_lsof=/usr/sbin/lsof
  installation_named="$(
    { "$installation_lsof" -a -p "$installation_unplaced" -d txt -Fn 2>/dev/null || true; } \
      | TIRION_INSTALLATION_PROGRAM="$installation_real" awk '
          /^p[0-9]+$/ { pid = substr($0, 2); next }
          /^n/ && pid != "" {
            print pid, (substr($0, 2) == ENVIRON["TIRION_INSTALLATION_PROGRAM"] ? "ours" : "other")
            pid = ""
          }
        '
  )"
  for installation_pid in $(printf '%s' "$installation_unplaced" | tr ',' ' '); do
    installation_place="$(printf '%s\n' "$installation_named" | awk -v pid="$installation_pid" '$1 == pid { print $2; exit }')"
    [ "$installation_place" != other ] || continue
    # A process is absent only once it is gone, or has ended and waits to
    # be reaped (process_has_ended). One that still runs but that ps does
    # not describe any more may be this installation's, named by its id
    # alone.
    if ! installation_arguments="$(ps -o args= -p "$installation_pid" 2>/dev/null)" \
        || [ -z "$installation_arguments" ]; then
      kill -0 "$installation_pid" 2>/dev/null || continue
      printf '%s unplaced\n' "$installation_pid"
      continue
    fi
    ! process_has_ended "$installation_pid" "$installation_arguments" || continue
    if [ "$installation_place" = ours ]; then
      installation_role="$(installation_role_as_started "$installation_pid" "${installation_arguments%% *}" \
        "$installation_arguments")"
    else
      installation_role=unplaced
    fi
    printf '%s %s %s\n' "$installation_pid" "$installation_role" "$installation_arguments"
  done
}

# installation_process_role for the process $1, whose arguments ps shows as
# one line, $3, their bounds lost: the program as it was started, $2, which
# they begin with, and the role's words straight after it. A sender and a
# watchdog are each told by the whole line Tirion starts them with, to its
# end: the sender's entrypoint, the store, an absolute path ending in
# telemetry/telemetry.db, and the generation (sender_line_rest); `service
# watch` with the id and the start of the service it watches
# (watchdog_line_rest). A line that only starts as one, as a terminal's, is
# a process, and so is a process with a controlling terminal, whatever its
# line says (process_has_no_terminal): what ps cannot tell from either is a
# run with no terminal whose one prompt is a sender's or a watchdog's whole
# line, a sender's store's path included. The preparation of the Help
# knowledge is told by its whole line too, its entrypoint and nothing after
# it, whatever its terminal: a line with no prompt in it is a run of that
# entrypoint as its one argument, which is that preparation.
installation_role_as_started() {
  case "$3" in
    "$2 __tirion_help_index") printf help ;;
    "$2 __tirion_telemetry_sender "*)
      if sender_line_rest "${3#"$2 __tirion_telemetry_sender "}" && process_has_no_terminal "$1"; then
        printf sender
      else
        printf process
      fi
      ;;
    "$2 service run"|"$2 service run "*) printf service ;;
    "$2 service watch --pid "*)
      if watchdog_line_rest "${3#"$2 service watch --pid "}" && process_has_no_terminal "$1"; then
        printf watchdog
      else
        printf process
      fi
      ;;
    *) printf process ;;
  esac
}

# Whether ps says the process $1 has no controlling terminal, `??` on
# macOS. A telemetry sender and a background service's watchdog each open a
# session of their own as their first step, given no terminal
# (detached_start.rs, finish), while a terminal a person sits at has one: on
# macOS, where ps shows no bounds of a process's arguments, a process with a
# terminal is never a sender or a watchdog, whatever its line says. In the
# moment before its first step a sender may still show the terminal it was
# started from, and is then counted as a process of the installation, which
# stops an uninstall for that moment.
process_has_no_terminal() {
  [ "$(ps -o tty= -p "$1" 2>/dev/null | tr -d ' ')" = '??' ]
}

# Whether $1, what ps shows of a line after the telemetry sender's
# entrypoint, is the rest of the line Tirion starts its sender with
# (telemetry_sender.rs, launch): the store, an absolute path ending in
# telemetry/telemetry.db, which may hold spaces, then the generation, 1 to
# 128 letters, digits, dashes and underscores, and nothing after it.
sender_line_rest() {
  sender_store="${1% *}"
  sender_generation="${1##* }"
  [ "$sender_store" != "$1" ] || return 1
  case "$sender_store" in
    /*/telemetry/telemetry.db) ;;
    *) return 1 ;;
  esac
  case "$sender_generation" in
    ''|*[!A-Za-z0-9_-]*) return 1 ;;
    *) ;;
  esac
  [ "${#sender_generation}" -le 128 ]
}

# Whether $1, what ps shows of a line after a watchdog's `service watch
# --pid`, is the rest of the line the background service starts its
# watchdog with: the
# id of the service it watches, `--born-at` and when that service started,
# digits each, and nothing after it.
watchdog_line_rest() {
  watched_pid="${1%% *}"
  watched_born="${1#"$watched_pid --born-at "}"
  [ "$watched_born" != "$1" ] || return 1
  case "$watched_pid" in
    ''|*[!0-9]*) return 1 ;;
    *) ;;
  esac
  case "$watched_born" in
    ''|*[!0-9]*) return 1 ;;
    *) ;;
  esac
}

# The ids of this installation's background services, their watchdogs, its
# telemetry senders and the processes that prepare its Help knowledge, by
# their role, on one line: the processes an uninstall ends itself, once it
# showed the service is the one of the home it removes Tirion for
# (check_running_installation), or before it removes the Help
# (end_help_preparations), and those that end by themselves once it did.
installation_service_pids() {
  installation_processes 2>/dev/null | while read -r service_pid service_role service_arguments; do
    case "$service_role" in
      service|watchdog|sender|help) printf '%s ' "$service_pid" ;;
      *) ;;
    esac
  done
}

# Names, as `tirion (pid <id>)`, each process of the listing $1 of
# installation_processes, of the role $3 (`placed` by default, any but
# `unplaced`), that the uninstall cannot end itself: all but the background
# service whose id is $2, the watchdogs, each of which ends with the service
# it watches, the telemetry senders, and the processes that prepare the Help
# knowledge, which the uninstall ends before it removes the Help
# (end_help_preparations). A Tirion process leaves its sender to send what
# it recorded, which no person starts or sees, and which ends by itself
# once this installation's tirion is gone, as it is once the uninstall
# removed it: a running program's file goes from under it on macOS and
# Linux, and the sender then reads its build as replaced. With `unplaced`,
# it names those it could not place, with the word they were started by.
installation_processes_named() {
  named_listing="$1"
  named_service_pid="$2"
  named_kind="${3:-placed}"
  printf '%s\n' "$named_listing" | while read -r named_pid named_role named_arguments; do
    [ -n "$named_pid" ] && [ "$named_pid" != "$named_service_pid" ] || continue
    case "$named_kind:$named_role" in
      placed:watchdog|placed:sender|placed:help|placed:unplaced) continue ;;
      placed:*) printf 'tirion (pid %s)\n' "$named_pid" ;;
      unplaced:unplaced)
        if [ -n "$named_arguments" ]; then
          printf 'tirion (pid %s, started as `%s`)\n' "$named_pid" "${named_arguments%% *}"
        else
          printf 'tirion (pid %s)\n' "$named_pid"
        fi
        ;;
      *) ;;
    esac
  done | awk 'NR > 1 { printf ", " } { printf "%s", $0 }'
}

# Refuses the uninstall, before anything changes, while processes of this
# installation run, $1 naming them, or processes of this user named tirion
# that the run could not place, $2 naming them: those may run this
# installation's tirion, which would go from under them, and whichever they
# run, closing them lets the uninstall go on.
refuse_running_installation() {
  running_named_processes="$1"
  running_unplaced_processes="${2:-}"
  if [ -z "$running_unplaced_processes" ]; then
    err "Can't uninstall Tirion while it runs: $running_named_processes · nothing was removed · close them, then run this command again"
  elif [ -z "$running_named_processes" ]; then
    err "Can't uninstall Tirion while these may be running it: $running_unplaced_processes · nothing was removed · close them, then run this command again"
  fi
  err "Can't uninstall Tirion while these run it or may be running it: $running_named_processes, $running_unplaced_processes · nothing was removed · close them, then run this command again"
}

# Refuses the uninstall, before anything changes, from a Flatpak sandbox,
# which Flatpak marks with /.flatpak-info: the processes of Tirion running
# outside it do not show there, and would go from under it unseen. Another
# sandbox that hides them is not noticed, as Tirion's own census notices none.
refuse_hidden_session() {
  [ ! -e /.flatpak-info ] \
    || err "Can't uninstall Tirion while this terminal runs in a sandbox that hides Tirion's other processes · $UNINSTALL_NOTHING_REMOVED · run this command again from a terminal outside the sandbox"
}

# Asks this installation's tirion, $1, for the document of `$@ --json`, as a
# person's command would: its input closed, so it asks nothing, without the
# update lock's input, which a process it leaves, as its telemetry sender,
# would keep open (hold_update_lock), and in the person's own environment,
# less what names this run alone. TIRION_ANSWER
# holds the document it printed; where it fails, TIRION_CAUSE holds what its
# error says, or its last line, TIRION_STEP the one way on it names,
# TIRION_CODE the error's code, TIRION_KIND its kind, and TIRION_WAITS `true`
# where it says it waits for something else to end.
ask_installed_tirion() {
  asked_tirion="$1"
  TIRION_ANSWER=""
  TIRION_CAUSE=""
  TIRION_STEP=""
  TIRION_CODE=""
  TIRION_KIND=""
  TIRION_WAITS=""
  if ! ask_said="$(mktemp 2>/dev/null || mktemp -t "$TEMPORARY_NAME-ask" 2>&1)"; then
    TIRION_CAUSE="$ask_said"
    return 1
  fi
  ask_status=0
  TIRION_ANSWER="$(
    forget_dogfood_run_environment
    exec "$@" --json < /dev/null 2> "$ask_said" 9>&-
  )" || ask_status=$?
  if [ "$ask_status" -ne 0 ]; then
    TIRION_CAUSE="$(json_document_value "$ask_said" /error/message)"
    TIRION_STEP="$(json_document_value "$ask_said" /error/next)"
    TIRION_CODE="$(json_document_value "$ask_said" /error/code)"
    TIRION_KIND="$(json_document_value "$ask_said" /error/kind)"
    TIRION_WAITS="$(json_flatten "$ask_said" '^/error/waits$' 2> /dev/null | json_flat_value /dev/stdin /error/waits b)"
    [ -n "$TIRION_CAUSE" ] || TIRION_CAUSE="$(sed -n '/[^[:space:]]/p' "$ask_said" | tail -n 1)"
    TIRION_CAUSE="${TIRION_CAUSE:-$asked_tirion exited with status $ask_status}"
  fi
  rm -f "$ask_said"
  return "$ask_status"
}

# The value at the path $1 of the document TIRION_ANSWER holds, of one of the
# kinds $2 (json_flat_value), a string or a number by default.
tirion_answer_value() {
  answer_path="$1"
  answer_kinds="${2:-sn}"
  printf '%s\n' "$TIRION_ANSWER" | json_flatten /dev/stdin "^$answer_path\$" 2> /dev/null \
    | json_flat_value /dev/stdin "$answer_path" "$answer_kinds"
}

# What of the service status TIRION_ANSWER holds makes `tirion service stop`
# refuse that service, in the service's own names (/data/keeps_alive), on one
# line: everything that keeps it running but a client that follows its
# sessions, a terminal kept for one and a Slack bridge that can hear with
# talking to Tirion from Slack on, which a stop someone asks for ends.
# It is the stop's own rule, so a name this script does not know counts.
tirion_answer_running_work() {
  printf '%s\n' "$TIRION_ANSWER" | json_flatten /dev/stdin '^/data/keeps_alive/[0-9]+$' 2> /dev/null \
    | awk -F '\t' '$2 == "s" && $3 != "clients" && $3 != "kept_terminals" && $3 != "slack_chat" { printf "%s%s", gap, $3; gap = " " }'
}

# Refuses the uninstall while the processes $1 names run this installation's
# tirion, before anything is removed, as the PowerShell installer refuses it.

# Refuses, before anything changes, while a process of this installation
# runs that the uninstall cannot end itself (installation_processes_named): a
# terminal, a command, or a background service of a home other than the one
# this run removes Tirion for. That home's service, as `tirion service status`
# names it, is the uninstall's to stop once its process shows it runs this
# installation's tirion: listed as the installation's service once the status
# answered, with the start its id had before the status was asked, so the
# process that answered is the one listed and not a later one its id was
# given to (listed_as_service). INSTALLATION_SERVICE names that start of the
# service, by its incarnation, and INSTALLATION_SERVICE_PID and
# INSTALLATION_SERVICE_STARTED its process, for stop_installation_service;
# INSTALLATION_SERVICE_WORK names what of it its stop would refuse for, as
# that status said (tirion_answer_running_work), for refuse_working_service.
check_running_installation() {
  INSTALLATION_SERVICE=""
  INSTALLATION_SERVICE_PID=""
  INSTALLATION_SERVICE_STARTED=""
  INSTALLATION_SERVICE_WORK=""
  if ! running_listing="$(installation_processes)"; then
    FAILURE_DETAIL="$PS_LIST_FAILED_DETAIL"
    err "Couldn't check what of Tirion runs · nothing was removed · run this command again"
  fi
  [ -n "$running_listing" ] || return 0
  running_service_pid=""
  running_service_incarnation=""
  running_service_work=""
  case "$(printf '%s\n' "$running_listing" | awk '$2 == "service" { print "service"; exit }')" in
    service)
      # When each listed service started, read before its status is asked.
      running_starts="$(printf '%s\n' "$running_listing" | awk '$2 == "service" { print $1 }' \
        | while read -r running_pid; do printf '%s %s\n' "$running_pid" "$(process_start "$running_pid")"; done)"
      # A command line no longer in place has nothing to ask: its
      # processes are named.
      if install_folder_holds_tirion; then
        if ! ask_installed_tirion "$INSTALL_DIR/tirion" service status; then
          FAILURE_DETAIL="$TIRION_CAUSE"
          # An update the record leaves open holds every launch, this one
          # too, while this run holds the update lock: the installation's
          # own recovery, run by itself, settles it.
          [ "$TIRION_CODE" != update_in_progress ] \
            || TIRION_STEP="run \"$(command_word "$INSTALL_DIR/tirion") update recover\", then run this command again"
          err "Couldn't check what of Tirion runs · nothing was removed · ${TIRION_STEP:-run this command again}"
        fi
        running_service_pid="$(tirion_answer_value /data/pid)"
        running_service_incarnation="$(tirion_answer_value /data/incarnation)"
        running_service_work="$(tirion_answer_running_work)"
      fi
      case "$running_service_pid" in
        ''|*[!0-9]*) running_service_pid="" ;;
        *)
          running_service_started="$(printf '%s\n' "$running_starts" | awk -v pid="$running_service_pid" '
              $1 == pid { sub(/^[^ ]* /, ""); print; exit }
            ')"
          if ! running_now="$(installation_processes "$running_service_pid")"; then
            FAILURE_DETAIL="$PS_LIST_FAILED_DETAIL"
            err "Couldn't check what of Tirion runs · nothing was removed · run this command again"
          fi
          if [ -n "$running_service_incarnation" ] && [ -n "$running_service_started" ] \
              && listed_as_service "$running_now" "$running_service_pid" "$running_service_started"; then
            INSTALLATION_SERVICE="$running_service_incarnation"
            INSTALLATION_SERVICE_PID="$running_service_pid"
            INSTALLATION_SERVICE_STARTED="$running_service_started"
            INSTALLATION_SERVICE_WORK="$running_service_work"
          else
            running_service_pid=""
          fi
          ;;
      esac
      # A listed service the uninstall does not stop is named only while it
      # still runs: one that ended since the first look, as a service ends
      # between two looks, is gone from a new one, and the uninstall goes on.
      # One whose id is another process of the installation's now, or whose
      # start could not be read, is listed, and named.
      if [ -z "$running_service_pid" ] && ! running_listing="$(installation_processes)"; then
        FAILURE_DETAIL="$PS_LIST_FAILED_DETAIL"
        err "Couldn't check what of Tirion runs · nothing was removed · run this command again"
      fi
      ;;
    *) ;;
  esac
  running_named="$(installation_processes_named "$running_listing" "$running_service_pid")"
  running_unplaced="$(installation_processes_named "$running_listing" "" unplaced)"
  [ -z "$running_named$running_unplaced" ] || refuse_running_installation "$running_named" "$running_unplaced"
}

# Says, once, what the uninstall waits for, $1, and how the person ends the
# wait with nothing removed.
say_installation_wait() {
  installation_wait="$1"
  if has_controlling_terminal; then
    info "$installation_wait · ctrl+c stops this run, and nothing was removed"
  else
    info "$installation_wait · ending this run removes nothing"
  fi
}

# Whether the listing $1 of installation_processes names the process $2 as
# the installation's service, and that id still has the start $3
# (process_start): the very process that start was read of, not a later one
# its id was given to.
listed_as_service() {
  printf '%s\n' "$1" | awk -v pid="$2" '$1 == pid && $2 == "service" { found = 1 } END { exit !found }' \
    && [ "$(process_start "$2")" = "$3" ]
}

# Whether a process of this installation's background service is still on
# its way out: the service the uninstall stopped, while the listing names
# its process as the service (listed_as_service), since a stop answers once
# the service removed its record, which it does before its last steps
# when it exits; or a watchdog whose
# service no longer runs, which ends by itself once it finds that service
# gone. A later process given the stopped service's id is none of these, so
# the check before anything is removed names it (assert_installation_ended).
installation_service_ending() {
  # A listing that fails ends this wait; the check before anything is
  # removed lists again and says that failure (assert_installation_ended).
  ending_listing="$(installation_processes)" || return 1
  if [ -n "${INSTALLATION_SERVICE_PID:-}" ] \
      && listed_as_service "$ending_listing" "$INSTALLATION_SERVICE_PID" "$INSTALLATION_SERVICE_STARTED"; then
    return 0
  fi
  [ -n "$(printf '%s\n' "$ending_listing" | awk '
      { running[$1] = 1; line[NR] = $0; role[NR] = $2 }
      END {
        for (n = 1; n <= NR; n++) {
          if (role[n] == "watchdog" && match(line[n], / service watch --pid [0-9]+/)) {
            watched = substr(line[n], RSTART + 21, RLENGTH - 21)
            if (!(watched in running)) { print line[n]; exit }
          }
        }
      }
    ')" ]
}

# Ends the background service check_running_installation found, then waits
# for its process to end, and for each watchdog whose service is gone to
# end, however long either takes, the wait said once
# (installation_service_ending).
end_installation_service() {
  installation_waiting=0
  if [ -n "${INSTALLATION_SERVICE:-}" ]; then
    say_installation_wait "Stopping Tirion's background service"
    installation_waiting=1
    if ! ask_installed_tirion "$INSTALL_DIR/tirion" service stop --expected-incarnation "$INSTALLATION_SERVICE"; then
      # The person's ctrl+c, a closed terminal or an end from outside reaches
      # the stop this run waits for too, which can end by it before this run
      # is told: that is this run's stop (stop_installation_service).
      case "$ask_status" in
        129|130|143) exit "$ask_status" ;;
        *) ;;
      esac
      FAILURE_DETAIL="$TIRION_CAUSE"
      err "Couldn't stop Tirion's background service · nothing was removed · ${TIRION_STEP:+$TIRION_STEP, then }run this command again"
    fi
  fi
  while installation_service_ending; do
    if [ "$installation_waiting" -eq 0 ]; then
      say_installation_wait "Waiting for Tirion's background service to end"
      installation_waiting=1
    fi
    sleep 1
  done
}

# Stops this installation's background service the product's own way while
# its command line is still in place to do it: `tirion service stop`, of the
# very start of it check_running_installation found, which interrupts no
# work, as it refuses a service whose work runs, with the step that ends
# that work. The person's ctrl+c, or an end from outside, stops the run
# there, with nothing removed. The signal reaches this run and the step it
# waits on in either order, so a step that ended by it is the run's stop
# too, before this run's own signal came, and the stop is said before the
# traps go.
stop_installation_service() {
  installation_stopped=0
  trap 'installation_stopped=129' HUP
  trap 'installation_stopped=130' INT
  trap 'installation_stopped=143' TERM
  set +e
  ( set -e; end_installation_service )
  installation_status=$?
  set -e
  case "$installation_status" in
    129|130|143) [ "$installation_stopped" -ne 0 ] || installation_stopped="$installation_status" ;;
    *) ;;
  esac
  if [ "$installation_stopped" -ne 0 ]; then
    info "Stopped · nothing was removed" || true
    exit "$installation_stopped"
  fi
  trap - HUP INT TERM
  [ "$installation_status" -eq 0 ] || exit "$installation_status"
}

# Refuses the uninstall, before Tirion Desktop is asked to quit, while the
# background service it would stop has work running, as its status said
# (check_running_installation): `tirion service stop` interrupts no work and
# refuses such a service, so nothing is stopped for an uninstall that cannot
# go on. Work that starts after that look is refused by the stop itself
# (end_installation_service), by then with the app quit where it ran.
refuse_working_service() {
  [ -n "${INSTALLATION_SERVICE_WORK:-}" ] || return 0
  working_tirion="$(command_word "$INSTALL_DIR/tirion")"
  err "Can't uninstall Tirion while its background service has work running · nothing was removed · let it finish with \"$working_tirion service stop --finish\", or stop the work with \"$working_tirion service stop --interrupt\", then run this command again"
}

# Refuses, before anything is removed, what of this installation runs once
# its service ended and Tirion Desktop quit, as what started meanwhile.
assert_installation_ended() {
  if ! ended_listing="$(installation_processes)"; then
    FAILURE_DETAIL="$PS_LIST_FAILED_DETAIL"
    err "Couldn't check what of Tirion runs · nothing was removed · run this command again"
  fi
  ended_named="$(installation_processes_named "$ended_listing" "")"
  ended_unplaced="$(installation_processes_named "$ended_listing" "" unplaced)"
  [ -z "$ended_named$ended_unplaced" ] || refuse_running_installation "$ended_named" "$ended_unplaced"
}

# What a failure of a step an install and an uninstall share says is safe:
# nothing changed before an install hands over, and an uninstall, which
# checks every file it removes before it removes any, says nothing was
# removed.
FAILURE_KEPT="nothing changed"

select_sha256_tool() {
  if [ -n "${SHA256_TOOL:-}" ]; then
    return 0
  fi
  if have shasum; then
    SHA256_TOOL="shasum"
  elif have sha256sum; then
    SHA256_TOOL="sha256sum"
  else
    err "Couldn't check Tirion's files without shasum or sha256sum · $FAILURE_KEPT · install one of them, then run this command again"
  fi
}

sha256_file() {
  sha256_path="$1"
  select_sha256_tool
  if [ "$SHA256_TOOL" = shasum ]; then
    set -- shasum -a 256 "$sha256_path"
  else
    set -- sha256sum "$sha256_path"
  fi
  # A tool that fails is asked again for what it says, which is the cause.
  sha256_status=0
  sha256_output="$("$@" 2>/dev/null)" || sha256_status=$?
  if [ "$sha256_status" -ne 0 ]; then
    FAILURE_DETAIL="$("$@" 2>&1 >/dev/null | sed -n '/[^[:space:]]/{p;q;}')"
    [ -n "$FAILURE_DETAIL" ] || FAILURE_DETAIL="$SHA256_TOOL exited with status $sha256_status"
    err "Couldn't check $sha256_path · $FAILURE_KEPT · run this command again"
  fi
  sha256_digest="${sha256_output%%[[:space:]]*}"
  if [ -z "$sha256_digest" ]; then
    FAILURE_DETAIL="$SHA256_TOOL gave no SHA-256 digest for it"
    err "Couldn't check $sha256_path · $FAILURE_KEPT · run this command again"
  fi
  printf '%s' "$sha256_digest"
}

# Whether the current tirion in place may stay: not when --repair asks for it
# again, not when no ownership record is there, as the public installer or a
# copied build leaves a tirion in this folder, and not when its SHA-256 is no
# longer the one the ownership record names. The last two say so in one
# warning, as the run installs it again, and the update that installs it
# writes the record, so the installation is this installer's from then on and
# updates itself. Something else at the record's name, as a record another
# installer wrote, stays, and so does its tirion.
installed_tirion_is_intact() {
  if [ "$REPAIR" -eq 1 ]; then
    info "Tirion $version is current; reinstalling it, as --repair asks"
    return 1
  fi
  if [ -e "$DOGFOOD_INSTALL_RECORD" ] || [ -L "$DOGFOOD_INSTALL_RECORD" ]; then
    [ -f "$DOGFOOD_INSTALL_RECORD" ] \
      && [ "$(sed -n '1p' "$DOGFOOD_INSTALL_RECORD")" = "$DOGFOOD_MANAGED_HEADER" ] \
      || return 0
    intact_recorded_digest="$(sed -n 's/^tirion=//p' "$DOGFOOD_INSTALL_RECORD" | head -n 1)"
    if [ -n "$intact_recorded_digest" ] \
        && [ "$(sha256_file "$INSTALL_DIR/tirion")" = "$intact_recorded_digest" ]; then
      return 0
    fi
  fi
  warning "Couldn't verify the installed Tirion · installing it again"
  return 1
}

# Whether the installation's ownership record says to leave the startup
# files alone.
recorded_without_shell_update() {
  [ -f "$DOGFOOD_INSTALL_RECORD" ] \
    && [ "$(sed -n '1p' "$DOGFOOD_INSTALL_RECORD")" = "$DOGFOOD_MANAGED_HEADER" ] \
    && grep -Fqx "$SHELL_UPDATE_RECORD_LINE" "$DOGFOOD_INSTALL_RECORD"
}

# Keeps the shell-update choice this run was given in the installation's
# ownership record, for the runs and updates after it, where the run finds
# the build current and no update writes the record; an update writes the
# choice its stage was told. A run given none, and a record no installer of
# ours wrote, change nothing; a record that cannot be rewritten keeps what it
# said, as the warning tells.
record_shell_update_choice() {
  [ "$SHELL_UPDATE_CHOSEN" -eq 1 ] || return 0
  [ -f "$DOGFOOD_INSTALL_RECORD" ] \
    && [ "$(sed -n '1p' "$DOGFOOD_INSTALL_RECORD")" = "$DOGFOOD_MANAGED_HEADER" ] \
    || return 0
  if recorded_without_shell_update; then
    [ "$NO_SHELL_UPDATE" -eq 0 ] || return 0
  else
    [ "$NO_SHELL_UPDATE" -eq 1 ] || return 0
  fi
  choice_staged=""
  if choice_staged="$(mktemp "$INSTALL_DIR/.tirion-dogfood-install.XXXXXX" 2> /dev/null)" \
      && grep -Fvx "$SHELL_UPDATE_RECORD_LINE" "$DOGFOOD_INSTALL_RECORD" > "$choice_staged" \
      && { [ "$NO_SHELL_UPDATE" -eq 0 ] || printf '%s\n' "$SHELL_UPDATE_RECORD_LINE" >> "$choice_staged"; } \
      && chmod 600 "$choice_staged" \
      && mv "$choice_staged" "$DOGFOOD_INSTALL_RECORD"; then
    return 0
  fi
  [ -z "$choice_staged" ] || rm -f "$choice_staged" 2> /dev/null || true
  if [ "$NO_SHELL_UPDATE" -eq 1 ]; then
    warning "Couldn't save your choice to leave terminal startup files alone · this run leaves them alone · run this command again with --no-shell-update" path
  else
    warning "Couldn't save your choice to set up new terminals · this run sets them up · run this command again with $NO_SHELL_UPDATE_VARIABLE=0" path
  fi
}

# Refuses, before anything is removed, the tirion at $1, at the top of the
# installation's folder, when this installer has no record of putting it
# there: its ownership record names none, or there is none. It may be another
# installation's, so nothing goes; moved elsewhere, it is left where it was
# moved, and the next run removes the rest.
refuse_unrecorded_executable() {
  FAILURE_DETAIL=""
  err "Can't remove $1 · this installer has no record of putting it there, so it may be another installation's · nothing was removed · move it elsewhere, then run this command again"
}

assert_dogfood_executable_ownership() {
  present_executable_count=0
  ownership_path="$INSTALL_DIR/tirion"
  if [ -e "$ownership_path" ] || [ -L "$ownership_path" ]; then
    [ ! -d "$ownership_path" ] || [ -L "$ownership_path" ] \
      || err "Can't remove Tirion's program at $ownership_path while it's a folder · nothing was removed · move that folder elsewhere, then run this command again"
    present_executable_count=1
  fi

  if [ -e "$DOGFOOD_INSTALL_RECORD" ] || [ -L "$DOGFOOD_INSTALL_RECORD" ]; then
    # Something else at the record's name is in the way of the record an
    # install would write there.
    [ -f "$DOGFOOD_INSTALL_RECORD" ] \
      || err "Can't uninstall Tirion while $DOGFOOD_INSTALL_RECORD, where this installer records what it installed, isn't a file · nothing was removed · remove it yourself, then run this command again"
    record_first_line="$(sed -n '1p' "$DOGFOOD_INSTALL_RECORD")"
    if [ "$record_first_line" != "$DOGFOOD_MANAGED_HEADER" ]; then
      FAILURE_DETAIL=""
      err "Can't uninstall Tirion from $INSTALL_DIR while $DOGFOOD_INSTALL_RECORD is there · it isn't a record this installer wrote, so it may be yours · nothing was removed · move it elsewhere, then run this command again"
    fi
  elif [ "$present_executable_count" -gt 0 ]; then
    refuse_unrecorded_executable "$ownership_path"
  else
    return 0
  fi

  [ "$present_executable_count" -gt 0 ] || return 0
  recorded_digest="$(sed -n 's/^tirion=//p' "$DOGFOOD_INSTALL_RECORD" | head -n 1)"
  [ -n "$recorded_digest" ] \
    || refuse_unrecorded_executable "$ownership_path"
  actual_digest="$(sha256_file "$ownership_path")"
  [ "$actual_digest" = "$recorded_digest" ] \
    || err "Can't remove $ownership_path · it changed since this installer put it there, so it may be another installation's · nothing was removed · move it elsewhere, then run this command again"
}

remove_dogfood_executables() {
  removed_executable_count=0
  executable_path="$INSTALL_DIR/tirion"
  if [ -e "$executable_path" ] || [ -L "$executable_path" ]; then
    [ ! -d "$executable_path" ] || [ -L "$executable_path" ] \
      || err "Can't remove Tirion's program at $executable_path while it's a folder · Tirion's terminal setup is kept · move that folder elsewhere, then run this command again"
    run_keeping_cause rm -f "$executable_path" \
      || err_with_cause "Couldn't remove Tirion's program at $executable_path · it and Tirion's terminal setup are still there · remove it yourself, then run this command again"
    removed_executable_count=1
  fi
  # The installation's one executable is tirion.
  if [ "$removed_executable_count" -eq 0 ]; then
    info "$NO_EXECUTABLE $INSTALL_DIR"
  else
    info "$REMOVED_EXECUTABLE $INSTALL_DIR"
  fi
  if [ -f "$DOGFOOD_INSTALL_RECORD" ] || [ -L "$DOGFOOD_INSTALL_RECORD" ]; then
    run_keeping_cause rm -f "$DOGFOOD_INSTALL_RECORD" \
      || err_with_cause "Couldn't remove $DOGFOOD_INSTALL_RECORD, this installer's record of what it installed · Tirion CLI is removed, and its terminal setup is kept · remove the record yourself, then run this command again"
  fi
}

# The update folder goes with the installation it updated, the last of it,
# after its terminal setup and the data: its stages, the record of its
# updates, the build an update kept, and the file of the update lock, which
# this run holds until it is gone. An empty install folder goes with it.
remove_dogfood_update_folder() {
  if [ -d "$UPDATE_FOLDER" ] && [ ! -L "$UPDATE_FOLDER" ]; then
    run_keeping_cause rm -rf "$UPDATE_FOLDER" \
      || err_with_cause "Couldn't remove all of Tirion's update files at $UPDATE_FOLDER · Tirion CLI and its terminal setup are removed · remove what is left of that folder yourself, then run this command again"
  fi
  rmdir "$INSTALL_DIR" 2>/dev/null || true
}

# Whether the process $1 still runs the line $2 installation_processes
# listed it with, read where that listing read it: on Linux its arguments as
# /proc keeps them, each bound a space, and on macOS the line ps shows. One
# that is gone, that has ended (process_has_ended), or that runs another
# line, as a later process given the same id does, runs it no more.
process_runs_line() {
  if [ "$(uname -s 2>/dev/null)" != Darwin ]; then
    runs_line="$(proc_arguments "$1")" || return 1
    runs_line="$(printf '%s' "$runs_line" | tr '\n\001' '  ')"
  else
    runs_line="$(ps -o args= -p "$1" 2>/dev/null)" || return 1
  fi
  [ "$runs_line" = "$2" ] && ! process_has_ended "$1" "$runs_line"
}

# The processes of the listing $1 of installation_processes that still run
# the line they were listed with (process_runs_line), in its form.
processes_still_running() {
  printf '%s\n' "$1" | while read -r still_pid still_role still_line; do
    [ -n "$still_pid" ] || continue
    ! process_runs_line "$still_pid" "$still_line" || printf '%s %s %s\n' "$still_pid" "$still_role" "$still_line"
  done
}

# Ends each process of this installation that prepares its Help knowledge
# once an update staged it (installation_process_role), before the Help is
# removed: one would go on writing in the folder that goes, and could put a
# Help back in it. No person starts or sees it, and an end at any point
# leaves only the folder it prepared in, which goes with the rest of the
# Help, so the uninstall ends it rather than name it, and says nothing of
# it. Each is asked to end with SIGTERM, and killed where it still runs ten
# seconds later; one still there two seconds after that is named, and
# nothing more is removed. A signal goes only to a process that still runs
# the line it was listed with, never to a later one given its id.
end_help_preparations() {
  if ! help_listing="$(installation_processes)"; then
    FAILURE_DETAIL="$PS_LIST_FAILED_DETAIL"
    err "Couldn't check what is preparing Tirion help files · Tirion CLI is still installed · run this command again"
  fi
  help_left="$(printf '%s\n' "$help_listing" | awk '$2 == "help"')"
  for help_signal in TERM KILL; do
    help_left="$(processes_still_running "$help_left")"
    [ -n "$help_left" ] || return 0
    for help_pid in $(printf '%s\n' "$help_left" | awk '{ print $1 }'); do
      kill "-$help_signal" "$help_pid" 2>/dev/null || true
    done
    help_wait=10
    [ "$help_signal" = TERM ] || help_wait=2
    while :; do
      help_left="$(processes_still_running "$help_left")"
      [ -n "$help_left" ] || return 0
      [ "$help_wait" -gt 0 ] || break
      sleep 1
      help_wait=$((help_wait - 1))
    done
  done
  err "Couldn't end what is preparing Tirion help files: $(printf '%s\n' "$help_left" | awk '{ printf "%stirion (pid %s)", sep, $1; sep = ", " }') · Tirion CLI is still installed · end them yourself, then run this command again"
}

remove_dogfood_help_pack() {
  dogfood_internal_root="$INSTALL_DIR/.tirion-internal"
  dogfood_help_root="$dogfood_internal_root/help"
  if [ ! -e "$dogfood_help_root" ] && [ ! -L "$dogfood_help_root" ]; then
    return
  fi
  # It goes after Tirion Desktop and before the command line, and nothing is
  # removed through a link or in place of a folder.
  for dogfood_help_path in "$dogfood_internal_root" "$dogfood_help_root"; do
    [ -d "$dogfood_help_path" ] && [ ! -L "$dogfood_help_path" ] \
      || err "Can't remove Tirion help files while $dogfood_help_path isn't a plain folder · Tirion CLI is still installed · remove $dogfood_help_path yourself, then run this command again"
  done
  run_keeping_cause rm -rf "$dogfood_help_root" \
    || err_with_cause "Couldn't remove all Tirion help files at $dogfood_help_root · Tirion CLI is still installed · remove what is left of that folder yourself, then run this command again"
  DOGFOOD_HELP_REMOVED=1
  info "Removed Tirion help files from $INSTALL_DIR"
}

# The folder of Tirion's internal files goes after the command line, once the
# Help is out of it, and so does one a first install cut short left empty,
# which keeps any first install from that folder while it is there. What
# else is there, or a link in its place, isn't Tirion's: it stays, named.
remove_dogfood_internal_folder() {
  dogfood_internal_root="$INSTALL_DIR/.tirion-internal"
  [ -e "$dogfood_internal_root" ] || [ -L "$dogfood_internal_root" ] || return 0
  if [ ! -d "$dogfood_internal_root" ] || [ -L "$dogfood_internal_root" ] \
      || [ -n "$(ls -A "$dogfood_internal_root" 2>/dev/null)" ]; then
    warning "Kept $dogfood_internal_root: what is there isn't Tirion's, so it may be yours · move it out of $INSTALL_DIR before you install Tirion there again"
    return 0
  fi
  run_keeping_cause rmdir "$dogfood_internal_root" \
    || err_with_cause "Couldn't remove Tirion's internal folder at $dogfood_internal_root · Tirion CLI is removed, and its terminal setup is kept · remove that folder yourself, then run this command again"
  [ "${DOGFOOD_HELP_REMOVED:-0}" -eq 1 ] || info "Removed Tirion's empty internal folder from $INSTALL_DIR"
}

# Where the uninstall moves TIRION_HOME at $1 before it removes it: a folder
# beside it, named for that home, so a removal a kill cut short is found
# again by the next uninstall, which finishes it.
user_data_stage() {
  staged_home="$1"
  printf '%s/.tirion-dogfood-uninstall-%s' "$(dirname "$staged_home")" "$(basename "$staged_home")"
}

# The record that the person chose to remove the TIRION_HOME at $1 and that
# the uninstall moves it to its stage: the stage's name with `.record` after
# it, beside the stage, where nothing reads it for data, neither Tirion nor a
# copy of the home. Its first line is this installer's header and its second
# names the stage, `removing=<the stage's name>`. The uninstall writes it,
# whole, before the home moves and removes it once the stage is gone, so
# whenever a kill stops a removal the record names what is left of it. The
# uninstall finishes only a stage its record names, and leaves any other
# folder of that name as it is.
user_data_removal_record() {
  record_home="$1"
  printf '%s.record' "$(user_data_stage "$record_home")"
}

user_data_removal_lines() {
  lines_home="$1"
  printf '%s\nremoving=%s\n' "$DOGFOOD_MANAGED_HEADER" "$(basename "$(user_data_stage "$lines_home")")"
}

# Whether the record of the removal of the TIRION_HOME at $1 is there as this
# installer writes it: a plain file whose first two lines are its lines.
user_data_removal_recorded() {
  recorded_home="$1"
  recorded_removal="$(user_data_removal_record "$recorded_home")"
  [ -f "$recorded_removal" ] && [ ! -L "$recorded_removal" ] \
    && [ "$(sed -n '1,2p;2q' "$recorded_removal" 2>/dev/null)" = "$(user_data_removal_lines "$recorded_home")" ]
}

# Whether the stage of the TIRION_HOME at $1 holds Tirion data an uninstall
# moved there to remove: a plain folder its record names.
user_data_stage_recorded() {
  stage_recorded_home="$1"
  recorded_stage="$(user_data_stage "$stage_recorded_home")"
  [ -d "$recorded_stage" ] && [ ! -L "$recorded_stage" ] && user_data_removal_recorded "$stage_recorded_home"
}

# Stops a removal of the TIRION_HOME at $1 where the stage's name, or its
# record's, holds what this uninstaller has no record of putting there, which
# may be the person's and stays as it is; $2 says what is safe.
refuse_unrecorded_user_data_stage() {
  unrecorded_home="$1"
  unrecorded_safe="$2"
  unrecorded_stage="$(user_data_stage "$unrecorded_home")"
  unrecorded_record="$(user_data_removal_record "$unrecorded_home")"
  if { [ -e "$unrecorded_stage" ] || [ -L "$unrecorded_stage" ]; } && ! user_data_stage_recorded "$unrecorded_home"; then
    err "Can't remove your Tirion data at $unrecorded_home while $unrecorded_stage is there · this uninstaller has no record of moving Tirion data there, so it may be yours · $unrecorded_safe · move it elsewhere, then run this command again"
  fi
  if { [ -e "$unrecorded_record" ] || [ -L "$unrecorded_record" ]; } && ! user_data_removal_recorded "$unrecorded_home"; then
    err "Can't remove your Tirion data at $unrecorded_home while $unrecorded_record is there · it isn't a record this uninstaller wrote, so it may be yours · $unrecorded_safe · move it elsewhere, then run this command again"
  fi
}

# Writes the record of the removal of the TIRION_HOME at $1 before the home
# moves, whole or not at all: its lines go to a file of their own beside it,
# which then takes the record's name. $2 is the failure where it can't.
record_user_data_removal() {
  removal_home="$1"
  removal_failure="$2"
  ! user_data_removal_recorded "$removal_home" || return 0
  removal_record="$(user_data_removal_record "$removal_home")"
  if ! removal_record_staged="$(mktemp "$removal_record.XXXXXX" 2>&1)"; then
    RUN_CAUSE="$removal_record_staged"
    err_with_cause "$removal_failure"
  fi
  RUN_CAUSE=""
  if ! user_data_removal_lines "$removal_home" > "$removal_record_staged" \
      || ! run_keeping_cause mv -f "$removal_record_staged" "$removal_record"; then
    rm -f "$removal_record_staged" 2>/dev/null || true
    [ -n "$RUN_CAUSE" ] || RUN_CAUSE="$removal_record_staged could not be written"
    err_with_cause "$removal_failure"
  fi
}

# Finishes the removal of the Tirion data an earlier uninstall moved to the
# stage of the TIRION_HOME at $1 and was ended before it finished, whatever
# this uninstall does with the home there now: its record says the person
# chose to remove that data, and what is left of it no Tirion reads any more.
# A folder of the stage's name its record doesn't name is kept as it is.
finish_user_data_stage() {
  finish_home="$1"
  finish_stage="$(user_data_stage "$finish_home")"
  if user_data_stage_recorded "$finish_home"; then
    run_keeping_cause rm -rf "$finish_stage" \
      || err_with_cause "Couldn't finish removing the Tirion data an earlier uninstall moved to $finish_stage · the rest of the uninstall finished · run this command again to finish removing it"
    info "Finished removing the Tirion data an earlier uninstall started to remove, at $finish_stage"
  elif [ -e "$finish_stage" ] || [ -L "$finish_stage" ]; then
    warning "Kept $finish_stage: this uninstaller has no record of moving Tirion data there, so it may be yours · if it holds what is left of Tirion data you removed, remove it yourself"
  fi
}

# Removes the record of the removal of the TIRION_HOME at $1 once its stage is
# gone, the end of that removal. A record a kill left before the home moved
# goes the same way: nothing of the data is where it points, and the home it
# never moved is this run's to keep or remove.
forget_user_data_removal() {
  forgotten_home="$1"
  forgotten_stage="$(user_data_stage "$forgotten_home")"
  [ ! -e "$forgotten_stage" ] && [ ! -L "$forgotten_stage" ] && user_data_removal_recorded "$forgotten_home" || return 0
  forgotten_record="$(user_data_removal_record "$forgotten_home")"
  run_keeping_cause rm -f "$forgotten_record" \
    || err_with_cause "Couldn't remove $forgotten_record, the record of a removal of Tirion data · the rest of the uninstall finished · remove it yourself"
}

# What an uninstall that keeps the data does with a removal an earlier one
# left: it finishes it.
finish_user_data_removal() {
  finished_home="$1"
  finish_user_data_stage "$finished_home"
  forget_user_data_removal "$finished_home"
}

# Removes TIRION_HOME, the last change of an uninstall that removes the data.
# Its record goes beside it first, then it moves to its stage
# (user_data_stage), so a removal that stops halfway leaves what is left of
# it there, where the next uninstall finds it and finishes it, and one that
# stops before the move leaves it all where it was.
purge_tirion_user_data() {
  [ -n "$TIRION_USER_DATA_DIR" ] || return 0
  if [ -e "$TIRION_USER_DATA_DIR" ]; then
    refuse_unrecorded_user_data_stage "$TIRION_USER_DATA_DIR" "it is all still there, and the rest of the uninstall finished"
  fi
  finish_user_data_stage "$TIRION_USER_DATA_DIR"
  if [ -e "$TIRION_USER_DATA_DIR" ]; then
    purge_stage="$(user_data_stage "$TIRION_USER_DATA_DIR")"
    purge_unmoved="Couldn't remove your Tirion data at $TIRION_USER_DATA_DIR · it is all still there, and the rest of the uninstall finished · remove it yourself"
    record_user_data_removal "$TIRION_USER_DATA_DIR" "$purge_unmoved"
    if ! run_keeping_cause mv "$TIRION_USER_DATA_DIR" "$purge_stage"; then
      rm -f "$(user_data_removal_record "$TIRION_USER_DATA_DIR")" 2>/dev/null || true
      err_with_cause "$purge_unmoved"
    fi
    run_keeping_cause rm -rf "$purge_stage" \
      || err_with_cause "Couldn't remove all of your Tirion data · what is left of it is in $purge_stage, and the rest of the uninstall finished · run this command again to finish removing it"
    info "Removed Tirion user data from $TIRION_USER_DATA_DIR"
  fi
  forget_user_data_removal "$TIRION_USER_DATA_DIR"
}

# Has the person's ctrl+c, a closed terminal or an end from outside, once
# the uninstall's last wait is over, end the run before its next removal
# rather than in one: each removal runs to its end, its file operations
# taking no such signal (run_keeping_cause), and the run stops after it.
record_removal_stop() {
  removal_stopped=0
  trap 'removal_stopped=129' HUP
  trap 'removal_stopped=130' INT
  trap 'removal_stopped=143' TERM
}

# Ends the uninstall where its stop came during the last step, saying what
# is safe, $1, and the step that finishes the uninstall, $2, by default the
# run again that finishes removing what is left.
stop_before_the_next_removal() {
  [ "${removal_stopped:-0}" -ne 0 ] || return 0
  if [ "$1" = "$UNINSTALL_NOTHING_REMOVED" ]; then
    info "Stopped · $1" || true
  else
    info "Stopped · $1 · ${2:-run this command again to finish removing it}" || true
  fi
  exit "$removal_stopped"
}

# How to take the wake-up of the Tirion home at $1 out by hand, once no
# tirion is left to: one step for each way the system runs a wake-up through
# that holds an entry of a Tirion wake-up, of any home, found by the name
# every entry starts with, or with $2 `every` for each way the system has.
# Each home has an entry of its own, which names the home, so each step
# names $1's. A LaunchAgent's file on macOS; on Linux a user timer's file
# where systemd reads the person's units, under XDG_CONFIG_HOME where it is
# absolute, and a marker line of the crontab, one that cannot be read
# holding none. Nothing where no entry is found.
wake_up_by_hand() {
  by_hand_home="$1"
  by_hand_found="${2:-}"
  by_hand_steps=""
  case "$(uname -s 2>/dev/null)" in
    Darwin)
      for by_hand_entry in "$HOME"/Library/LaunchAgents/tirion-wake-up-*.plist; do
        if [ -e "$by_hand_entry" ]; then by_hand_found=every; fi
      done
      if [ "$by_hand_found" = every ]; then
        by_hand_steps="if a LaunchAgent in ~/Library/LaunchAgents whose name starts with tirion-wake-up- names $by_hand_home (each Tirion home has its own), unload it with launchctl bootout gui/\$(id -u)/<its name>, then delete its file"
      fi
      ;;
    Linux)
      case "${XDG_CONFIG_HOME:-}" in
        /*) by_hand_units="$XDG_CONFIG_HOME/systemd/user" ;;
        *) by_hand_units="$HOME/.config/systemd/user" ;;
      esac
      for by_hand_entry in "$by_hand_units"/tirion-wake-up-*.timer; do
        if [ -e "$by_hand_entry" ]; then by_hand_found=every; fi
      done
      if [ "$by_hand_found" = every ]; then
        by_hand_steps="if a user timer in $by_hand_units whose name starts with tirion-wake-up- runs a service that names $by_hand_home (each Tirion home has its own), run systemctl --user disable --now <its name>.timer, then delete its .timer and .service files there"
      fi
      if [ "${2:-}" = every ] || { have crontab && crontab -l 2>/dev/null | grep -q '^# BEGIN tirion-wake-up-'; }; then
        by_hand_steps="${by_hand_steps:+$by_hand_steps · }if a block of your crontab between two lines that name tirion-wake-up- names $by_hand_home (each Tirion home has its own), take it out with crontab -e, those two lines included"
      fi
      ;;
    *)
      if [ "$by_hand_found" = every ]; then
        by_hand_steps="if your system's scheduler holds an entry whose name starts with tirion-wake-up- that names $by_hand_home (each Tirion home has its own), remove it there"
      fi
      ;;
  esac
  printf '%s' "$by_hand_steps"
}

# Takes the wake-up of the home this run removes Tirion for out of the
# system's scheduler, the uninstall's first change, through the
# installation's own tirion while it is there: `tirion automations
# unregister`, given that home, TIRION_USER_DATA_DIR, as TIRION_HOME. Nothing
# is asked, and nothing said, with no home there or no tirion in place: a home
# that is not there has no entry Tirion can name, and a command line no
# longer in place has nothing to ask. What it answered is said: taken away,
# or left as it runs another Tirion that is still there, and nothing where
# none was registered. A run of the home's automations that holds the
# wake-up, and an update the record leaves open, which holds every launch,
# stop the uninstall, nothing removed. From any other answer it goes on,
# saying the wake-up stays and how to take it out by hand; that it says to a
# Tirion without the command, as every build before it, or one that does not
# run, only where the system holds an entry of a Tirion wake-up
# (wake_up_by_hand), so no one is told of a wake-up they never had.
# WAKE_UP_SAFE says what is safe once it answered: Tirion is partly removed
# where the wake-up went, or where the person's stop came while it was
# asked, which reaches that tirion too.
take_away_the_wake_up() {
  WAKE_UP_SAFE="$UNINSTALL_NOTHING_REMOVED"
  { [ -n "$TIRION_USER_DATA_DIR" ] && [ -d "$TIRION_USER_DATA_DIR" ] && install_folder_holds_tirion; } || return 0
  # The home as the entry names it, as Tirion reads its path.
  wake_up_home="$(cd "$TIRION_USER_DATA_DIR" 2>/dev/null && pwd -P)" || wake_up_home="$TIRION_USER_DATA_DIR"
  wake_up_status=0
  if [ "${TIRION_HOME+x}" = x ]; then
    ask_installed_tirion "$INSTALL_DIR/tirion" automations unregister || wake_up_status=$?
  else
    TIRION_HOME="$TIRION_USER_DATA_DIR"
    export TIRION_HOME
    ask_installed_tirion "$INSTALL_DIR/tirion" automations unregister || wake_up_status=$?
    unset TIRION_HOME
  fi
  case "$wake_up_status" in
    129|130|143) [ "${removal_stopped:-0}" -ne 0 ] || removal_stopped="$wake_up_status" ;;
    *) ;;
  esac
  if [ "${removal_stopped:-0}" -ne 0 ]; then
    WAKE_UP_SAFE="$UNINSTALL_PART_WAY"
    return 0
  fi
  wake_up_lead="Couldn't take away the entry that runs the automations of the Tirion home at $wake_up_home while Tirion is closed"
  if [ "$wake_up_status" -eq 0 ]; then
    wake_up_left="$(tirion_answer_value /data/left s)"
    if [ -n "$wake_up_left" ]; then
      info "Left in your system's scheduler the entry that runs the automations of the Tirion home at $wake_up_home while Tirion is closed: it starts another Tirion, $wake_up_left, which is still there"
    elif [ "$(tirion_answer_value /data/taken_away b)" = true ]; then
      WAKE_UP_SAFE="$UNINSTALL_PART_WAY"
      info "Took out of your system's scheduler the entry that runs the automations of the Tirion home at $wake_up_home while Tirion is closed"
    fi
    return 0
  fi
  if [ "$wake_up_status" -eq 1 ] && [ -n "$TIRION_KIND" ]; then
    FAILURE_DETAIL="$TIRION_CAUSE"
    if [ "$TIRION_WAITS" = true ]; then
      FAILURE_KIND=busy
      err "Can't uninstall Tirion while one of your automations runs · $UNINSTALL_NOTHING_REMOVED · run this command again once it ends"
    fi
    # An update the record leaves open holds this launch too, while this run
    # holds the update lock: the installation's own recovery settles it, as
    # where the service's status meets it (check_running_installation).
    [ "$TIRION_CODE" != update_in_progress ] \
      || err "$wake_up_lead · $UNINSTALL_NOTHING_REMOVED · run \"$(command_word "$INSTALL_DIR/tirion") update recover\", then run this command again"
    FAILURE_DETAIL=""
    warning "$wake_up_lead · ${TIRION_STEP:-$(wake_up_by_hand "$wake_up_home" every)}" other "$TIRION_CAUSE"
    return 0
  fi
  wake_up_steps="$(wake_up_by_hand "$wake_up_home")"
  [ -n "$wake_up_steps" ] || return 0
  wake_up_reason=""
  if [ "$wake_up_status" -eq 2 ] && [ "$TIRION_KIND" = usage ]; then
    wake_up_reason=": this Tirion has no command for it"
  fi
  warning "$wake_up_lead$wake_up_reason · $wake_up_steps" other "$TIRION_CAUSE"
}

uninstall_dogfood() {
  resolve_tirion_home_for_uninstall
  TIRION_USER_DATA_EXISTED=0
  if [ -n "$TIRION_USER_DATA_DIR" ] && [ -e "$TIRION_USER_DATA_DIR" ]; then
    TIRION_USER_DATA_EXISTED=1
  fi
  printf '\n'
  heading "$HEADING_NAME uninstaller"
  printf '\n'
  info "Install directory: $INSTALL_DIR"

  # Every check that can stop the uninstall runs before the recorded app is
  # asked to quit, so a refused uninstall leaves it running as it was.
  refuse_hidden_session
  # A folder that holds nothing of Tirion's (install_folder_holds_anything_of_tirion),
  # as the default one where Tirion was installed into another folder, has
  # no Tirion to remove: the run says so and removes nothing there, the data
  # the installation elsewhere still uses included, whatever
  # --remove-user-data asks, as the PowerShell installer does. A process that
  # still runs the program the folder held stops it, as it stops any
  # uninstall; a removal of the data an earlier uninstall started, which its
  # record says the person chose, is finished all the same, and so is
  # Tirion's terminal setup that names this folder, which a folder the person
  # deleted leaves behind (terminal_setup_left_for_folder). The summary names
  # the data it kept, and a run that was asked to remove it says why it was
  # kept and the two ways on: the data's removal by hand, with Tirion
  # installed nowhere, or the uninstall of the folder Tirion is installed in.
  if ! install_folder_holds_anything_of_tirion; then
    check_running_installation
    terminal_setup_left_for_folder check
    if [ -n "$TIRION_USER_DATA_DIR" ]; then
      ( trap '' HUP INT TERM; finish_user_data_removal "$TIRION_USER_DATA_DIR" ) || exit $?
    fi
    terminal_setup_left_for_folder remove
    printf '\n'
    if [ "$LEFT_TERMINAL_SETUP" -eq 1 ]; then
      success "Tirion is not installed in $INSTALL_DIR; removed the terminal setup left for that folder."
    else
      success "Tirion is not installed in $INSTALL_DIR; nothing was removed there."
    fi
    if [ -n "$TIRION_USER_DATA_DIR" ] && [ -e "$TIRION_USER_DATA_DIR" ]; then
      summary_line "$USER_DATA_SUMMARY_LABEL" "Kept $TIRION_USER_DATA_DIR"
      if [ "$USER_DATA_CHOICE" = remove ]; then
        summary_line 'Next' "Tirion may be installed in another folder, so your data was kept · where Tirion is installed nowhere, delete $TIRION_USER_DATA_DIR yourself; to remove it with Tirion from another folder, $(uninstall_folder_step '<folder>' '--uninstall --remove-user-data')"
        return 0
      fi
    fi
    if [ "$LEFT_TERMINAL_SETUP" -eq 1 ]; then
      say_how_new_terminals_are_left
    else
      summary_line 'Next' "to remove Tirion from another folder, $(uninstall_folder_step '<folder>' --uninstall)"
    fi
    return 0
  fi
  choose_user_data_removal
  check_desktop_removal
  if [ "$REMOVE_USER_DATA" -eq 1 ]; then
    if [ "$USER_DATA_CHOICE" = remove ]; then
      warning "Removing TIRION_HOME permanently deletes credentials, settings, Sessions, memory, and telemetry"
    fi
    validate_user_data_removal
    if [ -n "$TIRION_USER_DATA_DIR" ] && [ -e "$TIRION_USER_DATA_DIR" ]; then
      assert_no_running_tirion_processes "$(desktop_removal_pids) $(installation_service_pids)"
    fi
  fi

  assert_dogfood_executable_ownership
  check_dogfood_environment_removal
  # What of this installation runs is checked whatever becomes of the data:
  # the command line goes, and with it the way to stop what still runs it.
  check_running_installation
  # Each change goes only while this run still holds the update lock, which
  # it lets go once its last change is made. What can refuse the uninstall
  # is settled before anything is stopped: a background service whose work
  # runs, which its stop would refuse, ends the run here, and so do a person
  # who keeps Tirion Desktop running and a run that cannot ask. The service,
  # idle as its stop requires, goes once the app quit, while its command
  # line is there: work that started since is refused by that stop.
  keep_update_lock "$UNINSTALL_NOTHING_REMOVED"
  refuse_working_service
  quit_desktop_for_removal
  # The quit waits for as long as the app takes to end, so the lock is
  # looked at again before the service is stopped.
  keep_update_lock "$UNINSTALL_NOTHING_REMOVED"
  stop_installation_service
  # From here the person's stop ends the run before its next change.
  record_removal_stop
  # The stop waits for as long as the service takes to end, so the lock is
  # looked at again before the first removal, and so is what runs.
  keep_update_lock "$UNINSTALL_NOTHING_REMOVED"
  assert_installation_ended
  stop_before_the_next_removal "$UNINSTALL_NOTHING_REMOVED"
  # The wake-up goes first, while the tirion that takes it away and the home
  # it is for are both there; it can wait for a run of the home's
  # automations, so the lock is looked at again after it.
  take_away_the_wake_up
  keep_update_lock "$WAKE_UP_SAFE"
  stop_before_the_next_removal "$WAKE_UP_SAFE"
  desktop_removed_path=""
  if [ -n "$DESKTOP_RECORDED_PATH" ]; then desktop_removed_path="$DESKTOP_TARGET"; fi
  remove_desktop_app
  keep_update_lock "$UNINSTALL_PART_WAY"
  stop_before_the_next_removal "$UNINSTALL_PART_WAY"
  # What prepares the Help ends right before the Help goes, so no start of
  # tirion meanwhile begins another, and the person's stop while it ends is
  # the run's stop before that removal.
  ( trap '' HUP INT TERM; end_help_preparations ) || exit $?
  stop_before_the_next_removal "$UNINSTALL_PART_WAY"
  remove_dogfood_help_pack
  keep_update_lock "$UNINSTALL_PART_WAY"
  stop_before_the_next_removal "$UNINSTALL_PART_WAY"
  remove_dogfood_executables
  keep_update_lock "$UNINSTALL_PART_WAY"
  stop_before_the_next_removal "$UNINSTALL_PART_WAY"
  remove_dogfood_internal_folder
  keep_update_lock "$UNINSTALL_PART_WAY"
  stop_before_the_next_removal "$UNINSTALL_PART_WAY"
  remove_dogfood_environment
  # The data goes before the update folder, whose lock file goes last: its
  # removal is this run's last change. A removal of the data that stops lets
  # the update folder go all the same, then ends the run as it said.
  user_data_status=0
  if [ "$REMOVE_USER_DATA" -eq 1 ]; then
    keep_update_lock "$UNINSTALL_PART_WAY"
    stop_before_the_next_removal "$UNINSTALL_PART_WAY"
    ( trap '' HUP INT TERM; purge_tirion_user_data ) || user_data_status=$?
  elif [ -n "$TIRION_USER_DATA_DIR" ]; then
    keep_update_lock "$UNINSTALL_PART_WAY"
    stop_before_the_next_removal "$UNINSTALL_PART_WAY"
    ( trap '' HUP INT TERM; finish_user_data_removal "$TIRION_USER_DATA_DIR" ) || user_data_status=$?
  fi
  keep_update_lock "$UNINSTALL_PART_WAY"
  stop_before_the_next_removal "$UNINSTALL_PART_WAY"
  remove_dogfood_update_folder
  release_update_lock
  [ "$user_data_status" -eq 0 ] || exit "$user_data_status"

  printf '\n'
  success "$EDITION_NAME uninstall completed successfully."
  summary_line "$LOCATION_SUMMARY_LABEL" "$INSTALL_DIR"
  if [ -n "$desktop_removed_path" ]; then
    summary_line "$DESKTOP_SUMMARY_LABEL" "Removed $desktop_removed_path"
  fi
  if [ "$REMOVE_USER_DATA" -eq 1 ]; then
    if [ -n "$TIRION_USER_DATA_DIR" ] && [ "$TIRION_USER_DATA_EXISTED" -eq 1 ]; then
      summary_line "$USER_DATA_SUMMARY_LABEL" "Removed $TIRION_USER_DATA_DIR"
    elif [ -n "$TIRION_USER_DATA_DIR" ]; then
      summary_line "$USER_DATA_SUMMARY_LABEL" "No data found at $TIRION_USER_DATA_DIR"
    else
      summary_line "$USER_DATA_SUMMARY_LABEL" 'No durable TIRION_HOME was selected.'
    fi
  elif [ -n "$TIRION_USER_DATA_DIR" ]; then
    summary_line "$USER_DATA_SUMMARY_LABEL" "Kept $TIRION_USER_DATA_DIR"
  else
    summary_line "$USER_DATA_SUMMARY_LABEL" 'No durable TIRION_HOME was selected.'
  fi
  [ "$NO_SHELL_UPDATE" -eq 1 ] || say_how_new_terminals_are_left
}

# The login shell an uninstall finds, as an install finds the one it sets
# up (select_environment_shell), without refusing one it does not manage.
uninstall_login_shell() {
  if [ -n "${TIRION_DOGFOOD_SHELL_PROFILE:-}" ]; then
    printf sh
  elif [ -n "${TIRION_DOGFOOD_SHELL:-}" ]; then
    shell_basename "$TIRION_DOGFOOD_SHELL"
  else
    uninstall_shell="$(launching_shell)"
    [ -n "$uninstall_shell" ] || uninstall_shell="$(shell_basename "${SHELL:-sh}")"
    printf '%s' "$uninstall_shell"
  fi
}

# What becomes of new terminals once Tirion is gone: a new one drops the
# PATH and other values the cleanup took out; tcsh and csh read none of
# the files the install sets up, so it asked the person to add a line of
# their own, built as install.sh builds it, which they remove themselves.
say_how_new_terminals_are_left() {
  case "$(uninstall_login_shell)" in
    csh|tcsh)
      left_shell="$(uninstall_login_shell)"
      left_line="setenv PATH $(shell_quote "$INSTALL_DIR")\":\$PATH\""
      for left_entry in $(stage_environment_value TIRION_INSTALL_ENV); do
        left_line="$left_line; setenv ${left_entry%%=*} ${left_entry#*=}"
      done
      info "nothing was written for $left_shell, so nothing was removed for it · if you added this line to ~/.${left_shell}rc, remove it: $left_line"
      ;;
    *) summary_line 'Next' "$TERMINALS_LEFT" ;;
  esac
}

# The machine's architecture, as uname names it: every choice the installer
# makes by architecture reads it here. A shell that Rosetta translates on a
# Mac with Apple silicon reads as x86_64, and Apple's sysctl.proc_translated,
# 1 only there, tells it apart: the Mac is arm64, and the builds this
# installs are arm64 alone, which macOS runs natively whatever process
# starts them.
machine_arch() {
  machine_arch_value="$(uname -m)"
  case "$(uname -s):$machine_arch_value" in
    Darwin:x86_64|Darwin:amd64)
      [ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" != 1 ] || machine_arch_value=arm64
      ;;
    *) ;;
  esac
  printf '%s\n' "$machine_arch_value"
}

detect_platform_artifact() {
  os="$(uname -s)"
  arch="$(machine_arch)"
  case "$os:$arch" in
    Darwin:arm64|Darwin:aarch64)
      PLATFORM_LABEL="macOS arm64"
      PLATFORM_ARTIFACT="tirion-macos-arm64"
      ARCHIVE="tirion-aarch64-apple-darwin.tar.gz"
      ;;
    Linux:x86_64|Linux:amd64)
      PLATFORM_LABEL="Linux x86-64"
      PLATFORM_ARTIFACT="tirion-linux-x86-64-musl"
      ARCHIVE="tirion-x86_64-unknown-linux-musl.tar.gz"
      ;;
    Darwin:x86_64|Darwin:amd64)
      FAILURE_KIND=platform
      err "Can't install Tirion on an Intel Mac · nothing changed · $BUILDS_RUN on Macs with Apple silicon"
      ;;
    Linux:arm64|Linux:aarch64)
      PLATFORM_LABEL="Linux arm64"
      PLATFORM_ARTIFACT="tirion-linux-arm64-musl"
      ARCHIVE="tirion-aarch64-unknown-linux-musl.tar.gz"
      ;;
    *)
      FAILURE_KIND=platform
      err "Can't install Tirion on $os $arch · nothing changed · $BUILDS_RUN on macOS with Apple silicon and on Linux on x86_64 and arm64"
      ;;
  esac
}

# Read through the end of the compressed stream, past the tar's zero
# blocks. On macOS use the system reader to preserve AppleDouble metadata.
# On Linux ask tar for XZ explicitly, including in the capability probe.
xz_tar() (
  unset TAR_OPTIONS XZ_DEFAULTS XZ_OPT
  if [ "$DESKTOP_PLATFORM" = macos ]; then
    unset COPYFILE_DISABLE
    PATH=/usr/bin:/bin /usr/bin/tar --ignore-zeros "$@"
  else
    tar --ignore-zeros -J "$@"
  fi
)

# A tar that detects the format itself could accept another format as XZ.
xz_file() (
  [ "$DESKTOP_PLATFORM" != macos ] || PATH=/usr/bin:/bin
  [ "$(od -An -tx1 -N6 "$1" | tr -d "$WHITESPACE_CLASS")" = fd377a585a00 ] \
    && [ "$(tail -c 2 "$1")" = YZ ]
)

# GNU tar and bsdtar print the extracted name differently. A second
# name means tar may have overwritten the program we are about to run.
one_cli_member() {
  [ "$1" = tirion ] || [ "$1" = "x tirion" ]
}

# A pasted run hands the stage to the very build offering this archive.
# When a driver will take it instead, it must name this exact staging
# folder. A flag inherited by an older driver cannot vouch for its stage.
xz_supported() {
  if [ "$RUN_MODE" = stage_only ]; then
    [ -n "$DRIVER_XZ" ] && [ "$DRIVER_XZ" = "$TIRION_DOGFOOD_STAGE_DIR" ] || return 1
    # An emulated Linux driver can install the native gzip archive, but
    # an XZ stage must match the driver's own architecture.
    native_program_matches_platform "$INSTALL_DIR/tirion" driver || return 1
  fi
  # Each sample holds a ustar member named tirion with one x86 CALL or
  # ARM64 BL, compressed by xz -T1 with --x86 or --arm64 followed by
  # --lzma2=preset=9e,dict=64MiB. Try the exact CLI extraction, including
  # options a minimal tar may lack even where it can decode plain XZ.
  (
    [ "$DESKTOP_PLATFORM" != macos ] || PATH=/usr/bin:/bin
    if [ "$DESKTOP_ARCH" = x86_64 ]; then
      xz_bytes='\0350\0001\0002\0003\0000'
      base64 -d > "$tmpdir/xz-probe.tar.xz" <<'EOF' || return 1
/Td6WFoAAATm1rRGAgEEACEBHACHbtrl4Cf/AFtdADoaSqs5jvwE790Olw/t5h1v
cB7YwY5Hcq5KuKjA3QSpO4qPo46EonvSVRL4EwezJCb8TFrmVM2aUSsvRVBAoWJR
ZEmvWBixdKoMayjucFfuSr4OE0M7A5LCRwAAAIdzqGhx4lR7AAF3gFAAAACUVpmv
scRn+wIAAAAABFla
EOF
    else
      xz_bytes='\0001\0002\0003\0224'
      base64 -d > "$tmpdir/xz-probe.tar.xz" <<'EOF' || return 1
/Td6WFoAAATm1rRGAgEKACEBHAD3D9Df4Cf/AFpdADoaSqs5jvwE790Olw/t5h1v
cB8tnnBk1fLDEsUrXTgKL9xAywwelypvljjznSCLC4CwoXAVhPgzTTbkLlmEvGp2
JeW9j0Gqp/1ib7ebjwK7bCyx6bx4UBPHAAAAAEBreO+j4v1eAAF2gFAAAAAxhcVk
scRn+wIAAAAABFla
EOF
    fi
    xz_file "$tmpdir/xz-probe.tar.xz" || return 1
    mkdir "$tmpdir/xz-probe-bin" || return 1
    xz_said="$(xz_tar -xvf "$tmpdir/xz-probe.tar.xz" -C "$tmpdir/xz-probe-bin" tirion 2>&1)" || return 1
    one_cli_member "$xz_said" || return 1
    printf '%b' "$xz_bytes" | cmp -s - "$tmpdir/xz-probe-bin/tirion"
  )
}

# Whether $1 is a regular file whose mode lets its owner run it: the mode
# bits alone, which a folder that can't run programs leaves as they are,
# where `test -x` asks the system, which says no there.
runnable_by_mode() {
  [ -f "$1" ] && [ ! -L "$1" ] && [ -n "$(find "$1" -prune -perm -100 2>/dev/null)" ]
}

# Whether the system lets this process run the file $1, as `test -x` asks
# it: on a mount without exec it says no, whatever the file's mode.
system_runs() {
  [ -x "$1" ]
}

# Whether the system refused to run the checked program $1 from the folder
# it is in, as on a mount without exec: runnable by its mode, it said nothing
# of its own ($3 empty), and its run ended with 126 ($2), which POSIX names a
# program found but not run, or the system says it can't be run, as macOS's
# sh, bash 3.2, ends a failed exec with 1. The installer goes by the file,
# not by the status alone.
program_refused_here() {
  [ -z "$3" ] && runnable_by_mode "$1" && { [ "$2" -eq 126 ] || ! system_runs "$1"; }
}

# On Linux, an XZ driver must match the native ELF machine. ARM64 also
# requires a native image for the installed and staged programs.
native_program_matches_platform() {
  native_program="$1"
  case "$PLATFORM_ARTIFACT:${2:-}" in
    tirion-linux-arm64-musl:*) native_machine=b700 ;;
    tirion-linux-x86-64-musl:driver) native_machine=3e00 ;;
    *) return 0 ;;
  esac
  [ -f "$native_program" ] && [ ! -L "$native_program" ] || return 1
  native_header="$(od -An -tx1 -N20 "$native_program" 2>/dev/null | tr -d "$WHITESPACE_CLASS")" || return 1
  case "$native_header" in
    7f454c460201????????????????????????"$native_machine") return 0 ;;
    *) return 1 ;;
  esac
}

# The macOS signature check of the tirion in the folder $1, the CLI a stage
# holds, before anything installs it.
verify_installed_platform_signature() {
  signed_folder="$1"
  [ "$PLATFORM_ARTIFACT" = tirion-macos-arm64 ] || return 0
  require codesign
  signed_binary="$signed_folder/tirion"
  codesign --verify --strict --verbose=2 -R "$MACOS_SIGNING_REQUIREMENT" "$signed_binary" \
    || download_failed "codesign rejected the Apple signature of $signed_binary"
  signature_details="$(codesign --display --verbose=4 "$signed_binary" 2>&1)" \
    || download_failed "codesign could not read the Apple signature of $signed_binary"
  printf '%s\n' "$signature_details" | grep -Fq "$MACOS_SIGNING_AUTHORITY" \
    || download_failed "$signed_binary is not signed by the expected SonarSource Developer ID"
  printf '%s\n' "$signature_details" | grep -Fq "$MACOS_TEAM_IDENTIFIER" \
    || download_failed "$signed_binary is not signed by the expected SonarSource Apple team"
  info "Verified SonarSource Developer ID signatures"
}

# Tirion Desktop, the desktop app, staged beside the CLI from the same
# release, unless --no-app leaves it out,
# for the update to install with it. --app, or the ownership record listing
# it, holds the app part to succeed; otherwise it is best effort, and a run
# that cannot stage the app warns once and stages the CLI alone. A Linux
# system whose C library cannot run the app leaves it out whoever asked, as
# no package changes it, and so stops a run that must stage it
# (desktop_skip_reason). The app is staged only from a package its release's
# desktop manifest names, by its size and SHA-256. Its steps run in a subshell of
# their own, so a failure there is stated in one line, and the run stages the
# CLI alone or stops, as the app part requires (stage_desktop).

desktop_wanted() {
  [ "$NO_APP" -eq 0 ]
}

# Whether the app was asked for: --app now, or by an earlier run, which the
# ownership record keeps.
desktop_explicit() {
  [ "$APP_REQUESTED" -eq 1 ] || [ -n "$DESKTOP_RECORDED_PATH" ]
}

# What became of Tirion Desktop, as an event: $1 the outcome, $2 its release
# after the run, $3 why it was not updated.
emit_app() {
  app_event_outcome="$1"
  app_event_release="${2:-}"
  app_event_reason="${3:-}"
  emit_event app "\"outcome\":\"$app_event_outcome\"${app_event_release:+,\"version\":$(json_quote "$app_event_release")}${app_event_reason:+,\"reason\":$(json_quote "$app_event_reason")}"
}

# A Tirion Desktop this installer did not put in place, and the ownership
# record does not list: on macOS a bundle of the app's identifier in
# ~/Applications or the system's Applications folder, on Linux the app or its
# desktop entry where the installer would put them. The installer never puts
# a second copy beside it. Sets HAND_INSTALLED_DESKTOP to its path.
hand_installed_desktop() {
  HAND_INSTALLED_DESKTOP=""
  [ -z "$DESKTOP_RECORDED_PATH" ] || return 1
  case "$DESKTOP_PLATFORM" in
    macos)
      # The app's bundle was named for its label before it was named
      # Tirion, so a hand-installed copy may still carry that name.
      for hand_candidate in "$HOME/Applications/$DESKTOP_APP_NAME.app" \
          "$HOME/Applications/$DESKTOP_APP_LABEL.app" \
          "${TIRION_DOGFOOD_SYSTEM_APPLICATIONS:-/Applications}/$DESKTOP_APP_NAME.app" \
          "${TIRION_DOGFOOD_SYSTEM_APPLICATIONS:-/Applications}/$DESKTOP_APP_LABEL.app"; do
        [ -e "$hand_candidate" ] || continue
        # A bundle that names another identifier is another app.
        hand_identifier="$(defaults read "$hand_candidate/Contents/Info" CFBundleIdentifier 2>/dev/null || true)"
        [ -z "$hand_identifier" ] || [ "$hand_identifier" = "$DESKTOP_BUNDLE_ID" ] || continue
        HAND_INSTALLED_DESKTOP="$hand_candidate"
        return 0
      done
      ;;
    linux)
      for hand_candidate in "$DESKTOP_TARGET" "$DESKTOP_DATA_HOME/applications/$DESKTOP_APP_ID.desktop"; do
        [ -e "$hand_candidate" ] || [ -L "$hand_candidate" ] || continue
        HAND_INSTALLED_DESKTOP="$hand_candidate"
        return 0
      done
      ;;
    *) ;;
  esac
  return 1
}

# What a system that cannot run the app says, for the reason $1: the warning
# of a run that goes on without the app, DESKTOP_UNSUPPORTED_NOTE, and the
# sentence a run that must install it stops with, DESKTOP_UNSUPPORTED_FAILED.
# --no-app leaves out an app nothing holds, in place of the --app it
# conflicts with; an app the ownership record lists goes only with
# --uninstall --app, as a run never leaves the app the installation holds on
# another build.
desktop_unsupported_words() {
  desktop_unsupported_reason="$1"
  if [ -n "$DESKTOP_RECORDED_PATH" ]; then
    DESKTOP_UNSUPPORTED_NOTE="$DESKTOP_APP_LABEL at $DESKTOP_RECORDED_PATH isn't updated · $desktop_unsupported_reason · remove it with --uninstall --app to update Tirion without it"
    DESKTOP_UNSUPPORTED_FAILED="Couldn't update $DESKTOP_APP_LABEL on this system · $desktop_unsupported_reason · nothing changed · to update Tirion without it, remove it with --uninstall --app, then run this command again"
  elif [ "$APP_REQUESTED" -eq 1 ]; then
    DESKTOP_UNSUPPORTED_NOTE="$DESKTOP_APP_LABEL isn't installed · $desktop_unsupported_reason · use --no-app in place of --app to skip the app without this warning"
    DESKTOP_UNSUPPORTED_FAILED="Couldn't install $DESKTOP_APP_LABEL on this system · $desktop_unsupported_reason · nothing changed · to install Tirion CLI alone, run it again with --no-app in place of --app"
  else
    DESKTOP_UNSUPPORTED_NOTE="$DESKTOP_APP_LABEL isn't installed · $desktop_unsupported_reason · add --no-app to skip the app without this warning"
    DESKTOP_UNSUPPORTED_FAILED="Couldn't install $DESKTOP_APP_LABEL on this system · $desktop_unsupported_reason · nothing changed · to install Tirion CLI alone, run it again with --no-app"
  fi
}

# Whether this system's C library is musl, as its ldd says.
desktop_libc_is_musl() {
  have ldd || return 1
  case "$(ldd --version 2>&1 || true)" in
    *musl*) return 0 ;;
    *) ;;
  esac
  return 1
}

# Whether the dotted version $1 is older than the dotted version $2.
desktop_version_older() {
  older_version="$1"
  newer_version="$2"
  awk -v older="$older_version" -v newer="$newer_version" 'BEGIN {
    count = split(older, a, "."); other = split(newer, b, ".")
    for (i = 1; i <= count || i <= other; i++) {
      if (a[i] + 0 != b[i] + 0) exit !(a[i] + 0 < b[i] + 0)
    }
    exit 1
  }'
}

# Why the app part is left out before anything is downloaded, and what that
# says: DESKTOP_SKIP_REASON, the reason in a few words, empty when the app
# part goes on; DESKTOP_SKIP_NOTE, the warning of a run that goes on without
# the app; DESKTOP_SKIP_FAILED, the sentence a run that must install it
# stops with. The reasons: a copy installed another way, which this
# installer never doubles; a system that cannot run the app, which no
# package changes, with DESKTOP_SKIP_UNSUPPORTED set: on Linux a C library
# that is musl or a glibc older than its packages' floor, on macOS a release
# older than its package's floor or one whose version cannot be read, as
# nothing after the download would find that the app cannot open; or, for
# an app nobody asked for, a Linux session with no display to run it on.
desktop_skip_reason() {
  DESKTOP_SKIP_REASON=""
  DESKTOP_SKIP_NOTE=""
  DESKTOP_SKIP_FAILED=""
  DESKTOP_SKIP_UNSUPPORTED=0
  if hand_installed_desktop; then
    DESKTOP_SKIP_REASON="$DESKTOP_APP_LABEL at $HAND_INSTALLED_DESKTOP wasn't installed by this installer"
    DESKTOP_SKIP_NOTE="$DESKTOP_APP_LABEL at $HAND_INSTALLED_DESKTOP isn't updated · it wasn't installed by this installer · to update it with Tirion, remove it, then run this command again"
    DESKTOP_SKIP_FAILED="Can't install $DESKTOP_APP_LABEL while another installation of it is at $HAND_INSTALLED_DESKTOP · nothing changed · to update it with Tirion, remove it, then run this command again"
    return 0
  fi
  case "$DESKTOP_PLATFORM" in
    linux)
      desktop_glibc_found="$(desktop_glibc_version)"
      if [ -n "$desktop_glibc_found" ]; then
        if desktop_version_older "$desktop_glibc_found" "$DESKTOP_GLIBC_FLOOR"; then
          DESKTOP_SKIP_REASON="it needs glibc $DESKTOP_GLIBC_FLOOR or later, and this system has glibc $desktop_glibc_found"
        fi
      elif desktop_libc_is_musl; then
        DESKTOP_SKIP_REASON="it needs glibc, and this system's C library is musl"
      fi
      ;;
    macos)
      # macOS names a release by its first number: 12.0 is macOS 12.
      desktop_macos_needed="macOS ${DESKTOP_MACOS_FLOOR%.0} or later"
      desktop_macos_found="$(desktop_macos_version)"
      if [ -z "$desktop_macos_found" ]; then
        DESKTOP_SKIP_REASON="it needs $desktop_macos_needed, and this system's version of macOS couldn't be read"
      elif desktop_version_older "$desktop_macos_found" "$DESKTOP_MACOS_FLOOR"; then
        DESKTOP_SKIP_REASON="it needs $desktop_macos_needed, and this system has macOS $desktop_macos_found"
      fi
      ;;
    *) ;;
  esac
  if [ -n "$DESKTOP_SKIP_REASON" ]; then
    desktop_unsupported_words "$DESKTOP_SKIP_REASON"
    DESKTOP_SKIP_NOTE="$DESKTOP_UNSUPPORTED_NOTE"
    DESKTOP_SKIP_FAILED="$DESKTOP_UNSUPPORTED_FAILED"
    DESKTOP_SKIP_UNSUPPORTED=1
    return 0
  fi
  desktop_explicit && return 0
  if [ "$DESKTOP_PLATFORM" = linux ] && [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    DESKTOP_SKIP_REASON="this session has no graphical display"
    DESKTOP_SKIP_NOTE="$DESKTOP_APP_LABEL isn't installed · this session has no graphical display · to install it, run this command again from a desktop session"
    DESKTOP_SKIP_FAILED="Couldn't install $DESKTOP_APP_LABEL without a graphical display · nothing changed · run this command again from a desktop session"
  fi
}

# The app the ownership record lists, if any.
read_desktop_record() {
  DESKTOP_RECORDED_SHA256=""
  DESKTOP_RECORDED_VERSION=""
  DESKTOP_RECORDED_PATH=""
  DESKTOP_RECORDED_DATA=""
  [ -f "$DOGFOOD_INSTALL_RECORD" ] || return 0
  [ "$(sed -n '1p' "$DOGFOOD_INSTALL_RECORD")" = "$DOGFOOD_MANAGED_HEADER" ] || return 0
  DESKTOP_RECORDED_SHA256="$(sed -n 's/^tirion-desktop=//p' "$DOGFOOD_INSTALL_RECORD" | head -n 1)"
  DESKTOP_RECORDED_VERSION="$(sed -n 's/^tirion-desktop-version=//p' "$DOGFOOD_INSTALL_RECORD" | head -n 1)"
  DESKTOP_RECORDED_PATH="$(sed -n 's/^tirion-desktop-path=//p' "$DOGFOOD_INSTALL_RECORD" | head -n 1)"
  DESKTOP_RECORDED_DATA="$(sed -n 's/^tirion-desktop-data=//p' "$DOGFOOD_INSTALL_RECORD" | head -n 1)"
}

# Where the app goes on this platform: macOS's ~/Applications, as the CLI's
# own folder is the person's, or beside the CLI on Linux, with its desktop
# entry and icons in the person's data folder.
desktop_layout() {
  case "$(uname -s)" in
    Darwin)
      DESKTOP_PLATFORM=macos
      DESKTOP_ARCH=aarch64
      DESKTOP_PACKAGE_ARCH=arm64
      DESKTOP_TARGET="${DESKTOP_RECORDED_PATH:-$HOME/Applications/$DESKTOP_APP_NAME.app}"
      DESKTOP_EXECUTABLE="$DESKTOP_TARGET/Contents/MacOS/tirion-desktop"
      DESKTOP_DATA_HOME=""
      ;;
    *)
      DESKTOP_PLATFORM=linux
      case "$(machine_arch)" in
        arm64|aarch64) DESKTOP_ARCH=aarch64; DESKTOP_PACKAGE_ARCH=arm64 ;;
        *) DESKTOP_ARCH=x86_64; DESKTOP_PACKAGE_ARCH=x86_64 ;;
      esac
      DESKTOP_TARGET="${DESKTOP_RECORDED_PATH:-$INSTALL_DIR/tirion-desktop}"
      DESKTOP_EXECUTABLE="$DESKTOP_TARGET"
      if [ -n "$DESKTOP_RECORDED_DATA" ]; then
        DESKTOP_DATA_HOME="$DESKTOP_RECORDED_DATA"
      else
        case "${XDG_DATA_HOME:-}" in
          /*) DESKTOP_DATA_HOME="$XDG_DATA_HOME" ;;
          *) DESKTOP_DATA_HOME="$HOME/.local/share" ;;
        esac
      fi
      ;;
  esac
}

# Writes a value the subshell found for the run to read once it ends.
desktop_state() {
  printf '%s=%s\n' "$1" "$2" >> "$DESKTOP_STATE"
}

desktop_state_value() {
  desktop_state_key="$1"
  [ -f "$DESKTOP_STATE" ] || return 0
  sed -n "s/^$desktop_state_key=//p" "$DESKTOP_STATE" | tail -n 1
}

# Ends the subshell with the app part's failure: $1 its raw cause, in one
# line, and $2 what failed where the run words it apart from a failed lookup,
# download or check (desktop_failure_words): none, libraries or glibc; room,
# where $1 says in words that the temporary folder could not take the
# download; or changed, unwritable or unreadable, the kind of an unpack that
# failed (unpack_failure).
desktop_fail() {
  desktop_failure="$1"
  desktop_failure_class="${2:-}"
  desktop_state failure "$desktop_failure"
  [ -z "$desktop_failure_class" ] || desktop_state class "$desktop_failure_class"
  exit 1
}

# Ends the subshell with a GitHub request of the app part that failed, $1
# saying what it could not read, and GitHub's answer beside it. The request's
# kind goes to the run as the subshell ends (desktop_part_ended). A download
# its client could not write is the run's temporary folder's, as a download
# that would not fit there is (require_download_room).
desktop_request_failed() {
  desktop_request="$1"
  describe_github_failure
  case "$GITHUB_FAILURE_KIND" in
    credential|access|rate|network|server) FAILURE_KIND="$GITHUB_FAILURE_KIND" ;;
    disk) desktop_fail "$(download_unsaved_clause)" room ;;
    *) ;;
  esac
  desktop_fail "$desktop_request: $GITHUB_FAILURE_REASON"
}

# Ends the subshell where the unpack of the checked package desktop_package
# by the tool $1, which said $2 and ended with the status $3, failed; $4 and
# on read the whole package with a tool that writes nothing
# (unpack_failure). The tool goes to the run, which words the failure.
desktop_unpack_failed() {
  desktop_unpack_tool="$1"
  unpack_failure "$desktop_package" "$DESKTOP_SHA256" "$@"
  desktop_state unpack-tool "$desktop_unpack_tool"
  desktop_fail "$UNPACK_SAID" "$UNPACK_KIND"
}

# What the app part's subshell leaves for the run as it ends: the kind of a
# GitHub request that stopped it, as desktop_request_failed or
# github_request_failed set it, which says how to go on.
desktop_part_ended() {
  [ "$FAILURE_KIND" = installer ] || desktop_state kind "$FAILURE_KIND"
}

# The processes of the installed app, by id: on macOS those whose program is
# the app's executable (desktop_macos_processes), on Linux those whose
# executable it is. Fails where ps cannot list what runs, which is never
# taken as the app being gone.
desktop_running_pids() {
  case "$DESKTOP_PLATFORM" in
    macos)
      desktop_macos_listing="$(desktop_macos_processes)" || return 1
      printf '%s\n' "$desktop_macos_listing" | awk '$2 == "app" { print $1 }'
      ;;
    linux)
      for desktop_proc in /proc/[0-9]*; do
        desktop_process_runs_the_app "${desktop_proc#/proc/}" && printf '%s\n' "${desktop_proc#/proc/}"
      done
      ;;
    *) ;;
  esac
  return 0
}

# The processes that run the installed app on macOS, one `<pid> app` a line,
# and those that may, one `<pid> unplaced` a line. ps names a process by the
# path it was started by, which for the app as macOS starts it is its
# executable's, its folders' links resolved or not. One that ps names by
# the executable's name alone, as one started by that word, and whose user
# is the app's owner or the one this run runs as (removal_owner_uid), is
# placed by the program lsof names for it: it is the app where that is the
# app's executable, and may be while lsof names none and it still runs. One
# that has ended and waits to be reaped is neither (process_has_ended).
# Fails where ps cannot list what runs.
desktop_macos_processes() {
  desktop_listing="$(ps -axo pid=,uid=,comm= 2>/dev/null)" || return 1
  desktop_resolved="$DESKTOP_EXECUTABLE"
  if desktop_folder="$(cd "$(dirname "$DESKTOP_EXECUTABLE")" 2>/dev/null && env pwd -P)"; then
    desktop_resolved="$desktop_folder/$(basename "$DESKTOP_EXECUTABLE")"
  fi
  desktop_by_name="$(
    printf '%s\n' "$desktop_listing" | awk -v exe="$DESKTOP_EXECUTABLE" -v resolved="$desktop_resolved" \
        -v owner="$(removal_owner_uid "$DESKTOP_TARGET")" -v runner="$(id -u 2>/dev/null)" \
        -v name="$(basename "$DESKTOP_EXECUTABLE")" '
      $1 ~ /^[0-9]+$/ {
        pid = $1
        uid = $2
        sub(/^[ \t]*[0-9]+[ \t]+[0-9]+[ \t]+/, "")
        if ($0 == exe || $0 == resolved) print pid, "app"
        else if ((uid == owner || uid == runner) && $0 !~ /^\// \
            && ($0 == name || substr($0, length($0) - length(name)) == "/" name)) print pid, "name"
      }'
  )"
  for desktop_app_pid in $(printf '%s\n' "$desktop_by_name" | awk '$2 == "app" { print $1 }'); do
    process_has_ended "$desktop_app_pid" || printf '%s app\n' "$desktop_app_pid"
  done
  desktop_named_pids="$(printf '%s\n' "$desktop_by_name" | awk '$2 == "name" { printf "%s%s", sep, $1; sep = "," }')"
  [ -n "$desktop_named_pids" ] || return 0
  desktop_lsof="$(command -v lsof 2>/dev/null)" || desktop_lsof=/usr/sbin/lsof
  desktop_programs="$(
    { "$desktop_lsof" -a -p "$desktop_named_pids" -d txt -Fn 2>/dev/null || true; } \
      | awk '
          /^p[0-9]+$/ { pid = substr($0, 2); next }
          /^n/ && pid != "" { print pid, substr($0, 2); pid = "" }
        '
  )"
  for desktop_named_pid in $(printf '%s' "$desktop_named_pids" | tr ',' ' '); do
    desktop_program="$(printf '%s\n' "$desktop_programs" | awk -v pid="$desktop_named_pid" '$1 == pid { sub(/^[0-9]+ /, ""); print; exit }')"
    if [ -z "$desktop_program" ]; then
      kill -0 "$desktop_named_pid" 2>/dev/null || continue
      ! process_has_ended "$desktop_named_pid" || continue
      printf '%s unplaced\n' "$desktop_named_pid"
    elif [ "$desktop_program" = "$desktop_resolved" ] || [ "$desktop_program" = "$DESKTOP_EXECUTABLE" ]; then
      printf '%s app\n' "$desktop_named_pid"
    fi
  done
}

# The processes that may run the installed app, as `<name> (pid <id>)`: on
# Linux those of the app's owner or of the user this run runs as, either of
# whom may be running it, as the installation's look counts them
# (installation_processes), named as its executable is, in the fifteen
# characters Linux keeps, while /proc names no executable for them, as for a
# process that denies its inspection, and on macOS those its look-up cannot
# place (desktop_macos_processes). One may be the app, which would go from
# under it, so none is taken as absent; none is quit, as none is proven the
# app. Fails where ps cannot list what runs.
desktop_unplaced_processes() {
  if [ "$DESKTOP_PLATFORM" = macos ]; then
    desktop_macos_listing="$(desktop_macos_processes)" || return 1
    printf '%s\n' "$desktop_macos_listing" | awk -v name="$(basename "$DESKTOP_EXECUTABLE")" '
      $2 == "unplaced" { printf "%s%s (pid %s)", sep, name, $1; sep = ", " }'
    return 0
  fi
  [ "$DESKTOP_PLATFORM" = linux ] || return 0
  desktop_name="$(basename "$DESKTOP_EXECUTABLE")"
  desktop_short="$(printf '%s' "$desktop_name" | cut -c1-15)"
  desktop_owner="$(removal_owner_uid "$DESKTOP_TARGET")"
  desktop_runner="$(id -u 2>/dev/null)"
  for desktop_proc in /proc/[0-9]*; do
    ! readlink "$desktop_proc/exe" >/dev/null 2>&1 || continue
    ! process_has_ended "${desktop_proc#/proc/}" || continue
    desktop_proc_user="$(awk '/^Uid:/ { print $3; exit }' "$desktop_proc/status" 2>/dev/null)" || desktop_proc_user=""
    case "$desktop_proc_user" in
      '') continue ;;
      "$desktop_owner"|"$desktop_runner") ;;
      *) continue ;;
    esac
    [ "$(sed -n 's/^Name:[[:space:]]*//p' "$desktop_proc/status" 2>/dev/null)" = "$desktop_short" ] || continue
    printf '%s (pid %s)\n' "$desktop_name" "${desktop_proc#/proc/}"
  done | awk 'NR > 1 { printf ", " } { printf "%s", $0 }'
}

# Whether the process $1 runs the recorded app on Linux: /proc names its
# executable by its resolved path, which an install folder named through a
# link or `..` spells otherwise, and as deleted once it was replaced.
desktop_process_runs_the_app() {
  if [ -z "${DESKTOP_RESOLVED_EXECUTABLE:-}" ]; then
    DESKTOP_RESOLVED_EXECUTABLE="$DESKTOP_EXECUTABLE"
    if desktop_folder="$(cd "$(dirname "$DESKTOP_EXECUTABLE")" 2>/dev/null && pwd -P)"; then
      DESKTOP_RESOLVED_EXECUTABLE="$desktop_folder/$(basename "$DESKTOP_EXECUTABLE")"
    fi
  fi
  desktop_proc_exe="$(readlink "/proc/$1/exe" 2>/dev/null)" || return 1
  case "$desktop_proc_exe" in
    "$DESKTOP_EXECUTABLE"|"$DESKTOP_EXECUTABLE (deleted)"|"$DESKTOP_RESOLVED_EXECUTABLE"|"$DESKTOP_RESOLVED_EXECUTABLE (deleted)")
      return 0
      ;;
    *) return 1 ;;
  esac
}

# When the process $1 started on Linux, as the clock ticks from the boot that
# /proc/<pid>/stat keeps in its 22nd field, which no process that later takes
# the same pid has; nothing once it is gone. The fields are counted after the
# command's name, which may hold spaces and parentheses.
process_start_ticks() {
  ticks_pid="$1"
  sed -n 's/^.*) //p' "/proc/$ticks_pid/stat" 2>/dev/null | awk '{ print $20 }'
}

# The app's processes on Linux by their identity, one `<pid>:<start>` a line,
# read as they are found, so a signal goes only to a process that is still
# the one found (request_desktop_quit).
desktop_running_identities() {
  for desktop_identity_pid in $(desktop_running_pids); do
    desktop_identity_start="$(process_start_ticks "$desktop_identity_pid")"
    [ -z "$desktop_identity_start" ] || printf '%s:%s\n' "$desktop_identity_pid" "$desktop_identity_start"
  done
}

# Asks the app to quit as a person does, which keeps its drafts and windows:
# on macOS the quit a Dock menu sends, by the app's bundle identifier, and on
# Linux SIGTERM, which the app takes as its own Quit, to each of its
# processes $1 names by its identity (desktop_running_identities). Nothing
# is killed. Fails with the reason in DESKTOP_QUIT_REFUSED when the ask could
# not be sent.
request_desktop_quit() {
  desktop_quit_identities="$1"
  DESKTOP_QUIT_REFUSED=""
  case "$DESKTOP_PLATFORM" in
    macos)
      if ! desktop_quit_output="$(osascript -e "tell application id \"$DESKTOP_BUNDLE_ID\" to quit" 2>&1)"; then
        DESKTOP_QUIT_REFUSED="$(printf '%s' "$desktop_quit_output" | tail -n 1)"
        DESKTOP_QUIT_REFUSED="osascript could not ask it${DESKTOP_QUIT_REFUSED:+: $DESKTOP_QUIT_REFUSED}"
        return 1
      fi
      ;;
    linux)
      # Each process is the one found, by its start and its executable,
      # right before its signal: one that ended meanwhile, whose pid another
      # program may have now, is left alone, as an app that quit.
      [ -n "$desktop_quit_identities" ] || return 0
      desktop_quit_sent=0
      desktop_quit_gone=0
      for desktop_quit_identity in $desktop_quit_identities; do
        desktop_quit_pid="${desktop_quit_identity%%:*}"
        if [ "$(process_start_ticks "$desktop_quit_pid")" != "${desktop_quit_identity#*:}" ] \
            || ! desktop_process_runs_the_app "$desktop_quit_pid"; then
          desktop_quit_gone=1
          continue
        fi
        if kill -TERM "$desktop_quit_pid" 2>/dev/null; then desktop_quit_sent=1; fi
      done
      if [ "$desktop_quit_sent" -eq 0 ] && [ "$desktop_quit_gone" -eq 0 ]; then
        DESKTOP_QUIT_REFUSED="its process took no signal from this user"
        return 1
      fi
      ;;
    *) ;;
  esac
}

# Waits for the app to end, its processes gone, however long that takes,
# saying once what it waits for: nothing is removed before it ends, so a run
# ended meanwhile, by the person's ctrl+c (quit_desktop_for_removal) or from
# outside, leaves everything in place.
wait_for_desktop_exit() {
  desktop_waiting_said=0
  while :; do
    desktop_waiting_pids="$(desktop_running_pids)" || desktop_lookup_failed
    if [ -z "$desktop_waiting_pids" ]; then
      desktop_unplaced="$(desktop_unplaced_processes)" || desktop_lookup_failed
      [ -z "$desktop_unplaced" ] || desktop_maybe_running "$desktop_unplaced"
      return 0
    fi
    if [ "$desktop_waiting_said" -eq 0 ]; then
      if has_controlling_terminal; then
        info "Waiting for $DESKTOP_APP_LABEL to quit · it may be asking you a question in its window · ctrl+c stops this run, and nothing was removed"
      else
        info "Waiting for $DESKTOP_APP_LABEL to quit · it may be asking a question in its window · ending this run removes nothing"
      fi
      desktop_waiting_said=1
    fi
    sleep 1
  done
}

# Ends the app part's subshell where the look at what runs failed, which is
# never taken as the app being gone. The cause is spelled out, not read from
# PS_LIST_FAILED_DETAIL, as the app part's functions also run on their own,
# without the installer's constants.
desktop_lookup_failed() {
  desktop_state cause "ps could not list the processes that run"
  desktop_fail "Couldn't check whether $DESKTOP_APP_LABEL runs · nothing was removed · run this command again"
}

# Ends the app part's subshell while processes that may run the app, $1
# naming them (desktop_unplaced_processes), run.
desktop_maybe_running() {
  desktop_fail "Can't remove $DESKTOP_APP_LABEL while these may be running it: $1 · nothing was removed · close them, then run this command again"
}

# Leaves the installed app free to remove: at once when it does not run;
# after quitting it with --quit-app; on a terminal after asking. A run that
# cannot ask, and a person who keeps the app, stop the uninstall before it
# removes anything, with the words of that stop as the failure, and what
# would not take the ask to quit as its cause.
settle_running_desktop() {
  desktop_unplaced="$(desktop_unplaced_processes)" || desktop_lookup_failed
  [ -z "$desktop_unplaced" ] || desktop_maybe_running "$desktop_unplaced"
  desktop_pids="$(desktop_running_pids)" || desktop_lookup_failed
  [ -n "$desktop_pids" ] || return 0
  if [ "$QUIT_APP" -eq 1 ]; then
    emit_step app_quit "Quitting $DESKTOP_APP_LABEL"
    info "Quitting $DESKTOP_APP_LABEL"
    if ! request_desktop_quit "$(desktop_running_identities)"; then
      desktop_state cause "$DESKTOP_QUIT_REFUSED"
      desktop_fail "Couldn't quit $DESKTOP_APP_LABEL to remove it · nothing was removed · quit it yourself, then run this command again"
    fi
    wait_for_desktop_exit
    return 0
  fi
  if ! has_controlling_terminal; then
    desktop_fail "Can't remove $DESKTOP_APP_LABEL while it runs · nothing was removed · run this command again with --quit-app"
  fi
  desktop_quit_failed=0
  while :; do
    if [ "$desktop_quit_failed" -eq 0 ]; then
      write_install_prompt \
        "$DESKTOP_APP_LABEL is running. Quitting it keeps your drafts and windows; your sessions keep running in the background service." \
        "[q] Quit $DESKTOP_APP_LABEL and continue (Enter/default)" \
        '[n] Keep it running and stop the uninstall' \
        '[c] Check again after quitting it yourself'
    else
      write_install_prompt \
        '[c] Check again after answering it or quitting the app yourself' \
        '[n] Keep it running and stop the uninstall'
    fi
    read_install_choice
    case "$install_choice" in
      q|Q|'')
        if [ "$desktop_quit_failed" -eq 1 ]; then
          [ -n "$install_choice" ] || continue
          write_install_prompt 'Choose c or n'
          continue
        fi
        # The processes are those running as the person answers.
        if request_desktop_quit "$(desktop_running_identities)"; then
          wait_for_desktop_exit
          return 0
        fi
        write_install_prompt "$DESKTOP_APP_LABEL could not be asked to quit ($DESKTOP_QUIT_REFUSED); quit it yourself."
        desktop_quit_failed=1
        ;;
      n|N) desktop_fail "Can't remove $DESKTOP_APP_LABEL while you keep it running · nothing was removed · quit it, then run this command again" ;;
      c|C) ;;
      *) write_install_prompt 'Choose one of the listed options' ;;
    esac
    desktop_pids="$(desktop_running_pids)" || desktop_lookup_failed
    if [ -z "$desktop_pids" ]; then
      desktop_unplaced="$(desktop_unplaced_processes)" || desktop_lookup_failed
      [ -z "$desktop_unplaced" ] || desktop_maybe_running "$desktop_unplaced"
      return 0
    fi
  done
}

# Drops, in the subshell that starts a process whose environment outlives
# the run, the variables that name this run alone: the ones `tirion update
# install` drives the installer with, and the folder a job of Tirion's CI
# keeps GitHub's answers in. The stage, which records the environment the
# update's processes start with, keeps none.
forget_dogfood_run_environment() {
  unset TIRION_DOGFOOD_DRIVER TIRION_DOGFOOD_EVENTS_FILE TIRION_DOGFOOD_INSTALL_DIR \
    TIRION_DOGFOOD_PROMOTED_COMMIT TIRION_DOGFOOD_TEST_GITHUB_CACHE
}

# Tirion Desktop of the release this run installs, as select_release_desktop
# finds it.
select_desktop_build() {
  case "$DESKTOP_PLATFORM" in
    macos) DESKTOP_XZ_FILE="${XZ_ARCHIVE:+Tirion-Desktop-$version-macos-arm64.tar.xz}" ;;
    linux) DESKTOP_XZ_FILE="${XZ_ARCHIVE:+tirion-desktop-$version-linux-$DESKTOP_PACKAGE_ARCH.tar.xz}" ;;
  esac
    select_release_desktop
    return 0
}

# Read the distribution identifiers as data, without evaluating shell code.
desktop_linux_package_family() {
  desktop_os_release="${1:-/etc/os-release}"
  [ -e "$desktop_os_release" ] || desktop_os_release="${2:-/usr/lib/os-release}"
  [ -r "$desktop_os_release" ] || return 0
  awk -F= '
    $1 == "ID" || $1 == "ID_LIKE" {
      value = substr($0, index($0, "=") + 1)
      gsub(/^[\042\047]|[\042\047]$/, "", value)
      if ($1 == "ID") id = value
      else like = value
    }
    END {
      count = split(id " " like, ids, /[ \t]+/)
      for (i = 1; i <= count; i++) {
        if (ids[i] == "ubuntu" || ids[i] == "debian") { print "debian"; exit }
        if (ids[i] == "fedora") { print "fedora"; exit }
      }
    }
  ' "$desktop_os_release"
}

# The package of this distribution's family that provides the library $1,
# where the mapping is known; nothing otherwise.
desktop_library_package() {
  desktop_library_name="$1"
  desktop_package_family="$2"
  case "$desktop_library_name" in
    libc.so.6|libm.so.6|libdl.so.2|libpthread.so.0|librt.so.1) set -- libc6 glibc ;;
    libgcc_s.so.1) set -- libgcc-s1 libgcc ;;
    libxcb.so.1) set -- libxcb1 libxcb ;;
    libxcb-xkb.so.1) set -- libxcb-xkb1 libxcb ;;
    libxkbcommon.so.0) set -- libxkbcommon0 libxkbcommon ;;
    libxkbcommon-x11.so.0) set -- libxkbcommon-x11-0 libxkbcommon-x11 ;;
    libwayland-client.so.0) set -- libwayland-client0 libwayland-client ;;
    libwayland-egl.so.1) set -- libwayland-egl1 libwayland-egl ;;
    libvulkan.so.1) set -- libvulkan1 vulkan-loader ;;
    libEGL.so.1) set -- libegl1 mesa-libEGL ;;
    libfontconfig.so.1) set -- libfontconfig1 fontconfig ;;
    libasound.so.2) set -- "libasound2t64 or libasound2" alsa-lib ;;
    libfreetype.so.6) set -- libfreetype6 freetype ;;
    libX11.so.6) set -- libx11-6 libX11 ;;
    libX11-xcb.so.1) set -- libx11-xcb1 libX11-xcb ;;
    libz.so.1) set -- zlib1g zlib ;;
    *) return 0 ;;
  esac
  desktop_debian_package="$1"
  desktop_fedora_package="$2"
  case "$desktop_package_family" in
    debian) printf '%s' "$desktop_debian_package" ;;
    fedora) printf '%s' "$desktop_fedora_package" ;;
    *) ;;
  esac
}

# The system's glibc version, as getconf names it; empty where it cannot.
desktop_glibc_version() {
  desktop_libc="$(getconf GNU_LIBC_VERSION 2>/dev/null || true)"
  case "$desktop_libc" in
    "glibc "[0-9]*) printf '%s' "${desktop_libc#glibc }" ;;
    *) ;;
  esac
}

# The system's macOS version, as sw_vers names it, dotted numbers alone;
# empty where it cannot. SYSTEM_VERSION_COMPAT=1, which a person may set for
# an old program, has macOS 11 answer 10.16, so it is turned off.
desktop_macos_version() {
  desktop_macos="$( (SYSTEM_VERSION_COMPAT=0 sw_vers -productVersion) 2>/dev/null | tr -d "$WHITESPACE_CLASS")"
  case "$desktop_macos" in
    ''|*[!0-9.]*|.*|*.|*..*) ;;
    *) printf '%s' "$desktop_macos" ;;
  esac
}

# Check linked libraries on every display, including older builds that
# link the X11 keyboard library. glibc's ldd prints the loader's errors: one it
# cannot find reads "libfoo.so.1 => not found", and one older than the app's
# symbols need "<app>: <library path>: version `<version>' not found
# (required by <app>)". A glibc too old is the system's release, which no
# package changes: the skip before the download catches one older than the
# packages' floor, and this one a build that needs more, as an exact older
# version may. Without ldd the app goes on unchecked, which a warning says.
check_desktop_libraries() {
  if ! have ldd; then
    warning "The libraries $DESKTOP_APP_LABEL needs aren't checked · ldd isn't installed · install ldd to have the next update check them" app
    return 0
  fi
  desktop_ldd="$(ldd "$1" 2>/dev/null || true)"
  desktop_glibc_needed="$(printf '%s\n' "$desktop_ldd" | awk '
    match($0, /: version .GLIBC_[0-9.]+. not found \(required by /) {
      version = substr($0, RSTART + length(": version ") + 1 + length("GLIBC_"))
      sub(/[^0-9.].*/, "", version)
      split(version, part, ".")
      for (i = 1; i in part || i in best; i++) {
        if (part[i] + 0 == best[i] + 0) continue
        if (part[i] + 0 > best[i] + 0) { split(version, best, "."); newest = version }
        break
      }
    }
    END { if (newest != "") print newest }
  ')"
  if [ -n "$desktop_glibc_needed" ]; then
    desktop_glibc_found="$(desktop_glibc_version)"
    desktop_fail "it needs glibc $desktop_glibc_needed or later${desktop_glibc_found:+, and this system has glibc $desktop_glibc_found}" glibc
  fi
  # Another library older than the app needs is named by its file name, as
  # its package's update provides the version.
  desktop_missing="$(printf '%s\n' "$desktop_ldd" | awk '
    $2 == "=>" && $3 == "not" && $4 == "found" { print $1; next }
    match($0, /: version .[^ ]+. not found \(required by /) {
      library = substr($0, 1, RSTART - 1)
      sub(/.*[:\/ ]/, "", library)
      if (library != "") print library
    }
  ')"
  desktop_ldconfig=""
  if have ldconfig; then
    desktop_ldconfig=ldconfig
  elif [ -x /sbin/ldconfig ]; then
    desktop_ldconfig=/sbin/ldconfig
  elif [ -x /usr/sbin/ldconfig ]; then
    desktop_ldconfig=/usr/sbin/ldconfig
  fi
  if [ -n "$desktop_ldconfig" ]; then
    desktop_cached="$("$desktop_ldconfig" -p 2>/dev/null || true)"
    set -- libvulkan.so.1 libEGL.so.1
    # Check the libraries loaded by the selected display backend. GPUI
    # prefers native Wayland even when XWayland also sets DISPLAY.
    if [ -z "${ZED_HEADLESS+x}" ]; then
      if [ -n "${WAYLAND_DISPLAY:-}" ]; then
        set -- "$@" libwayland-client.so.0 libwayland-egl.so.1
      elif [ -n "${DISPLAY:-}" ]; then
        set -- "$@" libxkbcommon-x11.so.0
      fi
    fi
    for desktop_loaded do
      printf '%s\n' "$desktop_cached" | grep -qF "$desktop_loaded" \
        || desktop_missing="$desktop_missing $desktop_loaded"
    done
  fi
  desktop_missing="$(printf '%s\n' "$desktop_missing" | awk '{
    for (i = 1; i <= NF; i++) if (!seen[$i]++) { printf "%s%s", separator, $i; separator = " " }
  }')"
  [ -n "$desktop_missing" ] || return 0
  desktop_state missing-libraries "$desktop_missing"
  desktop_fail 'required system libraries are missing' libraries
}

# Checks that the macOS app at $1 carries SonarSource's Developer ID
# signature, as the CLI's executables do.
verify_desktop_signature() {
  signed_desktop_app="$1"
  codesign --verify --strict --deep -R "$MACOS_SIGNING_REQUIREMENT" "$signed_desktop_app" > /dev/null 2>&1 \
    || desktop_fail "$DESKTOP_APP_LABEL's Apple signature does not verify"
  desktop_signature="$(codesign --display --verbose=4 "$signed_desktop_app" 2>&1)" \
    || desktop_fail "could not inspect $DESKTOP_APP_LABEL's Apple signature"
  printf '%s\n' "$desktop_signature" | grep -Fq "$MACOS_SIGNING_AUTHORITY" \
    || desktop_fail "$DESKTOP_APP_LABEL is not signed by the expected SonarSource Developer ID"
  printf '%s\n' "$desktop_signature" | grep -Fq "$MACOS_TEAM_IDENTIFIER" \
    || desktop_fail "$DESKTOP_APP_LABEL is not signed by the expected SonarSource Apple team"
}

# Sets MACOS_PACKAGE_APP to the app the macOS package unpacked at $1 holds:
# the one bundle at its top, whatever its name, since a release may come
# from a commit that named its bundle otherwise. The install names it
# $DESKTOP_APP_NAME.app all the same.
find_macos_package_app() {
  set -- "$1"/*.app
  if [ "$#" -ne 1 ] || [ ! -d "$1" ] || [ -L "$1" ]; then
    desktop_fail "$DESKTOP_FILE holds no $DESKTOP_APP_NAME.app"
  fi
  MACOS_PACKAGE_APP="$1"
}

# Tells Launch Services about the app at DESKTOP_TARGET with the lsregister
# option $1: -u once it is gone, so tirion:// links stop naming it.
register_desktop() {
  lsregister_option="$1"
  desktop_lsregister="$(command -v lsregister 2>/dev/null)" \
    || desktop_lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  if [ -x "$desktop_lsregister" ]; then
    "$desktop_lsregister" "$lsregister_option" "$DESKTOP_TARGET" > /dev/null 2>&1 || true
  fi
}

# The size of the app's download, as a note for a download line: the
# desktop manifest's. Nothing without a size.
desktop_size_note() {
    desktop_noted_size="$DESKTOP_SIZE"
  case "$desktop_noted_size" in
    ''|0|*[!0-9]*) ;;
    *) printf ' (%s)' "$(format_download_bytes "$desktop_noted_size")" ;;
  esac
}

# The raw cause of the app part's failure: the line its subshell stated,
# else the cause line or the last error it printed.
desktop_failure_reason() {
  desktop_reason="$(desktop_state_value failure)"
  if [ -z "$desktop_reason" ] && [ -f "$tmpdir/desktop-error" ]; then
    desktop_reason="$(sed -n "s/^$SCRIPT_NAME: cause: //p" "$tmpdir/desktop-error" | tail -n 1)"
    [ -n "$desktop_reason" ] \
      || desktop_reason="$(sed -n "s/^$SCRIPT_NAME: //p" "$tmpdir/desktop-error" | tail -n 1)"
  fi
  printf '%s' "${desktop_reason:-the steps of $DESKTOP_APP_LABEL stopped without saying why}"
}

# The libraries the app lacks, each with the package that provides it on
# this distribution's family where that is known.
desktop_missing_libraries_named() {
  desktop_family="$(desktop_linux_package_family)"
  desktop_named=""
  for desktop_library in $(desktop_state_value missing-libraries); do
    desktop_package="$(desktop_library_package "$desktop_library" "$desktop_family")"
    desktop_named="${desktop_named:+$desktop_named, }$desktop_library${desktop_package:+ ($desktop_package)}"
  done
  printf '%s' "$desktop_named"
}

# The way on after a GitHub request of the kind $1 stopped the app part: sign
# in again, wait for the rate limit, check the connection, or run the
# command again, as the terminal's update says it (update_words.rs, W-D17).
desktop_retry_step() {
  case "$1" in
    rate) printf '%s' "run this command again once GitHub's rate limit resets" ;;
    network) printf '%s' 'check your connection, then run this command again' ;;
    *) printf '%s' "$RETRY_STEP" ;;
  esac
}

# What the app part's failure says, once its subshell ended: DESKTOP_FAILED,
# the sentence a run that must install the app stops with; DESKTOP_NOTE, the
# warning of a run nobody asked for the app in, which goes on without it;
# DESKTOP_CAUSE, the raw cause beside either, empty where the sentence says
# it all; and DESKTOP_FAILED_KIND, what stopped it. A lookup that failed is
# told apart from one that found no build, and both from a build that could
# not be downloaded and checked or cannot run here, a download the run's
# temporary folder had no room for, and a package that passed its checks
# but could not be unpacked, as unpack_failure tells why.
desktop_failure_words() {
  DESKTOP_CAUSE="$(desktop_failure_reason)"
  DESKTOP_FAILED_KIND="$(desktop_state_value kind)"
  DESKTOP_FAILED_KIND="${DESKTOP_FAILED_KIND:-installer}"
  desktop_retry="$(desktop_retry_step "$DESKTOP_FAILED_KIND")"
  desktop_verb=install
  [ -z "$DESKTOP_RECORDED_PATH" ] || desktop_verb=update
  case "$(desktop_state_value class):$(desktop_state_value phase)" in
    none:*)
        desktop_none="Tirion $version publishes no package of it for this platform"
      desktop_later='run this command again once a newer Tirion version is published'
      DESKTOP_NOTE="$DESKTOP_APP_LABEL isn't installed · $desktop_none · $desktop_later"
      if [ -z "$DESKTOP_RECORDED_PATH" ] && [ "$APP_REQUESTED" -eq 1 ]; then
        desktop_later='to install Tirion CLI alone, run it again without --app'
      fi
      DESKTOP_FAILED="Couldn't $desktop_verb $DESKTOP_APP_LABEL · $desktop_none · nothing changed · $desktop_later"
      ;;
    libraries:*)
      desktop_install_libraries="install $(desktop_missing_libraries_named), then run this command again"
      DESKTOP_FAILED="Couldn't $desktop_verb $DESKTOP_APP_LABEL without the libraries it needs · nothing changed · $desktop_install_libraries"
      DESKTOP_NOTE="$DESKTOP_APP_LABEL isn't installed · this system lacks libraries it needs · $desktop_install_libraries"
      DESKTOP_CAUSE=""
      ;;
    glibc:*)
      desktop_unsupported_words "$DESKTOP_CAUSE"
      DESKTOP_FAILED="$DESKTOP_UNSUPPORTED_FAILED"
      DESKTOP_NOTE="$DESKTOP_UNSUPPORTED_NOTE"
      DESKTOP_CAUSE=""
      ;;
    room:*)
      desktop_selected="$(desktop_state_value selected)"
      DESKTOP_FAILED="Couldn't download $DESKTOP_APP_LABEL${desktop_selected:+ $desktop_selected} · nothing changed · $DESKTOP_CAUSE · $(temporary_room_step)"
      DESKTOP_NOTE="$DESKTOP_APP_LABEL isn't installed · $DESKTOP_CAUSE · $(temporary_room_step)"
      DESKTOP_CAUSE=""
      ;;
    changed:*|unwritable:*|unreadable:*)
      desktop_selected="$(desktop_state_value selected)"
      unpack_failure_words "$(desktop_state_value class)" "$(desktop_state_value unpack-tool)"
      DESKTOP_FAILED="Couldn't unpack $DESKTOP_APP_LABEL${desktop_selected:+ $desktop_selected} · nothing changed · $UNPACK_REASON · $UNPACK_STEP"
      DESKTOP_NOTE="$DESKTOP_APP_LABEL isn't installed · $UNPACK_REASON · $UNPACK_STEP"
      ;;
    *:lookup)
      DESKTOP_FAILED="Couldn't check for $DESKTOP_APP_LABEL · nothing changed · $desktop_retry"
      DESKTOP_NOTE="$DESKTOP_APP_LABEL isn't installed · this installer couldn't check for it · $desktop_retry"
      ;;
    *)
      desktop_selected="$(desktop_state_value selected)"
      DESKTOP_FAILED="Couldn't download and check $DESKTOP_APP_LABEL${desktop_selected:+ $desktop_selected} · nothing changed · $desktop_retry"
      DESKTOP_NOTE="$DESKTOP_APP_LABEL isn't installed · this installer couldn't download and check it · $desktop_retry"
      ;;
  esac
}

show_desktop_failure_details() {
  if grep -q '[^[:space:]]' "$tmpdir/desktop-error" 2>/dev/null; then
    printf '\nDetails from the installer of %s:\n' "$DESKTOP_APP_LABEL"
    cat "$tmpdir/desktop-error"
    printf '\n'
  fi
}

# What a dry run selects for the app, when it is wanted: the release's
# package for this platform, or what an install would say without
# it, which fails the dry run only for an app that was asked for.
dry_run_desktop_app() {
  desktop_wanted || return 0
  DESKTOP_STATE="$tmpdir/desktop-state"
  rm -f "$DESKTOP_STATE" "$tmpdir/desktop-error"
  desktop_skip_reason
  if [ -n "$DESKTOP_SKIP_REASON" ]; then
    # --app asks for an app this system cannot run.
    if [ "$DESKTOP_SKIP_UNSUPPORTED" -eq 1 ] && [ "$APP_REQUESTED" -eq 1 ]; then
      warning "$DESKTOP_SKIP_FAILED" app
      return 1
    fi
    warning "$DESKTOP_SKIP_NOTE" app
    return 0
  fi
  set +e
  (
    set -e
    EVENT_SCOPE=app
    COLOR_STDERR=0
    trap desktop_part_ended EXIT
    select_desktop_build
      desktop_state found "$DESKTOP_VERSION: $DESKTOP_FILE$(desktop_size_note "$DESKTOP_FILE")"
  ) 2> "$tmpdir/desktop-error"
  desktop_status=$?
  set -e
  if [ "$desktop_status" -eq 0 ]; then
    summary_line "$DESKTOP_SUMMARY_LABEL" "$(desktop_state_value found)"
    return 0
  fi
  desktop_failure_words
  if desktop_explicit; then
    warning "$DESKTOP_FAILED" app "$DESKTOP_CAUSE"
  else
    warning "$DESKTOP_NOTE" app "$DESKTOP_CAUSE"
  fi
  show_desktop_failure_details
  ! desktop_explicit
}

# The removal of the recorded app, checked before anything is removed: it
# must be the app the record names. A running app is quit only afterwards,
# by quit_desktop_for_removal.
check_desktop_removal() {
  [ -n "$DESKTOP_RECORDED_PATH" ] || return 0
  desktop_layout
  if [ -e "$DESKTOP_EXECUTABLE" ]; then
    desktop_digest="$(sha256_file "$DESKTOP_EXECUTABLE")"
    [ "$desktop_digest" = "$DESKTOP_RECORDED_SHA256" ] \
      || err "Can't remove $DESKTOP_APP_LABEL at $DESKTOP_TARGET · it changed since this installer put it there, so it may be another installation's · nothing was removed · move it elsewhere, then run this command again"
  fi
}

# The ids of the recorded app's processes that run, on one line: the
# uninstall quits them itself.
desktop_removal_pids() {
  [ -n "$DESKTOP_RECORDED_PATH" ] || return 0
  desktop_running_pids | while read -r desktop_removal_pid; do
    printf '%s ' "$desktop_removal_pid"
  done
}

# Quits the recorded app where it runs, once every check passed: the first
# change an uninstall makes, before it stops the background service, so an
# app that is not quit stops the uninstall with nothing stopped, in the
# words settle_running_desktop states.
quit_desktop_for_removal() {
  [ -n "$DESKTOP_RECORDED_PATH" ] || return 0
  if ! DESKTOP_STATE="$(mktemp 2>/dev/null || mktemp -t tirion-desktop-state 2>&1)"; then
    FAILURE_DETAIL="$DESKTOP_STATE"
    err "Couldn't remove $DESKTOP_APP_LABEL · nothing was removed · run this command again"
  fi
  # The person's stop of the wait, ctrl+c or a closed terminal, ends the
  # uninstall here, before anything is removed, and says so once, whichever
  # it reaches first, this run or the wait (stop_installation_service).
  desktop_stopped=0
  trap 'desktop_stopped=129' HUP
  trap 'desktop_stopped=130' INT
  trap 'desktop_stopped=143' TERM
  set +e
  ( set -e; settle_running_desktop )
  desktop_status=$?
  set -e
  case "$desktop_status" in
    129|130|143) [ "$desktop_stopped" -ne 0 ] || desktop_stopped="$desktop_status" ;;
    *) ;;
  esac
  if [ "$desktop_stopped" -ne 0 ]; then
    rm -f "$DESKTOP_STATE"
    info "Stopped · nothing was removed" || true
    exit "$desktop_stopped"
  fi
  trap - HUP INT TERM
  desktop_removal_failure="$(desktop_state_value failure)"
  desktop_removal_cause="$(desktop_state_value cause)"
  rm -f "$DESKTOP_STATE"
  if [ "$desktop_status" -ne 0 ]; then
    if [ -z "$desktop_removal_failure" ]; then
      desktop_removal_failure="Couldn't quit $DESKTOP_APP_LABEL to remove it · nothing was removed · quit it yourself, then run this command again"
    fi
    FAILURE_DETAIL="$desktop_removal_cause"
    err "$desktop_removal_failure"
  fi
}

# Whether the desktop entry $1 starts the app at $2, its Exec line naming it
# as the update that installs the app writes it: `Exec="<path>"`, and the
# arguments after it.
desktop_entry_starts() {
  entry_file="$1"
  entry_app="$2"
  [ -f "$entry_file" ] || return 1
  awk -v wanted="Exec=\"$entry_app\"" '
    index($0, wanted) == 1 && (length($0) == length(wanted) || substr($0, length(wanted) + 1, 1) == " ") { found = 1 }
    END { exit !found }
  ' "$entry_file"
}

remove_desktop_app() {
  [ -n "$DESKTOP_RECORDED_PATH" ] || return 0
  case "$DESKTOP_PLATFORM" in
    macos)
      run_keeping_cause rm -rf "$DESKTOP_TARGET" \
        || err_with_cause "Couldn't remove $DESKTOP_APP_LABEL at $DESKTOP_TARGET · some of its files may be gone, and Tirion CLI is still installed · remove what is left of it yourself, then run this command again"
      register_desktop -u
      ;;
    linux)
      desktop_entry="$DESKTOP_DATA_HOME/applications/$DESKTOP_APP_ID.desktop"
      # The menu entry and the icons are named by the app's id, so one copy
      # of the app has them at a time: this one's while the entry starts the
      # app at $DESKTOP_TARGET, as the update that installed it wrote it.
      # Another copy's stay, as nothing records that this installer put them
      # there. The entry is what shows the icons are this copy's, so it goes
      # last, after the icons and the app: a run stopped between them leaves
      # the next one the entry to go by.
      if desktop_entry_starts "$desktop_entry" "$DESKTOP_TARGET"; then
        if [ -d "$DESKTOP_DATA_HOME/icons/hicolor" ]; then
          run_keeping_cause find "$DESKTOP_DATA_HOME/icons/hicolor" -type f -name "$DESKTOP_APP_ID.*" -exec rm -f {} + \
            || err_with_cause "Couldn't remove $DESKTOP_APP_LABEL's icons · $DESKTOP_APP_LABEL, its menu entry and Tirion CLI are still installed · remove the files named $DESKTOP_APP_ID.* in $DESKTOP_DATA_HOME/icons/hicolor yourself, then run this command again"
        fi
        run_keeping_cause rm -f "$DESKTOP_TARGET" "$desktop_entry" \
          || err_with_cause "Couldn't remove $DESKTOP_APP_LABEL at $DESKTOP_TARGET · Tirion CLI is still installed · remove $DESKTOP_TARGET and its menu entry $desktop_entry yourself, then run this command again"
      else
        run_keeping_cause rm -f "$DESKTOP_TARGET" \
          || err_with_cause "Couldn't remove $DESKTOP_APP_LABEL at $DESKTOP_TARGET · Tirion CLI is still installed · remove $DESKTOP_TARGET yourself, then run this command again"
        [ ! -e "$desktop_entry" ] \
          || info "Left $DESKTOP_APP_LABEL's menu entry $desktop_entry and its icons, which start another installation of it"
      fi
      if have update-desktop-database; then
        update-desktop-database "$DESKTOP_DATA_HOME/applications" > /dev/null 2>&1 || true
      fi
      ;;
    *) ;;
  esac
  info "Removed $DESKTOP_APP_LABEL from $DESKTOP_TARGET"
  DESKTOP_RECORDED_PATH=""
  DESKTOP_RECORDED_SHA256=""
  DESKTOP_RECORDED_VERSION=""
  DESKTOP_RECORDED_DATA=""
}

# Drops the app's lines from the ownership record and keeps the CLI's as
# they are: the digests the CLI was installed with, not those of whatever
# its files hold now, which another installer may have replaced.
forget_desktop_record() {
  [ -f "$DOGFOOD_INSTALL_RECORD" ] || return 0
  # The app is gone by now, and the record that still lists it stays whole.
  desktop_record_kept="Couldn't finish removing $DESKTOP_APP_LABEL · it is removed, but this installer's record still lists it · run this command again"
  if ! desktop_record_staged="$(mktemp "$INSTALL_DIR/.tirion-dogfood-install.XXXXXX" 2>&1)"; then
    FAILURE_DETAIL="$desktop_record_staged"
    err "$desktop_record_kept"
  fi
  RUN_CAUSE=""
  if ! grep -v '^tirion-desktop' "$DOGFOOD_INSTALL_RECORD" > "$desktop_record_staged" \
      || ! run_keeping_cause mv -f "$desktop_record_staged" "$DOGFOOD_INSTALL_RECORD"; then
    rm -f "$desktop_record_staged" || true
    [ -n "$RUN_CAUSE" ] || RUN_CAUSE="$DOGFOOD_INSTALL_RECORD could not be read"
    err_with_cause "$desktop_record_kept"
  fi
}

# `--uninstall --app`: the app alone, the CLI and its record kept.
uninstall_desktop_only() {
  printf '\n'
  heading "$HEADING_NAME uninstaller"
  printf '\n'
  if [ -z "$DESKTOP_RECORDED_PATH" ]; then
      success "$DESKTOP_APP_LABEL wasn't installed by this installer; nothing was removed."
    return 0
  fi
  refuse_hidden_session
  check_desktop_removal
  keep_update_lock "$UNINSTALL_NOTHING_REMOVED"
  quit_desktop_for_removal
  # From here the person's stop ends the run before its next change, as it
  # ends a removal of all of Tirion. The quit waits for as long as the app
  # takes to end, so the lock is looked at again before the app is removed.
  record_removal_stop
  keep_update_lock "$UNINSTALL_NOTHING_REMOVED"
  stop_before_the_next_removal "$UNINSTALL_NOTHING_REMOVED"
  desktop_removed_path="$DESKTOP_TARGET"
  remove_desktop_app
  # What is left once the app's files are gone: this installer's record of
  # it, which the same command then drops.
  desktop_record_left="$DESKTOP_APP_LABEL is removed, but this installer's record still lists it"
  keep_update_lock "$desktop_record_left"
  stop_before_the_next_removal "$desktop_record_left" "run this command again to finish"
  forget_desktop_record
  release_update_lock
  printf '\n'
  success "$DESKTOP_APP_LABEL was removed; Tirion CLI was kept."
  summary_line "$LOCATION_SUMMARY_LABEL" "$desktop_removed_path"
}

select_http_client() {
  case "${TIRION_DOGFOOD_HTTP_CLIENT:-}" in
    curl|wget)
      if ! have "$TIRION_DOGFOOD_HTTP_CLIENT"; then
        FAILURE_DETAIL="TIRION_DOGFOOD_HTTP_CLIENT asks for $TIRION_DOGFOOD_HTTP_CLIENT"
        tool_missing "$TIRION_DOGFOOD_HTTP_CLIENT"
      fi
      HTTP_CLIENT="$TIRION_DOGFOOD_HTTP_CLIENT"
      ;;
    '')
      if have curl; then
        HTTP_CLIENT="curl"
      elif have wget; then
        HTTP_CLIENT="wget"
      else
        tool_missing curl "curl or wget"
      fi
      ;;
    *)
      FAILURE_DETAIL="TIRION_DOGFOOD_HTTP_CLIENT is \"$TIRION_DOGFOOD_HTTP_CLIENT\""
      # The run refuses a download tool it does not take, and names the
      # variable as the one to unset, which nothing else says.
      [ "$INSTALL_SOURCE" != release ] \
        || err "Couldn't use the download tool TIRION_DOGFOOD_HTTP_CLIENT names · nothing changed · unset TIRION_DOGFOOD_HTTP_CLIENT to download with curl or wget, then run this command again"
      ;;
  esac
  if [ "$HTTP_CLIENT" = curl ]; then
    CURL_COMMAND="$(command -v curl)"
    # Apple's curl uses macOS trust. An explicit client or CA configuration
    # keeps the caller's curl and its chosen trust store authoritative.
    if [ -z "${TIRION_DOGFOOD_HTTP_CLIENT:-}${CURL_CA_BUNDLE:-}${SSL_CERT_FILE:-}${SSL_CERT_DIR:-}" ] \
        && [ "$(uname -s)" = Darwin ] && [ -x /usr/bin/curl ]; then
      CURL_COMMAND=/usr/bin/curl
    fi
  else
    WGET_COMMAND="$(command -v wget)"
    require_gnu_wget
  fi
  validate_http_ca
}

# GNU Wget 1 reads the address from its input (wget_input) and its
# configuration from a file. Any other wget is refused before a request:
# BusyBox's reads neither an input file nor a configuration.
require_gnu_wget() {
  wget_version="$("$WGET_COMMAND" --version 2>/dev/null | head -n 1)"
  case "$wget_version" in
    'GNU Wget 1.'*) return 0 ;;
    *) ;;
  esac
    FAILURE_DETAIL="$WGET_COMMAND is ${wget_version:-no GNU Wget}, and only GNU Wget 1 takes the options this installer downloads with"
  err "Can't download Tirion with this wget · nothing changed · install curl, then run this command again"
}

validate_http_ca() {
  CURL_CA_COPY=""
  HTTP_CA_FILE="${CURL_CA_BUNDLE:-${SSL_CERT_FILE:-}}"
  HTTP_CA_DIRECTORY="${SSL_CERT_DIR:-}"
  HTTP_CA_VARIABLE=CURL_CA_BUNDLE
  [ -n "${CURL_CA_BUNDLE:-}" ] || HTTP_CA_VARIABLE=SSL_CERT_FILE
  if [ -n "$HTTP_CA_FILE" ] && { [ ! -f "$HTTP_CA_FILE" ] || [ ! -r "$HTTP_CA_FILE" ]; }; then
    FAILURE_DETAIL="$HTTP_CA_FILE is not a file this user can read"
    err "Couldn't read the certificates $HTTP_CA_VARIABLE names · nothing changed · set $HTTP_CA_VARIABLE to a readable PEM bundle, then run this command again"
  fi
  if [ -n "$HTTP_CA_DIRECTORY" ] && { [ ! -d "$HTTP_CA_DIRECTORY" ] || [ ! -r "$HTTP_CA_DIRECTORY" ]; }; then
    FAILURE_DETAIL="$HTTP_CA_DIRECTORY is not a folder this user can read"
    err "Couldn't read the certificates SSL_CERT_DIR names · nothing changed · set SSL_CERT_DIR to a readable folder of certificates, then run this command again"
  fi
}

report_tls_failure() {
  tls_failure_url="$1"
  tls_failure_client="$2"
  tls_failure_status="$3"
  tls_failure_host="$(printf '%s\n' "$tls_failure_url" \
    | sed -n 's|^https://\([A-Za-z0-9.-]*\)\(:[0-9]*\)\{0,1\}\([/?#].*\)\{0,1\}$|\1|p')"
  emit_event failed "\"kind\":\"network\",\"text\":$(json_quote "TLS certificate verification failed for ${tls_failure_host:-the download host}"),\"next\":\"set CURL_CA_BUNDLE to a PEM bundle with the CAs your network needs\""
  printf '%s: TLS certificate verification failed for %s using %s (%s exit %s).\n' "$SCRIPT_NAME" \
    "${tls_failure_host:-the download host}" "$tls_failure_client" "$HTTP_CLIENT" "$tls_failure_status" >&2
  printf '%s\n' \
    'Ask IT to verify the server or corporate proxy CA. Set CURL_CA_BUNDLE to a readable PEM bundle containing the required trusted CAs, or repair the selected system trust store.' \
    'The installer ignores .curlrc and .wgetrc; CURL_CA_BUNDLE, SSL_CERT_FILE and SSL_CERT_DIR remain available. Certificate verification was not disabled.' >&2
  # Stop here so callers do not relabel a trust failure as missing GitHub
  # permissions. The exit trap also stops any active progress monitor.
  exit 1
}

# A request has no time limit of the installer's: it waits for GitHub's
# answer, for as long as its connection stands, or for the person's stop. The
# installer alone retries. All transient failures share HTTP_ATTEMPTS tries.
# Repairing a local certificate file is separate and happens at most once
# across all requests (unique_curl_roots).
HTTP_ATTEMPTS=3

# The status of the last HTTP response a request's headers record.
http_last_status() {
  status_headers="$1"
  awk '
    { line = $0; sub(/\r$/, "", line); sub(/^[[:space:]]+/, "", line) }
    line ~ /^HTTP\/[0-9.]+[[:space:]]+[0-9][0-9][0-9]/ {
      split(line, parts, /[[:space:]]+/); status = parts[2]
    }
    END { print status }
  ' "$status_headers" 2>/dev/null
}

# Whether a failed request is worth trying again: the network cut it or let
# it time out, such as an unresolved or unreachable host, a reset connection,
# a broken TLS handshake, or an empty, stalled or partial reply, or the server
# answered that it could not serve it now. A refused certificate, a refused
# request and a local failure are not.
http_retryable_failure() {
  retry_client_status="$1"
  retry_headers="$2"
  case "$HTTP_CLIENT:$retry_client_status" in
    curl:5|curl:6|curl:7|curl:16|curl:18|curl:28|curl:35|curl:52|curl:55|curl:56|curl:92|wget:4)
      return 0
      ;;
    curl:22|wget:8)
      case "$(http_last_status "$retry_headers")" in
        408|429|500|502|503|504) return 0 ;;
        *) ;;
      esac
      ;;
    *) ;;
  esac
  return 1
}

# Each request keeps its response headers but their Location lines, which
# name the signed address a download is redirected to, and its client status
# where describe_github_failure reads them.

# The response headers on the input, but for a Location.
without_location() {
  grep -iv '^[[:space:]]*location:' || true
}

# The configuration curl reads on its input: none, as no request of this
# copy signs in.
http_auth_config() {
  [ -n "${HTTP_AUTH_TOKEN:-}" ] || return 0
}

# Some versions of curl on macOS refuse a CA file that repeats a certificate.
# An update can supply one when the system and a named bundle share roots.
# Only try a private copy after that exact refusal, once, and only if the
# entire file consists of plain PEM certificates, comments and blank lines.
# Keep the first spelling of each certificate. Line breaks can differ.
unique_curl_roots() {
  [ -n "$HTTP_CA_FILE" ] && [ -z "$CURL_CA_COPY" ] || return 1
  LC_ALL=C awk '
    { sub(/\r$/, "") }
    !inside && /^[[:space:]]*(#.*)?$/ { next }
    !inside && /^-----BEGIN CERTIFICATE-----$/ {
      inside = 1; block = $0 "\n"; body = ""; next
    }
    inside && /^-----END CERTIFICATE-----$/ && length(body) {
      if (body in seen) repeated = 1
      else { seen[body] = 1; printf "%s%s\n", block, $0 }
      inside = 0; next
    }
    inside && /^[A-Za-z0-9+\/=]+$/ {
      block = block $0 "\n"; body = body $0; next
    }
    { exit 1 }
    END { if (inside || !repeated) exit 1 }
  ' < "$HTTP_CA_FILE" > "$tmpdir/unique-roots.pem" || return 1
  CURL_CA_COPY="$tmpdir/unique-roots.pem"
}

# Descriptor 3 carries the headers and effective URL. Read curl's diagnostic
# separately so neither a header nor an address can suggest a certificate
# failure. On that specific error, mark the last line in place of the URL.
curl_transfer() {
  # Change only the selected file in this subshell. An explicit --cacert
  # would also stop curl reading SSL_CERT_DIR alongside SSL_CERT_FILE.
  if [ -n "${CURL_CA_COPY:-}" ]; then export "$HTTP_CA_VARIABLE=$CURL_CA_COPY"; fi
  curl_status=0
  curl_error="$(
    http_auth_config | "$CURL_COMMAND" -q --config - --fail --silent --show-error --location \
      --proto "${HTTP_PROTOCOLS:-=https}" --proto-redir =https --dump-header - --write-out '%{url_effective}' \
      "$@" 2>&1 >&3
  )" || curl_status=$?
  # What curl said goes where it is kept; a write there that fails, as into
  # a temporary folder the download filled, says nothing and leaves curl's
  # status, which says what failed, as it is.
  case "$curl_status:$curl_error" in
    35:*"cert already in hash table"*) printf '\nduplicate certificate' ;;
    *) [ -z "$curl_error" ] || printf '%s\n' "$curl_error" >&"${HTTP_ERRORS_FD:-2}" 2>/dev/null || true ;;
  esac
  return "$curl_status"
}

# curl reads its configuration from its input, an empty one, and writes the
# response headers, then the address it ended at, to its output, which this
# run keeps in memory. It takes https alone, but where HTTP_PROTOCOLS names
# the protocol of a mirror a person names for the public releases
# (release_protocols), and follows redirects to https alone. What curl says
# of a failure goes to the descriptor HTTP_ERRORS_FD names, standard error
# unless a caller keeps it (release_request).
curl_download() {
  curl_download_url="$1"
  curl_download_headers="$2"
  shift 2
  curl_download_attempt=1
  while :; do
    curl_download_status=0
    curl_download_answer="$(curl_transfer "$@" "$curl_download_url" 3>&1)" || curl_download_status=$?
    curl_effective_url="$(printf '%s\n' "$curl_download_answer" | tail -n 1)"
    if [ "$curl_download_status" -eq 35 ] && [ "$curl_effective_url" = "duplicate certificate" ]; then
      if unique_curl_roots; then continue; fi
      FAILURE_DETAIL="curl exit 35: cert already in hash table"
      err "Couldn't load the trusted certificates · nothing changed · curl found the same certificate twice · set CURL_CA_BUNDLE to a PEM file with each trusted certificate listed once, then run this command again"
    fi
    # Headers that cannot be written, as into a full temporary folder, leave
    # the status unread, and the client's exit status says why it failed.
    printf '%s\n' "$curl_download_answer" | sed '$d' | without_location > "$curl_download_headers" 2>/dev/null
    case "$curl_download_status" in
      60|77)
        report_tls_failure "${curl_effective_url:-$curl_download_url}" \
          "$CURL_COMMAND" "$curl_download_status"
        ;;
      *) ;;
    esac
    if [ "$curl_download_status" -eq 0 ] || [ "$curl_download_attempt" -ge "$HTTP_ATTEMPTS" ] \
        || ! http_retryable_failure "$curl_download_status" "$curl_download_headers"; then
      break
    fi
    sleep "$curl_download_attempt"
    curl_download_attempt=$((curl_download_attempt + 1))
  done
  HTTP_RESPONSE_HEADERS="$curl_download_headers"
  HTTP_CLIENT_STATUS="$curl_download_status"
  return "$curl_download_status"
}

# The address $1 as wget_request hands it to wget on its input, a pipe.
wget_input() {
  wget_input_url="$1"
  wget_input_auth="$2"
  case "$wget_input_auth:$wget_input_url" in
    *) printf '%s\n' "$wget_input_url" ;;
  esac
}

# wget reads the address from its input (wget_input), and writes the
# response headers to its errors, which this run keeps in memory. Every
# request reads the run's own configuration (wget_config), and
# --read-timeout=0 takes away wget's own limit of fifteen minutes on a read,
# so a request waits as long as its connection stands.
wget_request() {
  wget_request_url="$1"
  wget_request_auth="$2"
  wget_request_headers="$3"
  shift 3
  [ -z "$HTTP_CA_FILE" ] || set -- "$@" "--ca-certificate=$HTTP_CA_FILE"
  [ -z "$HTTP_CA_DIRECTORY" ] || set -- "$@" "--ca-directory=$HTTP_CA_DIRECTORY"
  wget_request_attempt=1
  while :; do
    wget_request_status=0
    wget_request_answer="$(
      wget_input "$wget_request_url" "$wget_request_auth" \
        | WGETRC="$WGET_CONFIG" "$WGET_COMMAND" --quiet --server-response --tries=1 \
            --read-timeout=0 --input-file=- "$@" 2>&1
    )" || wget_request_status=$?
    printf '%s\n' "$wget_request_answer" | without_location > "$wget_request_headers" 2>/dev/null
    if [ "$wget_request_status" -eq 5 ]; then
      report_tls_failure "$wget_request_url" "$WGET_COMMAND" "$wget_request_status"
    fi
    if [ "$wget_request_status" -eq 0 ] || [ "$wget_request_attempt" -ge "$HTTP_ATTEMPTS" ] \
        || ! http_retryable_failure "$wget_request_status" "$wget_request_headers"; then
      break
    fi
    sleep "$wget_request_attempt"
    wget_request_attempt=$((wget_request_attempt + 1))
  done
  HTTP_RESPONSE_HEADERS="$wget_request_headers"
  HTTP_CLIENT_STATUS="$wget_request_status"
  return "$wget_request_status"
}

# The configuration every wget request reads in place of a wgetrc of the
# person's, which goes with none of them. It turns netrc off: GNU Wget
# otherwise answers a server that asks for a sign-in with what a .netrc of
# the person's saves for its host, where this run's curl, started with -q
# and no --netrc, sends nothing. Every GNU Wget 1 this run takes knows that
# line, where the option --no-netrc came only with Wget 1.19.2.
wget_config() {
  [ "$HTTP_CLIENT" = wget ] || return 0
  WGET_CONFIG="$tmpdir/wget.conf"
  printf '%s\n' 'netrc = off' > "$WGET_CONFIG"
}

# The folder of GitHub's answers that Tirion's own CI names for the internal
# source is no part of this copy: the variable that names it is never read, and
# leaves this run's environment before the run asks GitHub for anything or
# starts the staged build.
read_github_cache_environment() {
  unset TIRION_DOGFOOD_TEST_GITHUB_CACHE
}

github_get() {
  github_accept="$1"
  github_url="$2"
  github_destination="$3"
  if [ "$HTTP_CLIENT" = curl ]; then
    curl_download "$github_url" "$tmpdir/github-response-headers" \
      --header "Accept: $github_accept" \
      --output "$github_destination" || return
  else
    github_signed=authenticated
    [ -n "${HTTP_AUTH_TOKEN:-}" ] || github_signed=anonymous
    wget_request "$github_url" "$github_signed" "$tmpdir/github-response-headers" \
      --header="Accept: $github_accept" \
      --output-document="$github_destination" || return
  fi
}

# Why the last request failed, from its response headers and client status:
# GITHUB_FAILURE_KIND is rate, server, network or other, and
# GITHUB_FAILURE_REASON says it in words. No request of this copy signs in,
# so a refusal is GitHub's answer alone: of kind rate where GitHub says its
# limit is spent, else other.
describe_github_failure() {
  github_signed_in=0
  [ -z "${GITHUB_CREDENTIAL_SOURCE:-}" ] || github_signed_in=1
  github_response="$(
    awk '
      { line = $0; sub(/\r$/, "", line); sub(/^[[:space:]]+/, "", line) }
      line ~ /^HTTP\/[0-9.]+[[:space:]]+[0-9][0-9][0-9]/ {
        split(line, parts, /[[:space:]]+/)
        status = parts[2]; remaining = "-"; retry = 0; sso = 0
        next
      }
      tolower(line) ~ /^x-ratelimit-remaining:/ {
        remaining = line; sub(/^[^:]*:[[:space:]]*/, "", remaining)
      }
      tolower(line) ~ /^retry-after:/ { retry = 1 }
      tolower(line) ~ /^x-github-sso:/ { sso = 1 }
      END {
        if (status == "") status = "-"
        if (remaining == "") remaining = "-"
        print status, remaining, retry + 0, sso + 0
      }
    ' "${HTTP_RESPONSE_HEADERS:-/dev/null}" 2>/dev/null
  )" || github_response="- - 0 0"
  read -r github_http_status github_rate_remaining github_retry_after _ <<EOF
$github_response
EOF
  github_client_exit="$HTTP_CLIENT exit ${HTTP_CLIENT_STATUS:-unknown}"
  GITHUB_FAILURE_KIND=other
  GITHUB_FAILURE_REASON="$github_client_exit"
  case "$github_http_status" in
    401)
        GITHUB_FAILURE_REASON="GitHub answered HTTP 401"
      ;;
    403|429)
      if [ "$github_rate_remaining" = 0 ] || [ "$github_retry_after" = 1 ] \
          || [ "$github_http_status" = 429 ]; then
        GITHUB_FAILURE_KIND=rate
          GITHUB_FAILURE_REASON="GitHub's API rate limit for this network is used up (HTTP $github_http_status)"
      elif [ "$github_signed_in" -eq 0 ]; then
        GITHUB_FAILURE_REASON="GitHub answered HTTP $github_http_status"
      fi
      ;;
    404)
        GITHUB_FAILURE_REASON="GitHub answered HTTP 404"
      ;;
    408)
      GITHUB_FAILURE_KIND=network
      GITHUB_FAILURE_REASON="GitHub timed out the request (HTTP 408)"
      ;;
    # Any other refusal is GitHub's answer alone.
    4[0-9][0-9])
      GITHUB_FAILURE_REASON="GitHub answered HTTP $github_http_status"
      ;;
    5[0-9][0-9])
      GITHUB_FAILURE_KIND=server
      GITHUB_FAILURE_REASON="GitHub answered HTTP $github_http_status"
      ;;
    *)
      # Without a readable status, the client's exit status tells an HTTP
      # error from a request the network, a proxy or a deadline ended, one a
      # signal stopped, as a closed terminal or a killed process does, and
      # one whose download could not be written.
      case "${HTTP_CLIENT_STATUS:-}" in
        ''|*[!0-9]*) ;;
        *)
          if [ "$HTTP_CLIENT_STATUS" -gt 128 ]; then
            GITHUB_FAILURE_KIND=stopped
          fi
          ;;
      esac
      case "$HTTP_CLIENT:${HTTP_CLIENT_STATUS:-}" in
        curl:23|wget:3)
          GITHUB_FAILURE_KIND=disk
          ;;
        curl:22|wget:6|wget:8)
            GITHUB_FAILURE_REASON="GitHub refused the request ($github_client_exit)"
          ;;
        curl:5|curl:6|curl:7|curl:16|curl:18|curl:28|curl:35|curl:52|curl:55|curl:56|curl:92|wget:4)
          GITHUB_FAILURE_KIND=network
          ;;
        *) ;;
      esac
      ;;
  esac
}

# Stops because a GitHub request failed, $1 what it read, which with why it
# failed is the cause beside the sentence. The sentence goes by what kept the
# request from answering: an outage, a rate limit or a network failure is
# waited out.
github_request_failed() {
  failed_request="$1"
  describe_github_failure
  case "$GITHUB_FAILURE_KIND" in
    credential|access|rate|network|server) FAILURE_KIND="$GITHUB_FAILURE_KIND" ;;
    # A download a signal stopped is tried again, as one the network cut
    # short is, and a driver says so.
    stopped) FAILURE_KIND=network ;;
    *) ;;
  esac
  FAILURE_DETAIL="$failed_request: $GITHUB_FAILURE_REASON"
  case "$GITHUB_FAILURE_KIND" in
    rate)
      err "Couldn't download Tirion from GitHub · nothing changed · run this command again once GitHub's rate limit resets"
      ;;
    network)
      err "Couldn't reach GitHub · nothing changed · check your connection, then run this command again"
      ;;
    server)
      err "Couldn't download Tirion from GitHub · nothing changed · run this command again"
      ;;
    stopped)
      err "Couldn't ${failed_request#could not } · nothing changed · the download was stopped ($GITHUB_FAILURE_REASON) · try again"
      ;;
    disk)
      err "Couldn't ${failed_request#could not } · nothing changed · $(download_unsaved_clause) · $(temporary_room_step)"
      ;;
    *)
      err "Couldn't download Tirion from GitHub · nothing changed · run this command again"
      ;;
  esac
}

format_download_bytes() {
  formatted_download_bytes="$1"
  LC_ALL=C awk -v bytes="$formatted_download_bytes" 'BEGIN {
    if (bytes >= 1073741824) printf "%.1f GiB", bytes / 1073741824
    else if (bytes >= 1048576) printf "%.1f MiB", bytes / 1048576
    else if (bytes >= 1024) printf "%.1f KiB", bytes / 1024
    else printf "%.0f B", bytes
  }'
}

print_download_progress() {
  progress_percent="$1"
  progress_received="$2"
  progress_total="$3"
  progress_columns=0
  if [ -t 1 ]; then
    progress_rows=''
    if have stty; then
      progress_size_file="$tmpdir/artifact-progress-size"
      if stty size <&1 > "$progress_size_file" 2>/dev/null; then
        IFS=' ' read -r progress_rows progress_columns < "$progress_size_file" || true
      fi
      case "$progress_rows" in
        ''|*[!0-9]*) progress_columns=0 ;;
        *) ;;
      esac
      case "$progress_columns" in
        ''|*[!0-9]*) progress_columns=0 ;;
        *) ;;
      esac
    fi
  fi
  # A terminal that reports no size (an `expect` or `ssh -tt` pty) gets the
  # plain line below, exactly as a redirected run does: it needs no width.
  if [ "$progress_columns" -gt 0 ]; then
    [ "$progress_columns" -ge 5 ] || return 0
    if [ "$progress_percent" -ge 0 ] && [ "$progress_columns" -ge 16 ]; then
      progress_bar_width=$((progress_columns - 8))
      [ "$progress_bar_width" -le 24 ] || progress_bar_width=24
      progress_filled=$((progress_percent * progress_bar_width / 100))
      progress_bar=''
      progress_index=0
      while [ "$progress_index" -lt "$progress_bar_width" ]; do
        if [ "$progress_index" -lt "$progress_filled" ]; then
          progress_bar="${progress_bar}#"
        else
          progress_bar="${progress_bar}-"
        fi
        progress_index=$((progress_index + 1))
      done
      printf '[%s] %3s%%\n' "$progress_bar" "$progress_percent"
      return 0
    fi
    if [ "$progress_percent" -ge 0 ]; then
      printf '%s%%\n' "$progress_percent"
    else
      progress_bytes="$(format_download_bytes "$progress_received")"
      if [ "${#progress_bytes}" -lt "$progress_columns" ]; then
        printf '%s\n' "$progress_bytes"
      fi
    fi
    return 0
  fi
  if [ "$progress_percent" -ge 0 ]; then
    printf '%s: Downloaded %s of %s (%s%%)\n' "$SPEAKER" \
      "$(format_download_bytes "$progress_received")" \
      "$(format_download_bytes "$progress_total")" "$progress_percent"
  else
    printf '%s: Downloaded %s\n' "$SPEAKER" \
      "$(format_download_bytes "$progress_received")"
  fi
}

# A file's size in bytes, without the padding some `wc` builds print.
file_bytes() {
  measured_file="$1"
  wc -c < "$measured_file" | tr -d "$WHITESPACE_CLASS"
}

# The bytes of the download DOWNLOAD_EVENT_ID names so far, as an event: $1
# received, $2 its size when known.
emit_download() {
  download_received="$1"
  download_total="${2:-}"
  [ -n "${DOWNLOAD_EVENT_ID:-}" ] || return 0
  emit_event download "\"id\":\"$DOWNLOAD_EVENT_ID\",\"name\":$(json_quote "$DOWNLOAD_EVENT_NAME")${download_total:+,\"total\":$download_total},\"done\":$download_received"
}

# Reports the bytes of the download to $1 so far, as a share of $2, the
# archive size the artifact list states, where it states one: the response
# headers stay in this run's memory until the download ends.
download_progress_monitor() {
  monitor_destination="$1"
  monitor_total="$2"
  monitor_parent="$3"
  monitor_elapsed=0
  monitor_last_render=0
  monitor_last_bucket=-2
  monitor_last_event=-1
  while :; do
    sleep 1
    # Background jobs ignore Ctrl-C and Ctrl-\ in a non-interactive shell, and
    # an installer killed outright never runs its cleanup, so the monitor
    # watches its installer itself rather than printing into the terminal on
    # its own.
    kill -0 "$monitor_parent" 2>/dev/null || exit 0
    monitor_elapsed=$((monitor_elapsed + 1))
    [ -f "$monitor_destination" ] || continue
    monitor_received="$(file_bytes "$monitor_destination")"
    monitor_percent=-1
    monitor_bucket=-1
    if [ -n "$monitor_total" ] && [ "$monitor_total" -gt 0 ]; then
      monitor_percent=$((100 * monitor_received / monitor_total))
      [ "$monitor_percent" -lt 100 ] || monitor_percent=99
      monitor_bucket=$((monitor_percent / 10))
    fi
    # One event a second at most, each one a change.
    if [ "$monitor_received" -ne "$monitor_last_event" ]; then
      emit_download "$monitor_received" "$monitor_total"
      monitor_last_event="$monitor_received"
    fi
    if [ "$monitor_received" -gt 0 ] && {
      [ "$monitor_bucket" -gt "$monitor_last_bucket" ] \
        || [ "$monitor_elapsed" -ge "$((monitor_last_render + 10))" ];
    }; then
      print_download_progress "$monitor_percent" "$monitor_received" "$monitor_total"
      monitor_last_bucket="$monitor_bucket"
      monitor_last_render="$monitor_elapsed"
    fi
  done
}

stop_download_progress() {
  if [ -n "${download_progress_pid:-}" ]; then
    kill "$download_progress_pid" 2>/dev/null || true
    wait "$download_progress_pid" 2>/dev/null || true
    download_progress_pid=''
  fi
}

# Downloads $1 to $2, reporting its progress against the size $3 where it
# is known, asking for the media type $4, GitHub's JSON by default, as an
# artifact's address takes it. A known size is held to the room where the
# download goes before a byte comes (require_download_room).
download_with_progress() {
  progress_url="$1"
  progress_destination="$2"
  progress_expected="${3:-}"
  progress_accept="${4:-$GITHUB_JSON_MEDIA_TYPE}"
  progress_headers="$tmpdir/artifact-progress-headers"
  require_download_room "$progress_destination" "$progress_expected"
  emit_download 0 "$progress_expected"
  download_progress_monitor "$progress_destination" "$progress_expected" "$$" &
  download_progress_pid=$!
  progress_status=0
  if [ "$HTTP_CLIENT" = curl ]; then
    curl_download "$progress_url" "$progress_headers" \
      --header "Accept: $progress_accept" \
      --output "$progress_destination" || progress_status=$?
  else
    wget_request "$progress_url" anonymous "$progress_headers" \
      --output-document="$progress_destination" || progress_status=$?
  fi
  stop_download_progress
  if [ "$progress_status" -eq 0 ]; then
    progress_received="$(file_bytes "$progress_destination")"
    emit_download "$progress_received" "$progress_received"
    print_download_progress 100 "$progress_received" "$progress_received"
  fi
  return "$progress_status"
}

# Validate one JSON document and print what it holds, one
# "path<TAB>kind<TAB>value" line per member: kind s (string), n (number),
# b (boolean), z (null), or o or a (an object or array, whose value is its
# member count, printed after its members). Object keys and array indexes
# join the path with "/", and the document itself has the empty path, so a
# nested member can never pass for a direct one, wherever GitHub or a
# producer puts it. A key holding anything but letters, digits, "_", "-" or
# "." gets the path component "~", which no lookup names. Strings lose their
# quotes; \", \\, \/ and printable ASCII \u escapes are decoded and any other
# escape is printed as written, so a value never holds a tab or line break.
# A repeated key, a nesting deeper than 128 or any other invalid input fails,
# and the partial output must then be discarded. An optional ERE limits the
# paths printed.
#
# Commas become line breaks before awk reads the document, and line breaks a
# control character, so no awk scans one long line: some awks take quadratic
# time over the characters of a line, which a 1 MB response would turn into
# minutes.
json_flatten() {
  flatten_document="$1"
  flatten_keep="${2:-}"
  { LC_ALL=C tr '\000\n\r,' '\002\001\001\n' < "$flatten_document" && printf '\001\n'; } \
    | LC_ALL=C awk -v keep="$flatten_keep" '
    function emit(path, kind, value) {
      if (keep == "" || path ~ keep) printf "%s\t%s\t%s\n", path, kind, value
    }
    function member_path() {
      if (depth == 0) return ""
      if (type[depth] == "a") return base[depth] "/" count[depth]
      return base[depth] "/" member[depth]
    }
    function scalar_done(kind, value) {
      emit(member_path(), kind, value)
      if (depth > 0) count[depth]++
      state = (depth > 0) ? "after" : "done"
    }
    function open_container(kind,    path) {
      if (depth >= 128) return 0
      path = member_path()
      depth++
      type[depth] = kind; base[depth] = path; count[depth] = 0; id[depth] = ++ids
      state = (kind == "o") ? "key_or_close" : "value_or_close"
      return 1
    }
    function close_container(kind) {
      if (depth == 0 || type[depth] != kind) return 0
      emit(base[depth], kind, count[depth])
      depth--
      if (depth > 0) count[depth]++
      state = (depth > 0) ? "after" : "done"
      return 1
    }
    function hex_value(digits,    j, total, digit) {
      if (length(digits) != 4) return -1
      total = 0
      for (j = 1; j <= 4; j++) {
        digit = index("0123456789abcdef", tolower(substr(digits, j, 1)))
        if (digit == 0) return -1
        total = total * 16 + digit - 1
      }
      return total
    }
    # A key names the member that follows it; a value is printed.
    function string_done() {
      if (!string_key) {
        scalar_done("s", text)
        return 1
      }
      if (seen[id[depth], key_text]++) return 0
      member[depth] = (key_text ~ /^[A-Za-z0-9_.-]+$/) ? key_text : "~"
      state = "colon"
      return 1
    }
    # One character outside a string; 0 when the document is invalid.
    function token(c) {
      if (state == "number") {
        if (c ~ /[-+.eE0-9]/) { word = word c; return 1 }
        if (word !~ /^-?(0|[1-9][0-9]*)([.][0-9]+)?([eE][-+]?[0-9]+)?$/) return 0
        scalar_done("n", word)
      } else if (state == "literal") {
        if (c ~ /[a-z]/) { word = word c; return 1 }
        if (word == "true" || word == "false") scalar_done("b", word)
        else if (word == "null") scalar_done("z", word)
        else return 0
      }
      if (c == " " || c == "\t" || c == "\001") return 1
      if (state == "value" || state == "value_or_close") {
        if (c == "]" && state == "value_or_close") return close_container("a")
        if (c == "{") return open_container("o")
        if (c == "[") return open_container("a")
        if (c == "\"") { state = "string"; string_key = 0; text = ""; key_text = ""; return 1 }
        if (c ~ /[-0-9]/) { state = "number"; word = c; return 1 }
        if (c ~ /[a-z]/) { state = "literal"; word = c; return 1 }
        return 0
      }
      if (state == "key_or_close" || state == "key") {
        if (c == "}" && state == "key_or_close") return close_container("o")
        if (c != "\"") return 0
        state = "string"; string_key = 1; text = ""; key_text = ""
        return 1
      }
      if (state == "colon") {
        if (c != ":") return 0
        state = "value"
        return 1
      }
      if (state == "after") {
        if (c == ",") { state = (type[depth] == "o") ? "key" : "value"; return 1 }
        if (c == "}") return close_container("o")
        if (c == "]") return close_container("a")
      }
      return 0
    }
    # One line of the document, which a comma preceded unless it is the first.
    function scan(line,    n, i, c, rest, at, code, escape) {
      n = length(line)
      i = 1
      while (i <= n) {
        if (state != "string") {
          if (!token(substr(line, i, 1))) return 0
          i++
          continue
        }
        rest = substr(line, i)
        at = match(rest, /["\\\001-\037]/)
        if (at == 0) { text = text rest; key_text = key_text rest; return 1 }
        if (at > 1) {
          text = text substr(rest, 1, at - 1)
          key_text = key_text substr(rest, 1, at - 1)
          i += at - 1
        }
        c = substr(line, i, 1)
        if (c == "\"") {
          if (!string_done()) return 0
          i++
          continue
        }
        if (c != "\\") return 0
        escape = substr(line, i + 1, 1)
        if (escape == "u") {
          code = hex_value(substr(line, i + 2, 4))
          if (code < 0) return 0
          if (code >= 32 && code <= 126) {
            text = text sprintf("%c", code)
            key_text = key_text sprintf("%c", code)
          } else {
            text = text substr(line, i, 6)
            key_text = key_text "{u" tolower(substr(line, i + 2, 4)) "}"
          }
          i += 6
        } else if (escape == "\"" || escape == "\\" || escape == "/") {
          text = text escape
          key_text = key_text escape
          i += 2
        } else if (escape ~ /^[bfnrt]$/) {
          text = text "\\" escape
          key_text = key_text "{" escape "}"
          i += 2
        } else return 0
      }
      return 1
    }
    BEGIN { state = "value"; depth = 0; ids = 0; valid = 1 }
    valid {
      if (NR > 1) {
        if (state == "string") { text = text ","; key_text = key_text "," }
        else if (!token(",")) valid = 0
      }
      if (valid && !scan($0)) valid = 0
    }
    END {
      if (valid && (state == "number" || state == "literal")) valid = token(" ")
      if (!valid || state != "done") exit 1
    }
  '
}

# The value at one path of a json_flatten listing, when its kind is one of
# those given, such as "s" or "sn"; nothing otherwise.
json_flat_value() {
  flat_listing="$1"
  flat_path="$2"
  flat_kinds="$3"
  awk -F '\t' -v wanted_path="$flat_path" -v wanted_kinds="$flat_kinds" '
    $1 == wanted_path && index(wanted_kinds, $2) > 0 { print $3; exit }
  ' "$flat_listing"
}

# One tab-separated row per element of the array at a path of a json_flatten
# listing, in array order, holding the named members of each element as
# KIND:VALUE (an object or array member gives its member count), or "-" for
# a member the element lacks.
json_flat_rows() {
  rows_listing="$1"
  rows_array="$2"
  shift 2
  awk -F '\t' -v array="$rows_array" -v names="$*" '
    BEGIN {
      wanted_count = split(names, wanted, " ")
      for (i = 1; i <= wanted_count; i++) position[wanted[i]] = i
      prefix = array "/"
    }
    $1 == array && $2 == "a" { elements = $3 + 0; next }
    index($1, prefix) == 1 {
      rest = substr($1, length(prefix) + 1)
      slash = index(rest, "/")
      if (slash < 2) next
      element = substr(rest, 1, slash - 1)
      member = substr(rest, slash + 1)
      if (element !~ /^[0-9]+$/ || !(member in position)) next
      value[element "/" member] = $2 ":" $3
    }
    END {
      for (e = 0; e < elements; e++) {
        row = ""
        for (i = 1; i <= wanted_count; i++) {
          if (i > 1) row = row "\t"
          cell = e "/" wanted[i]
          if (cell in value) row = row value[cell]
          else row = row "-"
        }
        print row
      }
    }
  ' "$rows_listing"
}

dogfood_release_is_newer() {
  compare_installed="${1%%+*}"
  compare_selected="${2%%+*}"
  printf '%s\n%s\n' "$compare_installed" "$compare_selected" \
    | awk 'NF != 1 || $0 !~ /^[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?$/ { invalid = 1 } END { exit invalid }' \
    || return 2
  awk -v installed="$compare_installed" -v selected="$compare_selected" 'BEGIN {
    split(installed, old, /\./); split(selected, new, /\./)
    for (i = 1; i <= 4; i++) {
      sub(/^0+/, "", old[i]); sub(/^0+/, "", new[i])
      if (length(old[i]) > length(new[i])) exit 0
      if (length(old[i]) < length(new[i])) exit 1
      if ("x" old[i] > "x" new[i]) exit 0
      if ("x" old[i] < "x" new[i]) exit 1
    }
    exit 1
  }'
}

reject_dogfood_downgrade() {
  installed_release="$(printf '%s\n' "$previous_version" \
    | sed -n 's/^tirion \([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\(\.[0-9][0-9]*\)\{0,1\}\)\(+.*\)\{0,1\}$/\1/p')"
  [ -n "$installed_release" ] || return 0
  if dogfood_release_is_newer "$installed_release" "$version"; then
    # A version asked for by name is installed over a newer one, whether
    # its four parts name it or, for a public release, its three.
    case "${REQUESTED_VERSION:-.}" in
      "$version"|"${version%.*}")
        info "Downgrading installed $installed_release to requested $version"
        return 0
        ;;
      *) ;;
    esac
    FAILURE_KIND=downgrade
    err "Can't install Tirion $version over the newer Tirion $installed_release · nothing changed · to install $version anyway, run: $(install_command_with --version "$version")"
  fi
}

# Stops the run before anything is downloaded where this system lacks tar,
# which unpacks the CLI and Desktop's tar archives. Only Desktop on macOS
# can take a ZIP package from a release, which macOS's ditto unpacks.
require_unpacking_tools() {
  require tar
}

# The public releases ----------------------------------------------------------
#
# The release source reads the public home with no sign-in, as anyone can:
# the latest release, by the manifest GitHub serves as the latest release's,
# or the one --version names, then that release's assets under its tag.
# Its signed manifest names its tag, its commit and
# each archive by size and SHA-256, and its
# desktop manifest each Desktop package the same way; both manifests, the
# archive and the package carry a detached signature by SonarSource's release
# key. A manifest is read only once its signature holds where signatures are
# checked (release_signatures_checked): on Linux always, as the root
# installer requires the archive's signature there, and elsewhere where gpg
# or gpgv is installed, beside the platform's own signature on the programs.
# Each archive and package is then held to the size and SHA-256 its manifest
# names, and to its published .sha256. The root installer, which no manifest
# and no signature covers, is taken as the public home serves it at the
# release's tag, and held only to a line that begins #!/bin/sh
# (fetch_release_root_installer).

# The fingerprint of the primary key of SonarSource's release key, which
# certifies each subkey a release is signed with. A signature this installer
# checks with the block below must name it as the primary key of the key that
# signed (signature_by_listed_subkey).
RELEASE_KEY_PRIMARY="679F1EE92B19609DE816FDE81DB198F93525EC1A"

# SonarSource's release key, the block the root installer carries, byte for
# byte:
# that primary key and the signing subkeys release_key_subkeys lists. In the
# repository that is the one subkey SonarSource signs releases with. The
# public home's publication writes into
# the installers it publishes the block of every subkey a release of the
# public home was signed with, each certified by that primary key, so a
# published installer checks its own release and the earlier ones whichever
# subkey SonarSource signs with by then. The block holds no revocation: a
# subkey that must not be trusted is left out of it, and of the lines
# beside it, at a publication.
release_key() {
  cat <<'RELEASE_KEY'
-----BEGIN PGP PUBLIC KEY BLOCK-----

mQINBGCGrYsBEAC/Ws37TXMujQ4z2ioXlh5SlrWaCzdN5RSBAQEKaiuuQeuwdWku
bsnhI2f7YgxfJh2if6hCsGeWx3Wd2paLT9IqJbnIltOzHQkYXajIJrJVDep31wQD
FsjQS8DWdRGkrldc2ClWZs1PAGC4Snp9bNYrnlE8Z1uHVnmN2R0aQ3v7PGw2qpQ9
XxsQl9m30hMDb4IZBOKy92PC+xNpb6dgee3HJ8uJ2t/nTUCuP1FsMPGP3crbK9po
UOUigIWMKNnYTyHbx+p22EQIn3iKQU4DQTeZm1/rUnfuULp2Zhl+fTs6U/czCrdr
7DN4MCzthK7DMhDHH7/uVk53+e0oe0FJZSxYE1ppjvLz4Ox7xMHrlOMFIqb9JOgn
exUDV34KcPByHqY4ff7IL94Tx7YAwEplnJYBEfb0sYfmjai4PCFj74gjjCmhQUm8
5Cbm23JvDGck9W75wc6qj7wcFpZrFtfpOsz10YsprM5TcmK9rEIV+o+bRqoNs5hS
+heZmdz7LoWJgarJnlkPjDDOXW54bA5kS8ARlkxllzZ+f0BwaN/HBNbVv3gkBHUX
YOxphjESdv/WByNQMgzoIBiUt02RqAJg9PECLJSjSfFzd2F9g7Lmc0TUdA/kLEZm
DqgrDjPkfkwnSqCglI38Z/gcVoSDN2iYhEIfuGoZXbjG4IDVuFYyGZjimQARAQAB
tClTb25hclNvdXJjZSBTw6BybCA8aW5mcmFAc29uYXJzb3VyY2UuY29tPokCdgQT
AQgAYBsUgAAAAAAEAA5tYW51MiwyLjUrMS4xMiwwLDMCGwEFCRLOlWcFCwkIBwIC
IgIGFQoJCAsCBBYCAwECHgcCF4AWIQRnnx7pKxlgnegW/egdsZj5NSXsGgUCavxU
xQIZAQAKCRAdsZj5NSXsGjWrD/42+pdiqGM7iH2DiFQO8hd0JuC1qbomsTuE2ibp
vE9NUck8fRrMMZe88zztyEW5uWuAgjvCL9JW9bEWQUsTyMINtulzX68RuMmTM0wa
HkCqT+r2AuV2I+M99Z3hU9hlg6pFs8jqKyQi3rLrYHPqGh0SC8WRYXkbf8w8LwyU
RIXKBrxLFZHDXuEvw5CeM872OI7Lyut32kSdbLB9KNKinp8Pa9Kg/1GkuOyX9gOt
FZDZbSw6FTrzw3JrcQcAWcDjpSi2ZWkc1QyIDNS1KZ4RQDNEYppwbf+ZEfO9t7M4
WOJMGMNrENoAaiJVLLirZ3KouOK335Z+dLD3sMrZNOVqKZLS+c28LV0Mxxdzs+xJ
9s+BkYdgGSF8k1l1YXwh8w/Sg04ilTVfE+QxbSUSA79dig3vy6jVQuHFflUl3HDB
8bddLY9oFtu7q4VrG7kuoOmHGTmhqdmaAI17YU2qi46k9AteY0o/+yNFm1m8sGJB
sy1kT3ulYuJ5Fmqh+mpmBwCQP/VT+XFugr0Ge7SPDYMAkK7nxtMPhFzhU+l1OJ/r
GlhodmHsde0SgjJjoENOoX9DYdY/LNXsnH4cz9dh570U35sHsJ5qxMDzcRomTpyp
GnSjOW8boSjieeXx30d4kdPZ5+YYEwAmRYVAepA+pcPgbjrJz+L7aCoXCQq8jDB1
A/BnkrQoU29uYXJTb3VyY2UgUy5BLiA8aW5mcmFAc29uYXJzb3VyY2UuY29tPokC
NgQwAQgAIBYhBGefHukrGWCd6Bb96B2xmPk1JewaBQJq/FTFAh0gAAoJEB2xmPk1
JewaW84P/j9XZiAHZCRhx7Vo+CCkxgHQIeImuN852nRKfyJC0wrZZFN/xuQMbMkm
3cwXhWYxl3eVW0LNWCbvmy/xBy5D4JgLDZhy/t6akLSH2t8MI8h7SqUp7l9rWd5e
a+xkwtV4WT0BQC1jaXeveSqZfSNMk44Yh7IQQrxvvhuTIIlVXzXaB4cPT/d9ibhv
1P9lJqb2OUb0fYLnDejIka4Pw+8GtgKmkL5Rp2FnYQuLE+6vTMc3ehNXdPPByfHI
G7NnnMaxYGDc1nRJJI5NxfN+fctmL3W3KnWvMzbwPu9H2L68+odk4HCUYBFCNu4M
od5SL2ajbTxnRJdVrIxRKRteASNQyafWsB+85pRjg962S9KheAl4VjIQwZuUh9Oa
GQRl9l3aELfJ7lv0vCQ9WoKKK8Ek9Em8OJaeFoaJSPg3MlqfR1Nhny/ZcIbwi3Z+
ps8v1ChQHxnGohHueflSIH8doC/nRZi54v0TSIfR4hXbpa4EPOFWdao/fO3vU2bF
LKSuPUxT+JojLh5nlrlZNXe1nciDD2FCHJW0eSP4NmWv0bv0D9QU1bZS0VOY0kbX
O/7VuFDWgD2rPptO2Qnr4LC4ef5aCI/mifjRwGmEXAq4LU+8zM6FgYkxEBTMt2jf
s4YRm03l/JGqj8vtr59RXCB8qNHYxR0pG6/aS8aq3CwH7fpJqYDRiQJUBBMBCgA+
AhsBBQsJCAcCBhUKCQgLAgQWAgMBAh4BAheAFiEEZ58e6SsZYJ3oFv3oHbGY+TUl
7BoFAmnvQXIFCRLOlWcACgkQHbGY+TUl7BrMqA/8DQL0TK5ojHtEzSV8iUO1aZsA
Mquwf0XdG0rGcIqJvX5koN2AGRMKL1HZa27/5Bp28VTmGxd2OgqRYDwj1b5f6FwK
xMB1M3OHi6FM32vSJJxoNFgQh9c7ZW2AnS18PLH9lWIcBVMaznf3gdNsLXWOkZPb
im4sYbmPE5EfgYON3AIaJh1XDvYCopZ8tRe539ckqfN4PowghA7ItRbfHTTFTPN+
PEDsqtUVAX4rbjChzuMKYv6mWxuwzmHVBYZvCXdbAZ3TcsbmQaPdWoQaufJZ9fq5
EtU14TNGhi+Lm1uM44aDV96XHlE4EIneo5I61f02HObZ6kFQLzcw1uARQRj/MtOR
p9uwcT/qwMHETL03kEehb4qGaw6tFjDVXnaPdSQm6DzBbhEdta9/s8++ZFlqao9h
ZM++tOK3y5/GK5D/D9xgJm0AGNSc0pvtRndvThXNDLm4LAMr8Valq2SEh91+FfLH
UTGmDA7gK6HBPIDNM+mEYX6MKdQGAPDWalwuw2oQKqE7NAlae9Rj26Y437kuBYCS
CGn3mHZ/H6Q5hrYDIOu5HvnAa6Pt0ryGivIjBhav9S4PVghgKC3WGfrDY8mzZnyD
HdnbNC9whdjn60X9kM+YyqRpQFgaYg9m8M4FBQkqhepFm2twaA7aEDDmjmLEBarT
5lE/cWG41oRldZSm/VS5Ag0EavxXqQEQAKZtU8pIewxsUYWzzsjubGfxjohZr2mL
tYeneVmwLtr1b06xlavF5psEBqyyaZZjMwYIM1ZfIcNeFDdE/KgG+5oI6z1UT4iP
YQHmqylWnBoa10/hSY1bygCZ3lZQt1grI94Hf6k8HRFlUrLoPH8hifCdF+l9Jz9y
dA9m3nVgLB0k1NicSyVpJJ38/r/QTMRzigLArDnzWhtqpHsQwRYiLHZx56DpDf3J
mfr3Bij92WdjnrXf0tWK0dPEz8t8HIvAqgIZTY9jBWY07SBy3qbX+qkv2iBdP28b
MJAD5QLGBJ1hqeGsKCOypENhx7KpgemCNhYV9gM61Zx+bg2JFnkLQlV9rYMfjyAk
UgtY7yI1J/osf3wrft8g0zwb6tCP/5mL1mwaTMbsmIKm5x2uwxqj2pFyJ5LOtOkO
AfwcaqO6R5bP34RRVWnDgtiSPIJTDtGKydLlwg/mqYDveqUVGzicsje+mu6R0S0+
QFYonKlI4uyKFothacBqzJgxSHUAtcQ6DkkfebPcSohcN1oELMUrcP+E4S3p7O9M
nr+zfVa1bqD3PjlBsY9VLzfl4XTxMFTzVWbRYKrC3BwZgUPX3NF3tTliQbLwDKpC
HiZhW3MI2JXuMta5I3zzkrjXNr63ebZjL95jA28MQMWYj9hYFM9ljaQ2RRy3lUWX
viIZS3RsvN8NABEBAAGJBI4EGAEIAEIWIQRnnx7pKxlgnegW/egdsZj5NSXsGgUC
avxXqRsUgAAAAAAEAA5tYW51MiwyLjUrMS4xMiwwLDMCGwIFCQDtTgACQAkQHbGY
+TUl7BrBdCAEGQEIAB0WIQT2WEzFQeN9E4lOf4jsr+xWt8oxxwUCavxXqQAKCRDs
r+xWt8oxx/VyEACMsuVVPNbNR2vgkb9qw07pbhtAcPX+I7/g61EwkNxzF7Mcazhz
lvHrnFGfmYnKpZyGu+iLKfazdzl5Sz9Ei82ae2uWaiGfdrcwpRX2dipBJuOVjP+u
IRZk2zn3fpy05BGn8RbpBnYotFs8vRdlJb2R2UJ6GT52FbPJs/Q8YwvUj+q4D0y9
jvwo6W/6BVLa2iCi4dMVUN5fAilF6sCU3RxdJTdBMBKwHj8TtBdIuE4HC1+o8jU7
H8uP3naC3K0EV9u2Jbv6kTEgZLWFGTNYM96rEMOl3CzFuB3wPZv43/aEYoxLHE+B
i2DIlO85wajZASA47tyndrzCRIMkP0WIG4Z92eDi7uUNb63z1VlK6RxhlO6YLjTI
VXNzI0PGW71IDGzZRD2V2zI7YJMVMgNR7VJa5//ZaPAwB70pAxc3CvZP3btto0pb
sgLaPxiwY93NeTsc7GpN/MWgSIzb1hinvv7m38PUFAHu1l1onEWyG+xJ976TDlOK
QKbFoe7EgdFZL+N2YAyIZt9wdpgYiFqwb4rDvp6MZniwVjcCfDJ2WwBJ3NQQmlq9
R4Tup0EqvLQGXECf9pkBWpt7uWsdwEWjjHWomiF/NWLw/3qhebFx0Zc8il28vKjd
RKrIH/h723UFiVeHvYpphe8xuC9AZe1wXl3RfZ2HoCrz2sDYB5bg6Tw6Re+/D/43
dvPt4NNh8UnDTONTO6+VM7ow2lnR5u9D0u1n2OrbpFaV323LJhmrnVetYY0uft72
VK2yCsMeiY6p9Cr0eLiCSOmaXyX4ZLBAC75ysDQhy7ZMDXhrBtlpTMConTpuItdy
f8RTqQAgR/5dG8X3sccG+vxxFr4YCH2fOTCVXgrSVk50MfJ4iAHqSdc6MHLpFGBx
npI2yYrFAfmA6JRS5D2ualXL+q+JMBiogdAXStiBdITdWPdiPYYapx+Y9vHYEwBC
F7tDfcnhb0iJFfweDvsVVdp1YSwIzGWTJtVBtuXag11PEbNprBXtDDPgZzmDNkTb
wyDMkSU5ciwh1QoGtl2qxxmCgTtaFyTe4e7GOBtmq7E9f+A8vNQLeD+m0cTmTgZO
esND4yxdubz+UutbWii2vBDgCpUD1cM1Sghftcu5YCuGCgDy2iUE9KBxcXKS+qjs
2lPkTussBRKagYPbYwXRDbUyxD9ArHywgR2qeZlqIYqq/SCVN1eot2Dd5d8NeFST
aAwlg+GUmPR9uXP7UjwKu3KnFA8iwGQ0e9jmRosgFbnCL903/ufjHefo31LitVBO
D14zH4QUSf6FDu3eGBwi41r/IcvHxh8Ju7dGia4evwIVxp9FkvFNByJKxQAN23if
Y4y3jmrotb/6OjywsPnhZXYCgPFsZTW4uzeKeaHKug==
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

# Whether this run checks the release signatures: on Linux, where it must, as
# no signature of the platform's holds a download to SonarSource there, and
# elsewhere where gpg or gpgv is installed.
release_signatures_checked() {
  [ "$(uname -s)" = Linux ] || have gpg || have gpgv
}

# Stops before anything is downloaded where the release signatures cannot be
# checked as they must: on Linux without gpg or gpgv, and where
# TIRION_GPG_KEY_PATH names a key that is not there.
require_release_signature_tools() {
  if [ "$(uname -s)" = Linux ] && ! have gpg && ! have gpgv; then
    err "Couldn't check the signatures of Tirion's release without gpg or gpgv · nothing changed · install GnuPG (the gnupg or gpgv package), then run this command again"
  fi
  if [ -n "${TIRION_GPG_KEY_PATH:-}" ] && [ ! -f "$TIRION_GPG_KEY_PATH" ]; then
    err "Couldn't find the key at $TIRION_GPG_KEY_PATH · nothing changed · set TIRION_GPG_KEY_PATH to a public key's file, or unset it to check with SonarSource's release key"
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

# Whether the detached signature in the file $2 of the file $1 is a good one
# by the release key this installer carries, with its subkeys' lines and its
# primary key, or by the key TIRION_GPG_KEY_PATH names, which has neither,
# as the root installer takes it (signature_good).
release_signature_good() {
  release_signed="$1"
  release_signature="$2"
  if [ -n "${TIRION_GPG_KEY_PATH:-}" ]; then
    signature_good "$TIRION_GPG_KEY_PATH" "$release_signed" "$release_signature" "" ""
    return
  fi
  [ -f "$tmpdir/release-key.asc" ] || release_key > "$tmpdir/release-key.asc"
  [ -f "$tmpdir/release-key-subkeys" ] || release_key_subkeys > "$tmpdir/release-key-subkeys"
  signature_good "$tmpdir/release-key.asc" "$release_signed" "$release_signature" \
    "$tmpdir/release-key-subkeys" "$RELEASE_KEY_PRIMARY"
}

# Stops where the release signature of the file named $1 is not good, in the
# words and with the step of its kind (signature_good): a signature gpg could
# not read its key for asks for gpgv, one by a key this copy of the installer
# does not carry for the public install command, whose installer carries the
# key of every release, and any other for a run again.
release_signature_failed() {
  release_refused="$1"
  FAILURE_DETAIL="the release signature of $release_refused $SIGNATURE_FAULT${SIGNATURE_SAID:+: $SIGNATURE_SAID}"
  case "$SIGNATURE_KIND" in
    unread)
      err "Couldn't check the signatures of Tirion's release with this system's gpg · nothing changed · install gpgv (the gpgv package), then run this command again"
      ;;
    other)
      [ -n "${TIRION_GPG_KEY_PATH:-}" ] \
        || err "Couldn't check $(selected_build) with this copy of the installer · nothing changed · install with the current one: $(current_installer_command), and if that fails too, report it at $RELEASE_ISSUES_URL"
      ;;
    *) ;;
  esac
  download_failed "$FAILURE_DETAIL"
}

# The public install command with the options this run was given, which
# runs the installer the public home serves now and does what this run was
# asked: a preview stays a preview, and a run without Tirion Desktop adds
# none.
current_installer_command() {
  if [ -n "$GIVEN_OPTIONS" ]; then
    install_command_with "$GIVEN_OPTIONS"
  else
    printf '%s' "$INSTALL_COMMAND"
  fi
}

# The protocols a request of the release source to $1 takes: https, but for
# an address a person named, such as a local mirror for a test, the protocol
# it names.
release_protocols() {
  case "$1" in
    *://*) HTTP_PROTOCOLS="=${1%%://*}" ;;
    *) HTTP_PROTOCOLS="=https" ;;
  esac
}

# Runs the request $@ of the release source, keeping from the terminal what
# curl says of a failure where GitHub answered that the file is not there,
# which the run then says in its own words.
release_request() {
  release_request_said="$tmpdir/release-request-said"
  release_request_status=0
  HTTP_ERRORS_FD=8
  "$@" 8> "$release_request_said" || release_request_status=$?
  HTTP_ERRORS_FD=2
  if [ "$release_request_status" -ne 0 ] && ! release_asset_missing; then
    cat "$release_request_said" >&2 || true
  fi
  return "$release_request_status"
}

# Reads the public home's release API at $1 into the file $2, with no
# sign-in.
release_api_get() {
  release_api_url="$1"
  release_api_file="$2"
  release_protocols "$release_api_url"
  release_request github_get "$GITHUB_JSON_MEDIA_TYPE" "$release_api_url" "$release_api_file"
}

# Downloads the asset $1 of the release RELEASE_TAG names into the folder
# $2, with its progress where $3 is 1, against the size $4 where it is known
# (release_asset_at).
release_asset() {
  release_asset_at "$RELEASE_DOWNLOAD_BASE/$RELEASE_TAG" "$@"
}

# Downloads the asset $2 of the release whose assets are at the address $1
# into the folder $3, with its progress where $4 is 1, against the size $5
# where it is known. Fails as the request did, its answer kept for
# release_asset_missing and describe_github_failure.
release_asset_at() {
  release_asset_url="$1/$2"
  release_asset_name="$2"
  release_asset_folder="$3"
  release_asset_progress="${4:-0}"
  release_asset_size="${5:-}"
  release_protocols "$release_asset_url"
  mkdir -p "$release_asset_folder" || return 1
  if [ "$release_asset_progress" -eq 1 ]; then
    release_request download_with_progress "$release_asset_url" "$release_asset_folder/$release_asset_name" \
      "$release_asset_size" application/octet-stream
  elif [ "$HTTP_CLIENT" = curl ]; then
    release_request curl_download "$release_asset_url" "$tmpdir/release-response-headers" \
      --header "Accept: application/octet-stream" --output "$release_asset_folder/$release_asset_name"
  else
    release_request wget_request "$release_asset_url" anonymous "$tmpdir/release-response-headers" \
      --output-document="$release_asset_folder/$release_asset_name"
  fi
}

# Whether the last request's answer was that the release holds no such file.
release_asset_missing() {
  [ "$(http_last_status "${HTTP_RESPONSE_HEADERS:-/dev/null}")" = 404 ]
}

# Stops where the asset $1 of the release could not be downloaded: one the
# release does not hold leaves its files incomplete, and any other failure is
# the request's.
release_asset_failed() {
  release_failed_asset="$1"
  release_asset_missing && build_incomplete "$RELEASE_TAG holds no $release_failed_asset"
  github_request_failed "could not download $release_failed_asset of $(selected_build)"
}

# The tag of the release of the three parts --version names: the one release
# of the public home tagged v<major.minor.patch>.<build>, from the list of
# its releases beside its latest, ten pages of a hundred at most. The public
# publication refuses a second release of the same three parts, so one alone
# is there; were there more, the one of the highest build is taken. Sets
# RELEASE_TAG.
find_release_of_three_parts() {
  releases_api="${RELEASE_LATEST_API%/latest}"
  [ "$releases_api" != "$RELEASE_LATEST_API" ] \
    || selection_failed "$RELEASE_LATEST_API names no latest release whose list of releases could be read"
  : > "$tmpdir/release-builds"
  releases_page=1
  while :; do
    release_api_get "$releases_api?per_page=100&page=$releases_page" "$tmpdir/releases.json" \
      || github_request_failed "could not list the releases at $releases_api"
    json_flatten "$tmpdir/releases.json" '^$|^/[0-9]+/(tag_name|draft)$' > "$tmpdir/releases.flat" \
      || selection_failed "GitHub returned an invalid list of releases"
    releases_count="$(json_flat_value "$tmpdir/releases.flat" "" a)"
    [ -n "$releases_count" ] || selection_failed "GitHub returned an invalid list of releases"
    json_flat_rows "$tmpdir/releases.flat" "" tag_name draft \
      | awk -F '\t' -v prefix="s:v$REQUESTED_VERSION." '
          index($1, prefix) == 1 && $2 != "b:true" {
            build = substr($1, length(prefix) + 1)
            if (build ~ /^[0-9]+$/) print build
          }
        ' >> "$tmpdir/release-builds"
    [ "$releases_count" -eq 100 ] || break
    [ "$releases_page" -lt 10 ] || break
    releases_page=$((releases_page + 1))
  done
  release_build="$(sort -n "$tmpdir/release-builds" | tail -n 1)"
  [ -n "$release_build" ] || no_ready_build "no public release is tagged v$REQUESTED_VERSION.<build>"
  RELEASE_TAG="v$REQUESTED_VERSION.$release_build"
}

# From the checked manifest's listing $1 and array $2, prefer the exact
# XZ name $4 on a capable host, otherwise take the original $3. Either
# can stand alone. Validate both entries when both are present.
select_manifest_file() {
  manifest_row="$(json_flat_rows "$1" "$2" name size sha256 platform arch \
    | awk -F '\t' -v primary="s:$3" -v xz="s:$4" -v array="$2" \
      -v platform="s:${DESKTOP_PLATFORM:-}" -v arch="s:${DESKTOP_ARCH:-}" '
      $1 == primary || (xz != "s:" && $1 == xz) {
        if ($1 in rows || $2 !~ /^n:[1-9][0-9]*$/ || length($3) != 66 || $3 !~ /^s:[0-9a-f]+$/) bad = 1
        if ($1 == xz) {
          if ((array == "/packages" || $4 != "-") && $4 != platform) bad = 1
          if ((array == "/packages" || $5 != "-") && $5 != arch) bad = 1
        }
        rows[$1] = substr($1, 3) " " substr($2, 3) " " substr($3, 3)
      }
      END {
        if (bad) exit 1
        if (xz in rows) print rows[xz]
        else if (primary in rows) print rows[primary]
      }
    ')" || return 1
  read -r MANIFEST_FILE MANIFEST_SIZE MANIFEST_SHA256 <<EOF
$manifest_row
EOF
}

# Reads the release manifest in the file $1, held to the release RELEASE_TAG
# names: its format, its release and tag, its commit, and this platform's
# archive if offered. Sets version, build_number, head_sha,
# RELEASE_ARCHIVE_SIZE and RELEASE_ARCHIVE_SHA256; fails, with why in
# RELEASE_MANIFEST_PROBLEM, where any of it does not hold. A SHA-256 is told
# by its length and its letters: no awk program here takes an interval such
# as {64}, which the mawk Debian 12 and Ubuntu 22.04 install as awk
# (1.3.4-20200120) reads as those characters.
read_release_manifest() {
  release_manifest_file="$1"
  release_listing="$tmpdir/release-manifest.flat"
  RELEASE_MANIFEST_PROBLEM="$RELEASE_MANIFEST is not a JSON document"
  json_flatten "$release_manifest_file" '^$|^/(format|release|tag|commit)$|^/archives$|^/archives/[0-9]+/(name|size|sha256|platform|arch)$' \
    > "$release_listing" 2>/dev/null || return 1
  RELEASE_MANIFEST_PROBLEM="$RELEASE_MANIFEST is not of format $RELEASE_MANIFEST_FORMAT"
  [ "$(json_flat_value "$release_listing" /format n)" = "$RELEASE_MANIFEST_FORMAT" ] || return 1
  release_named="$(json_flat_value "$release_listing" /release s)"
  RELEASE_MANIFEST_PROBLEM="$RELEASE_MANIFEST names the release ${release_named:-none}, not ${RELEASE_TAG#v}"
  [ "$release_named" = "${RELEASE_TAG#v}" ] \
    && [ "$(json_flat_value "$release_listing" /tag s)" = "$RELEASE_TAG" ] || return 1
  head_sha="$(json_flat_value "$release_listing" /commit s)"
  RELEASE_MANIFEST_PROBLEM="$RELEASE_MANIFEST names no commit"
  printf '%s' "$head_sha" | grep -Eq '^[0-9a-f]{40}$' || return 1
  RELEASE_MANIFEST_PROBLEM="$RELEASE_MANIFEST has invalid or conflicting entries for $ARCHIVE${XZ_ARCHIVE:+ or $XZ_ARCHIVE}"
  [ -n "$(json_flat_value "$release_listing" /archives a)" ] || return 1
  select_manifest_file "$release_listing" /archives "$ARCHIVE" "${XZ_ARCHIVE:-}" || return 1
  ARCHIVE="${MANIFEST_FILE:-$ARCHIVE}"
  RELEASE_ARCHIVE_SIZE="$MANIFEST_SIZE"
  RELEASE_ARCHIVE_SHA256="$MANIFEST_SHA256"
  version="$release_named"
  build_number="${version##*.}"
  RELEASE_MANIFEST_PROBLEM=""
}

# The latest release of the public home, by its manifest, which GitHub
# serves at RELEASE_LATEST_DOWNLOAD for whichever release is the latest and
# answers HTTP 404 for while none is published, downloaded into
# release_details. Sets RELEASE_TAG to the tag the manifest names, under
# which the run finds the rest of the release, the manifest's signature
# first: that signature holds the tag with the rest of the manifest.
find_latest_release() {
  [ "${RELEASE_DOWNLOAD_BASE%/download}" != "$RELEASE_DOWNLOAD_BASE" ] \
    || selection_failed "$RELEASE_DOWNLOAD_BASE does not end in /download, beside which the latest release is served"
  if ! release_asset_at "$RELEASE_LATEST_DOWNLOAD" "$RELEASE_MANIFEST" "$release_details"; then
    release_asset_missing \
      && no_release_published "$RELEASE_LATEST_DOWNLOAD/$RELEASE_MANIFEST answered HTTP 404, as it does while no release is published"
    github_request_failed "could not download $RELEASE_MANIFEST of the latest release"
  fi
  json_flatten "$release_details/$RELEASE_MANIFEST" '^$|^/tag$' > "$tmpdir/release-latest.flat" 2>/dev/null \
    || selection_failed "the latest release's $RELEASE_MANIFEST is not a JSON document"
  RELEASE_TAG="$(json_flat_value "$tmpdir/release-latest.flat" /tag s)"
  printf '%s' "$RELEASE_TAG" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' \
    || selection_failed "the latest release's $RELEASE_MANIFEST names the tag ${RELEASE_TAG:-none}, not v and a version such as v0.2.0.123"
}

# The release this run installs (see the start of this block), downloaded
# and checked as far as its manifest: RELEASE_TAG names it, and
# read_release_manifest's values describe it. The latest is the one whose
# manifest GitHub serves as the latest release's (find_latest_release). A
# public home with no release yet stops the run saying so, and a version
# --version names that it holds no release of with the command that installs
# the latest; a release whose files are incomplete, or whose manifest does
# not hold, stops it too.
select_release() {
  require_release_signature_tools
  release_details="$tmpdir/release"
  if [ -z "$REQUESTED_VERSION" ]; then
    find_latest_release
    promoted_version="${RELEASE_TAG#v}"
  else
    case "$REQUESTED_VERSION" in
      *.*.*.*) RELEASE_TAG="v$REQUESTED_VERSION" ;;
      *) find_release_of_three_parts ;;
    esac
    promoted_version="${RELEASE_TAG#v}"
    info "Downloading the details of Tirion $promoted_version"
    if ! release_asset "$RELEASE_MANIFEST" "$release_details"; then
      release_asset_missing && no_ready_build "$RELEASE_TAG holds no $RELEASE_MANIFEST"
      release_asset_failed "$RELEASE_MANIFEST"
    fi
  fi
  if release_signatures_checked; then
    release_asset "$RELEASE_MANIFEST.asc" "$release_details" \
      || release_asset_failed "$RELEASE_MANIFEST.asc"
    release_signature_good "$release_details/$RELEASE_MANIFEST" "$release_details/$RELEASE_MANIFEST.asc" \
      || release_signature_failed "$RELEASE_MANIFEST"
  fi
  read_release_manifest "$release_details/$RELEASE_MANIFEST" || download_failed "$RELEASE_MANIFEST_PROBLEM"
  # An app-only stage needs the signed release identity to check the
  # Desktop manifest, even when there is no CLI download for this host.
  if [ "$APP_ONLY" -eq 0 ] && { [ -z "$RELEASE_ARCHIVE_SHA256" ] || [ -z "$RELEASE_ARCHIVE_SIZE" ]; }; then
    FAILURE_KIND=platform
    build_incomplete "$RELEASE_MANIFEST names no $ARCHIVE"
  fi
}

# Downloads this platform's archive of the release, with its .sha256 and,
# where signatures are checked, its .asc, into artifact_dir and
# signature_dir.
download_release_archive() {
  info "Downloading ${cli_download_label:-$ARCHIVE} ($(format_download_bytes "$RELEASE_ARCHIVE_SIZE"))"
  DOWNLOAD_EVENT_ID=cli
  DOWNLOAD_EVENT_NAME="$ARCHIVE"
  release_asset "$ARCHIVE" "$artifact_dir" 1 "$RELEASE_ARCHIVE_SIZE" || release_asset_failed "$ARCHIVE"
  DOWNLOAD_EVENT_ID=""
  release_asset "$ARCHIVE.sha256" "$artifact_dir" || release_asset_failed "$ARCHIVE.sha256"
  if release_signatures_checked; then
    signature_dir="$tmpdir/signatures"
    release_asset "$ARCHIVE.asc" "$signature_dir" || release_asset_failed "$ARCHIVE.asc"
  fi
}

# Holds the downloaded archive, whose .sha256 named the SHA-256
# stage_cli_expected and matched it, to the size and SHA-256 the signed
# manifest names, and to its own signature where signatures are checked.
check_release_archive() {
  [ "$stage_cli_expected" = "$RELEASE_ARCHIVE_SHA256" ] \
    || download_failed "$ARCHIVE.sha256 names $stage_cli_expected, not the SHA-256 $RELEASE_MANIFEST names, $RELEASE_ARCHIVE_SHA256"
  [ "$(file_bytes "$artifact_dir/$ARCHIVE")" = "$RELEASE_ARCHIVE_SIZE" ] \
    || download_failed "$ARCHIVE is not the size $RELEASE_MANIFEST names, $RELEASE_ARCHIVE_SIZE bytes"
  [ -n "$signature_dir" ] || return 0
  release_signature_good "$artifact_dir/$ARCHIVE" "$signature_dir/$ARCHIVE.asc" \
    || release_signature_failed "$ARCHIVE"
  info "Verified the release signature of ${cli_download_label:-$ARCHIVE}"
}

# Tirion Desktop of the release, in stage_desktop's subshell: the package for
# this platform its desktop manifest names, once the manifest's signature
# holds where signatures are checked. A release without a desktop manifest,
# as the releases before it published, or whose manifest names no package for
# this platform, has no app for this platform, which the run tells apart from
# a lookup that failed. The manifest is downloaded and checked once a run, by
# whichever subshell asks first. Sets DESKTOP_VERSION, DESKTOP_FILE,
# DESKTOP_SHA256 and DESKTOP_SIZE.
select_release_desktop() {
  desktop_state phase lookup
  desktop_manifest_dir="$tmpdir/desktop-manifest"
  desktop_manifest_file="$desktop_manifest_dir/$DESKTOP_MANIFEST"
  if [ ! -f "$desktop_manifest_dir/checked" ]; then
    rm -rf "$desktop_manifest_dir"
    if ! release_asset "$DESKTOP_MANIFEST" "$desktop_manifest_dir"; then
      release_asset_missing && desktop_fail "$RELEASE_TAG holds no $DESKTOP_MANIFEST" none
      desktop_request_failed "could not download $DESKTOP_MANIFEST of $(selected_build)"
    fi
    if release_signatures_checked; then
      release_asset "$DESKTOP_MANIFEST.asc" "$desktop_manifest_dir" \
        || desktop_request_failed "could not download $DESKTOP_MANIFEST.asc of $(selected_build)"
      release_signature_good "$desktop_manifest_file" "$desktop_manifest_dir/$DESKTOP_MANIFEST.asc" \
        || desktop_fail "the release signature of $DESKTOP_MANIFEST $SIGNATURE_FAULT${SIGNATURE_SAID:+: $SIGNATURE_SAID}"
    fi
    : > "$desktop_manifest_dir/checked"
  fi
  desktop_manifest_listing="$tmpdir/desktop-manifest.flat"
  json_flatten "$desktop_manifest_file" '^$|^/(format|release|tag|commit)$|^/packages$|^/packages/[0-9]+/(name|size|sha256|platform|arch)$' \
    > "$desktop_manifest_listing" 2>/dev/null || desktop_fail "$DESKTOP_MANIFEST is not a JSON document"
  [ "$(json_flat_value "$desktop_manifest_listing" /format n)" = "$DESKTOP_MANIFEST_FORMAT" ] \
    || desktop_fail "$DESKTOP_MANIFEST is not of format $DESKTOP_MANIFEST_FORMAT"
  [ "$(json_flat_value "$desktop_manifest_listing" /release s)" = "$version" ] \
    && [ "$(json_flat_value "$desktop_manifest_listing" /tag s)" = "$RELEASE_TAG" ] \
    && [ "$(json_flat_value "$desktop_manifest_listing" /commit s)" = "$head_sha" ] \
    || desktop_fail "$DESKTOP_MANIFEST names another release than $RELEASE_MANIFEST"
  case "$DESKTOP_PLATFORM" in
    macos) DESKTOP_FILE="Tirion-Desktop-$version-macos-arm64.zip" ;;
    *) DESKTOP_FILE="tirion-desktop-$version-linux-$DESKTOP_PACKAGE_ARCH.tar.gz" ;;
  esac
  select_manifest_file "$desktop_manifest_listing" /packages "$DESKTOP_FILE" "${DESKTOP_XZ_FILE:-}" \
    || desktop_fail "$DESKTOP_MANIFEST has invalid or conflicting entries for $DESKTOP_FILE${DESKTOP_XZ_FILE:+ or $DESKTOP_XZ_FILE}"
  [ -n "$MANIFEST_FILE" ] || desktop_fail "$DESKTOP_MANIFEST names no $DESKTOP_FILE" none
  DESKTOP_FILE="$MANIFEST_FILE"
  DESKTOP_SIZE="$MANIFEST_SIZE"
  DESKTOP_SHA256="$MANIFEST_SHA256"
  DESKTOP_VERSION="$version"
}

# Downloads the release's Desktop package for this platform into the folder
# $1, with its .sha256 and, where signatures are checked, its .asc, and holds
# it to the size and SHA-256 the desktop manifest names, to its .sha256 and
# to its signature; then writes the app's release record beside it, as a
# Desktop record reads (app/release.json, whose version the update
# reads), from what the manifests name.
download_release_desktop() {
  desktop_download_dir="$1"
  release_asset "$DESKTOP_FILE" "$desktop_download_dir" 1 "$DESKTOP_SIZE" \
    || desktop_request_failed "could not download $DESKTOP_FILE of $(selected_build)"
  DOWNLOAD_EVENT_ID=""
  release_asset "$DESKTOP_FILE.sha256" "$desktop_download_dir" \
    || desktop_request_failed "could not download $DESKTOP_FILE.sha256 of $(selected_build)"
  desktop_package="$desktop_download_dir/$DESKTOP_FILE"
  [ "$(file_bytes "$desktop_package")" = "$DESKTOP_SIZE" ] \
    || desktop_fail "$DESKTOP_FILE is not the size $DESKTOP_MANIFEST names, $DESKTOP_SIZE bytes"
  [ "$(sha256_file "$desktop_package")" = "$DESKTOP_SHA256" ] \
    || desktop_fail "$DESKTOP_FILE does not match the SHA-256 $DESKTOP_MANIFEST names, $DESKTOP_SHA256"
  [ "$(awk '{ print $1; exit }' "$desktop_package.sha256" | tr 'A-F' 'a-f')" = "$DESKTOP_SHA256" ] \
    || desktop_fail "$DESKTOP_FILE.sha256 does not name the SHA-256 $DESKTOP_MANIFEST names, $DESKTOP_SHA256"
  if release_signatures_checked; then
    release_asset "$DESKTOP_FILE.asc" "$desktop_download_dir" \
      || desktop_request_failed "could not download $DESKTOP_FILE.asc of $(selected_build)"
    release_signature_good "$desktop_package" "$desktop_package.asc" \
      || desktop_fail "the release signature of $DESKTOP_FILE $SIGNATURE_FAULT${SIGNATURE_SAID:+: $SIGNATURE_SAID}"
  fi
  mkdir -p "$tmpdir/desktop-record" || desktop_fail "could not write $DESKTOP_APP_LABEL's release record"
  printf '{"format":%s,"platform":%s,"arch":%s,"commit":%s,"version":%s,"file":%s,"sha256":%s}\n' \
    "$DESKTOP_RECORD_FORMAT" "$(json_quote "$DESKTOP_PLATFORM")" "$(json_quote "$DESKTOP_ARCH")" \
    "$(json_quote "$head_sha")" "$(json_quote "$DESKTOP_VERSION")" "$(json_quote "$DESKTOP_FILE")" \
    "$(json_quote "$DESKTOP_SHA256")" > "$tmpdir/desktop-record/release.json" \
    || desktop_fail "could not write $DESKTOP_APP_LABEL's release record"
}

# Downloads the release's root installer, at the release's tag of the public
# home, which tags no one but the publication can make or move. The address
# names the tag by its full name, refs/tags/<tag>: by its short name alone a
# branch of the same name would be served in its place.
fetch_release_root_installer() {
  installer="$tmpdir/install.sh"
  release_installer_url="$RELEASE_RAW_BASE/refs/tags/$RELEASE_TAG/installer/install.sh"
  release_protocols "$release_installer_url"
  if [ "$HTTP_CLIENT" = curl ]; then
    release_request curl_download "$release_installer_url" "$tmpdir/release-response-headers" \
      --output "$installer" || release_installer_failed
  else
    release_request wget_request "$release_installer_url" anonymous "$tmpdir/release-response-headers" \
      --output-document="$installer" || release_installer_failed
  fi
  grep -q '^#!/bin/sh' "$installer" || download_failed "the install.sh of $RELEASE_TAG is not a shell installer"
}

# Stops where the release's root installer could not be downloaded, as
# release_asset_failed stops for an asset.
release_installer_failed() {
  release_asset_missing && build_incomplete "the public home holds no installer/install.sh at $RELEASE_TAG"
  github_request_failed "could not download installer/install.sh at $RELEASE_TAG"
}

# The stage: the build's files, downloaded and checked, in the layout the
# staged build's `tirion update stage` reads and its update installs from
# cli/ holds the platform archive as
# published, its .sha256, the .asc checked against it where one was, and
# cli/bin/tirion unpacked from it; installer/ the
# release's root installer; app/ Tirion Desktop's release record and
# its package, unpacked. A part the run does not stage is absent, and every
# entry is a regular file or a folder, never a link.

# Takes away what runs that ended without cleaning up left among the
# installation's stages: a folder a run assembled a stage in, a whole build
# once its download got far, named for the process that made it, this
# installer or `tirion update install`, once that process runs no more.
remove_ended_assemblies() {
  [ -d "$UPDATE_FOLDER/stage" ] || return 0
  for ended_assembly in "$UPDATE_FOLDER/stage"/.assembling-*; do
    [ -d "$ended_assembly" ] && [ ! -L "$ended_assembly" ] || continue
    ended_pid="${ended_assembly##*/.assembling-}"
    ended_pid="${ended_pid%%-*}"
    case "$ended_pid" in
      ''|*[!0-9]*) continue ;;
      *) ;;
    esac
    ! kill -0 "$ended_pid" 2> /dev/null || continue
    rm -rf "$ended_assembly" 2> /dev/null || true
  done
}

# Makes this run's own folder to assemble a stage in, among the
# installation's stages and for this user alone. It goes again when the run
# ends, unless the staged build moved it in place.
make_stage_assembly() {
  remove_ended_assemblies
  stage_parent="$UPDATE_FOLDER/stage"
  # A first install's folder may not be there yet: the highest folder of its
  # path that is not, which the assembly makes and takes away again.
  INSTALL_DIR_MADE_FROM=""
  made_probe="$INSTALL_DIR"
  while [ ! -e "$made_probe" ] && [ ! -L "$made_probe" ]; do
    INSTALL_DIR_MADE_FROM="$made_probe"
    made_probe="$(dirname "$made_probe")"
  done
  mkdir -p "$stage_parent" || save_failed "could not create $stage_parent"
  chmod 700 "$UPDATE_FOLDER" "$stage_parent" 2>/dev/null || true
  STAGE_ASSEMBLY="$(mktemp -d "$stage_parent/.assembling-$$-XXXXXXXX")" \
    || save_failed "could not create a folder in $stage_parent"
  STAGE_ASSEMBLY_OWNED=1
  chmod 700 "$STAGE_ASSEMBLY"
}

# Takes this run's assembly folder away, with the folders made for it that
# hold nothing else, the install folder and those above it among them where
# this run made them.
discard_stage_assembly() {
  [ "$STAGE_ASSEMBLY_OWNED" -eq 1 ] || return 0
  STAGE_ASSEMBLY_OWNED=0
  rm -rf "$STAGE_ASSEMBLY"
  rmdir "$UPDATE_FOLDER/stage" "$UPDATE_FOLDER" 2>/dev/null || true
  [ -n "$INSTALL_DIR_MADE_FROM" ] || return 0
  made_folder="$INSTALL_DIR"
  while rmdir "$made_folder" 2>/dev/null && [ "$made_folder" != "$INSTALL_DIR_MADE_FROM" ]; do
    made_folder="$(dirname "$made_folder")"
  done
}

# Downloads the platform archive and its checksum into artifact_dir, and its
# detached signature into signature_dir where this run checks the archive's
# signature.
download_platform_archive() {
  [ ! -f "$artifact_dir/$ARCHIVE" ] || return 0
  cli_download_label=""
  [ "$ARCHIVE" != "$XZ_ARCHIVE" ] || cli_download_label="Tirion CLI"
    download_release_archive
    return 0
}

# Stages the CLI: the platform archive held to its published checksum and,
# where one was downloaded, to its detached signature, as a release's are
# held (signature_good), then the tirion it holds, with its macOS signature
# and, on ARM Linux, its native image checked. What the unpacking tools say stays
# off the terminal: an unpack that fails says why in words of its own
# (unpack_failure), the first line they said as its cause, and a run whose
# copy could not be written says so as any save in the install folder does.
stage_cli() {
  download_platform_archive
  # A driver that stages alone reads the check as a step of its own; a run
  # that installs says it as it places the stage.
  [ "$RUN_MODE" != stage_only ] || emit_step verify "Checking Tirion CLI"
  stage_cli_expected="$(awk '{ print $1; exit }' "$artifact_dir/$ARCHIVE.sha256" | tr 'A-F' 'a-f')"
  printf '%s' "$stage_cli_expected" | grep -Eq '^[0-9a-f]{64}$' \
    || download_failed "$ARCHIVE.sha256 holds no SHA-256 digest"
  [ "$(sha256_file "$artifact_dir/$ARCHIVE")" = "$stage_cli_expected" ] \
    || download_failed "$ARCHIVE does not match its published SHA-256, $stage_cli_expected"
    check_release_archive
  stage_cli_folder="$STAGE_ASSEMBLY/cli"
  mkdir -p "$stage_cli_folder/bin" \
    && cp "$artifact_dir/$ARCHIVE" "$artifact_dir/$ARCHIVE.sha256" "$stage_cli_folder/" \
    || save_failed "could not copy $ARCHIVE into $stage_cli_folder"
  if [ -n "$signature_dir" ]; then
    cp "$signature_dir/$ARCHIVE.asc" "$stage_cli_folder/" \
      || save_failed "could not copy $ARCHIVE.asc into $stage_cli_folder"
  fi
  stage_cli_status=0
  if [ "$ARCHIVE" = "$XZ_ARCHIVE" ]; then
    xz_file "$stage_cli_folder/$ARCHIVE" || download_failed "$ARCHIVE is not a complete XZ file"
    stage_cli_said="$(xz_tar -xvf "$stage_cli_folder/$ARCHIVE" -C "$stage_cli_folder/bin" tirion 2>&1)" \
      || stage_cli_status=$?
    if [ "$stage_cli_status" -eq 0 ] && ! one_cli_member "$stage_cli_said"; then
      download_failed "$ARCHIVE did not unpack exactly one tirion"
    fi
    set -- xz_tar -xOf "$stage_cli_folder/$ARCHIVE" tirion
  else
    stage_cli_said="$(tar -xzf "$stage_cli_folder/$ARCHIVE" -C "$stage_cli_folder/bin" tirion 2>&1)" \
      || stage_cli_status=$?
    set -- tar -xzOf "$stage_cli_folder/$ARCHIVE" tirion
  fi
  if [ "$stage_cli_status" -ne 0 ]; then
    unpack_failure "$stage_cli_folder/$ARCHIVE" "$stage_cli_expected" tar "$stage_cli_said" "$stage_cli_status" "$@"
    [ "$UNPACK_KIND" != unwritable ] || save_failed "$UNPACK_SAID"
    unpack_failure_words "$UNPACK_KIND" tar
    FAILURE_DETAIL="$UNPACK_SAID"
    err "Couldn't unpack $(selected_build) · nothing changed · $UNPACK_REASON · $UNPACK_STEP"
  fi
  [ -f "$stage_cli_folder/bin/tirion" ] && [ ! -L "$stage_cli_folder/bin/tirion" ] \
    || build_incomplete "$ARCHIVE holds no tirion"
  chmod 755 "$stage_cli_folder/bin/tirion"
  verify_installed_platform_signature "$stage_cli_folder/bin"
  native_program_matches_platform "$stage_cli_folder/bin/tirion" \
    || download_failed "$ARCHIVE holds no native $PLATFORM_LABEL tirion"
}

# Stages the release's root installer, which the update runs once
# Tirion is on the new build, for new shells and the update channel.
stage_root_installer() {
  [ -f "$tmpdir/install.sh" ] || fetch_root_installer
  mkdir -p "$STAGE_ASSEMBLY/installer" \
    && cp "$tmpdir/install.sh" "$STAGE_ASSEMBLY/installer/install.sh" \
    || save_failed "could not copy install.sh into $STAGE_ASSEMBLY/installer"
}

# Whether this run must stage Tirion Desktop or stage nothing: a driver asks
# for the app unless it passes --no-app, and a person by --app or by having
# the app installed with this copy.
desktop_required() {
  [ "$RUN_MODE" != pasted ] || desktop_explicit
}

# Stages Tirion Desktop: the release's package for this platform, held to
# the size and SHA-256 its desktop manifest names and unpacked as the update
# installs it, beside the release record. Where it cannot be staged, a run
# that requires it stops before anything changes, and any other stages the
# CLI alone after one warning, the note the install's result follows.
stage_desktop() {
  desktop_wanted || return 0
  DESKTOP_STATE="$tmpdir/desktop-state"
  rm -f "$DESKTOP_STATE" "$tmpdir/desktop-error"
  desktop_skip_reason
  if [ -n "$DESKTOP_SKIP_REASON" ]; then
    ! desktop_required || err "$DESKTOP_SKIP_FAILED"
    warning "$DESKTOP_SKIP_NOTE" app
    return 0
  fi
  set +e
  (
    set -e
    EVENT_SCOPE=app
    COLOR_STDERR=0
    trap desktop_part_ended EXIT
    stage_desktop_steps
  ) 2> "$tmpdir/desktop-error"
  desktop_status=$?
  set -e
  if [ "$desktop_status" -eq 0 ] && [ -z "$(desktop_state_value failure)" ]; then
    STAGED_APP_RELEASE="$(desktop_state_value version)"
    return 0
  fi
  rm -rf "$STAGE_ASSEMBLY/app"
  show_desktop_failure_details
  desktop_failure_words
  if desktop_required; then
    FAILURE_KIND="$DESKTOP_FAILED_KIND"
    FAILURE_DETAIL="$DESKTOP_CAUSE"
    err "$DESKTOP_FAILED"
  fi
  warning "$DESKTOP_NOTE" app "$DESKTOP_CAUSE"
}

# The app's part of the stage, in stage_desktop's subshell: app/release.json,
# and the package unpacked, app/<name>.app on macOS with its Developer ID
# signature checked, app/package on Linux with the libraries it needs. Once
# the build is found, a failure is its download's or its check's, or its
# unpack's, whose tool's lines stay off the terminal (desktop_unpack_failed).
stage_desktop_steps() {
  select_desktop_build
  desktop_state phase download
  desktop_state selected "$DESKTOP_VERSION"
  desktop_download_label=""
  [ "$DESKTOP_FILE" != "$DESKTOP_XZ_FILE" ] || desktop_download_label="$DESKTOP_APP_LABEL"
    info "$DESKTOP_APP_LABEL: version $DESKTOP_VERSION"
    info "Downloading ${desktop_download_label:-$DESKTOP_FILE}$(desktop_size_note "$DESKTOP_FILE")"
    DOWNLOAD_EVENT_ID=app
    DOWNLOAD_EVENT_NAME="$DESKTOP_FILE"
    download_release_desktop "$tmpdir/desktop-package"
    # What the line says is what was checked: where no release signature
    # is, as on a Mac without gpg, the manifest's size and SHA-256 alone,
    # and the app's Developer ID signature below.
    if release_signatures_checked; then
      info "Verified ${desktop_download_label:-$DESKTOP_FILE} against the release's signed manifest"
    else
      info "Verified ${desktop_download_label:-$DESKTOP_FILE} against the size and SHA-256 $DESKTOP_MANIFEST names"
    fi
  desktop_unpacked="$tmpdir/desktop-unpacked"
  rm -rf "$desktop_unpacked"
  mkdir -p "$desktop_unpacked" "$STAGE_ASSEMBLY/app"
  desktop_unpack_status=0
  if [ "$DESKTOP_PLATFORM" = macos ]; then
    require ditto
    require codesign
  fi
  if [ "$DESKTOP_FILE" = "$DESKTOP_XZ_FILE" ]; then
    xz_file "$desktop_package" || desktop_fail "$DESKTOP_FILE is not a complete XZ file"
    desktop_tar_options=-xf
    [ "$DESKTOP_PLATFORM" != macos ] || desktop_tar_options=-xpf
    desktop_unpack_said="$(xz_tar "$desktop_tar_options" "$desktop_package" -C "$desktop_unpacked" 2>&1)" || desktop_unpack_status=$?
    [ "$desktop_unpack_status" -eq 0 ] \
      || desktop_unpack_failed tar "$desktop_unpack_said" "$desktop_unpack_status" xz_tar -xOf "$desktop_package"
  elif [ "$DESKTOP_PLATFORM" = macos ]; then
    # macOS's tar reads a ZIP archive too, which ditto has no way to read
    # without writing.
    desktop_unpack_said="$(ditto -x -k "$desktop_package" "$desktop_unpacked" 2>&1)" || desktop_unpack_status=$?
    [ "$desktop_unpack_status" -eq 0 ] \
      || desktop_unpack_failed ditto "$desktop_unpack_said" "$desktop_unpack_status" tar -xOf "$desktop_package"
  else
    desktop_unpack_said="$(tar -xzf "$desktop_package" -C "$desktop_unpacked" 2>&1)" || desktop_unpack_status=$?
    [ "$desktop_unpack_status" -eq 0 ] \
      || desktop_unpack_failed tar "$desktop_unpack_said" "$desktop_unpack_status" tar -xzOf "$desktop_package"
  fi
  case "$DESKTOP_PLATFORM" in
    macos)
      find_macos_package_app "$desktop_unpacked"
      ditto "$MACOS_PACKAGE_APP" "$STAGE_ASSEMBLY/app/$DESKTOP_APP_NAME.app" \
        || desktop_fail "could not stage $DESKTOP_APP_LABEL"
      verify_desktop_signature "$STAGE_ASSEMBLY/app/$DESKTOP_APP_NAME.app"
      info "Verified $DESKTOP_APP_LABEL's SonarSource Developer ID signature"
      ;;
    linux)
      desktop_root="$desktop_unpacked/tirion-desktop-$DESKTOP_VERSION-linux-$DESKTOP_PACKAGE_ARCH"
      [ -d "$desktop_root" ] || desktop_fail "$DESKTOP_FILE holds no tirion-desktop-$DESKTOP_VERSION-linux-$DESKTOP_PACKAGE_ARCH folder"
      [ -f "$desktop_root/bin/tirion-desktop" ] || desktop_fail "the Linux package holds no bin/tirion-desktop"
      [ -f "$desktop_root/share/applications/$DESKTOP_APP_ID.desktop" ] \
        || desktop_fail "the Linux package holds no desktop entry"
      check_desktop_libraries "$desktop_root/bin/tirion-desktop"
      mv "$desktop_root" "$STAGE_ASSEMBLY/app/package" || desktop_fail "could not stage $DESKTOP_APP_LABEL"
      ;;
    *)
      # desktop_layout names no other platform; a stage without the app's
      # package must not go on as if it held one.
      desktop_fail "$DESKTOP_APP_LABEL has no package for this system"
      ;;
  esac
  [ -z "$(find "$STAGE_ASSEMBLY/app" -type l 2>/dev/null | head -n 1)" ] \
    || desktop_fail "$DESKTOP_FILE holds a link, which an update does not install"
  cp "$tmpdir/desktop-record/release.json" "$STAGE_ASSEMBLY/app/release.json" \
    || desktop_fail "could not stage $DESKTOP_APP_LABEL's release record"
  desktop_state version "$DESKTOP_VERSION"
}

# The variables the update runs the release's root installer with
# once Tirion is on the new build, by the names that installer reads, so it
# sets up new shells and records the update channel as this installer would.
# The update puts the files in place itself, so the root installer only sets
# up the tirion it finds; where the files come from and where its progress goes
# are the update's own. Only this run can tell the shell that launched it, a
# startup file named for it, and whether new shells are set up at all.
stage_environment_names() {
  printf '%s\n' TIRION_TELEMETRY_CONTEXT TIRION_INSTALL_CURRENT TIRION_INSTALL_EXPECTED_VERSION \
    TIRION_INSTALL_LABEL TIRION_INSTALL_REQUIRE_DEVELOPER_ID TIRION_INSTALL_PATH_UPDATE TIRION_INSTALL_ENV \
    TIRION_INSTALL_ENV_ID TIRION_INSTALL_ENV_LABEL TIRION_INSTALL_ENV_FILE TIRION_INSTALL_FISH_CONFIG \
    TIRION_INSTALL_MANAGED_BY TIRION_INSTALL_SHELL TIRION_INSTALL_SHELL_PROFILE TIRION_INSTALL_CHANNEL
}

# The value of the variable $1 of those. A run names no telemetry context,
# so Tirion tells it from the build, sets nothing in new shells beside PATH,
# and records the release channel. The variables it gives no value are given
# empty rather than left out, so the update gives the root installer none of
# its own defaults for them.
stage_environment_value() {
  case "$INSTALL_SOURCE:$1" in
    release:TIRION_TELEMETRY_CONTEXT|release:TIRION_INSTALL_ENV) ;;
    release:TIRION_INSTALL_CHANNEL) printf release ;;
    *:TIRION_INSTALL_ENV_ID) printf '%s' "$ACTIVATION_ID" ;;
    *:TIRION_INSTALL_CURRENT|*:TIRION_INSTALL_REQUIRE_DEVELOPER_ID) printf 1 ;;
    *:TIRION_INSTALL_EXPECTED_VERSION) printf '%s' "$version" ;;
    *:TIRION_INSTALL_LABEL) printf '%s' "$SPEAKER" ;;
    *:TIRION_INSTALL_PATH_UPDATE)
      if [ "$NO_SHELL_UPDATE" -eq 1 ]; then printf 0; else printf 1; fi
      ;;
    *:TIRION_INSTALL_ENV_LABEL) printf '%s' "$ACTIVATION_LABEL" ;;
    *:TIRION_INSTALL_ENV_FILE) dogfood_environment_file ;;
    *:TIRION_INSTALL_FISH_CONFIG) dogfood_fish_config ;;
    *:TIRION_INSTALL_MANAGED_BY) printf '%s' "$ACTIVATION_MANAGED_BY" ;;
    *:TIRION_INSTALL_SHELL) printf '%s' "$DOGFOOD_SHELL" ;;
    *:TIRION_INSTALL_SHELL_PROFILE) printf '%s' "${TIRION_DOGFOOD_SHELL_PROFILE:-}" ;;
    *) ;;
  esac
}

# The same, as the `staged` event's environment object.
stage_environment_json() {
  stage_environment_separator='{'
  for stage_environment_name in $(stage_environment_names); do
    printf '%s%s:%s' "$stage_environment_separator" "$(json_quote "$stage_environment_name")" \
      "$(json_quote "$(stage_environment_value "$stage_environment_name")")"
    stage_environment_separator=','
  done
  printf '}'
}

# The `staged` event, last of a stage-only run's: the build staged, the app
# beside it, and $1 its stage's digest where this run placed it.
emit_staged() {
  staged_digest="${1:-}"
  staged_environment="${2:-}"
  emit_event staged "\"version\":$(json_quote "$version"),\"build\":$build_number${STAGED_APP_RELEASE:+,\"app\":$(json_quote "$STAGED_APP_RELEASE")}${staged_digest:+,\"digest\":$(json_quote "$staged_digest")}${staged_environment:+,\"environment\":$staged_environment}"
}

# This installer's own SHA-256 and contract, where it runs from a file, as
# the documented command runs it, for the stage to name the installer that
# staged it.
self_installer_digest() {
  [ -f "$0" ] && [ ! -L "$0" ] || return 0
  sed -n '1,12p' "$0" | grep -qx "# tirion-dogfood-installer-contract: $DOGFOOD_INSTALLER_CONTRACT" || return 0
  sha256_file "$0"
}

# The JSON value at the path $2 of the document in the file $1, as a string
# or a number.
json_document_value() {
  document_file="$1"
  document_path="$2"
  json_flatten "$document_file" "^$document_path\$" 2> /dev/null | json_flat_value /dev/stdin "$document_path" sn
}

# Places the assembled stage: the staged build's `tirion update stage
# --assembled` writes its manifest, with the variables the update runs the
# root installer with, checks it and the CLI in it, moves the folder in place
# under the manifest's digest and records the stage in the installation's
# journal, with the environment the update's processes start with: the
# person's own, never what a driver gave this run alone. Sets STAGED_DIGEST
# and STAGED_DIR.
place_stage() {
  set -- update stage --assembled "$STAGE_ASSEMBLY" --commit "$head_sha"
  [ -z "$commit_date_rfc3339" ] || set -- "$@" --commit-date "$commit_date_rfc3339"
  [ -z "$attempt_started_rfc3339" ] || set -- "$@" --build-started "$attempt_started_rfc3339"
  stage_installer_digest="$(self_installer_digest)"
  if [ -n "$stage_installer_digest" ]; then
    set -- "$@" --installer-digest "$stage_installer_digest" --installer-contract "$DOGFOOD_INSTALLER_CONTRACT"
  fi
  for stage_environment_name in $(stage_environment_names); do
    set -- "$@" --environment "$stage_environment_name=$(stage_environment_value "$stage_environment_name")"
  done
  # A person's run installs past paused offers, as they asked for this
  # build; a build the publishers blocked is refused all the same.
  set -- "$@" --force
  emit_step verify "Checking that Tirion $version starts"
  if (
    forget_dogfood_run_environment
    exec "$STAGE_ASSEMBLY/cli/bin/tirion" "$@" --json
  ) > "$tmpdir/placed.json" 2> "$tmpdir/placed-error"; then
    STAGED_DIGEST="$(json_document_value "$tmpdir/placed.json" /data/digest)"
  else
    placed_status=$?
    STAGED_DIGEST=""
    # The staged build's failure is said once: its one way on, where it
    # names one, and its words as the cause beside the sentence. A check
    # that stopped without words of its own has its last line as the cause.
    placed_next="$(json_document_value "$tmpdir/placed-error" /error/next)"
    placed_said="$(json_document_value "$tmpdir/placed-error" /error/message)"
    FAILURE_DETAIL="$placed_said"
    [ -n "$FAILURE_DETAIL" ] || FAILURE_DETAIL="$(tail -n 1 "$tmpdir/placed-error" 2>/dev/null)"
    FAILURE_DETAIL="${FAILURE_DETAIL:-the check of the download stopped without saying why}"
    # Where the system refused to run the checked program from the install
    # folder (program_refused_here), no run of this command again can work
    # in that folder. The shell's first line names the refusal, as bash 3.2
    # adds a line of its own after it.
    placed_refused=0
    if program_refused_here "$STAGE_ASSEMBLY/cli/bin/tirion" "$placed_status" "$placed_said"; then
      placed_refused=1
      placed_words="$(sed -n '1p' "$tmpdir/placed-error" 2>/dev/null)"
      FAILURE_DETAIL="${placed_words:-$FAILURE_DETAIL}"
    fi
    discard_stage_assembly
    # The stage step takes the installation's update lock: while another
    # process holds it, its answer, which names that process, is the cause.
    if [ "$(json_document_value "$tmpdir/placed-error" /error/code)" = install_busy ]; then
      FAILURE_KIND=busy
      err "Can't install Tirion while another Tirion update is still running · nothing changed · run this command again once it ends"
    fi
    if [ "$placed_refused" -eq 1 ]; then
      err "Couldn't install Tirion $version · nothing changed · $INSTALL_DIR can't run programs · set $INSTALL_DIR_VARIABLE to a folder that can run programs, then run this command again"
    fi
    err "Couldn't download and check Tirion $version · nothing changed · ${placed_next:-run this command again}"
  fi
  if ! printf '%s' "$STAGED_DIGEST" | grep -Eq '^[0-9a-f]{64}$'; then
    FAILURE_DETAIL="the check of the download named no download"
    err "Couldn't download and check Tirion $version · nothing changed · run this command again"
  fi
  STAGED_DIR="$UPDATE_FOLDER/stage/$STAGED_DIGEST"
  STAGE_ASSEMBLY_OWNED=0
}

# Hands a person's run to the staged build: its `tirion update install
# --from-stage` installs the stage as one update transaction, and tells by
# the folder whether that is an update or a first install. Over an
# installation it asks the one question and moves the background service,
# every terminal and Tirion Desktop to the new build; into a folder with no
# tirion it asks nothing, as nothing runs to stop, and the person chose by
# running this command. --quit-app is the person's answer where nobody can
# be asked, as Tirion Desktop's own Update gives it: the update quits Tirion
# Desktop for its part and restarts what runs, which a run that cannot ask
# says with --yes; at a terminal the staged build asks all the same. This
# run's files go first, and the staged build takes the terminal.
hand_over_to_stage() {
  set -- update install --from-stage "$STAGED_DIGEST" --install-dir "$INSTALL_DIR"
  # A run piped to sh, as the public install command runs, reads its own
  # script on its input: the staged build asks its question at the terminal
  # the person runs it from, as a run from a file does.
  handover_from_terminal=0
  if [ ! -t 0 ] && [ -t 1 ] && [ -t 2 ] && has_controlling_terminal; then
    handover_from_terminal=1
  fi
  if [ "$QUIT_APP" -eq 1 ]; then
    set -- "$@" --quit-app
    { { [ -t 0 ] || [ "$handover_from_terminal" -eq 1 ]; } && [ -t 1 ] && [ -t 2 ]; } \
      || set -- "$@" --yes
  fi
  info "Tirion $version is ready to install · nothing changed yet"
  stop_download_progress
  rm -rf "$tmpdir"
  trap - EXIT
  if [ "$handover_from_terminal" -eq 1 ]; then
    exec "$STAGED_DIR/cli/bin/tirion" "$@" < /dev/tty
  fi
  exec "$STAGED_DIR/cli/bin/tirion" "$@"
}

# The update that stands in the installation's journal, if any, which an
# uninstall reads before it removes the update's folder, in
# STANDING_UPDATE: `open` while a transaction is under way or a coordinator
# waits to start one, `owing` for one that ended still owing something to
# put right, `unreadable` for a journal no build can read, a file that is no
# JSON document or names no phase, with why in STANDING_CAUSE, and empty
# otherwise. STANDING_RELEASE names the build it installs, and
# STANDING_APP_ONLY is 1 where what it owes is Tirion Desktop's part alone. A
# session's continuation (continue_session) is no debt here: the service
# owes it until the person answers the question the update's stop left, or
# the session's next turn settles it, which is that session's work, kept with
# the data, and which no recovery of the installation settles.
read_standing_update() {
  STANDING_UPDATE=""
  STANDING_RELEASE=""
  STANDING_CAUSE=""
  STANDING_APP_ONLY=0
  [ -e "$UPDATE_JOURNAL" ] || return 0
  if [ ! -f "$UPDATE_JOURNAL" ] || [ ! -r "$UPDATE_JOURNAL" ]; then
    STANDING_UPDATE=unreadable
    STANDING_CAUSE="it isn't a file this user can read"
    return 0
  fi
  if ! standing_listing="$(json_flatten "$UPDATE_JOURNAL" \
      '^/(phase|to|coordinator)$|^/failure/owed/[0-9]+(/kind)?$|^/inherited/[0-9]+(/kind)?$|^/operations/[0-9]+/(state|kind)$|^/attempts/[0-9]+/outcome$' \
      2> /dev/null)"; then
    STANDING_UPDATE=unreadable
    STANDING_CAUSE="it isn't a JSON document"
    return 0
  fi
  STANDING_RELEASE="$(standing_value /to)"
  standing_phase="$(standing_value /phase)"
  if [ -z "$standing_phase" ]; then
    STANDING_UPDATE=unreadable
    STANDING_CAUSE="it names no phase"
    return 0
  fi
  case "$standing_phase" in
    done|rolled_back|failed)
      # What it owes, its failure's debts, those it inherited and its
      # operations still open, a session's continuation aside: `owing app`
      # where all of it is Tirion Desktop's part, its quit, its install, its
      # opening or the record's lines of it, and `owing` otherwise.
      standing_owed="$(printf '%s\n' "$standing_listing" | awk -F '\t' '
          function app(kind) { return kind ~ /^(quit_app|install_app|reopen_app|write_app_record)$/ }
          $1 ~ /^\/(failure\/owed|inherited)\/[0-9]+$/ { debt[$1] = 1 }
          $1 ~ /^\/(failure\/owed|inherited|operations)\/[0-9]+\/kind$/ { at = $1; sub(/\/kind$/, "", at); kind[at] = $3 }
          $1 ~ /^\/operations\/[0-9]+\/state$/ && $3 != "done" && $3 != "reconciled" { at = $1; sub(/\/state$/, "", at); debt[at] = 1 }
          END {
            for (at in debt) {
              if (kind[at] == "continue_session") continue
              owing = 1
              if (!app(kind[at])) other = 1
            }
            if (owing) print (other ? "owing" : "owing app")
          }
        ')"
      case "$standing_owed" in
        owing*) STANDING_UPDATE=owing ;;
        *) ;;
      esac
      [ "$standing_owed" != "owing app" ] || STANDING_APP_ONLY=1
      ;;
    staged)
      if printf '%s\n' "$standing_listing" | awk -F '\t' '
          $1 == "/coordinator" && $2 == "o" { found = 1 }
          $1 ~ /\/outcome$/ && ($3 == "pending" || $3 == "claimed") { found = 1 }
          END { exit !found }
        '; then
        STANDING_UPDATE=open
      fi
      ;;
    *) STANDING_UPDATE=open ;;
  esac
}

# The string at the path $1 of the journal's listing that read_standing_update
# read; nothing where the listing holds none.
standing_value() {
  standing_path="$1"
  printf '%s\n' "$standing_listing" | awk -F '\t' -v wanted="$standing_path" '$1 == wanted && $2 == "s" { print $3; exit }'
}

# The tirion in place says its version, in previous_version and, as a release,
# previous_release, waited for however long it takes; one that does not is
# installed again where the ownership record names it, and refused before
# anything is downloaded otherwise (replace_recorded_tirion_or_refuse).
read_installed_version() {
  previous_version="not installed"
  if install_folder_holds_tirion; then
    detected_status=0
    detected_version="$(
      TIRION_DISABLE_TELEMETRY=1 TIRION_DISABLE_UPDATE_CHECK=1 \
        "$INSTALL_DIR/tirion" --version 2>/dev/null
    )" || detected_status=$?
    if [ "$detected_status" -eq 0 ] && [ -n "$detected_version" ]; then
      previous_version="$detected_version"
    elif [ "$detected_status" -eq 0 ]; then
      replace_recorded_tirion_or_refuse "it printed no version"
    else
      # What it said as it failed, which a run again asks it.
      detected_cause="$(
        TIRION_DISABLE_TELEMETRY=1 TIRION_DISABLE_UPDATE_CHECK=1 \
          "$INSTALL_DIR/tirion" --version 2>&1 >/dev/null | sed -n '/[^[:space:]]/p' | tail -n 1
      )" || true
      replace_recorded_tirion_or_refuse "${detected_cause:-it exited with status $detected_status}"
    fi
  fi
  previous_release="$(printf '%s\n' "$previous_version" \
    | sed -n 's/^tirion \([0-9][0-9]*\(\.[0-9][0-9]*\)*\)\(+.*\)\{0,1\}$/\1/p')"
}

# Has the tirion in place settle the update its record says stands, before the
# run reads what is installed and decides what is left to do: `tirion update
# recover` puts back or finishes an update a kill or a power loss cut short,
# as every start of Tirion does, which the version alone does not show. It
# takes the update lock itself, so the run holds none meanwhile. The end of
# an update it settled is said once, in the build's own words, where this
# run is the one to say it. One it cannot settle, as one another process
# still runs, stops the run before anything is downloaded, so nothing is
# called current. A tirion that doesn't start settles nothing: the staged
# build that replaces it reads the record itself as it places the stage.
settle_last_update() {
  [ "$previous_version" != "$INSTALLED_VERSION_UNREAD" ] || return 0
  info "Checking Tirion's last update"
  if ! ask_installed_tirion "$INSTALL_DIR/tirion" update recover; then
    FAILURE_DETAIL="$TIRION_CAUSE"
    if [ "$TIRION_CODE" = update_in_progress ]; then
      FAILURE_KIND=busy
      err "Can't install Tirion while another Tirion update is still running · nothing changed · run this command again once it ends"
    fi
    err "Couldn't finish Tirion's last update · nothing changed · ${TIRION_STEP:-run this command again}"
  fi
  [ "$(tirion_answer_value /data/reported b)" = true ] || return 0
  settled_report="$(tirion_answer_value /data/report)"
  [ -z "$settled_report" ] || info "$settled_report"
}

# Whether the CLI in place, the selected build, needs nothing more, whatever
# Help files an earlier install left there: Tirion Desktop is current
# where this installer put it, left out, or not to be put here. Sets
# CURRENT_APP_OUTCOME to what became of the app.
nothing_left_to_update() {
  CURRENT_APP_OUTCOME=not_installed
  desktop_wanted || return 0
  desktop_skip_reason
  if [ -n "$DESKTOP_SKIP_REASON" ]; then
    # A person who asked for the app with --app, where none is in place, is
    # refused it as a run that stages it is, a record that names an app that
    # is gone included; an app the installation keeps stays as it is, its
    # note said, as nothing has to move.
    [ "$APP_REQUESTED" -eq 0 ] \
      || { [ -n "$DESKTOP_RECORDED_PATH" ] && [ -f "$DESKTOP_EXECUTABLE" ]; } \
      || err "$DESKTOP_SKIP_FAILED"
    CURRENT_APP_OUTCOME=skipped
    return 0
  fi
  if [ -z "$DESKTOP_RECORDED_PATH" ]; then
    # A Tirion Desktop no record names, as after an uninstall of the app
    # alone, is still to install: the update this run hands the stage to
    # puts it where a new one goes.
    return 1
  fi
  DESKTOP_STATE="$tmpdir/desktop-state"
  rm -f "$DESKTOP_STATE" "$tmpdir/desktop-error"
  ( set -e; EVENT_SCOPE=app; select_desktop_build; desktop_state version "$DESKTOP_VERSION" ) \
    2> "$tmpdir/desktop-error" || return 1
  [ "$(desktop_state_value version)" = "$DESKTOP_RECORDED_VERSION" ] \
    && [ -f "$DESKTOP_EXECUTABLE" ] \
    && [ "$(sha256_file "$DESKTOP_EXECUTABLE")" = "$DESKTOP_RECORDED_SHA256" ] \
    && native_program_matches_platform "$DESKTOP_EXECUTABLE" \
    || return 1
  CURRENT_APP_OUTCOME=current
}

# Sets the tirion in place, the selected build, up as an update sets up the
# build it installs: the release's root installer, run with the
# variables the update runs it with, checks that tirion, sets up new shells and
# records the update channel. A re-run so puts back the shell setup a startup
# file lost, and names a file it cannot change with the lines to add by
# hand. Its events, but a failure, which this installer reports itself, join
# this installer's.
set_up_current_installation() {
  [ -f "${installer:-}" ] || fetch_root_installer
  # The root installer waits for the tirion in place to answer, for as long as
  # that takes, so the run says first what it waits for.
  info "Checking Tirion $version in $INSTALL_DIR"
  SHELL_SETUP_STARTED=1
  setup_events="$tmpdir/install-events.jsonl"
  : > "$setup_events"
  setup_status=0
  # The update lock's input stays this run's alone: nothing the root
  # installer leaves running keeps the lock past this run.
  (
    for setup_name in $(stage_environment_names); do
      export "$setup_name=$(stage_environment_value "$setup_name")"
    done
    export TIRION_INSTALL_DIR="$INSTALL_DIR" TIRION_INSTALL_EVENTS_FILE="$setup_events"
    exec sh "$installer" 9>&-
  ) 2> "$tmpdir/install-error" || setup_status=$?
  if [ -n "$DOGFOOD_EVENTS_FILE" ] && [ -s "$setup_events" ]; then
    grep -v '"event":"failed"' "$setup_events" >> "$DOGFOOD_EVENTS_FILE" 2>/dev/null || true
  fi
  [ "$setup_status" -ne 0 ] || return 0
  cat "$tmpdir/install-error" >&2
  err "Couldn't check Tirion $version in $INSTALL_DIR · nothing changed · run this command again with --repair"
}

# The person's step once the installation is set up, as a first install's
# end says it: a new terminal finds tirion once new shells are set up; where
# they were left as they were, by --no-shell-update, or the setup warned that
# they may not find this tirion, the command line runs by its path.
current_installation_next_step() {
  if [ "$NO_SHELL_UPDATE" -eq 0 ] \
      && ! grep -q '"event":"warning","kind":"path"' "$setup_events" 2>/dev/null; then
    printf '%s' "open a new terminal, then run \`tirion\`"
    return 0
  fi
  # The backticks are the sentence's own, around the command.
  # shellcheck disable=SC2016
  printf 'run `%s`' "$(command_word "$INSTALL_DIR/tirion")"
}

# Says the installation is current, as nothing_left_to_update found it, once
# set_up_current_installation set it up again, the update lock held while it
# records the choice of the shell setup and sets it up.
report_current_installation() {
  [ -f "${installer:-}" ] || fetch_root_installer
  hold_update_lock install "nothing changed"
  record_shell_update_choice
  keep_update_lock "Tirion $version stays installed as it was"
  set_up_current_installation
  release_update_lock
  printf '\n'
  success "$current_build_message"
  summary_line 'Installed' "$previous_version"
  summary_line "$LOCATION_SUMMARY_LABEL" "$INSTALL_DIR"
  summary_line "$VERIFIED_SUMMARY_LABEL" "executables"
  summary_line 'Status' 'No download or reinstall was needed.'
  summary_line 'Next' "$(current_installation_next_step)"
  case "$CURRENT_APP_OUTCOME" in
    current)
      # Tirion Desktop's own line, as an install that checked it says it.
      printf '\n'
      success "$DESKTOP_APP_LABEL is current."
      summary_line "$DESKTOP_SUMMARY_LABEL" "$DESKTOP_RECORDED_VERSION at $DESKTOP_RECORDED_PATH"
      emit_app current "$DESKTOP_RECORDED_VERSION"
      ;;
    skipped)
      warning "$DESKTOP_SKIP_NOTE" app
      emit_app skipped "$DESKTOP_RECORDED_VERSION" "$DESKTOP_SKIP_REASON"
      ;;
    *) emit_app not_installed ;;
  esac
  emit_event 'done' "\"outcome\":\"current\",\"version\":$(json_quote "$version")"
}

# Selects the public release to install, with no sign-in (select_release):
# no commit date or run start, which a release does not record.
select_release_build() {
  # No sign-in, whatever the environment holds under either name: no token
  # goes with a request (http_auth_config, wget_input), and a request
  # GitHub refuses faults no credential (describe_github_failure).
  HTTP_AUTH_TOKEN=""
  GITHUB_CREDENTIAL_SOURCE=""
  wget_config
  artifact_dir="$tmpdir/artifact"
  signature_dir=""
  commit_date_rfc3339=""
  attempt_started_rfc3339=""
  mkdir -p "$artifact_dir"
  select_release
  reject_dogfood_downgrade
  if [ -n "$REQUESTED_VERSION" ]; then
    info "Requested version: $version"
  else
    info "Latest version: $version"
  fi
}

# The run's exit trap, which main sets once the run has its download folder.
cleanup() {
  cleanup_status=$?
  stop_download_progress
  discard_stage_assembly
  release_update_lock
  # A person's run stopped by a signal, ctrl+c among them, says once that
  # nothing changed: nothing is handed over until the run ends, apart from
  # the shell setup of a current installation, which says what it did.
  if [ "$RUN_MODE" = pasted ] && [ "$cleanup_status" -ge 129 ] && [ "$cleanup_status" -le 143 ] \
      && [ "${SHELL_SETUP_STARTED:-0}" -eq 0 ]; then
    info "Stopped · nothing changed" || true
  fi
  # A run that stopped without saying why still ends its progress, in the
  # words of what it was doing, which changes nothing of the installation,
  # and with its exit status as the cause.
  if [ "$cleanup_status" -ne 0 ] && [ -n "$DOGFOOD_EVENTS_FILE" ] \
      && ! grep -Eq '"event":"(failed|done)"' "$DOGFOOD_EVENTS_FILE" 2>/dev/null; then
    stopped_text="Couldn't install Tirion · nothing changed · run this command again"
    [ -z "${version:-${promoted_version:-}}" ] \
      || stopped_text="Couldn't download and check $(selected_build) · nothing changed · run this command again"
    emit_event failed "\"kind\":\"installer\",\"text\":$(json_quote "$stopped_text"),\"detail\":$(json_quote "the installer stopped with exit status $cleanup_status")"
  fi
  if [ -n "${tmpdir:-}" ] && [ -d "$tmpdir" ]; then
    rm -rf "$tmpdir"
  fi
  trap - EXIT
  exit "$cleanup_status"
}

# The run: its arguments and checks, then an uninstall, a dry run, a stage
# alone or an install, each to its end.
main() {
  parse_arguments "$@"
  read_driver_environment
  read_github_cache_environment

  require sed
  require mktemp
  require dirname
  require cp
  require mv
  require rm
  require head
  require rmdir

  validate_absolute_path "the install folder" "$INSTALL_DIR"
  case "$INSTALL_DIR" in
    *:*) err "Can't install Tirion in $INSTALL_DIR, whose path holds a colon · nothing changed · choose a folder without one, then run this command again" ;;
    *) ;;
  esac
  if is_true "$NO_SHELL_UPDATE" "$NO_SHELL_UPDATE_VARIABLE"; then
    NO_SHELL_UPDATE=1
  else
    NO_SHELL_UPDATE=0
  fi
  # An install takes the installation's choice where this run was given none.
  # An uninstall does not: it removes the activation an earlier update wrote
  # all the same.
  if [ "$OPERATION" = install ] && [ "$SHELL_UPDATE_CHOSEN" -eq 0 ] && recorded_without_shell_update; then
    NO_SHELL_UPDATE=1
  fi

  read_desktop_record

  if [ "$OPERATION" = uninstall ]; then
    FAILURE_KEPT="$UNINSTALL_NOTHING_REMOVED"
    # It holds the installation's update lock through its last change, so no
    # update starts meanwhile, wherever there is anything of Tirion's to remove.
    trap release_update_lock EXIT
    if install_folder_holds_anything_of_tirion; then
      hold_update_lock uninstall "$FAILURE_KEPT"
    fi
    # Holding the lock, it reads the update record. An update's coordinator, and
    # a recovery, hold that lock for as long as they run, so an update the
    # record leaves open is one no process runs any more: an uninstall of
    # everything removes it with the update's folder, as it does a record no
    # build can read and what an update owes Tirion Desktop alone. An update that
    # still owes the installation's own files or services stops it while a tirion
    # is there to finish it, with `tirion update recover`, which does what every
    # start of Tirion does; with none, nothing can, and the uninstall removes it
    # too. Removing Tirion Desktop alone leaves the update to the installation,
    # so it waits for an update that did not finish.
    read_standing_update
    standing_tirion="$INSTALL_DIR/tirion"
    case "$standing_tirion" in
      *[!A-Za-z0-9_./:@%+=,-]*) standing_tirion="$(shell_quote "$standing_tirion")" ;;
      *) ;;
    esac
    standing_to="${STANDING_RELEASE:+ to $STANDING_RELEASE}"
    case "$STANDING_UPDATE" in
      open|owing)
        if [ "$APP_REQUESTED" -eq 1 ]; then
          # With no app on record there is nothing to remove, as it says.
          if [ -n "$DESKTOP_RECORDED_PATH" ] && install_folder_holds_tirion; then
            err "Can't remove $DESKTOP_APP_LABEL alone while the update$standing_to hasn't finished · nothing was removed · run \"$standing_tirion update recover\", then run this command again"
          elif [ -n "$DESKTOP_RECORDED_PATH" ]; then
            err "Can't remove $DESKTOP_APP_LABEL alone while the update$standing_to hasn't finished · nothing was removed · run this command again without --app, which removes all of Tirion"
          fi
        elif [ "$STANDING_UPDATE" = owing ] && [ "$STANDING_APP_ONLY" -ne 1 ] && install_folder_holds_tirion; then
          err "Can't uninstall Tirion while it still has to finish the update$standing_to · nothing was removed · run \"$standing_tirion update recover\", then run this command again"
        elif [ "$STANDING_UPDATE" = owing ]; then
          info "The update$standing_to still had something to put right · the uninstall removes it with Tirion's update files"
        else
          info "The update$standing_to didn't finish · the uninstall removes it with Tirion's update files"
        fi
        ;;
      unreadable)
        [ "$APP_REQUESTED" -eq 1 ] \
          || warning "Tirion's update record at $UPDATE_JOURNAL can't be read · the uninstall removes it with Tirion's update files" other "$STANDING_CAUSE"
        ;;
      *) ;;
    esac
    if [ "$APP_REQUESTED" -eq 1 ]; then
      uninstall_desktop_only
    else
      uninstall_dogfood
    fi
    exit 0
  fi

  select_environment_shell

  require awk
  require sort
  require grep
  require tr
  require uname
  require mkdir
  require chmod
  require tail
  require cat
  require wc
  detect_platform_artifact
  [ "$PLATFORM_ARTIFACT" != tirion-linux-arm64-musl ] || require od
  select_http_client
  require_unpacking_tools

  read_installed_version

  # A person's run never leaves the app the installation holds on another
  # build. The staged build's stage step takes the update lock and reads the
  # update record itself when it places the stage.
  if [ "$RUN_MODE" != stage_only ] && [ "$NO_APP" -eq 1 ] && [ -n "$DESKTOP_RECORDED_PATH" ]; then
    err "Can't leave out $DESKTOP_APP_LABEL, which this installation holds at $DESKTOP_RECORDED_PATH and updates with it · nothing changed · run this command again without --no-app"
  fi

  printf '\n'
  heading "$HEADING_NAME installer"
  printf '\n'
  info "Platform: $PLATFORM_LABEL"
  info "Install directory: $INSTALL_DIR"
  # A person's run that finds the record of an update has the tirion in place
  # settle it first, then reads again what is installed and goes on from that.
  if [ "$RUN_MODE" = pasted ] && [ "$DRY_RUN" -eq 0 ] && install_folder_holds_tirion \
      && { [ -e "$UPDATE_JOURNAL" ] || [ -L "$UPDATE_JOURNAL" ]; }; then
    settle_last_update
    read_installed_version
  fi
  info "Previous version: $previous_version"
  if [ -n "$REQUESTED_VERSION" ]; then
    info "Checking for Tirion $REQUESTED_VERSION"
    current_build_message="You already have the requested $EDITION_NAME version."
  else
    info "Checking for the latest Tirion version"
    current_build_message="You already have the latest $EDITION_NAME version."
  fi

  if ! tmpdir="$(mktemp -d 2>/dev/null || mktemp -d -t "$TEMPORARY_NAME" 2>&1)"; then
    FAILURE_DETAIL="$tmpdir"
    tmpdir=""
    err "Couldn't make a folder for the download · nothing changed · set TMPDIR to a folder you can write that has free space, then run this command again"
  fi
  STAGED_APP_RELEASE=""
  # Cleanup runs once, on exit. A signal exits with its conventional status
  # rather than resuming the step it interrupted with the temporary files gone.
  trap cleanup EXIT
  setup_dogfood_signal_traps

  # Both manifests use the same platform and architecture names, even
  # when only the CLI is wanted.
  desktop_layout
  XZ_ARCHIVE=""
  if xz_supported 2>/dev/null; then
    XZ_ARCHIVE="${ARCHIVE%.tar.gz}.tar.xz"
  fi
    select_release_build
  emit_event selected "\"version\":$(json_quote "$version"),\"build\":$build_number,\"commit\":$(json_quote "$head_sha")${commit_date_rfc3339:+,\"commit_date\":$(json_quote "$commit_date_rfc3339")}${attempt_started_rfc3339:+,\"build_started\":$(json_quote "$attempt_started_rfc3339")}${previous_release:+,\"previous\":$(json_quote "$previous_release")}"
  # A dry run stops once the selection is verified and this platform's archive is
  # known to be downloadable, before anything an install would change.
  # A release's manifest named this platform's archive as it was selected.
  if [ "$DRY_RUN" -eq 1 ]; then
    printf '\n'
    success "$EDITION_NAME dry run completed; nothing changed."
    summary_line 'Selected' "$version"
      summary_line 'Download' "$ARCHIVE ($(format_download_bytes "$RELEASE_ARCHIVE_SIZE"))"
    dry_run_desktop_app || exit 1
    exit 0
  fi

  # A driver of the transaction gets the stage alone, in the folder it named,
  # and goes on from there itself.
  if [ "$RUN_MODE" = stage_only ]; then
    remove_ended_assemblies
    if [ "$APP_ONLY" -eq 0 ]; then
      stage_cli
      stage_root_installer
    fi
    stage_desktop
    emit_staged "" "$(stage_environment_json)"
    info "Downloaded and checked Tirion $version · nothing changed"
    exit 0
  fi

  # A tirion in place of the selected release, unchanged since this installer
  # put it there and native to this machine, stays: what is left to install is
  # Tirion Desktop, where it is missing or older.
  if is_current_release_line "$previous_version" "$version" \
      && native_program_matches_platform "$INSTALL_DIR/tirion" \
      && installed_tirion_is_intact \
      && nothing_left_to_update; then
    report_current_installation
    exit 0
  fi
  # The rest installs from a stage, as one update transaction the staged build
  # runs: an update of the installation in place, a current CLI's stage
  # reinstalling it, or a first install, into a folder with no tirion, with
  # nothing to stop. The staged build tells which when it places the stage, and
  # its own start check there is the one check that it starts.
  make_stage_assembly
  stage_cli
  stage_root_installer
  stage_desktop
  # The choice of the shell setup reaches the record through the update, which
  # writes it as the stage was told once the person accepted: the stage names
  # the record in place as the one it replaces.
  place_stage
  hand_over_to_stage
}

# Only this last line starts the run, and its braces only once whole: a download cut short runs none of it.
{ main "$@"; }
