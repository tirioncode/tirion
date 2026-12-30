# Copyright (C) SonarSource Sàrl
# For more information, see https://sonarsource.com/legal/
# mailto:info AT sonarsource DOT com

# tirion-dogfood-installer-contract: 4

<#
Tirion's installer for Windows. It installs, updates or removes Tirion CLI
and Tirion Desktop for the account that runs it, with no administrator
rights: run it from PowerShell opened without "Run as administrator".

It puts Tirion CLI in %LOCALAPPDATA%\Programs\tirion (-InstallDir chooses
another folder) and that folder first on your user PATH for new terminals
(-NoEnvironmentUpdate leaves your saved settings alone), and Tirion Desktop,
through its own per-user Setup, in %LOCALAPPDATA%\Programs\Tirion Desktop.
Your data stays in %LOCALAPPDATA%\Tirion. An update restarts the Tirion
programs that are running, and asks first where it would restart or stop one.

It installs Tirion's public releases from github.com/tirioncode/tirion, with
no GitHub account or token.

From a public release, before any of it is put in place, each archive and
Setup is held to the size and SHA-256 the release's manifests and .sha256
files name, and tirion.exe, tirion-sandbox-spawner.exe and the Setup each to
SonarSource's Authenticode signature; the manifests' own signatures aren't
checked here. Where an earlier update of the installation did not finish,
the installed Tirion finishes or undoes it first. The release's setup
script, installer/install.ps1 from its tag, which finishes the setup for
your account, is named by no manifest and carries no signature: the
installer checks only that what it downloaded holds that script's install
function, so the script is trusted as the repository serves it at the tag,
or as the address TIRION_RELEASE_RAW_OVERRIDE names serves it.

Options go at the end of the install command: -DryRun shows what would be
installed, -Help lists the options, and -Uninstall -KeepUserData removes
Tirion and keeps your data.

For maintainers: the rest of this comment is how the file works.

An install reads the public releases of tirioncode/tirion, with no GitHub
sign-in: the latest release, found through its manifest at
releases/latest/download with no API request, or the one -Version names
(MAJOR.MINOR.PATCH for the one public release of that version, read from the
list of releases, or the release in full). It holds the release's CLI
archive and Tirion Desktop's Setup to the SHA-256 the release's manifests
and .sha256 files name and to SonarSource's Authenticode signature, stages
them with the release's root installer, installer/install.ps1
at refs/tags/<tag>, in the installation's update folder, and records the
release channel. It downloads no Help files; the update the staged build
runs removes those an earlier install left beside the CLI. It changes nothing of the
installation itself: the staged build's own `tirion update install --from-stage`
installs the stage as one update transaction, which moves the background
service, every terminal and Tirion Desktop to the new build together. A first
install, into a folder without tirion.exe, runs the same way, with nothing to
stop and nothing to put back. The staged build decides which of the two it
is when it places the stage, and refuses a folder it cannot install into
before anything changes; a tirion.exe in place that does not answer is
installed over where the installers' record names it, and any other is
refused before anything is downloaded. -NoApp leaves the app out
where none is installed; an app the person did not ask for with -App is best
effort, so a run that cannot stage it still stages the CLI. -Repair stages
and hands over the selected build even when it is in place. Every option is
given by its name: an argument none takes, such as the POSIX installer's
--uninstall, is refused before anything changes.

TIRION_INSTALL_SOURCE, where set, must be release.
TIRION_RELEASE_API_OVERRIDE (the latest release's endpoint; the list of
releases a three-part -Version reads is the same endpoint without its
/latest, and Tirion itself reads none of it), TIRION_RELEASE_DOWNLOAD_OVERRIDE
(the folder of each tag's files, whose /latest/download beside it serves the
latest release's, and which Tirion's own update check and download read too)
and TIRION_RELEASE_RAW_OVERRIDE (where each tag's repository files are
served) point it at another source, for tests and forks, as they point the
POSIX installer.

Removal is offline and takes its own steps, under the installation's update
lock. It first asks the installed tirion.exe to take the entry that runs the
home's automations while Tirion is closed out of Task Scheduler, then cleans
the executables and environment activation; TIRION_HOME
goes only when the user explicitly confirms a data purge. -Uninstall -App removes the
app alone, and -QuitApp quits a running app without asking.

How a build drives it: the installed build's `tirion update install`, usually
older than this installer, reads the marker line above (contract 4: an
install goes only through the staged build's own update) and runs the
installer with TIRION_DOGFOOD_DRIVER=tirion-update/1, -StageOnly (beside -NoApp,
-AppOnly or -Version, and -InstallDir), TIRION_DOGFOOD_STAGE_DIR,
TIRION_DOGFOOD_EVENTS_FILE, TIRION_DOGFOOD_INSTALL_DIR and TIRION_HOME, then reads
the events, in the update progress format, which end in `staged`. A driver
that can take an XZ stage names that same folder in TIRION_DOGFOOD_XZ.
Without a match the driver gets the ZIP. Another driver protocol and a
driven run without -StageOnly or an empty folder to stage in
are refused before anything changes, with a `failed` event in the words the
person reads.
#>

[CmdletBinding(PositionalBinding = $false)]
param(
    [string] $InstallDir,
    [string] $Version,
    [switch] $NoEnvironmentUpdate,
    [switch] $Uninstall,
    [switch] $RemoveUserData,
    [switch] $KeepUserData,
    [switch] $DryRun,
    [switch] $Repair,
    [switch] $App,
    [switch] $NoApp,
    [switch] $QuitApp,
    # For `tirion update install`: stage into TIRION_DOGFOOD_STAGE_DIR and end,
    # and with -AppOnly, stage Tirion Desktop alone.
    [switch] $StageOnly,
    [switch] $AppOnly,
    [Alias('h')][switch] $Help,
    # Every argument none of the options above takes, which the run refuses
    # before anything changes (Assert-TirionDogfoodArguments). No option
    # takes an argument by its position, so the POSIX installer's spelling
    # of one, such as --uninstall, is never read as the install folder.
    [Parameter(ValueFromRemainingArguments = $true)] $ExtraArguments
)
# Where this installer takes Tirion from: 'release', the public releases.
$TirionDefaultInstallSource = 'release'
if ($Help) {
    $helpWords = @('install.ps1', '', '0.2.0', '', "`nReport a problem with this installer at https://github.com/tirioncode/tirion/issues")
    @'
Tirion installer

Usage: {0} [-NoApp | -App] [-Version VERSION] [-Repair] [options]
       {0} -Uninstall [-App] [-InstallDir PATH] [options]

With no options, install or update Tirion CLI and Tirion Desktop to the
latest{1} version. Where Tirion Desktop can't be installed, Tirion CLI
still is.

  -NoApp                Install or update Tirion CLI without Tirion Desktop;
                        refused while this installation has Tirion Desktop.
  -App                  Require Tirion Desktop: the run fails if it can't be
                        installed.
  -Version VERSION      Install a specific version.
                        You can also choose an older version explicitly.
  -Repair               Reinstall the selected version even when it is current.
  -InstallDir PATH      Choose the folder of Tirion CLI for install or uninstall.
                        Default: %LOCALAPPDATA%\Programs\tirion
  -QuitApp              With -Uninstall, quit Tirion Desktop without asking.
                        Without a terminal, approve the update and everything
                        it restarts or stops.
  -NoEnvironmentUpdate  Leave saved terminal settings unchanged, at later
                        updates too; -NoEnvironmentUpdate:$false undoes it.
  -DryRun               Show what would be installed without installing it.
  -Uninstall            Remove Tirion CLI, Tirion Desktop, terminal setup and
                        the entry that runs your automations while Tirion is
                        closed. With -App, remove only Tirion Desktop.
  -RemoveUserData       With -Uninstall, also delete saved sessions, settings,
                        and other Tirion data.
  -KeepUserData         With -Uninstall, keep saved data without prompting.
  -Help, -h             Show these options without {3}installing.

Examples: replace existing options with one of these combinations.
  -NoApp
  -DryRun
  -Version '{2}'
  -Uninstall -KeepUserData

Use the same -InstallDir when uninstalling from a custom folder.{4}
'@ -f $helpWords
    return
}
$ErrorActionPreference = 'Stop'

$TirionDogfoodExecutables = @(
    'tirion.exe',
    'tirion-sandbox-spawner.exe'
)
$TirionDogfoodInstallRecordName = '.tirion-dogfood-install'
$TirionDogfoodInstallRecordHeader = '# Managed by scripts/install-dogfood.ps1.'
# The ownership record's line for an installation whose install left the
# saved terminal settings alone, as -NoEnvironmentUpdate asks: every run,
# repair and update after it does too, until a run is given the choice again.
# Readers that predate it skip it, and an update rewrites the record keeping
# it.
$TirionDogfoodShellUpdateRecordLine = 'tirion-shell-update=0'
# The folder of the Help files an earlier install left beside the CLI, which
# the uninstall removes.
$TirionDogfoodHelpRoot = '.tirion-internal\help'
$TirionDogfoodRuntimeReleases = '.tirion.exe.releases'
$TirionDogfoodRuntimePointer = '.tirion.exe.active.json'
$TirionDogfoodRuntimeLock = '.tirion.exe.family.lock'
$TirionDogfoodReplacedLauncherPattern = '^\.tirion\.exe\.\d+\.\d+\.\d+\.tmp$'
$TirionDogfoodUserEnvironmentKey = 'HKCU:\Environment'
$TirionDogfoodDesktopLabel = 'Tirion Desktop'
# The pasted entrypoint runs in a child scriptblock. Keep platform selection
# in the same scope that Set-TirionDogfoodPlatform updates.
$script:TirionDogfoodDesktopArchitecture = 'x86_64'
$script:TirionDogfoodDesktopPackageArch = 'x86_64'
$script:TirionDogfoodWindowsArtifact = 'tirion-windows-x86-64-msvc'
$script:TirionDogfoodWindowsArchive = 'tirion-x86_64-pc-windows-msvc.zip'
$TirionDogfoodDesktopRecordFormat = 1
$TirionDogfoodDesktopSigner = 'CN="SonarSource US, Inc.", O="SonarSource US, Inc.", L=Austin, S=Texas, C=US'
$TirionDogfoodDesktopUninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\SonarSource.Tirion.Desktop_is1'
# The identity Windows shows the automations' notices under, which each
# notice writes again. Windows' own settings for that identity, under
# Notifications\Settings, hold the person's choices and are never touched.
$TirionDogfoodNoticeIdentityKey = 'HKCU:\Software\Classes\AppUserModelId\SonarSource.Tirion.Automations'
# Why the app could not be asked to quit: Windows took a close request for
# none of its windows.
$TirionDogfoodDesktopQuitRefused = 'none of its windows took a close request'

# The contract the marker line at the top names, for `tirion update install`.
$TirionDogfoodInstallerContract = 4
# The driver protocol TIRION_DOGFOOD_DRIVER names when `tirion update install`
# runs this installer, the one every build of the update transaction speaks,
# and whether this run is driven so: set from the environment when the
# installer starts.
$TirionDogfoodDriverProtocol = 'tirion-update/1'
$script:TirionDogfoodDriven = $false
# The file a driven run appends its progress events to, or '' for none.
$script:TirionDogfoodEventsPath = ''
# How this run ends once the build is staged (Initialize-TirionDogfoodDriver):
# 'pasted', a person's run, hands the stage to the staged build;
# 'stage_only' leaves it to the driver, in TIRION_DOGFOOD_STAGE_DIR.
$script:TirionDogfoodRunMode = 'pasted'
$script:TirionDogfoodStageDirectory = ''
$script:TirionDogfoodDriverXz = ''
$TirionDogfoodUpdateFolderName = '.tirion-update'
$script:TirionDogfoodReleaseVersion = ''
$script:TirionDogfoodRequestedVersion = ''
# The download a streamed download's progress events name, while it runs.
$script:TirionDogfoodDownloadEvent = $null
# The installation's update lock, which an update's coordinator holds while
# it changes the installation and an uninstall holds while it removes it, so
# neither starts while the other runs. It is not `tirion update install`'s own
# lock on its runtime files (.tirion.exe.family.lock) nor the Windows
# installer's on the folder it swaps (.tirion.install.lock beside it).
$TirionDogfoodUpdateLockName = '.tirion-update.lock'
# The separator Tirion's words put between what happened and what to do.
$TirionDogfoodJoin = ' ' + [char]0x00B7 + ' '
$TirionDogfoodPublicIssues = 'https://github.com/tirioncode/tirion/issues'
$TirionDogfoodPublicLatestApi = 'https://api.github.com/repos/tirioncode/tirion/releases/latest'
$TirionDogfoodPublicDownloads = 'https://github.com/tirioncode/tirion/releases/download'
$TirionDogfoodPublicFiles = 'https://raw.githubusercontent.com/tirioncode/tirion'
$TirionDogfoodPublicInstallCommand = '$installer = (iwr -UseBasicParsing -ErrorAction Stop ''https://raw.githubusercontent.com/tirioncode/tirion/main/install.ps1'').Content; & ([scriptblock]::Create([string] $installer))'
$TirionDogfoodPublicManifest = 'tirion-release-manifest.json'
$TirionDogfoodPublicDesktopManifest = 'tirion-desktop-manifest.json'
$TirionDogfoodPublicManifestFormat = 1

function Get-TirionDogfoodInstallSource {
    $named = $env:TIRION_INSTALL_SOURCE
    if ($named -ceq 'release') { return $named }
    return $TirionDefaultInstallSource
}

# A run of the public copy is told only to remove the variable, which leaves
# it installing the public releases.
function Assert-TirionDogfoodInstallSource {
    $named = $env:TIRION_INSTALL_SOURCE
    if (-not $named -or $named -ceq 'release') { return }
    throw ("Can't read TIRION_INSTALL_SOURCE, which is $named" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
        ('remove it, then run this command again'))
}

# Refuses a run given $Arguments, those none of this installer's options
# took, by the first of them, in the POSIX installer's words for the same
# case. An option written as the POSIX installer writes it, such as
# --uninstall or --version, is told the parameter of $Command, this run's
# installer, that PowerShell takes for it.
function Assert-TirionDogfoodArguments {
    param([AllowNull()][object[]] $Arguments, [Management.Automation.CommandInfo] $Command)
    if ($null -eq $Arguments -or $Arguments.Count -eq 0) { return }
    $first = [string]$Arguments[0]
    $wayOn = 'run it with -Help for the options it takes'
    if ($first -cmatch '\A--([A-Za-z][A-Za-z-]*)(?:=|\z)') {
        $letters = $Matches[1].Replace('-', '')
        foreach ($option in @($Command.Parameters.Keys)) {
            if ($option -ieq $letters -and $option -cne 'ExtraArguments') { $wayOn = "run it with -$option instead" }
        }
    }
    throw ("Can't run the installer with $first, which it doesn't take" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + $wayOn)
}

# Sets what a run says and reads by the source it installs from, $Source:
# the name its lines start with and its headings give, the name it gives
# itself, the install command a refusal names where only a run of it goes on
# and the same with -Uninstall, the sentence a refused driver is told, the way
# on where a check failed for no reason a run can tell, which in release mode
# names where to report it, and the client name its requests carry. Every one
# is set in the script's scope: a pasted run is a child script block of the
# person's session, whose functions read them there.
function Set-TirionDogfoodInstallSource {
    param([Parameter(Mandatory = $true)][ValidateSet('release')][string] $Source)
    $script:TirionDogfoodSource = $Source
    if ($Source -ceq 'release') {
        $script:TirionDogfoodLabel = 'Tirion'
        $script:TirionDogfoodHeadingLabel = 'Tirion'
        $script:TirionDogfoodScriptName = 'install.ps1'
        $script:TirionDogfoodInstallCommand = $TirionDogfoodPublicInstallCommand
        $script:TirionDogfoodAgainOrReport = 'run this command again, and if it fails again, report it at ' + $TirionDogfoodPublicIssues
        $script:TirionDogfoodUserAgent = 'tirion-installer'
    }
    # The same command with -Uninstall, which removes Tirion.
    $script:TirionDogfoodUninstallCommand = $script:TirionDogfoodInstallCommand + ' -Uninstall'
    # What `tirion update install` is told where this installer refuses a run it
    # asks for in a way this installer doesn't take, as the POSIX installer says
    # it: its person can't tell such runs apart and can do nothing about them
    # but run the install command, which needs no working tirion.exe, so they share
    # one sentence, what was wrong its cause beside the words.
    $script:TirionDogfoodDrivenRunRefused = "Couldn't update Tirion" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
        'run the install command: ' + $script:TirionDogfoodInstallCommand
}
Set-TirionDogfoodInstallSource -Source (Get-TirionDogfoodInstallSource)

# Whether this run installs from the public releases.
function Test-TirionDogfoodReleaseSource {
    return ($script:TirionDogfoodSource -ceq 'release')
}

# What the version of a tirion.exe in place that does not answer reads as.
$TirionDogfoodVersionUnread = 'present, but its version could not be read'
# What a run says when an executable of the installation no longer has the
# digest this installer or its runtime manifest recorded, or the installation
# can't be read, as it installs the build again, as the POSIX installer says
# it.
$TirionDogfoodMismatchWarning = "Couldn't verify the installed Tirion" + $TirionDogfoodJoin + 'installing it again'

function Test-TirionDogfoodColorSupport {
    if (Test-Path Env:NO_COLOR) { return $false }
    try { return -not [Console]::IsOutputRedirected } catch { return $false }
}

# The typographic characters this installer's words, and the CLI's it passes
# on, can hold: the join's middle dot, dashes, quotes, the ellipsis, arrows,
# check marks, bullets, box drawing and blocks.
$TirionDogfoodTypography = '[\u00A0\u00B7\u00D7\u2010-\u2015\u2018-\u201F\u2022\u2026\u202F\u2190-\u2193\u21D2\u2500-\u259F\u25CF\u26A0\u2713-\u2718]'
# Whether the console shows those as they are meant, or reads them through a
# code page as other characters: $null until a line is first written.
$script:TirionDogfoodAsciiConsole = $null

# Whether this console can show only ASCII as it is meant: its output
# encoding is not UTF-8, or Windows PowerShell writes to a redirected stream,
# which a reader decodes with a code page of its own.
function Test-TirionDogfoodAsciiConsole {
    param($Encoding, $Redirected, $Major)
    try {
        if (-not $PSBoundParameters.ContainsKey('Encoding')) { $Encoding = [Console]::OutputEncoding }
        if (-not $PSBoundParameters.ContainsKey('Redirected')) { $Redirected = [Console]::IsOutputRedirected -or [Console]::IsErrorRedirected }
        if (-not $PSBoundParameters.ContainsKey('Major')) { $Major = $PSVersionTable.PSVersion.Major }
    } catch {
        return $true
    }
    if ($null -eq $Encoding -or $Encoding.CodePage -ne 65001) { return $true }
    return ($Major -lt 6 -and [bool]$Redirected)
}

# $Text with each typographic character as the ASCII it reads as. Letters
# stay as they are, as a code page shows the ones it has.
function ConvertTo-TirionDogfoodAscii {
    param([AllowNull()][AllowEmptyString()][string] $Text)
    if (-not $Text) { return $Text }
    return [regex]::Replace($Text, $TirionDogfoodTypography, {
        param($symbol)
        $code = [int][char]$symbol.Value
        if ($code -eq 0x00A0 -or $code -eq 0x202F) { return ' ' }
        if ($code -eq 0x00D7) { return 'x' }
        if ($code -eq 0x2026) { return '...' }
        if (($code -ge 0x2018 -and $code -le 0x201B)) { return "'" }
        if (($code -ge 0x201C -and $code -le 0x201F)) { return '"' }
        if ($code -eq 0x2022 -or $code -eq 0x25CF) { return '*' }
        if ($code -eq 0x2190) { return '<-' }
        if ($code -eq 0x2191) { return '^' }
        if ($code -eq 0x2192) { return '->' }
        if ($code -eq 0x2193) { return 'v' }
        if ($code -eq 0x21D2) { return '=>' }
        if ($code -eq 0x26A0) { return '!' }
        if ($code -eq 0x2713 -or $code -eq 0x2714) { return 'ok' }
        if ($code -ge 0x2715 -and $code -le 0x2718) { return 'x' }
        if ($code -ge 0x2580) { return '#' }
        if ($code -ge 0x2500) {
            $horizontal = @(0x2500, 0x2501, 0x2504, 0x2505, 0x2508, 0x2509, 0x254C, 0x254D, 0x2550, 0x2574, 0x2576, 0x2578, 0x257A, 0x257C, 0x257E)
            $vertical = @(0x2502, 0x2503, 0x2506, 0x2507, 0x250A, 0x250B, 0x254E, 0x254F, 0x2551, 0x2575, 0x2577, 0x2579, 0x257B, 0x257D, 0x257F)
            if ($horizontal -contains $code) { return '-' }
            if ($vertical -contains $code) { return '|' }
            return '+'
        }
        # The middle dot, and the hyphens and dashes.
        return '-'
    })
}

# $Text as this console shows it as meant: as it is, or with ASCII in place
# of its typographic characters.
function Format-TirionDogfoodConsoleText {
    param([AllowNull()][AllowEmptyString()][string] $Text)
    if ($null -eq $script:TirionDogfoodAsciiConsole) { $script:TirionDogfoodAsciiConsole = Test-TirionDogfoodAsciiConsole }
    if ($script:TirionDogfoodAsciiConsole) { return (ConvertTo-TirionDogfoodAscii $Text) }
    return $Text
}

function Write-TirionDogfoodStyledLine {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Text,
        [Parameter(Mandatory = $true)][ConsoleColor] $Color
    )
    $Text = Format-TirionDogfoodConsoleText $Text
    if (Test-TirionDogfoodColorSupport) {
        Write-Host $Text -ForegroundColor $Color
    } else {
        Write-Output $Text
    }
}

function Write-TirionDogfoodHeading {
    param([Parameter(Mandatory = $true)][string] $Text)
    Write-TirionDogfoodStyledLine -Text $Text -Color Cyan
}

function Write-TirionDogfoodStatus {
    param([Parameter(Mandatory = $true)][string] $Text)
    $Text = Format-TirionDogfoodConsoleText $Text
    if (Test-TirionDogfoodColorSupport) {
        Write-Host "$($script:TirionDogfoodLabel):" -NoNewline -ForegroundColor Cyan
        Write-Host " $Text"
    } else {
        Write-Output "$($script:TirionDogfoodLabel): $Text"
    }
}

function Write-TirionDogfoodSuccess {
    param([Parameter(Mandatory = $true)][string] $Text)
    Write-TirionDogfoodStyledLine -Text $Text -Color Green
}

# A warning, which a driven run also reports as an event of its $Kind, and
# the raw cause behind it, where there is one, which goes on a cause: line of
# its own and into the event's detail, as a failure's does.
function Write-TirionDogfoodWarning {
    param(
        [Parameter(Mandatory = $true)][string] $Text,
        [ValidateSet('path', 'help', 'app', 'service', 'signature', 'channel', 'other')]
        [string] $Kind = 'other',
        [string] $Detail
    )
    Write-TirionDogfoodStyledLine -Text "$($script:TirionDogfoodLabel): $Text" -Color Yellow
    $warning = [ordered]@{ event = 'warning'; kind = $Kind; text = $Text }
    if ($Detail) {
        Write-TirionDogfoodStyledLine -Text "$($script:TirionDogfoodLabel): cause: $Detail" -Color Yellow
        $warning['detail'] = $Detail
    }
    Write-TirionDogfoodEvent $warning
}

function Write-TirionDogfoodFailure {
    param([Parameter(Mandatory = $true)][string] $Text)
    $Text = Format-TirionDogfoodConsoleText $Text
    if (Test-TirionDogfoodColorSupport) {
        Write-Host "$($script:TirionDogfoodLabel): $Text" -ForegroundColor Red
    } else {
        Write-TirionDogfoodErrorLine "$($script:TirionDogfoodLabel): $Text"
    }
}

# Whether the PowerShell host $HostName shows the person the lines this
# installer writes on the error stream only when they go through the host.
# The console host writes [Console] to the console the person reads, or to
# the file or pipe it was given, as the pipes `tirion update install` reads,
# and a program that runs PowerShell itself, the default host, reads its own
# streams. Any other host, such as PowerShell ISE, shows what goes through
# it, and [Console] there reaches no console, or one nobody sees.
function Test-TirionDogfoodHostShowsLines {
    param([string] $HostName = $Host.Name)
    return $HostName -cne 'ConsoleHost' -and $HostName -cne 'Default Host'
}

# Writes $Text as a line of the error stream, or through the host where only
# the host shows it (Test-TirionDogfoodHostShowsLines) or the stream refuses
# it, so the person who ran the command reads it.
function Write-TirionDogfoodErrorLine {
    param([AllowEmptyString()][string] $Text)
    if (-not (Test-TirionDogfoodHostShowsLines)) {
        try {
            [Console]::Error.WriteLine($Text)
            return
        } catch {
            $null = $_
        }
    }
    Write-Host $Text
}

function Write-TirionDogfoodSummaryLine {
    param(
        [Parameter(Mandatory = $true)][string] $Label,
        [Parameter(Mandatory = $true)][string] $Value
    )
    $prefix = '  {0,-10} ' -f ($Label + ':')
    $Value = Format-TirionDogfoodConsoleText $Value
    if (Test-TirionDogfoodColorSupport) {
        Write-Host $prefix -NoNewline -ForegroundColor Cyan
        Write-Host $Value
    } else {
        Write-Output ($prefix + $Value)
    }
}

# Whether `tirion update install` drives this run, from TIRION_DOGFOOD_DRIVER, and
# where its events go, from TIRION_DOGFOOD_EVENTS_FILE. A protocol this
# installer does not take is refused before anything changes, as is an
# events file it cannot name the same way from every folder. A driver asks
# for a stage alone, -StageOnly, in the empty folder TIRION_DOGFOOD_STAGE_DIR
# names, and drives the update itself; a run it asks for any other way is
# refused in words its person can act on, with what was wrong as the cause.
function Initialize-TirionDogfoodDriver {
    param([switch] $StageOnly)
    $protocol = [Environment]::GetEnvironmentVariable('TIRION_DOGFOOD_DRIVER', 'Process')
    $script:TirionDogfoodDriven = $false
    $script:TirionDogfoodEventsPath = ''
    $script:TirionDogfoodRunMode = 'pasted'
    $script:TirionDogfoodStageDirectory = ''
    $script:TirionDogfoodDriverXz = [Environment]::GetEnvironmentVariable('TIRION_DOGFOOD_XZ', 'Process')
    [Environment]::SetEnvironmentVariable('TIRION_DOGFOOD_XZ', [NullString]::Value, 'Process')
    if ($protocol) {
        # The events file comes first, so that a refusal of the protocol
        # reaches the driver as a failed event in the same words.
        $events = [Environment]::GetEnvironmentVariable('TIRION_DOGFOOD_EVENTS_FILE', 'Process')
        if ($events) {
            if (-not (Test-TirionDogfoodFullPath $events)) { throw "TIRION_DOGFOOD_EVENTS_FILE must be a full path: $events" }
            $script:TirionDogfoodEventsPath = $events
        }
        if ($protocol -cne $TirionDogfoodDriverProtocol) {
            throw (New-TirionDogfoodFailure -Kind installer -Message $TirionDogfoodDrivenRunRefused `
                -Detail "TIRION_DOGFOOD_DRIVER is $protocol, and this installer takes $TirionDogfoodDriverProtocol alone")
        }
        $script:TirionDogfoodDriven = $true
    }
    if ($StageOnly) {
        if (-not $script:TirionDogfoodDriven) {
            throw (("Can't use -StageOnly, which only tirion update passes" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
                    'run this command again without it'))
        }
        $stage = [Environment]::GetEnvironmentVariable('TIRION_DOGFOOD_STAGE_DIR', 'Process')
        if (-not $stage) {
            throw (New-TirionDogfoodFailure -Kind installer -Message $TirionDogfoodDrivenRunRefused `
                -Detail 'TIRION_DOGFOOD_STAGE_DIR names no folder to stage the build in')
        }
        $item = $null
        if (Test-TirionDogfoodFullPath $stage) { $item = Get-TirionDogfoodFileSystemItem $stage }
        if ($null -eq $item -or -not $item.PSIsContainer -or
            ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
            @(Get-TirionDogfoodDirectoryEntries $stage).Count -ne 0) {
            throw (New-TirionDogfoodFailure -Kind installer -Message $TirionDogfoodDrivenRunRefused `
                -Detail "TIRION_DOGFOOD_STAGE_DIR must name an empty folder: $stage")
        }
        $script:TirionDogfoodRunMode = 'stage_only'
        $script:TirionDogfoodStageDirectory = $stage
    } elseif ($script:TirionDogfoodDriven) {
        throw (New-TirionDogfoodFailure -Kind installer -Message $TirionDogfoodDrivenRunRefused `
            -Detail "$TirionDogfoodDriverProtocol drives the update itself, so it runs this installer with -StageOnly")
    }
    $script:TirionDogfoodKeptAnswers = Read-TirionDogfoodKeptAnswerFolder
}

# Whether this PowerShell was started to run one command and end, as
# `powershell -NoProfile -ExecutionPolicy Bypass -Command "<one-liner>"` from
# cmd.exe runs the public command: its exit status is then how cmd.exe reads
# the outcome, and `exit` closes no shell a person still uses. -NoExit before
# the command keeps that shell, and $Arguments is the process's command line.
function Test-TirionDogfoodCommandHost {
    param([string[]] $Arguments)
    if (-not $PSBoundParameters.ContainsKey('Arguments')) {
        try { $Arguments = [Environment]::GetCommandLineArgs() } catch { return $false }
    }
    foreach ($argument in @($Arguments | Select-Object -Skip 1)) {
        if ($argument -notmatch '\A[-/]([A-Za-z]+)\z') { continue }
        $name = $Matches[1].ToLowerInvariant()
        if ($name.Length -ge 3 -and 'noexit'.StartsWith($name, [StringComparison]::Ordinal)) { return $false }
        if ('command'.StartsWith($name, [StringComparison]::Ordinal) -or $name -ceq 'ec' -or
            ($name.Length -ge 2 -and 'encodedcommand'.StartsWith($name, [StringComparison]::Ordinal))) { return $true }
        if ('file'.StartsWith($name, [StringComparison]::Ordinal)) { return $false }
    }
    return $false
}

# The refusal of an install whose file to try $Folder could not be created,
# by what Windows answered, $Cause, with a step that works for that cause: a
# full disk or quota frees space, a write-protected disk and any refusal it
# cannot tell are left for another folder, a drive or share that went away
# comes back, and an access refusal is made writable. What Windows said is
# its cause.
function New-TirionDogfoodWriteRefusal {
    param([Parameter(Mandatory = $true)][string] $Folder, [Parameter(Mandatory = $true)][Exception] $Cause)
    $reason = ([string]$Cause.Message -replace '\s+', ' ').Trim().TrimEnd('.')
    $code = if ($Cause -is [UnauthorizedAccessException]) { 5 } else { $Cause.HResult -band 0xffff }
    $unchanged = $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin
    $words = if ($code -in @(39, 112)) {
        "Can't create files in $Folder" + $TirionDogfoodJoin + 'its disk is full' + $unchanged + 'free disk space, then run this command again'
    } elseif ($code -eq 1295) {
        "Can't create files in $Folder" + $TirionDogfoodJoin + 'your disk quota is used up' + $unchanged + 'free disk space, then run this command again'
    } elseif ($code -eq 19) {
        "Can't create files in $Folder" + $TirionDogfoodJoin + 'its disk is write-protected' + $unchanged + 'choose another folder with -InstallDir'
    } elseif ($code -in @(3, 21, 53, 64, 67)) {
        "Can't reach $Folder" + $unchanged + 'check that its drive or share is available, then run this command again'
    } elseif ($code -eq 5) {
        "Can't create files in $Folder" + $unchanged + "make $Folder writable for your account, then run this command again"
    } else {
        "Can't create files in $Folder" + $unchanged + 'choose another folder with -InstallDir'
    }
    return (New-TirionDogfoodFailure -Kind installer -Message $words -Detail $reason)
}

# Fails, before anything changes, when this user can't create files in
# $Path or, for a folder still to make, in the nearest folder above it that
# is there: an install there could not finish (New-TirionDogfoodWriteRefusal).
function Assert-TirionDogfoodWritableFolder {
    param([Parameter(Mandatory = $true)][string] $Path)
    $existing = $Path
    while ($existing -and -not (Test-Path -LiteralPath $existing -PathType Container)) {
        if (Test-Path -LiteralPath $existing) {
            throw ("Can't install Tirion in $Path, because $existing is a file" + $TirionDogfoodJoin + 'nothing changed' +
                $TirionDogfoodJoin + 'choose another folder with -InstallDir')
        }
        $above = [IO.Path]::GetDirectoryName($existing)
        if (-not $above -or $above -eq $existing) { $existing = $null; break }
        $existing = $above
    }
    if (-not $existing) {
        throw ("Can't reach $Path or a folder above it" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
            'check that its drive or share is available, then run this command again')
    }
    $probe = Join-Path $existing ('.tirion-write-check-' + [guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::Open($probe, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None).Dispose()
    } catch {
        $cause = $_.Exception
        if ($cause -is [Management.Automation.MethodInvocationException] -and $null -ne $cause.InnerException) { $cause = $cause.InnerException }
        throw (New-TirionDogfoodWriteRefusal -Folder $existing -Cause $cause)
    } finally {
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
    }
}

function Write-TirionDogfoodEvent {
    param([Parameter(Mandatory = $true)][Collections.Specialized.OrderedDictionary] $Fields)
    $path = $script:TirionDogfoodEventsPath
    if (-not $path) { return }
    $line = [ordered]@{ v = 1 }
    foreach ($name in @($Fields.Keys)) {
        $value = $Fields[$name]
        if ($null -eq $value -or ($value -is [string] -and -not $value)) { continue }
        if ($value -is [bool]) {
            $line[$name] = [bool]$value
        } elseif ($value -is [int] -or $value -is [long]) {
            $line[$name] = [long]$value
        } elseif ($value -is [Collections.IDictionary]) {
            $table = [ordered]@{}
            foreach ($key in @($value.Keys)) { $table[[string]$key] = [string]$value[$key] }
            $line[$name] = $table
        } else {
            $line[$name] = [string]$value
        }
    }
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $line -Compress) + "`n")
        $stream = [IO.File]::Open($path, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    } catch {
        return
    }
}

# A check of what the run downloaded began, for a driven run's events. The
# step under way is kept, for a wait within it to say itself and then give
# the step its words back (Invoke-TirionDogfoodWhileFileHeld).
$script:TirionDogfoodStepNow = $null
function Write-TirionDogfoodStep {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('verify')]
        [string] $Id,
        [Parameter(Mandatory = $true)][string] $Text
    )
    $script:TirionDogfoodStepNow = [ordered]@{ event = 'step'; id = $Id; text = $Text }
    Write-TirionDogfoodEvent ([ordered]@{ event = 'step'; id = $Id; text = $Text })
}

function New-TirionDogfoodFailure {
    param(
        [Parameter(Mandatory = $true)][string] $Kind,
        [Parameter(Mandatory = $true)][string] $Message,
        [string] $Detail
    )
    $failure = [InvalidOperationException]::new($Message)
    $failure.Data['TirionDogfoodFailureKind'] = $Kind
    if ($Detail) { $failure.Data['TirionDogfoodFailureDetail'] = $Detail }
    return $failure
}

# The raw cause $Exception, or one it wraps, carries, or ''.
function Get-TirionDogfoodFailureDetail {
    param([Parameter(Mandatory = $true)][Exception] $Exception)
    for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
        if ($cause.Data.Contains('TirionDogfoodFailureDetail')) { return [string]$cause.Data['TirionDogfoodFailureDetail'] }
    }
    return ''
}

# The build a failure names: Tirion and the version selected, once known.
function Get-TirionDogfoodSelectedBuild {
    param([string] $Version)
    if ($Version) { return "Tirion $Version" }
    return 'Tirion'
}

# The way on where only a build newer than the selected one installs: for a
# version asked for by name, the command that installs the latest instead;
# for a public release, which stays as it was published, where to report the
# fault of its files, as the POSIX installer says it (newer_build_step).
function Get-TirionDogfoodNewerBuildStep {
    param([string] $RequestedVersion)
    if ($RequestedVersion) { return ('install the latest Tirion with: ' + $TirionDogfoodInstallCommand) }
    if (Test-TirionDogfoodReleaseSource) { return ('report it at ' + $TirionDogfoodPublicIssues) }
}

# A failure before the build to install is known, $Detail what GitHub
# returned that could not be read: a run again reads it afresh.
function New-TirionDogfoodSelectionFailure {
    param([Parameter(Mandatory = $true)][string] $Detail)
    return (New-TirionDogfoodFailure -Kind installer -Detail $Detail -Message ("Couldn't find the Tirion version to install" +
        $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run this command again'))
}

function New-TirionDogfoodNoReadyBuildFailure {
    param([Parameter(Mandatory = $true)][string] $Detail, [string] $RequestedVersion)
    $message = "Couldn't find a Tirion version ready to install" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
        'run this command again once a new version is published'
    if ($RequestedVersion) {
        $message = "Couldn't find Tirion $RequestedVersion ready to install" + $TirionDogfoodJoin + 'nothing changed' +
            $TirionDogfoodJoin + 'install the latest Tirion with: ' + $TirionDogfoodInstallCommand
    }
    return (New-TirionDogfoodFailure -Kind installer -Message $message -Detail $Detail)
}

# The public home with no release published yet, $Detail how the run found
# that.
function New-TirionDogfoodNoReleaseFailure {
    param([Parameter(Mandatory = $true)][string] $Detail)
    return (New-TirionDogfoodFailure -Kind installer -Detail $Detail -Message ("Couldn't find a Tirion release to install" +
        $TirionDogfoodJoin + 'none is published yet' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
        'run this command again once one is published'))
}

# A download of the selected build, or a check of it, that failed, $Detail
# why: a run again downloads it again, and in release mode one that fails
# again is reported, as a check of a public release fails for the release.
function New-TirionDogfoodDownloadFailure {
    param([Parameter(Mandatory = $true)][string] $Detail, [string] $Version = $script:TirionDogfoodReleaseVersion)
    $message = "Couldn't download and check $(Get-TirionDogfoodSelectedBuild $Version)" + $TirionDogfoodJoin +
        'nothing changed' + $TirionDogfoodJoin + $script:TirionDogfoodAgainOrReport
    return (New-TirionDogfoodFailure -Kind installer -Message $message -Detail $Detail)
}

# The selected build's files that are not all there, $Detail which: only a
# newer build has them. $Kind is platform where this platform's are missing.
function New-TirionDogfoodIncompleteFailure {
    param(
        [Parameter(Mandatory = $true)][string] $Detail,
        [string] $Kind = 'installer',
        [string] $Version = $script:TirionDogfoodReleaseVersion,
        [string] $RequestedVersion = $script:TirionDogfoodRequestedVersion
    )
    $message = "Couldn't download $(Get-TirionDogfoodSelectedBuild $Version), whose files are incomplete" +
        $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + (Get-TirionDogfoodNewerBuildStep -RequestedVersion $RequestedVersion)
    return (New-TirionDogfoodFailure -Kind $Kind -Message $message -Detail $Detail)
}

# A part of the download that could not be saved where the update installs it
# from, in the install folder, $Detail the system's words.
function New-TirionDogfoodSaveFailure {
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string] $Detail)
    $message = "Couldn't save the download" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
        'make sure you can write to the install folder and its disk has room, then run this command again'
    return (New-TirionDogfoodFailure -Kind installer -Message $message -Detail $Detail)
}

# Runs $Write, which saves part of the download where the update installs it
# from, in the install folder: a failure there says so, with the system's
# words as its cause.
function Invoke-TirionDogfoodStageWrite {
    param([Parameter(Mandatory = $true)][scriptblock] $Write)
    try {
        & $Write
    } catch {
        throw (New-TirionDogfoodSaveFailure -Detail ([string]$_.Exception.Message))
    }
}

# A failure of an executable whose digest is no longer the one recorded for
# it, which a run repairs by reinstalling.
function New-TirionDogfoodDigestMismatch {
    param([Parameter(Mandatory = $true)][string] $Message)
    $failure = [InvalidOperationException]::new($Message)
    $failure.Data['TirionDogfoodDigestMismatch'] = $true
    return $failure
}

# Whether $Exception, or one it wraps, says an executable's digest changed.
function Test-TirionDogfoodDigestMismatch {
    param([Parameter(Mandatory = $true)][Exception] $Exception)
    for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
        if ($cause.Data.Contains('TirionDogfoodDigestMismatch')) { return $true }
    }
    return $false
}

# What stopped a run: the kind its failure names, the kind of a GitHub
# request's failure, or the installer's.
function Get-TirionDogfoodFailureKind {
    param([Parameter(Mandatory = $true)][Exception] $Exception)
    for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
        if ($cause.Data.Contains('TirionDogfoodFailureKind')) { return [string]$cause.Data['TirionDogfoodFailureKind'] }
    }
    switch ((Get-TirionDogfoodRequestFailure -Exception $Exception).Kind) {
        'Credential' { return 'credential' }
        'Access' { return 'access' }
        'Rate' { return 'rate' }
        { $_ -in @('Network', 'Tls') } { return 'network' }
        'Server' { return 'server' }
    }
    return 'installer'
}

# The words a failure that ends the run says, Text, and the raw cause beside
# them, Detail. A failure this installer words, by a throw statement of its
# own, New-TirionDogfoodFailure, Tirion Desktop's part or the TLS check, says
# its own. An error PowerShell or .NET raised, or one with no words, is the
# cause beside the words of what the run was doing: of the GitHub request it
# failed, where it was one, else, for an install, which changes nothing of
# the installation before the staged build takes it over, of the download
# and check of the selected build once it is known, and of the install
# before; for an uninstall, which may have removed part of it, what it had
# not removed is kept.
function Get-TirionDogfoodRunFailure {
    param(
        [Parameter(Mandatory = $true)][Exception] $Exception,
        [switch] $Uninstall
    )
    $text = ([string]$Exception.Message).Trim()
    $worded = ($Exception -is [Management.Automation.RuntimeException] -and $Exception.WasThrownFromThrowStatement) -or
        $Exception -is [Security.Authentication.AuthenticationException]
    for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
        foreach ($mark in @('TirionDogfoodFailureKind', 'TirionDogfoodDesktop', 'TirionDogfoodDigestMismatch')) {
            if ($cause.Data.Contains($mark)) { $worded = $true }
        }
    }
    if ($worded -and $text) {
        return [pscustomobject]@{ Text = [string]$Exception.Message; Detail = (Get-TirionDogfoodFailureDetail -Exception $Exception) }
    }
    $detail = if ($text) { $text.TrimEnd('.') } else { 'the installer stopped without saying why' }
    # A failure no run can tell is run again, and, in release mode, reported
    # where it fails again.
    $again = $TirionDogfoodJoin + $script:TirionDogfoodAgainOrReport
    if ($Uninstall) {
        $words = "Couldn't finish uninstalling Tirion" + $TirionDogfoodJoin + "what it hadn't removed is kept" + $again
        return [pscustomobject]@{ Text = $words; Detail = $detail }
    }
    $request = Get-TirionDogfoodRequestFailure -Exception $Exception
    if ($text -and $request.Kind -cin @('Credential', 'Access', 'Rate', 'Network', 'Server')) {
        $words = Get-TirionDogfoodRequestErrorMessage -Failure $request
    } elseif ($script:TirionDogfoodReleaseVersion) {
        $words = "Couldn't download and check Tirion $($script:TirionDogfoodReleaseVersion)" + $TirionDogfoodJoin + 'nothing changed' + $again
    } else {
        $words = "Couldn't install Tirion" + $TirionDogfoodJoin + 'nothing changed' + $again
    }
    return [pscustomobject]@{ Text = $words; Detail = $detail }
}

# The release a `tirion --version` line names, such as 0.2.0.840 for
# "tirion 0.2.0.840+abc123"; '' for anything else.
function Get-TirionDogfoodRelease {
    param([AllowNull()][AllowEmptyString()][string] $VersionLine)
    if ($VersionLine -cmatch '\Atirion ([0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9]+)?)(?:\+\S*)?\z') { return $Matches[1] }
    return ''
}

# Whether a person can answer this run at its console: one `tirion update
# install` drives is a stage-only run, which asks nothing.
function Test-TirionDogfoodInteractiveInput {
    if ($script:TirionDogfoodDriven) { return $false }
    try { return [Environment]::UserInteractive -and -not [Console]::IsInputRedirected } catch { return $false }
}

function Test-TirionDogfoodTlsFailure {
    param([Parameter(Mandatory = $true)][Exception] $Exception)
    for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
        if ($cause -is [Security.Authentication.AuthenticationException]) { return $true }
        if ($cause -is [Net.WebException] -and $cause.Status -in @(
            [Net.WebExceptionStatus]::TrustFailure,
            [Net.WebExceptionStatus]::SecureChannelFailure
        )) { return $true }
    }
    return $false
}

# A TLS handshake the network cut, such as a connection reset before the
# handshake finished, which a retry can complete, unlike a certificate or a
# protocol the client refuses.
function Test-TirionDogfoodTlsHandshakeCut {
    param([Parameter(Mandatory = $true)][Exception] $Exception)
    for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
        if ($cause -is [Security.Authentication.AuthenticationException]) {
            for ($inner = $cause.InnerException; $null -ne $inner; $inner = $inner.InnerException) {
                if ($inner -is [IO.IOException] -or $inner -is [Net.Sockets.SocketException]) { return $true }
            }
            return $false
        }
    }
    return $false
}

function New-TirionDogfoodTlsFailure {
    param([Parameter(Mandatory = $true)][Uri] $Uri)
    return [Security.Authentication.AuthenticationException]::new(
        "HTTPS request to $($Uri.DnsSafeHost) failed during certificate verification or TLS negotiation. " +
        'PowerShell/.NET uses Windows certificate trust. Ask IT to verify TLS configuration and the server or corporate proxy CA in Windows Trusted Root Certification Authorities. ' +
        'Certificate verification was not disabled.'
    )
}

# A request waits for GitHub's answer however long it takes: the answer, the
# connection's end or the person's stop ends it, never a clock. A transient
# failure is retried twice after a short pause, as the POSIX installer's
# curl and wget do.
$TirionDogfoodRequestRetries = 2

function Get-TirionDogfoodResponseHeader {
    param($Response, [Parameter(Mandatory = $true)][string] $Name)
    if ($null -eq $Response -or $null -eq $Response.Headers) { return $null }
    try {
        if ($Response.Headers -is [Net.WebHeaderCollection]) { return $Response.Headers[$Name] }
        $values = $null
        if ($Response.Headers.TryGetValues($Name, [ref] $values)) { return (@($values) -join ',') }
    } catch {
        return $null
    }
    return $null
}

function New-TirionDogfoodHttpFailure {
    param([Parameter(Mandatory = $true)][Net.Http.HttpResponseMessage] $Response)
    $status = [int]$Response.StatusCode
    $headers = [Net.WebHeaderCollection]::new()
    foreach ($name in @('X-RateLimit-Remaining', 'Retry-After')) {
        $value = Get-TirionDogfoodResponseHeader $Response $name
        if ($null -ne $value) { $headers.Add($name, [string]$value) }
    }
    $what = 'The download'
    $failure = [Net.WebException]::new("$what failed with HTTP $status", $null,
        [Net.WebExceptionStatus]::ProtocolError, $null)
    $failure | Add-Member -Force -NotePropertyName Response -NotePropertyValue (
        [pscustomobject]@{ StatusCode = $status; Headers = $headers })
    return $failure
}

function Get-TirionDogfoodRequestFailure {
    param([Parameter(Mandatory = $true)][Exception] $Exception)
    $failure = [pscustomobject]@{ Kind = 'Other'; Reason = $Exception.Message; Transient = $false; Status = 0 }
    if (Test-TirionDogfoodTlsFailure -Exception $Exception) {
        $failure.Kind = 'Tls'
        $failure.Transient = Test-TirionDogfoodTlsHandshakeCut -Exception $Exception
        return $failure
    }
    $response = $null
    for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
        $property = $cause.PSObject.Properties['Response']
        if ($null -ne $property -and $null -ne $property.Value) { $response = $property.Value; break }
    }
    $status = 0
    if ($null -ne $response) {
        try { $status = [int] $response.StatusCode } catch { $status = 0 }
    }
    $failure.Status = $status
    if ((Test-TirionDogfoodReleaseSource) -and $status -in @(401, 403, 404, 429)) {
        if ($status -eq 429 -or ($status -eq 403 -and (
                (Get-TirionDogfoodResponseHeader $response 'X-RateLimit-Remaining') -ceq '0' -or
                $null -ne (Get-TirionDogfoodResponseHeader $response 'Retry-After')))) {
            $failure.Kind = 'Rate'
            $failure.Reason = "GitHub's limit on requests from this network is used up (HTTP $status)"
            $failure.Transient = $status -eq 429
        } elseif ($status -eq 404) {
            $failure.Kind = 'Missing'
            $failure.Reason = 'GitHub has no such release or file (HTTP 404)'
        } else {
            $failure.Kind = 'Access'
            $failure.Reason = "GitHub refused the request (HTTP $status)"
        }
        return $failure
    }
    if ($status -eq 408) {
        $failure.Kind = 'Network'
        $failure.Reason = 'GitHub timed out the request (HTTP 408)'
        $failure.Transient = $true
    } elseif ($status -ge 500 -and $status -le 599) {
        $failure.Kind = 'Server'
        $failure.Reason = "GitHub answered HTTP $status"
        $failure.Transient = $status -in @(500, 502, 503, 504)
    } elseif ($status -eq 0) {
        # No response: the network, a proxy or a deadline ended the request.
        $networkStatuses = @(
            [Net.WebExceptionStatus]::NameResolutionFailure,
            [Net.WebExceptionStatus]::ProxyNameResolutionFailure,
            [Net.WebExceptionStatus]::ConnectFailure,
            [Net.WebExceptionStatus]::ReceiveFailure,
            [Net.WebExceptionStatus]::SendFailure,
            [Net.WebExceptionStatus]::PipelineFailure,
            [Net.WebExceptionStatus]::ConnectionClosed,
            [Net.WebExceptionStatus]::KeepAliveFailure,
            [Net.WebExceptionStatus]::Timeout
        )
        # A stream error is the network's only below an HTTP failure; on its
        # own it can be the local disk.
        $http = $false
        for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
            # PowerShell 7 reports a response body cut short, fewer bytes than
            # it declared, as HttpIOException, with no HTTP failure around it.
            if (($cause -is [Net.WebException] -and $cause.Status -in $networkStatuses) -or
                $cause -is [Net.Sockets.SocketException] -or
                ($http -and $cause -is [IO.IOException]) -or
                $cause.GetType().FullName -ceq 'System.Net.Http.HttpIOException' -or
                $cause -is [TimeoutException] -or $cause -is [OperationCanceledException]) {
                $failure.Kind = 'Network'
                $failure.Transient = $true
                break
            }
            if ($cause -is [Net.WebException] -or $cause.GetType().Name -ceq 'HttpRequestException') {
                $http = $true
            }
        }
        # ERROR_HANDLE_DISK_FULL and ERROR_DISK_FULL: what it downloaded could
        # not be written.
        for ($cause = $Exception; $failure.Kind -ceq 'Other' -and $null -ne $cause; $cause = $cause.InnerException) {
            if ($cause -is [IO.IOException] -and ($cause.HResult -band 0xffff) -in @(39, 112)) {
                $failure.Kind = 'Disk'
            }
        }
    }
    return $failure
}

function Get-TirionDogfoodRequestErrorMessage {
    param([Parameter(Mandatory = $true)] $Failure, [string] $Request)
    $unchanged = $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin
    if ((Test-TirionDogfoodReleaseSource) -and $Failure.Kind -cin @('Credential', 'Access', 'Missing')) {
        return ("Couldn't download Tirion from GitHub" + $unchanged + $script:TirionDogfoodAgainOrReport)
    }
    switch ($Failure.Kind) {
        'Rate' { return ("Couldn't download Tirion from GitHub" + $unchanged + "run this command again once GitHub's rate limit resets") }
        'Network' { return ("Couldn't reach GitHub" + $unchanged + 'check your connection, then run this command again') }
        'Server' { return ("Couldn't download Tirion from GitHub" + $unchanged + 'run this command again') }
        # Every download goes into the run's temporary folder, under the
        # folder TEMP names, which a run `tirion update install` drives is
        # given beside the installation, as the POSIX installer words it
        # (download_unsaved_clause, temporary_room_step).
        'Disk' {
            $roomStep = if ($script:TirionDogfoodDriven) { 'free disk space, then run this command again' } else {
                'set TEMP to a folder with more free space, then run this command again'
            }
            return (($Request -creplace '\A[Cc]ould not ', "Couldn't ") + $unchanged +
                "what it downloaded could not be saved in $([IO.Path]::GetTempPath().TrimEnd('\', '/')), as when its disk is full ($($Failure.Reason.TrimEnd('.')))" +
                $TirionDogfoodJoin + $roomStep)
        }
        default { return ("Couldn't download Tirion from GitHub" + $unchanged + 'run this command again') }
    }
}

function Assert-TirionDogfoodRequestFailure {
    param(
        [Parameter(Mandatory = $true)][string] $Request,
        [Parameter(Mandatory = $true)][Management.Automation.ErrorRecord] $ErrorRecord
    )
    if ((Test-TirionDogfoodTlsFailure -Exception $ErrorRecord.Exception) -or
        $ErrorRecord.Exception.Data.Contains('TirionDogfoodFailureKind')) {
        throw $ErrorRecord
    }
    $failure = Get-TirionDogfoodRequestFailure -Exception $ErrorRecord.Exception
    throw (New-TirionDogfoodFailure -Kind (Get-TirionDogfoodFailureKind -Exception $ErrorRecord.Exception) `
        -Message (Get-TirionDogfoodRequestErrorMessage -Failure $failure -Request $Request) `
        -Detail "${Request}: $(([string]$failure.Reason).Trim().TrimEnd('.'))")
}

function Read-TirionDogfoodKeptAnswerFolder {
    $folder = [string][Environment]::GetEnvironmentVariable('TIRION_DOGFOOD_TEST_GITHUB_CACHE', 'Process')
    if (-not $folder) { return '' }
    [Environment]::SetEnvironmentVariable('TIRION_DOGFOOD_TEST_GITHUB_CACHE', [NullString]::Value, 'Process')
    return $folder
}

function Invoke-TirionDogfoodApi {
    param(
        [Parameter(Mandatory = $true)][string] $Uri,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Token,
        [string] $OutFile,
        [string] $Accept = 'application/vnd.github+json'
    )
    $headers = @{
        Accept = $Accept
        'X-GitHub-Api-Version' = '2022-11-28'
    }
    for ($retry = 0; ; $retry++) {
        try {
            if ($OutFile) {
                $previousProgressPreference = $ProgressPreference
                try {
                    $ProgressPreference = 'SilentlyContinue'
                    Invoke-WebRequest -Uri $Uri -Headers $headers -OutFile $OutFile -UseBasicParsing `
                        -UserAgent $script:TirionDogfoodUserAgent | Out-Null
                } finally {
                    $ProgressPreference = $previousProgressPreference
                }
                return
            }
            return (Invoke-RestMethod -Uri $Uri -Headers $headers -UseBasicParsing `
                -UserAgent $script:TirionDogfoodUserAgent)
        } catch {
            $transient = (Get-TirionDogfoodRequestFailure -Exception $_.Exception).Transient
            if ((Test-TirionDogfoodTlsFailure -Exception $_.Exception) -and
                ($retry -ge $TirionDogfoodRequestRetries -or -not $transient)) {
                throw (New-TirionDogfoodTlsFailure -Uri ([Uri] $Uri))
            }
            if ($retry -ge $TirionDogfoodRequestRetries -or -not $transient) {
                throw
            }
            Start-Sleep -Seconds ($retry + 1)
        }
    }
}

function Save-TirionDogfoodPackagedInstaller {
    param(
        [Parameter(Mandatory = $true)][string] $HeadSha,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Token,
        [Parameter(Mandatory = $true)][string] $Destination,
        [string] $ReleaseVersion = $script:TirionDogfoodReleaseVersion
    )
    if (Test-TirionDogfoodReleaseSource) {
        Save-TirionDogfoodPublicInstaller -Version $ReleaseVersion -Destination $Destination
        return
    }
}

function Test-TirionDogfoodArm64Images {
    param([Parameter(Mandatory = $true)][string[]] $Paths)
    if ($Paths.Count -eq 0) { return $false }
    foreach ($path in $Paths) {
        $stream = $null
        $reader = $null
        try {
            if (-not (Test-TirionDogfoodRegularFile -Path $path)) { return $false }
            $stream = Invoke-TirionDogfoodWhileFileHeld -Path $path -Action { [IO.File]::OpenRead((ConvertTo-TirionDogfoodNativePath $path)) }
            $reader = New-Object IO.BinaryReader($stream)
            if ($stream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5A4D) { return $false }
            $stream.Position = 0x3C
            $offset = [long] $reader.ReadUInt32()
            if ($offset -lt 64 -or $offset -gt $stream.Length - 6) { return $false }
            $stream.Position = $offset
            if ($reader.ReadUInt32() -ne 0x00004550 -or $reader.ReadUInt16() -ne 0xAA64) { return $false }
        } catch {
            return $false
        } finally {
            if ($null -ne $reader) { $reader.Dispose() }
            if ($null -ne $stream) { $stream.Dispose() }
        }
    }
    return $true
}

# The version line the installed tirion.exe at $Binary gives, waited for
# however long it takes: a launcher slow to answer is not one whose version
# cannot be read. One that gives none reads as $TirionDogfoodVersionUnread,
# with what it said in $script:TirionDogfoodInstalledVersionCause.
$script:TirionDogfoodInstalledVersionCause = ''
function Get-TirionDogfoodInstalledVersion {
    param([Parameter(Mandatory = $true)][string] $Binary)
    $script:TirionDogfoodInstalledVersionCause = ''
    if (-not (Test-Path -LiteralPath $Binary -PathType Leaf)) { return 'not installed' }

    try {
        $result = Invoke-TirionDogfoodShellCommand -Binary $Binary -Arguments @('--version') `
            -Activity 'waiting for the installed Tirion to say its version'
        $version = $result.Stdout.Trim()
        if ($result.ExitCode -eq 0 -and $version) { return $version }
        $said = @(([string]$result.Stderr) -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -Last 1)
        $script:TirionDogfoodInstalledVersionCause = if ($said.Count -eq 1) {
            $said[0].Trim()
        } elseif ($result.ExitCode -eq 0) {
            'it printed no version'
        } else {
            "it exited with code $($result.ExitCode)"
        }
    } catch {
        $script:TirionDogfoodInstalledVersionCause = [string]$_.Exception.Message
    }
    return $TirionDogfoodVersionUnread
}

# Whether the ownership record in $Destination names, by its SHA-256, the
# tirion.exe there: the launcher an install put there, which a run installs
# Tirion again over where it does not answer --version.
function Test-TirionDogfoodLauncherRecordedHere {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $binary = Join-Path $Destination 'tirion.exe'
    try {
        $record = Get-TirionDogfoodInstallRecordPath -Destination $Destination
        if (-not (Test-TirionDogfoodRegularFile -Path $record)) { return $false }
        $digest = [string](Read-TirionDogfoodInstallRecord -Record $record)['tirion.exe']
        return ($digest -cmatch '\A[0-9a-f]{64}\z' -and (Test-TirionDogfoodRegularFile -Path $binary) -and
            (Get-TirionDogfoodFileSha256 -Path $binary) -ceq $digest)
    } catch {
        return $false
    }
}

# The refusal, before anything is downloaded, of a tirion.exe in $Destination
# that does not answer --version and that the ownership record does not name
# (Test-TirionDogfoodLauncherRecordedHere), $Cause what it said: a first
# install goes only where no launcher is in place, and the uninstall leaves a
# file no record names alone, as another program's, so the person moves it
# away and the next run installs Tirion afresh.
function New-TirionDogfoodNotRunningRefusal {
    param([Parameter(Mandatory = $true)][string] $Destination, [string] $Cause)
    $binary = Join-Path $Destination 'tirion.exe'
    return (New-TirionDogfoodFailure -Kind installer -Detail $Cause -Message (
        "Can't install Tirion over $binary, which doesn't run" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
        "move it out of $Destination, then run this command again"))
}

# Lets the installed tirion.exe at $Binary settle an update of its
# installation that did not finish, as each launch of it does before it
# starts: its `tirion update recover` puts the build before back or finishes
# the new one, taking the installation's update lock for that itself, and
# says how the update ended, which the run says too where its document says
# this run reported it: an end is said once, by the start that claims it,
# never again after another start said it. Its --version answers
# before any such recovery, so until then it names the new build however
# the update ends. A recovery that cannot settle the update ends the run
# before anything is downloaded or claimed current: busy where another
# update still runs, else with the recovery's own words as the cause.
function Complete-TirionDogfoodInterruptedUpdate {
    param([Parameter(Mandatory = $true)][string] $Binary)
    Write-TirionDogfoodStatus "Checking Tirion's last update"
    # It moves files and may start what runs, so it ends however long that
    # takes, in the person's environment.
    $result = Invoke-TirionDogfoodShellCommand -Binary $Binary -Arguments @('update', 'recover', '--json') `
        -Activity "waiting for Tirion to check its last update" -WaitForCompletion -PreserveUserEnvironment
    if ($result.ExitCode -eq 0) {
        $report = ''
        try {
            $recovered = [string]$result.Stdout | ConvertFrom-Json
            if ($recovered.data.reported -eq $true) { $report = [string]$recovered.data.report }
        } catch { $report = '' }
        if ($report) { Write-TirionDogfoodStatus $report }
        return
    }
    $document = Get-TirionDogfoodMachineError -Text ([string]$result.Stderr)
    $detail = ''
    $next = ''
    if ($null -ne $document -and $document.error.message -is [string]) { $detail = $document.error.message }
    if ($null -ne $document -and $document.error.next -is [string]) { $next = $document.error.next }
    if (-not $detail) {
        $last = @(([string]$result.Stderr) -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -Last 1)
        $detail = if ($last.Count -eq 1) { $last[0].Trim() } else { "it exited with code $($result.ExitCode)" }
    }
    if ($null -ne $document -and $document.error.code -ceq 'update_in_progress') {
        throw (New-TirionDogfoodFailure -Kind busy -Detail $detail -Message ("Can't install Tirion while another Tirion update is still running" +
            $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run this command again once it ends'))
    }
    if (-not $next) { $next = 'run this command again' }
    throw (New-TirionDogfoodFailure -Kind installer -Detail $detail -Message ("Couldn't finish Tirion's last update" +
        $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + $next))
}

function Test-TirionDogfoodCurrentVersion {
    param(
        [Parameter(Mandatory = $true)][string] $VersionLine,
        [Parameter(Mandatory = $true)][string] $ReleaseVersion
    )
    if ($VersionLine -ceq "tirion $ReleaseVersion") { return $true }
    return $VersionLine.StartsWith(
        "tirion $ReleaseVersion+",
        [StringComparison]::Ordinal
    )
}

# Whether .NET takes a verbatim path, one that starts with \\?\, in this
# process: $null until a path is first converted.
$script:TirionDogfoodVerbatimPaths = $null

# Whether .NET takes a verbatim path in this process, asked once by reading
# the system drive through one. PowerShell 7 takes them, and so does Windows
# PowerShell 5.1 in its own console. .NET Framework refuses every one, with
# "Illegal characters in path", in a process that keeps its old path
# handling, as PowerShell ISE and a program that runs the PowerShell engine
# itself do, or that checks each file permission in full.
function Test-TirionDogfoodVerbatimPaths {
    if ($null -eq $script:TirionDogfoodVerbatimPaths) {
        try {
            [void][IO.File]::GetAttributes('\\?\' + [IO.Path]::GetPathRoot([Environment]::SystemDirectory))
            $script:TirionDogfoodVerbatimPaths = $true
        } catch {
            $script:TirionDogfoodVerbatimPaths = $false
        }
    }
    return $script:TirionDogfoodVerbatimPaths
}

# $Path as .NET's file calls take it, its dot segments resolved here, without
# sending an already-long child through legacy GetFullPath. Where .NET takes
# verbatim paths it is the verbatim spelling, \\?\C:\... or
# \\?\UNC\server\share\..., which bypasses Win32 normalization: a path past
# 260 characters, and a name that ends in a dot or a space, is reached as
# written. Where .NET refuses them (Test-TirionDogfoodVerbatimPaths) it is the
# full path itself, so the installer runs there too; Win32 reads that one by
# its own rules, and a call on such a long path or such a name says what it
# could not reach.
function ConvertTo-TirionDogfoodNativePath {
    param([Parameter(Mandatory = $true)][string] $Path)
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { return $Path }
    $native = $Path.Replace('/', '\')
    $verbatim = Test-TirionDogfoodVerbatimPaths
    if ($native.StartsWith('\\?\', [StringComparison]::Ordinal)) {
        if ($verbatim) { return $native }
        # A verbatim drive or share path has a full path that names the same
        # file. Any other, such as a volume named by its GUID, has none and
        # stays as given.
        if ($native -match '\A\\\\\?\\UNC\\') {
            $native = '\\' + $native.Substring(8)
        } elseif ($native -match '\A\\\\\?\\[A-Za-z]:\\') {
            $native = $native.Substring(4)
        } else {
            return $native
        }
    }
    if ($native -notmatch '\A[A-Za-z]:\\' -and -not $native.StartsWith('\\', [StringComparison]::Ordinal)) {
        $native = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($native)
    }
    if ($native.StartsWith('\\', [StringComparison]::Ordinal)) {
        if ($native -notmatch '\A(\\\\[^\\]+\\[^\\]+)(?:\\|\z)') { throw "An absolute share path is required: $Path" }
        $root = $Matches[1] + '\'
        $remaining = $native.Substring($Matches[1].Length).TrimStart('\')
        $prefix = if ($verbatim) { '\\?\UNC\' + $root.Substring(2) } else { $root }
    } else {
        $root = $native.Substring(0, 3)
        $remaining = $native.Substring(3)
        $prefix = if ($verbatim) { '\\?\' + $root } else { $root }
    }
    $parts = [Collections.Generic.List[string]]::new()
    foreach ($part in $remaining.Split('\')) {
        if (-not $part -or $part -ceq '.') { continue }
        if ($part -ceq '..') {
            if ($parts.Count -gt 0) { $parts.RemoveAt($parts.Count - 1) }
        } else { $parts.Add($part) }
    }
    return $prefix + ($parts -join '\')
}

function Get-TirionDogfoodFileSystemItem {
    param([Parameter(Mandatory = $true)][string] $Path)
    $native = ConvertTo-TirionDogfoodNativePath $Path
    try { $attributes = [IO.File]::GetAttributes($native) }
    catch [IO.FileNotFoundException] { return }
    catch [IO.DirectoryNotFoundException] { return }
    $directory = ($attributes -band [IO.FileAttributes]::Directory) -ne 0
    $regular = -not $directory -and ($attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0
    $length = if ($regular) {
        ([IO.FileInfo]::new($native)).Length
    } else { 0 }
    [pscustomobject]@{
        FullName = $Path
        Name = [IO.Path]::GetFileName($Path.TrimEnd('\', '/'))
        Attributes = $attributes
        PSIsContainer = $directory
        IsRegularFile = $regular
        Length = $length
    }
}

function Get-TirionDogfoodDirectoryEntries {
    param([Parameter(Mandatory = $true)][string] $Directory)
    Assert-TirionDogfoodRuntimeDirectory $Directory
    $native = ConvertTo-TirionDogfoodNativePath $Directory
    foreach ($entry in ([IO.DirectoryInfo]::new($native)).GetFileSystemInfos()) {
        # Keep inventory paths in the caller's spelling. Only filesystem calls
        # use verbatim paths, so comparisons never mix normal and native names.
        Get-TirionDogfoodFileSystemItem -Path ([IO.Path]::Combine($Directory, $entry.Name))
    }
}

# Windows PowerShell's default SHA-256 is .NET Framework's managed one, which
# no processor instruction speeds up, and Tirion's executables run to hundreds
# of megabytes; Windows' own (CNG) computes the same digest. PowerShell 7's
# default already is the operating system's.
function New-TirionDogfoodSha256 {
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        # Where CNG is unavailable, the managed one computes the same digest.
        try { return [Security.Cryptography.SHA256Cng]::new() } catch { }
    }
    return [Security.Cryptography.SHA256]::Create()
}

# The SHA-256 of the file at $Path, waiting while another program holds it,
# as a scanner holds a file just downloaded or unpacked.
function Get-TirionDogfoodFileSha256 {
    param([Parameter(Mandatory = $true)][string] $Path)
    if (-not (Test-TirionDogfoodRegularFile $Path)) { throw "Cannot hash a non-plain file: $Path" }
    $stream = Invoke-TirionDogfoodWhileFileHeld -Path $Path -Action { [IO.File]::OpenRead((ConvertTo-TirionDogfoodNativePath $Path)) }
    $algorithm = New-TirionDogfoodSha256
    try {
        return [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-', '').ToLowerInvariant()
    } finally {
        $algorithm.Dispose()
        $stream.Dispose()
    }
}

function Assert-TirionDogfoodRuntimeFields {
    param($Value, [string[]] $Names)
    $actual = @($Value.PSObject.Properties.Name)
    if ($Value -isnot [pscustomobject] -or $actual.Count -ne $Names.Count) {
        throw 'The installed runtime metadata has an unexpected shape.'
    }
    foreach ($name in $Names) {
        if ($actual -cnotcontains $name) { throw "The installed runtime metadata is missing $name." }
    }
}

function Read-TirionDogfoodRuntimeMetadata {
    # $PropertyCount lists every field count the producer writes for this file.
    param([string] $Path, [int[]] $PropertyCount)
    if (-not (Test-TirionDogfoodRegularFile -Path $Path)) {
        throw "Installed runtime metadata is not a plain file: $Path"
    }
    $stream = Invoke-TirionDogfoodWhileFileHeld -Path $Path -Action { [IO.File]::OpenRead((ConvertTo-TirionDogfoodNativePath $Path)) }
    try {
        $bytes = New-Object byte[] 16385
        $length = 0
        while ($length -lt $bytes.Length) {
            $read = $stream.Read($bytes, $length, $bytes.Length - $length)
            if ($read -eq 0) { break }
            $length += $read
        }
        if ($length -gt 16384) { throw "Installed runtime metadata exceeds its size limit: $Path" }
        $encoding = New-Object Text.UTF8Encoding $false, $true
        $text = $encoding.GetString($bytes, 0, $length)
    } finally {
        $stream.Dispose()
    }
    if ($text.Length -gt 0 -and $text[0] -eq [char]0xfeff) {
        throw "Installed runtime metadata has an unexpected byte-order mark: $Path"
    }
    # The producer writes fixed ASCII field names. Count their raw occurrences
    # so ConvertFrom-Json cannot silently accept a duplicate JSON property.
    $properties = [regex]::Matches($text, '(?:^|[,{])\s*"((?:[^"\\]|\\.)*)"\s*:')
    if ($PropertyCount -notcontains $properties.Count) {
        throw "Installed runtime metadata has missing or duplicate fields: $Path"
    }
    try { return ($text | ConvertFrom-Json) } catch {
        throw "Installed runtime metadata could not be read: $Path"
    }
}

function Assert-TirionDogfoodRuntimeDirectory {
    param([string] $Path)
    $item = Get-TirionDogfoodFileSystemItem $Path
    if ($null -eq $item -or -not $item.PSIsContainer -or
        ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Installed runtime directory is not a plain directory: $Path"
    }
}

function Get-TirionDogfoodRuntimeBundle {
    param([string] $Destination)
    $directory = if ([IO.Path]::IsPathRooted($Destination)) { $Destination } else {
        [IO.Path]::GetFullPath($Destination)
    }
    $pointerPath = Join-Path $directory $TirionDogfoodRuntimePointer
    $pointerItem = Get-TirionDogfoodFileSystemItem $pointerPath
    # Only the pointer selects a runtime: a launcher without one is an install
    # cut short, which the staged build settles.
    if ($null -eq $pointerItem) { return $null }
    Assert-TirionDogfoodRuntimeDirectory -Path $directory
    $active = Read-TirionDogfoodRuntimeMetadata -Path $pointerPath -PropertyCount 3
    Assert-TirionDogfoodRuntimeFields -Value $active -Names @('schema', 'generation', 'bootstrap_sha256')
    if (($active.schema -isnot [int] -and $active.schema -isnot [long]) -or $active.schema -ne 1 -or
        $active.generation -isnot [string] -or $active.generation -cnotmatch '\A[a-f0-9]{64}\z' -or
        $active.bootstrap_sha256 -isnot [string] -or $active.bootstrap_sha256 -cnotmatch '\A[a-f0-9]{64}\z') {
        throw 'The installed runtime pointer has an invalid identity.'
    }
    $bootstrap = Join-Path $directory 'tirion.exe'
    if (-not (Test-TirionDogfoodRegularFile -Path $bootstrap) -or
        (Get-TirionDogfoodFileSha256 $bootstrap) -cne $active.bootstrap_sha256) {
        throw (New-TirionDogfoodDigestMismatch 'The installed runtime pointer does not match the Tirion launcher.')
    }
    $releases = Join-Path $directory $TirionDogfoodRuntimeReleases
    Assert-TirionDogfoodRuntimeDirectory -Path $releases
    $runtime = Join-Path $releases $active.generation
    return (Get-TirionDogfoodRuntimeGeneration -Directory $runtime -Generation $active.generation)
}

function Get-TirionDogfoodRuntimeGeneration {
    param([string] $Directory, [string] $Generation)
    if ($Generation -cnotmatch '\A[a-f0-9]{64}\z') { throw 'The runtime generation name is invalid.' }
    $runtime = $Directory
    Assert-TirionDogfoodRuntimeDirectory -Path $runtime
    $manifest = Read-TirionDogfoodRuntimeMetadata -Path (Join-Path $runtime 'bundle.json') `
        -PropertyCount (5 + 2 * $TirionDogfoodExecutables.Count)
    Assert-TirionDogfoodRuntimeFields -Value $manifest -Names @('schema', 'main', 'release', 'nonce', 'files')
    if (($manifest.schema -isnot [int] -and $manifest.schema -isnot [long]) -or $manifest.schema -ne 1 -or
        $manifest.main -cne 'tirion.exe' -or
        $manifest.release -isnot [string] -or
        $manifest.release -cnotmatch '\A[0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9]+)?(?:[-+][0-9A-Za-z.-]+)*\z' -or
        $manifest.nonce -isnot [string] -or $manifest.nonce -cnotmatch '\A[0-9a-fA-F]{32}\z' -or
        $manifest.files -isnot [Array] -or
        $manifest.files.Count -ne $TirionDogfoodExecutables.Count) {
        throw 'The installed runtime manifest has an invalid identity.'
    }
    $names = @{}
    $encodedFiles = foreach ($file in $manifest.files) {
        Assert-TirionDogfoodRuntimeFields -Value $file -Names @('name', 'sha256')
        if ($TirionDogfoodExecutables -cnotcontains $file.name -or
            $names.ContainsKey($file.name) -or
            $file.sha256 -isnot [string] -or $file.sha256 -cnotmatch '\A[a-f0-9]{64}\z') {
            throw 'The installed runtime manifest contains an invalid executable entry.'
        }
        $names[$file.name] = $true
        '{"name":"' + $file.name + '","sha256":"' + $file.sha256 + '"}'
    }
    # Unique names of the current set, as many as it holds, leave none
    # missing; the look below says which one is.
    foreach ($name in $TirionDogfoodExecutables) {
        if (-not $names.ContainsKey($name)) {
            throw "The installed runtime manifest is missing $name."
        }
    }
    $canonical = '{"schema":1,"main":"tirion.exe","release":"' + $manifest.release +
        '","nonce":"' + $manifest.nonce + '","files":[' + ($encodedFiles -join ',') + ']}'
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        $digest = [BitConverter]::ToString($sha256.ComputeHash([Text.Encoding]::UTF8.GetBytes($canonical))).Replace('-', '').ToLowerInvariant()
    } finally { $sha256.Dispose() }
    if ($digest -cne $Generation) {
        throw 'The installed runtime manifest does not match its selected generation.'
    }
    $executables = foreach ($file in $manifest.files) {
        $path = Join-Path $runtime $file.name
        if (-not (Test-TirionDogfoodRegularFile -Path $path) -or
            (Get-TirionDogfoodFileSha256 $path) -cne $file.sha256) {
            throw (New-TirionDogfoodDigestMismatch "The installed runtime executable failed verification: $path")
        }
        $path
    }
    return [pscustomobject]@{
        Directory = $runtime
        Executables = @($executables)
        Release = $manifest.release
        Hashes = $(
            $hashes = @{}
            foreach ($file in $manifest.files) { $hashes[$file.name] = $file.sha256 }
            $hashes
        )
    }
}

function Format-TirionDogfoodBytes {
    param([Parameter(Mandatory = $true)][double] $Bytes)
    $culture = [Globalization.CultureInfo]::InvariantCulture
    if ($Bytes -ge 1GB) { return (($Bytes / 1GB).ToString('N1', $culture) + ' GiB') }
    if ($Bytes -ge 1MB) { return (($Bytes / 1MB).ToString('N1', $culture) + ' MiB') }
    if ($Bytes -ge 1KB) { return (($Bytes / 1KB).ToString('N1', $culture) + ' KiB') }
    return ($Bytes.ToString('N0', $culture) + ' B')
}

function Get-TirionDogfoodDownloadProgressText {
    param(
        [Parameter(Mandatory = $true)][long] $Received,
        [AllowNull()] $Total,
        [Parameter(Mandatory = $true)][double] $ElapsedSeconds,
        [int] $Columns = 0
    )
    if ($Columns -gt 0 -and $Columns -lt 5) { return '' }
    $receivedText = Format-TirionDogfoodBytes $Received
    if ($null -ne $Total -and $Total -gt 0) {
        $percentage = [Math]::Min(100, [int][Math]::Floor(($Received * 100.0) / $Total))
        $totalText = Format-TirionDogfoodBytes $Total
        if ($Columns -ge 16) {
            $barWidth = [Math]::Min(24, $Columns - 8)
            $filled = [int][Math]::Floor(($percentage * $barWidth) / 100.0)
            $bar = ('#' * $filled) + ('-' * ($barWidth - $filled))
            $line = '[{0}] {1,3}%' -f $bar, $percentage
            $speed = Format-TirionDogfoodBytes ($Received / [Math]::Max($ElapsedSeconds, 0.001))
            $details = '  {0} / {1}  {2}/s' -f $receivedText, $totalText, $speed
            if (($line.Length + $details.Length) -lt $Columns) { return ($line + $details) }
            return $line
        }
        if ($Columns -gt 0) { return ('{0}%' -f $percentage) }
        return ('Downloaded {0} of {1} ({2}%)' -f $receivedText, $totalText, $percentage)
    }
    if ($Columns -gt 0) {
        if ($receivedText.Length -lt $Columns) { return $receivedText }
        return ''
    }
    return ('Downloaded {0}' -f $receivedText)
}

function Show-TirionDogfoodDownloadProgress {
    param(
        [Parameter(Mandatory = $true)][long] $Received,
        [AllowNull()] $Total,
        [Parameter(Mandatory = $true)][double] $ElapsedSeconds,
        [switch] $Final
    )
    if ($Final -and ($null -eq $Total -or $Total -le 0)) { $Total = $Received }
    try { $interactive = -not [Console]::IsOutputRedirected } catch { return }
    $columns = 0
    if ($interactive) {
        try { $columns = [Console]::WindowWidth } catch { return }
        if ($columns -le 0) { return }
    }
    $line = Get-TirionDogfoodDownloadProgressText -Received $Received -Total $Total `
        -ElapsedSeconds $ElapsedSeconds -Columns $columns
    if (-not $line) { return }
    if ($interactive) { Write-Host $line } else { Write-Host "$($script:TirionDogfoodLabel): $line" }
}

function Invoke-TirionDogfoodDownloadRequest {
    param(
        [Parameter(Mandatory = $true)][Net.Http.HttpClient] $Client,
        [Parameter(Mandatory = $true)][Uri] $Uri,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Token,
        [Parameter(Mandatory = $true)][bool] $SendAuthorization,
        [string] $Accept = 'application/vnd.github+json'
    )
    $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get, $Uri)
    # The host a TLS explanation names once retries of a cut handshake run out.
    $script:TirionDogfoodDownloadUri = $Uri
    try {
        $request.Headers.Accept.ParseAdd($Accept)
        $request.Headers.UserAgent.ParseAdd($script:TirionDogfoodUserAgent)
        # GitHub's answer is waited for however long it takes, in half
        # seconds, between which the person's stop reaches this run, and the
        # wait says so once it lasts.
        $sending = $Client.SendAsync($request, [Net.Http.HttpCompletionOption]::ResponseHeadersRead)
        $waiting = $null
        try {
            while (-not ([IAsyncResult]$sending).AsyncWaitHandle.WaitOne(500)) {
                if ($null -eq $waiting) { $waiting = Start-TirionDogfoodHeartbeat -Activity 'waiting for GitHub to answer' }
                Update-TirionDogfoodHeartbeat $waiting
            }
        } finally {
            Stop-TirionDogfoodHeartbeat $waiting
        }
        return $sending.GetAwaiter().GetResult()
    } catch {
        # A refused certificate or protocol is explained at once; a handshake
        # the network cut is left to the caller's retries.
        if ((Test-TirionDogfoodTlsFailure -Exception $_.Exception) -and
            -not (Test-TirionDogfoodTlsHandshakeCut -Exception $_.Exception)) {
            throw (New-TirionDogfoodTlsFailure -Uri $Uri)
        }
        throw
    } finally {
        $request.Dispose()
    }
}

function Get-TirionDogfoodRedirectUri {
    param(
        [Parameter(Mandatory = $true)][Net.Http.HttpResponseMessage] $Response,
        [Parameter(Mandatory = $true)][Uri] $CurrentUri
    )
    $status = [int] $Response.StatusCode
    $location = $Response.Headers.Location
    if ($null -eq $location) { throw "Download redirect $status had no Location header" }
    $nextUri = if ($location.IsAbsoluteUri) { $location } else { [Uri]::new($CurrentUri, $location) }
    # A raw cause, as an error .NET raises would be: the failure the command
    # line or Tirion Desktop's part says names what it failed to download.
    if ($nextUri.Scheme -cne 'https') {
        throw [InvalidOperationException]::new("GitHub did not return a secure $('')download URL")
    }
    return $nextUri
}

function Get-TirionDogfoodDownloadResponse {
    param(
        [Parameter(Mandatory = $true)][Net.Http.HttpClient] $Client,
        [Parameter(Mandatory = $true)][Uri] $Uri,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Token,
        [string] $Accept = 'application/vnd.github+json'
    )
    $currentUri = $Uri
    $sendAuthorization = [bool]$Token
    foreach ($redirect in 0..5) {
        $candidate = Invoke-TirionDogfoodDownloadRequest -Client $Client -Uri $currentUri `
            -Token $Token -SendAuthorization $sendAuthorization -Accept $Accept
        $status = [int] $candidate.StatusCode
        if ($status -lt 300 -or $status -ge 400) { return $candidate }
        try {
            $currentUri = Get-TirionDogfoodRedirectUri -Response $candidate -CurrentUri $currentUri
        } finally {
            $candidate.Dispose()
        }
        $sendAuthorization = $false
    }
    throw "GitHub returned too many $('')redirects"
}

# Whether a download's progress is worth another event since the last one:
# once a second has passed, or once another 2 % of its size has arrived, so
# a reader hears of a download often enough to draw it and no more often.
function Test-TirionDogfoodDownloadEventDue {
    param(
        [Parameter(Mandatory = $true)][long] $Received,
        [AllowNull()] $Total,
        [Parameter(Mandatory = $true)][long] $LastReceived,
        [Parameter(Mandatory = $true)][double] $LastSeconds,
        [Parameter(Mandatory = $true)][double] $Seconds
    )
    if (($Seconds - $LastSeconds) -ge 1.0) { return $true }
    return ($null -ne $Total -and $Total -gt 0 -and ($Received - $LastReceived) * 50 -ge $Total)
}

# A driven run's event for the download that runs, when it is one a reader
# draws.
function Write-TirionDogfoodDownloadEvent {
    param([Parameter(Mandatory = $true)][long] $Received, [AllowNull()] $Total)
    $download = $script:TirionDogfoodDownloadEvent
    if ($null -eq $download) { return }
    $size = $null
    if ($null -ne $Total -and $Total -gt 0) { $size = [long]$Total }
    Write-TirionDogfoodEvent ([ordered]@{
        event = 'download'; id = $download.Id; name = $download.Name; total = $size; done = $Received
    })
}

function Copy-TirionDogfoodDownloadContent {
    param(
        [Parameter(Mandatory = $true)][Net.Http.HttpResponseMessage] $Response,
        [Parameter(Mandatory = $true)][string] $Destination,
        [long] $ExpectedBytes = 0
    )
    $total = $Response.Content.Headers.ContentLength
    if (($null -eq $total -or $total -le 0) -and $ExpectedBytes -gt 0) { $total = $ExpectedBytes }
    $inputStream = $null
    $outputStream = $null
    try {
        $inputStream = $Response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
        $outputStream = [IO.File]::Open(
            $Destination,
            [IO.FileMode]::Create,
            [IO.FileAccess]::Write,
            [IO.FileShare]::None
        )
        $buffer = [byte[]]::new(1MB)
        $received = [long] 0
        $stopwatch = [Diagnostics.Stopwatch]::StartNew()
        $lastRender = [double] 0
        $lastBucket = -2
        # A driven run hears of the download at once, then as it arrives.
        $reporting = $null -ne $script:TirionDogfoodDownloadEvent -and [bool]$script:TirionDogfoodEventsPath
        if ($reporting) { Write-TirionDogfoodDownloadEvent -Received 0 -Total $total }
        $lastEventReceived = [long] 0
        $lastEventSeconds = [double] 0
        while ($true) {
            # Each part of the body is waited for however long it takes, in
            # half seconds, between which the person's stop reaches this run,
            # and the wait says so once it lasts; disposing the response ends
            # the read.
            $read = $inputStream.ReadAsync($buffer, 0, $buffer.Length)
            $waiting = $null
            try {
                while (-not ([IAsyncResult]$read).AsyncWaitHandle.WaitOne(500)) {
                    if ($null -eq $waiting) { $waiting = Start-TirionDogfoodHeartbeat -Activity 'waiting for GitHub to send the rest of the download' }
                    Update-TirionDogfoodHeartbeat $waiting
                }
            } finally {
                Stop-TirionDogfoodHeartbeat $waiting
            }
            $count = $read.GetAwaiter().GetResult()
            if ($count -le 0) { break }
            $outputStream.Write($buffer, 0, $count)
            $received += $count
            $elapsed = $stopwatch.Elapsed.TotalSeconds
            $bucket = if ($null -ne $total -and $total -gt 0) {
                [int][Math]::Floor([Math]::Min(99, ($received * 100.0) / $total) / 10.0)
            } else { -1 }
            if (($null -eq $total -or $received -lt $total) -and
                ($bucket -gt $lastBucket -or ($elapsed - $lastRender) -ge 10.0)) {
                Show-TirionDogfoodDownloadProgress -Received $received -Total $total `
                    -ElapsedSeconds $elapsed
                $lastRender = $elapsed
                $lastBucket = $bucket
            }
            if ($reporting -and (Test-TirionDogfoodDownloadEventDue -Received $received -Total $total `
                    -LastReceived $lastEventReceived -LastSeconds $lastEventSeconds -Seconds $elapsed)) {
                Write-TirionDogfoodDownloadEvent -Received $received -Total $total
                $lastEventReceived = $received
                $lastEventSeconds = $elapsed
            }
        }
        Show-TirionDogfoodDownloadProgress -Received $received -Total $total `
            -ElapsedSeconds $stopwatch.Elapsed.TotalSeconds -Final
        # The last event holds every byte, so a reader sees the download end
        # even when the source never told its size.
        if ($reporting) {
            $finalTotal = $total
            if ($null -eq $finalTotal -or $finalTotal -le 0) { $finalTotal = $received }
            Write-TirionDogfoodDownloadEvent -Received $received -Total $finalTotal
        }
    } finally {
        if ($null -ne $outputStream) { $outputStream.Dispose() }
        if ($null -ne $inputStream) { $inputStream.Dispose() }
    }
}

function Save-TirionDogfoodDownload {
    param(
        [Parameter(Mandatory = $true)][string] $Uri,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Token,
        [Parameter(Mandatory = $true)][string] $Destination,
        [long] $ExpectedBytes = 0,
        [string] $Accept = 'application/vnd.github+json'
    )
    try {
        Add-Type -AssemblyName System.Net.Http
    } catch {
        # A run's first download comes before any change, so it stops whole.
        throw "PowerShell couldn't load System.Net.Http, which the installer downloads with ($($_.Exception.Message.TrimEnd('.'))); nothing changed. A policy such as AppLocker may block it: ask your IT department to allow it."
    }
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $client = [Net.Http.HttpClient]::new($handler)
    # No clock ends a download, HttpClient's 100-second default included: a
    # slow or VPN link is waited for, told, until the person stops it.
    $client.Timeout = [Threading.Timeout]::InfiniteTimeSpan
    try {
        for ($retry = 0; ; $retry++) {
            $response = $null
            try {
                $response = Get-TirionDogfoodDownloadResponse -Client $client -Uri ([Uri] $Uri) -Token $Token -Accept $Accept
                if (-not $response.IsSuccessStatusCode) {
                    $status = [int]$response.StatusCode
                    if ($retry -lt $TirionDogfoodRequestRetries -and $status -in @(408, 429, 500, 502, 503, 504)) {
                        Start-Sleep -Seconds ($retry + 1)
                        continue
                    }
                    throw (New-TirionDogfoodHttpFailure -Response $response)
                }
                Copy-TirionDogfoodDownloadContent -Response $response -Destination $Destination `
                    -ExpectedBytes $ExpectedBytes
                return
            } catch {
                if ($retry -ge $TirionDogfoodRequestRetries -or
                    -not (Get-TirionDogfoodRequestFailure -Exception $_.Exception).Transient) {
                    if ((Test-TirionDogfoodTlsFailure -Exception $_.Exception) -and
                        $null -ne $script:TirionDogfoodDownloadUri) {
                        throw (New-TirionDogfoodTlsFailure -Uri $script:TirionDogfoodDownloadUri)
                    }
                    throw
                }
                Write-TirionDogfoodStatus "The download was interrupted; retrying ($($retry + 1)/$TirionDogfoodRequestRetries)" | Out-Host
                Start-Sleep -Seconds ($retry + 1)
            } finally {
                if ($null -ne $response) { $response.Dispose() }
            }
        }
    } finally {
        $client.Dispose()
        $handler.Dispose()
    }
}

# The User PATH is normally REG_EXPAND_SZ with entries such as
# %USERPROFILE%\bin. [Environment]::GetEnvironmentVariable returns it expanded
# and SetEnvironmentVariable writes a plain REG_SZ back, which froze every such
# entry to its current value on each install and uninstall. Read and write the
# raw value, keep its kind, and leave it alone when nothing changes.
function Get-TirionDogfoodRawUserPath {
    $kind = [Microsoft.Win32.RegistryValueKind]::ExpandString
    # A key there is none of is no PATH; one Windows will not read fails.
    if (-not (Test-Path -LiteralPath $TirionDogfoodUserEnvironmentKey)) { return [pscustomobject]@{ Value = $null; Kind = $kind } }
    $key = Get-Item -LiteralPath $TirionDogfoodUserEnvironmentKey -ErrorAction Stop
    $value = $key.GetValue(
        'Path',
        $null,
        [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames
    )
    if ($null -eq $value) { return [pscustomobject]@{ Value = $null; Kind = $kind } }
    return [pscustomobject]@{ Value = [string]$value; Kind = $key.GetValueKind('Path') }
}

function Set-TirionDogfoodRawUserPath {
    param(
        [AllowNull()][AllowEmptyString()][string] $Value,
        [Parameter(Mandatory = $true)] $Previous
    )
    if ([string]::Equals($Value, [string]$Previous.Value, [StringComparison]::Ordinal)) { return }
    if (-not $Value) {
        Remove-ItemProperty -LiteralPath $TirionDogfoodUserEnvironmentKey -Name 'Path' -ErrorAction Stop
    } else {
        if (-not (Test-Path -LiteralPath $TirionDogfoodUserEnvironmentKey)) {
            New-Item -Path $TirionDogfoodUserEnvironmentKey -Force | Out-Null
        }
        New-ItemProperty -LiteralPath $TirionDogfoodUserEnvironmentKey -Name 'Path' `
            -Value $Value -PropertyType $Previous.Kind -Force | Out-Null
    }
    Send-TirionDogfoodEnvironmentChange
}

# Announces a change to the saved environment, which a direct registry write
# does not: removing an unset variable through SetEnvironmentVariable sends
# the same WM_SETTINGCHANGE broadcast, so newly started programs see it. The
# removal passes [NullString]::Value, a real null: PowerShell hands $null to
# a .NET string as an empty one, which .NET 9 and later, under PowerShell 7.5
# and later, save as an empty variable rather than remove.
function Send-TirionDogfoodEnvironmentChange {
    [Environment]::SetEnvironmentVariable('TIRION_DOGFOOD_ENVIRONMENT_REFRESH', [NullString]::Value, 'User')
}

# Removes the empty TIRION_DOGFOOD_ENVIRONMENT_REFRESH an uninstall under
# PowerShell 7.5 or later saved where it meant to announce a change, only
# where the saved environment holds it empty: one with a value is not that
# leftover, and stays. An empty variable changes nothing for any program, so
# one that cannot go now stays for the next run.
function Remove-TirionDogfoodEnvironmentChangeLeft {
    try {
        $key = Get-Item -LiteralPath $TirionDogfoodUserEnvironmentKey -ErrorAction Stop
        $left = $key.GetValue('TIRION_DOGFOOD_ENVIRONMENT_REFRESH', $null,
            [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        if ($null -eq $left -or [string]$left -cne '') { return }
        Remove-ItemProperty -LiteralPath $TirionDogfoodUserEnvironmentKey -Name 'TIRION_DOGFOOD_ENVIRONMENT_REFRESH' -ErrorAction Stop
        Send-TirionDogfoodEnvironmentChange
    } catch {
        return
    }
}

# Whether $Path is a full path, as Tirion takes a home: on Windows a drive with
# its root (C:\...) or a share (\\server\share\...). A path below the current
# drive's root (\tirion), or one relative to a drive's current folder (C:tirion),
# names another folder from one shell to the next, so it is none.
function Test-TirionDogfoodFullPath {
    param([AllowEmptyString()][string] $Path)
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { return [IO.Path]::IsPathRooted($Path) }
    return $Path -match '\A([A-Za-z]:[\\/]|[\\/]{2}[^\\/])'
}

function ConvertTo-TirionDogfoodFullPath {
    param([Parameter(Mandatory = $true)][string] $Path)
    if (-not (Test-TirionDogfoodFullPath $Path)) { throw "Path must be absolute: $Path" }
    $fullPath = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetPathRoot($fullPath)
    if ($fullPath.Length -gt $root.Length) { $fullPath = $fullPath.TrimEnd('\', '/') }
    return $fullPath
}

function Test-TirionDogfoodTrue {
    param([AllowNull()][string] $Value)
    $spelling = if ($Value) { $Value.Trim() } else { '' }
    if (-not $spelling -or $spelling -in @('0', 'false', 'no', 'off', 'disabled')) {
        return $false
    }
    if ($spelling -in @('1', 'true', 'yes', 'on')) { return $true }
    throw "Expected a boolean value, got: $Value"
}

function Get-TirionDogfoodHomeForUninstall {
    $configured = [Environment]::GetEnvironmentVariable('TIRION_HOME', 'Process')
    if ($configured) {
        # Tirion refuses any other home, so no other is removed.
        if (-not (Test-TirionDogfoodFullPath $configured)) { throw "TIRION_HOME must be absolute: $configured" }
        return (ConvertTo-TirionDogfoodFullPath -Path $configured)
    }
    $ephemeral = [Environment]::GetEnvironmentVariable('TIRION_HOME_EPHEMERAL', 'Process')
    if (Test-TirionDogfoodTrue -Value $ephemeral) { return $null }
    if (-not $env:LOCALAPPDATA) { throw 'LOCALAPPDATA is required to resolve the default TIRION_HOME' }
    return (ConvertTo-TirionDogfoodFullPath -Path (Join-Path $env:LOCALAPPDATA 'Tirion'))
}

# The way on for an uninstall that cannot remove the data it was asked to:
# the same command keeping the data, which removes the rest of Tirion.
# Uninstall-TirionDogfood words it for the options it was given.
$script:TirionDogfoodKeepDataStep = 'run this command again with -KeepUserData'

# The refusal to remove the TIRION_HOME at $HomePath while $State, before
# anything is removed; $Cause, where there is one, says why.
function New-TirionDogfoodDataRefusal {
    param([Parameter(Mandatory = $true)][string] $HomePath, [Parameter(Mandatory = $true)][string] $State, [string] $Cause)
    return (New-TirionDogfoodFailure -Kind installer -Detail $Cause -Message (
        "Can't remove your Tirion data at $HomePath while $State" + $TirionDogfoodJoin + 'nothing was removed' +
        $TirionDogfoodJoin + $script:TirionDogfoodKeepDataStep))
}

function Resolve-TirionDogfoodHomeForRemoval {
    param([Parameter(Mandatory = $true)][string] $HomePath)
    $candidate = ConvertTo-TirionDogfoodFullPath -Path $HomePath
    $root = [IO.Path]::GetPathRoot($candidate)
    if ([string]::Equals($candidate, $root, [StringComparison]::OrdinalIgnoreCase)) {
        throw (New-TirionDogfoodDataRefusal -HomePath $candidate -State "it's a root folder")
    }
    if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    $item = Get-Item -LiteralPath $candidate -Force
    if (-not $item.PSIsContainer) { throw (New-TirionDogfoodDataRefusal -HomePath $candidate -State "it isn't a folder") }
    $pathItem = $item
    while ($null -ne $pathItem) {
        if (($pathItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw (New-TirionDogfoodDataRefusal -HomePath $candidate -State "it's reached through a link" `
                -Cause "$($pathItem.FullName) is a link or another reparse point")
        }
        if ([string]::Equals($pathItem.FullName, $root, [StringComparison]::OrdinalIgnoreCase)) {
            break
        }
        $pathItem = $pathItem.Parent
    }
    $candidate = ConvertTo-TirionDogfoodFullPath -Path $item.FullName
    if ($env:USERPROFILE) {
        $userProfile = ConvertTo-TirionDogfoodFullPath -Path $env:USERPROFILE
        $candidatePrefix = $candidate + [IO.Path]::DirectorySeparatorChar
        if ([string]::Equals($candidate, $userProfile, [StringComparison]::OrdinalIgnoreCase) -or
            $userProfile.StartsWith($candidatePrefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw (New-TirionDogfoodDataRefusal -HomePath $candidate -State "it's your home folder or holds it")
        }
    }
    return $candidate
}

# $PathValue without its entries for $Directory, in any spelling. Every other
# entry stays as written, an empty one and a separator at the end among them,
# as the install kept them when it put $Directory first.
function Get-TirionDogfoodPathWithout {
    param(
        [AllowNull()][string] $PathValue,
        [Parameter(Mandatory = $true)][string] $Directory
    )
    $expandedDirectory = [Environment]::ExpandEnvironmentVariables(
        $Directory.Trim().Trim('"')
    ).TrimEnd('\', '/')
    $remaining = @()
    foreach ($entry in @($PathValue -split ';')) {
        $trimmed = $entry.Trim()
        $expanded = [Environment]::ExpandEnvironmentVariables(
            $trimmed.Trim('"')
        ).TrimEnd('\', '/')
        if (-not $trimmed -or -not [string]::Equals(
            $expanded,
            $expandedDirectory,
            [StringComparison]::OrdinalIgnoreCase
        )) {
            $remaining += $entry
        }
    }
    return ($remaining -join ';')
}

# Whether the user PATH holds an entry for the folder $Destination, as
# Tirion's setup of new terminals puts it there (Get-TirionDogfoodPathWithout
# compares them); a PATH that cannot be read holds none.
function Test-TirionDogfoodUserPathNames {
    param([Parameter(Mandatory = $true)][string] $Destination)
    try { $value = [string](Get-TirionDogfoodRawUserPath).Value } catch { return $false }
    foreach ($entry in @($value -split ';')) {
        if ($entry.Trim() -and -not (Get-TirionDogfoodPathWithout -PathValue $entry -Directory $Destination)) { return $true }
    }
    return $false
}

function Set-TirionDogfoodSessionEnvironment {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $rest = Get-TirionDogfoodPathWithout -PathValue $env:Path -Directory $Destination
    $first = if ($rest) { "$Destination;$rest" } else { $Destination }
    if ($first.Length -le 32766) { $env:Path = $first }
}

function Remove-TirionDogfoodEnvironment {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [switch] $SkipEnvironmentUpdate
    )
    $env:Path = Get-TirionDogfoodPathWithout -PathValue $env:Path -Directory $Destination
    if ($env:TIRION_TELEMETRY_CONTEXT -ceq 'dogfood') {
        Remove-Item Env:TIRION_TELEMETRY_CONTEXT -ErrorAction SilentlyContinue
    }
    if ($SkipEnvironmentUpdate) {
        Write-TirionDogfoodStatus 'Persistent environment cleanup skipped'
        return
    }

    # Each change that fails is said, with what is left: the line below says
    # only what was done.
    $settings = 'remove it with "Edit environment variables for your account", then run this command again'
    try {
        $userPath = Get-TirionDogfoodRawUserPath
        Set-TirionDogfoodRawUserPath -Previous $userPath `
            -Value (Get-TirionDogfoodPathWithout -PathValue $userPath.Value -Directory $Destination)
        Remove-TirionDogfoodEnvironmentChangeLeft
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't remove $Destination from your user PATH" + $TirionDogfoodJoin +
            "it may still be there, and Tirion CLI is removed" + $TirionDogfoodJoin + $settings))
    }
    try {
        $userTelemetry = [Environment]::GetEnvironmentVariable('TIRION_TELEMETRY_CONTEXT', 'User')
        if ($userTelemetry -ceq 'dogfood') {
            # A real null removes it (Send-TirionDogfoodEnvironmentChange).
            [Environment]::SetEnvironmentVariable('TIRION_TELEMETRY_CONTEXT', [NullString]::Value, 'User')
        }
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't remove TIRION_TELEMETRY_CONTEXT from your user variables" + $TirionDogfoodJoin +
            "it may still be set, and Tirion CLI is removed" + $TirionDogfoodJoin + $settings))
    }
    Write-TirionDogfoodStatus ('Removed Tirion from PATH for new terminals')
}

function Get-TirionDogfoodInstallRecordPath {
    param([Parameter(Mandatory = $true)][string] $Destination)
    return (Join-Path $Destination $TirionDogfoodInstallRecordName)
}

# The lines of the ownership record at $Path, read as the UTF-8 without a
# byte order mark that Tirion's update writes it in. Windows PowerShell 5.1
# reads such a file in the system's code page unless told otherwise: a
# folder whose name has a letter outside ASCII, as a user folder named after
# its person often has, would read as another folder, one that is not there.
function Get-TirionDogfoodInstallRecordLines {
    param([Parameter(Mandatory = $true)][string] $Path)
    Get-Content -LiteralPath $Path -Encoding UTF8
}

# Whether $Exception says another handle holds the file this one opened:
# Windows' sharing or lock violation, or on another system the lock .NET
# takes for a file it opens unshared.
function Test-TirionDogfoodLockHeld {
    param([Parameter(Mandatory = $true)][Exception] $Exception)
    for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
        if ($cause -isnot [IO.IOException]) { continue }
        if (($cause.HResult -band 0xffff) -in @(32, 33)) { return $true }
        if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT -and $cause.GetType() -eq [IO.IOException]) { return $true }
    }
    return $false
}

# Who holds the update lock of the installation in $Destination, as the
# record a Tirion process keeps while it holds it names it, `tirion update, pid
# 4242`: only while that process runs with the start the record names, to
# the millisecond, and '' otherwise, as for a record no process proves.
function Get-TirionDogfoodUpdateLockHolder {
    param([Parameter(Mandatory = $true)][string] $Destination)
    try {
        $path = Join-Path (Join-Path $Destination $TirionDogfoodUpdateFolderName) 'lock-holder.json'
        if (-not (Test-TirionDogfoodRegularFile -Path $path)) { return '' }
        $holder = [IO.File]::ReadAllText((ConvertTo-TirionDogfoodNativePath $path)) | ConvertFrom-Json
        $process = $holder.process
        if ($null -eq $process -or -not (Test-TirionDogfoodWholeNumber $process.pid) -or
            -not (Test-TirionDogfoodWholeNumber $process.born_at_unix_ms)) {
            return ''
        }
        $running = Get-Process -Id ([int]$process.pid) -ErrorAction Stop
        $born = [DateTimeOffset]::new($running.StartTime.ToUniversalTime()).ToUnixTimeMilliseconds()
        if ($born -ne [long]$process.born_at_unix_ms) { return '' }
        $by = if ($holder.by -is [string] -and $holder.by) { "$($holder.by), " } else { '' }
        return ($by + "pid $($process.pid)")
    } catch {
        return ''
    }
}

# Whether the folder $Destination holds anything of a Tirion installation: an
# executable of Tirion's at its top, the runtime selection or the folder of
# the runtime's builds, the update folder, the folder of Tirion's internal
# files or a record of this installer's, any of which a first install cut
# short, or an uninstall, can leave without a launcher.
function Test-TirionDogfoodFolderHoldsTirion {
    param([Parameter(Mandatory = $true)][string] $Destination)
    foreach ($name in @($TirionDogfoodExecutables + @($TirionDogfoodRuntimePointer, $TirionDogfoodRuntimeReleases,
                $TirionDogfoodUpdateFolderName, '.tirion-internal'))) {
        if (Test-Path -LiteralPath (Join-Path $Destination $name)) { return $true }
    }
    return (Test-Path -LiteralPath (Get-TirionDogfoodInstallRecordPath -Destination $Destination))
}

# Takes the update lock of the installation in $Destination for this run:
# the lock file, opened unshared until Exit-TirionDogfoodUpdateLock, as an
# update's coordinator holds it. A folder that holds nothing of Tirion's
# (Test-TirionDogfoodFolderHoldsTirion) takes none. Windows keeps a file open only
# for a process that runs and closes it however that process ends, so an
# open refused for sharing shows that another run holds the lock now, which
# its holder's record names where it proves who
# (Get-TirionDogfoodUpdateLockHolder). A run a person follows at a console
# waits for as long as that holds, saying what it waits for and, from 10
# seconds on, for how long; Ctrl+C ends the wait and the run with nothing
# removed and says so. Any other run fails as busy at once, before it
# changes anything, naming that run as Tirion's own update does, another Tirion
# update still running. A lock that cannot be made at all stops the
# uninstall before anything is removed too. -Install words it for an
# install, which changed nothing, in place of an uninstall, which removed
# nothing.
function Enter-TirionDogfoodUpdateLock {
    param([Parameter(Mandatory = $true)][string] $Destination, [switch] $Install)
    $doing = if ($Install) { 'install' } else { 'uninstall' }
    $unchanged = if ($Install) { 'nothing changed' } else { 'nothing was removed' }
    if (-not (Test-TirionDogfoodFolderHoldsTirion -Destination $Destination)) { return $null }
    $path = Join-Path $Destination $TirionDogfoodUpdateLockName
    $heartbeat = $null
    # How the wait ended: taken, or left with a failure of its own; neither
    # once the person stopped it.
    $ended = $false
    try {
        while ($true) {
            try {
                $stream = [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
                $ended = $true
                return [pscustomobject]@{ Path = $path; Stream = $stream }
            } catch {
                if (-not (Test-TirionDogfoodLockHeld -Exception $_.Exception)) {
                    $ended = $true
                    $cause = $_.Exception
                    while ($cause -is [Management.Automation.MethodInvocationException] -and $null -ne $cause.InnerException) {
                        $cause = $cause.InnerException
                    }
                    if ($cause -is [UnauthorizedAccessException] -and -not (Test-Path -LiteralPath $path -PathType Container)) {
                        throw (New-TirionDogfoodFailure -Kind installer -Detail $cause.Message -Message (
                            "Can't $doing Tirion while $Destination isn't writable" + $TirionDogfoodJoin +
                            $unchanged + $TirionDogfoodJoin + 'make it writable, then run this command again'))
                    }
                    throw (New-TirionDogfoodFailure -Kind installer -Detail $cause.Message -Message (
                        "Couldn't $doing Tirion" + $TirionDogfoodJoin + $unchanged + $TirionDogfoodJoin + 'run this command again'))
                }
            }
            if ($null -eq $heartbeat) {
                $holder = Get-TirionDogfoodUpdateLockHolder -Destination $Destination
                $named = if ($holder) { " ($holder)" } else { '' }
                if ($script:TirionDogfoodDriven -or -not (Test-TirionDogfoodInteractiveInput)) { $ended = $true; break }
                Write-TirionDogfoodStatus ("Another Tirion update is running in $Destination$named" + $TirionDogfoodJoin +
                    'waiting for it to end' + $TirionDogfoodJoin + "Ctrl+C stops this run, and $unchanged") | Out-Host
                $heartbeat = Start-TirionDogfoodHeartbeat -Activity "waiting for the other Tirion update in $Destination to end"
            }
            Wait-TirionDogfoodUpdateLockInterval
            Update-TirionDogfoodHeartbeat $heartbeat
        }
    } finally {
        if ($null -ne $heartbeat) {
            if ($ended) {
                Stop-TirionDogfoodHeartbeat $heartbeat
            } else {
                [Console]::Error.WriteLine((Format-TirionDogfoodConsoleText ("$($script:TirionDogfoodLabel): Stopped waiting for the other Tirion update" +
                    $TirionDogfoodJoin + $unchanged)))
            }
        }
    }
    throw (New-TirionDogfoodFailure -Kind busy -Detail "another run holds $path open" -Message (
        "Can't $doing Tirion while another Tirion update is still running$named" + $TirionDogfoodJoin +
        $unchanged + $TirionDogfoodJoin + 'run this command again once it ends'))
}

# Half a second between two tries of the update lock while another run holds
# it.
function Wait-TirionDogfoodUpdateLockInterval {
    Start-Sleep -Milliseconds 500
}

# Lets the next run take the update lock, and removes its file unless that
# run already holds it. Without a lock, removes a lock file no run holds.
function Exit-TirionDogfoodUpdateLock {
    param([AllowNull()] $Lock, [string] $Destination)
    $path = if ($null -ne $Lock) { $Lock.Path } elseif ($Destination) { Join-Path $Destination $TirionDogfoodUpdateLockName } else { '' }
    if ($null -ne $Lock -and $null -ne $Lock.Stream) {
        $Lock.Stream.Dispose()
        $Lock.Stream = $null
    }
    if (-not $path) { return }
    try {
        if (Test-TirionDogfoodRegularFile -Path $path) { [IO.File]::Delete($path) }
    } catch {
        # Another run opened it meanwhile, which keeps it.
        return
    }
}

# The Tirion Desktop the ownership record at $Destination lists: its folder,
# its version and the SHA-256 of its tirion-desktop.exe; $null when the record
# lists none.
function Read-TirionDogfoodDesktopRecord {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $record = Get-TirionDogfoodInstallRecordPath -Destination $Destination
    if (-not (Test-TirionDogfoodRegularFile -Path $record)) { return $null }
    # A record this cannot read lists no app: the update reads and writes it
    # on its own terms.
    try { $lines = @(Get-TirionDogfoodInstallRecordLines -Path $record) } catch { return $null }
    if ($lines.Count -eq 0 -or $lines[0] -cne $TirionDogfoodInstallRecordHeader) { return $null }
    $fields = @{}
    foreach ($line in @($lines | Select-Object -Skip 1)) {
        $separator = $line.IndexOf('=')
        if ($separator -le 0) { continue }
        $name = $line.Substring(0, $separator)
        if ($name -cin @('tirion-desktop', 'tirion-desktop-version', 'tirion-desktop-path') -and
            -not $fields.ContainsKey($name)) {
            $fields[$name] = $line.Substring($separator + 1)
        }
    }
    $path = [string]$fields['tirion-desktop-path']
    if (-not $path -or -not [IO.Path]::IsPathRooted($path)) { return $null }
    return [pscustomobject]@{
        Path = $path
        Version = [string]$fields['tirion-desktop-version']
        Sha256 = [string]$fields['tirion-desktop']
    }
}

# Whether the ownership record at $Destination says to leave the saved
# terminal settings alone.
function Test-TirionDogfoodRecordedWithoutEnvironmentUpdate {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $record = Get-TirionDogfoodInstallRecordPath -Destination $Destination
    if (-not (Test-TirionDogfoodRegularFile -Path $record)) { return $false }
    try { $lines = @(Get-TirionDogfoodInstallRecordLines -Path $record) } catch { return $false }
    return ($lines.Count -gt 0 -and $lines[0] -ceq $TirionDogfoodInstallRecordHeader -and
        $lines -ccontains $TirionDogfoodShellUpdateRecordLine)
}

# Keeps the choice this run was given, to leave the saved terminal settings
# alone ($Skip) or not, in the ownership record at $Destination, for the runs
# and updates after it. A record no installer of ours wrote, or none, is left
# as it is; one that cannot be rewritten keeps what it said, as the warning
# tells.
function Set-TirionDogfoodRecordedEnvironmentUpdate {
    param([Parameter(Mandatory = $true)][string] $Destination, [switch] $Skip)
    $record = Get-TirionDogfoodInstallRecordPath -Destination $Destination
    if (-not (Test-TirionDogfoodRegularFile -Path $record)) { return }
    try { $lines = @(Get-TirionDogfoodInstallRecordLines -Path $record) } catch { $lines = @() }
    if ($lines.Count -eq 0 -or $lines[0] -cne $TirionDogfoodInstallRecordHeader) { return }
    if (($lines -ccontains $TirionDogfoodShellUpdateRecordLine) -eq [bool]$Skip) { return }
    $kept = [Collections.Generic.List[string]]::new()
    foreach ($line in $lines) { if ($line -cne $TirionDogfoodShellUpdateRecordLine) { [void]$kept.Add($line) } }
    if ($Skip) { [void]$kept.Add($TirionDogfoodShellUpdateRecordLine) }
    $staged = Join-Path $Destination ('.tirion-dogfood-install-' + [guid]::NewGuid())
    try {
        [IO.File]::WriteAllLines($staged, $kept, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $staged -Destination $record -Force
    } catch {
        if ($Skip) {
            Write-TirionDogfoodWarning -Kind path -Text ("Couldn't save your choice to leave your terminal settings alone" +
                $TirionDogfoodJoin + 'this run leaves them alone' + $TirionDogfoodJoin + 'run this command again with -NoEnvironmentUpdate')
        } else {
            Write-TirionDogfoodWarning -Kind path -Text ("Couldn't save your choice to set up new terminals" +
                $TirionDogfoodJoin + 'this run sets them up' + $TirionDogfoodJoin + 'run this command again with -NoEnvironmentUpdate:$false')
        }
    } finally {
        Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
    }
}

function Get-TirionDogfoodOwnedExecutablePaths {
    param([Parameter(Mandatory = $true)][string] $Destination)
    foreach ($name in $TirionDogfoodExecutables) {
        $path = Join-Path $Destination $name
        if (-not (Test-Path -LiteralPath $path)) { continue }
        if (Test-Path -LiteralPath $path -PathType Container) {
            throw ("Can't remove Tirion's program at $path while it's a folder" + $TirionDogfoodJoin + 'nothing was removed' +
                $TirionDogfoodJoin + 'move that folder elsewhere, then run this command again')
        }
        Write-Output $path
    }
}

# The names and digests the ownership record $Record holds. Its callers
# check the record first or take a failure here as no record, so what it
# throws reaches a person only as the cause beneath a failure.
function Read-TirionDogfoodInstallRecord {
    param([Parameter(Mandatory = $true)][string] $Record)
    if (-not (Test-Path -LiteralPath $Record -PathType Leaf)) {
        throw ("Tirion's installation record at $Record isn't a file")
    }

    $lines = @(Get-TirionDogfoodInstallRecordLines -Path $Record)
    if ($lines.Count -eq 0 -or $lines[0] -cne $TirionDogfoodInstallRecordHeader) {
        throw ("Tirion's installation record at $Record isn't one this installer wrote")
    }
    $recorded = @{}
    foreach ($line in @($lines | Select-Object -Skip 1)) {
        $separator = $line.IndexOf('=')
        if ($separator -le 0) { continue }
        $recorded[$line.Substring(0, $separator)] = $line.Substring($separator + 1)
    }
    return $recorded
}

function New-TirionDogfoodUnrecordedRefusal {
    param([Parameter(Mandatory = $true)][string[]] $Paths)
    $named = $Paths[-1]
    $them = 'it'
    $may = 'it may'
    if ($Paths.Count -gt 1) {
        $named = (@($Paths | Select-Object -SkipLast 1) -join ', ') + ' and ' + $named
        $them = 'them'
        $may = 'they may'
    }
    return (New-TirionDogfoodFailure -Kind installer -Message (
        "Can't remove $named" + $TirionDogfoodJoin + "this installer has no record of putting $them there, so $may be another installation's" +
        $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin + "move $them elsewhere, then run this command again"))
}

# Checks, before the uninstall removes anything, that the ownership record
# names each of Tirion's executables at the top of the folder with the
# digest it still has; a folder with none of them needs no record.
function Assert-TirionDogfoodInstallRecord {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $present = @(Get-TirionDogfoodOwnedExecutablePaths -Destination $Destination)
    $record = Get-TirionDogfoodInstallRecordPath -Destination $Destination
    $recorded = @{}
    if (Test-Path -LiteralPath $record) {
        # Something else at the record's name is in the way of the record an
        # install would write there.
        if (-not (Test-Path -LiteralPath $record -PathType Leaf)) {
            throw ("Can't uninstall Tirion while $record, where this installer records what it installed, isn't a file" +
                $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin + 'remove it yourself, then run this command again')
        }
        $lines = @(Get-TirionDogfoodInstallRecordLines -Path $record)
        if ($lines.Count -eq 0 -or $lines[0] -cne $TirionDogfoodInstallRecordHeader) {
            throw (New-TirionDogfoodFailure -Kind installer -Message (
                "Can't uninstall Tirion from $Destination while $record is there" + $TirionDogfoodJoin +
                "it isn't a record this installer wrote, so it may be yours" + $TirionDogfoodJoin + 'nothing was removed' +
                $TirionDogfoodJoin + 'move it elsewhere, then run this command again'))
        }
        $recorded = Read-TirionDogfoodInstallRecord -Record $record
    }
    $unrecorded = @($present | Where-Object { -not $recorded.ContainsKey([IO.Path]::GetFileName($_)) })
    if ($unrecorded.Count -gt 0) { throw (New-TirionDogfoodUnrecordedRefusal -Paths $unrecorded) }
    foreach ($path in $present) {
        $name = [IO.Path]::GetFileName($path)
        $actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
        if (-not [string]::Equals($actual, [string]$recorded[$name], [StringComparison]::OrdinalIgnoreCase)) {
            throw ("Can't remove $path" + $TirionDogfoodJoin + "it changed since this installer put it there, so it may be another installation's" +
                $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin + 'move it elsewhere, then run this command again')
        }
    }
}

# Whether tirion.exe is still the launcher the ownership record names. With
# nothing at the record's name, as the public installer or a copied build
# leaves an installation, it is not: the run installs it again, and the update
# that installs it writes the record, so the installation is this installer's
# from then on and updates itself, as the POSIX installer does. Something else
# at the record's name, a record that names no launcher, or one this installer
# cannot read, proves nothing either way.
function Test-TirionDogfoodRecordedLauncher {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $recordPath = Get-TirionDogfoodInstallRecordPath -Destination $Destination
    if ($null -eq (Get-TirionDogfoodFileSystemItem $recordPath)) { return $false }
    if (-not (Test-TirionDogfoodRegularFile -Path $recordPath)) { return $true }
    try { $recorded = Read-TirionDogfoodInstallRecord -Record $recordPath } catch { return $true }
    $digest = [string]$recorded['tirion.exe']
    if ($digest -cnotmatch '\A[0-9a-f]{64}\z') { return $true }
    $launcher = Join-Path $Destination 'tirion.exe'
    return ((Test-TirionDogfoodRegularFile -Path $launcher) -and (Get-TirionDogfoodFileSha256 $launcher) -ceq $digest)
}

function Assert-TirionDogfoodNoRunningProcesses {
    param(
        [AllowNull()][AllowEmptyString()][string] $HomePath,
        [AllowNull()][AllowEmptyString()][string] $Destination
    )
    # While a process of the installation in $Destination runs, Windows
    # refuses to remove its files, so the uninstall stops here, naming each
    # as `<name> (pid <id>)`, as an install over an older Tirion does. A
    # process of the installation is one whose program is under its folder,
    # the launcher, a runtime build or the sandbox spawner: Windows names the
    # program of the person's own processes, and another installation's
    # Tirion holds none of these files. One of this user whose program
    # Windows does not name may be the installation's, and is never taken as
    # absent; another user's holds none of this user's installation. The
    # installation's telemetry senders and the processes that prepare its
    # Help knowledge are no process a person can close: the uninstall ends
    # them itself (Stop-TirionDogfoodTelemetrySenders,
    # Stop-TirionDogfoodHelpPreparations). Without $Destination, every
    # Tirion process counts.
    $senders = @()
    $folder = ''
    if ($Destination) {
        $senders = @(@(Get-TirionDogfoodTelemetrySenders -Destination $Destination) +
            @(Get-TirionDogfoodHelpPreparations -Destination $Destination) | ForEach-Object { [int]$_.ProcessId })
        $folder = [IO.Path]::GetFullPath($Destination).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    }
    $running = [Collections.Generic.List[string]]::new()
    $unplaced = [Collections.Generic.List[string]]::new()
    foreach ($process in @(Get-Process -Name @('tirion', 'tirion-sandbox-spawner') -ErrorAction SilentlyContinue |
            Where-Object { $senders -notcontains [int]$_.Id } | Sort-Object -Property Id)) {
        $named = "$($process.ProcessName) (pid $($process.Id))"
        if (-not $folder) { $running.Add($named); continue }
        $path = $null
        try { $path = [string]$process.Path } catch { $path = $null }
        if ($path) {
            if ($path.StartsWith($folder, [StringComparison]::OrdinalIgnoreCase)) { $running.Add($named) }
        } elseif (-not (Test-TirionDogfoodProcessGone $process) -and
                -not (Test-TirionDogfoodAnotherUsersProcess -Id ([int]$process.Id))) {
            $unplaced.Add($named)
        }
    }
    if ($running.Count -eq 0 -and $unplaced.Count -eq 0) { return }
    $head = if ($unplaced.Count -eq 0) {
        "Can't uninstall Tirion while it runs: "
    } elseif ($running.Count -eq 0) {
        "Can't uninstall Tirion while these may be running it: "
    } else {
        "Can't uninstall Tirion while these run it or may be running it: "
    }
    throw ($head + ((@($running) + @($unplaced)) -join ', ') +
        $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin +
        'quit Tirion Desktop, close Tirion''s terminals and run "tirion service stop", then run this command again')
}

# Whether Windows no longer has the process $Process it listed a moment
# before: one that ended since, as the app the uninstall has just quit may
# while Windows tears it down, its program then reading as nothing, is
# gone, and no process that may be the installation's. One Windows still
# has but does not let this account look into is not gone.
function Test-TirionDogfoodProcessGone {
    param([Parameter(Mandatory = $true)] $Process)
    try { $now = Get-Process -Id ([int]$Process.Id) -ErrorAction Stop } catch { return $true }
    try { return [bool]$now.HasExited } catch { return $false }
}

# The processes that run a program from the installation's update folder in
# $Destination, a stage's tirion.exe above all: the update's own, its
# coordinator, its watchdog or a later start of it, which end by themselves
# once the update ended. Windows removes no program that runs, nor a file a
# program holds open. A process whose program Windows does not name to this
# run is not counted: the update runs as the person, whose programs it names.
function Get-TirionDogfoodUpdateProcesses {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $folder = [IO.Path]::GetFullPath((Join-Path $Destination $TirionDogfoodUpdateFolderName)).TrimEnd('\', '/') +
        [IO.Path]::DirectorySeparatorChar
    return @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
            $path = $null
            try { $path = [string]$_.Path } catch { $path = $null }
            $path -and $path.StartsWith($folder, [StringComparison]::OrdinalIgnoreCase)
        } | Sort-Object -Property Id)
}

# Whether the process $Id that ran the program $Path, and started at $Born
# where that could be read, ended: Windows lists it no more, says it
# exited, or gives its id to another process. That one is told by what can
# be read of both: by its start where both starts read, else by its
# program, which this account reads for its own processes, so one whose
# program it cannot read now is another's.
function Test-TirionDogfoodUpdateProcessEnded {
    param([Parameter(Mandatory = $true)][int] $Id, $Born, [string] $Path)
    try { $now = Get-Process -Id $Id -ErrorAction Stop } catch { return $true }
    try { if ($now.HasExited) { return $true } } catch { $null = $_ }
    $nowBorn = Get-TirionDogfoodProcessBorn $now
    if ($null -ne $Born -and $null -ne $nowBorn) { return ($nowBorn -ne $Born) }
    $nowPath = $null
    try { $nowPath = [string]$now.Path } catch { $nowPath = $null }
    return -not ($Path -and [string]::Equals($nowPath, $Path, [StringComparison]::OrdinalIgnoreCase))
}

# A quarter of a second between two looks at the update's processes.
function Wait-TirionDogfoodUpdateProcessInterval {
    Start-Sleep -Milliseconds 250
}

# Waits for the processes of the update that run a program from the
# installation's update folder in $Destination (Get-TirionDogfoodUpdateProcesses)
# to end, as they do by themselves once the update ended, so nothing is
# removed while one runs. The wait has no clock: it ends with their end,
# says so in the installer's waiting form once it lasted a moment, and the
# person's Ctrl+C ends it and the run with "Stopped" and $Unchanged. An
# update still under way is not waited for here: its lock and its record
# decide (Enter-TirionDogfoodUpdateLock, Assert-TirionDogfoodUninstallAllowed).
function Wait-TirionDogfoodUpdateProcesses {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [Parameter(Mandatory = $true)][string] $Unchanged
    )
    if ((Read-TirionDogfoodStandingUpdate -Destination $Destination).State -ceq 'open') { return }
    $waited = @{}
    $heartbeat = $null
    $waitingFor = ''
    # How the wait ended: with the processes' end, or with a failure of its
    # own; neither once the person stopped it.
    $ended = $false
    try {
        while ($true) {
            # Each by its id and its start, so one that took the id of one
            # that ended joins before that one goes.
            foreach ($process in @(Get-TirionDogfoodUpdateProcesses -Destination $Destination)) {
                $born = Get-TirionDogfoodProcessBorn $process
                $key = "$($process.Id):$born"
                if ($waited.ContainsKey($key)) { continue }
                $waited[$key] = [pscustomobject]@{
                    Id = [int]$process.Id; Born = $born; Path = [string]$process.Path
                    Named = "$($process.ProcessName) (pid $($process.Id))"
                }
            }
            foreach ($key in @($waited.Keys)) {
                $entry = $waited[$key]
                if (Test-TirionDogfoodUpdateProcessEnded -Id $entry.Id -Born $entry.Born -Path $entry.Path) { $waited.Remove($key) }
            }
            if ($waited.Count -eq 0) {
                $ended = $true
                return
            }
            # It says what it waits for now: one that ended goes from its
            # words, and one that started since comes in.
            $named = @($waited.Values | Sort-Object -Property Id | ForEach-Object { $_.Named } | Select-Object -Unique) -join ', '
            if ($named -cne $waitingFor) {
                Stop-TirionDogfoodHeartbeat $heartbeat
                $heartbeat = Start-TirionDogfoodHeartbeat -Activity "waiting for the update's $named to end"
                $waitingFor = $named
            }
            Wait-TirionDogfoodUpdateProcessInterval
            Update-TirionDogfoodHeartbeat $heartbeat
        }
    } catch {
        $ended = $true
        throw
    } finally {
        if ($null -ne $heartbeat) {
            if ($ended) {
                Stop-TirionDogfoodHeartbeat $heartbeat
            } else {
                [Console]::Error.WriteLine((Format-TirionDogfoodConsoleText ("$($script:TirionDogfoodLabel): Stopped" + $TirionDogfoodJoin + $Unchanged)))
            }
        }
    }
}

# Whether Windows says the process $Id is another user's. One whose owner
# it does not say is not taken as another user's.
function Test-TirionDogfoodAnotherUsersProcess {
    param([Parameter(Mandatory = $true)][int] $Id)
    if (-not (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue)) { return $false }
    try {
        $process = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $Id" -ErrorAction Stop
        if ($null -eq $process) { return $false }
        $owner = Invoke-CimMethod -InputObject $process -MethodName GetOwner -ErrorAction Stop
        if ($owner.ReturnValue -ne 0 -or -not $owner.User) { return $false }
        # Windows names an account whatever the case of its letters.
        return -not ([string]::Equals([string]$owner.User, $env:USERNAME, [StringComparison]::OrdinalIgnoreCase) -and
            [string]::Equals([string]$owner.Domain, $env:USERDOMAIN, [StringComparison]::OrdinalIgnoreCase))
    } catch {
        return $false
    }
}

# The account signed in to the Windows session this process runs in, as
# Windows names it (DOMAIN\name): the session of the process itself, a
# remote one included, never the machine's console. $null where nobody is
# signed in to it, as in an SSH session, or it cannot be read.
function Get-TirionDogfoodSessionUser {
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { return $null }
    try {
        if (-not ('TirionDogfoodSession' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class TirionDogfoodSession {
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool WTSQuerySessionInformationW(IntPtr server, int session, int infoClass,
        out IntPtr buffer, out int bytes);

    [DllImport("wtsapi32.dll")]
    private static extern void WTSFreeMemory(IntPtr memory);

    // The session's WTSUserName (5) or WTSDomainName (7); null where it
    // cannot be read.
    private static string Read(int session, int infoClass) {
        IntPtr buffer;
        int bytes;
        if (!WTSQuerySessionInformationW(IntPtr.Zero, session, infoClass, out buffer, out bytes)) { return null; }
        try { return Marshal.PtrToStringUni(buffer); } finally { WTSFreeMemory(buffer); }
    }

    // The account signed in to the session, DOMAIN\name; null where nobody is.
    public static string User(int session) {
        string name = Read(session, 5);
        if (String.IsNullOrEmpty(name)) { return null; }
        string domain = Read(session, 7);
        return String.IsNullOrEmpty(domain) ? name : domain + "\\" + name;
    }
}
'@
        }
        return [TirionDogfoodSession]::User([Diagnostics.Process]::GetCurrentProcess().SessionId)
    } catch {
        return $null
    }
}

# Who this PowerShell runs as: Elevated, whether its token holds the
# Administrators group's rights, as "Run as administrator" gives them; User
# and UserSid, the account it runs as, by name (DOMAIN\name) and by the
# security identifier its token carries, which needs no lookup; SessionUser,
# the account signed in to its session (Get-TirionDogfoodSessionUser); and
# AdminApproval, whether User Account Control asks for an administrator's
# approval at all: not where the registry's EnableLUA says 0, as every
# administrator's token is elevated then. The last two are read only for an
# elevated token, the one case that asks them. A token it cannot read, and
# any off Windows, reads as not elevated, which changes nothing of a run.
function Get-TirionDogfoodRunAccount {
    $unread = [pscustomobject]@{ Elevated = $false; User = $null; UserSid = $null; SessionUser = $null; AdminApproval = $true }
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { return $unread }
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $elevated = ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $unread
    }
    $sessionUser = $null
    $adminApproval = $true
    if ($elevated) {
        $sessionUser = Get-TirionDogfoodSessionUser
        try {
            $adminApproval = (Get-ItemProperty -ErrorAction Stop -Name EnableLUA `
                -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System').EnableLUA -ne 0
        } catch {
            $adminApproval = $true
        }
    }
    return [pscustomobject]@{
        Elevated = $elevated; User = $identity.Name; UserSid = [string]$identity.User
        SessionUser = $sessionUser; AdminApproval = $adminApproval
    }
}

# The security identifier of the account named $Name (DOMAIN\name), as
# Windows looks it up; it throws where it can't, as for an account it does
# not know or a domain it cannot reach.
function Get-TirionDogfoodAccountSid {
    param([Parameter(Mandatory = $true)][string] $Name)
    return [string]([Security.Principal.NTAccount]::new($Name).Translate([Security.Principal.SecurityIdentifier]))
}

# Whether PowerShell runs as another account than the one signed in to its
# session ($Account, Get-TirionDogfoodRunAccount), on evidence alone: the
# names differ, whatever the case of their letters, and the identifier the
# session's name stands for differs from the one the token carries. What
# can't be established reads as the same account: a name Windows can't look
# up, as one it names two ways or one of a domain it can't reach.
function Test-TirionDogfoodOtherAccount {
    param([Parameter(Mandatory = $true)] $Account)
    if (-not $Account.User -or -not $Account.UserSid -or -not $Account.SessionUser) { return $false }
    if ([string]::Equals($Account.User, $Account.SessionUser, [StringComparison]::OrdinalIgnoreCase)) { return $false }
    try {
        $sessionSid = Get-TirionDogfoodAccountSid -Name $Account.SessionUser
    } catch {
        return $false
    }
    return [bool]($sessionSid -and
        -not [string]::Equals($sessionSid, $Account.UserSid, [StringComparison]::OrdinalIgnoreCase))
}

function Get-TirionDogfoodOtherAccountRefusal {
    param([Parameter(Mandatory = $true)] $Account)
    if (-not $Account.Elevated -or -not (Test-TirionDogfoodOtherAccount -Account $Account)) { return $null }
    return "Can't install Tirion while PowerShell runs as $($Account.User), not as $($Account.SessionUser)" +
        $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
        'open PowerShell without "Run as administrator", then run this command again'
}

# Stops a person's install, its dry run and its repair before anything
# changes where PowerShell runs elevated as another account than the
# session's (Get-TirionDogfoodOtherAccountRefusal).
function Assert-TirionDogfoodInstallAccount {
    $refusal = Get-TirionDogfoodOtherAccountRefusal -Account (Get-TirionDogfoodRunAccount)
    if ($refusal) { throw (New-TirionDogfoodFailure -Kind installer -Message $refusal) }
}

# What a run says before it hands over a stage that holds Tirion Desktop
# from PowerShell elevated as the person's own account ($Account,
# Get-TirionDogfoodRunAccount): the app's Setup then runs with administrator
# rights, which marks its uninstaller as needing them from then on, so
# Windows asks for an administrator's approval at every removal. $null where
# the token is not elevated, where User Account Control asks no approval at
# all (AdminApproval), or where the account is another's, which is refused
# before (Get-TirionDogfoodOtherAccountRefusal).
function Get-TirionDogfoodElevatedSetupWarning {
    param([Parameter(Mandatory = $true)] $Account)
    if (-not $Account.Elevated -or $Account.AdminApproval -eq $false -or
        (Get-TirionDogfoodOtherAccountRefusal -Account $Account)) { return $null }
    return 'This PowerShell runs as administrator, so Windows will ask for an administrator''s approval each time ' +
        'Tirion Desktop is removed' + $TirionDogfoodJoin +
        'to avoid that, install from PowerShell opened without "Run as administrator"'
}

function Assert-TirionDogfoodDataNotInUse {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [AllowNull()][AllowEmptyString()][string] $DesktopExecutable
    )
    $senders = @(@(Get-TirionDogfoodSenderIds) + @(Get-TirionDogfoodHelpPreparationIds))
    $quit = @()
    if ($DesktopExecutable) { $quit = @(Get-TirionDogfoodDesktopProcesses -Executable $DesktopExecutable | ForEach-Object { [int]$_.Id }) }
    $running = @(@(Get-Process -Name @('tirion', 'tirion-sandbox-spawner') -ErrorAction SilentlyContinue) +
        @(Get-TirionDogfoodDesktopNamedProcesses) |
        Where-Object { $senders -notcontains [int]$_.Id -and $quit -notcontains [int]$_.Id } |
        Where-Object { -not (Test-TirionDogfoodProcessGone $_) -and -not (Test-TirionDogfoodAnotherUsersProcess -Id ([int]$_.Id)) } |
        Sort-Object -Property Id)
    if ($running.Count -eq 0) { return }
    throw ("Can't remove your Tirion data while Tirion runs: " + (@($running | ForEach-Object { "$($_.ProcessName) (pid $($_.Id))" }) -join ', ') +
        $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin +
        'quit Tirion Desktop, close Tirion''s terminals and run "tirion service stop", then run this command again')
}

# The arguments a program reads from its command line $CommandLine, split
# as the Rust standard library splits them for Tirion: the program's own
# name ends at the first space or tab outside quotes, and a quote in it only
# opens or closes a quoted part. In the arguments after it, 2n backslashes
# and a quote are n backslashes and a quote that opens or closes a quoted
# part, 2n+1 backslashes and a quote are n backslashes and a quote, a
# backslash before any other character is itself, and two quotes inside a
# quoted part are one quote.
function Split-TirionDogfoodCommandLine {
    param([AllowNull()][AllowEmptyString()][string] $CommandLine)
    if (-not $CommandLine) { return }
    $arguments = [Collections.Generic.List[string]]::new()
    $current = [Text.StringBuilder]::new()
    $quoted = $false
    $index = 0
    while ($index -lt $CommandLine.Length) {
        $character = $CommandLine[$index]
        if ($character -eq [char]'"') {
            $quoted = -not $quoted
        } elseif (-not $quoted -and ($character -eq [char]' ' -or $character -eq [char]"`t")) {
            break
        } else {
            [void]$current.Append($character)
        }
        $index++
    }
    $arguments.Add($current.ToString())
    while ($index -lt $CommandLine.Length -and ($CommandLine[$index] -eq [char]' ' -or $CommandLine[$index] -eq [char]"`t")) { $index++ }
    [void]$current.Clear()
    $quoted = $false
    while ($index -lt $CommandLine.Length) {
        $character = $CommandLine[$index]
        if (-not $quoted -and ($character -eq [char]' ' -or $character -eq [char]"`t")) {
            $arguments.Add($current.ToString())
            [void]$current.Clear()
            while ($index -lt $CommandLine.Length -and ($CommandLine[$index] -eq [char]' ' -or $CommandLine[$index] -eq [char]"`t")) { $index++ }
        } elseif ($character -eq [char]'\') {
            $slashes = 0
            while ($index -lt $CommandLine.Length -and $CommandLine[$index] -eq [char]'\') { $slashes++; $index++ }
            if ($index -lt $CommandLine.Length -and $CommandLine[$index] -eq [char]'"') {
                [void]$current.Append(('\' * [int][Math]::Floor($slashes / 2)))
                if ($slashes % 2 -eq 1) {
                    [void]$current.Append('"')
                    $index++
                }
            } else {
                [void]$current.Append(('\' * $slashes))
            }
        } elseif ($character -eq [char]'"' -and $quoted) {
            if ($index + 1 -ge $CommandLine.Length) {
                # The line ends inside the quoted part: the argument stands,
                # empty or not.
                $index++
                break
            }
            if ($CommandLine[$index + 1] -eq [char]'"') {
                [void]$current.Append('"')
                $index += 2
            } else {
                $quoted = $false
                $index++
            }
        } elseif ($character -eq [char]'"') {
            $quoted = $true
            $index++
        } else {
            [void]$current.Append($character)
            $index++
        }
    }
    if ($current.Length -gt 0 -or $quoted) { $arguments.Add($current.ToString()) }
    return $arguments.ToArray()
}

function Get-TirionDogfoodSenderArguments {
    param([AllowNull()][AllowEmptyString()][string] $CommandLine)
    $arguments = @(Split-TirionDogfoodCommandLine -CommandLine $CommandLine)
    # Ordinal, as Tirion compares the argument's code units: a linguistic
    # comparison takes a soft hyphen in it as nothing.
    if ($arguments.Count -lt 2 -or -not [string]::Equals($arguments[1], '__tirion_telemetry_sender', [StringComparison]::Ordinal)) {
        return $null
    }
    return ,$arguments
}

# Whether the process $Process, as Win32_Process describes it, is a
# telemetry sender of the installation in $Destination: its executable is
# the installation's, the launcher or a runtime build under its folder, and
# its command line runs the sender's private entrypoint
# (Get-TirionDogfoodSenderArguments). A Tirion process leaves one to send what it
# recorded, which no person starts or sees. Windows names the executable
# and the command line of the person's own processes, and of no other's,
# which is never this installation's sender.
function Test-TirionDogfoodTelemetrySender {
    param($Process, [Parameter(Mandatory = $true)][string] $Destination)
    if ($null -eq $Process) { return $false }
    $executable = [string]$Process.ExecutablePath
    if (-not $executable -or $null -eq (Get-TirionDogfoodSenderArguments -CommandLine ([string]$Process.CommandLine))) {
        return $false
    }
    $folder = [IO.Path]::GetFullPath($Destination).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    # Windows names a file the same whatever the case of its letters, and
    # by its code units: an ordinal comparison that ignores case.
    return ($executable.StartsWith($folder, [StringComparison]::OrdinalIgnoreCase) -and
        [string]::Equals([IO.Path]::GetFileName($executable), 'tirion.exe', [StringComparison]::OrdinalIgnoreCase))
}

function Test-TirionDogfoodHelpPreparationLine {
    param([AllowNull()][AllowEmptyString()][string] $CommandLine)
    $arguments = @(Split-TirionDogfoodCommandLine -CommandLine $CommandLine)
    return ($arguments.Count -eq 2 -and [string]::Equals($arguments[1], '__tirion_help_index', [StringComparison]::Ordinal))
}

# Whether the process $Process, as Win32_Process describes it, prepares the
# Help knowledge of the installation in $Destination: its executable is the
# installation's, the launcher or a runtime build under its folder, and its
# command line runs that preparation (Test-TirionDogfoodHelpPreparationLine).
# No person starts or sees one, and an end at any point leaves only the
# folder it prepared in, inside the Help the uninstall removes.
function Test-TirionDogfoodHelpPreparation {
    param($Process, [Parameter(Mandatory = $true)][string] $Destination)
    if ($null -eq $Process) { return $false }
    $executable = [string]$Process.ExecutablePath
    if (-not $executable -or -not (Test-TirionDogfoodHelpPreparationLine -CommandLine ([string]$Process.CommandLine))) {
        return $false
    }
    $folder = [IO.Path]::GetFullPath($Destination).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    return ($executable.StartsWith($folder, [StringComparison]::OrdinalIgnoreCase) -and
        [string]::Equals([IO.Path]::GetFileName($executable), 'tirion.exe', [StringComparison]::OrdinalIgnoreCase))
}

function Test-TirionDogfoodHomeSender {
    param($Process, [Parameter(Mandatory = $true)][string] $HomePath)
    if ($null -eq $Process) { return $false }
    if (-not [string]::Equals([IO.Path]::GetFileName([string]$Process.ExecutablePath), 'tirion.exe', [StringComparison]::OrdinalIgnoreCase)) {
        return $false
    }
    $arguments = Get-TirionDogfoodSenderArguments -CommandLine ([string]$Process.CommandLine)
    if ($null -eq $arguments -or $arguments.Count -lt 3) { return $false }
    $store = [string]$arguments[2]
    if ($store -cnotmatch '\A(?:[A-Za-z]:[\\/]|[\\/]{2})') { return $false }
    $telemetry = [IO.Path]::GetDirectoryName($store)
    # Tirion reads the store's last two parts by their code units, case
    # and all, and Windows names a folder whatever the case of its letters.
    if (-not [string]::Equals([IO.Path]::GetFileName($store), 'telemetry.db', [StringComparison]::Ordinal) -or
            -not [string]::Equals([IO.Path]::GetFileName($telemetry), 'telemetry', [StringComparison]::Ordinal)) {
        return $false
    }
    $senderHome = [IO.Path]::GetFullPath([IO.Path]::GetDirectoryName($telemetry)).TrimEnd('\', '/')
    return [string]::Equals($senderHome, [IO.Path]::GetFullPath($HomePath).TrimEnd('\', '/'), [StringComparison]::OrdinalIgnoreCase)
}

# What Win32_Process says of the processes $Filter names. A look Windows
# does not answer stops the run, said as one, with what Windows said as its
# cause, never taken as no process: a telemetry sender it could not see
# would be named as a process to close, which no person can. $Unchanged
# says what is left at that stage, and $Step the way on.
function Get-TirionDogfoodWindowsProcesses {
    param(
        [Parameter(Mandatory = $true)][string] $Filter,
        [string] $Unchanged = 'nothing was removed',
        [string] $Step = 'run this command again'
    )
    try {
        return @(Get-CimInstance -ClassName Win32_Process -Filter $Filter -ErrorAction Stop)
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't check what of Tirion runs" + $TirionDogfoodJoin + $Unchanged + $TirionDogfoodJoin + $Step))
    }
}

# What Win32_Process says of the processes named tirion.exe, as a telemetry
# sender runs, asked only where Get-Process, which needs no WMI, lists one
# named tirion: with none listed there is no sender to tell apart, so a
# Windows that does not answer the look stops nothing there.
function Get-TirionDogfoodNamedTirionProcesses {
    param(
        [string] $Unchanged = 'nothing was removed',
        [string] $Step = 'run this command again'
    )
    if (@(Get-Process -Name tirion -ErrorAction SilentlyContinue).Count -eq 0) { return @() }
    return @(Get-TirionDogfoodWindowsProcesses -Filter "Name = 'tirion.exe'" -Unchanged $Unchanged -Step $Step)
}

# The installation's telemetry senders that run now (Test-TirionDogfoodTelemetrySender).
# PowerShell on another system has no Win32_Process, and no Windows process
# runs there.
function Get-TirionDogfoodTelemetrySenders {
    param([Parameter(Mandatory = $true)][string] $Destination)
    if (-not (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue)) { return @() }
    return @(Get-TirionDogfoodNamedTirionProcesses |
        Where-Object { Test-TirionDogfoodTelemetrySender -Process $_ -Destination $Destination })
}

# The telemetry senders that run now, of any installation and any home
# (Get-TirionDogfoodSenderArguments), by process id.
function Get-TirionDogfoodSenderIds {
    if (-not (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue)) { return @() }
    return @(Get-TirionDogfoodNamedTirionProcesses |
        Where-Object { $null -ne (Get-TirionDogfoodSenderArguments -CommandLine ([string]$_.CommandLine)) } |
        ForEach-Object { [int]$_.ProcessId })
}

# The processes that prepare the Help knowledge of the installation in
# $Destination and run now (Test-TirionDogfoodHelpPreparation).
function Get-TirionDogfoodHelpPreparations {
    param([Parameter(Mandatory = $true)][string] $Destination)
    if (-not (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue)) { return @() }
    return @(Get-TirionDogfoodNamedTirionProcesses |
        Where-Object { Test-TirionDogfoodHelpPreparation -Process $_ -Destination $Destination })
}

# The processes that prepare the Help knowledge of any installation and run
# now (Test-TirionDogfoodHelpPreparationLine), by process id: none touches
# the Tirion data a removal of the data removes.
function Get-TirionDogfoodHelpPreparationIds {
    if (-not (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue)) { return @() }
    return @(Get-TirionDogfoodNamedTirionProcesses |
        Where-Object { Test-TirionDogfoodHelpPreparationLine -CommandLine ([string]$_.CommandLine) } |
        ForEach-Object { [int]$_.ProcessId })
}

# Ends each process that prepares the installation's Help knowledge, right
# before the Help is removed: Windows removes no file a process holds open,
# and one would go on writing in the folder that goes. No person starts or
# sees one, and an end at any point leaves only the folder it prepared in,
# which goes with the rest of the Help, so the uninstall ends it rather than
# name it, and says nothing of it. Each is held open before it is proven the
# installation's, so its id stays its own until it ended, and one still
# running ten seconds after its end was asked for is named, nothing more
# removed.
function Stop-TirionDogfoodHelpPreparations {
    param([Parameter(Mandatory = $true)][string] $Destination)
    foreach ($found in @(Get-TirionDogfoodHelpPreparations -Destination $Destination)) {
        $process = $null
        try {
            $process = Get-Process -Id ([int]$found.ProcessId) -ErrorAction Stop
            $null = $process.Handle
        } catch {
            continue
        }
        $now = @(Get-TirionDogfoodWindowsProcesses -Filter "ProcessId = $([int]$process.Id)" `
            -Unchanged 'Tirion is partly removed, and the rest of it is still in place' `
            -Step 'run this command again to finish removing it') | Select-Object -First 1
        if (-not (Test-TirionDogfoodHelpPreparation -Process $now -Destination $Destination)) { continue }
        try { $process.Kill() } catch [InvalidOperationException] { }
        if (-not $process.WaitForExit(10000)) {
            throw (New-TirionDogfoodFailure -Kind installer -Message (
                "Couldn't end what is preparing Tirion help files: tirion (pid $($process.Id))" +
                $TirionDogfoodJoin + 'Tirion is partly removed, and the rest of it is still in place' +
                $TirionDogfoodJoin + 'end it yourself, then run this command again to finish removing it'))
        }
    }
}

# Ends the installation's telemetry senders once nothing else can stop the
# uninstall, and waits for each to end, saying which. A sender ends by
# itself only once it sent all it holds, which it never does while its
# server answers nothing, and a running tirion.exe cannot be removed. Each is
# held open before it is proven the installation's, so its id stays its own
# until it ended. What a sender did not send stays in the Tirion data it sends
# from. The person's Ctrl+C ends the wait and the run: before the removals,
# with nothing removed; with -HomePath, among them, where the uninstall's own
# stop says what is left.
function Stop-TirionDogfoodTelemetrySenders {
    param(
        [AllowNull()][AllowEmptyString()][string] $Destination,
        # The home whose senders end, of any installation, in place of the
        # installation's.
        [AllowNull()][AllowEmptyString()][string] $HomePath
    )
    if (-not (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue)) { return }
    $proven = if ($HomePath) {
        { param($Process) Test-TirionDogfoodHomeSender -Process $Process -HomePath $HomePath }
    } else {
        { param($Process) Test-TirionDogfoodTelemetrySender -Process $Process -Destination $Destination }
    }
    # The home's senders end among the removals, once the command line went.
    $left = @{}
    if ($HomePath) {
        $left = @{ Unchanged = 'Tirion is partly removed, and the rest of it is still in place'; Step = 'run this command again to finish removing it' }
    }
    foreach ($found in @(Get-TirionDogfoodNamedTirionProcesses @left | Where-Object { & $proven $_ })) {
        $process = $null
        try {
            $process = Get-Process -Id ([int]$found.ProcessId) -ErrorAction Stop
            $null = $process.Handle
        } catch {
            continue
        }
        $now = @(Get-TirionDogfoodWindowsProcesses -Filter "ProcessId = $([int]$process.Id)" @left) | Select-Object -First 1
        if (-not (& $proven $now)) { continue }
        Write-TirionDogfoodStatus "Ending Tirion's telemetry sender (pid $($process.Id))"
        $ended = $false
        try {
            try { $process.Kill() } catch [InvalidOperationException] { }
            while (-not $process.WaitForExit(250)) { }
            $ended = $true
        } finally {
            # Before the removals nothing was removed; among them, the
            # uninstall's own stop says what is left (Uninstall-TirionDogfood).
            if (-not $ended -and -not $HomePath) {
                [Console]::Error.WriteLine((Format-TirionDogfoodConsoleText ("$($script:TirionDogfoodLabel): Stopped" + $TirionDogfoodJoin + 'nothing was removed')))
            }
        }
    }
}

# Hold every generation's executables before deleting the first one, as the
# Windows updater does in pin_existing_collection_images. Write access detects
# a running image. Delete access excludes handles that deny deletion, and
# sharing only deletion keeps a new process from starting the image. Mark the
# files through those same handles. Release all handles before waiting
# so a process can finish using its build. The update lock keeps the set of
# generations stable. A partly removed build can have just some images left.
function Remove-TirionDogfoodRuntimeImages {
    param([string] $Releases, [int] $WaitSeconds = 10)
    $images = @(foreach ($generation in Get-TirionDogfoodDirectoryEntries $Releases) {
        if ($generation.PSIsContainer -and ($generation.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) {
            Get-TirionDogfoodDirectoryEntries $generation.FullName | Where-Object {
                -not $_.PSIsContainer -and $_.Name -like '*.exe' -and
                    ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0
            }
        }
    })
    if ($images.Count -eq 0) { return }
    if (-not ('TirionDogfoodRuntimeRemoval' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public sealed class TirionDogfoodRuntimeRemoval : IDisposable {
    private const uint GenericWrite = 0x40000000, Delete = 0x10000, OpenReparsePoint = 0x00200000;
    private const int FileRenameInfo = 3, FileDispositionInfo = 4, FileDispositionInfoEx = 21;
    private const uint DeleteOnCloseOfThisHandle = 1 | 2; // DELETE | POSIX_SEMANTICS
    private sealed class Image {
        public string Path, NativePath, MovedTo;
        public SafeFileHandle Handle;
    }
    private readonly List<Image> files = new List<Image>();
    public string CurrentPath { get; private set; }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(string path, uint access, FileShare share,
        IntPtr security, FileMode disposition, uint flags, IntPtr template);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetFileInformationByHandle(SafeFileHandle file, int kind, ref byte info, uint size);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetFileInformationByHandle(SafeFileHandle file, int kind, ref uint info, uint size);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetFileInformationByHandle(SafeFileHandle file, int kind, [In] byte[] info, uint size);

    public void Hold(string path, string nativePath, FileAttributes attributes) {
        CurrentPath = path;
        if ((attributes & FileAttributes.ReadOnly) != 0)
            File.SetAttributes(nativePath, attributes & ~FileAttributes.ReadOnly);
        var handle = CreateFileW(nativePath, GenericWrite | Delete, FileShare.Delete,
            IntPtr.Zero, FileMode.Open, OpenReparsePoint, IntPtr.Zero);
        if (handle.IsInvalid) {
            int error = Marshal.GetHRForLastWin32Error();
            handle.Dispose();
            Marshal.ThrowExceptionForHR(error, new IntPtr(-1));
        }
        files.Add(new Image { Path = path, NativePath = nativePath, Handle = handle });
    }

    private static void SetDeletePending(SafeFileHandle file, bool remove, bool posix) {
        bool ok;
        if (posix) {
            uint flags = remove ? DeleteOnCloseOfThisHandle : 0;
            ok = SetFileInformationByHandle(file, FileDispositionInfoEx, ref flags, sizeof(uint));
        } else {
            byte pending = (byte)(remove ? 1 : 0);
            ok = SetFileInformationByHandle(file, FileDispositionInfo, ref pending, sizeof(byte));
        }
        if (!ok)
            Marshal.ThrowExceptionForHR(Marshal.GetHRForLastWin32Error(), new IntPtr(-1));
    }

    // FILE_RENAME_INFO has a zero ReplaceIfExists flag padded to a pointer,
    // a null root-directory handle, a byte count and an absolute UTF-16 name.
    // A handle rename stays on the same volume and never replaces another file.
    private static int Rename(SafeFileHandle file, string path) {
        char[] name = path.ToCharArray();
        int lengthOffset = 2 * IntPtr.Size, nameOffset = lengthOffset + sizeof(uint);
        int bytes = name.Length * sizeof(char);
        byte[] info = new byte[nameOffset + bytes + sizeof(char)];
        Buffer.BlockCopy(BitConverter.GetBytes(bytes), 0, info, lengthOffset, sizeof(uint));
        Buffer.BlockCopy(name, 0, info, nameOffset, bytes);
        return SetFileInformationByHandle(file, FileRenameInfo, info, (uint)info.Length)
            ? 0 : Marshal.GetHRForLastWin32Error();
    }

    // A classic disposition keeps the name until the last compatible handle
    // closes. Give Windows a temporary name outside the installation to delete.
    private static void MoveToTemporaryName(Image file, string besideInstall) {
        string name = ".tirion-uninstall-" + Guid.NewGuid().ToString("N") + ".tmp";
        string target = Path.Combine(besideInstall, name);
        int error = Rename(file.Handle, target);
        if (error != 0) {
            string temp = Path.GetFullPath(Path.GetTempPath());
            string install = Path.GetDirectoryName(Path.GetDirectoryName(Path.GetDirectoryName(file.Path)));
            if (!temp.StartsWith(install.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase)) {
                target = Path.Combine(temp, name);
                error = Rename(file.Handle, target);
            }
            Marshal.ThrowExceptionForHR(error, new IntPtr(-1));
        }
        file.MovedTo = target;
    }

    public void MarkForDeletion(string besideInstall) {
        try { MarkAll(true, besideInstall); }
        catch (Exception error) {
            int code = error.HResult & 0xffff;
            // Filesystems and older Windows versions that do not support the
            // extended disposition report INVALID_FUNCTION, NOT_SUPPORTED or
            // INVALID_PARAMETER. Other refusals go to the installer's wait.
            if (code != 1 && code != 50 && code != 87) throw;
            MarkForLegacyDeletion(besideInstall);
        }
    }

    public void MarkForLegacyDeletion(string besideInstall) { MarkAll(false, besideInstall); }

    private void MarkAll(bool posix, string besideInstall) {
        int marked = 0;
        try {
            for (; marked < files.Count; ++marked) {
                var file = files[marked];
                CurrentPath = file.Path;
                if (!posix) MoveToTemporaryName(file, besideInstall);
                SetDeletePending(file.Handle, true, posix);
            }
        } catch (Exception failure) {
            // Deletion takes effect on close. Cancel every earlier mark while
            // its original handle is still open so each build can still run.
            var undoFailures = new List<string>();
            for (int i = marked; i >= 0; --i) {
                var file = files[i];
                try {
                    if (i < marked) SetDeletePending(file.Handle, false, posix);
                    if (file.MovedTo != null) {
                        Marshal.ThrowExceptionForHR(Rename(file.Handle, file.NativePath), new IntPtr(-1));
                        file.MovedTo = null;
                    }
                } catch (Exception undo) {
                    undoFailures.Add(file.Path + (file.MovedTo == null ? "" : " from " + file.MovedTo) + ": " + undo.Message);
                }
            }
            if (undoFailures.Count != 0)
                throw new InvalidOperationException("Windows refused to remove " + CurrentPath + ": " +
                    failure.Message + ". It also could not cancel removal of " + string.Join("; ", undoFailures));
            throw;
        }
    }

    public void Dispose() {
        foreach (var file in files) file.Handle.Dispose();
        files.Clear();
    }
}
'@
    }
    $wait = $null
    $waitingFor = ''
    $besideInstall = ConvertTo-TirionDogfoodNativePath ([IO.Path]::Combine($Releases, '..', '..'))
    while ($true) {
        $removal = [TirionDogfoodRuntimeRemoval]::new()
        try {
            foreach ($image in $images) {
                try {
                    $removal.Hold($image.FullName, (ConvertTo-TirionDogfoodNativePath $image.FullName), $image.Attributes)
                } catch [IO.FileNotFoundException] { continue }
                catch [IO.DirectoryNotFoundException] { continue }
            }
            $removal.MarkForDeletion($besideInstall)
            return
        } catch {
            $cause = $_.Exception.GetBaseException()
            if (-not (Test-TirionDogfoodFileHeld $cause)) { throw }
            $blocked = $removal.CurrentPath
        } finally {
            $removal.Dispose()
        }
        if ($null -eq $wait) { $wait = [Diagnostics.Stopwatch]::StartNew() }
        $expired = $wait.Elapsed.TotalSeconds -ge $WaitSeconds
        if ($blocked -cne $waitingFor -or $expired) {
            $holders = (Get-TirionDogfoodFileHolders -Path $blocked).Holders
            $who = Get-TirionDogfoodFileHoldersText -Holders @($holders)
            if ($expired) {
                $next = if (@($holders).Count) { "close $who, then run this command again" } else {
                    'check which program has the file open and whether you can change it, then run this command again'
                }
                throw (New-TirionDogfoodFailure -Kind installer -Detail $cause.Message -Message (
                    "Windows still won't let Tirion remove $blocked" + $TirionDogfoodJoin +
                    "Tirion CLI is still installed" + $TirionDogfoodJoin + $next))
            }
            Write-TirionDogfoodStatus "Waiting for $who to release $blocked so Tirion can remove the versions of Tirion CLI it keeps"
            $waitingFor = $blocked
        }
        Wait-TirionDogfoodUpdateProcessInterval
    }
}

function Remove-TirionDogfoodRuntimeState {
    param([Parameter(Mandatory = $true)][string] $Destination)
    # After `tirion update install` the running build lives in a generation
    # folder the bootstrap selects through a pointer, guarded by the updater's
    # lock. This runs after the ownership check, so the state belongs to the
    # tirion.exe being removed, or is orphaned by an earlier uninstall. Left
    # behind, it kept Tirion on disk and made the next install refuse the
    # directory as a foreign one.
    $releases = Join-Path $Destination $TirionDogfoodRuntimeReleases
    if (Test-Path -LiteralPath $releases) {
        $item = Get-Item -LiteralPath $releases -Force
        if (-not $item.PSIsContainer -or
            ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw ("Can't remove the versions of Tirion CLI that Tirion keeps while $releases isn't a plain folder" + $TirionDogfoodJoin +
                "Tirion CLI and its terminal setup are kept" + $TirionDogfoodJoin + "remove $releases yourself, then run this command again")
        }
        # A link inside it goes, never what it leads to.
        try {
            if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
                Remove-TirionDogfoodRuntimeImages -Releases $releases
            }
            Remove-TirionDogfoodTree -Path $releases
        } catch {
            if ($_.Exception.Data.Contains('TirionDogfoodFailureKind')) { throw }
            throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
                "Couldn't remove all the versions of Tirion CLI that Tirion keeps at $releases" + $TirionDogfoodJoin +
                "Tirion CLI and its terminal setup are kept" + $TirionDogfoodJoin +
                'remove what is left of that folder yourself, then run this command again'))
        }
        Write-TirionDogfoodStatus "Removed the versions of Tirion CLI that Tirion kept in $Destination"
    }
    foreach ($name in @($TirionDogfoodRuntimePointer, $TirionDogfoodRuntimeLock)) {
        $path = Join-Path $Destination $name
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            Remove-Item -LiteralPath $path -Force
        }
    }
    foreach ($launcher in @(Get-ChildItem -LiteralPath $Destination -File -Force `
            -ErrorAction SilentlyContinue | Where-Object {
                $_.Name -match $TirionDogfoodReplacedLauncherPattern
            })) {
        Remove-Item -LiteralPath $launcher.FullName -Force
    }
}

# The installation's update folder goes with it: its stages, the record of
# its updates and the build an update kept. A link inside it goes, never what
# it leads to. It goes before tirion.exe and the terminal setup. A file in
# use, which Windows does not remove, is waited for with no clock, then the
# removal is tried again: one a process runs, until that process ended, and
# one another program holds open without letting it be removed, until it
# can be removed. The installer's heartbeat says what it waits for; the
# person's Ctrl+C ends the wait, and the uninstall's own stop says what is
# left. Any other failure stops the run at once.
function Remove-TirionDogfoodUpdateFolder {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $folder = Join-Path $Destination $TirionDogfoodUpdateFolderName
    $item = Get-TirionDogfoodFileSystemItem $folder
    if ($null -eq $item) { return }
    if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw ("Can't remove Tirion's update files while $folder isn't a plain folder" + $TirionDogfoodJoin +
            "Tirion's terminal setup is kept" + $TirionDogfoodJoin + "remove $folder yourself, then run this command again")
    }
    $heartbeat = $null
    $waitingFor = ''
    # How the removal ended: done, or failed; neither once the person stopped
    # its wait.
    $ended = $false
    try {
        while ($true) {
            $failure = $null
            try { Remove-TirionDogfoodTree -Path $folder } catch { $failure = $_.Exception }
            if ($null -eq $failure) {
                $ended = $true
                return
            }
            $held = [string]$failure.Data['TirionDogfoodRemovedPath']
            $runners = @()
            if ($held) {
                $runners = @(Get-TirionDogfoodUpdateProcesses -Destination $Destination |
                    Where-Object { [string]::Equals([string]$_.Path, $held, [StringComparison]::OrdinalIgnoreCase) })
            }
            if ($runners.Count -eq 0 -and -not (Test-TirionDogfoodLockHeld -Exception $failure)) {
                $ended = $true
                throw (New-TirionDogfoodFailure -Kind installer -Detail $failure.Message -Message (
                    "Couldn't remove all of Tirion's update files at $folder" + $TirionDogfoodJoin + "Tirion's terminal setup is kept" +
                    $TirionDogfoodJoin + 'remove what is left of that folder yourself, then run this command again'))
            }
            $what = if ($runners.Count -gt 0) {
                "the update's " + (@($runners | ForEach-Object { "$($_.ProcessName) (pid $($_.Id))" }) -join ', ') + ' to end'
            } elseif ($held) {
                "another program to close $held"
            } else {
                "another program to close a file in $folder"
            }
            if ($what -cne $waitingFor) {
                Stop-TirionDogfoodHeartbeat $heartbeat
                $heartbeat = Start-TirionDogfoodHeartbeat -Activity "waiting for $what"
                $waitingFor = $what
            }
            $followed = @($runners | ForEach-Object {
                    [pscustomobject]@{ Id = [int]$_.Id; Born = (Get-TirionDogfoodProcessBorn $_); Path = [string]$_.Path }
                })
            do {
                Wait-TirionDogfoodUpdateProcessInterval
                Update-TirionDogfoodHeartbeat $heartbeat
            } while (@($followed | Where-Object { -not (Test-TirionDogfoodUpdateProcessEnded -Id $_.Id -Born $_.Born -Path $_.Path) }).Count -gt 0)
        }
    } finally {
        if ($ended) { Stop-TirionDogfoodHeartbeat $heartbeat }
    }
}

# The executables and bundle.json of a generation a repair backup saved:
# exactly what its verified manifest lists.
function Get-TirionDogfoodBackupGenerationFiles {
    param([string] $Directory, [string] $Generation)
    $bundle = Get-TirionDogfoodRuntimeGeneration -Directory $Directory -Generation $Generation
    $expected = @($bundle.Executables | ForEach-Object { [IO.Path]::GetFileName($_) }) + 'bundle.json'
    $entries = @(Get-TirionDogfoodDirectoryEntries $Directory)
    if ($entries.Count -ne $expected.Count -or @($entries | Where-Object { $expected -cnotcontains $_.Name }).Count -gt 0) {
        throw "The repair backup generation contains unknown entries: $Directory"
    }
    @($bundle.Executables) + (Join-Path $Directory 'bundle.json')
}

# What a repair backup holds, each file with its digest: the copy of the
# launcher, its runtime pointer and generations that the update's repair
# (`install.ps1 -Repair`) saves beside the launcher before it replaces them.
function Get-TirionDogfoodRepairBackupInventory {
    param([string] $Path)
    if ([IO.Path]::GetFileName($Path) -cnotmatch '\A\.tirion\.exe\.repair-backup-[a-f0-9]{32}\z') {
        throw 'The repair backup name is not recognized.'
    }
    Assert-TirionDogfoodRuntimeDirectory -Path $Path
    $files = [Collections.Generic.List[string]]::new()
    $directories = [Collections.Generic.List[string]]::new()
    $directories.Add($Path)
    foreach ($entry in @(Get-TirionDogfoodDirectoryEntries $Path)) {
        if ($entry.Name -ceq $TirionDogfoodRuntimeReleases) {
            Assert-TirionDogfoodRuntimeDirectory -Path $entry.FullName
            $directories.Add($entry.FullName)
            foreach ($generation in @(Get-TirionDogfoodDirectoryEntries $entry.FullName)) {
                foreach ($file in @(Get-TirionDogfoodBackupGenerationFiles -Directory $generation.FullName -Generation $generation.Name)) {
                    $files.Add($file)
                }
                $directories.Add($generation.FullName)
            }
            continue
        }
        if ((@($TirionDogfoodExecutables) + $TirionDogfoodRuntimePointer) -cnotcontains $entry.Name -or
            -not (Test-TirionDogfoodRegularFile $entry.FullName)) {
            throw "The repair backup contains an unknown or unsafe entry: $($entry.FullName)"
        }
        if ($entry.Name -ceq $TirionDogfoodRuntimePointer -and $entry.Length -gt 16384) {
            throw "The saved runtime pointer exceeds its size limit: $($entry.FullName)"
        }
        $files.Add($entry.FullName)
    }
    if ($files -cnotcontains (Join-Path $Path 'tirion.exe')) { throw "The repair backup has no saved launcher: $Path" }
    [pscustomobject]@{
        Directories = @($directories)
        Files = @($files | ForEach-Object {
            [pscustomobject]@{ Path = $_; Hash = Get-TirionDogfoodFileSha256 $_ }
        })
    }
}

# Removes each repair backup beside the launcher that holds only what a
# repair saves, checked twice before anything of it goes: what it holds is
# what shows it is Tirion's. A folder reached through a link is not looked in.
function Remove-TirionDogfoodRepairBackups {
    param([string] $Destination)
    $folder = Get-TirionDogfoodFileSystemItem $Destination
    if ($null -eq $folder -or -not $folder.PSIsContainer -or
        ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        return
    }
    foreach ($backup in @(Get-TirionDogfoodDirectoryEntries $Destination | Where-Object {
        $_.Name -clike '.tirion.exe.repair-backup-*'
    })) {
        try {
            $inventory = Get-TirionDogfoodRepairBackupInventory -Path $backup.FullName
            # Validate the complete snapshot before unlinking individual files.
            # Unknown additions remain because directories are removed empty.
            $current = Get-TirionDogfoodRepairBackupInventory -Path $backup.FullName
            if (($inventory.Files | ConvertTo-Json -Compress) -cne ($current.Files | ConvertTo-Json -Compress)) {
                throw 'The repair backup changed during verification.'
            }
            foreach ($file in $inventory.Files) {
                foreach ($directory in $inventory.Directories) { Assert-TirionDogfoodRuntimeDirectory $directory }
                if (-not (Test-TirionDogfoodRegularFile $file.Path)) { throw "The saved file changed: $($file.Path)" }
                $native = ConvertTo-TirionDogfoodNativePath $file.Path
                $attributes = [IO.File]::GetAttributes($native)
                if (($attributes -band [IO.FileAttributes]::ReadOnly) -ne 0) {
                    [IO.File]::SetAttributes($native, ($attributes -band (-bnot [IO.FileAttributes]::ReadOnly)))
                }
                [IO.File]::Delete($native)
            }
            foreach ($directory in @($inventory.Directories | Sort-Object Length -Descending)) {
                [IO.Directory]::Delete((ConvertTo-TirionDogfoodNativePath $directory), $false)
            }
            Write-TirionDogfoodStatus "Removed verified repair backup $($backup.FullName)"
        } catch {
            # A backup that fails its check keeps all of it, and one that fails
            # as it goes keeps what was not removed yet.
            Write-TirionDogfoodWarning -Detail $_.Exception.Message -Text (
                "Couldn't remove all of the repair backup at $($backup.FullName)" + $TirionDogfoodJoin +
                'remove what is left of it yourself if you no longer need it')
        }
    }
}

# Removes the executables the ownership record names, which
# Assert-TirionDogfoodInstallRecord checked still have the digests it records,
# then the record. Nothing else of the folder goes here: a file no record
# names, a LICENSE among them, may be another program's.
function Remove-TirionDogfoodExecutables {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $removed = 0
    foreach ($name in $TirionDogfoodExecutables) {
        $path = Join-Path $Destination $name
        if (-not (Test-Path -LiteralPath $path)) { continue }
        if (Test-Path -LiteralPath $path -PathType Container) {
            throw ("Can't remove Tirion's program at $path while it's a folder" + $TirionDogfoodJoin + "Tirion's terminal setup is kept" +
                $TirionDogfoodJoin + 'move that folder elsewhere, then run this command again')
        }
        try {
            Remove-Item -LiteralPath $path -Force
        } catch {
            throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
                "Couldn't remove Tirion's program at $path" + $TirionDogfoodJoin + "it and Tirion's terminal setup are still there" +
                $TirionDogfoodJoin + 'remove it yourself, then run this command again'))
        }
        $removed++
    }
    $programs = 'Tirion program'
    if ($removed -eq 0) {
        Write-TirionDogfoodStatus "No ${programs}s were present in $Destination"
    } elseif ($removed -eq 1) {
        Write-TirionDogfoodStatus "Removed 1 $programs from $Destination"
    } else {
        Write-TirionDogfoodStatus "Removed $removed ${programs}s from $Destination"
    }
    $record = Get-TirionDogfoodInstallRecordPath -Destination $Destination
    if (Test-Path -LiteralPath $record -PathType Leaf) {
        try {
            Remove-Item -LiteralPath $record -Force
        } catch {
            throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
                "Couldn't remove $record, this installer's record of what it installed" + $TirionDogfoodJoin +
                "Tirion CLI is removed, and its terminal setup is kept" + $TirionDogfoodJoin +
                'remove the record yourself, then run this command again'))
        }
    }
}

# Removes the installation's folder $Destination once nothing is left in it,
# the last step of an uninstall, after its update lock went: a folder that
# holds anything else stays, with it.
function Remove-TirionDogfoodInstallFolder {
    param([Parameter(Mandatory = $true)][string] $Destination)
    if (-not (Test-Path -LiteralPath $Destination -PathType Container) -or
        (Get-ChildItem -LiteralPath $Destination -Force | Select-Object -First 1)) {
        return
    }
    [IO.Directory]::Delete((ConvertTo-TirionDogfoodNativePath $Destination), $false)
}

# The folder of Tirion's internal files goes after the command line, once the
# Help is out of it, and so does one a first install cut short left empty,
# which keeps any first install from that folder while it is there. What
# else is there, or a link in its place, isn't Tirion's: it stays, named.
# Removes the identity the automations' notices show under, once no Tirion
# is left to post one, and only that key: Windows' own settings for it stay.
function Remove-TirionDogfoodNoticeIdentity {
    if (-not (Test-Path -LiteralPath $TirionDogfoodNoticeIdentityKey)) { return }
    # The key and what it holds go through the registry's own call, which
    # follows no link out of the key.
    $subKey = $TirionDogfoodNoticeIdentityKey -replace '^HKCU:\\', ''
    try {
        [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($subKey, $false)
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't remove the name Windows shows the automations' notices under, at $TirionDogfoodNoticeIdentityKey" +
            $TirionDogfoodJoin + "Tirion's command line is removed" + $TirionDogfoodJoin +
            'remove that key with the Registry Editor, then run this command again'))
    }
    Write-TirionDogfoodStatus "Removed the name Windows showed the automations' notices under"
}

function Remove-TirionDogfoodInternalFolder {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $internalRoot = Join-Path $Destination '.tirion-internal'
    $item = Get-TirionDogfoodFileSystemItem $internalRoot
    if ($null -eq $item) { return }
    if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
        (Get-ChildItem -LiteralPath $internalRoot -Force | Select-Object -First 1)) {
        Write-TirionDogfoodWarning ("Kept ${internalRoot}: what is there isn't Tirion's, so it may be yours" + $TirionDogfoodJoin +
            "move it out of $Destination before you install Tirion there again")
        return
    }
    try {
        [IO.Directory]::Delete((ConvertTo-TirionDogfoodNativePath $internalRoot), $false)
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't remove Tirion's$('') folder at $internalRoot" + $TirionDogfoodJoin +
            "Tirion CLI is removed, and its terminal setup is kept" + $TirionDogfoodJoin +
            'remove that folder yourself, then run this command again'))
    }
    Write-TirionDogfoodStatus ("Removed Tirion's empty folder $internalRoot")
}

function Remove-TirionDogfoodHelpPack {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $internalRoot = Join-Path $Destination '.tirion-internal'
    $root = Join-Path $Destination $TirionDogfoodHelpRoot
    if (-not (Test-Path -LiteralPath $root)) { return }
    # It goes after Tirion Desktop and before the command line, and nothing is
    # removed through a link or in place of a folder: a link inside it goes,
    # never what it leads to.
    foreach ($path in @($internalRoot, $root)) {
        $item = Get-Item -LiteralPath $path -Force
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw ("Can't remove Tirion help files while $path isn't a plain folder" + $TirionDogfoodJoin +
                "Tirion CLI is still installed" + $TirionDogfoodJoin + "remove $path yourself, then run this command again")
        }
    }
    try {
        Remove-TirionDogfoodTree -Path $root
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't remove all Tirion help files at $root" + $TirionDogfoodJoin + "Tirion CLI is still installed" +
            $TirionDogfoodJoin + 'remove what is left of that folder yourself, then run this command again'))
    }
    # An empty folder goes whatever its attributes; one that holds anything
    # else stays.
    if ((Test-Path -LiteralPath $internalRoot -PathType Container) -and
        -not (Get-ChildItem -LiteralPath $internalRoot -Force | Select-Object -First 1)) {
        [IO.Directory]::Delete((ConvertTo-TirionDogfoodNativePath $internalRoot), $false)
    }
    Write-TirionDogfoodStatus "Removed Tirion help files from $Destination"
}

# Removes the folder $Path and everything in it, and never what a link in it
# leads to: a junction, a folder link or a file link goes itself, as one at
# $Path does. Windows PowerShell 5.1's Remove-Item -Recurse goes into a
# junction or a folder link it meets and removes what is there, so no tree
# goes through it; this walk looks at each entry before it goes into it. A
# reparse point that holds files of its own, as a cloud folder does, is a
# folder and no link (Windows answers that it is not empty): its files go
# with the tree. Read-only files and folders go too, and an entry gone
# meanwhile is gone. The first entry that cannot go stops the removal, with
# what is left of the tree in place. With -IfItCan, what cannot go stays and
# nothing is said, for a folder of this run's own whose leftovers harm
# nothing.
function Remove-TirionDogfoodTree {
    param([Parameter(Mandatory = $true)][string] $Path, [switch] $IfItCan)
    $entry = $null
    try {
        $pending = [Collections.Generic.Stack[object]]::new()
        $pending.Push([pscustomobject]@{ Path = $Path; Entered = $false })
        while ($pending.Count -gt 0) {
            $entry = $pending.Peek()
            $native = ConvertTo-TirionDogfoodNativePath $entry.Path
            if ($entry.Entered) {
                # Each entry it held is gone: the folder goes.
                [void]$pending.Pop()
                try { $attributes = [IO.File]::GetAttributes($native) }
                catch [IO.FileNotFoundException] { continue }
                catch [IO.DirectoryNotFoundException] { continue }
                if (($attributes -band [IO.FileAttributes]::ReadOnly) -ne 0) {
                    [IO.File]::SetAttributes($native, ($attributes -band (-bnot [IO.FileAttributes]::ReadOnly)))
                }
                [IO.Directory]::Delete($native, $false)
                continue
            }
            $entry.Entered = $true
            $attributes = $null
            try { $attributes = [IO.File]::GetAttributes($native) }
            catch [IO.FileNotFoundException] { $attributes = $null }
            catch [IO.DirectoryNotFoundException] { $attributes = $null }
            if ($null -eq $attributes) {
                [void]$pending.Pop()
                continue
            }
            $link = ($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0
            if (($attributes -band [IO.FileAttributes]::Directory) -eq 0) {
                # DeleteFile removes a file, or a file link itself.
                [void]$pending.Pop()
                if (-not $link -and ($attributes -band [IO.FileAttributes]::ReadOnly) -ne 0) {
                    [IO.File]::SetAttributes($native, ($attributes -band (-bnot [IO.FileAttributes]::ReadOnly)))
                }
                [IO.File]::Delete($native)
                continue
            }
            if ($link) {
                try {
                    # RemoveDirectory removes a junction or a folder link
                    # itself, whatever it leads to.
                    [IO.Directory]::Delete($native, $false)
                    [void]$pending.Pop()
                    continue
                } catch {
                    $cause = $_.Exception
                    while ($cause -is [Management.Automation.MethodInvocationException] -and $null -ne $cause.InnerException) {
                        $cause = $cause.InnerException
                    }
                    # ERROR_DIR_NOT_EMPTY: a folder of its own, gone into below.
                    if (($cause.HResult -band 0xFFFF) -ne 145) { throw }
                }
            }
            foreach ($child in ([IO.DirectoryInfo]::new($native)).GetFileSystemInfos()) {
                $pending.Push([pscustomobject]@{ Path = [IO.Path]::Combine($entry.Path, $child.Name); Entered = $false })
            }
        }
    } catch {
        # The path it could not remove, for a caller that waits for it.
        if ($null -ne $entry) { $_.Exception.Data['TirionDogfoodRemovedPath'] = [string]$entry.Path }
        if (-not $IfItCan) { throw }
    }
}

# Where the uninstall moves TIRION_HOME at $HomePath before it removes it: a
# folder beside it, named for that home, so a removal a kill cut short is
# found again by the next uninstall, which finishes it.
function Get-TirionDogfoodUserDataStage {
    param([Parameter(Mandatory = $true)][string] $HomePath)
    return (Join-Path ([IO.Path]::GetDirectoryName($HomePath)) ('.tirion-dogfood-uninstall-' + [IO.Path]::GetFileName($HomePath)))
}

# The record that the person chose to remove the TIRION_HOME at $HomePath
# and that the uninstall moves it to its stage: the stage's name with
# `.record` after it, beside the stage, where nothing reads it for data,
# neither Tirion nor a copy of the home. Its first line is this installer's
# header and its second names the stage, `removing=<the stage's name>`, as
# the shell installer writes its own. The uninstall writes it, whole, before
# the home moves and removes it once the stage is gone, so whenever a kill
# stops a removal the record names what is left of it. The uninstall
# finishes only a stage its record names, and leaves any other folder of
# that name as it is.
function Get-TirionDogfoodUserDataRecord {
    param([Parameter(Mandatory = $true)][string] $HomePath)
    return ((Get-TirionDogfoodUserDataStage -HomePath $HomePath) + '.record')
}

function Get-TirionDogfoodUserDataRecordLines {
    param([Parameter(Mandatory = $true)][string] $HomePath)
    return @('# Managed by scripts/install-dogfood.ps1.', ('removing=' + [IO.Path]::GetFileName((Get-TirionDogfoodUserDataStage -HomePath $HomePath))))
}

# Whether the record of the removal of the TIRION_HOME at $HomePath is there
# as this installer writes it: a plain file whose first two lines are its
# lines. A missing one, or another file of its name, is not. One there that
# cannot be read is neither: the run stops, saying so with $Safe, and keeps
# the stage it may name.
function Test-TirionDogfoodUserDataRemovalRecorded {
    param([Parameter(Mandatory = $true)][string] $HomePath, [string] $Safe = 'the rest of the uninstall finished')
    $record = Get-TirionDogfoodUserDataRecord -HomePath $HomePath
    if (-not (Test-TirionDogfoodRegularFile -Path $record)) { return $false }
    try {
        $lines = @([IO.File]::ReadAllLines((ConvertTo-TirionDogfoodNativePath $record)))
    } catch [IO.FileNotFoundException] {
        return $false
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't read $record, the record of a removal of Tirion data" + $TirionDogfoodJoin + $Safe +
            $TirionDogfoodJoin + 'run this command again'))
    }
    $expected = Get-TirionDogfoodUserDataRecordLines -HomePath $HomePath
    return ($lines.Count -ge 2 -and $lines[0] -ceq $expected[0] -and $lines[1] -ceq $expected[1])
}

# Whether the stage of the TIRION_HOME at $HomePath holds Tirion data an
# uninstall moved there to remove: a plain folder its record names.
function Test-TirionDogfoodUserDataStageRecorded {
    param([Parameter(Mandatory = $true)][string] $HomePath, [string] $Safe = 'the rest of the uninstall finished')
    $stage = Get-TirionDogfoodFileSystemItem (Get-TirionDogfoodUserDataStage -HomePath $HomePath)
    return ($null -ne $stage -and $stage.PSIsContainer -and
        ($stage.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0 -and
        (Test-TirionDogfoodUserDataRemovalRecorded -HomePath $HomePath -Safe $Safe))
}

# Stops a removal of the TIRION_HOME at $HomePath where the stage's name, or
# its record's, holds what this uninstaller has no record of putting there,
# which may be the person's and stays as it is; $Safe says what is safe.
function Assert-TirionDogfoodUserDataStageRecorded {
    param([Parameter(Mandatory = $true)][string] $HomePath, [Parameter(Mandatory = $true)][string] $Safe)
    $stage = Get-TirionDogfoodUserDataStage -HomePath $HomePath
    $record = Get-TirionDogfoodUserDataRecord -HomePath $HomePath
    if ($null -ne (Get-TirionDogfoodFileSystemItem $stage) -and -not (Test-TirionDogfoodUserDataStageRecorded -HomePath $HomePath -Safe $Safe)) {
        throw (New-TirionDogfoodFailure -Kind installer -Message (
            "Can't remove your Tirion data at $HomePath while $stage is there" + $TirionDogfoodJoin +
            'this uninstaller has no record of moving Tirion data there, so it may be yours' + $TirionDogfoodJoin + $Safe +
            $TirionDogfoodJoin + 'move it elsewhere, then run this command again'))
    }
    if ($null -ne (Get-TirionDogfoodFileSystemItem $record) -and -not (Test-TirionDogfoodUserDataRemovalRecorded -HomePath $HomePath -Safe $Safe)) {
        throw (New-TirionDogfoodFailure -Kind installer -Message (
            "Can't remove your Tirion data at $HomePath while $record is there" + $TirionDogfoodJoin +
            "it isn't a record this uninstaller wrote, so it may be yours" + $TirionDogfoodJoin + $Safe +
            $TirionDogfoodJoin + 'move it elsewhere, then run this command again'))
    }
}

# Writes the record of the removal of the TIRION_HOME at $HomePath before
# the home moves, whole or not at all: its lines go to a file of their own
# beside it, which then takes the record's name.
function Write-TirionDogfoodUserDataRemovalRecord {
    param([Parameter(Mandatory = $true)][string] $HomePath)
    if (Test-TirionDogfoodUserDataRemovalRecorded -HomePath $HomePath) { return }
    $record = Get-TirionDogfoodUserDataRecord -HomePath $HomePath
    $staged = $record + '.' + [guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllText($staged, (((Get-TirionDogfoodUserDataRecordLines -HomePath $HomePath) -join "`n") + "`n"),
            [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $staged -Destination $record -Force
    } finally {
        Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
    }
}

# Removes the record of the removal of the TIRION_HOME at $HomePath once its
# stage is gone, the end of that removal. A record a kill left before the
# home moved goes the same way: nothing of the data is where it points, and
# the home it never moved is this run's to keep or remove.
function Remove-TirionDogfoodUserDataRemovalRecord {
    param([Parameter(Mandatory = $true)][string] $HomePath)
    if ($null -ne (Get-TirionDogfoodFileSystemItem (Get-TirionDogfoodUserDataStage -HomePath $HomePath))) { return }
    if (-not (Test-TirionDogfoodUserDataRemovalRecorded -HomePath $HomePath)) { return }
    $record = Get-TirionDogfoodUserDataRecord -HomePath $HomePath
    try {
        [IO.File]::Delete((ConvertTo-TirionDogfoodNativePath $record))
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't remove $record, the record of a removal of Tirion data" + $TirionDogfoodJoin + 'the rest of the uninstall finished' +
            $TirionDogfoodJoin + 'remove it yourself'))
    }
}

# Finishes the removal of the Tirion data an earlier uninstall moved to the
# stage of the TIRION_HOME at $HomePath and was ended before it finished,
# whatever this uninstall does with the home there now: its record says the
# person chose to remove that data, and what is left of it no Tirion reads
# any more. A folder of the stage's name its record doesn't name is kept as
# it is, and so is the record once the stage is gone.
function Complete-TirionDogfoodUserDataRemoval {
    param([Parameter(Mandatory = $true)][string] $HomePath)
    $stage = Get-TirionDogfoodUserDataStage -HomePath $HomePath
    if (Test-TirionDogfoodUserDataStageRecorded -HomePath $HomePath) {
        try {
            Remove-TirionDogfoodTree -Path $stage
        } catch {
            throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
                "Couldn't finish removing the Tirion data an earlier uninstall moved to $stage" + $TirionDogfoodJoin +
                'the rest of the uninstall finished' + $TirionDogfoodJoin + 'run this command again to finish removing it'))
        }
        Write-TirionDogfoodStatus "Finished removing the Tirion data an earlier uninstall started to remove, at $stage"
    } elseif ($null -ne (Get-TirionDogfoodFileSystemItem $stage)) {
        Write-TirionDogfoodWarning -Kind other ("Kept ${stage}: this uninstaller has no record of moving Tirion data there, so it may be yours" +
            $TirionDogfoodJoin + 'if it holds what is left of Tirion data you removed, remove it yourself')
    }
    Remove-TirionDogfoodUserDataRemovalRecord -HomePath $HomePath
}

# Removes TIRION_HOME, the last change of an uninstall that removes the data.
# Its record goes beside it first (Write-TirionDogfoodUserDataRemovalRecord),
# then it moves to its stage (Get-TirionDogfoodUserDataStage), so a removal
# that stops halfway leaves what is left of it there, where the next
# uninstall finds it and finishes it, and one that stops before the move
# leaves it all where it was.
function Remove-TirionDogfoodUserData {
    param([Parameter(Mandatory = $true)][string] $HomePath)
    $unmoved = "Couldn't remove your Tirion data at $HomePath" + $TirionDogfoodJoin +
        'it is all still there, and the rest of the uninstall finished' + $TirionDogfoodJoin + 'remove it yourself'
    if (Test-Path -LiteralPath $HomePath) {
        Assert-TirionDogfoodUserDataStageRecorded -HomePath $HomePath -Safe 'it is all still there, and the rest of the uninstall finished'
    }
    Complete-TirionDogfoodUserDataRemoval -HomePath $HomePath
    if (Test-Path -LiteralPath $HomePath) {
        $stage = Get-TirionDogfoodUserDataStage -HomePath $HomePath
        try {
            Write-TirionDogfoodUserDataRemovalRecord -HomePath $HomePath
        } catch {
            throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message $unmoved)
        }
        try {
            [IO.Directory]::Move($HomePath, $stage)
        } catch {
            $cause = $_.Exception.Message
            Remove-Item -LiteralPath (Get-TirionDogfoodUserDataRecord -HomePath $HomePath) -Force -ErrorAction SilentlyContinue
            throw (New-TirionDogfoodFailure -Kind installer -Detail $cause -Message $unmoved)
        }
        try {
            # Removing TIRION_HOME removes a link inside it, never what it leads to.
            Remove-TirionDogfoodTree -Path $stage
        } catch {
            throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
                "Couldn't remove all of your Tirion data" + $TirionDogfoodJoin + "what is left of it is in $stage, and the rest of the uninstall finished" +
                $TirionDogfoodJoin + 'run this command again to finish removing it'))
        }
        Write-TirionDogfoodStatus "Removed Tirion user data from $HomePath"
    }
    Remove-TirionDogfoodUserDataRemovalRecord -HomePath $HomePath
}

function Set-TirionDogfoodUserDataChoice {
    param(
        [switch] $RemoveData,
        [switch] $KeepData,
        [bool] $HomeExists,
        [AllowNull()][AllowEmptyString()][string] $HomePath,
        [Parameter(Mandatory = $true)][ref] $ShouldRemoveData
    )
    if ($RemoveData -or $KeepData -or -not $HomeExists) { return }
    if (Test-TirionDogfoodInteractiveInput) {
        Write-TirionDogfoodWarning 'User data includes credentials, settings, Sessions, memory, and telemetry.'
        try {
            $answer = Read-Host "Permanently remove all Tirion user data at ${HomePath}? [y/N]"
        } catch {
            # `powershell -NonInteractive` refuses to prompt even on a console.
            Write-TirionDogfoodStatus "No interactive terminal; keeping Tirion user data at $HomePath"
            return
        }
        $ShouldRemoveData.Value = $answer -in @('y', 'Y', 'yes', 'YES', 'Yes')
    } else {
        Write-TirionDogfoodStatus "No interactive terminal; keeping Tirion user data at $HomePath"
    }
}

# Checks the TIRION_HOME the uninstall removes.
function Initialize-TirionDogfoodUserDataRemoval {
    param(
        [bool] $ShouldRemoveData,
        [switch] $RemoveData,
        [Parameter(Mandatory = $true)][string] $Destination,
        [Parameter(Mandatory = $true)][ref] $HomePath,
        [Parameter(Mandatory = $true)][ref] $HomeExists
    )
    if (-not $ShouldRemoveData -or -not $HomePath.Value) { return }
    if ($RemoveData) {
        Write-TirionDogfoodWarning 'Removing TIRION_HOME permanently deletes credentials, settings, Sessions, memory, and telemetry.'
    }
    $HomePath.Value = Resolve-TirionDogfoodHomeForRemoval -HomePath $HomePath.Value
    $HomeExists.Value = Test-Path -LiteralPath $HomePath.Value
    if ($HomeExists.Value) {
        Assert-TirionDogfoodUserDataStageRecorded -HomePath $HomePath.Value -Safe 'nothing was removed'
    }
}

function Remove-TirionDogfoodSelectedUserData {
    param(
        [bool] $ShouldRemoveData,
        [string] $HomePath
    )
    if (-not $HomePath) { return }
    if (-not $ShouldRemoveData) {
        Complete-TirionDogfoodUserDataRemoval -HomePath $HomePath
        return
    }
    Remove-TirionDogfoodUserData -HomePath $HomePath
}

function Write-TirionDogfoodUninstallSummary {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [bool] $ShouldRemoveData,
        [string] $HomePath,
        [bool] $HomeExists,
        [switch] $SkipEnvironmentUpdate,
        # The folder of the Tirion Desktop the uninstall removed, if any.
        [string] $DesktopRemoved
    )
    $userDataLabel = 'User data'
    Write-Output ''
    Write-TirionDogfoodSuccess "$($script:TirionDogfoodLabel) uninstall completed successfully."
    Write-TirionDogfoodSummaryLine -Label 'Location' -Value $Destination
    if ($DesktopRemoved) {
        Write-TirionDogfoodSummaryLine -Label $TirionDogfoodDesktopLabel -Value "Removed $DesktopRemoved"
    }
    if ($ShouldRemoveData -and $HomePath -and $HomeExists) {
        Write-TirionDogfoodSummaryLine -Label $userDataLabel -Value "Removed $HomePath"
    } elseif ($ShouldRemoveData -and $HomePath) {
        Write-TirionDogfoodSummaryLine -Label $userDataLabel -Value "No data found at $HomePath"
    } elseif ($HomePath) {
        Write-TirionDogfoodSummaryLine -Label $userDataLabel -Value "Kept $HomePath"
    } else {
        Write-TirionDogfoodSummaryLine -Label $userDataLabel -Value 'No durable TIRION_HOME was selected.'
    }
    if (-not $SkipEnvironmentUpdate) {
        Write-TirionDogfoodSummaryLine -Label 'Next' -Value ('open a new terminal to drop the previous PATH')
    }
}

# The names of the tasks of a Tirion wake-up, of any home, in Task
# Scheduler's root folder, where every one is registered, by the name each
# starts with, hidden ones included; none where Task Scheduler does not
# answer.
function Get-TirionDogfoodWakeUpTasks {
    $service = $null
    try {
        $service = New-Object -ComObject Schedule.Service
        $service.Connect()
        # 1 lists the hidden tasks too.
        return @(@($service.GetFolder('\').GetTasks(1)) | ForEach-Object { [string]$_.Name } |
            Where-Object { $_.StartsWith('tirion-wake-up-', [StringComparison]::OrdinalIgnoreCase) })
    } catch {
        return @()
    } finally {
        if ($null -ne $service) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($service) }
    }
}

# Takes the wake-up of the TIRION_HOME at $HomePath out of Task Scheduler,
# the uninstall's first change, through the installation's own tirion.exe in
# $Destination while it is there: `tirion automations unregister`, given that
# home. Nothing is asked, and nothing said, with no home there or no
# tirion.exe in place: a home that is not there has no entry Tirion can name,
# and a command line no longer in place has nothing to ask. It runs with
# telemetry and update checks off, so it leaves nothing running that holds
# tirion.exe, and ends however long it takes, as what it changes must end
# before the executables go. What it answered is said: taken away, or left
# as it runs another Tirion that is still there, and nothing where none was
# registered. A run of the home's automations that holds the wake-up, and an
# update the record leaves open, which holds every launch, stop the
# uninstall, nothing removed. From any other answer it goes on, saying the
# wake-up stays and how to take it out by hand; that it says to a Tirion
# without the command, as every build before it, or one that does not run,
# only where Task Scheduler holds a task of a Tirion wake-up, so no one is
# told of a wake-up they never had.
function Remove-TirionDogfoodWakeUp {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [AllowNull()][AllowEmptyString()][string] $HomePath
    )
    if (-not $HomePath -or -not (Test-Path -LiteralPath $HomePath -PathType Container)) { return }
    $tirion = Join-Path $Destination 'tirion.exe'
    if (-not (Test-Path -LiteralPath $tirion)) { return }
    $lead = "Couldn't take away the entry that runs the automations of the Tirion home at $HomePath while Tirion is closed"
    $byHand = "if tasks in Task Scheduler's root folder whose names start with tirion-wake-up- name $HomePath " +
        '(each Tirion home has its own), delete them in Task Scheduler'
    try {
        $result = Invoke-TirionDogfoodShellCommand -Binary $tirion -Arguments @('automations', 'unregister', '--json') `
            -Activity 'waiting for Tirion to take away the entry that runs your automations while it is closed' `
            -WaitForCompletion -Environment @{ TIRION_HOME = $HomePath }
    } catch {
        # A tirion.exe Windows cannot start.
        if (@(Get-TirionDogfoodWakeUpTasks).Count -gt 0) {
            Write-TirionDogfoodWarning -Text ($lead + $TirionDogfoodJoin + $byHand) -Detail ([string]$_.Exception.Message)
        }
        return
    }
    if ($result.ExitCode -eq 0) {
        $answer = $null
        try { $answer = [string]$result.Stdout | ConvertFrom-Json } catch { $answer = $null }
        if ($null -eq $answer -or $null -eq $answer.PSObject.Properties['data'] -or $null -eq $answer.data) { return }
        $left = $answer.data.PSObject.Properties['left']
        if ($null -ne $left -and $left.Value -is [string] -and $left.Value) {
            Write-TirionDogfoodStatus ("Left in your system's scheduler the entry that runs the automations of the Tirion home " +
                "at $HomePath while Tirion is closed: it starts another Tirion, $($left.Value), which is still there")
        } elseif ($answer.data.PSObject.Properties['taken_away'] -and $answer.data.taken_away -eq $true) {
            Write-TirionDogfoodStatus ("Took out of your system's scheduler the entry that runs the automations of the Tirion " +
                "home at $HomePath while Tirion is closed")
        }
        return
    }
    $document = Get-TirionDogfoodMachineError -Text ([string]$result.Stderr)
    $cause = ''
    if ($null -ne $document -and $document.error.message -is [string]) { $cause = $document.error.message }
    if (-not $cause) {
        $last = @(([string]$result.Stderr) -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -Last 1)
        $cause = if ($last.Count -eq 1) { $last[0].Trim() } else { "it exited with code $($result.ExitCode)" }
    }
    if ($result.ExitCode -eq 1 -and $null -ne $document) {
        if ($document.error.PSObject.Properties['waits'] -and $document.error.waits -eq $true) {
            throw (New-TirionDogfoodFailure -Kind busy -Detail $cause -Message (
                "Can't uninstall Tirion while one of your automations runs" + $TirionDogfoodJoin + 'nothing was removed' +
                $TirionDogfoodJoin + 'run this command again once it ends'))
        }
        # An update the record leaves open holds this launch too, while this
        # run holds the update lock: the installation's own recovery settles
        # it, as where the uninstall reads that update itself.
        if ($document.error.PSObject.Properties['code'] -and $document.error.code -ceq 'update_in_progress') {
            $recover = ConvertTo-TirionDogfoodCommandPath $tirion
            throw (New-TirionDogfoodFailure -Kind installer -Detail $cause -Message (
                $lead + $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin +
                "run `"$recover update recover`", then run this command again"))
        }
        $next = if ($document.error.next -is [string] -and $document.error.next) { $document.error.next } else { $byHand }
        Write-TirionDogfoodWarning -Text ($lead + $TirionDogfoodJoin + $next) -Detail $cause
        return
    }
    # A tirion.exe without the command, as every build before it refuses it,
    # or one that does not run as it should.
    if (@(Get-TirionDogfoodWakeUpTasks).Count -eq 0) { return }
    $reason = ''
    if ($result.ExitCode -eq 2 -and $null -ne $document -and $document.error.kind -ceq 'usage') {
        $reason = ': this Tirion has no command for it'
    }
    Write-TirionDogfoodWarning -Text ($lead + $reason + $TirionDogfoodJoin + $byHand) -Detail $cause
}

function Uninstall-TirionDogfood {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [switch] $SkipEnvironmentUpdate,
        [switch] $RemoveData,
        [switch] $KeepData,
        [switch] $QuitApp,
        # The installation's update lock this run holds, if any.
        [AllowNull()] $UpdateLock
    )
    if ($env:OS -ne 'Windows_NT') { throw "$($script:TirionDogfoodScriptName) supports Windows only" }
    $homePath = Get-TirionDogfoodHomeForUninstall
    $homeExists = $homePath -and (Test-Path -LiteralPath $homePath)
    $shouldRemoveData = [bool]$RemoveData
    $script:TirionDogfoodKeepDataStep = if ($RemoveData) {
        'run this command again with -KeepUserData in place of -RemoveUserData'
    } else {
        'run this command again with -KeepUserData'
    }

    Write-Output ''
    Write-TirionDogfoodHeading "$($script:TirionDogfoodHeadingLabel) uninstaller"
    Write-Output ''
    Write-TirionDogfoodStatus "Install directory: $Destination"

    if (-not (Test-TirionDogfoodFolderHoldsTirion -Destination $Destination)) {
        $setUpLeft = (-not $SkipEnvironmentUpdate) -and (Test-TirionDogfoodUserPathNames -Destination $Destination)
        if ($homePath) { Complete-TirionDogfoodUserDataRemoval -HomePath $homePath }
        if ($setUpLeft) {
            Remove-TirionDogfoodNoticeIdentity
            Remove-TirionDogfoodEnvironment -Destination $Destination
            Exit-TirionDogfoodUpdateLock -Lock $null -Destination $Destination
            Remove-TirionDogfoodInstallFolder -Destination $Destination
        }
        Write-Output ''
        if ($setUpLeft) {
            Write-TirionDogfoodSuccess "Tirion is not installed in $Destination; removed the terminal setup left for that folder."
            $next = 'open a new terminal to drop the previous PATH'
        } else {
            Write-TirionDogfoodSuccess "Tirion is not installed in $Destination; nothing was removed there."
            $next = 'to remove Tirion from another folder, run this command again with -InstallDir set to it'
        }
        if ($homePath -and (Test-Path -LiteralPath $homePath)) {
            Write-TirionDogfoodSummaryLine -Label 'User data' -Value "Kept $homePath"
            if ($RemoveData) {
                $next = 'Tirion may be installed in another folder, so your data was kept' + $TirionDogfoodJoin +
                    "run this command again with -InstallDir set to that folder, or, where Tirion is installed nowhere, delete $homePath yourself"
            }
        }
        Write-TirionDogfoodSummaryLine -Label 'Next' -Value $next
        return
    }

    # Every check that can stop the uninstall runs before the recorded Tirion
    # Desktop is asked to quit, so a refused uninstall leaves it running as
    # it was. The processes an ended update still runs from its folder end
    # by themselves, so they are waited for, not refused.
    Wait-TirionDogfoodUpdateProcesses -Destination $Destination -Unchanged 'nothing was removed'
    Assert-TirionDogfoodNoRunningProcesses -HomePath $homePath -Destination $Destination
    Assert-TirionDogfoodInstallRecord -Destination $Destination
    $desktopRecord = Read-TirionDogfoodDesktopRecord -Destination $Destination
    if ($null -ne $desktopRecord) { Assert-TirionDogfoodDesktopRemoval -Record $desktopRecord }

    Set-TirionDogfoodUserDataChoice -RemoveData:$RemoveData -KeepData:$KeepData `
        -HomeExists $homeExists -HomePath $homePath `
        -ShouldRemoveData ([ref]$shouldRemoveData)
    Initialize-TirionDogfoodUserDataRemoval -ShouldRemoveData $shouldRemoveData `
        -RemoveData:$RemoveData -Destination $Destination `
        -HomePath ([ref]$homePath) -HomeExists ([ref]$homeExists)
    if ($shouldRemoveData -and $homeExists) {
        $recordedApp = if ($null -ne $desktopRecord) { Join-Path $desktopRecord.Path 'tirion-desktop.exe' } else { '' }
        Assert-TirionDogfoodDataNotInUse -Destination $Destination -DesktopExecutable $recordedApp
    }

    if ($null -ne $desktopRecord) {
        Stop-TirionDogfoodDesktopForRemoval -Record $desktopRecord -QuitApp:$QuitApp
    }
    Stop-TirionDogfoodTelemetrySenders -Destination $Destination
    $desktopRemoved = ''
    # The person's Ctrl+C during a removal, which runs no catch, ends the run
    # saying what is left and the step that finishes it, as a failure of a
    # removal says what it left itself; the wait for Tirion Desktop's
    # uninstaller says its own.
    $removed = $false
    $failed = $false
    $script:TirionDogfoodStopSaid = $false
    try {
        # The wake-up goes first, while the tirion.exe that takes it away and
        # the home it is for are both there; a stop while it is taken away
        # may come once part of it went, so it counts as partly removed.
        Remove-TirionDogfoodWakeUp -Destination $Destination -HomePath $homePath
        if ($null -ne $desktopRecord) {
            Remove-TirionDogfoodDesktopApp -Record $desktopRecord -Destination $Destination
            $desktopRemoved = $desktopRecord.Path
        }
        # What prepares the Help ends right before the Help goes, so no start
        # of Tirion meanwhile begins another.
        Stop-TirionDogfoodHelpPreparations -Destination $Destination
        Remove-TirionDogfoodHelpPack -Destination $Destination
        Remove-TirionDogfoodRuntimeState -Destination $Destination
        Remove-TirionDogfoodUpdateFolder -Destination $Destination
        Remove-TirionDogfoodRepairBackups -Destination $Destination
        Remove-TirionDogfoodExecutables -Destination $Destination
        Remove-TirionDogfoodNoticeIdentity
        Remove-TirionDogfoodInternalFolder -Destination $Destination
        Remove-TirionDogfoodEnvironment -Destination $Destination `
            -SkipEnvironmentUpdate:$SkipEnvironmentUpdate
        if ($shouldRemoveData -and $homeExists) { Stop-TirionDogfoodTelemetrySenders -HomePath $homePath }
        Remove-TirionDogfoodSelectedUserData `
            -ShouldRemoveData $shouldRemoveData -HomePath $homePath
        # The update lock is held through every change, terminal settings and
        # user data included, so no update or install runs into one half made;
        # its file is the last of the installation's folder.
        Exit-TirionDogfoodUpdateLock -Lock $UpdateLock -Destination $Destination
        Remove-TirionDogfoodInstallFolder -Destination $Destination
        $removed = $true
    } catch {
        $failed = $true
        throw
    } finally {
        if (-not $removed -and -not $failed -and -not $script:TirionDogfoodStopSaid) {
            [Console]::Error.WriteLine((Format-TirionDogfoodConsoleText ("$($script:TirionDogfoodLabel): Stopped" + $TirionDogfoodJoin +
                'Tirion is partly removed, and the rest of it is still in place' + $TirionDogfoodJoin +
                'run this command again to finish removing it')))
        }
    }
    Write-TirionDogfoodUninstallSummary -Destination $Destination `
        -ShouldRemoveData $shouldRemoveData -HomePath $homePath `
        -HomeExists $homeExists -SkipEnvironmentUpdate:$SkipEnvironmentUpdate `
        -DesktopRemoved $desktopRemoved
}

function Test-TirionDogfoodWholeNumber {
    param($Value)
    return (($Value -is [int] -or $Value -is [long]) -and $Value -ge 0)
}

# GitHub UTC dates are strings in PowerShell 5.1 and may be date objects in 7.
# This is display-only information: missing or invalid dates never gate selection.
function Format-TirionDogfoodTimestamp {
    param($Value)
    $invariant = [Globalization.CultureInfo]::InvariantCulture
    if ($Value -is [string]) {
        if ($Value -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?Z\z') {
            return 'unavailable'
        }
        $parsed = [DateTime]::MinValue
        $style = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
        if (-not [DateTime]::TryParseExact($Value.Substring(0, 19), "yyyy-MM-dd'T'HH:mm:ss", $invariant, $style, [ref]$parsed)) {
            return 'unavailable'
        }
        $Value = $parsed
    }
    if ($Value -is [DateTimeOffset]) { $Value = $Value.UtcDateTime }
    if ($Value -is [DateTime] -and $Value.Kind -ne [DateTimeKind]::Unspecified) {
        return $Value.ToUniversalTime().ToString("yyyy-MM-dd HH:mm:ss 'UTC'", $invariant)
    }
    return 'unavailable'
}

# The version $Version given to -Version, in release mode without the v a
# public release's tag starts with, which a person may copy with it, as the
# POSIX installer takes it: v0.2.0 is 0.2.0.
function ConvertFrom-TirionDogfoodVersionTag {
    param([AllowEmptyString()][string] $Version)
    if ((Test-TirionDogfoodReleaseSource) -and $Version -cmatch '\Av[0-9]') { return $Version.Substring(1) }
    return $Version
}

function Assert-TirionDogfoodVersionOptions {
    param([string] $RequestedVersion, [switch] $Uninstall)
    $RequestedVersion = ConvertFrom-TirionDogfoodVersionTag $RequestedVersion
    if ((Test-TirionDogfoodReleaseSource) -and $RequestedVersion -and
        $RequestedVersion -cnotmatch '\A[0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9]+)?\z') {
        throw ('Can''t read the version given to -Version' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'write it as MAJOR.MINOR.PATCH, such as 0.2.0, or leave out -Version for the newest version')
    }
    if ($Uninstall -and $RequestedVersion) {
        throw ('Can''t use -Version with -Uninstall' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run it again without -Version')
    }
}

function New-TirionDogfoodDownloadFolder {
    param([Parameter(Mandatory = $true)][string[]] $Path)
    try {
        # .NET makes each folder or fails where something is in the way, which
        # New-Item -Force can pass over without a word.
        foreach ($folder in $Path) { [void][IO.Directory]::CreateDirectory((ConvertTo-TirionDogfoodNativePath $folder)) }
    } catch {
        $cause = $_.Exception
        if ($cause -is [Management.Automation.MethodInvocationException] -and $null -ne $cause.InnerException) { $cause = $cause.InnerException }
        throw (New-TirionDogfoodFailure -Kind installer -Detail (([string]$cause.Message -replace '\s+', ' ').Trim().TrimEnd('.')) -Message (
            "Couldn't make a folder for the download" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
            'set TEMP to a folder you can write that has free space, then run this command again'))
    }
}

function Test-TirionDogfoodDowngrade {
    param([string] $PreviousVersion, [string] $ReleaseVersion)
    if ($PreviousVersion -cnotmatch '^tirion ([0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9]+)?)(\+.*)?$') { return $false }
    $installedRelease = $Matches[1]
    $installed = $installedRelease.Split('.')
    $selected = $ReleaseVersion.Split('.')
    for ($part = 0; $part -lt 4; $part++) {
        $left = if ($part -lt $installed.Length) { $installed[$part].TrimStart('0') } else { '' }
        $right = if ($part -lt $selected.Length) { $selected[$part].TrimStart('0') } else { '' }
        $comparison = $left.Length.CompareTo($right.Length)
        if ($comparison -eq 0) { $comparison = [string]::CompareOrdinal($left, $right) }
        if ($comparison -gt 0) { return $true }
        if ($comparison -lt 0) { return $false }
    }
    return $false
}

function Assert-TirionDogfoodNoDowngrade {
    param([string] $PreviousVersion, [string] $ReleaseVersion, [string] $RequestedVersion)
    if (-not (Test-TirionDogfoodDowngrade -PreviousVersion $PreviousVersion -ReleaseVersion $ReleaseVersion)) { return }
    $installedRelease = ($PreviousVersion.Split(' ')[1]).Split('+')[0]
    if ($RequestedVersion -ceq $ReleaseVersion) {
        Write-TirionDogfoodStatus "Downgrading installed $installedRelease to requested $ReleaseVersion"
        return
    }
    throw (New-TirionDogfoodFailure -Kind downgrade -Message ("Can't install Tirion $ReleaseVersion over the newer Tirion $installedRelease" +
        $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
        "to install $ReleaseVersion anyway, run: $TirionDogfoodInstallCommand -Version $ReleaseVersion"))
}

function Find-TirionDogfoodJsonEnd {
    param([string] $Text, [int] $Start)
    $depth = 0
    foreach ($token in [regex]::Matches($Text.Substring($Start), '"(?:\\.|[^"\\])*"|[{}]')) {
        if ($token.Value -eq '{') { $depth++ }
        if ($token.Value -eq '}') {
            $depth--
            if ($depth -eq 0) { return $Start + $token.Index + 1 }
        }
    }
    return -1
}

function Get-TirionDogfoodMachineError {
    param([string] $Text)
    $start = $Text.IndexOf('{')
    while ($start -ge 0) {
        $end = Find-TirionDogfoodJsonEnd -Text $Text -Start $start
        if ($end -gt $start) {
            try {
                $document = $Text.Substring($start, $end - $start) | ConvertFrom-Json
                if ($null -ne $document.error -and
                    $document.PSObject.Properties.Name -ccontains 'schema' -and
                    $document.PSObject.Properties.Name -ccontains 'command') { return $document }
            } catch {
                # Diagnostic text may contain braces before the JSON envelope.
                $document = $null
            }
        }
        $start = $Text.IndexOf('{', $start + 1)
    }
}

# An elapsed time in whole seconds, as a long wait says it: 45 s, 1 min,
# 1 min 5 s.
function Format-TirionDogfoodElapsed {
    param([Parameter(Mandatory = $true)][double] $Seconds)
    $whole = [long][Math]::Floor([Math]::Max([double]0, $Seconds))
    $minutes = [long][Math]::Floor($whole / 60)
    $rest = $whole % 60
    if ($minutes -eq 0) { return "$rest s" }
    if ($rest -eq 0) { return "$minutes min" }
    return "$minutes min $rest s"
}

# When a wait on another program says it is still going. It is quiet for its
# first 10 seconds; a log, which cannot rewrite a line, then hears from it at
# 10 s, 30 s and 1 min, and every minute after. The latest of those times
# $ElapsedSeconds has reached, or 0 before the first.
function Get-TirionDogfoodHeartbeatMark {
    param([Parameter(Mandatory = $true)][double] $ElapsedSeconds)
    if ($ElapsedSeconds -lt 10) { return [long]0 }
    if ($ElapsedSeconds -lt 30) { return [long]10 }
    if ($ElapsedSeconds -lt 60) { return [long]30 }
    return [long](60 * [Math]::Floor($ElapsedSeconds / 60))
}

# What a wait says while it lasts, or once it ended, about $Activity, what it
# waits for as a lower-case phrase such as "installing and verifying".
function Get-TirionDogfoodHeartbeatText {
    param(
        [Parameter(Mandatory = $true)][string] $Activity,
        [Parameter(Mandatory = $true)][double] $ElapsedSeconds,
        [switch] $Ended
    )
    $elapsed = Format-TirionDogfoodElapsed $ElapsedSeconds
    if ($Ended) {
        return "$($script:TirionDogfoodLabel): $($Activity.Substring(0, 1).ToUpperInvariant())$($Activity.Substring(1)) took $elapsed."
    }
    return "$($script:TirionDogfoodLabel): Still $Activity ($elapsed so far)."
}

# A wait that says so once it outlasts its first 10 seconds, then shows the
# time passing: an interactive console wide enough for the line keeps one line
# that counts up, and anything else, a log above all, gets a line at each
# heartbeat mark. Either ends by saying how long the wait took.
function Start-TirionDogfoodHeartbeat {
    param([Parameter(Mandatory = $true)][string] $Activity)
    # A line wider than the window wraps, and only its last row could be
    # rewritten. A host that shows only what goes through it redraws nothing.
    $widest = (Get-TirionDogfoodHeartbeatText -Activity $Activity -ElapsedSeconds 35999).Length
    $console = -not (Test-TirionDogfoodHostShowsLines) -and (Test-TirionDogfoodWideErrorConsole -Columns $widest)
    return @{ Activity = $Activity; Clock = [Diagnostics.Stopwatch]::StartNew(); Console = $console; Said = [long]0; Shown = '' }
}

# Whether the error stream is a console wider than $Columns, where a line can
# be redrawn in place; no where that cannot be told.
function Test-TirionDogfoodWideErrorConsole {
    param([Parameter(Mandatory = $true)][int] $Columns)
    try {
        return -not [Console]::IsErrorRedirected -and [Console]::WindowWidth -gt $Columns
    } catch {
        return $false
    }
}

function Update-TirionDogfoodHeartbeat {
    param([hashtable] $Heartbeat)
    if ($null -eq $Heartbeat) { return }
    $elapsed = $Heartbeat.Clock.Elapsed.TotalSeconds
    $mark = Get-TirionDogfoodHeartbeatMark $elapsed
    if ($mark -eq 0) { return }
    if ($Heartbeat.Console) {
        Write-TirionDogfoodHeartbeatLine $Heartbeat (Get-TirionDogfoodHeartbeatText -Activity $Heartbeat.Activity -ElapsedSeconds $elapsed)
    } elseif ($mark -gt $Heartbeat.Said) {
        $Heartbeat.Said = $mark
        Write-TirionDogfoodErrorLine (Get-TirionDogfoodHeartbeatText -Activity $Heartbeat.Activity -ElapsedSeconds $mark)
    }
}

# Rewrites a console's heartbeat line in place: the one line this installer
# redraws, and only on an interactive console it fits. A console that
# refuses the redraw ends it: the line, and each one after it, is written
# whole (Write-TirionDogfoodErrorLine), and the wait goes on.
function Write-TirionDogfoodHeartbeatLine {
    param([hashtable] $Heartbeat, [string] $Text)
    if ($Text -ceq $Heartbeat.Shown) { return }
    try {
        [Console]::Error.Write("`r" + $Text.PadRight($Heartbeat.Shown.Length))
        $Heartbeat.Shown = $Text
    } catch {
        $Heartbeat.Console = $false
        $Heartbeat.Shown = ''
        $Heartbeat.Said = Get-TirionDogfoodHeartbeatMark $Heartbeat.Clock.Elapsed.TotalSeconds
        Write-TirionDogfoodErrorLine $Text
    }
}

# Ends a heartbeat that said anything by saying how long its wait took.
function Stop-TirionDogfoodHeartbeat {
    param([hashtable] $Heartbeat)
    if ($null -eq $Heartbeat -or (-not $Heartbeat.Shown -and $Heartbeat.Said -eq 0)) { return }
    $text = Get-TirionDogfoodHeartbeatText -Activity $Heartbeat.Activity `
        -ElapsedSeconds $Heartbeat.Clock.Elapsed.TotalSeconds -Ended
    if ($Heartbeat.Console) {
        Write-TirionDogfoodHeartbeatLine $Heartbeat $text
    } else {
        Write-TirionDogfoodErrorLine $text
    }
    # The line drawn in place ends; a console that refuses that gets it whole.
    if ($Heartbeat.Console) {
        try {
            [Console]::Error.WriteLine()
        } catch {
            Write-TirionDogfoodErrorLine $text
        }
    }
    $Heartbeat.Shown = ''
    $Heartbeat.Said = [long]0
}

# Windows PowerShell 5.1 writes what a child shell's scripts send to the host,
# with their warnings, errors and progress, to a redirected stderr as CLIXML,
# whatever its -OutputFormat. CLIXML a child still left becomes its records'
# words, a line each and none for progress, and the text around it stays as it
# was.
function ConvertFrom-TirionDogfoodCliXml {
    param([AllowNull()][AllowEmptyString()][string] $Text)
    if (-not $Text -or $Text.IndexOf('#< CLIXML', [StringComparison]::Ordinal) -lt 0) { return $Text }
    $Text = [regex]::Replace($Text, '#< CLIXML\r?\n?', '')
    $plain = [Text.StringBuilder]::new()
    $lineStart = $true
    $at = 0
    foreach ($block in [regex]::Matches($Text, '(?s)<Objs\b.*?(?:</Objs>|\z)')) {
        if ($block.Index -gt $at) {
            [void]$plain.Append($Text.Substring($at, $block.Index - $at))
            $lineStart = $Text[$block.Index - 1] -match '[\r\n]'
        }
        $at = $block.Index + $block.Length
        $words = @(Get-TirionDogfoodCliXmlWords -Xml $block.Value)
        if ($words.Count -eq 0) { continue }
        if (-not $lineStart) { [void]$plain.Append("`n") }
        [void]$plain.Append($words -join "`n")
        $lineStart = $at -lt $Text.Length -and $Text[$at] -notmatch '[\r\n]'
        if ($lineStart) { [void]$plain.Append("`n") }
    }
    [void]$plain.Append($Text.Substring($at))
    return $plain.ToString()
}

# The words of each record in one CLIXML document: an information record's
# message and a stream's line, and nothing of a progress record.
function Get-TirionDogfoodCliXmlWords {
    param([Parameter(Mandatory = $true)][string] $Xml)
    try {
        $records = @([Management.Automation.PSSerializer]::Deserialize($Xml))
    } catch {
        # A document its shell never finished, as when it was stopped, still
        # names its words.
        foreach ($said in [regex]::Matches($Xml, '<S N="Message">(.*?)</S>|<S S="[^"]*">(.*?)</S>')) {
            $value = if ($said.Groups[1].Success) { $said.Groups[1].Value } else { $said.Groups[2].Value }
            [Xml.XmlConvert]::DecodeName([Net.WebUtility]::HtmlDecode($value)).TrimEnd()
        }
        return
    }
    foreach ($record in $records) {
        if ($null -eq $record) { continue }
        if ($record -is [string]) { $record.TrimEnd(); continue }
        $properties = $record.PSObject.Properties
        if ($null -ne $properties['SourceId'] -and $null -ne $properties['Record']) { continue }
        if ($null -eq $properties['MessageData']) { [string]$record; continue }
        $data = $record.MessageData
        if ($null -ne $data -and $null -ne $data.PSObject.Properties['Message']) { [string]$data.Message } else { [string]$data }
    }
}

# What a child shell runs around a command. Its stdout can carry protocol,
# such as the packaged installer's updater JSON, while Windows PowerShell 5.1
# writes a child's host output, warnings and first-use module progress to a
# redirected stderr as CLIXML, whatever its -OutputFormat. Progress stays off,
# what the command's scripts write to the host and their warnings reach stderr
# as plain lines, PowerShell 7 adds no styles, and stdout keeps only what the
# command outputs. The first error stops the command, and the shell exits 1
# with that error's words as the last line on stderr: without that, a script
# it could not load, or a command it could not find, leaves the shell's exit
# code 0 and the next statement runs as if nothing had happened.
$TirionDogfoodChildShellCommand = @'
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
if ($null -ne $PSStyle) { $PSStyle.OutputRendering = 'PlainText' }
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
try {
    & {
<command>
    } 3>&1 6>&1 | ForEach-Object {
        if ($_ -is [Management.Automation.InformationRecord]) {
            $words = [string]$_.MessageData
            if ($_.MessageData -is [Management.Automation.HostInformationMessage] -and $_.MessageData.NoNewLine) {
                [Console]::Error.Write($words)
            } else {
                [Console]::Error.WriteLine($words)
            }
        } elseif ($_ -is [Management.Automation.WarningRecord]) {
            [Console]::Error.WriteLine('WARNING: ' + $_.Message)
        } else {
            $_
        }
    }
} catch {
    [Console]::Error.WriteLine((([string]$_.Exception.Message) -replace '\s+', ' ').Trim())
    exit 1
}
'@

# The program a child shell of this PowerShell runs. In the console host the
# process is PowerShell's console program, whatever its file is named, as a
# preview's or a portable build's may be, and the child runs that same
# program. Any other host runs the engine in a program that is no shell:
# PowerShell ISE's powershell_ise.exe, which opens a window that runs no
# command and never ends, or a program that runs the engine itself. There the
# child runs its edition's console program from the engine's own folder,
# $PSHOME: powershell.exe for Windows PowerShell, pwsh for PowerShell 7
# (pwsh.exe on Windows). A folder that holds none stops the step, before
# anything starts, saying what was looked for and the way on in the cause a
# caller shows.
function Get-TirionDogfoodChildShell {
    param(
        [string] $HostName = $Host.Name,
        # The program this process runs, read where the host is the console.
        [string] $Program,
        [string] $PowerShellHome = $PSHOME,
        [string] $Edition = $PSVersionTable.PSEdition,
        [bool] $OnWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
    )
    if ($HostName -ceq 'ConsoleHost') {
        if (-not $Program) {
            # A program that cannot be read is looked for as in another host.
            try { $Program = [string](Get-Process -Id $PID -ErrorAction Stop).Path } catch { $Program = '' }
        }
        if ($Program) { return $Program }
    }
    $name = if ($Edition -ceq 'Core') { if ($OnWindows) { 'pwsh.exe' } else { 'pwsh' } } else { 'powershell.exe' }
    $found = if ($PowerShellHome) { Join-Path $PowerShellHome $name } else { '' }
    if (-not $found -or -not (Test-Path -LiteralPath $found -PathType Leaf)) {
        $folder = if ($PowerShellHome) { $PowerShellHome } else { 'no folder' }
        throw (New-TirionDogfoodFailure -Kind installer -Message (
                "Couldn't start a PowerShell of this one's kind" + $TirionDogfoodJoin + 'nothing was started' + $TirionDogfoodJoin +
                'run this command again in powershell.exe or pwsh') -Detail (
                "the folder of this PowerShell, $folder, holds no $name to run PowerShell in" + $TirionDogfoodJoin +
                'run this command again in powershell.exe or pwsh'))
    }
    return $found
}

# Runs the program $Binary with $Arguments, or, with no $Binary, the
# PowerShell $Command in a child shell of this one's kind
# (Get-TirionDogfoodChildShell, $TirionDogfoodChildShellCommand), without a
# window and with its output kept, and returns its exit code with what it
# printed. It waits for the program's end, then for the end of its output,
# however long either takes, as a program slow to start, as one a scanner
# checks, answers as one that started at once, and a program it started can
# hold its output past its end: no clock ends either wait, and -Activity
# names what the wait says it waits for once it lasts. A run stopped
# meanwhile stops the program at once, as a question to a program that
# changes nothing; with
# -WaitForCompletion it waits for the program's end then too, as a command
# that moves files must end before this run removes what it reads. It runs
# with telemetry and update checks off, or with -PreserveUserEnvironment in
# this run's own environment, the person's, for what it records or starts
# that outlives this run.
function Invoke-TirionDogfoodShellCommand {
    param(
        [string] $Binary,
        [string[]] $Arguments,
        [string] $Command,
        [string] $Activity,
        [switch] $WaitForCompletion,
        [switch] $PreserveUserEnvironment,
        [string] $WorkingDirectory,
        # Variables the command gets on top of those, by name; $null removes
        # one.
        [Collections.IDictionary] $Environment
    )
    $start = New-Object Diagnostics.ProcessStartInfo
    if ($WorkingDirectory) { $start.WorkingDirectory = $WorkingDirectory }
    if ($Binary) {
        $start.FileName = $Binary
        if ($start.PSObject.Properties.Name -contains 'ArgumentList') {
            foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
        } else {
            $quoted = foreach ($argument in $Arguments) {
                '"' + [regex]::Replace([regex]::Replace($argument, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1') + '"'
            }
            $start.Arguments = $quoted -join ' '
        }
    } else {
        $plainCommand = $TirionDogfoodChildShellCommand.Replace('<command>', $Command)
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($plainCommand))
        $start.FileName = Get-TirionDogfoodChildShell
        # A command loads a script it runs as text (Complete-TirionDogfoodCurrentInstallation),
        # which no execution policy holds, a Group Policy that allows signed
        # scripts alone included, as -ExecutionPolicy does not override one.
        # The modules PowerShell loads for it are script files too, which a
        # Windows client's default Restricted policy refuses: only this
        # child's own process bypasses it.
        $start.Arguments = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -OutputFormat Text -EncodedCommand $encoded"
    }
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $start.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
    if (-not $PreserveUserEnvironment) {
        $start.EnvironmentVariables['TIRION_DISABLE_TELEMETRY'] = '1'
        $start.EnvironmentVariables['TIRION_DISABLE_UPDATE_CHECK'] = '1'
    }
    if ($null -ne $Environment) {
        foreach ($name in @($Environment.Keys)) {
            if ($null -eq $Environment[$name]) {
                $start.EnvironmentVariables.Remove([string]$name)
            } else {
                $start.EnvironmentVariables[[string]$name] = [string]$Environment[$name]
            }
        }
    }
    $process = New-Object Diagnostics.Process
    $process.StartInfo = $start
    $started = $false
    $result = $null
    $heartbeat = $null
    try {
        [void]$process.Start()
        $started = $true
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if ($Activity) { $heartbeat = Start-TirionDogfoodHeartbeat -Activity $Activity }
        # Each wait goes in half seconds, between which the person's stop
        # reaches this run.
        while (-not $process.WaitForExit(500)) { Update-TirionDogfoodHeartbeat $heartbeat }
        # The output ends once every program that holds it let go of it.
        foreach ($read in @($stdout, $stderr)) {
            while (-not ([IAsyncResult]$read).AsyncWaitHandle.WaitOne(500)) { Update-TirionDogfoodHeartbeat $heartbeat }
        }
        $outputText = if ($stdout.Status -eq [Threading.Tasks.TaskStatus]::RanToCompletion) { $stdout.GetAwaiter().GetResult() } else { '' }
        $errorText = if ($stderr.Status -eq [Threading.Tasks.TaskStatus]::RanToCompletion) { $stderr.GetAwaiter().GetResult() } else { '' }
        if (-not $Binary) {
            # A conversion that fails keeps the text it was given.
            try { $errorText = ConvertFrom-TirionDogfoodCliXml $errorText } catch { }
        }
        $result = [pscustomobject]@{
            ExitCode = $process.ExitCode
            Stdout = $outputText
            Stderr = $errorText
            Output = ($outputText + "`n" + $errorText).Trim()
        }
    } finally {
        try {
            # What this run says of a wait never ends the wait: a line its
            # stream or host refuses, or a command PowerShell refuses once the
            # person stopped the run, leaves it to run.
            try { Stop-TirionDogfoodHeartbeat $heartbeat } catch { $null = $_ }
            # A run stopped while the program runs: one that moves files
            # finishes them before cleanup can touch its inputs, and any
            # other is stopped at once.
            if ($started -and -not $process.HasExited) {
                if ($WaitForCompletion) {
                    try {
                        [Console]::Error.WriteLine("$($script:TirionDogfoodLabel): Waiting for Tirion to finish safely before cleanup.")
                    } catch {
                        $null = $_
                    }
                    $cleanup = $null
                    try {
                        $cleanup = Start-TirionDogfoodHeartbeat -Activity 'waiting for Tirion to finish its file operations'
                    } catch {
                        $null = $_
                    }
                    try {
                        while (-not $process.WaitForExit(500)) {
                            try { Update-TirionDogfoodHeartbeat $cleanup } catch { $null = $_ }
                        }
                    } finally {
                        try { Stop-TirionDogfoodHeartbeat $cleanup } catch { $null = $_ }
                    }
                } else {
                    try {
                        $process.Kill()
                        $process.WaitForExit()
                    } catch {
                        [Console]::Error.WriteLine("$($script:TirionDogfoodLabel): The stopped command could not be ended. $($_.Exception.Message)")
                    }
                }
            }
        } finally {
            $process.Dispose()
        }
    }
    return $result
}

function Test-TirionDogfoodRegularFile {
    param([Parameter(Mandatory = $true)][string] $Path)
    $item = Get-TirionDogfoodFileSystemItem $Path
    return $null -ne $item -and $item.IsRegularFile
}

# The failure of the app part, which the line before it already said.
function New-TirionDogfoodDesktopFailure {
    param([Parameter(Mandatory = $true)][string] $Message)
    $failure = [InvalidOperationException]::new($Message)
    $failure.Data['TirionDogfoodDesktop'] = $true
    return $failure
}

# A failure's message as the raw cause a line about the app gives beside it.
function ConvertTo-TirionDogfoodDesktopReason {
    param([AllowNull()][AllowEmptyString()][string] $Message)
    $reason = ([string]$Message -replace '\s+', ' ').Trim().TrimEnd('.')
    if (-not $reason) { return "the steps of $TirionDogfoodDesktopLabel stopped without saying why" }
    return $reason
}

# A failed GitHub request for the app part: what it could not read and
# GitHub's answer, as a failure of the request's kind, which says how to go
# on.
function New-TirionDogfoodDesktopRequestFailure {
    param(
        [Parameter(Mandatory = $true)][string] $Request,
        [Parameter(Mandatory = $true)][Management.Automation.ErrorRecord] $ErrorRecord
    )
    $failure = Get-TirionDogfoodRequestFailure -Exception $ErrorRecord.Exception
    return (New-TirionDogfoodFailure -Kind (Get-TirionDogfoodFailureKind -Exception $ErrorRecord.Exception) `
        -Message "${Request}: $(ConvertTo-TirionDogfoodDesktopReason $failure.Reason)")
}

function Get-TirionDogfoodDesktopRetry {
    param([string] $Kind)
    switch ($Kind) {
        'rate' { return "run this command again once GitHub's rate limit resets" }
        'network' { return 'check your connection, then run this command again' }
    }
    return $script:TirionDogfoodAgainOrReport
}

# What a failed app part says: Failed, the sentence a run that must install
# the app stops with; Note, the warning of a run nobody asked for the app
# in, which goes on without it; Detail, the raw cause beside either; and
# Kind, what stopped it. A lookup that failed, $Phase 'lookup', is told
# apart from one that found no build, and both from a build, $Version, that
# could not be downloaded and checked.
function Get-TirionDogfoodDesktopFailureWords {
    param(
        [Parameter(Mandatory = $true)][Exception] $Exception,
        [Parameter(Mandatory = $true)][string] $Phase,
        [string] $Version,
        [string] $CliVersion,
        [switch] $App,
        [switch] $Recorded
    )
    $kind = Get-TirionDogfoodFailureKind -Exception $Exception
    $retry = Get-TirionDogfoodDesktopRetry -Kind $kind
    $words = [pscustomobject]@{ Failed = ''; Note = ''; Detail = (ConvertTo-TirionDogfoodDesktopReason $Exception.Message); Kind = $kind }
    $noBuild = $false
    for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
        if ($cause.Data.Contains('TirionDogfoodDesktopNoBuild')) { $noBuild = $true }
    }
    if ($noBuild) {
            $none = if ($CliVersion) { "Tirion $CliVersion comes without it for this computer" } else { 'this version comes without it for this computer' }
        $later = 'run this command again once a newer Tirion version is published'
        $words.Note = "$TirionDogfoodDesktopLabel isn't installed" + $TirionDogfoodJoin + $none + $TirionDogfoodJoin + $later
        $verb = if ($Recorded) { 'update' } else { 'install' }
        if (-not $Recorded -and $App) { $later = 'to install Tirion CLI alone, run it again without -App' }
        $words.Failed = "Couldn't $verb $TirionDogfoodDesktopLabel" + $TirionDogfoodJoin + $none + $TirionDogfoodJoin +
            'nothing changed' + $TirionDogfoodJoin + $later
    } elseif ($Phase -ceq 'lookup') {
        $words.Failed = "Couldn't check for $TirionDogfoodDesktopLabel" + $TirionDogfoodJoin + 'nothing changed' +
            $TirionDogfoodJoin + $retry
        $words.Note = "$TirionDogfoodDesktopLabel isn't installed" + $TirionDogfoodJoin +
            "this installer couldn't check for it" + $TirionDogfoodJoin + $retry
    } else {
        $named = if ($Version) { "$TirionDogfoodDesktopLabel $Version" } else { $TirionDogfoodDesktopLabel }
        $words.Failed = "Couldn't download and check $named" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + $retry
        $words.Note = "$TirionDogfoodDesktopLabel isn't installed" + $TirionDogfoodJoin +
            "this installer couldn't download and check it" + $TirionDogfoodJoin + $retry
    }
    return $words
}

function Get-TirionDogfoodDesktopDefaultFolder {
    if (-not $env:LOCALAPPDATA) { return $null }
    return (Join-Path $env:LOCALAPPDATA 'Programs\Tirion Desktop')
}

# Whether -App can take over the app its Setup registered at $Folder, which
# the ownership record does not list: only in the default folder, where the
# update's Setup installs over it. Setup takes the folder it is given over
# the one it installed in before, so over a copy anywhere else it would put
# a second copy in the default folder.
function Test-TirionDogfoodDesktopTakenOverByApp {
    param([Parameter(Mandatory = $true)][string] $Folder)
    $default = Get-TirionDogfoodDesktopDefaultFolder
    return [bool]($default -and [string]::Equals($Folder.TrimEnd('\', '/'), $default.TrimEnd('\', '/'),
        [StringComparison]::OrdinalIgnoreCase))
}

# What an app its Setup registered at $Folder, which the ownership record
# does not list, says: Note, the warning of a run that keeps it as it is, and
# Failed, the sentence of one that must install the app and stops. Where
# -App takes it over ($TakenOverByApp), -App installs over it, so this
# installer updates it from then on; anywhere else it goes first, as on
# macOS and Linux.
function Get-TirionDogfoodDesktopUnrecordedWords {
    param([Parameter(Mandatory = $true)][string] $Folder, [switch] $TakenOverByApp)
    $over = if ($TakenOverByApp) {
        'to update it with Tirion, run this command again with -App'
    } else {
        'to update it with Tirion, remove it, then run this command again'
    }
    return [pscustomobject]@{
        Note = "$TirionDogfoodDesktopLabel at $Folder isn't updated" + $TirionDogfoodJoin +
            "it wasn't installed by this installer" + $TirionDogfoodJoin + $over
        Failed = "Can't install $TirionDogfoodDesktopLabel while another installation of it is at $Folder" +
            $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + $over
    }
}

# The Authenticode signature of the file at $Path.
function Get-TirionDogfoodSignature {
    param([Parameter(Mandatory = $true)][string] $Path)
    return (Get-AuthenticodeSignature -LiteralPath $Path)
}

function Assert-TirionDogfoodDesktopSignature {
    param(
        [Parameter(Mandatory = $true)][string] $Path,
        [Parameter(Mandatory = $true)][string] $File
    )
    # A file a scanner holds has no signature Windows can read: the check
    # waits for it, as the file's read does.
    $signature = Invoke-TirionDogfoodWhileFileHeld -Path $Path -Action {
        [IO.File]::Open((ConvertTo-TirionDogfoodNativePath $Path), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read).Dispose()
        Get-TirionDogfoodSignature -Path $Path
    }
    if ([string]$signature.Status -cne 'Valid') {
        throw "$File carries no signature Windows trusts: its signature is $($signature.Status)"
    }
    $subject = if ($signature.SignerCertificate) { [string]$signature.SignerCertificate.Subject } else { '' }
    if ($subject -cne $TirionDogfoodDesktopSigner) {
        throw "$File is not signed by the expected SonarSource signer but by $subject"
    }
}

# The processes named as the app's program, tirion-desktop, of every user.
# A look Windows fails stops the run, before anything is removed, which is
# never taken as the app being gone.
function Get-TirionDogfoodDesktopNamedProcesses {
    try {
        return @(Get-Process -ErrorAction Stop | Where-Object {
            [string]::Equals([string]$_.ProcessName, 'tirion-desktop', [StringComparison]::OrdinalIgnoreCase)
        })
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't check whether $TirionDogfoodDesktopLabel runs" + $TirionDogfoodJoin + 'nothing was removed' +
            $TirionDogfoodJoin + 'run this command again'))
    }
}

# The processes of the installed app: those whose program is $Executable.
function Get-TirionDogfoodDesktopProcesses {
    param([Parameter(Mandatory = $true)][string] $Executable)
    return @(Get-TirionDogfoodDesktopNamedProcesses | Where-Object {
        $path = $null
        try { $path = $_.Path } catch { $path = $null }
        $path -and [string]::Equals($path, $Executable, [StringComparison]::OrdinalIgnoreCase)
    })
}

# Refuses while processes of this user that may run the installed app run:
# named as its program, whose program Windows does not name. One may be the
# app, which would go from under it, so none is taken as absent; none is
# quit, as none is proven the app. Another user's holds nothing of this
# user's installation.
function Assert-TirionDogfoodDesktopPlaced {
    $unplaced = @(Get-TirionDogfoodDesktopNamedProcesses | Where-Object {
        $path = $null
        try { $path = [string]$_.Path } catch { $path = $null }
        -not $path -and -not (Test-TirionDogfoodProcessGone $_) -and -not (Test-TirionDogfoodAnotherUsersProcess -Id ([int]$_.Id))
    } | Sort-Object -Property Id | ForEach-Object { "tirion-desktop (pid $($_.Id))" })
    if ($unplaced.Count -eq 0) { return }
    throw (New-TirionDogfoodFailure -Kind installer -Message (
        "Can't remove $TirionDogfoodDesktopLabel while these may be running it: " + ($unplaced -join ', ') +
        $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin + 'close them, then run this command again'))
}

# Sends the app-wide quit message to one top-level window, waiting at most
# three seconds for its answer. Zero means it did not answer, including a
# timeout or a window whose default procedure does not know the message.
function Send-TirionDogfoodDesktopQuitMessage {
    param([Parameter(Mandatory = $true)][IntPtr] $Window)
    if (-not ('TirionDogfoodDesktopWindows' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class TirionDogfoodDesktopWindows {
    [DllImport("user32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    public static extern uint RegisterWindowMessageW(string name);

    [DllImport("user32.dll", ExactSpelling = true)]
    public static extern IntPtr SendMessageTimeoutW(
        IntPtr window, uint message, UIntPtr wparam, IntPtr lparam,
        uint flags, uint timeout, out UIntPtr result);
}
'@
    }
    $message = [TirionDogfoodDesktopWindows]::RegisterWindowMessageW('SonarSource.Tirion.Desktop.Quit')
    if ($message -eq 0) { return 0 }
    $answer = [UIntPtr]::Zero
    # SMTO_ABORTIFHUNG lets an unresponsive app reach the existing fallback.
    $sent = [TirionDogfoodDesktopWindows]::SendMessageTimeoutW(
        $Window, $message, [UIntPtr]::Zero, [IntPtr]::Zero, 0x0002, 3000, [ref]$answer)
    if ($sent -eq [IntPtr]::Zero) { return 0 }
    return $answer.ToUInt64()
}

# Asks for the app's Quit, which keeps every window's layout and drafts.
# An app that does not acknowledge the message is asked through each
# window's CloseMainWindow instead. Each window is asked once, as it may
# be asking about a draft; the next comes forward as it closes. Nothing is
# killed. Returns whether the app or a window was asked. $Asked holds
# window handles and quit:<pid> for each app that acknowledged, so later
# polls do not close its windows while it quits.
function Request-TirionDogfoodDesktopQuit {
    param([object[]] $Processes, $Asked)
    $sent = $false
    foreach ($process in $Processes) {
        try { $process.Refresh() } catch { continue }
        $appQuit = "quit:$($process.Id)"
        if ($Asked.Contains($appQuit)) {
            $sent = $true
            continue
        }
        $handle = $process.MainWindowHandle.ToInt64()
        if ($handle -eq 0) { continue }
        if ($Asked.Contains($handle)) {
            $sent = $true
            continue
        }
        try {
            if ((Send-TirionDogfoodDesktopQuitMessage -Window $process.MainWindowHandle) -eq 0x4b4f4c4b) {
                [void]$Asked.Add($appQuit)
                $sent = $true
                continue
            }
        } catch { }
        try {
            if ($process.CloseMainWindow()) {
                [void]$Asked.Add($handle)
                $sent = $true
            }
        } catch { }
    }
    return $sent
}

# Asks the running app to quit; whether it was asked, or ended meanwhile.
function Request-TirionDogfoodDesktopQuitOnce {
    param([Parameter(Mandatory = $true)][string] $Executable, $Asked)
    $running = @(Get-TirionDogfoodDesktopProcesses -Executable $Executable)
    return ($running.Count -eq 0 -or (Request-TirionDogfoodDesktopQuit -Processes $running -Asked $Asked))
}

# Waits for the app to end, its processes gone, however long that takes,
# asking each window as it comes forward only if the app did not acknowledge
# Quit, and saying once what it waits for: nothing is removed before it ends,
# so a run ended meanwhile, by the person's Ctrl+C, which it says, or from
# outside, leaves everything in place.
function Wait-TirionDogfoodDesktopExit {
    param([Parameter(Mandatory = $true)][string] $Executable, $Asked)
    $heartbeat = $null
    $ended = $false
    try {
        while ($true) {
            $running = @(Get-TirionDogfoodDesktopProcesses -Executable $Executable)
            if ($running.Count -eq 0) { $ended = $true; return }
            if ($null -eq $heartbeat) {
                $stop = if (Test-TirionDogfoodDesktopInteractive) {
                    'it may be asking you a question in its window' + $TirionDogfoodJoin + 'Ctrl+C stops this run, and nothing was removed'
                } else {
                    'it may be asking a question in its window' + $TirionDogfoodJoin + 'ending this run removes nothing'
                }
                Write-TirionDogfoodStatus ("Waiting for $TirionDogfoodDesktopLabel to quit" + $TirionDogfoodJoin + $stop) | Out-Host
                $heartbeat = Start-TirionDogfoodHeartbeat -Activity "waiting for $TirionDogfoodDesktopLabel to quit"
            }
            [void](Request-TirionDogfoodDesktopQuit -Processes $running -Asked $Asked)
            Start-Sleep -Milliseconds 250
            Update-TirionDogfoodHeartbeat $heartbeat
        }
    } catch {
        # A failure of its own, not the person's stop, which runs no catch.
        $ended = $true
        throw
    } finally {
        if ($null -ne $heartbeat) { Stop-TirionDogfoodHeartbeat $heartbeat }
        if (-not $ended) {
            [Console]::Error.WriteLine((Format-TirionDogfoodConsoleText ("$($script:TirionDogfoodLabel): Stopped" + $TirionDogfoodJoin + 'nothing was removed')))
        }
    }
}

# Whether someone can answer a question at this console.
function Test-TirionDogfoodDesktopInteractive {
    return (Test-TirionDogfoodInteractiveInput)
}

function Write-TirionDogfoodDesktopPrompt {
    param([string[]] $Lines)
    foreach ($line in $Lines) { Write-Host (Format-TirionDogfoodConsoleText $line) }
}

# The person's answer, or $null where none can be read, as under
# `powershell -NonInteractive`.
function Read-TirionDogfoodDesktopChoice {
    try { return [string](Read-Host) } catch { return $null }
}

# Leaves the installed app free to remove: at once when it does not run;
# after quitting it with -QuitApp; at a console after asking. At a console
# the wait for it to quit ends only once it did (Wait-TirionDogfoodDesktopExit).
# A run that cannot ask, and a person who keeps the app, stop the removal
# before anything is removed, with the words of that stop, and what would
# not take the ask to quit as its cause.
function Resolve-TirionDogfoodRunningDesktop {
    param(
        [Parameter(Mandatory = $true)][string] $Executable,
        [switch] $QuitApp
    )
    Assert-TirionDogfoodDesktopPlaced
    if (@(Get-TirionDogfoodDesktopProcesses -Executable $Executable).Count -eq 0) { return }
    $asked = [Collections.Generic.HashSet[string]]::new()
    $refused = "$TirionDogfoodDesktopLabel could not be asked to quit ($TirionDogfoodDesktopQuitRefused)"
    $unattended = New-TirionDogfoodFailure -Kind installer -Message (
        "Can't remove $TirionDogfoodDesktopLabel while it runs" + $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin +
        'run this command again with -QuitApp')
    if ($QuitApp) {
        Write-TirionDogfoodStatus "Quitting $TirionDogfoodDesktopLabel"
        if (-not (Request-TirionDogfoodDesktopQuitOnce -Executable $Executable -Asked $asked)) {
            throw (New-TirionDogfoodFailure -Kind installer -Detail $TirionDogfoodDesktopQuitRefused -Message (
                "Couldn't quit $TirionDogfoodDesktopLabel to remove it" + $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin +
                'quit it yourself, then run this command again'))
        }
        Wait-TirionDogfoodDesktopExit -Executable $Executable -Asked $asked
        Assert-TirionDogfoodDesktopPlaced
        return
    }
    if (-not (Test-TirionDogfoodDesktopInteractive)) { throw $unattended }
    $quitFailed = $false
    while ($true) {
        if (-not $quitFailed) {
            Write-TirionDogfoodDesktopPrompt -Lines @(
                "$TirionDogfoodDesktopLabel is running. Quitting it keeps your drafts and windows; your sessions keep running in the background service.",
                "[q] Quit $TirionDogfoodDesktopLabel and continue (Enter/default)",
                '[n] Keep it running and stop the uninstall',
                '[c] Check again after quitting it yourself'
            )
        } else {
            Write-TirionDogfoodDesktopPrompt -Lines @(
                '[c] Check again after answering it or quitting the app yourself',
                '[n] Keep it running and stop the uninstall'
            )
        }
        $choice = Read-TirionDogfoodDesktopChoice
        if ($null -eq $choice) { throw $unattended }
        $choice = $choice.Trim()
        if ($choice -cin @('q', 'Q', '')) {
            if ($quitFailed) {
                if ($choice) { Write-TirionDogfoodDesktopPrompt -Lines @('Choose c or n') }
                continue
            }
            if (Request-TirionDogfoodDesktopQuitOnce -Executable $Executable -Asked $asked) {
                Wait-TirionDogfoodDesktopExit -Executable $Executable -Asked $asked
                Assert-TirionDogfoodDesktopPlaced
                return
            }
            Write-TirionDogfoodDesktopPrompt -Lines @("$refused; quit it yourself.")
            $quitFailed = $true
        } elseif ($choice -cin @('n', 'N')) {
            throw (New-TirionDogfoodFailure -Kind installer -Message (
                "Can't remove $TirionDogfoodDesktopLabel while you keep it running" + $TirionDogfoodJoin + 'nothing was removed' +
                $TirionDogfoodJoin + 'quit it, then run this command again'))
        } elseif ($choice -cnotin @('c', 'C')) {
            Write-TirionDogfoodDesktopPrompt -Lines @('Choose one of the listed options')
        }
        if (@(Get-TirionDogfoodDesktopProcesses -Executable $Executable).Count -eq 0) {
            Assert-TirionDogfoodDesktopPlaced
            return
        }
    }
}

# The uninstaller Tirion Desktop's Setup registered for this user, when it
# removes the app in $Folder; $null otherwise.
function Get-TirionDogfoodDesktopRegisteredUninstaller {
    param([Parameter(Mandatory = $true)][string] $Folder)
    try {
        if (-not (Test-Path -LiteralPath $TirionDogfoodDesktopUninstallKey)) { return $null }
        $command = [string](Get-Item -LiteralPath $TirionDogfoodDesktopUninstallKey).GetValue('UninstallString')
    } catch {
        return $null
    }
    $uninstaller = $command.Trim().Trim('"')
    if (-not $uninstaller -or -not [string]::Equals(
            [IO.Path]::GetDirectoryName($uninstaller), $Folder.TrimEnd('\', '/'),
            [StringComparison]::OrdinalIgnoreCase)) {
        return $null
    }
    return $uninstaller
}

# The folder of the app Tirion Desktop's Setup registered for this user, when
# its tirion-desktop.exe is there; $null when Setup registered none.
function Get-TirionDogfoodDesktopRegisteredFolder {
    try {
        if (-not (Test-Path -LiteralPath $TirionDogfoodDesktopUninstallKey)) { return $null }
        $command = [string](Get-Item -LiteralPath $TirionDogfoodDesktopUninstallKey).GetValue('UninstallString')
    } catch {
        return $null
    }
    $uninstaller = $command.Trim().Trim('"')
    if (-not $uninstaller -or -not (Test-TirionDogfoodFullPath $uninstaller)) { return $null }
    $folder = [IO.Path]::GetDirectoryName($uninstaller)
    if (-not $folder -or -not (Test-TirionDogfoodRegularFile -Path (Join-Path $folder 'tirion-desktop.exe'))) { return $null }
    return $folder
}

# The record a run keeps beside the installation while Tirion Desktop's
# uninstaller it started runs: the uninstaller, the moment before it was
# started and, once it runs, its process id and start. A run that waits for
# it to end takes the record away; one ended before that leaves it, and the
# next run waits for that uninstaller first (Wait-TirionDogfoodDesktopRemovalLeft).
$TirionDogfoodDesktopRemovalRecordName = '.tirion-dogfood-app-removal'

# Writes $Fields, whole, as the record of the uninstaller this run started
# beside the installation in $Destination.
function Write-TirionDogfoodDesktopRemovalRecord {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [Parameter(Mandatory = $true)][Collections.IDictionary] $Fields
    )
    $path = Join-Path $Destination $TirionDogfoodDesktopRemovalRecordName
    $staged = $path + '.' + [guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllText($staged, (ConvertTo-Json -InputObject $Fields -Compress), [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $staged -Destination $path -Force
    } finally {
        Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
    }
}

# The start of the process $Process as Unix milliseconds, which names it with
# its id; $null where it cannot be read.
function Get-TirionDogfoodProcessBorn {
    param($Process)
    try { return [DateTimeOffset]::new($Process.StartTime.ToUniversalTime()).ToUnixTimeMilliseconds() } catch { return $null }
}

# The process whose id is $Id and whose start is $Born, while it runs; $null
# once it ended, or where that id names another process now. Windows still
# lists one that exited while something holds it open, its start as it was:
# that one has ended too.
function Get-TirionDogfoodRunningProcess {
    param([long] $Id, [long] $Born)
    try { $process = Get-Process -Id $Id -ErrorAction Stop } catch { return $null }
    $exited = $false
    try { $exited = [bool]$process.HasExited } catch { $exited = $false }
    if ($exited -or (Get-TirionDogfoodProcessBorn $process) -ne $Born) {
        $process.Dispose()
        return $null
    }
    return $process
}

# Whether the command line $CommandLine is that of a copy of Tirion
# Desktop's uninstaller $Uninstaller: Setup's uninstaller runs on from a
# copy of itself in the temporary folder, which it starts with its own
# path as an argument (`/SECONDPHASE="<path>"`), so the copy can remove the
# file it came from. The argument's whole value names the uninstaller,
# whatever the case of its letters, as Windows names a file; a longer path,
# a log beside it or the path in another argument is no copy.
function Test-TirionDogfoodUninstallerCopy {
    param(
        [AllowNull()][AllowEmptyString()][string] $CommandLine,
        [Parameter(Mandatory = $true)][string] $Uninstaller
    )
    foreach ($argument in @(Split-TirionDogfoodCommandLine -CommandLine $CommandLine | Select-Object -Skip 1)) {
        if ($argument.StartsWith('/SECONDPHASE=', [StringComparison]::OrdinalIgnoreCase) -and
            [string]::Equals($argument.Substring(13), $Uninstaller, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# The processes that still run of the copies of Tirion Desktop's
# uninstaller $Uninstaller that the process $Id, started at $Born, started
# from then on, each by its own id and start: the copy Setup's uninstaller
# runs on from, so it can remove its own file, told by its command line
# (Test-TirionDogfoodUninstallerCopy), as another program may hold that id
# now and start children of its own. None off Windows, where nothing lists
# them. A list Windows does not give is an error, not an empty one.
function Get-TirionDogfoodStartedProcesses {
    param([long] $Id, [long] $Born, [Parameter(Mandatory = $true)][string] $Uninstaller)
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { return @() }
    $started = @()
    foreach ($child in @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $Id" -ErrorAction Stop)) {
        if (-not (Test-TirionDogfoodUninstallerCopy -CommandLine ([string]$child.CommandLine) -Uninstaller $Uninstaller)) { continue }
        $childBorn = $null
        try { $childBorn = [DateTimeOffset]::new(([DateTime]$child.CreationDate).ToUniversalTime()).ToUnixTimeMilliseconds() } catch { continue }
        if ($childBorn -lt $Born) { continue }
        $running = Get-TirionDogfoodRunningProcess -Id $child.ProcessId -Born $childBorn
        if ($null -ne $running) { $started += $running }
    }
    return $started
}

# Waits for Tirion Desktop's uninstaller $Process, started at $Born, to end,
# then for each copy of itself it started to run on from, however long they
# run: Windows goes on with them whatever this run does. Each copy it finds,
# while the uninstaller runs too, joins $Copies, which a stopped run waits
# for without a command of PowerShell's. $Heartbeat counts the wait. While
# the uninstaller runs, a look Windows does not answer is taken again at the
# next, as a copy stays its child for as long as it runs; once it ended, a
# look Windows does not answer fails the wait, which then cannot tell that
# no copy runs.
function Wait-TirionDogfoodUninstallerEnd {
    param(
        [Parameter(Mandatory = $true)] $Process,
        $Born,
        [hashtable] $Heartbeat,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][Collections.Generic.List[object]] $Copies,
        [Parameter(Mandatory = $true)][string] $Uninstaller
    )
    $look = {
        if ($null -eq $Born) { return }
        foreach ($copy in @(Get-TirionDogfoodStartedProcesses -Id $Process.Id -Born $Born -Uninstaller $Uninstaller)) {
            if (@($Copies | Where-Object { $_.Id -eq $copy.Id }).Count -eq 0) { $Copies.Add($copy) } else { $copy.Dispose() }
        }
    }
    while (-not $Process.WaitForExit(250)) {
        try { & $look } catch { $null = $_ }
        Update-TirionDogfoodHeartbeat $Heartbeat
    }
    while ($true) {
        & $look
        $running = @($Copies | Where-Object { -not $_.HasExited })
        if ($running.Count -eq 0) { return }
        foreach ($copy in $running) {
            while (-not $copy.WaitForExit(250)) { Update-TirionDogfoodHeartbeat $Heartbeat }
        }
    }
}

# Runs the app's uninstaller silently and returns its exit code once it has
# ended, with the copy of itself it starts to run on from. It waits for as
# long as they run, saying once what it waits for, with the record of them
# beside the installation in $Destination meanwhile, and holds the update
# lock until then. Windows goes on with them whatever this run does: the
# person's Ctrl+C ends the run at once, nothing else removed, and so does a
# failure of the run's own, each leaving the record, so the next run, of an
# install, an update or an uninstall, waits for them before it changes
# anything (Wait-TirionDogfoodDesktopRemovalLeft), and the lock goes with
# the run. The record goes once they were seen to end, or where the
# uninstaller never started.
function Invoke-TirionDogfoodDesktopUninstaller {
    param(
        [Parameter(Mandatory = $true)][string] $Uninstaller,
        [Parameter(Mandatory = $true)][string] $Destination
    )
    $heartbeat = $null
    $process = $null
    $born = $null
    $copies = [Collections.Generic.List[object]]::new()
    # $done once the run has the uninstaller's exit code, $failure for an
    # error of the run's own, neither for the person's stop; $seen once the
    # uninstaller and its copies were seen to end; $starting once its start
    # was tried: a stop then may have started it before PowerShell handed
    # this run the process.
    $done = $false
    $failure = $null
    $seen = $false
    $starting = $false
    # What a stopped run says, worded before any stop.
    $recordPath = Join-Path $Destination $TirionDogfoodDesktopRemovalRecordName
    $stopped = Format-TirionDogfoodConsoleText ("$($script:TirionDogfoodLabel): Stopped" + $TirionDogfoodJoin +
        "Tirion CLI is still installed" + $TirionDogfoodJoin + 'run this command again to finish')
    $stoppedLeaving = Format-TirionDogfoodConsoleText ("$($script:TirionDogfoodLabel): Stopped" + $TirionDogfoodJoin +
        "Tirion CLI is still installed, and the next run waits for $TirionDogfoodDesktopLabel's uninstaller first" +
        $TirionDogfoodJoin + 'run this command again to finish')
    try {
        $stop = if (Test-TirionDogfoodDesktopInteractive) {
            'Ctrl+C stops this run, and the next run waits for it'
        } else {
            'it goes on if this run ends, and the next run waits for it'
        }
        Write-TirionDogfoodStatus ("Waiting for $TirionDogfoodDesktopLabel's uninstaller to finish" + $TirionDogfoodJoin + $stop) | Out-Host
        $heartbeat = Start-TirionDogfoodHeartbeat -Activity "waiting for $TirionDogfoodDesktopLabel's uninstaller to finish"
        $record = [ordered]@{ uninstaller = $Uninstaller; after_unix_ms = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
        Write-TirionDogfoodDesktopRemovalRecord -Destination $Destination -Fields $record
        $starting = $true
        $process = Start-Process -FilePath $Uninstaller -PassThru -ArgumentList @(
            '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART'
        )
        # The handle, taken at once, keeps the exit code readable once it ends.
        $null = $process.Handle
        $born = Get-TirionDogfoodProcessBorn $process
        $record['pid'] = $process.Id
        if ($null -ne $born) { $record['born_at_unix_ms'] = $born }
        Write-TirionDogfoodDesktopRemovalRecord -Destination $Destination -Fields $record
        Wait-TirionDogfoodUninstallerEnd -Process $process -Born $born -Heartbeat $heartbeat -Copies $copies -Uninstaller $Uninstaller
        $seen = $true
        $done = $true
        return $process.ExitCode
    } catch {
        # A failure of its own, not the person's stop, which runs no catch.
        $failure = $_
    } finally {
        # Nothing here waits: a stop runs this at once, and its lock goes
        # with the run.
        try { if ($null -ne $heartbeat) { Stop-TirionDogfoodHeartbeat $heartbeat } } catch { $null = $_ }
        $mayRun = ($null -ne $process -or ($starting -and $null -eq $failure)) -and -not $seen
        if (-not $done -and $null -eq $failure) {
            [Console]::Error.WriteLine($(if ($mayRun) { $stoppedLeaving } else { $stopped }))
            $script:TirionDogfoodStopSaid = $true
        }
        # The record goes once nothing of the uninstaller runs: its start
        # was not tried or failed, or it and its copies were seen to end. A
        # stop while it was being started leaves it, as the uninstaller may
        # run: the next run finds it by its program and the record's time.
        if (-not $mayRun) {
            try { [IO.File]::Delete($recordPath) } catch { $null = $_ }
        }
    }
    # Only a failure of the run's own comes here, said with what the
    # uninstaller did.
    $folder = [IO.Path]::GetDirectoryName($Uninstaller)
    if ($null -eq $process) {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $failure.Exception.Message -Message (
            "Couldn't remove $TirionDogfoodDesktopLabel at $folder" + $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin +
            'run this command again'))
    }
    if ($seen) {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $failure.Exception.Message -Message (
            "Couldn't remove $TirionDogfoodDesktopLabel at $folder" + $TirionDogfoodJoin +
            "some of it may be gone, and Tirion CLI is still installed" + $TirionDogfoodJoin + 'run this command again'))
    }
    throw (New-TirionDogfoodFailure -Kind installer -Detail $failure.Exception.Message -Message (
        "Couldn't tell whether $TirionDogfoodDesktopLabel's uninstaller has finished" + $TirionDogfoodJoin +
        "Tirion CLI is still installed, and the next run waits for the uninstaller first" + $TirionDogfoodJoin +
        'run this command again'))
}

# The processes that still run of Tirion Desktop's uninstaller an earlier run
# started, as its record $Left names them: the uninstaller by its id and
# start, else, where the run ended before it could note them, the
# uninstaller's program started since the record; and the copies of itself
# each started. Without the uninstaller's id, a copy is found by its own
# command line (Test-TirionDogfoodUninstallerCopy), as it runs on once the
# uninstaller ended.
function Get-TirionDogfoodLeftUninstaller {
    param($Left)
    if ($null -eq $Left) { return @() }
    $originals = @()
    $copies = @()
    if ((Test-TirionDogfoodWholeNumber $Left.pid) -and (Test-TirionDogfoodWholeNumber $Left.born_at_unix_ms)) {
        $originals += [pscustomobject]@{ Id = [long]$Left.pid; Born = [long]$Left.born_at_unix_ms }
    } elseif ($Left.uninstaller -is [string] -and (Test-TirionDogfoodWholeNumber $Left.after_unix_ms) -and
        [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $program = $Left.uninstaller.Replace('\', '\\').Replace("'", "\'")
        $since = @(Get-CimInstance Win32_Process -Filter "ExecutablePath = '$program'" -ErrorAction Stop) +
            @(Get-CimInstance Win32_Process -Filter "CommandLine LIKE '%SECONDPHASE%'" -ErrorAction Stop)
        foreach ($found in $since) {
            $foundBorn = $null
            try { $foundBorn = [DateTimeOffset]::new(([DateTime]$found.CreationDate).ToUniversalTime()).ToUnixTimeMilliseconds() } catch { continue }
            if ($foundBorn -lt [long]$Left.after_unix_ms) { continue }
            if ([string]::Equals([string]$found.ExecutablePath, $Left.uninstaller, [StringComparison]::OrdinalIgnoreCase)) {
                $originals += [pscustomobject]@{ Id = [long]$found.ProcessId; Born = $foundBorn }
            } elseif (Test-TirionDogfoodUninstallerCopy -CommandLine ([string]$found.CommandLine) -Uninstaller $Left.uninstaller) {
                $copy = Get-TirionDogfoodRunningProcess -Id $found.ProcessId -Born $foundBorn
                if ($null -ne $copy) { $copies += $copy }
            }
        }
    }
    $running = @()
    foreach ($original in $originals) {
        $process = Get-TirionDogfoodRunningProcess -Id $original.Id -Born $original.Born
        if ($null -ne $process) { $running += $process }
        $running += @(Get-TirionDogfoodStartedProcesses -Id $original.Id -Born $original.Born -Uninstaller ([string]$Left.uninstaller))
    }
    foreach ($copy in $copies) {
        if (@($running | Where-Object { [int]$_.Id -eq [int]$copy.Id }).Count -eq 0) { $running += $copy }
    }
    return $running
}

# Before a run changes anything in the installation in $Destination, waits
# for Tirion Desktop's uninstaller an earlier run started there and was ended
# before it ended, with the copies it started, however long they run, so
# that nothing installs or goes under it; then takes its record away.
# $Unchanged says what this run has left as it was: the person's Ctrl+C
# stops the wait and the run with that said, and so does a list of
# processes Windows does not give, the record kept. A record that cannot be
# read, or that is not one this installer wrote, is never taken as no
# uninstaller: the run stops, the record kept, saying so.
function Wait-TirionDogfoodDesktopRemovalLeft {
    param([Parameter(Mandatory = $true)][string] $Destination, [string] $Unchanged = 'nothing changed')
    $path = Join-Path $Destination $TirionDogfoodDesktopRemovalRecordName
    if ($null -eq (Get-TirionDogfoodFileSystemItem $path)) { return }
    $foreign = New-TirionDogfoodFailure -Kind installer -Message (
        "Can't tell whether $TirionDogfoodDesktopLabel's uninstaller, which an earlier run started, has finished, as its record at $path " +
        'is not one this installer wrote' + $TirionDogfoodJoin + $Unchanged + $TirionDogfoodJoin +
        "once no uninstaller of $TirionDogfoodDesktopLabel runs, delete that file, then run this command again")
    if (-not (Test-TirionDogfoodRegularFile -Path $path)) { throw $foreign }
    $text = $null
    try {
        $text = [IO.File]::ReadAllText((ConvertTo-TirionDogfoodNativePath $path))
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't read the record of $TirionDogfoodDesktopLabel's uninstaller an earlier run started, at $path" +
            $TirionDogfoodJoin + $Unchanged + $TirionDogfoodJoin + 'run this command again'))
    }
    $left = $null
    try { $left = $text | ConvertFrom-Json } catch { $left = $null }
    if ($null -eq $left -or $left -isnot [psobject] -or $left.uninstaller -isnot [string] -or
            -not (Test-TirionDogfoodWholeNumber $left.after_unix_ms)) {
        throw $foreign
    }
    $heartbeat = $null
    $ended = $false
    $unread = $null
    try {
        while ($true) {
            try { $running = @(Get-TirionDogfoodLeftUninstaller -Left $left) } catch { $unread = $_; break }
            if ($running.Count -eq 0) { $ended = $true; break }
            if ($null -eq $heartbeat) {
                $stop = if (Test-TirionDogfoodInteractiveInput) { "Ctrl+C stops this run, and $Unchanged" } else { 'this run goes on once it has' }
                Write-TirionDogfoodStatus ("$TirionDogfoodDesktopLabel's uninstaller, which an earlier run started, is still running" +
                    $TirionDogfoodJoin + 'waiting for it to finish' + $TirionDogfoodJoin + $stop) | Out-Host
                $heartbeat = Start-TirionDogfoodHeartbeat -Activity "waiting for $TirionDogfoodDesktopLabel's uninstaller to finish"
            }
            # It lets go of each once it ended, so no handle of its own keeps
            # one listed.
            foreach ($process in $running) {
                while (-not $process.WaitForExit(250)) { Update-TirionDogfoodHeartbeat $heartbeat }
                $process.Dispose()
            }
        }
    } finally {
        if ($null -ne $heartbeat) {
            if ($ended -or $null -ne $unread) {
                Stop-TirionDogfoodHeartbeat $heartbeat
            } else {
                [Console]::Error.WriteLine((Format-TirionDogfoodConsoleText ("$($script:TirionDogfoodLabel): Stopped waiting for $TirionDogfoodDesktopLabel's uninstaller" +
                    $TirionDogfoodJoin + $Unchanged)))
            }
        }
    }
    if ($null -ne $unread) {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $unread.Exception.Message -Message (
            "Couldn't tell whether $TirionDogfoodDesktopLabel's uninstaller, which an earlier run started, has finished" +
            $TirionDogfoodJoin + $Unchanged + $TirionDogfoodJoin + 'run this command again'))
    }
    Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
}

# The removal of the recorded app, checked before anything is removed: it
# must be the app the record names, with the uninstaller its Setup put beside
# it. A running app is asked to quit only afterwards, by
# Stop-TirionDogfoodDesktopForRemoval.
function Assert-TirionDogfoodDesktopRemoval {
    param([Parameter(Mandatory = $true)] $Record)
    $executable = Join-Path $Record.Path 'tirion-desktop.exe'
    if (-not (Test-Path -LiteralPath $executable)) { return }
    # An app another Setup put in its place is removed in Settings, where its
    # own uninstaller is registered.
    if (-not (Test-TirionDogfoodRegularFile -Path $executable) -or
            (Get-TirionDogfoodFileSha256 -Path $executable) -cne $Record.Sha256) {
        throw ("Can't remove $TirionDogfoodDesktopLabel at $($Record.Path)" + $TirionDogfoodJoin +
            "it changed since this installer put it there, so it may be another installation's" + $TirionDogfoodJoin +
            'nothing was removed' + $TirionDogfoodJoin + 'remove it in Settings, then run this command again')
    }
    if (-not (Get-TirionDogfoodDesktopUninstaller -Folder $Record.Path)) {
        throw ("Can't remove $TirionDogfoodDesktopLabel at $($Record.Path) while it has no uninstaller" + $TirionDogfoodJoin +
            'nothing was removed' + $TirionDogfoodJoin + 'delete that folder yourself, then run this command again')
    }
}

# Asks the recorded app to quit where it runs, once nothing else can stop its
# removal. A failure of the asking itself stops the removal too, before
# anything is removed.
function Stop-TirionDogfoodDesktopForRemoval {
    param(
        [Parameter(Mandatory = $true)] $Record,
        [switch] $QuitApp
    )
    try {
        Resolve-TirionDogfoodRunningDesktop -Executable (Join-Path $Record.Path 'tirion-desktop.exe') -QuitApp:$QuitApp
    } catch {
        for ($stop = $_.Exception; $null -ne $stop; $stop = $stop.InnerException) {
            if ($stop.Data.Contains('TirionDogfoodFailureKind')) { throw }
        }
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't quit $TirionDogfoodDesktopLabel to remove it" + $TirionDogfoodJoin + 'nothing was removed' + $TirionDogfoodJoin +
            'quit it yourself, then run this command again'))
    }
}

# The uninstaller Setup registered for the app in $Folder, or the one it put
# beside the app; $null when there is neither.
function Get-TirionDogfoodDesktopUninstaller {
    param([Parameter(Mandatory = $true)][string] $Folder)
    $uninstaller = Get-TirionDogfoodDesktopRegisteredUninstaller -Folder $Folder
    if ($uninstaller) { return $uninstaller }
    $beside = Join-Path $Folder 'unins000.exe'
    if (Test-TirionDogfoodRegularFile -Path $beside) { return $beside }
    return $null
}

# Removes the recorded app with the uninstaller its Setup put beside it,
# the record of that uninstaller kept beside the installation in
# $Destination while it runs.
function Remove-TirionDogfoodDesktopApp {
    param([Parameter(Mandatory = $true)] $Record, [Parameter(Mandatory = $true)][string] $Destination)
    $folder = $Record.Path
    $executable = Join-Path $folder 'tirion-desktop.exe'
    $uninstaller = Get-TirionDogfoodDesktopUninstaller -Folder $folder
    if (-not $uninstaller) {
        if (Test-Path -LiteralPath $executable) {
            throw ("Can't remove $TirionDogfoodDesktopLabel at $folder while it has no uninstaller" + $TirionDogfoodJoin +
                "Tirion CLI is still installed" + $TirionDogfoodJoin + 'delete that folder yourself, then run this command again')
        }
        Write-TirionDogfoodStatus "$TirionDogfoodDesktopLabel was no longer at $folder"
        return
    }
    $code = Invoke-TirionDogfoodDesktopUninstaller -Uninstaller $uninstaller -Destination $Destination
    if ($code -ne 0) {
        throw (New-TirionDogfoodFailure -Kind installer -Detail "its uninstaller exited with code $code" -Message (
            "Couldn't remove $TirionDogfoodDesktopLabel at $folder" + $TirionDogfoodJoin +
            "some of it may be gone, and Tirion CLI is still installed" + $TirionDogfoodJoin + 'run this command again'))
    }
    # Once the uninstaller and its copy ended, the app is gone where its
    # registration and its executable are.
    if ($null -ne (Get-TirionDogfoodDesktopRegisteredUninstaller -Folder $folder) -or (Test-Path -LiteralPath $executable)) {
        throw ("Couldn't remove $TirionDogfoodDesktopLabel at $folder" + $TirionDogfoodJoin +
            "some of it may be gone, and Tirion CLI is still installed" + $TirionDogfoodJoin + 'run this command again')
    }
    Write-TirionDogfoodStatus "Removed $TirionDogfoodDesktopLabel from $folder"
}

# Drops the app's lines from the ownership record and keeps the CLI's as they
# are: the digests the CLI was installed with, not those of whatever its files
# hold now, which another installer may have replaced. The app is gone by
# now, and a record that still lists it stays whole.
function Remove-TirionDogfoodDesktopRecordLines {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $record = Get-TirionDogfoodInstallRecordPath -Destination $Destination
    if (-not (Test-TirionDogfoodRegularFile -Path $record)) { return }
    $staged = Join-Path $Destination ('.tirion-dogfood-install-' + [guid]::NewGuid())
    try {
        $lines = @(Get-TirionDogfoodInstallRecordLines -Path $record | Where-Object { -not $_.StartsWith('tirion-desktop') })
        [IO.File]::WriteAllLines($staged, [string[]]$lines, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $staged -Destination $record -Force
    } catch {
        throw (New-TirionDogfoodFailure -Kind installer -Detail $_.Exception.Message -Message (
            "Couldn't finish removing $TirionDogfoodDesktopLabel" + $TirionDogfoodJoin + "it is removed, but this installer's record still lists it" +
            $TirionDogfoodJoin + 'run this command again'))
    } finally {
        Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
    }
}

# `-Uninstall -App`: the app alone, the CLI and its record kept.
function Uninstall-TirionDogfoodDesktop {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [switch] $QuitApp
    )
    if ($env:OS -ne 'Windows_NT') { throw "$($script:TirionDogfoodScriptName) supports Windows only" }
    Write-Output ''
    Write-TirionDogfoodHeading "$($script:TirionDogfoodHeadingLabel) uninstaller"
    Write-Output ''
    $record = Read-TirionDogfoodDesktopRecord -Destination $Destination
    if ($null -eq $record) {
        $installer = 'this installer'
        Write-TirionDogfoodSuccess "$TirionDogfoodDesktopLabel is not installed by $installer; nothing was removed."
        return
    }
    Assert-TirionDogfoodDesktopRemoval -Record $record
    Stop-TirionDogfoodDesktopForRemoval -Record $record -QuitApp:$QuitApp
    Remove-TirionDogfoodDesktopApp -Record $record -Destination $Destination
    Remove-TirionDogfoodDesktopRecordLines -Destination $Destination
    Write-Output ''
    Write-TirionDogfoodSuccess "$TirionDogfoodDesktopLabel was removed; Tirion CLI was kept."
    Write-TirionDogfoodSummaryLine -Label 'Location' -Value $record.Path
}

# Detect the operating system architecture even from an emulated PowerShell.
function Resolve-TirionDogfoodMachineArchitecture {
    param([AllowNull()][string] $Registered, [AllowNull()][string] $Wow64, [AllowNull()][string] $Process)
    foreach ($candidate in @($Registered, $Wow64, $Process)) {
        if (-not [string]::IsNullOrWhiteSpace($candidate)) { return $candidate.Trim() }
    }
    return ''
}

function Get-TirionDogfoodMachineArchitecture {
    $registered = $null
    try {
        $registered = (Get-ItemProperty -ErrorAction Stop -Name PROCESSOR_ARCHITECTURE `
            -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').PROCESSOR_ARCHITECTURE
    } catch {
        $registered = $null
    }
    Resolve-TirionDogfoodMachineArchitecture -Registered $registered `
        -Wow64 $env:PROCESSOR_ARCHITEW6432 -Process $env:PROCESSOR_ARCHITECTURE
}

function Get-TirionDogfoodWindowsBuild {
    [Environment]::OSVersion.Version.Build
}

# Select one native bundle before reading or changing an installation.
function Set-TirionDogfoodPlatform {
    param([Parameter(Mandatory = $true)][string] $Architecture, [int] $WindowsBuild)
    switch ($Architecture.ToUpperInvariant()) {
        'ARM64' {
            if ($WindowsBuild -lt 22000) {
                throw (New-TirionDogfoodFailure -Kind platform -Message ('Can''t install Tirion on ARM64 before Windows 11' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'its ARM64 version runs on Windows 11 and later'))
            }
            $script:TirionDogfoodWindowsArtifact = 'tirion-windows-arm64-msvc'
            $script:TirionDogfoodWindowsArchive = 'tirion-aarch64-pc-windows-msvc.zip'
            $script:TirionDogfoodDesktopArchitecture = 'aarch64'
            $script:TirionDogfoodDesktopPackageArch = 'arm64'
            return 'Windows arm64'
        }
        { $_ -in @('AMD64', 'X86_64') } {
            $script:TirionDogfoodWindowsArtifact = 'tirion-windows-x86-64-msvc'
            $script:TirionDogfoodWindowsArchive = 'tirion-x86_64-pc-windows-msvc.zip'
            $script:TirionDogfoodDesktopArchitecture = 'x86_64'
            $script:TirionDogfoodDesktopPackageArch = 'x86_64'
            return 'Windows x86-64'
        }
        default {
            throw (New-TirionDogfoodFailure -Kind platform -Message ("Can't install Tirion on a $Architecture Windows computer" + $TirionDogfoodJoin +
                'nothing changed' + $TirionDogfoodJoin + 'its Windows versions run on x86_64 and ARM64'))
        }
    }
}

# Use the tar that ships with Windows. Keep the calling folder and the
# person's PATH out of the search for programs and libraries.
function Get-TirionDogfoodSystemTar {
    if (-not [Environment]::SystemDirectory) { return '' }
    return (Join-Path ([Environment]::SystemDirectory) 'tar.exe')
}

function Invoke-TirionDogfoodTar {
    param([string[]] $Arguments)
    $tar = Get-TirionDogfoodSystemTar
    if (-not $tar) { throw 'Windows tar.exe is unavailable' }
    $system = [IO.Path]::GetDirectoryName($tar)
    $result = Invoke-TirionDogfoodShellCommand -Binary $tar -Arguments $Arguments -WaitForCompletion `
        -WorkingDirectory $system -Environment @{ PATH = $system; TAR_READER_OPTIONS = $null }
    if ($result.ExitCode -ne 0) { throw "tar.exe exited with code $($result.ExitCode). $($result.Output)" }
    return $result.Output
}

# tar names a failed write in its verbose output but returns no Windows
# error code for it. Try opening that same file without changing it. Only
# a sharing, lock or access refusal warrants a wait and another extraction.
function Wait-TirionDogfoodTarTarget {
    param([string] $Directory, [string[]] $Names, [string] $Failure)
    foreach ($name in $Names) {
        if (-not $Failure.Contains("x ${name}:")) { continue }
        $target = Join-Path $Directory $name
        $open = {
            $item = Get-TirionDogfoodFileSystemItem $target
            if ($null -ne $item -and $item.IsRegularFile -and ($item.Attributes -band [IO.FileAttributes]::ReadOnly) -eq 0) {
                $path = ConvertTo-TirionDogfoodNativePath $target
                [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]::None).Dispose()
            }
        }
        try { & $open } catch {
            if (-not (Test-TirionDogfoodFileHeld -Exception $_.Exception)) { continue }
            Invoke-TirionDogfoodWhileFileHeld -Path $target -Action $open
            return $true
        }
    }
    return $false
}

# Ask for only the root files needed here. Read through the end of the
# compressed stream and use the names tar prints on the same pass to reject
# duplicates, which tar would otherwise overwrite.
function Expand-TirionDogfoodXz {
    param([string] $Archive, [string] $Directory, [string[]] $Names, [switch] $Probe)
    # tar auto-detects the format. Check both ends before it can accept
    # a different format under the XZ name.
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead((ConvertTo-TirionDogfoodNativePath $Archive)))
    try {
        $magic = [BitConverter]::ToString($reader.ReadBytes(6))
        $footer = if ($reader.BaseStream.Length -ge 8) {
            $reader.BaseStream.Position = $reader.BaseStream.Length - 2
            [BitConverter]::ToString($reader.ReadBytes(2))
        }
        if ($magic -cne 'FD-37-7A-58-5A-00' -or $footer -cne '59-5A') {
            throw "$([IO.Path]::GetFileName($Archive)) is not a complete XZ file"
        }
        $arguments = @('--ignore-zeros', '--no-recursion', '-xvf', $Archive, '-C', $Directory) + $Names
        while ($true) {
            try {
                $output = Invoke-TirionDogfoodTar -Arguments $arguments
                break
            } catch {
                if ($Probe -or -not (Wait-TirionDogfoodTarTarget -Directory $Directory -Names $Names -Failure $_.Exception.Message)) { throw }
            }
        }
    } finally {
        $reader.Dispose()
    }
    $written = @($output -split '\r?\n')
    foreach ($name in $Names) {
        if ($written.Count -ne $Names.Count -or $written -cnotcontains "x $name") {
            throw "tar.exe did not unpack exactly one of each requested file. $output"
        }
    }
}

# A pasted run hands the stage to the build offering it. An installed
# driver must vouch for this exact stage. Some system tar builds delegate
# XZ to another program, so require built-in liblzma before trying a
# ustar sample with one instruction encoded with the target's filter
# and --lzma2=preset=9e,dict=64MiB.
function Test-TirionDogfoodXzSupport {
    param([string] $Directory)
    if ($script:TirionDogfoodRunMode -ceq 'stage_only' -and
        (-not $script:TirionDogfoodDriverXz -or
            -not [string]::Equals($script:TirionDogfoodDriverXz, $script:TirionDogfoodStageDirectory, [StringComparison]::Ordinal))) {
        return $false
    }
    try {
        if ((Invoke-TirionDogfoodTar -Arguments @('--version')) -cnotmatch '\bliblzma/') { return $false }
        if ($TirionDogfoodWindowsArtifact -ceq 'tirion-windows-arm64-msvc') {
            $expected = '01-02-03-94'
            $sample = @'
/Td6WFoAAATm1rRGAgEKACEBHAD3D9Df4Cf/AFpdADoaSqs5jvwE790Olw/t5h1v
cB8tnnBk1fLDEsUrXTgKL9xAywwelypvljjznSCLC4CwoXAVhPgzTTbkLlmEvGp2
JeW9j0Gqp/1ib7ebjwK7bCyx6bx4UBPHAAAAAEBreO+j4v1eAAF2gFAAAAAxhcVk
scRn+wIAAAAABFla
'@
        } else {
            $expected = 'E8-01-02-03-00'
            $sample = @'
/Td6WFoAAATm1rRGAgEEACEBHACHbtrl4Cf/AFtdADoaSqs5jvwE790Olw/t5h1v
cB7YwY5Hcq5KuKjA3QSpO4qPo46EonvSVRL4EwezJCb8TFrmVM2aUSsvRVBAoWJR
ZEmvWBixdKoMayjucFfuSr4OE0M7A5LCRwAAAIdzqGhx4lR7AAF3gFAAAACUVpmv
scRn+wIAAAAABFla
'@
        }
        $probe = Join-Path $Directory ('xz-probe-' + [guid]::NewGuid())
        [void][IO.Directory]::CreateDirectory($probe)
        $archive = Join-Path $probe 'probe.tar.xz'
        [IO.File]::WriteAllBytes($archive, [Convert]::FromBase64String($sample))
        Expand-TirionDogfoodXz -Archive $archive -Directory $probe -Names 'tirion' -Probe
        return [BitConverter]::ToString([IO.File]::ReadAllBytes((Join-Path $probe 'tirion'))) -ceq $expected
    } catch {
        # ZIP is available wherever the exact reader cannot be proved.
        return $false
    }
}

function Write-TirionDogfoodDesktopDryRun {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Token,
        [Parameter(Mandatory = $true)][string] $HeadSha,
        [string] $CliVersion,
        [Parameter(Mandatory = $true)][string] $Temporary,
        [switch] $App,
        [switch] $NoApp
    )
    # An app on record with -NoApp stops the run before its dry run
    # (Install-TirionDogfood), so -NoApp here leaves out an app nothing holds.
    if ($NoApp) {
        Write-TirionDogfoodEvent ([ordered]@{ event = 'app'; outcome = 'not_installed' })
        return
    }
    $record = Read-TirionDogfoodDesktopRecord -Destination $Destination
    $required = $App -or ($null -ne $record -and -not $script:TirionDogfoodDriven)
    if ($null -eq $record) {
        $registered = Get-TirionDogfoodDesktopRegisteredFolder
        $takenOver = $registered -and (Test-TirionDogfoodDesktopTakenOverByApp -Folder $registered)
        if ($registered -and -not ($App -and $takenOver)) {
            # What the install would say: the sentence it stops with where
            # it must install the app, else the note it goes on after.
            $unrecorded = Get-TirionDogfoodDesktopUnrecordedWords -Folder $registered -TakenOverByApp:$takenOver
            $line = if ($required) { $unrecorded.Failed } else { $unrecorded.Note }
            Write-TirionDogfoodWarning $line -Kind app
            if ($required) { throw (New-TirionDogfoodDesktopFailure $line) }
            Write-TirionDogfoodEvent ([ordered]@{ event = 'app'; outcome = 'skipped'; reason = $line })
            return
        }
    }
    try {
        if (Test-TirionDogfoodReleaseSource) {
            $build = Select-TirionDogfoodPublicDesktopBuild -CliVersion $CliVersion -Commit $HeadSha -Temporary $Temporary
        }
    } catch {
        # What the install would say: the sentence it stops with where it
        # must install the app, else the note it goes on after.
        $words = Get-TirionDogfoodDesktopFailureWords -Exception $_.Exception -Phase lookup -CliVersion $CliVersion `
            -App:$App -Recorded:($null -ne $record)
        $line = if ($required) { $words.Failed } else { $words.Note }
        Write-TirionDogfoodWarning $line -Kind app -Detail $words.Detail
        if ($required) { throw (New-TirionDogfoodDesktopFailure $line) }
        return
    }
    if (Test-TirionDogfoodReleaseSource) {
        Write-TirionDogfoodSummaryLine -Label $TirionDogfoodDesktopLabel `
            -Value "$($build.Version): $($build.File) ($(Format-TirionDogfoodBytes $build.Size))"
        return
    }
}

# Release mode: the public releases, read with no sign-in. The address a run
# reads from: what $Variable names, as a test or a fork names another, else
# $Default, without a slash at its end.
function Get-TirionDogfoodPublicAddress {
    param([Parameter(Mandatory = $true)][string] $Variable, [Parameter(Mandatory = $true)][string] $Default)
    $named = [string][Environment]::GetEnvironmentVariable($Variable, 'Process')
    if ($named) { return $named.TrimEnd('/') }
    return $Default
}

# Where the file $Name of the public release $Version is published: in the
# folder of its tag, v<version>.
function Get-TirionDogfoodPublicFileUri {
    param([Parameter(Mandatory = $true)][string] $Version, [Parameter(Mandatory = $true)][string] $Name)
    $downloads = Get-TirionDogfoodPublicAddress -Variable 'TIRION_RELEASE_DOWNLOAD_OVERRIDE' -Default $TirionDogfoodPublicDownloads
    return "$downloads/v$Version/$Name"
}

# Saves the small file $Name of the public release $Version, a manifest or a
# .sha256, as $Destination, and says whether the release has it: one GitHub
# answers HTTP 404 for it has not. Any other failure is the request's, in its
# words.
function Save-TirionDogfoodPublicFile {
    param(
        [Parameter(Mandatory = $true)][string] $Version,
        [Parameter(Mandatory = $true)][string] $Name,
        [Parameter(Mandatory = $true)][string] $Destination
    )
    try {
        Invoke-TirionDogfoodApi -Uri (Get-TirionDogfoodPublicFileUri -Version $Version -Name $Name) -Token '' `
            -OutFile $Destination -Accept 'application/octet-stream' | Out-Null
    } catch {
        if ((Get-TirionDogfoodRequestFailure -Exception $_.Exception).Kind -ceq 'Missing') {
            Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
            return $false
        }
        Assert-TirionDogfoodRequestFailure -Request "could not download $Name of Tirion $Version" -ErrorRecord $_
    }
    return $true
}

# The one public release of MAJOR.MINOR.PATCH $Version, read from the public
# home's list of releases, which is the latest release's endpoint without its
# /latest, page by page: its full Version, and when it was Published. A
# release taken off the latest stays in the list and is found, as the person
# named it. More than one of a version, which its publication refuses, gives
# the newest.
function Find-TirionDogfoodPublicRelease {
    param([Parameter(Mandatory = $true)][string] $Version)
    $latest = Get-TirionDogfoodPublicAddress -Variable 'TIRION_RELEASE_API_OVERRIDE' -Default $TirionDogfoodPublicLatestApi
    if ($latest -cnotmatch '/latest\z') {
        throw (New-TirionDogfoodSelectionFailure -Detail "$latest names no latest release, so its releases can't be listed")
    }
    $list = $latest.Substring(0, $latest.Length - '/latest'.Length)
    $pattern = '\Av' + [regex]::Escape($Version) + '\.([0-9]+)\z'
    $best = $null
    for ($page = 1; $page -le 10; $page++) {
        $answer = $null
        try {
            $answer = @(Invoke-TirionDogfoodApi -Uri ($list + '?per_page=100&page=' + $page) -Token '')
        } catch {
            # No list is no release, which the words below say.
            if ((Get-TirionDogfoodRequestFailure -Exception $_.Exception).Kind -ceq 'Missing') { break }
            Assert-TirionDogfoodRequestFailure -Request 'could not list the releases' -ErrorRecord $_
        }
        # GitHub answers with an array, which PowerShell hands on one release
        # at a time: none, one or many.
        $releases = @($answer | Where-Object { $null -ne $_ })
        foreach ($release in $releases) {
            if ($release.draft -eq $true) { continue }
            if ([string]$release.tag_name -cmatch $pattern) {
                $build = [long]$Matches[1]
                if ($null -eq $best -or $build -gt $best.Build) {
                    $best = [pscustomobject]@{ Build = $build; Version = "$Version.$build"; Published = $release.published_at }
                }
            }
        }
        if ($releases.Count -lt 100) { break }
    }
    if ($null -eq $best) {
        throw (New-TirionDogfoodNoReadyBuildFailure -RequestedVersion $Version -Detail "no public release is tagged v$Version.<build>")
    }
    return $best
}

function Read-TirionDogfoodPublicManifest {
    param([Parameter(Mandatory = $true)][string] $Path, [Parameter(Mandatory = $true)][string] $Version, [switch] $AppOnly)
    $manifest = $null
    try { $manifest = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $manifest = $null }
    if ($manifest -isnot [pscustomobject] -or
        -not (Test-TirionDogfoodWholeNumber $manifest.format) -or [long]$manifest.format -ne $TirionDogfoodPublicManifestFormat -or
        $manifest.release -isnot [string] -or $manifest.release -cne $Version -or
        $manifest.tag -isnot [string] -or $manifest.tag -cne "v$Version" -or
        $manifest.commit -isnot [string] -or $manifest.commit -cnotmatch '\A[0-9a-f]{40}\z' -or
        $manifest.archives -isnot [array]) {
        throw (New-TirionDogfoodDownloadFailure -Version $Version -Detail "$TirionDogfoodPublicManifest is not the manifest of Tirion $Version")
    }
    $xz = [IO.Path]::ChangeExtension($TirionDogfoodWindowsArchive, 'tar.xz')
    $archive = $null
    foreach ($name in @($TirionDogfoodWindowsArchive, $xz)) {
        $entries = @($manifest.archives | Where-Object { $null -ne $_ -and $_.name -is [string] -and $_.name -ceq $name })
        if ($entries.Count -eq 0) { continue }
        if ($name -ceq $xz -and -not $AppOnly -and
            -not (Test-TirionDogfoodXzSupport -Directory ([IO.Path]::GetDirectoryName($Path)))) { continue }
        $entry = $entries[0]
        if ($entries.Count -ne 1 -or $entry.sha256 -isnot [string] -or $entry.sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
            -not (Test-TirionDogfoodWholeNumber $entry.size) -or [long]$entry.size -le 0) {
            throw (New-TirionDogfoodDownloadFailure -Version $Version `
                -Detail "$TirionDogfoodPublicManifest does not name one size and SHA-256 for $name")
        }
        if ($name -ceq $xz -and (
            ($entry.PSObject.Properties['platform'] -and ($entry.platform -isnot [string] -or $entry.platform -cne 'windows')) -or
            ($entry.PSObject.Properties['arch'] -and ($entry.arch -isnot [string] -or $entry.arch -cne $TirionDogfoodDesktopArchitecture)))) {
            throw (New-TirionDogfoodDownloadFailure -Version $Version `
                -Detail "$TirionDogfoodPublicManifest names a different platform for $name")
        }
        if (-not $AppOnly) {
            $archive = [pscustomobject]@{ Name = $name; Size = [long]$entry.size; Sha256 = [string]$entry.sha256 }
        }
    }
    if (-not $AppOnly -and $null -eq $archive) {
        throw (New-TirionDogfoodIncompleteFailure -Kind platform -Version $Version `
            -Detail "$TirionDogfoodPublicManifest names no $TirionDogfoodWindowsArchive")
    }
    return [pscustomobject]@{
        Commit = [string]$manifest.commit
        Archive = $archive
    }
}

# The latest release of the public home, by its manifest, which GitHub
# serves beside each tag's files, at latest/download in place of the
# folder's download, for whichever release is the latest, and answers HTTP
# 404 for while none is published, saved as $Destination: so finding it asks
# nothing of GitHub's API, whose limit on requests without a sign-in a shared
# address soon spends. Returns the version of the tag the manifest names,
# to which Read-TirionDogfoodPublicManifest then holds the rest of it.
function Save-TirionDogfoodLatestPublicManifest {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $downloads = Get-TirionDogfoodPublicAddress -Variable 'TIRION_RELEASE_DOWNLOAD_OVERRIDE' -Default $TirionDogfoodPublicDownloads
    if ($downloads -cnotmatch '/download\z') {
        throw (New-TirionDogfoodSelectionFailure -Detail "$downloads does not end in /download, beside which the latest release is served")
    }
    $uri = $downloads.Substring(0, $downloads.Length - '/download'.Length) + "/latest/download/$TirionDogfoodPublicManifest"
    try {
        Invoke-TirionDogfoodApi -Uri $uri -Token '' -OutFile $Destination -Accept 'application/octet-stream' | Out-Null
    } catch {
        if ((Get-TirionDogfoodRequestFailure -Exception $_.Exception).Kind -ceq 'Missing') {
            Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
            throw (New-TirionDogfoodNoReleaseFailure -Detail "$uri answered HTTP 404, as it does while no release is published")
        }
        Assert-TirionDogfoodRequestFailure -Request "could not download $TirionDogfoodPublicManifest of the latest release" -ErrorRecord $_
    }
    $tag = ''
    try {
        $named = (Get-Content -LiteralPath $Destination -Raw -Encoding UTF8 | ConvertFrom-Json).tag
        if ($named -is [string]) { $tag = $named }
    } catch {
        $tag = ''
    }
    if ($tag -cmatch '\Av([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\z') { return $Matches[1] }
    throw (New-TirionDogfoodSelectionFailure -Detail "the latest release's $TirionDogfoodPublicManifest names the tag '$tag', which names no Tirion version")
}

# The public release a run installs, its manifest saved in $Directory: the
# one $RequestedVersion names in full, which asks GitHub nothing more, the
# one release of the MAJOR.MINOR.PATCH it names, or, with none, the latest
# (Save-TirionDogfoodLatestPublicManifest). Its manifest says the rest
# (Read-TirionDogfoodPublicManifest). Returns its Version, BuildNumber,
# Commit, this platform's Archive, and when it was Published, where GitHub's
# list of releases said.
function Get-TirionDogfoodPublicRelease {
    param([string] $RequestedVersion, [Parameter(Mandatory = $true)][string] $Directory, [switch] $AppOnly)
    $version = $RequestedVersion
    $published = $null
    $path = Join-Path $Directory $TirionDogfoodPublicManifest
    if (-not $RequestedVersion) {
        $version = Save-TirionDogfoodLatestPublicManifest -Destination $path
        $script:TirionDogfoodReleaseVersion = $version
    } else {
        if ($RequestedVersion -cnotmatch '\A[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\z') {
            $found = Find-TirionDogfoodPublicRelease -Version $RequestedVersion
            $version = $found.Version
            $published = $found.Published
        }
        $script:TirionDogfoodReleaseVersion = $version
        if (-not (Save-TirionDogfoodPublicFile -Version $version -Name $TirionDogfoodPublicManifest -Destination $path)) {
            # A version named in full may be no release at all, which the
            # manifest's absence cannot tell from a release without one.
            throw (New-TirionDogfoodNoReadyBuildFailure -RequestedVersion $RequestedVersion `
                -Detail "Tirion $version publishes no $TirionDogfoodPublicManifest")
        }
    }
    $manifest = Read-TirionDogfoodPublicManifest -Path $path -Version $version -AppOnly:$AppOnly
    return [pscustomobject]@{
        Version = $version
        BuildNumber = $version.Split('.')[3]
        Commit = $manifest.Commit
        Archive = $manifest.Archive
        Published = $published
    }
}

# Fails, in raw words, unless the .sha256 at $Checksum names, for the file
# at $Path, the SHA-256 $Sha256 the manifest $Manifest names for it, and the
# file has the $Size bytes the manifest names: a host that swapped a file and
# its .sha256 together installs nothing. The file's own SHA-256 is then held
# to its .sha256 or to the manifest where it is staged.
function Assert-TirionDogfoodPublicChecksum {
    param(
        [Parameter(Mandatory = $true)][string] $Path,
        [Parameter(Mandatory = $true)][string] $Checksum,
        [Parameter(Mandatory = $true)][long] $Size,
        [Parameter(Mandatory = $true)][string] $Sha256,
        [Parameter(Mandatory = $true)][string] $Manifest
    )
    $name = [IO.Path]::GetFileName($Path)
    $lines = @(Invoke-TirionDogfoodWhileFileHeld -Path $Checksum -Action { [IO.File]::ReadAllLines($Checksum) } |
        Where-Object { $_.Trim() })
    $entry = $null
    if ($lines.Count -eq 1) { $entry = [regex]::Match($lines[0], '\A([a-fA-F0-9]{64})\s+\*?(.+?)\s*\z') }
    if ($null -eq $entry -or -not $entry.Success -or $entry.Groups[2].Value -cne $name -or
        $entry.Groups[1].Value.ToLowerInvariant() -cne $Sha256) {
        throw "$name.sha256 does not name the SHA-256 $Manifest names for $name, $Sha256"
    }
    $length = (Get-Item -LiteralPath $Path).Length
    if ($length -ne $Size) { throw "$name is $length bytes, not the $Size $Manifest names" }
}

function Save-TirionDogfoodPublicArchive {
    param([Parameter(Mandatory = $true)] $Release, [Parameter(Mandatory = $true)][string] $Directory)
    $name = $Release.Archive.Name
    $archive = Join-Path $Directory $name
    $checksum = $archive + '.sha256'
    if (-not (Test-Path -LiteralPath $archive -PathType Leaf)) {
        $label = if ($name -ceq $TirionDogfoodWindowsArchive) { $name } else { 'Tirion CLI' }
        Write-TirionDogfoodStatus "Downloading $label ($(Format-TirionDogfoodBytes $Release.Archive.Size))" | Out-Host
        if (-not (Save-TirionDogfoodPublicFile -Version $Release.Version -Name "$name.sha256" -Destination $checksum)) {
            throw (New-TirionDogfoodIncompleteFailure -Kind platform -Detail "Tirion $($Release.Version) publishes no $name.sha256")
        }
        # The driver's events always identify the actual download.
        $script:TirionDogfoodDownloadEvent = [pscustomobject]@{ Id = 'cli'; Name = $name }
        try {
            Save-TirionDogfoodDownload -Uri (Get-TirionDogfoodPublicFileUri -Version $Release.Version -Name $name) -Token '' `
                -Destination $archive -ExpectedBytes $Release.Archive.Size -Accept 'application/octet-stream'
        } catch {
            if ((Get-TirionDogfoodRequestFailure -Exception $_.Exception).Kind -ceq 'Missing') {
                throw (New-TirionDogfoodIncompleteFailure -Kind platform -Detail "Tirion $($Release.Version) publishes no $name")
            }
            Assert-TirionDogfoodRequestFailure -Request "could not download $name of Tirion $($Release.Version)" -ErrorRecord $_
        } finally {
            $script:TirionDogfoodDownloadEvent = $null
        }
    }
    try {
        Assert-TirionDogfoodPublicChecksum -Path $archive -Checksum $checksum -Size $Release.Archive.Size `
            -Sha256 $Release.Archive.Sha256 -Manifest $TirionDogfoodPublicManifest
    } catch {
        throw (New-TirionDogfoodDownloadFailure -Detail ([string]$_.Exception.Message))
    }
    return [pscustomobject]@{ Archive = $archive; Checksum = $checksum }
}

function Assert-TirionDogfoodCliSignatures {
    param([Parameter(Mandatory = $true)][string[]] $Paths, [Parameter(Mandatory = $true)][string] $Archive)
    foreach ($program in $Paths) {
        $name = [IO.Path]::GetFileName($program)
        # A file a scanner holds has no signature Windows can read: the check
        # waits for it, as the file's read does.
        $signature = Invoke-TirionDogfoodWhileFileHeld -Path $program -Action {
            [IO.File]::Open((ConvertTo-TirionDogfoodNativePath $program), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read).Dispose()
            Get-TirionDogfoodSignature -Path $program
        }
        if ([string]$signature.Status -cne 'Valid') {
            throw (New-TirionDogfoodDownloadFailure -Detail "$name in $Archive carries no signature Windows trusts: its signature is $($signature.Status)")
        }
        if ($null -eq $signature.TimeStamperCertificate) {
            throw (New-TirionDogfoodDownloadFailure -Detail "$name in $Archive carries a signature with no timestamp")
        }
        $subject = if ($signature.SignerCertificate) { [string]$signature.SignerCertificate.Subject } else { '' }
        if ($subject -cne $TirionDogfoodDesktopSigner) {
            throw (New-TirionDogfoodDownloadFailure -Detail "$name in $Archive is not signed by SonarSource but by $subject")
        }
    }
}

function Save-TirionDogfoodPublicInstaller {
    param([Parameter(Mandatory = $true)][string] $Version, [Parameter(Mandatory = $true)][string] $Destination)
    $files = Get-TirionDogfoodPublicAddress -Variable 'TIRION_RELEASE_RAW_OVERRIDE' -Default $TirionDogfoodPublicFiles
    try {
        Invoke-TirionDogfoodApi -Uri "$files/refs/tags/v$Version/installer/install.ps1" -Token '' -OutFile $Destination `
            -Accept 'application/octet-stream' | Out-Null
    } catch {
        if ((Get-TirionDogfoodRequestFailure -Exception $_.Exception).Kind -ceq 'Missing') {
            Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
            throw (New-TirionDogfoodIncompleteFailure -Version $Version -Detail "the public home holds no installer/install.ps1 at v$Version")
        }
        Assert-TirionDogfoodRequestFailure -Request "could not download installer/install.ps1 of Tirion $Version" -ErrorRecord $_
    }
}

function Select-TirionDogfoodPublicDesktopBuild {
    param(
        [Parameter(Mandatory = $true)][string] $CliVersion,
        [Parameter(Mandatory = $true)][string] $Commit,
        [Parameter(Mandatory = $true)][string] $Temporary
    )
    $folder = Join-Path $Temporary 'desktop-public'
    $path = Join-Path $folder $TirionDogfoodPublicDesktopManifest
    $none = New-TirionDogfoodFailure -Kind installer -Message "Tirion $CliVersion publishes no $TirionDogfoodDesktopLabel for Windows $TirionDogfoodDesktopPackageArch"
    $none.Data['TirionDogfoodDesktopNoBuild'] = $true
    if (-not (Test-TirionDogfoodRegularFile -Path $path)) {
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        try {
            Invoke-TirionDogfoodApi -Uri (Get-TirionDogfoodPublicFileUri -Version $CliVersion -Name $TirionDogfoodPublicDesktopManifest) `
                -Token '' -OutFile $path -Accept 'application/octet-stream' | Out-Null
        } catch {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            if ((Get-TirionDogfoodRequestFailure -Exception $_.Exception).Kind -ceq 'Missing') { throw $none }
            throw (New-TirionDogfoodDesktopRequestFailure -Request "could not download $TirionDogfoodPublicDesktopManifest of Tirion $CliVersion" -ErrorRecord $_)
        }
    }
    $manifest = $null
    try { $manifest = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $manifest = $null }
    if ($manifest -isnot [pscustomobject] -or
        -not (Test-TirionDogfoodWholeNumber $manifest.format) -or [long]$manifest.format -ne $TirionDogfoodPublicManifestFormat -or
        $manifest.release -isnot [string] -or $manifest.release -cne $CliVersion -or
        $manifest.tag -isnot [string] -or $manifest.tag -cne "v$CliVersion" -or
        $manifest.commit -isnot [string] -or $manifest.commit -cne $Commit -or
        $null -eq $manifest.packages) {
        throw "$TirionDogfoodPublicDesktopManifest is not the desktop manifest of Tirion $CliVersion, built from $Commit"
    }
    $file = "Tirion-Desktop-Setup-$CliVersion-$TirionDogfoodDesktopPackageArch.exe"
    $entries = @(@($manifest.packages) | Where-Object {
            $null -ne $_ -and [string]$_.name -ceq $file -and [string]$_.platform -ceq 'windows' -and
            [string]$_.arch -ceq $TirionDogfoodDesktopArchitecture
        })
    if ($entries.Count -eq 0) { throw $none }
    $entry = $entries[0]
    if ($entries.Count -ne 1 -or $entry.sha256 -isnot [string] -or $entry.sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        -not (Test-TirionDogfoodWholeNumber $entry.size) -or [long]$entry.size -le 0) {
        throw "$TirionDogfoodPublicDesktopManifest does not name one size and SHA-256 for $file"
    }
    $record = Join-Path $folder 'release.json'
    $fields = [ordered]@{
        format = $TirionDogfoodDesktopRecordFormat; platform = 'windows'; arch = $TirionDogfoodDesktopArchitecture
        commit = $Commit; version = $CliVersion; sha256 = [string]$entry.sha256; file = $file
    }
    [IO.File]::WriteAllText($record, (ConvertTo-Json -InputObject $fields), [Text.UTF8Encoding]::new($false))
    return [pscustomobject]@{
        Version = $CliVersion; File = $file; Size = [long]$entry.size; Sha256 = [string]$entry.sha256; Record = $record
    }
}

function Save-TirionDogfoodPublicDesktopSetup {
    param([Parameter(Mandatory = $true)] $Build, [Parameter(Mandatory = $true)][string] $Temporary)
    $folder = Join-Path $Temporary 'desktop-package'
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    $setup = Join-Path $folder $Build.File
    $checksum = $setup + '.sha256'
    try {
        Invoke-TirionDogfoodApi -Uri (Get-TirionDogfoodPublicFileUri -Version $Build.Version -Name "$($Build.File).sha256") `
            -Token '' -OutFile $checksum -Accept 'application/octet-stream' | Out-Null
        $script:TirionDogfoodDownloadEvent = [pscustomobject]@{ Id = 'app'; Name = $Build.File }
        try {
            Save-TirionDogfoodDownload -Uri (Get-TirionDogfoodPublicFileUri -Version $Build.Version -Name $Build.File) -Token '' `
                -Destination $setup -ExpectedBytes $Build.Size -Accept 'application/octet-stream'
        } finally {
            $script:TirionDogfoodDownloadEvent = $null
        }
    } catch {
        throw (New-TirionDogfoodFailure -Kind (Get-TirionDogfoodFailureKind -Exception $_.Exception) `
            -Message "could not download $($Build.File) of Tirion $($Build.Version): $(ConvertTo-TirionDogfoodDesktopReason $_.Exception.Message)")
    }
    Assert-TirionDogfoodPublicChecksum -Path $setup -Checksum $checksum -Size $Build.Size -Sha256 $Build.Sha256 `
        -Manifest $TirionDogfoodPublicDesktopManifest
    return $setup
}

# The update that stands in the journal of the installation in $Destination:
# State 'open' while a transaction is under way or a coordinator waits to
# start one, 'owing' for one that ended still owing something to put right,
# 'unreadable' for a journal no build can read, a file that is no JSON
# document or names no phase, with why in Cause, and '' otherwise; Release,
# the build it installs; AppOnly, whether what it owes is Tirion Desktop's part
# alone; Path, the journal's.
function Read-TirionDogfoodStandingUpdate {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $journalPath = Join-Path (Join-Path $Destination $TirionDogfoodUpdateFolderName) 'journal.json'
    $standing = [pscustomobject]@{ State = ''; Release = ''; Phase = ''; Cause = ''; AppOnly = $false; Path = $journalPath }
    if ($null -eq (Get-TirionDogfoodFileSystemItem $journalPath)) { return $standing }
    $text = $null
    try {
        $text = [IO.File]::ReadAllText((ConvertTo-TirionDogfoodNativePath $journalPath))
    } catch {
        $standing.State = 'unreadable'
        $standing.Cause = "it isn't a file this user can read"
        return $standing
    }
    $journal = $null
    try {
        $journal = $text | ConvertFrom-Json
    } catch {
        $journal = $null
    }
    if ($null -eq $journal) {
        $standing.State = 'unreadable'
        $standing.Cause = "it isn't a JSON document"
        return $standing
    }
    if ($journal.phase -isnot [string] -or -not $journal.phase) {
        $standing.State = 'unreadable'
        $standing.Cause = 'it names no phase'
        return $standing
    }
    if ($journal.to -is [string]) { $standing.Release = $journal.to }
    $phase = [string]$journal.phase
    $standing.Phase = $phase
    if ($phase -cin @('done', 'rolled_back', 'failed')) {
        # What it still owes, a session's continuation aside: that is the
        # session's work, which stays with the data, and waits for the
        # person or the service, never for a recovery.
        $owedKinds = @(@($journal.inherited) + @(if ($null -ne $journal.failure) { $journal.failure.owed }) |
            Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.kind } | Where-Object { $_ -cne 'continue_session' })
        $openKinds = @(@($journal.operations | Where-Object { $null -ne $_ }) |
            Where-Object { [string]$_.state -cnotin @('done', 'reconciled') } | ForEach-Object { [string]$_.kind } |
            Where-Object { $_ -cne 'continue_session' })
        $owing = ($owedKinds.Count + $openKinds.Count) -gt 0
        if ($owing) { $standing.State = 'owing' }
        # What it owes is Tirion Desktop's part alone: its quit, its install,
        # its opening or the record's lines of it.
        $appKinds = @('quit_app', 'install_app', 'reopen_app', 'write_app_record')
        $standing.AppOnly = $owing -and -not @($owedKinds + $openKinds | Where-Object { $_ -cnotin $appKinds }).Count
    } elseif ($phase -ceq 'staged') {
        $held = $null -ne $journal.coordinator
        foreach ($attempt in @($journal.attempts | Where-Object { $null -ne $_ })) {
            if ([string]$attempt.outcome -cin @('pending', 'claimed')) { $held = $true }
        }
        if ($held) { $standing.State = 'open' }
    } else {
        $standing.State = 'open'
    }
    return $standing
}

# What the update record says to an uninstall, which holds the update lock
# by now. An update's coordinator, and a recovery, hold that lock for as long
# as they run, so an update the record leaves open is one no process runs
# any more: an uninstall of the whole of Tirion removes it with the update's
# folder, as it does a record no build can read and what an update owes Tirion
# Desktop alone. An update that still owes the installation's own files or
# services stops it while a tirion.exe that runs is there to finish it, with
# `tirion update recover`, which does what every start of Tirion does; with none,
# or one that does not run, which the install refuses and sends the person
# here for, nothing can, and the uninstall removes it too. -DesktopOnly
# removes the app alone and leaves the update to the installation, so it
# waits for an update that did not finish.
function Assert-TirionDogfoodUninstallAllowed {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [switch] $DesktopOnly
    )
    $standing = Read-TirionDogfoodStandingUpdate -Destination $Destination
    $to = if ($standing.Release) { " to $($standing.Release)" } else { '' }
    if ($standing.State -ceq 'unreadable') {
        if (-not $DesktopOnly) {
            Write-TirionDogfoodWarning -Detail $standing.Cause -Text (
                "Tirion's update record at $($standing.Path) can't be read" + $TirionDogfoodJoin +
                "the uninstall removes it with Tirion's update files")
        }
        return
    }
    if ($standing.State -cnotin @('open', 'owing')) { return }
    # With no app on record there is nothing to remove, as it says.
    if ($DesktopOnly -and $null -eq (Read-TirionDogfoodDesktopRecord -Destination $Destination)) { return }
    $left = if ($standing.State -ceq 'owing') { 'still had something to put right' } else { "didn't finish" }
    $removed = "The update$to $left" + $TirionDogfoodJoin + "the uninstall removes it with Tirion's update files"
    if (-not $DesktopOnly -and ($standing.State -cne 'owing' -or $standing.AppOnly)) {
        Write-TirionDogfoodStatus $removed
        return
    }
    # Whether the tirion.exe in place runs, which --version shows whatever the
    # record says: only such a one can finish the update.
    $tirion = Join-Path $Destination 'tirion.exe'
    $tirionRuns = (Test-TirionDogfoodRegularFile -Path $tirion) -and
        ((Get-TirionDogfoodInstalledVersion -Binary $tirion) -cnotin @('not installed', $TirionDogfoodVersionUnread))
    $recover = ConvertTo-TirionDogfoodCommandPath $tirion
    if ($DesktopOnly) {
        $step = if ($tirionRuns) {
            "run `"$recover update recover`", then run this command again"
        } else {
            'run this command again without -App, which removes all of Tirion'
        }
        throw ("Can't remove $TirionDogfoodDesktopLabel alone while the update$to hasn't finished" + $TirionDogfoodJoin +
            'nothing was removed' + $TirionDogfoodJoin + $step)
    }
    if ($tirionRuns) {
        throw ("Can't uninstall Tirion while it still has to finish the update$to" + $TirionDogfoodJoin + 'nothing was removed' +
            $TirionDogfoodJoin + "run `"$recover update recover`", then run this command again")
    }
    Write-TirionDogfoodStatus $removed
}

# Takes away what runs that ended without cleaning up left among the
# installation's stages in $Destination: a folder a run assembled a stage in,
# a whole build once its download got far, named for the process that made
# it, this installer or `tirion update install`, once that process runs no
# more.
function Remove-TirionDogfoodEndedAssemblies {
    param([Parameter(Mandatory = $true)][string] $Destination)
    $stages = Join-Path (Join-Path $Destination $TirionDogfoodUpdateFolderName) 'stage'
    if (-not (Test-Path -LiteralPath $stages -PathType Container)) { return }
    foreach ($folder in @(Get-ChildItem -LiteralPath $stages -Directory -Force -Filter '.assembling-*' -ErrorAction SilentlyContinue)) {
        if (($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if ($folder.Name -cnotmatch '\A\.assembling-([0-9]+)-') { continue }
        if ($null -ne (Get-Process -Id ([int]$Matches[1]) -ErrorAction SilentlyContinue)) { continue }
        Remove-TirionDogfoodTree -Path $folder.FullName -IfItCan
    }
}

# A folder of this run's own to assemble a stage in, among the installation's
# stages; $Assembly keeps it, so it goes again unless the staged build moved
# it in place.
function New-TirionDogfoodStageAssembly {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [Parameter(Mandatory = $true)][hashtable] $Assembly
    )
    Remove-TirionDogfoodEndedAssemblies -Destination $Destination
    $stages = Join-Path (Join-Path $Destination $TirionDogfoodUpdateFolderName) 'stage'
    $path = Join-Path $stages ('.assembling-' + $PID + '-' + [guid]::NewGuid().ToString('N').Substring(0, 16))
    Invoke-TirionDogfoodStageWrite {
        New-Item -ItemType Directory -Path $stages -Force | Out-Null
        New-Item -ItemType Directory -Path $path | Out-Null
    }
    $Assembly.Path = $path
    $Assembly.Owned = $true
    return $path
}

# Takes this run's assembly folder away, with the folders made for it that
# hold nothing else, the install folder among them where this run made it.
function Remove-TirionDogfoodStageAssembly {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [Parameter(Mandatory = $true)][hashtable] $Assembly
    )
    if (-not $Assembly.Owned) { return }
    $Assembly.Owned = $false
    if ($Assembly.Path) { Remove-TirionDogfoodTree -Path $Assembly.Path -IfItCan }
    $update = Join-Path $Destination $TirionDogfoodUpdateFolderName
    $folders = @((Join-Path $update 'stage'), $update)
    if (-not $Assembly.DestinationExisted) { $folders += $Destination }
    foreach ($folder in $folders) {
        if ((Test-Path -LiteralPath $folder -PathType Container) -and
            -not (Get-ChildItem -LiteralPath $folder -Force | Select-Object -First 1)) {
            Remove-Item -LiteralPath $folder -Force -ErrorAction SilentlyContinue
        }
    }
}

# The Windows error by which $Exception refuses a file another program may
# hold, as a scanner or an indexer holds one just downloaded: 5 for an
# access denial, 32 for a sharing violation, 33 for a lock violation; 0 for
# any other failure.
function Get-TirionDogfoodFileHoldCode {
    param([Parameter(Mandatory = $true)][Exception] $Exception)
    for ($cause = $Exception; $null -ne $cause; $cause = $cause.InnerException) {
        if ($cause -isnot [IO.IOException] -and $cause -isnot [UnauthorizedAccessException]) { continue }
        $code = $cause.HResult -band 0xffff
        if ($code -in @(5, 32, 33)) { return [int]$code }
    }
    return 0
}

# Whether $Exception is Windows refusing a file another program may hold
# (Get-TirionDogfoodFileHoldCode).
function Test-TirionDogfoodFileHeld {
    param([Parameter(Mandatory = $true)][Exception] $Exception)
    return (Get-TirionDogfoodFileHoldCode -Exception $Exception) -ne 0
}

# The programs that have the file at $Path open, as Windows' Restart Manager
# names them: Known, whether Windows could be asked, and Holders, each its
# process id and its name. Off Windows nothing holds a file this way.
function Get-TirionDogfoodFileHolders {
    param([Parameter(Mandatory = $true)][string] $Path)
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        return [pscustomobject]@{ Known = $true; Holders = @() }
    }
    try {
        if (-not ('TirionDogfoodRestartManager' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class TirionDogfoodRestartManager {
    [StructLayout(LayoutKind.Sequential)]
    private struct UniqueProcess {
        public int ProcessId;
        public System.Runtime.InteropServices.ComTypes.FILETIME StartTime;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct ProcessInfo {
        public UniqueProcess Process;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string AppName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string ServiceShortName;
        public int ApplicationType;
        public uint AppStatus;
        public uint SessionId;
        [MarshalAs(UnmanagedType.Bool)] public bool Restartable;
    }

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    private static extern int RmStartSession(out uint session, int flags, StringBuilder key);

    [DllImport("rstrtmgr.dll")]
    private static extern int RmEndSession(uint session);

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    private static extern int RmRegisterResources(uint session, uint fileCount, string[] files,
        uint applicationCount, IntPtr applications, uint serviceCount, string[] services);

    [DllImport("rstrtmgr.dll")]
    private static extern int RmGetList(uint session, out uint needed, ref uint count,
        [In, Out] ProcessInfo[] processes, out uint rebootReasons);

    // Each process that has the file at path open, as "id|name"; null where
    // the Restart Manager could not be asked.
    public static string[] Holders(string path) {
        uint session;
        if (RmStartSession(out session, 0, new StringBuilder(64)) != 0) { return null; }
        try {
            if (RmRegisterResources(session, 1, new string[] { path }, 0, IntPtr.Zero, 0, null) != 0) {
                return null;
            }
            ProcessInfo[] processes = new ProcessInfo[0];
            for (int attempt = 0; attempt < 3; attempt++) {
                uint needed;
                uint count = (uint)processes.Length;
                uint reasons;
                int status = RmGetList(session, out needed, ref count, processes, out reasons);
                if (status == 0) {
                    List<string> holders = new List<string>();
                    for (int index = 0; index < count; index++) {
                        holders.Add(processes[index].Process.ProcessId + "|" + processes[index].AppName);
                    }
                    return holders.ToArray();
                }
                // ERROR_MORE_DATA: the list grew since it was sized.
                if (status != 234) { return null; }
                processes = new ProcessInfo[needed];
            }
            return null;
        } finally {
            RmEndSession(session);
        }
    }
}
'@
        }
        $named = [TirionDogfoodRestartManager]::Holders([IO.Path]::GetFullPath($Path))
        if ($null -eq $named) { return [pscustomobject]@{ Known = $false; Holders = @() } }
        $holders = @($named | ForEach-Object {
                $fields = $_.Split([char[]]'|', 2)
                [pscustomobject]@{ Id = [int]$fields[0]; Name = [string]$fields[1] }
            })
        return [pscustomobject]@{ Known = $true; Holders = $holders }
    } catch {
        return [pscustomobject]@{ Known = $false; Holders = @() }
    }
}

# The programs $Holders, as a sentence names them: "Windows Explorer (pid
# 512)", joined with "and"; "another program" for none.
function Get-TirionDogfoodFileHoldersText {
    param([AllowEmptyCollection()][object[]] $Holders)
    $named = @($Holders | ForEach-Object {
            $name = ([string]$_.Name).Trim()
            if (-not $name) {
                try { $name = (Get-Process -Id $_.Id -ErrorAction Stop).ProcessName } catch { $name = 'a program' }
            }
            "$name (pid $($_.Id))"
        })
    if ($named.Count -eq 0) { return 'another program' }
    if ($named.Count -eq 1) { return $named[0] }
    return (($named | Select-Object -SkipLast 1) -join ', ') + ' and ' + $named[-1]
}

# Runs $Action, which reads, copies or unpacks the file at $Path, and waits
# while another program holds that file, as a scanner holds one just
# downloaded or unpacked; returns what $Action returns. Windows refuses a file
# with a sharing or a lock violation while another program has it open, and
# the action is tried again every 200 milliseconds for as long as that lasts,
# however long that is; the Restart Manager, asked again every 5 seconds,
# names the programs. An access denial is waited for the same way, named
# program or not: a removal still pending, or a scanner that holds no handle
# Windows can name, refuses a file for a while, and Windows Security refuses
# one it set aside for good, which the wait's words name as the likely cause.
# The file opening or the person's stop ends the wait, never a clock, by the
# rule every step of an update that Windows refuses waits by (ADR 0010,
# "Files Windows refuses"). A file this run holds itself is never waited
# for. The wait says what it waits for once it lasts, on the console and,
# where a driver follows the run, as the step under way. $Action runs in a
# scope of this function's, so it sees its caller's variables; this
# function's own are named held* to stay out of its way.
function Invoke-TirionDogfoodWhileFileHeld {
    param(
        [Parameter(Mandatory = $true)][string] $Path,
        [Parameter(Mandatory = $true)][scriptblock] $Action
    )
    $heldName = [IO.Path]::GetFileName($Path)
    $heldHeartbeat = $null
    $heldHolders = $null
    $heldLooked = $null
    $heldSaid = ''
    try {
        while ($true) {
            try {
                return (& $Action)
            } catch {
                $heldCode = Get-TirionDogfoodFileHoldCode -Exception $_.Exception
                if ($heldCode -eq 0) { throw }
                if ($null -eq $heldLooked -or $heldLooked.Elapsed.TotalSeconds -ge 5) {
                    $heldHolders = Get-TirionDogfoodFileHolders -Path $Path
                    $heldLooked = [Diagnostics.Stopwatch]::StartNew()
                }
                if (@($heldHolders.Holders | Where-Object { $_.Id -eq $PID }).Count -gt 0) {
                    throw "$heldName is held open by this installer itself (pid $PID), so waiting for it would not end; the existing installation was not changed. Run the installer again."
                }
                $heldNamed = @($heldHolders.Holders).Count -gt 0
                # The Restart Manager may not answer at all, which says nothing
                # of who holds the file, nor that nobody does.
                $heldKnown = [bool]$heldHolders.Known
                if ($heldCode -eq 5 -and -not $heldNamed) {
                    $heldWaiting = if ($heldKnown) {
                        "trying to open $heldName, which Windows refuses though no program is named as holding it, as for a file Windows Security set aside"
                    } else {
                        "trying to open $heldName, which Windows refuses without saying which program holds it, as for a file Windows Security set aside"
                    }
                } else {
                    $heldWaiting = "waiting for $(Get-TirionDogfoodFileHoldersText -Holders @($heldHolders.Holders)) to let go of $heldName"
                }
            }
            if ($null -eq $heldHeartbeat) {
                $heldHeartbeat = Start-TirionDogfoodHeartbeat -Activity $heldWaiting
            } else {
                $heldHeartbeat.Activity = $heldWaiting
            }
            if ($heldWaiting -cne $heldSaid) {
                $heldSaid = $heldWaiting
                $heldStepId = if ($null -ne $script:TirionDogfoodStepNow) { $script:TirionDogfoodStepNow.id } else { 'verify' }
                Write-TirionDogfoodEvent ([ordered]@{
                        event = 'step'; id = $heldStepId; text = $heldWaiting.Substring(0, 1).ToUpperInvariant() + $heldWaiting.Substring(1)
                    })
            }
            Update-TirionDogfoodHeartbeat $heldHeartbeat
            Start-Sleep -Milliseconds 200
        }
    } finally {
        if ($null -ne $heldHeartbeat) {
            Stop-TirionDogfoodHeartbeat $heldHeartbeat
            # The step gets its words back; a wait before any step leaves
            # the download's check under way.
            $heldStep = if ($null -ne $script:TirionDogfoodStepNow) { $script:TirionDogfoodStepNow } else { [ordered]@{ event = 'step'; id = 'verify' } }
            Write-TirionDogfoodEvent $heldStep
        }
    }
}

# Copies $Source to $Destination for the stage, waiting while another
# program holds the file (Invoke-TirionDogfoodWhileFileHeld): a refusal that
# clears by itself is no reason to fail the stage.
function Copy-TirionDogfoodStagedFile {
    param(
        [Parameter(Mandatory = $true)][string] $Source,
        [Parameter(Mandatory = $true)][string] $Destination
    )
    Invoke-TirionDogfoodWhileFileHeld -Path $Source -Action {
        Copy-Item -LiteralPath $Source -Destination $Destination -ErrorAction Stop
    }
}

# A scanner can remove an executable during extraction. tar names each
# member as it extracts it. Read a ZIP's list only for a missing file.
function Assert-TirionDogfoodUnpackedImage {
    param([string] $Archive, [string] $Image, [switch] $Xz)
    $item = Get-TirionDogfoodFileSystemItem $Image
    if ($null -ne $item -and $item.IsRegularFile) { return }

    $name = [IO.Path]::GetFileName($Archive)
    $file = [IO.Path]::GetFileName($Image)
    $message = "Couldn't unpack $(Get-TirionDogfoodSelectedBuild $script:TirionDogfoodReleaseVersion)" +
        $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin
    if ($null -ne $item) {
        throw (New-TirionDogfoodFailure -Kind installer -Message ($message + $script:TirionDogfoodAgainOrReport) `
            -Detail "$file wasn't a regular file after unpacking $name")
    }
    $kind = 'archive'
    if (-not $Xz) {
        $kind = 'ZIP'
        try {
            # Windows PowerShell 5.1 keeps ZipFile in a separate assembly.
            if (-not ('System.IO.Compression.ZipFile' -as [type])) {
                Add-Type -AssemblyName System.IO.Compression.FileSystem
            }
            $zip = [IO.Compression.ZipFile]::OpenRead((ConvertTo-TirionDogfoodNativePath $Archive))
            try {
                # Expand-Archive places ./file and .\file at the root too.
                $included = ($zip.Entries.FullName -replace '\A(?:\.[\\/])+', '') -icontains $file
            } finally {
                $zip.Dispose()
            }
        } catch {
            throw (New-TirionDogfoodFailure -Kind installer -Message ($message + $script:TirionDogfoodAgainOrReport) `
                -Detail "$file was missing after extraction. Couldn't read the file list of $name. $($_.Exception.Message)")
        }
        if (-not $included) {
            throw (New-TirionDogfoodIncompleteFailure -Detail "$name has no $file at the top level")
        }
    }
    throw (New-TirionDogfoodFailure -Kind installer -Message ($message +
            "check Windows Security > Protection history or your antivirus log for $file") `
        -Detail "The $kind contains the file, but it was missing after extraction")
}

# The failure of an unpack of the archive $Archive, held to the SHA-256
# $Sha256 before it, that $ErrorRecord ended, in the words the POSIX
# installer gives it (unpack_failure): an archive whose SHA-256 is no longer
# the one it was checked against changed after its check, as a fault of this
# computer's memory, disk or filesystem changes it, and a run again
# downloads it afresh; files Windows could not write for a full disk are a
# save in the install folder that failed; and anything else is an archive
# that passed its checks and that this system could not unpack. What
# Windows said is the cause.
function New-TirionDogfoodUnpackFailure {
    param(
        [Parameter(Mandatory = $true)][string] $Archive,
        [Parameter(Mandatory = $true)][string] $Sha256,
        [Parameter(Mandatory = $true)][Management.Automation.ErrorRecord] $ErrorRecord
    )
    $detail = (([string]$ErrorRecord.Exception.Message -replace '\s+', ' ').Trim().TrimEnd('.'))
    $unpack = "Couldn't unpack $(Get-TirionDogfoodSelectedBuild $script:TirionDogfoodReleaseVersion)" + $TirionDogfoodJoin +
        'nothing changed' + $TirionDogfoodJoin
    if ((Get-TirionDogfoodFileSha256 -Path $Archive) -cne $Sha256) {
        return (New-TirionDogfoodFailure -Kind installer -Detail $detail -Message ($unpack +
                'the download passed its checks, then changed on this computer' + $TirionDogfoodJoin +
                "run this command again, and if it fails again, check this computer's memory and disk"))
    }
    for ($cause = $ErrorRecord.Exception; $null -ne $cause; $cause = $cause.InnerException) {
        # ERROR_HANDLE_DISK_FULL and ERROR_DISK_FULL.
        if ($cause -is [IO.IOException] -and ($cause.HResult -band 0xffff) -in @(39, 112)) {
            return (New-TirionDogfoodSaveFailure -Detail $detail)
        }
    }
    $reader = if ($Archive.EndsWith('.tar.xz', [StringComparison]::Ordinal)) { 'tar.exe' } else { 'Expand-Archive' }
    return (New-TirionDogfoodFailure -Kind installer -Detail $detail -Message ($unpack +
            "the download passed its checks, but this system's $reader could not unpack it" + $TirionDogfoodJoin +
            $script:TirionDogfoodAgainOrReport))
}

# Stages the CLI: the platform archive as published, held to the one
# SHA-256 its checksum names for it, and both programs in cli\bin, native
# images on an ARM64 machine. XZ leaves the other files in the archive.
function Add-TirionDogfoodStagedCli {
    param(
        [Parameter(Mandatory = $true)][string] $Stage,
        [Parameter(Mandatory = $true)][string] $Archive,
        [Parameter(Mandatory = $true)][string] $Checksum
    )
    $name = [IO.Path]::GetFileName($Archive)
    # A driver of the transaction follows the stage's checks; any other run
    # says it checks the stage only as it places it.
    if ($script:TirionDogfoodRunMode -ceq 'stage_only') { Write-TirionDogfoodStep -Id verify -Text 'Checking Tirion CLI' }
    $lines = @(Invoke-TirionDogfoodWhileFileHeld -Path $Checksum -Action { [IO.File]::ReadAllLines($Checksum) } |
        Where-Object { $_.Trim() })
    $entry = $null
    if ($lines.Count -eq 1) { $entry = [regex]::Match($lines[0], '\A([a-fA-F0-9]{64})\s+\*?(.+?)\s*\z') }
    if ($null -eq $entry -or -not $entry.Success -or $entry.Groups[2].Value -cne $name) {
        throw (New-TirionDogfoodDownloadFailure -Detail "$name.sha256 does not hold one SHA-256 naming $name")
    }
    $expected = $entry.Groups[1].Value.ToLowerInvariant()
    if ((Get-TirionDogfoodFileSha256 -Path $Archive) -cne $expected) {
        throw (New-TirionDogfoodDownloadFailure -Detail "$name does not match its published SHA-256, $expected")
    }
    $xz = $name.EndsWith('.tar.xz', [StringComparison]::Ordinal)
    if ($xz -and $name -cne [IO.Path]::ChangeExtension($TirionDogfoodWindowsArchive, 'tar.xz')) {
        throw (New-TirionDogfoodDownloadFailure -Detail "$name is not the archive for this platform")
    }
    $cli = Join-Path $Stage 'cli'
    $bin = Join-Path $cli 'bin'
    Invoke-TirionDogfoodStageWrite {
        New-Item -ItemType Directory -Path $bin -Force | Out-Null
        Copy-TirionDogfoodStagedFile -Source $Archive -Destination (Join-Path $cli $name)
        Copy-TirionDogfoodStagedFile -Source $Checksum -Destination (Join-Path $cli ($name + '.sha256'))
    }
    # A hold can cut the unpacking short part way, as a scanner that takes an
    # entry just written does: the next try unpacks the archive, checked
    # above, over what the last one left in this run's own stage, which
    # nothing runs before the checks below. An unpack that fails says why in
    # words of its own (New-TirionDogfoodUnpackFailure).
    try {
        Invoke-TirionDogfoodWhileFileHeld -Path $Archive -Action {
            if ($xz) {
                Expand-TirionDogfoodXz -Archive $Archive -Directory $bin -Names $TirionDogfoodExecutables
            } else {
                Expand-Archive -LiteralPath $Archive -DestinationPath $bin -Force
            }
        }
    } catch {
        throw (New-TirionDogfoodUnpackFailure -Archive $Archive -Sha256 $expected -ErrorRecord $_)
    }
    $images = @($TirionDogfoodExecutables | ForEach-Object { Join-Path $bin $_ })
    foreach ($image in $images) { Assert-TirionDogfoodUnpackedImage -Archive $Archive -Image $image -Xz:$xz }
    if ($TirionDogfoodWindowsArtifact -ceq 'tirion-windows-arm64-msvc' -and -not (Test-TirionDogfoodArm64Images -Paths $images)) {
        throw (New-TirionDogfoodDownloadFailure -Detail "$name holds no native ARM64 Tirion")
    }
    # Every XZ archive and every public ZIP holds signed programs. Check
    # both before the stage's start check runs one.
    if ($xz -or (Test-TirionDogfoodReleaseSource)) { Assert-TirionDogfoodCliSignatures -Paths $images -Archive $name }
}

function Add-TirionDogfoodStagedInstaller {
    param(
        [Parameter(Mandatory = $true)][string] $Stage,
        [Parameter(Mandatory = $true)][string] $HeadSha,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Token,
        [Parameter(Mandatory = $true)][string] $Temporary
    )
    $installer = Join-Path $Temporary 'install.ps1'
    if (-not (Test-TirionDogfoodRegularFile -Path $installer)) {
        Save-TirionDogfoodPackagedInstaller -HeadSha $HeadSha -Token $Token -Destination $installer | Out-Null
    }
    if (-not (Select-String -LiteralPath $installer -SimpleMatch 'function Install-TirionArchive' -Quiet)) {
        $of = "installer/install.ps1 of Tirion $($script:TirionDogfoodReleaseVersion)"
        throw (New-TirionDogfoodDownloadFailure -Detail "$of is not the Windows installer")
    }
    $folder = Join-Path $Stage 'installer'
    Invoke-TirionDogfoodStageWrite {
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        Copy-TirionDogfoodStagedFile -Source $installer -Destination (Join-Path $folder 'install.ps1')
    }
}

function Add-TirionDogfoodStagedDesktop {
    param(
        [Parameter(Mandatory = $true)][string] $Stage,
        [Parameter(Mandatory = $true)][string] $Destination,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Token,
        [Parameter(Mandatory = $true)][string] $HeadSha,
        [string] $CliVersion,
        [Parameter(Mandatory = $true)][string] $Temporary,
        [switch] $App,
        [switch] $NoApp
    )
    if ($NoApp) { return '' }
    $record = Read-TirionDogfoodDesktopRecord -Destination $Destination
    $required = $script:TirionDogfoodRunMode -cne 'pasted' -or $App -or $null -ne $record
    if ($null -eq $record) {
        $registered = Get-TirionDogfoodDesktopRegisteredFolder
        $takenOver = $registered -and (Test-TirionDogfoodDesktopTakenOverByApp -Folder $registered)
        if ($registered -and -not ($App -and $takenOver)) {
            $unrecorded = Get-TirionDogfoodDesktopUnrecordedWords -Folder $registered -TakenOverByApp:$takenOver
            if ($required) { throw (New-TirionDogfoodFailure -Kind installer -Message $unrecorded.Failed) }
            Write-TirionDogfoodWarning $unrecorded.Note -Kind app | Out-Host
            return ''
        }
    }
    $appFolder = Join-Path $Stage 'app'
    # Until a build is found a failure is the lookup's, and after, its
    # download's or its check's.
    $phase = 'lookup'
    $build = $null
    # What names the Setup's SHA-256, as the lines below say it.
    $releaseRecordWords = "the release's desktop manifest"
    try {
        if (Test-TirionDogfoodReleaseSource) {
            $build = Select-TirionDogfoodPublicDesktopBuild -CliVersion $CliVersion -Commit $HeadSha -Temporary $Temporary
            $phase = 'download'
            Write-TirionDogfoodStatus "${TirionDogfoodDesktopLabel}: version $($build.Version)" | Out-Host
            Write-TirionDogfoodStatus "Downloading $($build.File) ($(Format-TirionDogfoodBytes $build.Size))" | Out-Host
            $setup = Save-TirionDogfoodPublicDesktopSetup -Build $build -Temporary $Temporary
            $releaseRecord = $build.Record
        }
        if ($script:TirionDogfoodRunMode -ceq 'stage_only') { Write-TirionDogfoodStep -Id verify -Text "Checking $TirionDogfoodDesktopLabel" }
        if ((Get-TirionDogfoodFileSha256 -Path $setup) -cne $build.Sha256) {
            throw "$($build.File) does not match the SHA-256 $releaseRecordWords names"
        }
        Write-TirionDogfoodStatus "Verified $($build.File) against $releaseRecordWords" | Out-Host
        Assert-TirionDogfoodDesktopSignature -Path $setup -File $build.File
        Write-TirionDogfoodStatus "Verified $TirionDogfoodDesktopLabel's SonarSource signature" | Out-Host
        New-Item -ItemType Directory -Path $appFolder -Force | Out-Null
        Copy-TirionDogfoodStagedFile -Source $setup -Destination (Join-Path $appFolder $build.File)
        Copy-TirionDogfoodStagedFile -Source $releaseRecord -Destination (Join-Path $appFolder 'release.json')
        return [string]$build.Version
    } catch {
        $appVersion = if ($null -ne $build) { [string]$build.Version } else { '' }
        $words = Get-TirionDogfoodDesktopFailureWords -Exception $_.Exception -Phase $phase -Version $appVersion `
            -CliVersion $CliVersion -App:$App -Recorded:($null -ne $record)
        Remove-TirionDogfoodTree -Path $appFolder -IfItCan
        if ($required) {
            throw (New-TirionDogfoodFailure -Kind $words.Kind -Message $words.Failed -Detail $words.Detail)
        }
        Write-TirionDogfoodWarning $words.Note -Kind app -Detail $words.Detail | Out-Host
        return ''
    }
}

function Get-TirionDogfoodStageEnvironment {
    param([switch] $SkipEnvironmentUpdate)
    $pathUpdate = if ($SkipEnvironmentUpdate) { '0' } else { '1' }
    if (Test-TirionDogfoodReleaseSource) {
        return [ordered]@{
            TIRION_TELEMETRY_CONTEXT = ''
            TIRION_INSTALL_PATH_UPDATE = $pathUpdate
            TIRION_INSTALL_ENV = ''
            TIRION_INSTALL_CHANNEL = 'release'
        }
    }
}

# The `staged` event that ends a stage-only run: the build staged, the app
# beside it, and the shell setup only this run can tell.
function Write-TirionDogfoodStagedEvent {
    param(
        [Parameter(Mandatory = $true)][string] $Version,
        [Parameter(Mandatory = $true)][string] $Build,
        [string] $App,
        [Collections.IDictionary] $Environment
    )
    $fields = [ordered]@{ event = 'staged'; version = $Version; build = [long]$Build; app = $App }
    if ($null -ne $Environment) { $fields['environment'] = $Environment }
    Write-TirionDogfoodEvent $fields
}

# Places the assembled stage: the staged build's `tirion update stage
# --assembled` writes its manifest, with the variables the update runs
# install.ps1 with, checks it and the CLI in it, moves the folder in place
# under the manifest's digest and records the stage in the installation's
# journal, with the environment the update's processes start with: the
# person's own, as this run has it. Returns the digest. Windows cannot move
# a folder a running program was started from, so that tirion.exe runs from a
# copy.
function Invoke-TirionDogfoodStagePlacement {
    param(
        [Parameter(Mandatory = $true)][string] $Assembly,
        [Parameter(Mandatory = $true)][string] $Temporary,
        [Parameter(Mandatory = $true)][string] $ReleaseVersion,
        [Parameter(Mandatory = $true)][string] $HeadSha,
        [string] $CommitDate,
        [string] $BuildStarted,
        [switch] $SkipEnvironmentUpdate
    )
    $engine = Join-Path $Temporary 'stage-engine'
    Remove-TirionDogfoodTree -Path $engine
    Copy-Item -LiteralPath (Join-Path (Join-Path $Assembly 'cli') 'bin') -Destination $engine -Recurse
    $arguments = @('update', 'stage', '--assembled', $Assembly, '--commit', $HeadSha)
    if ($CommitDate) { $arguments += @('--commit-date', $CommitDate) }
    if ($BuildStarted) { $arguments += @('--build-started', $BuildStarted) }
    $environment = Get-TirionDogfoodStageEnvironment -SkipEnvironmentUpdate:$SkipEnvironmentUpdate
    foreach ($name in @($environment.Keys)) { $arguments += @('--environment', "$name=$($environment[$name])") }
    # A person's run installs past paused offers, as they asked for this
    # build; a build the publishers blocked is refused all the same.
    $arguments += @('--force', '--json')
    Write-TirionDogfoodStep -Id verify -Text "Checking that Tirion $ReleaseVersion starts"
    $result = Invoke-TirionDogfoodShellCommand -Binary (Join-Path $engine 'tirion.exe') -Arguments $arguments `
        -Activity "checking that Tirion $ReleaseVersion starts" -WaitForCompletion -PreserveUserEnvironment
    $digest = ''
    $next = ''
    $detail = ''
    if ($null -ne $result -and $result.ExitCode -eq 0) {
        try { $digest = [string](([string]$result.Stdout) | ConvertFrom-Json).data.digest } catch { $digest = '' }
        if ($digest -cnotmatch '\A[0-9a-f]{64}\z') { $detail = 'the check of the download named no download' }
    } elseif ($null -ne $result) {
        # The staged build's failure is said once: its one way on, where it
        # names one, and its words as the cause beside the sentence. A check
        # that stopped without words of its own has its last line as the
        # cause.
        $document = Get-TirionDogfoodMachineError -Text ([string]$result.Stderr)
        if ($null -ne $document -and $document.error.message -is [string]) { $detail = $document.error.message }
        if ($null -ne $document -and $document.error.next -is [string]) { $next = $document.error.next }
        # Another update holds the installation's update lock: the stage
        # step says who and when to try again, and this run changed nothing.
        if ($null -ne $document -and $document.error.code -ceq 'install_busy' -and $detail) {
            $parts = @($detail -split [regex]::Escape($TirionDogfoodJoin))
            $busy = if ($parts -ccontains 'nothing changed') {
                $detail
            } elseif ($parts.Count -ge 2) {
                (@($parts | Select-Object -SkipLast 1) + 'nothing changed' + $parts[-1]) -join $TirionDogfoodJoin
            } else {
                $detail + $TirionDogfoodJoin + 'nothing changed'
            }
            throw (New-TirionDogfoodFailure -Kind busy -Message $busy)
        }
        if (-not $detail) {
            $last = @(([string]$result.Stderr) -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -Last 1)
            if ($last.Count -eq 1) { $detail = $last[0].Trim() }
        }
    }
    if ($digest -cnotmatch '\A[0-9a-f]{64}\z') {
        if (-not $next) { $next = $script:TirionDogfoodAgainOrReport }
        if (-not $detail) { $detail = 'the check of the download stopped without saying why' }
        throw (New-TirionDogfoodFailure -Kind installer -Message ("Couldn't download and check Tirion $ReleaseVersion" +
            $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + $next) -Detail $detail)
    }
    return $digest
}

# The stage the digest $Digest names, in the installation in $Destination.
function Get-TirionDogfoodStageFolder {
    param([Parameter(Mandatory = $true)][string] $Destination, [Parameter(Mandatory = $true)][string] $Digest)
    return (Join-Path (Join-Path (Join-Path $Destination $TirionDogfoodUpdateFolderName) 'stage') $Digest)
}

# $Argument as one argument of a Windows command line, quoted as the C
# runtime reads it back.
function ConvertTo-TirionDogfoodNativeArgument {
    param([AllowEmptyString()][string] $Argument)
    return '"' + [regex]::Replace([regex]::Replace($Argument, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1') + '"'
}

# Runs the staged tirion.exe at $Engine on this console, which it reads and
# writes itself, with $Arguments; returns its exit code. It is waited for
# alone: what it starts to outlive it, the update above all, is not.
function Invoke-TirionDogfoodAttachedEngine {
    param(
        [Parameter(Mandatory = $true)][string] $Engine,
        [Parameter(Mandatory = $true)][string[]] $Arguments
    )
    $line = @($Arguments | ForEach-Object { ConvertTo-TirionDogfoodNativeArgument $_ }) -join ' '
    $process = Start-Process -FilePath $Engine -ArgumentList $line -NoNewWindow -PassThru
    # The handle, taken at once, keeps the exit code readable once it ends.
    $null = $process.Handle
    $process.WaitForExit()
    return $process.ExitCode
}

# Hands a person's run to the staged build: its `tirion update install
# --from-stage` installs the stage as one update transaction, and tells by
# the folder whether that is an update or a first install. Over an
# installation it asks the one question at this console and moves the
# background service, every terminal and Tirion Desktop to the new build; into
# a folder with no tirion.exe it asks nothing, as nothing runs to stop, and the
# person chose by running the installer. -QuitApp is the person's answer
# where nobody can be asked, as Tirion Desktop's own Update gives it: the
# update quits Tirion Desktop for its part and restarts what runs, which a run
# that cannot ask says with --yes; at a console the staged build asks all the
# same. Its exit code becomes this run's.
function Invoke-TirionDogfoodHandOver {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [Parameter(Mandatory = $true)][string] $Digest,
        [Parameter(Mandatory = $true)][string] $ReleaseVersion,
        [switch] $QuitApp
    )
    $engine = Join-Path (Get-TirionDogfoodStageFolder -Destination $Destination -Digest $Digest) 'cli\bin\tirion.exe'
    $arguments = @('update', 'install', '--from-stage', $Digest, '--install-dir', $Destination)
    if ($QuitApp) {
        $arguments += '--quit-app'
        # The staged build asks only where its input and output are this console.
        $asks = $false
        try {
            $asks = [Environment]::UserInteractive -and -not [Console]::IsInputRedirected -and
                -not [Console]::IsOutputRedirected -and -not [Console]::IsErrorRedirected
        } catch { $asks = $false }
        if (-not $asks) { $arguments += '--yes' }
    }
    Write-TirionDogfoodStatus ("Tirion $ReleaseVersion is ready to install" + $TirionDogfoodJoin + 'nothing changed yet')
    $script:TirionDogfoodHandOverExitCode = Invoke-TirionDogfoodAttachedEngine -Engine $engine -Arguments $arguments
}

# Whether the CLI in place, the selected build, needs nothing more: Tirion
# Desktop is current where the ownership record lists it, left out, or not to
# be put here. Help files an earlier install left beside the CLI ask for
# nothing: the next update removes them. $Outcome says what became of the
# app.
function Test-TirionDogfoodNothingLeftToUpdate {
    param(
        [Parameter(Mandatory = $true)][hashtable] $Desktop,
        [Parameter(Mandatory = $true)][hashtable] $Outcome
    )
    $Outcome.App = 'not_installed'
    if ($Desktop.NoApp) { return $true }
    $record = Read-TirionDogfoodDesktopRecord -Destination $Desktop.Destination
    if ($null -eq $record) {
        $registered = Get-TirionDogfoodDesktopRegisteredFolder
        if ($registered -and -not $Desktop.App) {
            $Outcome.App = 'skipped'
            $Outcome.Reason = (Get-TirionDogfoodDesktopUnrecordedWords -Folder $registered `
                -TakenOverByApp:(Test-TirionDogfoodDesktopTakenOverByApp -Folder $registered)).Note
            return $true
        }
        # A Tirion Desktop no record names, as after an uninstall of the app
        # alone, is still to install: the update this run hands the stage to
        # puts it where a new one goes. With -App over an app its Setup
        # registered, the staging takes it over or stops, as it says.
        return $false
    }
    try {
        if (Test-TirionDogfoodReleaseSource) {
            $build = Select-TirionDogfoodPublicDesktopBuild -CliVersion $Desktop.CliVersion -Commit $Desktop.HeadSha `
                -Temporary $Desktop.Temporary
        }
    } catch {
        return $false
    }
    $executable = Join-Path $record.Path 'tirion-desktop.exe'
    if ($record.Version -cne $build.Version -or -not (Test-TirionDogfoodRegularFile -Path $executable) -or
        (Get-TirionDogfoodFileSha256 -Path $executable) -cne $record.Sha256 -or
        ($TirionDogfoodDesktopArchitecture -ceq 'aarch64' -and -not (Test-TirionDogfoodArm64Images -Paths @($executable)))) {
        return $false
    }
    $Outcome.App = 'current'
    $Outcome.Version = $record.Version
    $Outcome.Folder = $record.Path
    return $true
}

# Writes $Text, what a command this run started said, on the error stream
# (Write-TirionDogfoodErrorLine).
function Write-TirionDogfoodRecoveryLine {
    param([string] $Text)
    Write-TirionDogfoodErrorLine (Format-TirionDogfoodConsoleText $Text)
}

# $Value as a single-quoted PowerShell literal, for a command line another
# PowerShell runs.
function ConvertTo-TirionDogfoodLiteral {
    param([AllowEmptyString()][string] $Value)
    return "'" + [Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Value) + "'"
}

# $Path as a person types it in PowerShell to run that program: as it is
# where PowerShell reads it as one word, else after the call operator as a
# literal, so a space or any of the quote characters PowerShell ends a
# literal at keeps it whole.
function ConvertTo-TirionDogfoodCommandPath {
    param([Parameter(Mandatory = $true)][string] $Path)
    if ($Path -cmatch '\A[A-Za-z0-9_.:\\/-]+\z') { return $Path }
    return '& ' + (ConvertTo-TirionDogfoodLiteral $Path)
}

function Complete-TirionDogfoodCurrentInstallation {
    param(
        [Parameter(Mandatory = $true)][string] $Destination,
        [Parameter(Mandatory = $true)][string] $HeadSha,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Token,
        [Parameter(Mandatory = $true)][string] $Temporary,
        [Parameter(Mandatory = $true)][string] $ReleaseVersion,
        [switch] $SkipEnvironmentUpdate
    )
    $installer = Join-Path $Temporary 'install.ps1'
    $told = Get-TirionDogfoodStageEnvironment -SkipEnvironmentUpdate:$SkipEnvironmentUpdate
    $entries = @([string]$told['TIRION_INSTALL_ENV'] -split '\r?\n' | ForEach-Object { $_.Trim() } |
        Where-Object { $_ } | ForEach-Object { ConvertTo-TirionDogfoodLiteral $_ })
    $arguments = @(
        '-InstallDir', (ConvertTo-TirionDogfoodLiteral $Destination),
        '-Channel', (ConvertTo-TirionDogfoodLiteral ([string]$told['TIRION_INSTALL_CHANNEL'])),
        '-UserEnvironment', "@($($entries -join ', '))",
        '-NoServiceNote'
    )
    if ($script:TirionDogfoodEventsPath) { $arguments += @('-EventsFile', (ConvertTo-TirionDogfoodLiteral $script:TirionDogfoodEventsPath)) }
    if ([string]$told['TIRION_INSTALL_PATH_UPDATE'] -ceq '0') { $arguments += '-NoPathUpdate' }
    # The child loads install.ps1 as text, as the public install command
    # loads this installer: a script file, unsigned as it is, is refused where
    # a Group Policy allows signed scripts alone, which -ExecutionPolicy does
    # not override, and text no execution policy holds.
    $command = ". ([scriptblock]::Create([IO.File]::ReadAllText($(ConvertTo-TirionDogfoodLiteral $installer)))); " +
        "Complete-TirionInstallation $($arguments -join ' '); " +
        'if ($script:TirionShellSetupLeft) { exit 75 }'
    $completed = $false
    $script:TirionDogfoodNewTerminalsFindTirion = $false
    $cause = ''
    try {
        if (-not (Test-TirionDogfoodRegularFile -Path $installer)) {
            Save-TirionDogfoodPackagedInstaller -HeadSha $HeadSha -Token $Token -Destination $installer `
                -ReleaseVersion $ReleaseVersion | Out-Null
        }
        $from = "installer/install.ps1 of Tirion $ReleaseVersion"
        $of = "installer/install.ps1 of Tirion $ReleaseVersion"
        if (-not (Test-TirionDogfoodRegularFile -Path $installer)) {
            throw "the download of $from left no file"
        }
        if (-not (Select-String -LiteralPath $installer -SimpleMatch 'function Complete-TirionInstallation' -Quiet)) {
            throw "the $of is not the Windows installer that sets up new terminals"
        }
        # It writes the person's environment, so it ends however long it
        # takes, as an install does.
        $result = Invoke-TirionDogfoodShellCommand -Command $command `
            -Activity "waiting for Tirion $ReleaseVersion's install.ps1 to set up new terminals" `
            -WaitForCompletion -Environment @{ TIRION_TELEMETRY_CONTEXT = [string]$told['TIRION_TELEMETRY_CONTEXT'] }
        $said = @(([string]$result.Stderr) -split '\r?\n' | Where-Object { $_.Trim() })
        $completed = ($result.ExitCode -in @(0, 75))
        $script:TirionDogfoodNewTerminalsFindTirion = ($result.ExitCode -eq 0)
        # What install.ps1 said is its own, in words for the person; a
        # failure's last line is the error that stopped it, which goes beside
        # the warning as its cause.
        if (-not $completed -and $said.Count -gt 0) {
            $cause = $said[-1].Trim()
            $said = @($said | Select-Object -SkipLast 1)
        }
        if ($said.Count -gt 0) { Write-TirionDogfoodRecoveryLine ($said -join [Environment]::NewLine) }
        if (-not $completed -and -not $cause) { $cause = "install.ps1 exited with code $($result.ExitCode)" }
    } catch {
        # A failed download of install.ps1 gives what GitHub answered.
        $cause = Get-TirionDogfoodFailureDetail -Exception $_.Exception
        if (-not $cause) { $cause = ([string]$_.Exception.Message -replace '\s+', ' ').Trim().TrimEnd('.') }
    }
    if (-not $completed) {
        Write-TirionDogfoodWarning -Kind path -Detail $cause -Text ("Couldn't set up new terminals to find ``tirion``" + $TirionDogfoodJoin +
            "Tirion $ReleaseVersion stays installed as it was" + $TirionDogfoodJoin + 'run this command again')
    }
}

# Says the installation is current, as Test-TirionDogfoodNothingLeftToUpdate
# found it, and ends a driven run's progress there: the result first, with
# the person's next step as a first install's end gives it. The step is a
# new terminal and `tirion`; with -ByPath, where the person
# left the saved PATH as it was or new terminals start another tirion first, a
# bare tirion in a new terminal may not start this one, so the step runs
# tirion.exe by its path.
function Write-TirionDogfoodCurrentInstallation {
    param(
        [Parameter(Mandatory = $true)][string] $Message,
        [Parameter(Mandatory = $true)][string] $PreviousVersion,
        [Parameter(Mandatory = $true)][string] $Destination,
        [Parameter(Mandatory = $true)][string] $ReleaseVersion,
        [Parameter(Mandatory = $true)][hashtable] $Outcome,
        [switch] $ByPath
    )
    Write-Output ''
    Write-TirionDogfoodSuccess $Message
    Write-TirionDogfoodSummaryLine -Label 'Installed' -Value $PreviousVersion
    Write-TirionDogfoodSummaryLine -Label 'Location' -Value $Destination
    Write-TirionDogfoodSummaryLine -Label 'Verified' -Value 'executables'
    Write-TirionDogfoodSummaryLine -Label 'Status' -Value 'No download or reinstall was needed.'
    $next = if ($ByPath) {
        'run `& ' + (ConvertTo-TirionDogfoodLiteral (Join-Path $Destination 'tirion.exe')) + '`'
    } else {
        'open a new terminal, then run `tirion`'
    }
    Write-TirionDogfoodSummaryLine -Label 'Next' -Value $next
    if ($Outcome.App -ceq 'current') {
        # Tirion Desktop's own line, as an install that checked it says it.
        Write-Output ''
        Write-TirionDogfoodSuccess "$TirionDogfoodDesktopLabel is current."
        Write-TirionDogfoodSummaryLine -Label $TirionDogfoodDesktopLabel -Value "$($Outcome.Version) at $($Outcome.Folder)"
        Write-TirionDogfoodEvent ([ordered]@{ event = 'app'; outcome = 'current'; version = $Outcome.Version })
    } elseif ($Outcome.App -ceq 'skipped') {
        Write-TirionDogfoodWarning $Outcome.Reason -Kind app
        Write-TirionDogfoodEvent ([ordered]@{ event = 'app'; outcome = 'skipped'; reason = $Outcome.Reason })
    } else {
        Write-TirionDogfoodEvent ([ordered]@{ event = 'app'; outcome = 'not_installed' })
    }
    Write-TirionDogfoodEvent ([ordered]@{ event = 'done'; outcome = 'current'; version = $ReleaseVersion })
}

function Install-TirionDogfood {
    param(
        [string] $Destination,
        [switch] $SkipEnvironmentUpdate,
        # Whether this run was given $SkipEnvironmentUpdate rather than the
        # installation's choice, which the ownership record then keeps.
        [switch] $EnvironmentUpdateChosen,
        [string] $RequestedVersion,
        [switch] $DryRun,
        # Stage the selected build and hand it over even when it is in place.
        [switch] $Repair,
        [switch] $App,
        [switch] $NoApp,
        # The person's answer to the update this run hands over to, where
        # nobody can be asked: it quits Tirion Desktop for its part.
        [switch] $QuitApp,
        # In a stage-only run, stage Tirion Desktop alone.
        [switch] $AppOnly
    )
    $RequestedVersion = ConvertFrom-TirionDogfoodVersionTag $RequestedVersion
    Assert-TirionDogfoodVersionOptions -RequestedVersion $RequestedVersion
    $script:TirionDogfoodRequestedVersion = $RequestedVersion
    $script:TirionDogfoodReleaseVersion = ''
    if ($env:OS -ne 'Windows_NT') { throw "$($script:TirionDogfoodScriptName) supports Windows only" }
    # Windows PowerShell 5.1 on an older .NET offers TLS 1.2, which GitHub
    # requires, only when asked, as a saved copy of this file run there
    # needs; install.ps1 asks the same.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $platform = Set-TirionDogfoodPlatform -Architecture (Get-TirionDogfoodMachineArchitecture) `
        -WindowsBuild (Get-TirionDogfoodWindowsBuild)
    $binary = Join-Path $Destination 'tirion.exe'
    # The tirion.exe in place says its version, waited for however long it
    # takes. One that does not is installed again where the ownership record
    # names it, with or without -Repair, as the advice for a Tirion that
    # doesn't start says: its version matches no release, and the staged
    # build's update replaces it. Any other is refused before anything is
    # downloaded.
    $previousVersion = Get-TirionDogfoodInstalledVersion -Binary $binary
    if ($previousVersion -ceq $TirionDogfoodVersionUnread -and -not (Test-TirionDogfoodLauncherRecordedHere -Destination $Destination)) {
        throw (New-TirionDogfoodNotRunningRefusal -Destination $Destination -Cause $script:TirionDogfoodInstalledVersionCause)
    }
    $stageOnly = $script:TirionDogfoodRunMode -ceq 'stage_only'
    # A person's run never leaves the app the installation holds on another
    # build. It does nothing with the update lock: the staged build's stage
    # step takes it as it places the stage, reads the update record there,
    # and answers busy, naming who holds it, while another run does.
    if (-not $stageOnly) {
        $recordedDesktop = if ($NoApp) { Read-TirionDogfoodDesktopRecord -Destination $Destination } else { $null }
        if ($null -ne $recordedDesktop) {
            throw ("Can't leave out $TirionDogfoodDesktopLabel, which this installation holds at $($recordedDesktop.Path) and updates with it" +
                $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run this command again without -NoApp')
        }
    }

    Write-Output ''
    Write-TirionDogfoodHeading "$($script:TirionDogfoodHeadingLabel) installer"
    Write-Output ''
    Write-TirionDogfoodStatus "Platform: $platform"
    Write-TirionDogfoodStatus "Install directory: $Destination"
    # Where an update record stands, a person's run lets the installation
    # settle that update first, outside any lock of this run's, and goes on
    # from the version the tirion.exe in place says then: one cut short names
    # its new build until it is settled, whether it was installed or not. A
    # tirion.exe that doesn't start settles nothing: the staged build that
    # replaces it reads the record itself as it places the stage.
    $journal = Join-Path (Join-Path $Destination $TirionDogfoodUpdateFolderName) 'journal.json'
    if (-not $stageOnly -and -not $DryRun -and $previousVersion -cnotin @('not installed', $TirionDogfoodVersionUnread) -and
        (Test-TirionDogfoodRegularFile -Path $journal)) {
        Complete-TirionDogfoodInterruptedUpdate -Binary $binary
        $previousVersion = Get-TirionDogfoodInstalledVersion -Binary $binary
        if ($previousVersion -ceq $TirionDogfoodVersionUnread -and -not (Test-TirionDogfoodLauncherRecordedHere -Destination $Destination)) {
            throw (New-TirionDogfoodNotRunningRefusal -Destination $Destination -Cause $script:TirionDogfoodInstalledVersionCause)
        }
    }
    Write-TirionDogfoodStatus "Previous version: $previousVersion"
    if ($RequestedVersion) {
        Write-TirionDogfoodStatus "Checking for Tirion $RequestedVersion"
        $currentBuildMessage = "You already have the requested $($script:TirionDogfoodLabel) version."
    } else {
        Write-TirionDogfoodStatus 'Checking for the latest Tirion version'
        $currentBuildMessage = "You already have the latest $($script:TirionDogfoodLabel) version."
    }
    $release = Test-TirionDogfoodReleaseSource
    $token = ''

    $temporary = Join-Path ([IO.Path]::GetTempPath()) (('tirion-install-') + [guid]::NewGuid())
    # The folder this run assembles a stage in, which goes again unless the
    # staged build moved it in place.
    $assembly = @{ Path = ''; Owned = $false; DestinationExisted = (Test-Path -LiteralPath $Destination) }
    try {
        $metadataDir = Join-Path $temporary 'metadata'
        $artifactDir = Join-Path $temporary 'artifact'
        New-TirionDogfoodDownloadFolder -Path $metadataDir, $artifactDir
        if ($release) {
            # The public release, by its manifest, which names the commit it
            # was built from and this platform's archive, and no run whose
            # files expire.
            $public = Get-TirionDogfoodPublicRelease -RequestedVersion $RequestedVersion -Directory $metadataDir -AppOnly:$AppOnly
            $script:TirionDogfoodReleaseVersion = $public.Version
            $headSha = $public.Commit
            $metadata = [pscustomobject]@{ version = $public.Version; buildNumber = $public.BuildNumber }
            # A version asked for by MAJOR.MINOR.PATCH is asked for as the
            # release it names, an older one included.
            $asked = if ($RequestedVersion) { $public.Version } else { '' }
            Assert-TirionDogfoodNoDowngrade -PreviousVersion $previousVersion `
                -ReleaseVersion $public.Version -RequestedVersion $asked
            if ($RequestedVersion) {
                Write-TirionDogfoodStatus "Requested version: $($public.Version)"
            } else {
                Write-TirionDogfoodStatus "Latest version: $($public.Version)"
            }
            if ($null -ne $public.Published) { Write-TirionDogfoodStatus "Published: $(Format-TirionDogfoodTimestamp $public.Published)" }
            $commitDate = $null
            $buildStarted = $null
        }
        # What the app's part of the stage, the dry run and the look at a
        # current installation read of Tirion Desktop.
        $desktop = @{
            Destination = $Destination; Token = $token; HeadSha = $headSha; CliVersion = $metadata.version
            Temporary = $temporary; App = [bool]$App; NoApp = [bool]$NoApp
        }
        $previousRelease = Get-TirionDogfoodRelease $previousVersion
        Write-TirionDogfoodEvent ([ordered]@{
            event = 'selected'; version = $metadata.version; build = [long]$metadata.buildNumber; commit = $headSha
            commit_date = $commitDate
            build_started = $buildStarted
            previous = $previousRelease
        })
        if ($DryRun) {
            $download = if ($release) {
                "$($public.Archive.Name) ($(Format-TirionDogfoodBytes $public.Archive.Size))"
            }
            Write-Output ''
            Write-TirionDogfoodSuccess "$($script:TirionDogfoodLabel) dry run completed; nothing changed."
            Write-TirionDogfoodSummaryLine -Label 'Selected' `
                -Value $metadata.version
            Write-TirionDogfoodSummaryLine -Label 'Download' -Value $download
            Write-TirionDogfoodDesktopDryRun @desktop
            return
        }

        # A driver of the transaction gets the stage alone, in the folder it
        # named, and goes on from there itself.
        if ($stageOnly) {
            $stage = $script:TirionDogfoodStageDirectory
            Remove-TirionDogfoodEndedAssemblies -Destination $Destination
            if (-not $AppOnly) {
                $download = if ($release) {
                    Save-TirionDogfoodPublicArchive -Release $public -Directory $artifactDir
                }
                Add-TirionDogfoodStagedCli -Stage $stage -Archive $download.Archive -Checksum $download.Checksum
                Add-TirionDogfoodStagedInstaller -Stage $stage -HeadSha $headSha -Token $token -Temporary $temporary
            }
            $stagedApp = Add-TirionDogfoodStagedDesktop @desktop -Stage $stage
            Write-TirionDogfoodStagedEvent -Version $metadata.version -Build $metadata.buildNumber -App $stagedApp `
                -Environment (Get-TirionDogfoodStageEnvironment -SkipEnvironmentUpdate:$SkipEnvironmentUpdate)
            Write-TirionDogfoodStatus ("Downloaded and checked Tirion $($metadata.version)" + $TirionDogfoodJoin + 'nothing changed')
            return
        }

        $installedBundle = $null
        # An executable whose digest is no longer the one its runtime
        # manifest or the ownership record names is reinstalled, never taken
        # as current.
        try {
            $installedBundle = Get-TirionDogfoodRuntimeBundle -Destination $Destination
        } catch {
            if (Test-TirionDogfoodDigestMismatch -Exception $_.Exception) {
                Write-TirionDogfoodWarning $TirionDogfoodMismatchWarning
            } else {
                Write-TirionDogfoodWarning $TirionDogfoodMismatchWarning -Detail ([string]$_.Exception.Message)
            }
        }
        $hasCurrentPrimary = Test-TirionDogfoodCurrentVersion `
            -VersionLine $previousVersion -ReleaseVersion $metadata.version
        # The runtime manifest vouches for a generation's launcher; the
        # ownership record says which launcher this installer put there.
        if ($hasCurrentPrimary -and $null -ne $installedBundle -and
            -not (Test-TirionDogfoodRecordedLauncher -Destination $Destination)) {
            $installedBundle = $null
            Write-TirionDogfoodWarning $TirionDogfoodMismatchWarning
        }
        if ($Repair -and $hasCurrentPrimary -and $null -ne $installedBundle) {
            Write-TirionDogfoodStatus "Tirion $($metadata.version) is current; reinstalling it, as -Repair asks"
            $installedBundle = $null
        }
        $cliCurrent = $false
        if ($hasCurrentPrimary -and $null -ne $installedBundle -and
            ($TirionDogfoodWindowsArtifact -cne 'tirion-windows-arm64-msvc' -or
                (Test-TirionDogfoodArm64Images -Paths (@($binary) + @($installedBundle.Executables))))) {
            $missingBundleFiles = @($installedBundle.Executables | Where-Object {
                -not (Test-TirionDogfoodRegularFile -Path $_)
            })
            if ($missingBundleFiles.Count -eq 0 -and $installedBundle.Release -ceq $metadata.version) {
                $cliCurrent = $true
            } elseif ($missingBundleFiles.Count -gt 0) {
                Write-TirionDogfoodWarning $TirionDogfoodMismatchWarning `
                    -Detail ('missing ' + (@($missingBundleFiles | ForEach-Object { [IO.Path]::GetFileName($_) }) -join ', '))
            } else {
                Write-TirionDogfoodWarning $TirionDogfoodMismatchWarning -Detail "its runtime is Tirion $($installedBundle.Release)"
            }
        }

        if ($cliCurrent) {
            $current = @{}
            if (Test-TirionDogfoodNothingLeftToUpdate -Desktop $desktop -Outcome $current) {
                # The record and the terminal settings change under the
                # installation's update lock, as an update changes them, so
                # neither runs into the other.
                $currentLock = Enter-TirionDogfoodUpdateLock -Destination $Destination -Install
                $script:TirionDogfoodNewTerminalsFindTirion = $true
                try {
                    if ($EnvironmentUpdateChosen) {
                        Set-TirionDogfoodRecordedEnvironmentUpdate -Destination $Destination -Skip:$SkipEnvironmentUpdate
                    }
                    Complete-TirionDogfoodCurrentInstallation -Destination $Destination -HeadSha $headSha -Token $token `
                        -Temporary $temporary -ReleaseVersion $metadata.version -SkipEnvironmentUpdate:$SkipEnvironmentUpdate
                } finally {
                    Exit-TirionDogfoodUpdateLock -Lock $currentLock
                }
                Write-TirionDogfoodCurrentInstallation -Message $currentBuildMessage -PreviousVersion $previousVersion `
                    -Destination $Destination `
                    -ReleaseVersion $metadata.version -Outcome $current `
                    -ByPath:($SkipEnvironmentUpdate -or -not $script:TirionDogfoodNewTerminalsFindTirion)
                return
            }
        }

        # Everything else installs from a stage, as one update transaction the
        # staged build runs: an update of the installation in place, a current
        # CLI's stage reinstalling it, or a first install, into a folder with
        # no tirion.exe, with nothing to stop. The staged build tells which when
        # it places the stage, and its own start check there is the one check
        # that it starts.
        $stage = New-TirionDogfoodStageAssembly -Destination $Destination -Assembly $assembly
        $download = if ($release) {
            Save-TirionDogfoodPublicArchive -Release $public -Directory $artifactDir
        }
        Add-TirionDogfoodStagedCli -Stage $stage -Archive $download.Archive -Checksum $download.Checksum
        Add-TirionDogfoodStagedInstaller -Stage $stage -HeadSha $headSha -Token $token -Temporary $temporary
        $stagedApp = Add-TirionDogfoodStagedDesktop @desktop -Stage $stage
        # The choice to leave the terminal settings alone goes with the
        # stage, and the update writes it into the record it puts in place;
        # the record stays as it is until then.
        $digest = Invoke-TirionDogfoodStagePlacement -Assembly $stage -Temporary $temporary `
            -ReleaseVersion $metadata.version -HeadSha $headSha -CommitDate $commitDate -BuildStarted $buildStarted `
            -SkipEnvironmentUpdate:$SkipEnvironmentUpdate
        # The staged build moved the folder in place under its digest.
        $assembly.Owned = $false
        if ($stagedApp) {
            $elevatedSetup = Get-TirionDogfoodElevatedSetupWarning -Account (Get-TirionDogfoodRunAccount)
            if ($elevatedSetup) { Write-TirionDogfoodWarning $elevatedSetup -Kind app }
        }
        Invoke-TirionDogfoodHandOver -Destination $Destination -Digest $digest -ReleaseVersion $metadata.version `
            -QuitApp:$QuitApp
    } finally {
        Remove-TirionDogfoodStageAssembly -Destination $Destination -Assembly $assembly
        Remove-TirionDogfoodTree -Path $temporary -IfItCan
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    # A pasted command runs the installer in a child scope of the person's
    # session, and a script runs it in one of its caller's: each inherits the
    # caller's strict mode and preferences, under which a valid answer from
    # GitHub reads as an error, a change asks to be confirmed, or a removal
    # is only pretended. The installer sets PowerShell's defaults in its own
    # scope, which leaves the caller's session as it was; a script that
    # dot-sources it for its functions, as its tests do, keeps its own.
    Set-StrictMode -Off
    $WarningPreference = 'Continue'
    $VerbosePreference = 'SilentlyContinue'
    $DebugPreference = 'SilentlyContinue'
    $ProgressPreference = 'SilentlyContinue'
    $WhatIfPreference = $false
    $ConfirmPreference = 'High'
    $PSDefaultParameterValues = @{}
    # Constrained Language mode, which a policy such as AppLocker sets,
    # refuses the .NET calls an install makes, so the run stops before the
    # first one, in what that mode allows, having changed nothing. A driven
    # run gets its failed event in ASCII, which needs no encoder.
    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
        $refusal = "PowerShell runs this installer in $($ExecutionContext.SessionState.LanguageMode) mode, which a policy such as AppLocker sets and which refuses the calls it installs Tirion with; nothing changed. Run it from a PowerShell session in FullLanguage mode, or ask your IT department to allow it."
        $pasted = $MyInvocation.MyCommand.CommandType -ne 'ExternalScript'
        if (-not $pasted -and $MyInvocation.CommandOrigin -ne 'Runspace') { throw $refusal }
        if ($env:TIRION_DOGFOOD_DRIVER -and $env:TIRION_DOGFOOD_EVENTS_FILE) {
            try {
                Add-Content -LiteralPath $env:TIRION_DOGFOOD_EVENTS_FILE -Encoding Ascii `
                    -Value ('{"v":1,"event":"failed","kind":"installer","text":"' + $refusal + '"}')
            } catch {
                $null = $_
            }
        }
        Write-Host "$($script:TirionDogfoodLabel): $refusal" -ForegroundColor Red
        if ($pasted -and -not $env:TIRION_DOGFOOD_DRIVER) {
            $global:LASTEXITCODE = 1
            return
        }
        exit 1
    }
    $updateLock = $null
    try {
        Initialize-TirionDogfoodDriver -StageOnly:$StageOnly
        Assert-TirionDogfoodInstallSource
        Assert-TirionDogfoodArguments -Arguments $ExtraArguments -Command $MyInvocation.MyCommand
        if ($StageOnly -and ($Uninstall -or $DryRun)) {
            throw '-StageOnly stages an install; it cannot be used with -Uninstall or -DryRun.'
        }
        if ($AppOnly -and (-not $StageOnly -or $NoApp)) {
            throw (("Can't use -AppOnly, which only tirion update passes" + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin +
                    'run this command again without it'))
        }
        if ($PSBoundParameters.ContainsKey('Version') -and -not $Version) {
            throw ('Can''t use -Version without a version' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'give it one, such as -Version ' +
                ('0.2.0'))
        }
        Assert-TirionDogfoodVersionOptions -RequestedVersion $Version -Uninstall:$Uninstall
        if (($RemoveUserData -or $KeepUserData) -and -not $Uninstall) {
            throw ('Can''t use -RemoveUserData or -KeepUserData while installing' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'add -Uninstall to remove Tirion, or run it again without them')
        }
        if ($RemoveUserData -and $KeepUserData) {
            throw ('Can''t both keep and remove your saved data' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run it again with -KeepUserData to keep it, or with -RemoveUserData to delete it')
        }
        if ($DryRun -and $Uninstall) {
            throw ('Can''t preview an uninstall' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run it again without -DryRun to remove Tirion')
        }
        if ($Uninstall -and $App -and ($RemoveUserData -or $KeepUserData)) {
            throw ('Can''t use -RemoveUserData or -KeepUserData with -Uninstall -App, which removes Tirion Desktop alone' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run it again without them')
        }
        if ($Repair -and $Uninstall) {
            throw ('Can''t repair and remove Tirion at once' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run it again with -Repair to reinstall it, or with -Uninstall to remove it')
        }
        if ($Repair -and $DryRun) {
            throw ('Can''t repair Tirion in a preview' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run it again without -DryRun to repair it')
        }
        if ($App -and $NoApp) {
            throw ('Can''t use -App and -NoApp together' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run it again with -App to require Tirion Desktop, or with -NoApp to leave it out')
        }
        if ($Uninstall -and $NoApp) {
            throw ('Can''t use -NoApp with -Uninstall' + $TirionDogfoodJoin + 'nothing changed' + $TirionDogfoodJoin + 'run it again without -NoApp, or with -App to remove Tirion Desktop alone')
        }
        if (-not $Uninstall -and $script:TirionDogfoodRunMode -ceq 'pasted') { Assert-TirionDogfoodInstallAccount }
        # `tirion update install` names the folder of the copy it updates, so no
        # run installs a second copy elsewhere.
        if (-not $InstallDir) { $InstallDir = [Environment]::GetEnvironmentVariable('TIRION_DOGFOOD_INSTALL_DIR', 'Process') }
        if (-not $InstallDir) {
            if (-not $env:LOCALAPPDATA) { throw 'LOCALAPPDATA is required to choose the default install directory' }
            $InstallDir = Join-Path $env:LOCALAPPDATA 'Programs\tirion'
        }
        # .NET resolves relative paths against the process start directory, which
        # PowerShell's current location does not move; resolve against $PWD.
        $InstallDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InstallDir)
        $InstallDir = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\', '/')
        if (-not $DryRun -and -not $Uninstall) { Assert-TirionDogfoodWritableFolder -Path $InstallDir }
        if ($Uninstall) {
            # It holds the installation's update lock while it removes Tirion,
            # so no update starts in between, and holding it reads what the
            # update record says, once Tirion Desktop's uninstaller an earlier
            # run left running there ended.
            $updateLock = Enter-TirionDogfoodUpdateLock -Destination $InstallDir
            Wait-TirionDogfoodDesktopRemovalLeft -Destination $InstallDir -Unchanged 'nothing was removed'
            Assert-TirionDogfoodUninstallAllowed -Destination $InstallDir -DesktopOnly:$App
        } elseif (-not $DryRun) {
            # Nothing installs while Tirion Desktop's uninstaller an earlier run
            # left running there goes on.
            Wait-TirionDogfoodDesktopRemovalLeft -Destination $InstallDir
        }
        if ($Uninstall -and $App) {
            Uninstall-TirionDogfoodDesktop -Destination $InstallDir -QuitApp:$QuitApp
        } elseif ($Uninstall) {
            Uninstall-TirionDogfood -Destination $InstallDir `
                -SkipEnvironmentUpdate:$NoEnvironmentUpdate `
                -RemoveData:$RemoveUserData `
                -KeepData:$KeepUserData `
                -QuitApp:$QuitApp `
                -UpdateLock $updateLock
        } else {
            $script:TirionDogfoodHandOverExitCode = $null
            # An install takes the installation's choice where this run was
            # given none. An uninstall does not: it removes the settings an
            # earlier update saved all the same.
            $environmentChosen = $PSBoundParameters.ContainsKey('NoEnvironmentUpdate')
            $skipEnvironment = [bool]$NoEnvironmentUpdate -or
                (-not $environmentChosen -and (Test-TirionDogfoodRecordedWithoutEnvironmentUpdate -Destination $InstallDir))
            Install-TirionDogfood -Destination $InstallDir -SkipEnvironmentUpdate:$skipEnvironment `
                -EnvironmentUpdateChosen:$environmentChosen `
                -RequestedVersion $Version -DryRun:$DryRun -Repair:$Repair -App:$App -NoApp:$NoApp -QuitApp:$QuitApp `
                -AppOnly:$AppOnly
            # The staged build's install ran at this console and said how it
            # ended; its exit code is the run's.
            $handOverCode = $script:TirionDogfoodHandOverExitCode
            if (-not $DryRun -and -not $StageOnly -and -not $script:TirionDogfoodDriven -and
                ($null -eq $handOverCode -or $handOverCode -eq 0)) {
                Set-TirionDogfoodSessionEnvironment -Destination $InstallDir
                if (-not $skipEnvironment) { Remove-TirionDogfoodEnvironmentChangeLeft }
            }
            if ($null -ne $handOverCode -and $handOverCode -ne 0) {
                $pasted = $MyInvocation.MyCommand.CommandType -ne 'ExternalScript'
                $driven = $script:TirionDogfoodDriven -or [bool][Environment]::GetEnvironmentVariable('TIRION_DOGFOOD_DRIVER', 'Process')
                if ($pasted -and -not $driven -and -not (Test-TirionDogfoodCommandHost)) {
                    $global:LASTEXITCODE = $handOverCode
                    return
                }
                exit $handOverCode
            }
        }
    } catch {
        # A dry run's app part said its failure already, as its summary's
        # last line.
        $desktopFailed = $_.Exception.Data.Contains('TirionDogfoodDesktop')
        # The failure's own words, or, for an error PowerShell or .NET
        # raised, those of what the run was doing, with that error beside
        # them as its cause.
        $runFailure = Get-TirionDogfoodRunFailure -Exception $_.Exception -Uninstall:$Uninstall
        if (-not $desktopFailed) {
            $failure = [ordered]@{
                event = 'failed'
                kind = (Get-TirionDogfoodFailureKind -Exception $_.Exception)
                text = $runFailure.Text
            }
            if ($runFailure.Detail) { $failure['detail'] = $runFailure.Detail }
            Write-TirionDogfoodEvent $failure
        }
        # A person reads a failure as one line, without PowerShell's script
        # position: when they pasted the public command (a script block, which
        # PowerShell reports as a function for this advanced script) or typed
        # this file's path at their prompt. A script that runs this file keeps
        # the error to handle.
        $pasted = $MyInvocation.MyCommand.CommandType -ne 'ExternalScript'
        if (-not $pasted -and $MyInvocation.CommandOrigin -ne 'Runspace') { throw }
        if (-not $desktopFailed) {
            Write-TirionDogfoodFailure $runFailure.Text
            if ($runFailure.Detail) { Write-TirionDogfoodFailure "cause: $($runFailure.Detail)" }
        }
        # A run that stops here ends with 1, its own code, never one an
        # earlier program this session ran left in $LASTEXITCODE.
        $code = 1
        # `exit` in a pasted script block would close the person's shell. The
        # shell `tirion update install` starts runs this installer alone, and
        # its exit status is how the driver reads the outcome, as is the one
        # `powershell -Command` from cmd.exe starts.
        $driven = $script:TirionDogfoodDriven -or [bool][Environment]::GetEnvironmentVariable('TIRION_DOGFOOD_DRIVER', 'Process')
        if ($pasted -and -not $driven -and -not (Test-TirionDogfoodCommandHost)) { $global:LASTEXITCODE = $code; return }
        exit $code
    } finally {
        # The lock is let go with .NET's own call first: once the person
        # stopped the run, PowerShell may refuse to run a command of its own.
        if ($null -ne $updateLock -and $null -ne $updateLock.Stream) {
            $updateLock.Stream.Dispose()
            $updateLock.Stream = $null
        }
        Exit-TirionDogfoodUpdateLock -Lock $updateLock
    }
}
