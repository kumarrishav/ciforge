# Contributing

Bug reports and pull requests are welcome. For a large change, please open an issue first.

## Build and test

Install Blood 0.0.25 and Docker as described in the [README](README.md#install), then:

```sh
blood pkg fetch                          # once, downloads the two libraries
blood check                              # types and ownership
blood test                               # unit tests
blood build ciforge.main -o ./ciforge
tests/e2e.sh                             # real pipelines in Docker; needs npm for the pnpm group
tests/e2e.sh steps                       # one group; the script's first lines list them all
tests/screen.py 80 30 3 ./ciforge -C examples/node-api   # what a terminal shows after 3s and at the end
tests/bench.sh                           # compare with npm ci plus docker build
```

Most groups set `CIFORGE_WORKER_IMAGE`, which replaces the default worker, to test containers. `host` tests a Linux
machine's own tools; on a Mac, a Docker volume plays that machine. `native` tests a Mac's own tools, and only runs there.

`blood guide` explains the language.

## Code layout

| File | Role |
|---|---|
| `main.blood` | Command line, cache lookup, output |
| `config.blood` | `ciforge.toml` |
| `project.blood` | Reads `package.json`, `pom.xml` and source files |
| `plan.blood` | Steps, order and cache keys. Runs nothing |
| `engine.blood` | Schedules and runs steps |
| `worker.blood` | The worker container and the sandbox script |
| `native.blood` | Running steps directly on a Mac |
| `image.blood` | Image layers, config and manifest |
| `ui.blood` | Live view, plain output and color |
| `prune.blood` | Removing old results, workers and downloads |
| `store.blood` | The cache shared between machines, and its contract |
| `cond.blood` | The `if` language |
| `env.blood` | Which shell variables a step gets |
| `glob.blood`, `util.blood` | Patterns, hashing, processes |

## Please keep

- **No wrong cache hits.** Anything that can change a step's result belongs in its key.
- **No config needed** for ordinary projects, and a way to override every default.
- GitHub checks every push on Ubuntu, and `main` on a Mac once a day. For changes to how steps run on a Mac, run
  `tests/e2e.sh native cachenative partsnative` on one first.
- A test for each fix: a unit test for planning and parsing, `tests/e2e.sh` for anything that touches Docker.
- Documentation that matches the behaviour.
