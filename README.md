# ciforge

[![CI](https://github.com/kumarrishav/ciforge/actions/workflows/ci.yml/badge.svg)](https://github.com/kumarrishav/ciforge/actions/workflows/ci.yml)

A fast CI engine for Node.js and Maven projects. Run one command in your project: it installs, lints, tests and builds
in parallel, skips everything that hasn't changed, and ends with a Docker image.

Partway through a run, and at the end:

```console
$ ciforge
  ✓ install      114ms
  ⠸ lint         2.0s
  ✓ test         1.4s
  ⠸ build        2.0s
  ⠸ prod-deps    2.0s
  ○ image        waiting
```

```console
✓ passed in 3.8s: 6 ran, 0 cached
  image node-api:latest
```

- **No config needed.** Steps come from `package.json` scripts or `pom.xml`.
- **Parallel by default.** Steps start as soon as what they need has passed.
- **Cached by content.** A step whose inputs didn't change doesn't run. README edits trigger nothing.
- **Shared between machines.** Keep results in a folder or your own storage, and a new CI machine starts warm.
  [Caching](docs/caching.md)
- **No `docker build`.** ciforge writes image layers itself and hands Docker only the new ones.
- **Clear output.** Every line as it happens, with the time and its step in color, and errors repeated at the end.
- **Your tools or ours.** Steps use the tools installed on your machine, on Linux and on a Mac. Name an image to run
  them in a container instead.
- **Everything can be replaced.** Any command, the images, or the whole Docker step.

> [!WARNING]
> ciforge is an early version, written in a pre-alpha language. It runs on one machine and has no server yet.
> Only build code you trust with it: see [SECURITY.md](SECURITY.md).

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/kumarrishav/ciforge/main/install.sh | sh
```

It runs on macOS 15+ with an Apple chip, and on Linux (x64 and ARM) with glibc 2.34 or newer, such as Ubuntu 22.04 or
Debian 12.
To make images you also need Docker 25 or newer. Without it, ciforge
runs the steps, warns, and skips the image. `CIFORGE_VERSION=0.1.0` before `sh` installs
a certain version, and `CIFORGE_DIR` chooses the folder. The files are also under
[Releases](https://github.com/kumarrishav/ciforge/releases). To build it yourself, see [Contributing](CONTRIBUTING.md).

## Use

```sh
cd your-project
ciforge plan         # print the exact commands, run nothing
ciforge              # run everything
ciforge test         # run one step and what it needs
ciforge --push --tag "$(git rev-parse --short HEAD)"
```

Two samples are included: `ciforge -C examples/node-api` and `ciforge -C examples/spring-api`.

| Documentation | |
|---|---|
| [Getting started](docs/getting-started.md) | Node.js and Maven projects, recipes, pushing, running in CI, common problems |
| [Configuration](docs/configuration.md) | Every `ciforge.toml` setting and command-line option |
| [How it works](docs/how-it-works.md) | Caching, scheduling, isolation and image layers |
| [Caching](docs/caching.md) | Sharing results between machines, and tools' own caches |
| [Contributing](CONTRIBUTING.md) | Building, testing and code layout |

## Speed

Measured on the included samples, on a busy Apple M1 laptop. Treat these as rough.

| | Node.js sample | Spring Boot sample |
|---|---|---|
| Nothing changed | 0.15 to 0.5s | 0.14s |
| One-line code edit | 5.6 to 17s | 6.2 to 6.5s |
| First run, with downloads | 32 to 34s | 33s |

After an edit, nearly all the time is the project's own tools: `eslint`, `tsc`, Maven. ciforge adds about 0.25s per step.
A first run is no faster than `npm ci` plus `docker build`. Compare for yourself with `tests/bench.sh`.

## Not supported yet

Gradle, WAR files that need a server, Yarn, Bun, images for static websites, plugins, webhooks and a server.

## License

[MIT](LICENSE)
