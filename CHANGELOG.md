# Changelog

## 0.1.2

- Without a lockfile, ciforge runs `npm install` or `pnpm install` and warns, instead of stopping

## 0.1.1

- **On Linux, steps run directly on the machine**, as they already did on a Mac. Docker no longer puts a sandbox around
  them: `HOME` and `localhost` are the machine's own, and steps can change files elsewhere. For a container, set
  `[worker] image`
- Without Docker, only the image is skipped, with a warning

## 0.1.0

First version. It's early: settings may still change before 1.0.

Downloads for Linux (x64, ARM) and macOS 15+ (Apple chip); see the README to install.

- Node.js projects with npm or pnpm, and Maven projects
- Parallel steps, cached by content, each in its own sandbox
- Docker images written without `docker build`; BuildKit or your own command as alternatives
- Output of every step as it happens, with the time and a color per step; `-q` for less, and saved step logs
- `pass_env` takes names, prefixes such as `APP_*`, or `*`
- `[env]` and `[project] pass_env` for every step, and `host.docker.internal` on Linux
- Steps use the machine's own tools, on Linux and macOS, unless `[worker] image` names an image
- Steps hand variables to later steps through `$CIFORGE_ENV`
- Old results, workers and downloads are removed once a day, or with `ciforge prune`
- `if` runs a step, or makes the image, only on certain branches, tags, systems or variables
- `pre_run`, `post_run` and `always` around a step's command
- `if = "steps.test == 'failed'"` runs a step because of how another one ended
- `[cache]` shares results between machines, through a folder or your own `get` and `put` commands
- `cache` on a step keeps a tool's own cache between runs
- npm and pnpm workspaces, and `[image] package` to ship one app of several
- Quarkus apps; Node.js version from `.nvmrc`; `prepare` scripts such as husky's
- Libraries and other projects without a start command run their steps and make no image
- `ciforge.toml` to change any step
