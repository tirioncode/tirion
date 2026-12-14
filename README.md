<div align="center">

# Tirion

### Your agent, your models, your rules.

**Tirion is a free coding agent for your desktop and terminal.**

By Sonar, now in beta: Tirion Desktop and Tirion CLI use your own model provider, whose usual charges apply, or a local model.

[Website](https://tirioncode.com) · [Docs](https://tirioncode.com/docs/) · [Install](#install) · [Releases](https://github.com/tirioncode/tirion/releases) · [Changelog](https://tirioncode.com/changelog/) · [Discussions](https://github.com/tirioncode/tirion/discussions)

<img src=".github/assets/readme-desktop.gif" alt="Tirion Desktop, in a session named Shipping fee. A prompt is typed: Which function decides the shipping fee, and what calls it? The agent searches the code index three times and answers without reading a file: shippingFee decides it, at src/shipping/rates.ts:181; it is called by quoteOrder, at src/orders/quote.ts:90, and by placeOrder, at src/orders/checkout.ts:103. The Reports dock then opens on Savings: $0.03 spent and $0.17 saved, estimates. Shorter descriptions of the built-in tools saved $0.145 and code navigation $0.020." width="820">

<p><sub><strong>Tirion Desktop</strong>: a question about a codebase, answered from the code index at <code>file:line</code> with no file read, and the savings report shows what the session saved.</sub></p>

<img src=".github/assets/readme-terminal.gif" alt="Tirion CLI. The same question is typed and gets the same answer. Then /cost saving is typed, and the report shows $0.03 spent and $0.17 saved, estimates." width="820">

<p><sub><strong>Tirion CLI</strong>, on the same question. Both are a scripted demo, played in the apps themselves.</sub></p>

</div>

---

This repository holds Tirion's releases and their installer. Sonar develops
Tirion in a private repository, so a pull request can't be merged here. Your
[questions, ideas, and bug reports](#questions-ideas-and-problems) are
welcome.

## Install

Tirion CLI runs on these systems. One command installs it, and Tirion Desktop
where it can run:

| System | Processor |
| --- | --- |
| macOS | Apple silicon |
| Linux | x86_64 and ARM64 |
| Windows | x86_64, and ARM64 on Windows 11 or later |

On macOS, Tirion Desktop needs macOS 12 or later. On Linux, it needs a
graphical session and glibc 2.31 or later, and the installer needs `gpg` or
`gpgv`.
[Platform support](https://tirioncode.com/reference/getting-started/platforms/)
says what each system needs.

On macOS or Linux:

```sh
curl -fsSL https://raw.githubusercontent.com/tirioncode/tirion/main/install.sh | sh
```

On Windows, in PowerShell opened without "Run as administrator":

```powershell
$installer = (iwr -UseBasicParsing -ErrorAction Stop 'https://raw.githubusercontent.com/tirioncode/tirion/main/install.ps1').Content; & ([scriptblock]::Create([string] $installer))
```

Then open Tirion Desktop, which is named Tirion, from `~/Applications` on
macOS, the Start menu on Windows, or your application menu on Linux. For
Tirion CLI, open a new terminal and run `tirion`. Where Tirion Desktop can't
run, such as on Linux without a graphical session, the installer says so and
installs Tirion CLI alone.

**Updates.** Tirion offers each new version itself: accept it in Tirion
Desktop, run `/update` in a session, or run `tirion update install` in a
shell. Running the install command again updates Tirion too.

**Options.** They go after `sh -s --` on macOS and Linux, and at the end of
the PowerShell command on Windows:

```sh
curl -fsSL https://raw.githubusercontent.com/tirioncode/tirion/main/install.sh | sh -s -- --help
```

- `--help`, or `-Help` on Windows, lists the options.
- `--version 0.2.0`, or `-Version 0.2.0`, installs that version.
- `--uninstall`, or `-Uninstall`, removes Tirion.

## Documentation

The [guide](https://tirioncode.com/docs/) shows how to use Tirion, and the
[reference](https://tirioncode.com/reference/) has the detail of its
commands and settings. The reference is built from the help each app
carries, which matches the version you run and opens offline:

- In a shell, `tirion help` lists the topics and `tirion help <topic>` opens
  one, such as `tirion help install`.
- In a session, `/help` and `/help <topic>` do the same. By default, a
  question in your own words after `/help` is answered by your model, so it
  uses tokens.

## What Tirion sends to Sonar

Tirion can send Sonar two kinds of data. They are separate, and each has its
own switch on the Privacy and security page in Config.

**Usage data (telemetry) is on by default.** It is a summary of how Tirion
was used: counts of sessions, tools, models, features and commands, sent
under a random install ID, so installs can be counted without naming anyone.
It never holds your prompts, the model's answers, file contents, file or
repository names, shell commands or credentials. To turn it off, save this
in your User settings, `$TIRION_HOME/config/user-settings.toml`:

```toml
[telemetry]
enabled = false
```

**Session traces are off until you approve them.** A trace holds an entire
session: its prompts, answers, commands, files with their content, and
pictures. The secrets Tirion recognizes in text are masked, and pictures go
as they are. The Tirion maintainers use traces to fix issues and train their
own models. Tirion asks during setup, and at each launch until you answer,
and sends none unless you choose **Send traces**. To turn them off again:

```toml
[traces]
uploads_enabled = false
```

A feedback note or a problem report goes only when you choose to send it.
`tirion help telemetry` says what each one carries.

## Questions, ideas, and problems

Tirion is in beta, and what you say here shapes it.

- **Ask a question** in
  [Q&A](https://github.com/tirioncode/tirion/discussions/new?category=q-a).
- **Suggest an idea** in
  [Ideas](https://github.com/tirioncode/tirion/discussions/new?category=ideas).
- **Show what you made** in
  [Show and tell](https://github.com/tirioncode/tirion/discussions/new?category=show-and-tell).
- **Report a bug** in
  [Issues](https://github.com/tirioncode/tirion/issues/new/choose), with the
  message you saw and, where Tirion runs, the output of `tirion --version`.
  For a problem inside a session, you can also run `/report` there and, where
  it is offered, choose **Send to maintainers**: a report that was sent
  reaches them without becoming public, and Tirion then shows a report ID to
  quote in the issue.
- **Report a security problem** in private, as the
  [security policy](https://github.com/tirioncode/tirion/security/policy) says,
  never in an issue or a discussion.

Issues and discussions are public, so leave out private code, credentials,
and personal details.

## How a download is checked

The installer checks a release before it installs any of it: the size and
SHA-256 of every archive and package against the release's manifests, then
SonarSource's signature for your system. An archive or a package that fails
a check is not installed, and the installer stops, with what is installed
left as it is. The exception is Tirion Desktop's package where Tirion Desktop
is neither installed nor asked for: the installer says so, and installs or
updates Tirion CLI alone.

<details>
<summary>The signature for each system, and how to check a download yourself</summary>

| System | Signature the installer checks |
| --- | --- |
| Linux | SonarSource's release key on the manifests and on every archive and package, which needs `gpg` or `gpgv`. |
| macOS | SonarSource's Developer ID on both apps, and the release key as on Linux where `gpg` or `gpgv` is installed. |
| Windows | SonarSource's Authenticode signature on `tirion.exe`, on `tirion-sandbox-spawner.exe` and on Tirion Desktop's Setup. |

On Windows, and on macOS without `gpg` or `gpgv`, the installer doesn't check
the manifests' signatures: the Authenticode and Developer ID signatures hold
the programs to SonarSource. Each install also runs the release's own setup
script, `installer/install.sh` or `installer/install.ps1`: no manifest names
it, so it is trusted as this repository serves it at the release's tag.
Tirion's own updates check the manifests' signatures on every platform.

SonarSource replaces the subkey it signs with about twice a year. The
installer carries the key of each release's day, and still takes a release
that was signed before its subkey's expiry date once that date has passed.
Each release also carries the key it was signed with,
`tirion-release-key.pgp`, under the fingerprint below: to check by hand a
release an earlier subkey signed, import that file in place of
`sonarsource-public.key`.

To check a download yourself, each archive and package of a
[release](https://github.com/tirioncode/tirion/releases) has a `.sha256` file
and an `.asc` signature by SonarSource's release key, and each manifest,
`tirion-release-manifest.json` and `tirion-desktop-manifest.json`, has an
`.asc` signature by the same key:

```sh
curl -fsSLO https://binaries.sonarsource.com/sonarsource-public.key
gpg --import sonarsource-public.key
gpg --verify tirion-x86_64-unknown-linux-musl.tar.gz.asc tirion-x86_64-unknown-linux-musl.tar.gz
```

Take the download only if gpg says `Good signature` and prints the key's
fingerprint, `679F 1EE9 2B19 609D E816 FDE8 1DB1 98F9 3525 EC1A`, with or
without the spaces. Don't take it where gpg also says that the key or the
subkey has been revoked. Where it says `This key has expired`, as it does
of a release an earlier subkey signed, gpg has not checked that the
signature was made before that date: the installer checks it, so install
such a release with the installer.

</details>

## License

Tirion is proprietary software of SonarSource Sàrl, made available free of
charge as a Preview Offering. Third-party components are licensed under their
own terms, listed in `LICENSE_THIRD_PARTY.txt`, which is distributed with
Tirion. [LICENSE](LICENSE) names the terms that govern your use of Tirion.
