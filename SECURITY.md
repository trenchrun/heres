# Security policy

## Supported versions

Security fixes go into the latest release.

## Reporting a vulnerability

Report it privately through GitHub's [private vulnerability reporting](https://github.com/trenchrun/heres/security/advisories/new), never in a public issue or pull request. Include what it lets an attacker do, the steps to reproduce it, and the Heres, macOS and git versions.

## Scope

Heres runs git in your repositories and serves commands to AI agents. The reports that matter most break its rule of changing nothing unasked, for example:

- a way to make Heres write to a repo or run a command without the user's action;
- git argument injection through a ref, a path or a `heres://` URL;
- the `heres` command, the MCP server or the Claude Code hook reading files beyond what they're given;
- the Claude Code plugin running anything beyond `heres`.

## Response

Heres has one maintainer, so the response is best effort:

- an acknowledgement within 7 days;
- a fix in a release;
- credit in the security advisory, if you want it.
