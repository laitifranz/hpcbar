# Security

HPCBar reads SSH certificates and can run `squeue` on login nodes, so security reports are taken
seriously.

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's private reporting instead: on the repository page,
open **Security → Report a vulnerability**.

Include what you did, what happened and which version you run (**Settings → About**).

## What counts

- Anything that makes HPCBar run a command on a cluster other than the documented `squeue --me`.
- Anything that makes HPCBar connect more often than its limits allow, or cause a sign-in prompt.
- Anything that sends data from your Mac somewhere other than the status feeds and SSH hosts you
  configured.
- Feed content (a status page is untrusted input) causing a crash, a wrong command or a misleading
  notification.

Only the latest release is supported.
