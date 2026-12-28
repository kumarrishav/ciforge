# Changelog

## 0.1.0 (unreleased)

First version.

- Node.js projects with npm or pnpm, and Maven projects
- Parallel steps, cached by content, each in its own sandbox
- Docker images written without `docker build`; BuildKit or your own command as alternatives
- Live, colored output in a terminal, plain output elsewhere, and saved step logs
- `pass_env` takes names, prefixes such as `APP_*`, or `*`
- `[env]` and `[project] pass_env` for every step, and `host.docker.internal` on Linux
- `[worker] image = "host"` runs steps with a Linux machine's own tools
- Steps hand variables to later steps through `$CIFORGE_ENV`
- `ciforge.toml` to change any step
