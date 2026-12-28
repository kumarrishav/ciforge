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

Your project needs a `pom.xml`. ciforge uses the Java and Maven installed on your machine. To build without them, set
`[worker] image = "maven:3.9-eclipse-temurin-21"`.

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

## Recipes

All of these go in `ciforge.toml`. Run `ciforge plan` afterwards to see the exact commands.

### Change the command a step runs

The default commands are in the tables above, and `ciforge plan` prints the ones your project gets. Set `run` to replace one:

```toml
[install]
run = "npm ci --legacy-peer-deps"

[step.lint]
run = "npx biome check ."

[step.test]
run = "npx vitest run --coverage"

[step.build]
run = "npx tsc -p tsconfig.build.json"
```

For Maven, change the goals, or replace the whole command:

```toml
[maven]
goals = ["verify", "-Pci", "-DskipITs"]
```

```toml
[step.verify]
run = "./mvnw -B verify"
```

| To | Write |
|---|---|
| Add a step | `[step.NAME]` with a `run` |
| Remove a step | `[step.lint]` with `enabled = false` |
| Run other `package.json` scripts | `[node]` with `scripts = ["lint", "typecheck", "test", "build"]` |
| Replace how the image is made | `[image]` with a `run`: see [below](#use-your-own-docker-tooling) |

`prod-deps` always uses its own command. To avoid it, make the image with your own `Dockerfile` or command.

### Use curl, git or another tool in a step

Steps can run anything installed on your machine. There's nothing to set up.

If you want the same tools on every machine instead, run steps in a container:

```toml
[worker]
image = "node:22"                # the full Node.js image: has curl, git, python3, make and g++
```

```toml
[worker]
image = "my-ci"                  # your own image, built from the Dockerfile below
```

```dockerfile
FROM node:22-slim
RUN apt-get update && apt-get install -y curl jq
```

Then use the tool in a step, or in a `package.json` script that a step runs:

```toml
[step.schema]
run = "curl -fsSL https://example.com/schema.json -o schema.json"
outputs = ["schema.json"]

[step.build]
needs = ["schema"]
```

ciforge can't tell when something on the internet changes, so `schema` stays cached until your files change. Use
`ciforge --no-cache` to download it again. Always pass `-f` to `curl`, so that an error page fails the step.

### Hand files to a later step

```toml
[step.generate]
run = "npm run codegen"
outputs = ["src/generated/**"]

[step.build]
needs = ["generate"]             # src/generated is there when build starts
```

### Hand a variable to a later step

```toml
[step.version]
run = "echo VERSION=$(date +%Y.%m.%d) >> $CIFORGE_ENV"

[step.build]
run = "echo building $VERSION && npm run build"
needs = ["version"]
```

### Run a step only sometimes

```toml
[step.deploy-docs]
run = "npm run docs:deploy"
if = "branch == 'main'"
```

An earlier step can decide too:

```toml
[step.check]
run = "grep -q '^e2e: on' settings.yml && echo RUN_E2E=true >> $CIFORGE_ENV || true"

[step.e2e]
run = "npx playwright test"
needs = ["check"]
if = "env.RUN_E2E == 'true'"
```

[All names and rules](configuration.md#conditions)

### Set variables for every step

```toml
[env]
LOG_LEVEL = "error"

[project]
pass_env = ["APP_*"]             # from your shell
```

### Test against a database

```toml
[step.test]
pass_env = ["DATABASE_URL"]
```

```sh
export DATABASE_URL="postgres://user:pass@localhost:5432/mydb"              # on a Mac
export DATABASE_URL="postgres://user:pass@host.docker.internal:5432/mydb"   # on Linux
ciforge test
```

On Linux a step has its own network, where `localhost` is not your machine.

### Only rerun lint when source files change

```toml
[step.lint]
inputs = ["src/**", "eslint.config.js"]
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

For example, GitHub Actions with a self-hosted Ubuntu runner that has Docker and ciforge installed:

```yaml
name: CI
on: [push]
jobs:
  build:
    runs-on: self-hosted
    steps:
      - uses: actions/checkout@v5
      - run: ciforge --tag "$GITHUB_SHA"
        env:
          DATABASE_URL: ${{ secrets.DATABASE_URL }}   # also list it in pass_env
```

Steps use the tools installed on that machine. See
[Using the machine's own tools](configuration.md#using-the-machines-own-tools).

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
