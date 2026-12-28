# Changelog

## 0.1.0 (unreleased)

First version.

- Node.js projects with npm or pnpm, and Maven projects
- Parallel steps, cached by content, each in its own sandbox
- Docker images written without `docker build`; BuildKit or your own command as alternatives
- Live, colored output in a terminal, plain output elsewhere, and saved step logs
- `pass_env` takes names, prefixes such as `APP_*`, or `*`
- `[env]` and `[project] pass_env` for every step, and `host.docker.internal` on Linux
- Steps use the machine's own tools, on Linux and macOS, unless `[worker] image` names an image
- Steps hand variables to later steps through `$CIFORGE_ENV`
- Old results, workers and downloads are removed once a day, or with `ciforge prune`
- `if` runs a step, or makes the image, only on certain branches, tags, systems or variables
- `ciforge.toml` to change any step
