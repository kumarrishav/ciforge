# Getting started

Install ciforge as described in the [README](../README.md#install), and make sure Docker is running.

## Node.js

Your project needs:

- a committed `package-lock.json`, `npm-shrinkwrap.json` or `pnpm-lock.yaml`
- a `start` script or a `main` entry, so the image knows how to start
- any of the scripts `lint`, `test` and `build`; missing ones are skipped

| Step | npm | pnpm | Waits for |
|---|---|---|---|
| install | `npm ci --prefer-offline --no-audit --no-fund` | `pnpm install --frozen-lockfile --prefer-offline` | |
| lint, test, build | `npm run NAME` | `pnpm run NAME` | install |
| prod-deps | install with `--omit=dev` | install with `--prod` | install |
| image | writes layers, then `docker load` | same | all of the above |

For pnpm, set `packageManager` in `package.json` so every run uses the same pnpm version.

If tests need the build output, say so:

```toml
[step.test]
needs = ["build"]
```

**What the image holds:** `package.json`, production dependencies, and the files your steps kept. `build` keeps everything
it writes. If no step keeps files, all sources go in. If the app reads other source files at run time, add them:

```toml
[image]
include = ["public/**"]
```

## Maven

Your project needs a `pom.xml`. You don't need Java or Maven installed.

| Step | Command | Waits for |
|---|---|---|
| verify | `mvn -B -ntp verify`, plus `-T 1C` with several modules | |
| image | writes layers, then `docker load` | verify |

`verify` compiles, tests and packages. The Java version comes from `maven.compiler.release` or `java.version` in
`pom.xml`, or 21 if neither is there. The image starts the one runnable jar in `target/`: Spring Boot, a fat jar, or a
plain jar whose `Class-Path` files are also in `target/`.

Add other checks as steps. They run alongside `verify`:

```toml
[step.lint]
run = "mvn -B checkstyle:check"
```

## Use your own Docker tooling

```toml
[image]
builder = "buildkit"                    # use your Dockerfile
```

```toml
[image]
run = "docker buildx bake --load"       # or any command, run on your machine
```

Your command gets `CIFORGE_IMAGE`, `CIFORGE_TAGS` and `CIFORGE_CONTEXT`, a folder with the sources and everything the
steps built.

## Skip the image

Name the steps you want (`ciforge lint test`), or turn it off for good with `[image] enabled = false`. Built files stay
in ciforge's cache; they aren't copied into your project folder.

## Push

```toml
[image]
name = "ghcr.io/you/your-app"
```

```sh
docker login ghcr.io
ciforge --push --tag "$(git rev-parse --short HEAD)"
```

The image is built for your machine's processor. A Mac with Apple Silicon makes `arm64` images, which don't run on
`amd64` servers.

## Run it in CI

There is no ciforge server. Call `ciforge` from your existing CI, ideally on a self-hosted runner. Hosted runners start
with an empty cache every time, which removes most of the benefit. ciforge exits with 0 when everything passed, 1 when a
step failed, and 2 when it couldn't run.

## Reading the output

| Mark | Meaning |
|---|---|
| ✓ | Passed. Grey with `cached` means nothing changed, so it didn't run |
| ⠸ | Running, with its time so far |
| ○ | Waiting for another step or a free slot |
| ✗ | Failed |
| - | Skipped, because something before it failed |

Failed steps are explained at the end: the command, then its output. In a terminal that is the last 60 lines and the path
of the full log. Every step's latest log is kept in `~/.cache/ciforge/logs`, readable only by you. `-v` prints the output
of steps that pass as well.

In CI, in pipes and in files, ciforge prints one line when a step ends and shows failed logs in full. If nothing ends for
30 seconds, it says what is still running.

Color follows the terminal. `NO_COLOR=1` turns it off and `FORCE_COLOR=1` turns it on.

## Common problems

| Problem | What to do |
|---|---|
| A step can't find a file that exists | The file is ignored by Git, matches `[project] ignore`, or isn't in the step's `inputs` |
| The app starts but can't find a file | Add it to `[image] include` |
| Two steps fail with "address in use" | Steps share a network. Use random ports, or make one step need the other |
| `several runnable jars` | Choose one with `[maven] jar = "path"` |
| `found both pom.xml and package.json` | Set `[project] type` to `"maven"` or `"node"` |
| A new SNAPSHOT version isn't picked up | Run with `--no-cache` |
| Something seems stuck in the cache | `ciforge clean`. It deletes this project's worker and the cache of all projects |
