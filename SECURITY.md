# Security policy

The app has the macOS Accessibility permission: it sends key presses to Pages and reads parts of
the Pages window. A bug in it can matter more than in an app without that permission, so please
report security problems in private.

## Supported versions

Only the latest release gets security fixes. The project has no long-term support branches.

| Version | Supported |
|---|---|
| The latest release | Yes |
| Older releases | No |

## Report a vulnerability

Do not open a public issue, pull request or discussion for a security problem.

Report it in private with GitHub's private vulnerability reporting: open the repository's
**Security** tab and click **Report a vulnerability**. Only the maintainers see the report.

Please include:

- what an attacker can do, and what they need first (for example, another app already running
  on the Mac);
- the steps to show it, and the macOS, Pages and app versions;
- any idea you have for a fix.

## What happens next

We try to answer within 7 days, and we tell you when we expect a fix. We credit you in the release notes, unless you ask us not
to.

## Scope

In scope: the app, the `mtr` command-line tool, the build and release scripts, and the Homebrew
cask in this repository.

Out of scope: problems in macOS, Pages or Homebrew themselves. Report those to their owners.
