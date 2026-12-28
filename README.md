# ciforge

[![CI](https://github.com/kumarrishav/ciforge/actions/workflows/ci.yml/badge.svg)](https://github.com/kumarrishav/ciforge/actions/workflows/ci.yml)

A fast CI engine for Node.js and Maven projects. Run one command in your project: it installs, lints, tests and builds
in Linux containers, skips everything that hasn't changed, and ends with a Docker image.

```console
$ ciforge
  = prod-deps    cached
  + install      80ms
  + test         2.1s
  + lint         4.1s
  + build        4.9s
  + image        283ms

passed in 5.6s: 5 ran, 1 cached
image node-api:latest
```

- **No config needed.** Steps come from `package.json` scripts or `pom.xml`.
- **Parallel by default.** Steps start as soon as what they need has passed.
- **Cached by content.** A step whose inputs didn't change doesn't run. README edits trigger nothing.
- **No `docker build`.** ciforge writes image layers itself and hands Docker only the new ones.
- **Everything can be replaced.** Any command, the images, or the whole Docker step.

> [!WARNING]
> ciforge is an early version, written in a pre-alpha language. It runs on one machine and has no server yet.
> Only build code you trust with it: see [SECURITY.md](SECURITY.md).

## Install

You need Docker 25 or newer, and [Blood](https://github.com/anomalyco/blood) 0.0.25 to build ciforge. Blood supports
macOS 15+ on Apple Silicon (with Xcode Command Line Tools) and Linux with Clang 16+.

```sh
curl -fsSL https://blood-lang.org/install.sh | sh -s -- --version 0.0.25
export PATH="$HOME/.blood/bin:$PATH"

git clone https://github.com/kumarrishav/ciforge && cd ciforge
blood pkg fetch
blood build ciforge.main -o ./ciforge
sudo ln -s "$PWD/ciforge" /usr/local/bin/ciforge
```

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
| [Getting started](docs/getting-started.md) | Node.js and Maven projects, pushing, running in CI, common problems |
| [Configuration](docs/configuration.md) | Every `ciforge.toml` setting and command-line option |
| [How it works](docs/how-it-works.md) | Caching, scheduling, isolation and image layers |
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

Gradle, WAR files, npm and pnpm monorepos, yarn, plugins, a shared remote cache, webhooks and a server.

## License

[MIT](LICENSE)
