# Security policy

Tirion is Sonar's coding agent: a desktop app and a terminal app that work in
your repositories, on your computer. This page says how to report a security
problem in Tirion, what counts as one, which release gets the fix, and what
Tirion is built to protect.

## Report a vulnerability

Email [security@sonarsource.com](mailto:security@sonarsource.com). Your report
enters Sonar's vulnerability process: Sonar's security team acknowledges it,
guides you through the next steps and asks for more information if it needs
any. Name Tirion and the version `tirion --version` prints, your operating
system, and the steps, files or commands that show the problem. Please send
text, not PDF, Office or executable files.

You can also report privately on GitHub: open the **Security** tab of
[tirioncode/tirion](https://github.com/tirioncode/tirion), Tirion's public
home, and choose **Report a vulnerability**.

Please keep the problem private until Sonar has released a fix and agreed to
its disclosure, as Sonar's
[Responsible Vulnerability Disclosure](https://community.sonarsource.com/t/responsible-vulnerability-disclosure/9317)
guide describes. Sonar has no bug bounty program.

For a problem in a third-party library Tirion uses, tell its maintainers too.

## Other problems

For a problem that is not a security issue, open an issue at
<https://github.com/tirioncode/tirion/issues>. Issues are public, so leave
out code, credentials, and anything else private. For a problem inside a
session, run `/report` there first and choose **Send to maintainers**: the
report reaches them without becoming public, and you get a report ID to
quote in the issue.

## What is in scope

A security problem is one where Tirion does something its own controls or
help say it prevents. For example:

- a shell command escaping the operating-system sandbox Tirion ran it in;
- an action that runs without the approval your access level and rules
  require, or an approval card that shows something other than what runs;
- content the agent reads, such as a file, a web page or a tool's result,
  leading Tirion to take an action you did not approve;
- a Tirion installer or update installing something other than a build
  Sonar published;
- a credential leaving your computer, or reaching a command, program or log
  that Tirion says it keeps it from;
- Tirion sending Sonar data its help does not describe, or sending it after
  you turned that off.

These are not vulnerabilities in Tirion:

- a behavior its help lists as a deliberate limit (see the security model
  below);
- what you run yourself, such as a `!` shell command or a command in a
  session whose sandbox you turned off;
- anything done by someone who can already edit your Tirion settings, or by
  software already running as your user account outside Tirion's sandbox;
- a problem in a model provider, MCP server or other service you connect
  Tirion to; report it to that service's owner.

## Supported versions

Security fixes ship in a new Tirion release. Only the latest release is
supported, so update to it to get a fix.

## Security model

- **No Tirion account.** You bring your own model provider: an API key, a
  subscription sign-in or a local model. Requests go from your computer
  straight to that provider, with no Sonar server in between.
- **Credentials stay on your computer,** in files in Tirion's home folder
  that only your user account can read and, where the operating system's
  sandbox can enforce it, that the commands the agent runs cannot read.
- **Consent and confinement are separate layers.** Your access level
  (Manual, Workspace, Auto, or Full where it is turned on) and your rules
  decide which actions run unasked and which ask you first. An
  operating-system sandbox limits what an approved shell command can write
  and, where the system supports it, which network it can use. Allowing more
  never widens the sandbox, and turning the sandbox off never removes a
  question.
- **They defend against** an agent that is mistaken, or misled by what it
  read, doing more than you approved: writing outside your workspace,
  reading credential stores, sending data over the network, changing Git
  metadata or gaining higher privileges. **They deliberately do not defend
  against** you at the keyboard, anyone who can already edit your Tirion
  settings, ordinary work in your workspace that your access level lets run
  unasked, or what an approved program does as it runs beyond what the
  sandbox confines.
- **Documented limits** are in Tirion's built-in help, which
  [the README](README.md#documentation) says how to open:
  `tirion help permissions` in a shell, or `/help permissions` in a session,
  covers the system floor, the permission limits and the sandbox's limits.
- **What is sent to Sonar:** by default, usage telemetry and session traces,
  which hold entire sessions: prompts, answers, commands, files and their
  content, with the secrets Tirion recognizes in text masked. Turn both off
  with `[telemetry] enabled = false` and `[traces] uploads_enabled = false` in
  your User settings, or for one launch with `TIRION_DISABLE_TELEMETRY=1` and
  `TIRION_DISABLE_TRACE_UPLOADS=1`. A feedback note or problem report is sent
  only when you choose to send one, after Tirion shows you what goes.
  `tirion help telemetry` and `tirion help feedback` in a shell, or
  `/help telemetry` and `/help feedback` in a session, say what each carries.
