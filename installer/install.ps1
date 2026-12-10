# Copyright (C) SonarSource Sàrl
# For more information, see https://sonarsource.com/legal/
# mailto:info AT sonarsource DOT com

# tirion-installer-contract: 2

<#
Tirion's setup helper for Windows, which the top-level installer runs from a
release's tag. To install, update or remove Tirion, or to see the options,
run the install.ps1 at the root of github.com/tirioncode/tirion instead,
with -Help or -Uninstall at its end where you want one; it installs Tirion
CLI and Tirion Desktop:
  $installer = (iwr -UseBasicParsing -ErrorAction Stop 'https://raw.githubusercontent.com/tirioncode/tirion/main/install.ps1').Content; & ([scriptblock]::Create([string] $installer))

Once a release's files are in place, this helper finishes the setup for
the account that runs it, with no administrator rights: it puts
the CLI's folder first on the user PATH new terminals read (-NoPathUpdate
leaves the PATH alone), saves the user variables -UserEnvironment names, and
records the update channel -Channel names in Tirion's settings.

Run by hand, it installs Tirion CLI alone, into %LOCALAPPDATA%\Programs\tirion
or the folder -InstallDir names, and sets it up the same way. Unless
-ArchivePath names a zip, it downloads the one for this machine and its
.sha256 from github.com/tirioncode/tirion's releases, the newest or the one
whose full version -ReleaseVersion names, all four numbers of it, such as
0.2.0.952. Before anything changes, the zip is held to its
.sha256, and tirion.exe and tirion-sandbox-spawner.exe each to a valid,
timestamped Authenticode signature by SonarSource; -AllowUnsigned skips that
signature check, for a build that has none, such as a pull request's or a
branch's. The top-level installer's -Uninstall doesn't remove what this
helper installed by hand into a new folder, as it holds no record of it:
delete that folder and its entry in your user PATH yourself.

For maintainers: the rest of this comment is how the file works.

The root installer: install a verified Tirion Windows release archive into a
folder, then take the steps the installation owns beyond its files: its
folder first on the PATH new terminals read, the saved variables
-UserEnvironment names (NAME=value), the update channel -Channel names, and a
word on what the background service runs. None of those steps can undo the
installation: one that fails is a warning that says how to finish it by hand.

The installers run it. scripts/install-dogfood.ps1, the dogfood installer and,
in its release mode, the public installer people paste, stages the copy of
the build it installs, a promoted commit's or a public release's, which the
public home serves on each release's tag at installer/install.ps1, and the
update runs that copy once the new build is in place
(Complete-TirionInstallation).

A run by hand with no -ArchivePath is a person's own install of Tirion CLI
alone: it records the release channel where neither -Channel nor
TIRION_INSTALL_CHANNEL names one, and refuses a folder whose installer record
names Tirion Desktop, which moves with the command line, so such a folder
takes the install command above. A run that names an archive does neither.
Every option is given by its name: an argument none takes is refused before
anything changes.

The marker line above names the contract a calling installer, such as the
dogfood installer, reads without running this file: contract 2 adds
-Channel, -UserEnvironment, -EventsFile, where progress events go as
crates/asc-core/src/update_progress.rs reads them, and
Complete-TirionInstallation, which a script that dot-sources this file runs on
an installation already in place. TIRION_INSTALL_CHANNEL, TIRION_INSTALL_ENV (one
entry a line) and TIRION_INSTALL_EVENTS_FILE stand in for the parameters a
caller does not pass. -NoServiceNote leaves the word on the background
service to a caller that restarts the service itself right after.
#>

[CmdletBinding(PositionalBinding = $false)]
param(
    [string] $ArchivePath,
    [string] $ChecksumPath,
    [string] $InstallDir,
    [string] $ReleaseVersion,
    [switch] $NoPathUpdate,
    [switch] $AllowUnsigned,
    [switch] $AllowDowngrade,
    [switch] $Repair,
    [switch] $UpdaterJson,
    [string] $Channel,
    [string[]] $UserEnvironment,
    [string] $EventsFile,
    [switch] $NoServiceNote,
    # Every argument none of the options above takes, which the run refuses
    # before anything changes (Assert-TirionArguments). No option takes an
    # argument by its position, so a stray word or path is never read as the
    # archive to install.
    [Parameter(ValueFromRemainingArguments = $true)] $ExtraArguments
)
$ErrorActionPreference = 'Stop'

# The contract the marker line at the top names.
$TirionInstallerContract = 2
# The one subject a release build's Authenticode signature names, the
# windowsSigner of release-targets.json, for the command line as for the app.
# Azure Artifact Signing gives SonarSource a new certificate every few days, so
# the signer is held to the subject a chain Windows trusts vouches for, never
# to one certificate's thumbprint.
$TirionWindowsSigner = 'CN="SonarSource US, Inc.", O="SonarSource US, Inc.", L=Austin, S=Texas, C=US'
# The public home the release workflow publishes each release to, the
# publicHome of release-targets.json, where a run with no -ArchivePath takes
# its release from, where a person reports a problem, and its install
# command, which installs Tirion CLI and Tirion Desktop.
$TirionReleaseRepository = 'tirioncode/tirion'
$TirionIssues = 'https://github.com/tirioncode/tirion/issues'
$TirionInstallCommand = '$installer = (iwr -UseBasicParsing -ErrorAction Stop ''https://raw.githubusercontent.com/tirioncode/tirion/main/install.ps1'').Content; & ([scriptblock]::Create([string] $installer))'
# The way on where an install failed for no reason it can tell, or a check
# failed that another download should pass: try again, and report what fails
# again.
$TirionReportAgain = ', and if it fails again, report it at ' + $TirionIssues
# Where the saved environment of new terminals lives: the system's, which
# Windows puts first in a new process, then the user's.
$TirionUserEnvironmentKey = 'HKCU:\Environment'
$TirionMachineEnvironmentKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
# The separator Tirion's words put between what happened and what to do.
$TirionJoin = ' ' + [char]0x00B7 + ' '
# Windows holds an environment variable's value to 32,766 characters, and its
# Environment Variables dialog edits values of up to 2,047.
$TirionPathLimit = 32766
$TirionPathDialogLimit = 2047
# The typographic characters this installer's words, and the updater's, can
# hold: the join's middle dot, dashes, quotes, the ellipsis, arrows, check
# marks, bullets, box drawing and blocks.
$TirionTypography = '[\u00A0\u00B7\u00D7\u2010-\u2015\u2018-\u201F\u2022\u2026\u202F\u2190-\u2193\u21D2\u2500-\u259F\u25CF\u26A0\u2713-\u2718]'
# Whether the console shows those as they are meant: $null until a line is
# first written.
$script:TirionAsciiConsole = $null

