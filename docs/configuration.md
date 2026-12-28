# Configuration

`ciforge.toml` goes next to `package.json` or `pom.xml`. Everything in it is optional, and unknown settings are errors.

## `[project]`

| Setting | Default | Meaning |
|---|---|---|
| `type` | from the files | `"node"` or `"maven"`. Needed only when the folder has both |
| `ignore` | `["*.md", "LICENSE*", ".github/**", ".vscode/**", ".idea/**"]` | Files that trigger nothing. Your list replaces the default |

Ignored files are also absent while steps run, so a step that reads one fails instead of passing on an old result.
A step's `inputs` can still name them.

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

`run`, `inputs`, `env`, `pass_env` and `timeout`, as for steps below. `inputs` adds files that install scripts read, such
as `prisma/**`. `run` replaces the main install only; `prod-deps` keeps its own command.

## `[step.NAME]`

Changes a standard step, or adds a new one.

| Setting | Default | Meaning |
|---|---|---|
| `run` | the script of that name | Shell command |
| `needs` | none | Steps that must pass first. Their kept files appear in this step |
| `inputs` | every file that isn't ignored | Only these files, plus `package.json` or `pom.xml`, exist in the step |
| `outputs` | everything for `build`, else none | Files or folders to keep. They go into the image |
| `env` | none | Table of variables |
| `pass_env` | none | Variables to take from your environment, such as `["NPM_TOKEN"]` |
| `timeout` | 600 | Seconds |
| `enabled` | `true` | `false` removes the step |

Patterns: `*` and `?` stay within one folder, `**` crosses folders, a folder name means everything in it, and `!pattern`
takes files out again.

Node.js install steps always run before your steps. For Maven, `verify` can be changed the same way, but the image needs it
to stay enabled and without its own `outputs`.

## `[image]`

| Setting | Default | Meaning |
|---|---|---|
| `enabled` | `true` | `false` stops after the steps |
| `name` | the project's name | May include a registry and a tag |
| `base` | `node:22-slim` or `eclipse-temurin:VERSION-jre` | Image to build on |
| `include` | none | Source files to add |
| `cmd` | the `start` script, or the jar | Start command, as a list |
| `env` | Node.js: `NODE_ENV=production` | Table of variables |
| `user` | `node` or `1000:1000` | User that runs the app |
| `needs` | every step | Steps the image waits for and takes files from |
| `builder` | `"native"` | `"buildkit"` uses your Dockerfile |
| `dockerfile` | `"Dockerfile"` | For `buildkit` |
| `run` | none | Your own command, run on your machine instead |

## `[worker]`

| Setting | Default | Meaning |
|---|---|---|
| `image` | `node:22-slim` or `maven:3.9-eclipse-temurin-VERSION` | Where steps run. Must be based on Debian or Ubuntu |
| `jobs` | one per CPU, at most one per GiB of Docker's memory | Steps to run at once |

## Command line

```
ciforge [run|plan|stop|clean|help] [options] [step...]
```

| Option | Meaning |
|---|---|
| `-C DIR` | Project folder |
| `--push` | Push the image |
| `--tag TAG` | Tag to use instead of `latest` |
| `--jobs N` | Steps to run at once |
| `--no-cache` | Run every step |
| `-v` | Show the output of steps that pass |

`stop` removes the project's worker container and keeps its caches. `clean` also deletes its volume, and the cache of all
projects.

The cache is in `~/.cache/ciforge`; set `CIFORGE_CACHE` to move it.
