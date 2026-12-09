<div align="center">

# Tirion

### Your agent, your models, your rules.

**Tirion is a free coding agent for your desktop and terminal.**

By Sonar, now in beta, with a desktop app, Tirion Desktop, and a terminal app, Tirion CLI.

[Website](https://tirioncode.com) · [Install](#install) · [Releases](https://github.com/tirioncode/tirion/releases) · [Discussions](https://github.com/tirioncode/tirion/discussions)

<img src=".github/assets/readme-desktop.gif" alt="Tirion Desktop, in a session named Shipping fee. A prompt is typed: Which function decides the shipping fee, and what calls it? The agent searches the code index three times and answers without reading a file: shippingFee decides it, at src/shipping/rates.ts:181; it is called by quoteOrder, at src/orders/quote.ts:90, and by placeOrder, at src/orders/checkout.ts:103. The Reports dock then opens on Savings: $0.03 spent and $0.17 saved, estimates. Shorter descriptions of the built-in tools saved $0.145 and code navigation $0.020." width="820">

<p><sub><strong>Tirion Desktop</strong>: a question about a codebase, answered from the code index at <code>file:line</code> with no file read, and the savings report shows what the session saved.</sub></p>

<img src=".github/assets/readme-terminal.gif" alt="The terminal app. The same prompt is typed: Which function decides the shipping fee, and what calls it? Tirion searches the function declarations, traces the callers of shippingFee and looks up placeOrder, then answers: shippingFee decides it, src/shipping/rates.ts:181; called by quoteOrder, src/orders/quote.ts:90, and by placeOrder, src/orders/checkout.ts:103. Then /cost saving is typed, and the report shows $0.03 spent and $0.17 saved, estimates: shorter descriptions of the built-in tools saved $0.145 and code navigation $0.020." width="820">

<p><sub><strong>Tirion CLI</strong>, on the same question. Both are a demo, played in the apps themselves by a scripted model.</sub></p>

</div>

---

This repository holds Tirion's releases and their installer. SonarSource
builds, signs, and publishes each release from its own source repository, so
this repository takes no pull requests. It welcomes your
[questions, ideas, and bug reports](#questions-ideas-and-problems).

## Install

One command installs Tirion CLI and Tirion Desktop on these systems:

| System | Processor |
| --- | --- |
| macOS | Apple silicon |
| Linux | x86_64 and ARM64 |
| Windows | x86_64, and ARM64 on Windows 11 or later |

On macOS or Linux:

```sh
curl -fsSL https://raw.githubusercontent.com/tirioncode/tirion/main/install.sh | sh
```

On Windows, in PowerShell opened without "Run as administrator":

```powershell
$installer = (iwr -UseBasicParsing -ErrorAction Stop 'https://raw.githubusercontent.com/tirioncode/tirion/main/install.ps1').Content; & ([scriptblock]::Create([string] $installer))
```

Then open a new terminal and run `tirion`. Where Tirion Desktop can't run,
such as on Linux without a graphical session, the installer says so and
installs Tirion CLI alone.

**Updates.** Tirion offers each new version itself: accept it in Tirion
Desktop, run `/update` in a session, or run `tirion update install` in a
shell. Running the install command again updates both apps too.

**Options.** They go after `sh -s --` on macOS and Linux, and at the end of
the PowerShell command on Windows:

```sh
curl -fsSL https://raw.githubusercontent.com/tirioncode/tirion/main/install.sh | sh -s -- --help
```

- `--help`, or `-Help` on Windows, lists the options.
- `--version 0.2.0`, or `-Version 0.2.0`, installs that version.
- `--uninstall`, or `-Uninstall`, removes Tirion.

## Documentation

The documentation is at [tirioncode.com/docs](https://tirioncode.com/docs/). Both apps
carry it too, so it matches the version you run and opens offline:

- In a shell, `tirion help` lists the topics and `tirion help <topic>` opens
  one, such as `tirion help install`.
- In a session, type `/help`, or ask a question after it.

## What Tirion sends to Sonar

By default, Tirion sends Sonar usage telemetry and session traces. A trace
holds an entire session: its prompts, answers, commands, files with their
content, and pictures. The secrets Tirion recognizes in text are masked, and
pictures go as they are. Turn both off with `[telemetry] enabled = false`
and `[traces] uploads_enabled = false` in your User settings. A feedback
note or a problem report goes only when you choose to send it.
`tirion help telemetry` says what each one carries.

## Questions, ideas, and problems

Tirion is in beta, and what you say here shapes it.

- **Ask a question, suggest an idea, or show what you made** in
  [Discussions](https://github.com/tirioncode/tirion/discussions).
- **Report a bug** in [Issues](https://github.com/tirioncode/tirion/issues),
  with the message you saw and the output of `tirion --version`. For a
  problem inside a session, run `/report` there first and choose **Send to
  maintainers**: the report reaches them without becoming public, and you
  get a report ID to quote in the issue.
- **Report a security problem** as [SECURITY.md](SECURITY.md) says, never in
  an issue or a discussion.

Issues and discussions are public, so leave out code, credentials, and
anything else private.

## How a download is checked

The installer checks a release before anything changes: the size and SHA-256
of every archive and package against the release's manifests, then
SonarSource's signature for your system. A download that fails a check
leaves an existing installation as it was.

<details>
<summary>The signature for each system, and how to check a download yourself</summary>

| System | Signature the installer checks |
| --- | --- |
| Linux | SonarSource's release key on the manifests and on every archive and package, which needs `gpg` or `gpgv`. |
| macOS | SonarSource's Developer ID on both apps, and the release key as on Linux where `gpg` or `gpgv` is installed. |
| Windows | SonarSource's Authenticode signature on each program and on Tirion Desktop's Setup. |

On Windows, and on macOS without `gpg` or `gpgv`, the installer doesn't check
the manifests' signatures: the Authenticode and Developer ID signatures hold
the programs to SonarSource. Each run also runs the release's own setup
script, `installer/install.sh` or `installer/install.ps1` from its tag here,
which no manifest names. Tirion's own updates check the manifests' signatures
on every platform.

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

The key's fingerprint is `679F 1EE9 2B19 609D E816 FDE8 1DB1 98F9 3525 EC1A`.

</details>

## License

Tirion is proprietary software of SonarSource Sàrl, made available free of
charge as a Preview Offering. Third-party components are licensed under their
own terms, listed in `LICENSE_THIRD_PARTY.txt`, which is distributed with
Tirion. [LICENSE](LICENSE) names the terms that govern your use of Tirion.
