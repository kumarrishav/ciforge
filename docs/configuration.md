# Configuration

`ciforge.toml` goes next to `package.json` or `pom.xml`. Everything in it is optional, and unknown settings are errors.

## `[project]`

| Setting | Default | Meaning |
|---|---|---|
| `type` | from the files | `"node"` or `"maven"`. Needed only when the folder has both |
| `ignore` | `["*.md", "LICENSE*", ".github/**", ".vscode/**", ".idea/**"]` | Files that trigger nothing. Your list replaces the default |
| `pass_env` | none | Variables from your shell for install and every step. [See below](#variables-from-your-shell) |

Ignored files are also absent while steps run, so a step that reads one fails instead of passing on an old result.
A step's `inputs` can still name them.

## `[env]`

Variables with fixed values for install and every step:

```toml
[env]
LOG_LEVEL = "error"
```

A step's own `env` and `pass_env` win over `[env]`, and `[env]` wins over `[project] pass_env`. None of these go into the
image: use `[image.env]` for that. Don't set `NODE_ENV = "production"` here, because npm and pnpm would then skip dev
dependencies.

## `[node]`

| Setting | Default | Meaning |
|---|---|---|
| `scripts` | `["lint", "test", "build"]` | `package.json` scripts to run as steps |

## `[maven]`

| Setting | Default | Meaning |
|---|---|---|
| `goals` | `["verify"]` | Goals and options, for example `["verify", "-Pci"]` |
| `java` | from `pom.xml`, else 21 | Java version for building and running |
| `jar` | the only runnable one | Which jar to ship, for example `"api/target/api-*.jar"` |

## `[install]` (Node.js)

`run`, `pre_run`, `post_run`, `always`, `inputs`, `env`, `pass_env` and `timeout`, as for steps below. `inputs` adds files that install scripts read, such
as `prisma/**`. `run` replaces the main install only; `prod-deps` keeps its own command. `pre_run` and `always` go around both, so a login in `pre_run` works for
each; `post_run` is for the main install.

## `[step.NAME]`

Changes a standard step, or adds a new one.

| Setting | Default | Meaning |
|---|---|---|
| `run` | the script of that name | Shell command |
| `pre_run` | none | Command before `run`. [See below](#before-and-after-a-step) |
| `post_run` | none | Command after `run` passes |
| `always` | none | Command at the end, however the step ended |
| `needs` | none | Steps that must pass first. Their kept files appear in this step |
| `inputs` | every file that isn't ignored | Only these files, plus `package.json` or `pom.xml`, exist in the step |
| `outputs` | everything for `build`, else none | Files or folders to keep, such as `dist` or `dist/**`. They go into the image |
| `env` | none | Table of variables |
| `pass_env` | none | Variables to take from your shell: names, patterns like `"APP_*"`, or `"*"`. See below |
| `timeout` | 600 | Seconds |
| `enabled` | `true` | `false` removes the step |
| `cache` | none | Files and folders that the tool speeds itself up with, such as `.next/cache`. [More](caching.md#keep-a-tools-own-cache) |
| `if` | always | Run only when this is true, such as `"branch == 'main'"`. [See below](#conditions) |

### Before and after a step

```toml
[step.test]
pre_run  = "./create-db.sh"      # before
# run stays the default, npm run test
post_run = "npx nyc report"      # only if the tests passed
always   = "./drop-db.sh"        # passed, failed or timed out
```

| Setting | Runs | If it fails |
|---|---|---|
| `pre_run` | Before `run` | The step fails; `run` and `post_run` don't start |
| `post_run` | After `run` passes | The step fails |
| `always` | Last, also when `pre_run` failed | The step's result stays, and ciforge warns |

They belong to the step: same files, same settings, same log. If the step is cached or skipped, none of them run, so put
something that must happen every time, such as a message, [in a step of its own](#react-to-the-result-of-another-step).
Changing one of them runs the step again. For slow or shared preparation, use a step and `needs` instead: it is cached
and can run next to others.

A command fails when its exit code isn't 0. With several lines, only the last one counts, as for `run`. Put `set -e` on the
first line to stop at the first failure.

`always` can ask how the step ended:

| Variable | Value |
|---|---|
| `$CIFORGE_STATUS` | `passed` or `failed` |
| `$CIFORGE_FAILED_IN` | `pre_run`, `run` or `post_run`; empty if it passed |
| `$CIFORGE_EXIT_CODE` | Exit code of the part that failed, `124` after a timeout, `0` if it passed |

```toml
[step.e2e]
run = "npm run e2e"
always = '''
./stop-services.sh
if [ "$CIFORGE_FAILED_IN" = run ]; then cat e2e.log; fi
'''
```

**Sharing values**

| Written in | Reaches |
|---|---|
| `export NAME=value` in `pre_run` | `run` and `post_run` |
| `echo NAME=value >> $CIFORGE_ENV` in `pre_run`, `run` or `post_run` | The parts after it, `always`, and [later steps](#variables-from-one-step-to-the-next) |

`always` starts in a shell of its own, so that it works after a timeout. Use `export` for secrets, since values in
`$CIFORGE_ENV` are saved in the cache.

- `timeout` covers `pre_run`, `run` and `post_run` together. `always` has 60 seconds of its own.
- Programs that the step left running are stopped before `always` starts.
- `always` doesn't run when you press Ctrl-C or the CI job is cancelled.
- Files that `always` writes aren't kept when the step failed.
- npm also runs `pretest` and `posttest` scripts around `test` by itself.

### Conditions

```toml
[step.deploy-docs]
run = "npm run docs:deploy"
if = "branch == 'main' && env.DEPLOY != 'no'"

[image]
if = "branch == 'main' || tag"
```

| Name | Value |
|---|---|
| `branch` | The Git branch. In a GitHub pull request it is like `12/merge`, so it never equals `main` |
| `tag` | The Git tag being built, or empty |
| `os` | `linux` or `mac`: the machine ciforge runs on |
| `steps.NAME` | How a step in `needs` ended: `passed`, `failed` or `skipped`. [See below](#react-to-the-result-of-another-step) |
| `env.NAME` | From `ciforge.toml`, else from an earlier step's `$CIFORGE_ENV`, else from your shell |

Use `==`, `!=`, `&&`, `||`, `!` and parentheses, and put text in quotes. A name alone is true unless it is empty, `false`
or `0`. A variable that isn't set is empty. `pass_env` isn't needed for `if`, only for the command.

- `if` is checked after the steps in `needs`, so it can use what they wrote.
- Steps that need a skipped step still run, but get no files or variables from it.
- The image is skipped when a step that keeps files for it was skipped. To make it anyway, leave that step out of
  `[image] needs`.

#### React to the result of another step

Normally a step is skipped when something it needs failed. If its `if` asks about `steps.NAME`, it waits for everything in
`needs` to end, and then the `if` decides:

```toml
[step.alert]
needs = ["test", "build"]
if = "steps.test == 'failed' || steps.build == 'failed'"
run = "./notify-slack.sh"
pass_env = ["SLACK_URL"]
```

- `passed` includes cached. `skipped` means its `if` was false, or something before it failed.
- Every step it asks about has to be in its `needs`.
- The whole run still fails when a step failed, whatever this step does.
- It gets no files or variables from a step that failed.
- It is never cached: whenever its `if` is true, it runs.
- After a failure ciforge starts no other steps, so some may be `skipped` that would have passed.
- This works in a step's `if` only, not in `[image]` or `[cache]`.

**Common conditions**

| `if` | Runs |
|---|---|
| `"branch == 'main'"` | Only on `main` |
| `"branch != 'main'"` | Everywhere except `main` |
| `"branch == 'main' \|\| branch == 'dev'"` | On either branch |
| `"tag"` | Only when building a tag |
| `"env.CI"` | Only in CI |
| `"!env.CI"` | Only on your own machine |
| `"os == 'linux'"` | Only on Linux |
| `"(branch == 'main' \|\| tag) && env.DEPLOY != 'no'"` | On `main` or a tag, unless `DEPLOY=no` is set |

`&&` is worked out before `||`, so use parentheses when you mix them.

**How `branch`, `tag` and `os` get their values.** ciforge works them out at the start of each run. They aren't
environment variables, and only work in `if`. For `branch` and `tag`, the first row that applies is used:

| Where it runs | `branch` | `tag` |
|---|---|---|
| GitHub Actions (`GITHUB_REF_TYPE` is set) | `GITHUB_REF_NAME` if the type is `branch`, else empty | `GITHUB_REF_NAME` if the type is `tag`, else empty |
| GitLab CI (`GITLAB_CI` is set) | `CI_COMMIT_BRANCH` | `CI_COMMIT_TAG` |
| Anywhere else | `git symbolic-ref --short HEAD` | `git describe --tags --exact-match` |

For example, after `git checkout dev` on your own machine, `branch` is `dev`. `tag` has a value only when the current commit
has a tag. Outside a Git repository, both are empty.

`os` is `linux` if the machine running ciforge has `/proc/version`, else `mac`. It stays `mac` on a Mac even when
`[worker] image` runs the steps in a Linux container.

`ciforge plan` shows which steps would be skipped with the current values.

Some CI systems check out a commit instead of a branch, which leaves `branch` empty. Use their own variable there. On
Jenkins, for example:

```toml
[step.deploy-docs]
run = "npm run docs:deploy"
if = "env.BRANCH_NAME == 'main'"
```

A command that needs the branch gets it from the CI system too:

```toml
[step.deploy-docs]
run = "echo deploying from $GITHUB_REF_NAME && npm run docs:deploy"
if = "branch == 'main'"
pass_env = ["GITHUB_REF_NAME"]
```

**Not supported:** patterns such as `release/*`, greater or less than, and running a step because another one failed. For
the first two, let a step decide and hand on the answer:

```toml
[step.check]
run = '''
case "$GITHUB_REF_NAME" in
  release/*) echo "IS_RELEASE=true" >> $CIFORGE_ENV ;;
esac
'''
pass_env = ["GITHUB_REF_NAME"]

[step.publish]
run = "npm run release"
needs = ["check"]
if = "env.IS_RELEASE"
```

### Variables from your shell

Steps see only the variables you list. ciforge warns when one isn't set, and `ciforge plan` shows the names each step gets.

| `pass_env` entry | Passes |
|---|---|
| `"DATABASE_URL"` | That variable |
| `"APP_*"` | Every variable starting with `APP_` |
| `"*"` | Everything, except variables that belong to your machine or your terminal window |

Patterns never pass variables that would break the container, such as `PATH`, `HOME`, `TMPDIR`, `JAVA_HOME`, `LANG`,
`MAVEN_ARGS` and `npm_config_*`. `"*"` also leaves out ones that change with every terminal or CI run, such as `TERM_*`,
`SSH_*` and `GITHUB_*`. To pass one of these anyway, write its exact name. The full lists are in `env.blood`.

A step reruns when any variable it gets changes, so `"*"` means more reruns. It also shows all your tokens to every
script and package in that step. Prefer names or a prefix.

To give variables to every step, use `[project] pass_env`. Keep secrets on the steps that need them.

In GitHub Actions, secrets aren't in the shell until the workflow puts them there with `env:`.

### Variables from one step to the next

A step can hand variables to the steps after it by adding `KEY=value` lines to the file named in `$CIFORGE_ENV`:

```toml
[step.version]
run = "echo VERSION=$(node -p 'require(\"./package.json\").version') >> $CIFORGE_ENV"

[step.notes]
run = "echo Release $VERSION"
needs = ["version"]
```

- They reach every step that `needs` this one, directly or through other steps. Steps without that link may run at the
  same time, so they get nothing.
- They are saved with the step's result, so they arrive even when the step is cached.
- A step's `env` and `pass_env`, and the global ones, win over them. Between two needed steps, the later one in `needs` wins.
- Values are one line each. A line that isn't `KEY=value` fails the step. For more than 64 KiB, use `outputs`.
- Don't write secrets there: values are stored in ciforge's cache. Use `pass_env`.
- They aren't passed to `[install]`, the image, or an `[image] run` command.

### Services on the host machine

On a Mac, steps use `localhost` as usual, unless `[worker] image` names an image. On Linux, and in any container,
`localhost` is the container: use `host.docker.internal` to reach the machine that runs ciforge. On Linux the service has to accept connections from Docker's network, not only from `127.0.0.1`.

File patterns: `*` and `?` stay within one folder, `**` crosses folders, a folder name means everything in it, and `!pattern`
takes files out again.

Node.js install steps always run before your steps. For Maven, `verify` can be changed the same way, but the image needs it
to stay enabled and without its own `outputs`.

## `[image]`

| Setting | Default | Meaning |
|---|---|---|
| `enabled` | `true` | `false` stops after the steps |
| `name` | the project's name | May include a registry and a tag |
| `package` | the root | In a workspace: folder of the package to start, such as `"apps/api"` |
| `base` | `node:VERSION-slim` (from `.nvmrc`, else 22) or `eclipse-temurin:VERSION-jre` | Image to build on |
| `include` | none | Source files to add |
| `cmd` | the `start` script, or the jar | Start command, as a list |
| `env` | Node.js: `NODE_ENV=production` | Table of variables |
| `user` | `node` or `1000:1000` | User that runs the app |
| `needs` | every step | Steps the image waits for and takes files from |
| `builder` | `"native"` | `"buildkit"` uses your Dockerfile |
| `dockerfile` | `"Dockerfile"` | For `buildkit` |
| `run` | none | Your own command, run on your machine instead |

## `[cache]`

Shares results between machines, through a folder or your own storage. See [Caching](caching.md#share-results-between-machines).

## `[worker]`

| Setting | Default | Meaning |
|---|---|---|
| `image` | `"host"` | Where steps find their tools: `"host"` is this machine. Otherwise an image based on Debian or Ubuntu |
| `tools` | none | With `"host"`: commands whose upgrade should rerun your steps, such as `["protoc"]`. Never needed for access |
| `jobs` | one per CPU, at most one per GiB of memory (Docker's, or half the Mac's) | Steps to run at once |

### Using the machine's own tools

This is the default, and needs no setting. Steps use the Node.js or Java that is installed, your `PATH` and `JAVA_HOME`,
and any other command on the machine. If the project's tools aren't installed, ciforge says which one is missing.

| | Linux | Mac |
|---|---|---|
| Project files | a private copy for each step | a private copy for each step |
| The rest of the machine | readable, not changeable | **readable and changeable**, as when you run the command yourself |
| `HOME` | `/tmp`, private to the step | your home folder, so `~/.npmrc` and `~/.m2` apply |
| Docker | used as a sandbox around each step, if it's there; needed for `prod-deps` and `image` | needed only for `prod-deps` and `image` |

- **Every installed command works without listing it.** ciforge reruns steps when Node.js, npm, pnpm, Java or Maven is
  upgraded. If another tool's version changes what you build, add it: `tools = ["protoc"]`.
- **Versions are yours to match.** The machine's Java must be at least the version in `pom.xml`, and Node.js the
  major version in `.nvmrc` or `.node-version`. ciforge warns if Node.js differs from that or from the image.
- **The image always gets Linux packages.** `prod-deps` installs them in a standard Linux container, on every system.
- **On a Mac, a build that keeps compiled Mac programs can't make an image.** ciforge stops and names the file. Use a
  container for such a project.
- **On Linux**, `/tmp`, `/run`, `/app` and `/cache` are ciforge's own inside a step, so tools there and the Docker socket
  aren't available. Inside a CI job's own container this works only [without Docker](#without-docker).

### Without Docker

If Docker isn't installed or isn't running, for example inside a container, steps still run, directly on the machine:

```console
$ ciforge
warning no Docker, so steps run directly on this machine, without a sandbox, and the image is skipped (...)
```

- On Linux, everything in the Mac column above then applies: steps can change files outside the project, and `HOME` is yours.
- Each step still gets its own copy of the project and of `node_modules`. Without Docker's file system this is a real copy
  on most Linux disks, so large projects take longer.
- `--push`, `--tag` and `ciforge image` ask for the image, so without Docker they stop with an error.
- Results made with and without the sandbox are cached separately.
- If `[worker] image` names an image, Docker is needed for every step.

### Using a container instead

Name an image, on any system:

```toml
[worker]
image = "node:22-slim"
```

Steps then see only the project and what's in the image. Choose this to get the same tool versions on every machine, or
to keep the machine's files away from the packages you build with.

## Command line

```
ciforge [run|plan|stop|prune|clean|help] [options] [step...]
```

| Option | Meaning |
|---|---|
| `-C DIR` | Project folder |
| `--push` | Push the image |
| `--tag TAG` | Tag to use instead of `latest` |
| `--jobs N` | Steps to run at once |
| `--no-cache` | Run every step, without tools' own caches |
| `-q` | Show only when steps end, and the output of failed ones |
| `-v` | Show timing details |

`stop` removes the project's worker container and keeps its caches. `clean` also deletes its volume, and the cache of all
projects.

### Cache size

Once a day, after a run, ciforge removes what it no longer needs. `ciforge prune` does it right away.

| Removed | When |
|---|---|
| Step results | Unused for 14 days, or the least recently used ones past 10 GiB |
| Workers and their volumes | Project not built for 14 days |
| Installed `node_modules` in a worker | Unused for 14 days |
| npm, pnpm and Maven downloads | Not read for 30 days |

Change the limits with `CIFORGE_CACHE_DAYS` and `CIFORGE_CACHE_GB`. Anything used in the last six hours stays, so a very
busy machine can go over the size limit for a while. The limits also apply to a shared `[cache] folder`. They cover step results in `~/.cache/ciforge`, not Docker's
volumes. ciforge never removes Docker images: on a CI machine, run `docker image prune` now and then for the old ones.

`clean` leaves a shared `[cache]` alone.

The cache is in `~/.cache/ciforge`; set `CIFORGE_CACHE` to move it. `NO_COLOR` and `FORCE_COLOR` control color.