# Whether this console can show only ASCII as it is meant: its output
# encoding is not UTF-8, or Windows PowerShell writes to a redirected stream,
# which a reader decodes with a code page of its own.
function Test-TirionAsciiConsole {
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
function ConvertTo-TirionAscii {
    param([AllowNull()][AllowEmptyString()][string] $Text)
    if (-not $Text) { return $Text }
    return [regex]::Replace($Text, $TirionTypography, {
        param($symbol)
        $code = [int][char]$symbol.Value
        if ($code -eq 0x00A0 -or $code -eq 0x202F) { return ' ' }
        if ($code -eq 0x00D7) { return 'x' }
        if ($code -eq 0x2026) { return '...' }
        if ($code -ge 0x2018 -and $code -le 0x201B) { return "'" }
        if ($code -ge 0x201C -and $code -le 0x201F) { return '"' }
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
function Format-TirionConsoleText {
    param([AllowNull()][AllowEmptyString()][string] $Text)
    if ($null -eq $script:TirionAsciiConsole) { $script:TirionAsciiConsole = Test-TirionAsciiConsole }
    if ($script:TirionAsciiConsole) { return (ConvertTo-TirionAscii $Text) }
    return $Text
}

function Get-TirionWindowsImages {
    @('tirion.exe', 'tirion-sandbox-spawner.exe')
}

function Test-TirionReleaseVersion {
    param([AllowNull()][string] $Version)
    $Version -match '^v?[0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9]+)?(?:-[A-Za-z0-9.+-]+)?$'
}

function Test-TirionPathEntry {
    param([AllowNull()][string] $PathValue, [string] $Directory)
    $expected = [Environment]::ExpandEnvironmentVariables($Directory.Trim().Trim('"')).TrimEnd('\', '/')
    foreach ($entry in @($PathValue -split ';')) {
        $normalized = [Environment]::ExpandEnvironmentVariables($entry.Trim().Trim('"')).TrimEnd('\', '/')
        if ([string]::Equals($normalized, $expected, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# $PathValue with $Directory as its first entry, and none of its other
# spellings after. Every other entry stays as written, an empty one and a
# separator at the end among them, so the uninstall, which takes out the
# entries that name $Directory, keeps them too.
function Get-TirionPathFirst {
    param([AllowNull()][string] $PathValue, [Parameter(Mandatory = $true)][string] $Directory)
    if (-not $PathValue) { return $Directory }
    $remaining = @()
    foreach ($entry in @($PathValue -split ';')) {
        if ($entry.Trim() -and (Test-TirionPathEntry $entry.Trim() $Directory)) { continue }
        $remaining += $entry
    }
    return (@($Directory) + $remaining) -join ';'
}

# A failure of the install in its own words, $Message, with what PowerShell
# or .NET said as its $Cause, which the failure line names on a line of its
# own (Write-TirionInstallFailure).
function New-TirionInstallFailure {
    param([Parameter(Mandatory = $true)][string] $Message, [string] $Cause)
    $failure = [InvalidOperationException]::new($Message)
    $failure.Data['TirionInstallWorded'] = $true
    if ($Cause) { $failure.Data['TirionInstallCause'] = $Cause }
    return $failure
}

# The failure an error of the install, $ErrorRecord, ends the run with: the
# installer's own words where it worded it, else the one sentence of a
# failed install, which changed nothing, with what PowerShell or .NET said as
# its cause.
function ConvertTo-TirionInstallFailure {
    param([Parameter(Mandatory = $true)][Management.Automation.ErrorRecord] $ErrorRecord)
    $exception = $ErrorRecord.Exception
    if ($exception.Data.Contains('TirionInstallWorded') -or
        ($exception -is [Management.Automation.RuntimeException] -and $exception.WasThrownFromThrowStatement)) {
        return $exception
    }
    return (New-TirionInstallFailure -Message ("Couldn't install Tirion" + $TirionJoin + 'nothing changed' + $TirionJoin + 'run this command again' +
        $TirionReportAgain) -Cause (ConvertTo-TirionInstallReason $exception.Message))
}

# The SHA-256 of the archive at $Archive, held to the one entry the checksum
# file at $Checksum names it with; a checksum file of another shape or of
# another archive, or an archive that does not match it, is downloaded
# again, as nothing changed.
function Get-TirionArchiveHash {
    param([string] $Archive, [string] $Checksum)
    $name = [IO.Path]::GetFileName($Archive)
    $checksumName = [IO.Path]::GetFileName($Checksum)
    $unchanged = $TirionJoin + 'nothing changed' + $TirionJoin
    $again = 'download the release zip and its .sha256 file again, then run this command again'
    $lines = @([IO.File]::ReadAllLines($Checksum) | Where-Object { $_.Trim() })
    if ($lines.Count -ne 1 -or $lines[0] -notmatch '^([a-fA-F0-9]{64})\s+\*?(.+)$') {
        throw (New-TirionInstallFailure -Message ("Couldn't check $name" + $TirionJoin + "$checksumName holds no one SHA-256 naming it" + $unchanged + $again))
    }
    $expectedHash = $Matches[1]
    if ($Matches[2] -cne $name) {
        throw (New-TirionInstallFailure -Message ("Couldn't check $name" + $TirionJoin + "$checksumName names another archive" + $unchanged +
            "download the .sha256 file of $name, then run this command again"))
    }
    $actualHash = (Get-FileHash -LiteralPath $Archive -Algorithm SHA256).Hash
    if ($actualHash -ne $expectedHash) {
        throw (New-TirionInstallFailure -Message ("Couldn't verify $name" + $TirionJoin + "its SHA-256 isn't the one $checksumName names" + $unchanged + $again) `
            -Cause "expected SHA-256 $($expectedHash.ToLowerInvariant()), got $($actualHash.ToLowerInvariant())")
    }
    return $actualHash
}

# The release archive this machine runs: x86-64 or, from Windows 11, ARM64.
# The registry says the machine's processor even to a PowerShell that runs
# emulated, as scripts/install-dogfood.ps1 reads it.
function Get-TirionReleaseArchiveName {
    param([AllowNull()][string] $Registered, [AllowNull()][string] $Process, [int] $WindowsBuild)
    $machine = if (-not [string]::IsNullOrWhiteSpace($Registered)) { $Registered.Trim() } else { [string]$Process }
    switch ($machine.ToUpperInvariant()) {
        'ARM64' {
            if ($WindowsBuild -lt 22000) {
                throw (New-TirionInstallFailure -Message ("Can't install Tirion on ARM64 before Windows 11" + $TirionJoin + 'nothing changed' + $TirionJoin + 'its ARM64 version runs on Windows 11 and later'))
            }
            return 'tirion-aarch64-pc-windows-msvc.zip'
        }
        { $_ -in @('AMD64', 'X86_64') } { return 'tirion-x86_64-pc-windows-msvc.zip' }
        default {
            throw (New-TirionInstallFailure -Message ("Can't install Tirion on this processor ($machine)" + $TirionJoin + 'nothing changed' + $TirionJoin + 'Tirion runs on x86-64 and ARM64'))
        }
    }
}

# Refuses a person's own install into $InstallDir where the installers'
# record there names Tirion Desktop, which they installed beside the command
# line: this run installs the command line alone, and the app moves with it,
# so the install command, which installs both, is the way on. Any other
# record stays as it is, for the next update to rewrite.
function Assert-TirionNoDogfoodDesktop {
    param([string] $InstallDir)
    $record = Join-Path $InstallDir '.tirion-dogfood-install'
    if (-not (Test-Path -LiteralPath $record -PathType Leaf)) { return }
    $lines = @(Get-Content -LiteralPath $record -Encoding UTF8)
    if ($lines.Count -eq 0 -or -not ([string]$lines[0]).StartsWith('# Managed by scripts/install-dogfood.', [StringComparison]::Ordinal)) { return }
    if (-not @($lines | Where-Object { $_ -cmatch '\Atirion-desktop-path=.' })) { return }
    throw (New-TirionInstallFailure -Message ("Couldn't install Tirion in $InstallDir" + $TirionJoin +
        'Tirion Desktop is part of the installation there, and this installer installs Tirion CLI alone' + $TirionJoin +
        'nothing changed' + $TirionJoin + "run the install command instead, which updates both: $TirionInstallCommand"))
}

# Refuses a run given $Arguments, those none of this installer's options
# took, by the first of them, as the install command refuses one. An option
# written as the POSIX installer writes it, such as --install-dir, is told
# the parameter of $Command, this run's installer, that PowerShell takes for
# it.
function Assert-TirionArguments {
    param([AllowNull()][object[]] $Arguments, [Management.Automation.CommandInfo] $Command)
    if ($null -eq $Arguments -or $Arguments.Count -eq 0) { return }
    $first = [string]$Arguments[0]
    $wayOn = 'give each option by its name, such as -InstallDir PATH'
    if ($first -cmatch '\A--([A-Za-z][A-Za-z-]*)(?:=|\z)') {
        $letters = $Matches[1].Replace('-', '')
        foreach ($option in @($Command.Parameters.Keys)) {
            if ($option -ieq $letters -and $option -cne 'ExtraArguments') { $wayOn = "run it with -$option instead" }
        }
    }
    throw (New-TirionInstallFailure -Message ("Can't run the installer with $first, which it doesn't take" + $TirionJoin + 'nothing changed' + $TirionJoin + $wayOn))
}

# The tag of the public home's newest release.
function Get-TirionLatestReleaseTag {
    [string](Invoke-RestMethod -UseBasicParsing -Uri "https://api.github.com/repos/$TirionReleaseRepository/releases/latest" `
            -Headers @{ Accept = 'application/vnd.github+json' }).tag_name
}

# Saves the file the public home serves at $Uri as $Path.
function Save-TirionReleaseFile {
    param([string] $Uri, [string] $Path)
    Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $Path
}

# Downloads the release zip this machine runs and its .sha256 into $Folder,
# from the public home: the newest release, or the one $Version names. It
# changes nothing of the installation, and returns the zip's path (Zip) and
# the release's tag (Tag).
function Save-TirionReleaseArchive {
    param([string] $Folder, [string] $Version)
    # Windows PowerShell 5.1 draws Invoke-WebRequest's progress so often that
    # it slows a large download many times over.
    $ProgressPreference = 'SilentlyContinue'
    $registered = $null
    try {
        $registered = (Get-ItemProperty -ErrorAction Stop -Name PROCESSOR_ARCHITECTURE `
            -LiteralPath $TirionMachineEnvironmentKey).PROCESSOR_ARCHITECTURE
    } catch {
        $registered = $null
    }
    $process = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    $archive = Get-TirionReleaseArchiveName -Registered $registered -Process $process -WindowsBuild ([Environment]::OSVersion.Version.Build)
    $again = $TirionJoin + 'nothing changed' + $TirionJoin + 'check your connection, then run this command again'
    $releases = "https://github.com/$TirionReleaseRepository/releases"
    try {
        # Windows PowerShell 5.1 on an older .NET offers TLS 1.2 only when asked.
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $tag = if ($Version) { 'v' + ($Version -replace '^v', '') } else { Get-TirionLatestReleaseTag }
        if (-not $tag) { throw "no release at $releases" }
        $zip = Join-Path $Folder $archive
        Save-TirionReleaseFile -Uri "$releases/download/$tag/$archive" -Path $zip
        Save-TirionReleaseFile -Uri "$releases/download/$tag/$archive.sha256" -Path ($zip + '.sha256')
    } catch {
        throw (New-TirionInstallFailure -Message ("Couldn't download Tirion from $releases" + $again) -Cause $_.Exception.Message)
    }
    return [pscustomobject]@{ Zip = $zip; Tag = $tag }
}

# Holds the staged executable at $Path to a valid, timestamped Authenticode
# signature by SonarSource's signer, throwing the refusal that names it.
function Assert-TirionImageSignature {
    param([string] $Path, [string] $Image, [string] $ArchiveName, [string] $Again)
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    # A signature another download still fails is the release's to fix.
    if ($signature.Status -ne 'Valid' -or -not $signature.TimeStamperCertificate) {
        throw (New-TirionInstallFailure -Message ("Couldn't verify the signature of $Image" + $Again + $TirionReportAgain))
    }
    $signer = if ($signature.SignerCertificate) { [string]$signature.SignerCertificate.Subject } else { '' }
    if ($signer -cne $TirionWindowsSigner) {
        throw (New-TirionInstallFailure -Message ("Couldn't install Tirion from $ArchiveName, as $Image isn't signed by SonarSource" + $Again +
            $TirionReportAgain) -Cause "signed by $signer")
    }
}

# Checks that the unpacked archive $ArchiveName holds every image, and with
# -VerifySignature that each carries a valid timestamped signature by
# $TirionWindowsSigner; one that does not is downloaded again, as nothing
# changed.
function Test-TirionStagedImages {
    param([string] $Stage, [string] $ArchiveName, [switch] $VerifySignature)
    $again = $TirionJoin + 'nothing changed' + $TirionJoin + 'download the release zip again, then run this command again'
    foreach ($image in Get-TirionWindowsImages) {
        $path = Join-Path $Stage $image
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw (New-TirionInstallFailure -Message ("Couldn't find $image in $ArchiveName" + $again))
        }
        if ($VerifySignature) {
            Assert-TirionImageSignature -Path $path -Image $image -ArchiveName $ArchiveName -Again $again
        }
    }
}

function Test-TirionArchiveSharingViolation {
    param([Exception] $Exception)
    while ($null -ne $Exception) {
        if (($Exception -is [IO.IOException] -or $Exception -is [UnauthorizedAccessException]) -and
            ($Exception.HResult -band 0xffff) -in @(5, 32, 33, 1224)) {
            return $true
        }
        $Exception = $Exception.InnerException
    }
    return $false
}

# Tells the person that the install waits for another program to let go of
# $Description, and how to stop the wait. The line goes to the host, never
# into the output of the operation that waits.
function Show-TirionArchiveWait {
    param([string] $Description)
    Write-Host (Format-TirionConsoleText ("Waiting for another program to let go of $Description" + $TirionJoin + 'Ctrl+C stops waiting'))
}

# Runs $Operation, which unpacks, moves or removes files of the install or
# opens its lock, and tries it again every 250 milliseconds while Windows
# refuses it because another program holds $Description, as a scanner holds
# a file just unpacked, for as long as that lasts: the program letting go,
# or the person's Ctrl+C, ends the wait, never a clock or a count of tries.
# The wait is said once, at the first refusal. Any other failure is the
# operation's own, at once.
function Invoke-TirionArchiveFileOperation {
    param([scriptblock] $Operation, [string] $Description)
    $told = $false
    while ($true) {
        try {
            return (& $Operation)
        } catch {
            if (-not (Test-TirionArchiveSharingViolation -Exception $_.Exception)) { throw }
            if (-not $told) {
                Show-TirionArchiveWait -Description $Description
                $told = $true
            }
            Start-Sleep -Milliseconds 250
        }
    }
}

function Remove-TirionArchiveStage {
    [CmdletBinding()]
    param([string] $Stage)
    if (-not (Test-Path -LiteralPath $Stage)) { return }
    try {
        Invoke-TirionArchiveFileOperation -Description "the temporary folder $Stage" -Operation {
            Remove-Item -LiteralPath $Stage -Recurse -Force -ErrorAction Stop
        }
    } catch {
        # A scanner can retain a finished updater. Cleanup must preserve the
        # installation result while identifying the private directory left behind.
        Write-Warning "Could not remove temporary installer directory $Stage`: $($_.Exception.Message)"
    }
}

function Expand-TirionArchive {
    param([string] $Archive, [string] $Destination)
    # Replay extraction only within this install's private directory. A scan
    # of a new image must not force another download or a new staging path.
    # An archive that does not unpack is downloaded again, as nothing changed.
    try {
        Invoke-TirionArchiveFileOperation -Description 'the unpacked files' -Operation {
            Expand-Archive -LiteralPath $Archive -DestinationPath $Destination `
                -Force -ErrorAction Stop
        }
    } catch {
        throw (New-TirionInstallFailure -Message ("Couldn't unpack $([IO.Path]::GetFileName($Archive))" + $TirionJoin + 'nothing changed' +
            $TirionJoin + 'download the release zip again, then run this command again') -Cause (ConvertTo-TirionInstallReason $_.Exception.Message))
    }
}

function Move-TirionArchiveStage {
    param([string] $Stage, [string] $Destination)
    # Windows refuses to rename a directory while a scanner still holds a file
    # in it. Windows PowerShell's Move-Item reports that refusal without the
    # Win32 code the retry recognizes; Directory.Move keeps it. .NET resolves
    # relative paths against the process directory, not the PowerShell
    # location, so PowerShell resolves both paths first.
    $source = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Stage)
    $target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
    Invoke-TirionArchiveFileOperation -Description 'the unpacked files' -Operation {
        try {
            [IO.Directory]::Move($source, $target)
        } catch [Management.Automation.MethodInvocationException] {
            # The file-system failure is the message, not PowerShell's call wrapper.
            throw $_.Exception.InnerException
        }
    }
}

function Install-TirionStagedArchive {
    param([string] $Stage, [string] $Destination, [string] $Archive, [string] $Version, [string] $ActualHash,
        [switch] $AllowDowngrade, [switch] $Repair, [switch] $UpdaterJson)
    if (-not (Test-Path -LiteralPath $Destination)) {
        Move-TirionArchiveStage -Stage $Stage -Destination $Destination
        return
    }
    $installed = Join-Path $Destination 'tirion.exe'
    if (-not (Test-Path -LiteralPath $installed -PathType Leaf)) {
        # The incoming updater can prove and restore a launcher preserved by
        # an interrupted swap. A pointer permits inspection, not forced repair.
        if (-not $Repair -and -not (Test-Path -LiteralPath (Join-Path $Destination '.tirion.exe.active.json') -PathType Leaf)) {
            throw "The existing destination is not a Tirion install: $Destination"
        }
    }
    if (-not (Test-TirionReleaseVersion $Version)) {
        throw 'Use tirion update install for an existing installation, or pass -ReleaseVersion matching the verified archive.'
    }
    # The verified release owns installation, so updater fixes can reach a
    # copy whose installed updater cannot complete the upgrade itself.
    $updater = Join-Path $Stage 'tirion.exe'
    $arguments = @('update', 'install', '--archive', $Archive, '--release-version', $Version.TrimStart('v'),
        '--sha256', $ActualHash, '--install-target', $installed)
    if ($UpdaterJson) { $arguments += '--json' }
    if ($AllowDowngrade) { $arguments += '--allow-downgrade' }
    if ($Repair) { $arguments += '--repair-installation' }
    $previousTelemetry = [Environment]::GetEnvironmentVariable('TIRION_DISABLE_TELEMETRY', 'Process')
    $previousUpdateCheck = [Environment]::GetEnvironmentVariable('TIRION_DISABLE_UPDATE_CHECK', 'Process')
    try {
        # An offline staged updater must not migrate telemetry state or poll a
        # release feed before its installation has committed.
        $env:TIRION_DISABLE_TELEMETRY = '1'
        $env:TIRION_DISABLE_UPDATE_CHECK = '1'
        & $updater @arguments
    } finally {
        if ($null -eq $previousTelemetry) {
            [Environment]::SetEnvironmentVariable('TIRION_DISABLE_TELEMETRY', [NullString]::Value, 'Process')
        } else {
            [Environment]::SetEnvironmentVariable('TIRION_DISABLE_TELEMETRY', $previousTelemetry, 'Process')
        }
        if ($null -eq $previousUpdateCheck) {
            [Environment]::SetEnvironmentVariable('TIRION_DISABLE_UPDATE_CHECK', [NullString]::Value, 'Process')
        } else {
            [Environment]::SetEnvironmentVariable('TIRION_DISABLE_UPDATE_CHECK', $previousUpdateCheck, 'Process')
        }
    }
    if ($LASTEXITCODE -ne 0) {
        # The updater has said why on stderr, with what to do; this line only
        # closes the installer's own account, and its code is the updater's.
        $script:TirionUpdaterExitCode = $LASTEXITCODE
        throw "Tirion was not updated: the verified updater stopped with exit code $LASTEXITCODE. Its message above says why and what to do."
    }
}

# What an install says where the file it creates in $Folder to try that
# folder could not be made, by what Windows answered, $Cause, with a step
# that works for that cause: a full disk or quota frees space, a
# write-protected disk and any refusal it cannot tell are left for another
# folder, a drive or share that went away comes back, and an access refusal
# is made writable.
function Get-TirionWriteRefusal {
    param([Parameter(Mandatory = $true)][string] $Folder, [Parameter(Mandatory = $true)][Exception] $Cause)
    $reason = ConvertTo-TirionInstallReason $Cause.Message
    $code = if ($Cause -is [UnauthorizedAccessException]) { 5 } else { $Cause.HResult -band 0xffff }
    $unchanged = $TirionJoin + 'nothing changed' + $TirionJoin
    $words = if ($code -in @(39, 112)) {
        "Can't create files in $Folder" + $TirionJoin + 'its disk is full' + $unchanged + 'free disk space, then run this command again'
    } elseif ($code -eq 1295) {
        "Can't create files in $Folder" + $TirionJoin + 'your disk quota is used up' + $unchanged + 'free disk space, then run this command again'
    } elseif ($code -eq 19) {
        "Can't create files in $Folder" + $TirionJoin + 'its disk is write-protected' + $unchanged + 'choose another folder with -InstallDir'
    } elseif ($code -in @(3, 21, 53, 64, 67)) {
        "Can't reach $Folder" + $unchanged + 'check that its drive or share is available, then run this command again'
    } elseif ($code -eq 5) {
        "Can't create files in $Folder" + $unchanged + "make $Folder writable for your account, then run this command again"
    } else {
        "Can't create files in $Folder" + $unchanged + 'choose another folder with -InstallDir'
    }
    return (New-TirionInstallFailure -Message $words -Cause $reason)
}

# Fails, before anything changes, when this user can't create files in
# $Folder or, for a folder still to make, in the nearest folder above it
# that is there (Get-TirionWriteRefusal).
function Assert-TirionWritableFolder {
    param([Parameter(Mandatory = $true)][string] $Folder, [Parameter(Mandatory = $true)][string] $Destination)
    $existing = $Folder
    while ($existing -and -not (Test-Path -LiteralPath $existing -PathType Container)) {
        $above = Split-Path -Parent $existing
        if (-not $above -or $above -eq $existing) { $existing = $null; break }
        $existing = $above
    }
    if (-not $existing) {
        throw "Can't reach $Folder or a folder above it, so Tirion can't be installed in $Destination; nothing changed. Check that its drive or share is available, or choose another folder with -InstallDir."
    }
    $probe = Join-Path $existing ('.tirion-write-check-' + [guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::Open($probe, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None).Dispose()
    } catch {
        $cause = $_.Exception
        if ($cause -is [Management.Automation.MethodInvocationException] -and $null -ne $cause.InnerException) { $cause = $cause.InnerException }
        throw (Get-TirionWriteRefusal -Folder $existing -Cause $cause)
    } finally {
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
    }
}

function Write-TirionInstallFailure {
    param([string] $Message, [string] $Cause)
    [Console]::Error.WriteLine((Format-TirionConsoleText $Message))
    if ($Cause) { [Console]::Error.WriteLine((Format-TirionConsoleText "cause: $Cause")) }
}

function Install-TirionArchive {
    param([string] $Archive, [string] $Checksum, [string] $Destination, [switch] $VerifySignature, [string] $Version,
        [switch] $AllowDowngrade, [switch] $Repair, [switch] $UpdaterJson)
    # A path that names no file is said as it was given.
    if (-not (Test-Path -LiteralPath $Archive -PathType Leaf)) {
        throw (New-TirionInstallFailure -Message ("Can't find $Archive" + $TirionJoin + 'nothing changed' + $TirionJoin +
            'give -ArchivePath the path of the release zip you downloaded'))
    }
    if (-not (Test-Path -LiteralPath $Checksum -PathType Leaf)) {
        throw (New-TirionInstallFailure -Message ("Can't find $Checksum" + $TirionJoin + 'nothing changed' + $TirionJoin +
            'download the .sha256 file of the release zip beside it, or give its path with -ChecksumPath'))
    }
    $Archive = (Resolve-Path -LiteralPath $Archive).Path
    $Checksum = (Resolve-Path -LiteralPath $Checksum).Path
    $Destination = [IO.Path]::GetFullPath($Destination).TrimEnd('\', '/')
    $actualHash = Get-TirionArchiveHash -Archive $Archive -Checksum $Checksum
    $parent = Split-Path -Parent $Destination
    Assert-TirionWritableFolder -Folder $parent -Destination $Destination
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    $stage = Join-Path $parent ('.tirion-install-' + [guid]::NewGuid())
    $lockPath = Join-Path $parent ('.' + (Split-Path -Leaf $Destination) + '.install.lock')
    $lock = Invoke-TirionArchiveFileOperation -Description "the install lock at $lockPath" -Operation {
        [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    }
    try {
        New-Item -ItemType Directory -Path $stage | Out-Null
        Expand-TirionArchive -Archive $Archive -Destination $stage
        Test-TirionStagedImages -Stage $stage -ArchiveName ([IO.Path]::GetFileName($Archive)) -VerifySignature:$VerifySignature
        Install-TirionStagedArchive -Stage $stage -Destination $Destination -Archive $Archive -Version $Version -ActualHash $actualHash `
            -AllowDowngrade:$AllowDowngrade -Repair:$Repair -UpdaterJson:$UpdaterJson
    } finally {
        try { Remove-TirionArchiveStage -Stage $stage } finally { $lock.Dispose() }
    }
}

# Whether $Path names the same file from every folder and drive: on Windows a
# drive with its root (C:\...) or a share (\\server\share\...), never a path
# below the current drive's root (\events) or one relative to a drive's
# current folder (C:events).
function Test-TirionFullPath {
    param([AllowEmptyString()][string] $Path)
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { return [IO.Path]::IsPathRooted($Path) }
    return $Path -match '\A([A-Za-z]:[\\/]|[\\/]{2}[^\\/])'
}

# Appends one progress event to the file -EventsFile names, as
# asc_core::update_progress reads it: a JSON object on a line of its own,
# with its format in "v", its kind in "event", and only the fields that have
# a value. An event that cannot be written leaves the installation as it is.
function Write-TirionInstallEvent {
    param([string] $EventsFile, [Parameter(Mandatory = $true)][Collections.Specialized.OrderedDictionary] $Fields)
    if (-not $EventsFile) { return }
    $line = [ordered]@{ v = 1 }
    foreach ($name in @($Fields.Keys)) {
        $value = $Fields[$name]
        if ($null -eq $value -or ($value -is [string] -and -not $value)) { continue }
        if ($value -is [bool]) {
            $line[$name] = [bool]$value
        } elseif ($value -is [int] -or $value -is [long]) {
            $line[$name] = [long]$value
        } else {
            $line[$name] = [string]$value
        }
    }
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $line -Compress) + "`n")
        $stream = [IO.File]::Open($EventsFile, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    } catch {
        return
    }
}

# A warning, also reported to -EventsFile as one of its $Kind.
function Write-TirionInstallWarning {
    param([Parameter(Mandatory = $true)][string] $Kind, [Parameter(Mandatory = $true)][string] $Text, [string] $EventsFile)
    Write-Warning (Format-TirionConsoleText $Text)
    Write-TirionInstallEvent -EventsFile $EventsFile -Fields ([ordered]@{ event = 'warning'; kind = $Kind; text = $Text })
}

# A failure's message as the reason a warning gives.
function ConvertTo-TirionInstallReason {
    param([AllowNull()][AllowEmptyString()][string] $Message)
    $reason = ([string]$Message -replace '\s+', ' ').Trim().TrimEnd('.')
    if (-not $reason) { return 'it stopped without saying why' }
    return $reason
}

# Announces a change to the saved environment, which a direct registry
# write does not: removing an unset variable through SetEnvironmentVariable
# broadcasts it, so programs started afterwards read the new environment.
function Send-TirionEnvironmentChange {
    [Environment]::SetEnvironmentVariable('TIRION_INSTALL_ENVIRONMENT_REFRESH', [NullString]::Value, 'User')
}

# The saved user PATH as the registry holds it, normally REG_EXPAND_SZ with
# entries such as %USERPROFILE%\bin, and its kind. Reading it expanded and
# writing it back as SetEnvironmentVariable does would freeze every such
# entry at its current value.
function Get-TirionRawUserPath {
    $kind = [Microsoft.Win32.RegistryValueKind]::ExpandString
    $key = Get-Item -LiteralPath $TirionUserEnvironmentKey -ErrorAction SilentlyContinue
    if (-not $key) { return [pscustomobject]@{ Value = $null; Kind = $kind } }
    $value = $key.GetValue('Path', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    if ($null -eq $value) { return [pscustomobject]@{ Value = $null; Kind = $kind } }
    return [pscustomobject]@{ Value = [string]$value; Kind = $key.GetValueKind('Path') }
}

# Saves the user PATH in the kind it had, and leaves it alone when nothing
# changes.
function Set-TirionRawUserPath {
    param([AllowNull()][AllowEmptyString()][string] $Value, [Parameter(Mandatory = $true)] $Previous)
    if ([string]::Equals($Value, [string]$Previous.Value, [StringComparison]::Ordinal)) { return }
    if (-not (Test-Path -LiteralPath $TirionUserEnvironmentKey)) {
        New-Item -Path $TirionUserEnvironmentKey -Force | Out-Null
    }
    New-ItemProperty -LiteralPath $TirionUserEnvironmentKey -Name 'Path' -Value $Value `
        -PropertyType $Previous.Kind -Force | Out-Null
    Send-TirionEnvironmentChange
}

# How long the PATH a new terminal gets would be with $UserPath saved: the
# system Path, then the user's, each with its variables expanded.
function Get-TirionNewTerminalPathLength {
    param([AllowNull()][AllowEmptyString()][string] $UserPath)
    $machine = ''
    $machineKey = Get-Item -LiteralPath $TirionMachineEnvironmentKey -ErrorAction SilentlyContinue
    if ($machineKey) {
        $machine = [string]$machineKey.GetValue('Path', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    }
    $parts = @(@($machine, $UserPath) | Where-Object { $_ } | ForEach-Object {
        [Environment]::ExpandEnvironmentVariables($_).Trim(';')
    } | Where-Object { $_ })
    return ($parts -join ';').Length
}

# How to put $Directory first on a user Path of $Length characters by hand:
# in the Environment Variables dialog, which edits values of up to 2,047
# characters, else in the registry.
function Get-TirionPathHandSteps {
    param([Parameter(Mandatory = $true)][string] $Directory, [int] $Length)
    if ($Length -gt $TirionPathDialogLimit) {
        return "To finish by hand, open regedit at HKEY_CURRENT_USER\Environment, put $Directory first in Path, then open a new terminal."
    }
    return "To finish by hand, run rundll32 sysdm.cpl,EditEnvironmentVariables, put $Directory first in Path, then open a new terminal."
}

# Puts $Directory first on this process's PATH and on the saved user PATH,
# keeping the saved value's other entries, their spelling and its kind. A
# PATH that would outgrow what Windows holds is never cut short: it stays as
# it was, and a warning says what to do.
function Set-TirionUserPath {
    param([Parameter(Mandatory = $true)][string] $Directory, [string] $EventsFile)
    $current = Get-TirionPathFirst -PathValue $env:Path -Directory $Directory
    if ($current.Length -le $TirionPathLimit) {
        $env:Path = $current
    } else {
        Write-TirionInstallWarning -Kind path -EventsFile $EventsFile -Text (
            "This terminal's PATH is too long to take $Directory; run $Directory\tirion.exe here, or open a new terminal.")
    }
    $length = 0
    try {
        $userPath = Get-TirionRawUserPath
        $value = Get-TirionPathFirst -PathValue $userPath.Value -Directory $Directory
        $length = [Math]::Max($value.Length, ([string]$userPath.Value).Length)
        # Only a PATH the folder makes longer can pass the limit by it.
        $grows = $value.Length -gt ([string]$userPath.Value).Length
        $reach = [Math]::Max($value.Length, (Get-TirionNewTerminalPathLength -UserPath $value))
        if ($grows -and $reach -gt $TirionPathLimit) {
            $script:TirionShellSetupLeft = $true
            Write-TirionInstallWarning -Kind path -EventsFile $EventsFile -Text (
                "Couldn't put $Directory on PATH for new terminals: their PATH would be $reach characters, more than the $TirionPathLimit Windows holds, so your user Path was left as it was. " +
                "Remove entries you no longer need from Path in regedit, at HKEY_CURRENT_USER\Environment, then run the installer again, or run $Directory\tirion.exe.")
            return
        }
        Set-TirionRawUserPath -Previous $userPath -Value $value
        if ($value.Length -gt $TirionPathDialogLimit -and ([string]$userPath.Value).Length -le $TirionPathDialogLimit) {
            Write-TirionInstallWarning -Kind path -EventsFile $EventsFile -Text (
                "Your user Path is now $($value.Length) characters, more than the $TirionPathDialogLimit the Environment Variables dialog edits. " +
                'It works as it is; edit it from now on in regedit, at HKEY_CURRENT_USER\Environment.')
        }
    } catch {
        $script:TirionShellSetupLeft = $true
        Write-TirionInstallWarning -Kind path -EventsFile $EventsFile -Text (
            "Couldn't put $Directory on PATH for new terminals: $(ConvertTo-TirionInstallReason $_.Exception.Message). " +
            (Get-TirionPathHandSteps -Directory $Directory -Length $length))
    }
}

# Refuses a -UserEnvironment entry that is not NAME=value with a variable
# name and a value on one line, and one that would set PATH, which the
# installer saves itself.
function Assert-TirionUserEnvironment {
    param([AllowNull()][AllowEmptyCollection()][string[]] $Entries)
    foreach ($entry in @($Entries | Where-Object { $null -ne $_ })) {
        if ($entry -cnotmatch '\A([A-Za-z_][A-Za-z0-9_]*)=([^\r\n\x00]+)\z') {
            throw "-UserEnvironment takes NAME=value entries with the value on one line: $entry"
        }
        if ($Matches[1] -ieq 'Path' -or $Matches[1] -ieq 'PATHEXT') {
            throw "-UserEnvironment cannot set $($Matches[1]); the installer puts its folder on PATH itself."
        }
    }
}

# Sets one NAME=value entry in this process and, unless $ProcessOnly, saves
# it for new terminals.
function Set-TirionUserVariable {
    param([Parameter(Mandatory = $true)][string] $Entry, [switch] $ProcessOnly, [string] $EventsFile)
    $separator = $Entry.IndexOf('=')
    $name = $Entry.Substring(0, $separator)
    $value = $Entry.Substring($separator + 1)
    [Environment]::SetEnvironmentVariable($name, $value, 'Process')
    if ($ProcessOnly) { return }
    try {
        if (-not (Test-Path -LiteralPath $TirionUserEnvironmentKey)) {
            New-Item -Path $TirionUserEnvironmentKey -Force | Out-Null
        }
        $current = (Get-Item -LiteralPath $TirionUserEnvironmentKey).GetValue(
            $name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        if ($current -is [string] -and $current -ceq $value) { return }
        New-ItemProperty -LiteralPath $TirionUserEnvironmentKey -Name $name -Value $value -PropertyType String -Force | Out-Null
        Send-TirionEnvironmentChange
    } catch {
        $script:TirionShellSetupLeft = $true
        Write-TirionInstallWarning -Kind path -EventsFile $EventsFile -Text (
            "Couldn't save $name for new terminals: $(ConvertTo-TirionInstallReason $_.Exception.Message). " +
            "To finish by hand, run rundll32 sysdm.cpl,EditEnvironmentVariables, add $name with the value $value, then open a new terminal.")
    }
}

# The tirion a new terminal starts, from the first folder on the saved system
# PATH, then the saved user PATH, that holds one Windows runs: its path, its
# folder and which PATH named it; $null when none does.
function Find-TirionNewTerminalCommand {
    $machine = $null
    $machineKey = Get-Item -LiteralPath $TirionMachineEnvironmentKey -ErrorAction SilentlyContinue
    if ($machineKey) {
        $machine = $machineKey.GetValue('Path', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    }
    $extensions = @(([string]$env:PATHEXT) -split ';' | Where-Object { $_ })
    if ($extensions.Count -eq 0) { $extensions = @('.COM', '.EXE', '.BAT', '.CMD') }
    foreach ($scope in @(
        [pscustomobject]@{ Name = 'system'; Value = [string]$machine },
        [pscustomobject]@{ Name = 'user'; Value = [string](Get-TirionRawUserPath).Value }
    )) {
        foreach ($entry in @($scope.Value -split ';')) {
            $folder = [Environment]::ExpandEnvironmentVariables($entry.Trim().Trim('"'))
            if (-not $folder -or -not [IO.Path]::IsPathRooted($folder)) { continue }
            foreach ($extension in $extensions) {
                $candidate = Join-Path $folder ('tirion' + $extension.ToLowerInvariant())
                if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                    return [pscustomobject]@{ Path = $candidate; Folder = $folder; Scope = $scope.Name }
                }
            }
        }
    }
    return $null
}

# Says when another tirion comes before the installed one: in new terminals,
# which read the system PATH first, where a bare tirion then starts the other
# one, so new terminals lack this installation as they lack a Path that could
# not be saved; or else in this one.
function Write-TirionEarlierCommandWarning {
    param([Parameter(Mandatory = $true)][string] $Directory, [string] $EventsFile)
    try {
        $found = Find-TirionNewTerminalCommand
        if ($null -ne $found -and -not (Test-TirionPathEntry $found.Folder $Directory)) {
            $script:TirionShellSetupLeft = $true
            Write-TirionInstallWarning -Kind path -EventsFile $EventsFile -Text (
                "New terminals start $($found.Path) from the $($found.Scope) PATH, not $Directory\tirion.exe. " +
                "Remove that folder from the $($found.Scope) PATH, or run $Directory\tirion.exe directly.")
            return
        }
        $resolved = Get-Command tirion -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($resolved -and -not [string]::Equals($resolved.Source, (Join-Path $Directory 'tirion.exe'), [StringComparison]::OrdinalIgnoreCase)) {
            Write-TirionInstallWarning -Kind path -EventsFile $EventsFile -Text "This terminal runs $($resolved.Source) for tirion. Put $Directory before its folder on PATH, or run $Directory\tirion.exe directly."
        }
    } catch {
        return
    }
}

# Runs the installed tirion with update checks and telemetry off: its exit
# code and output, waited for however long the program takes to end and to
# let go of its output, never on a clock. The person's Ctrl+C ends the wait
# and the program.
function Invoke-TirionInstalledCommand {
    param([Parameter(Mandatory = $true)][string] $Binary, [string[]] $Arguments)
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $Binary
    # Windows PowerShell's ProcessStartInfo takes one command line, quoted
    # as the C runtime splits it.
    $start.Arguments = @($Arguments | ForEach-Object {
        '"' + [regex]::Replace([regex]::Replace($_, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1') + '"'
    }) -join ' '
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $start.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
    $start.EnvironmentVariables['TIRION_DISABLE_TELEMETRY'] = '1'
    $start.EnvironmentVariables['TIRION_DISABLE_UPDATE_CHECK'] = '1'
    $process = [Diagnostics.Process]::Start($start)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        # Each wait goes in short spans, between which Ctrl+C reaches this
        # run.
        while (-not $process.WaitForExit(250)) { }
        foreach ($read in @($stdout, $stderr)) {
            while (-not ([IAsyncResult]$read).AsyncWaitHandle.WaitOne(250)) { }
        }
        return [pscustomobject]@{
            ExitCode = $process.ExitCode
            Stdout = $stdout.GetAwaiter().GetResult()
            Stderr = $stderr.GetAwaiter().GetResult()
        }
    } finally {
        if (-not $process.HasExited) {
            try { $process.Kill() } catch { $null = $_ }
        }
        $process.Dispose()
    }
}

# Records the update channel the installed tirion follows, through its own
# `tirion update channel`.
function Set-TirionInstallChannel {
    param([Parameter(Mandatory = $true)][string] $Binary, [Parameter(Mandatory = $true)][string] $Channel, [string] $EventsFile)
    try {
        Write-TirionInstallEvent -EventsFile $EventsFile -Fields ([ordered]@{ event = 'step'; id = 'channel'; text = "Setting the update channel to $Channel" })
        $result = Invoke-TirionInstalledCommand -Binary $Binary -Arguments @('update', 'channel', $Channel, '--json')
        if ($result.ExitCode -eq 0) { return }
    } catch {
        $null = $_
    }
    Write-TirionInstallWarning -Kind channel -EventsFile $EventsFile -Text ("Couldn't set the update channel to $Channel" + $TirionJoin + "run tirion update channel $Channel")
}

# The running background service as the installed tirion reports it, or $null
# when none runs.
function Get-TirionServiceStatus {
    param([Parameter(Mandatory = $true)][string] $Binary)
    $result = Invoke-TirionInstalledCommand -Binary $Binary -Arguments @('service', 'status', '--json')
    if ($result.ExitCode -ne 0) { throw "tirion service status exited with code $($result.ExitCode)" }
    $status = $result.Stdout | ConvertFrom-Json
    if ($null -eq $status -or $status.command -cne 'service.status' -or $null -eq $status.data -or $status.data.running -isnot [bool]) {
        throw 'tirion service status gave an unexpected answer'
    }
    if (-not $status.data.running) { return $null }
    return $status.data
}

# What the service runs against the installed release $Release: none
# (not_running), that build (switched), an older build with no session
# working in it, which steps aside by itself (switches_when_idle), an older
# build with work, or whose build does not count it (runs_old), or a newer
# build (newer).
function Get-TirionServiceState {
    param($Service, [Parameter(Mandatory = $true)][string] $Release)
    if ($null -eq $Service) { return 'not_running' }
    $running = [string]$Service.version
    if ($running -ceq $Release) { return 'switched' }
    try {
        if ([version]($running.Split('+')[0]) -gt [version]($Release.Split('+')[0])) { return 'newer' }
    } catch {
        return 'runs_old'
    }
    $property = $Service.PSObject.Properties['working']
    if ($null -ne $property -and ($property.Value -is [int] -or $property.Value -is [long]) -and $property.Value -eq 0) {
        return 'switches_when_idle'
    }
    return 'runs_old'
}

# Says what the background service runs once the new build is in place, as
# one look at it finds it. It asks nothing, stops nothing and waits for
# nothing.
function Write-TirionServiceNote {
    param([Parameter(Mandatory = $true)][string] $Binary, [string] $EventsFile)
    try {
        $version = Invoke-TirionInstalledCommand -Binary $Binary -Arguments @('--version')
        $line = ([string]$version.Stdout).Trim()
        $prefix = 'tirion '
        if ($version.ExitCode -ne 0 -or -not $line.StartsWith($prefix, [StringComparison]::Ordinal)) { return }
        $release = $line.Substring($prefix.Length)
        $service = Get-TirionServiceStatus -Binary $Binary
        $state = Get-TirionServiceState -Service $service -Release $release
    } catch {
        Write-TirionInstallWarning -Kind service -EventsFile $EventsFile -Text "Couldn't check the background service; tirion service status shows what it runs."
        return
    }
    $report = [ordered]@{ event = 'service'; state = $state }
    if ($null -ne $service) {
        $report['release'] = [string]$service.version
        if ($service.pid -is [int] -or $service.pid -is [long]) { $report['pid'] = $service.pid }
        $working = $service.PSObject.Properties['working']
        if ($null -ne $working -and ($working.Value -is [int] -or $working.Value -is [long])) { $report['working'] = $working.Value }
    }
    switch ($state) {
        'switches_when_idle' { Write-Host "The background service still runs Tirion $($service.version) and switches to $release by itself." }
        'runs_old' { Write-Host "The background service still runs Tirion $($service.version) for its work in progress; it switches to $release when that work ends, or tirion service restart switches it now." }
        'newer' {
            Write-Host "The background service runs Tirion $($service.version), newer than this installation, and was left running."
            return
        }
    }
    Write-TirionInstallEvent -EventsFile $EventsFile -Fields $report
}

# What an installation owns beyond its files, once they are in place: its
# folder first on PATH, the saved variables $UserEnvironment names, a word
# when another tirion comes first, the update channel $Channel names, and what
# the background service runs. -NoPathUpdate leaves the saved environment as
# it is. Nothing here can undo the installation: a step that fails is a
# warning. A script that dot-sources this file runs it on an installation in
# place, and finds $script:TirionShellSetupLeft true once it ends where new
# terminals lack what it saves, a Path or a variable it could not save, or
# start another tirion first, which its warning names with the steps by hand:
# an update owes the setup then, tries it again later, and names the command
# line by its path meanwhile.
function Complete-TirionInstallation {
    param(
        [Parameter(Mandatory = $true)][string] $InstallDir,
        [string] $Channel,
        [AllowNull()][AllowEmptyCollection()][string[]] $UserEnvironment,
        [string] $EventsFile,
        [switch] $NoPathUpdate,
        # The caller restarts the service itself right after, so nothing
        # waits for it to step aside or says how to switch it.
        [switch] $NoServiceNote
    )
    Assert-TirionUserEnvironment -Entries $UserEnvironment
    $script:TirionShellSetupLeft = $false
    $directory = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InstallDir)).TrimEnd('\', '/')
    $binary = Join-Path $directory 'tirion.exe'
    if (-not $NoPathUpdate) { Set-TirionUserPath -Directory $directory -EventsFile $EventsFile }
    foreach ($entry in @($UserEnvironment | Where-Object { $_ })) {
        Set-TirionUserVariable -Entry $entry -ProcessOnly:$NoPathUpdate -EventsFile $EventsFile
    }
    Write-TirionEarlierCommandWarning -Directory $directory -EventsFile $EventsFile
    if ($Channel) { Set-TirionInstallChannel -Binary $binary -Channel $Channel -EventsFile $EventsFile }
    if (-not $NoServiceNote) { Write-TirionServiceNote -Binary $binary -EventsFile $EventsFile }
}

if ($MyInvocation.InvocationName -ne '.') {
    # Constrained Language mode, which a policy such as AppLocker sets,
    # refuses the .NET calls an install makes, so the run stops before the
    # first one, in what that mode allows, having changed nothing.
    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
        $refusal = "PowerShell runs this installer in $($ExecutionContext.SessionState.LanguageMode) mode, which a policy such as AppLocker sets and which refuses the calls it installs Tirion with; nothing changed. Run it from a PowerShell session in FullLanguage mode, or ask your IT department to allow it."
        if ($MyInvocation.CommandOrigin -ne 'Runspace') { throw $refusal }
        Write-Host $refusal -ForegroundColor Red
        exit 1
    }
    $download = $null
    try {
        Assert-TirionArguments -Arguments $ExtraArguments -Command $MyInvocation.MyCommand
        if (-not $InstallDir) { $InstallDir = Join-Path $env:LOCALAPPDATA 'Programs\tirion' }
        # A run with no -ArchivePath is a person's own install from the
        # official releases: it moves the installation to the release channel
        # where nothing names a channel, and leaves one that holds Tirion
        # Desktop as it is, before anything downloads.
        $person = -not $ArchivePath
        if ($person) { Assert-TirionNoDogfoodDesktop -InstallDir $InstallDir }
        if (-not $ArchivePath) {
            $download = Join-Path ([IO.Path]::GetTempPath()) ('tirion-release-' + [guid]::NewGuid())
            New-Item -ItemType Directory -Path $download | Out-Null
            $saved = Save-TirionReleaseArchive -Folder $download -Version $ReleaseVersion
            $ArchivePath = $saved.Zip
            # The release the download took is the one an existing
            # installation is updated to, as -ReleaseVersion names one.
            if (-not $ReleaseVersion) { $ReleaseVersion = $saved.Tag }
        }
        if (-not $ChecksumPath) { $ChecksumPath = $ArchivePath + '.sha256' }
        if (-not $PSBoundParameters.ContainsKey('Channel')) { $Channel = $env:TIRION_INSTALL_CHANNEL }
        if ($person -and -not $PSBoundParameters.ContainsKey('Channel') -and $null -eq $env:TIRION_INSTALL_CHANNEL) {
            $Channel = 'release'
        }
        if (-not $PSBoundParameters.ContainsKey('EventsFile')) { $EventsFile = $env:TIRION_INSTALL_EVENTS_FILE }
        if (-not $PSBoundParameters.ContainsKey('UserEnvironment') -and $env:TIRION_INSTALL_ENV) {
            $UserEnvironment = @($env:TIRION_INSTALL_ENV -split '\r?\n' | Where-Object { $_ })
        }
        # What the steps after the install take is checked before the
        # install, so a mistyped option changes nothing.
        if ($Channel -and $Channel -cnotmatch '\A[a-z][a-z0-9-]*\z') {
            throw "-Channel takes the name of an update channel, such as release: $Channel"
        }
        if ($EventsFile -and -not (Test-TirionFullPath $EventsFile)) {
            throw "-EventsFile takes a full path: $EventsFile"
        }
        Assert-TirionUserEnvironment -Entries $UserEnvironment
        # Until the install ends nothing of the installation changed: an
        # error the installer did not word itself is said as a failed
        # install, with that error as its cause.
        try {
            Install-TirionArchive -Archive $ArchivePath -Checksum $ChecksumPath -Destination $InstallDir -VerifySignature:(-not $AllowUnsigned) -Version $ReleaseVersion `
                -AllowDowngrade:$AllowDowngrade -Repair:$Repair -UpdaterJson:$UpdaterJson
        } catch {
            throw (ConvertTo-TirionInstallFailure -ErrorRecord $_)
        }
        Write-Host "Installed Tirion CLI in $InstallDir. Open a new terminal to use it."
        Complete-TirionInstallation -InstallDir $InstallDir -Channel $Channel -UserEnvironment $UserEnvironment `
            -EventsFile $EventsFile -NoPathUpdate:$NoPathUpdate -NoServiceNote:$NoServiceNote
    } catch {
        # A script that runs this installer, such as the installers' tests,
        # keeps the error to handle. A person who typed it at their prompt
        # reads the failure as one line, without PowerShell's script position,
        # and the exit code is the updater's when the updater stopped it.
        if ($MyInvocation.CommandOrigin -ne 'Runspace') { throw }
        # The verified updater said its own outcome, in its words, which
        # stay the one outcome of the run, with its exit code.
        if ($script:TirionUpdaterExitCode) { exit $script:TirionUpdaterExitCode }
        Write-TirionInstallFailure -Message $_.Exception.Message -Cause ([string]$_.Exception.Data['TirionInstallCause'])
        exit 1
    } finally {
        if ($download) { Remove-Item -LiteralPath $download -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
