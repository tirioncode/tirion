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

You can also
[report it privately on GitHub](https://github.com/tirioncode/tirion/security/advisories/new),
at Tirion's public home.

Please keep the problem private until Sonar has released a fix and agreed to
its disclosure, as Sonar's
[Responsible Vulnerability Disclosure](https://community.sonarsource.com/t/responsible-vulnerability-disclosure/9317)
guide describes. Sonar has no bug bounty program.

For a problem in a third-party library Tirion uses, tell its maintainers too.

## Other problems

For a bug that is not a security problem,
[open a bug report](https://github.com/tirioncode/tirion/issues/new/choose).
Issues are public, so leave out private code, credentials, and personal
details. For a problem inside a session, you can also run `/report` there
and, where it is offered, choose **Send to maintainers**: a report that was
sent reaches them without becoming public, and Tirion then shows a report ID
to quote in the issue.

For help using Tirion,
[ask in Q&A](https://github.com/tirioncode/tirion/discussions/new?category=q-a).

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
- a credential reaching anything other than the provider or service it
  belongs to, or a command, program or log that Tirion says it keeps it
  from;
- Tirion sending Sonar data its help does not describe, or sending it after
  you turned that off.

These are not vulnerabilities in Tirion:

- a behavior its help lists as a deliberate limit (see the
  [security model](#security-model));
- what you run yourself, such as a `!` shell command;
- anything done by someone who can already edit your Tirion settings, or by
  software already running as your user account outside Tirion's sandbox;
- a problem in a model provider, MCP server or other service you connect
  Tirion to; report it to that service's owner.

## Supported versions

Security fixes ship in a new Tirion release. Only the
[latest release](https://github.com/tirioncode/tirion/releases/latest) is
supported, so update to it to get a fix.

## Security model

- **No Tirion account.** You bring your own model provider: an API key, a
  subscription sign-in or a local model. Requests go from your computer
  straight to that provider, with no Sonar server in between.
- **Credentials you save in Tirion are kept on your computer,** in files in
  Tirion's home folder that no other user of your computer is given access
  to and, where the operating system's sandbox can enforce it, that the
  commands the agent runs cannot read. Tirion sends a credential only to the
  provider or service it belongs to.
- **Consent and confinement are separate layers.** Your access level
  (Manual, Workspace, Auto, or Full where it is turned on) and your rules
  decide which actions run unasked and which ask you first. Where the system
  supports it, an operating-system sandbox limits what an approved shell
  command can write and which network it can use. Allowing more never widens
  the sandbox, and turning the sandbox off never removes a question.
- **They defend against** an agent that is mistaken, or misled by what it
  read, doing more than you approved: writing outside your workspace,
  reading credential stores, sending data over the network, changing Git
  metadata or gaining higher privileges. **They deliberately do not defend
  against** you at the keyboard, anyone who can already edit your Tirion
  settings, ordinary work in your workspace that your access level lets run
  unasked, or what an approved program does as it runs beyond what the
  sandbox confines.
- **Documented limits** are in the reference: the
  [system floor and the permission limits](https://tirioncode.com/reference/permissions/system-floor-and-limits/),
  and
  [what the sandbox can enforce](https://tirioncode.com/reference/sandbox/confinement-model/)
  on each system. `tirion help permissions` in a shell, or
  `/help permissions` in a session, covers them for the version you run.
- **What is sent to Sonar:** two kinds of data, kept separate, each with its
  own switch on the Privacy and security page in Config.
  - **Usage data (telemetry), on by default:** a summary of how Tirion was
    used (counts of sessions, tools, models, features and commands), sent
    under a random install ID, so installs can be counted without naming
    anyone. It never holds prompts, the model's answers, file contents, file
    or repository names, shell commands or credentials. Turn it off with
    `enabled = false` under `[telemetry]` in your User settings, or for one
    launch with `TIRION_DISABLE_TELEMETRY=1`.
  - **Session traces, off until you approve them:** entire sessions
    (prompts, answers, commands, files and their content, and pictures),
    with the secrets Tirion recognizes in text masked and pictures as they
    are. The Tirion maintainers use traces to fix issues and train their own
    models. Tirion asks during setup, and at each launch until you answer,
    and sends none unless you choose **Send traces**. Turn them off again
    with `uploads_enabled = false` under `[traces]` in your User settings,
    or for one launch with `TIRION_DISABLE_TRACE_UPLOADS=1`.

  A feedback note or problem report is sent only when you choose to send one.
  `tirion help telemetry` and `tirion help feedback` in a shell, or
  `/help telemetry` and `/help feedback` in a session, say what each carries.
