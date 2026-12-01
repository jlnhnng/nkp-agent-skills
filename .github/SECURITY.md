# Security policy

## Reporting a vulnerability

Please do not open a public issue for security problems. Report them privately
through GitHub: open the repository's **Security** tab and choose **Report a
vulnerability**.

Include what you found, how to reproduce it, and which files or stages are
affected. You will get an answer as soon as possible.

## Scope and known trade-offs

- Secrets live in `.env.secrets`, never in `config.env`, on command lines or in
  logs. Credentials for Prism Central API calls are passed to `curl` through a
  file descriptor, and the license key through stdin.
- The OpenTofu state (`*.tfstate`) contains the generated SSH private key of
  the bootstrap VM. Keep it local; it is gitignored.
- SSH host keys of the bootstrap VM are not pinned
  (`StrictHostKeyChecking=no` in `scripts/lib.sh`), because the VM is
  short-lived and recreated often. Run the scripts from a trusted network.
- `NUTANIX_INSECURE=true` and `IMAGE_URL_ALLOW_INSECURE=true` disable TLS
  verification. Use them only in lab environments.
