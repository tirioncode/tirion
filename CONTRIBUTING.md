# Contributing to Tirion

Thank you for wanting to help: Tirion is in beta, and what you say here
shapes it.

## What helps most

- **Ask a question** in
  [Q&A](https://github.com/tirioncode/tirion/discussions/new?category=q-a):
  how to do something with Tirion, or why it did what it did.
- **Suggest an idea** in
  [Ideas](https://github.com/tirioncode/tirion/discussions/new?category=ideas),
  or vote for one that is
  [already there](https://github.com/tirioncode/tirion/discussions/categories/ideas):
  a vote on it counts for more than a second copy.
- **Report a bug** in
  [Issues](https://github.com/tirioncode/tirion/issues/new/choose), with the
  message you saw and the output of `tirion --version`. For a problem inside
  a session, run `/report` there first and choose **Send to maintainers**:
  the report reaches them without becoming public, and you get a report ID
  to quote in the issue.
- **Show what you made** with Tirion, or how you set it up, in
  [Show and tell](https://github.com/tirioncode/tirion/discussions/new?category=show-and-tell).

Issues and discussions are public, so leave out code, credentials, and
anything else private. Report a security problem as
[SECURITY.md](SECURITY.md) says, never in an issue or a discussion.

## Why no pull requests

A pull request can't be merged here. This repository holds Tirion's releases
and their installer: SonarSource builds, signs, and publishes each release
from its own source repository, and only the publication of a release
changes its `main` branch. A fix or a change you have in mind is welcome as
an issue or an idea: that is where it reaches the people who build Tirion.
