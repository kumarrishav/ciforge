# Getting started

Install ciforge as described in the [README](../README.md#install), and start Docker if you want an image. [Without Docker](configuration.md#without-docker), the steps still run.

## Node.js

Your project needs:

- a committed `package-lock.json`, `npm-shrinkwrap.json` or `pnpm-lock.yaml`, so that every build gets the same versions.
  Without one, ciforge warns and runs `npm install`, or `pnpm install` if `packageManager` or `pnpm-workspace.yaml` asks for
  pnpm. It keeps using the versions it got until `package.json` changes or its cache is gone
- a `start` script or a `main` entry, so the image knows how to start. Without one, ciforge runs the steps and makes no image
- any of the scripts `lint`, `test` and `build`; missing ones are skipped

| Step | npm | pnpm | Waits for |
|---|---|---|---|
| install | `npm ci --prefer-offline --no-audit --no-fund` | `pnpm install --frozen-lockfile --prefer-offline` | |
| lint, test, build | `npm run NAME` | `pnpm run NAME` | install |
| prod-deps | install with `--omit=dev` | install with `--prod` | install |
| image | writes layers, then `docker load` | same | all of the above |

Put the Node.js version in `.nvmrc` or `.node-version`, such as `22`. The image then uses it, and ciforge warns if your machine
has another one.

`npm ci` also runs a project's own `prepare` script. ciforge leaves it out where it can't work: in `prod-deps` when it uses a
development tool such as husky, and in `install` when it only builds the project, which `build` does.

For pnpm, set `packageManager` in `package.json` so every run uses the same pnpm version.

### Workspaces

npm and pnpm workspaces work without settings. If the root `package.json` has no `lint`, `test` or `build` script, ciforge runs it
in every package that has one. To ship one of several apps, name its folder:

```toml
[image]
package = "apps/api"
```

The image then starts that package with its own `start` script, and holds only the production packages it needs. All packages'
source files are included, because packages find each other through links. Use `include` to choose fewer.

npm builds packages in the order `workspaces` lists them, so list shared packages first. pnpm works out the order itself. A change in
any package reruns the step for all of them; to avoid that, make a step per package with its own `inputs`.

### Tests that need the build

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
export DATABASE_URL="postgres://user:pass@localhost:5432/mydb"
ciforge test
```

If `[worker] image` names an image, use `host.docker.internal` instead of `localhost`.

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

There is no ciforge server. Call `ciforge` from your existing CI. Hosted runners start empty every time, so there
[share results between machines](caching.md#share-results-between-machines). A self-hosted runner keeps its own cache. ciforge exits with 0 when everything passed, 1 when a
step failed, and 2 when it couldn't run.

For example, on GitHub's own machines, which already have Docker:

```yaml
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v5
      - uses: actions/setup-node@v5
        with:
          node-version: 22
      - run: curl -fsSL https://raw.githubusercontent.com/kumarrishav/ciforge/main/install.sh | CIFORGE_VERSION=0.1.2 sh
      - run: ciforge --tag "$GITHUB_SHA"
```

Or on a self-hosted Ubuntu runner that has Docker and ciforge installed:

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

Every line appears as soon as a step prints it, with your local time and the step it came from:

```console
14:03:10 [lint]  ▸ npm run lint
14:03:10 [build] ▸ npm run build
14:03:12 [build] compiled 42 files
14:03:12 [lint]  src/app.ts: no problems
14:03:12 [lint]  ✓ 2.1s
14:03:13 [build] ✓ 3.0s

  ✓ test         cached
  ✓ lint         2.1s
  ✓ build        3.0s
```

Steps run at the same time, so their lines mix. Each step has its own color, and `▸` marks the command it runs. In a terminal,
the table with the state of each step stays at the bottom while output scrolls above it. In CI, in pipes and in files, it's
printed at the end.

| Mark | Meaning |
|---|---|
| ✓ | Passed. Grey with `cached` means nothing changed, so it didn't run |
| ⠸ | Running, with its time so far |
| ○ | Waiting for another step or a free slot |
| ✗ | Failed |
| - | Skipped, because something before it failed or its `if` is false |

Failed steps are repeated at the end: the command, then its last 60 lines without other steps in between. Every step's latest
log is kept complete in `~/.cache/ciforge/logs`, readable only by you.

`-q` leaves out the output of steps that pass, and `-v` adds timing details. If nothing happens for 30 seconds, ciforge says
what is still running. Some programs hold their output back when it doesn't go to a terminal; their lines arrive late, in groups.

Color follows the terminal, and is on in GitHub Actions. `NO_COLOR=1` turns it off and `FORCE_COLOR=1` turns it on.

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
