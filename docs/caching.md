# Caching

ciforge caches on three levels. Only the first is on by default, and usually the second is worth adding in CI.

| Level | Saves | Set up |
|---|---|---|
| [This machine](#on-this-machine) | Anything that ran here before | Nothing |
| [Shared between machines](#share-results-between-machines) | Anything that ran on *any* machine | `[cache]` |
| [A tool's own cache](#keep-a-tools-own-cache) | Part of a step that does run | `cache` on that step |

Measured with the included samples on a busy M1 laptop, where each run is a "new machine" with nothing cached locally and the
Docker images already pulled. Treat these as rough.

| | Node.js, no shared cache | Node.js, shared | Spring Boot, no shared cache | Spring Boot, shared |
|---|---|---|---|---|
| Same code as before | 14 to 18s | about 1s | 34s | 1.3s |
| One file edited | 15 to 18s | about 5s | about 34s | 10s |

The first run stores its results, which adds 1 to 3s.

## On this machine

A step runs only if its key is new. The key covers the command, the contents of its input files, its variables, the tools'
versions and the steps it needs. [More about keys](how-it-works.md#cache-keys).

Results are in `~/.cache/ciforge`. Don't copy that folder between machines: much of it only makes sense where it is. Use
`[cache]` instead.

## Share results between machines

### With a folder

```toml
[cache]
folder = "/mnt/ci-cache"
```

Use a network drive, or any folder that your CI system saves and restores. A relative path is inside your project;
ciforge never treats it as source, but add it to `.gitignore`. `~/` works too.

For example, on GitHub's own runners:

```toml
[cache]
folder = ".ciforge-cache"
```

```yaml
- uses: actions/cache@v4
  with:
    path: .ciforge-cache
    key: ciforge-${{ runner.os }}-${{ github.sha }}
    restore-keys: ciforge-${{ runner.os }}-
- run: ciforge
  env:
    CIFORGE_CACHE_GB: 2      # keeps what is uploaded small
```

ciforge trims the folder once a day, by the [same limits](configuration.md#cache-size) as its own cache.

### With your own commands

`get` and `put` connect any storage:

```toml
[cache]
get = "aws s3 cp --only-show-errors s3://my-bucket/ciforge/$CIFORGE_KEY $CIFORGE_FILE"
put = "aws s3 cp --only-show-errors $CIFORGE_FILE s3://my-bucket/ciforge/$CIFORGE_KEY"
if = "env.CI"                      # laptops don't need access
put_if = "branch == 'main'"        # other branches only read
```

| Storage | `get` | `put` |
|---|---|---|
| Google Cloud | `gcloud storage cp gs://my-bucket/$CIFORGE_KEY $CIFORGE_FILE` | `gcloud storage cp $CIFORGE_FILE gs://my-bucket/$CIFORGE_KEY` |
| A web server that accepts `PUT` | `curl -fsS -o $CIFORGE_FILE https://cache.example.com/$CIFORGE_KEY` | `curl -fsS -T $CIFORGE_FILE https://cache.example.com/$CIFORGE_KEY` |

### Settings

| Setting | Default | Meaning |
|---|---|---|
| `folder` | none | The shared folder. Use this, or `get` and `put` |
| `get` | none | Shell command that fetches `$CIFORGE_KEY` into `$CIFORGE_FILE` |
| `put` | none | Shell command that stores `$CIFORGE_FILE` as `$CIFORGE_KEY`. Without it, the cache is only read |
| `if` | always | Use the shared cache only when this is true. [Conditions](configuration.md#conditions) |
| `put_if` | always | Store results only when this is true. Works with `folder` too |

### The contract

**What ciforge promises your commands**

- They run with `sh`, in the project folder, with your shell's variables. Nothing is typed into them.
- `$CIFORGE_KEY` contains only letters, digits and `/`, such as `v1/blobs/9f86d0…`. The same key always means the same thing,
  on every machine. `v1` changes if the format does.
- Several run at the same time, up to one per CPU.
- A file is stored before anything that refers to it.

**What your commands promise ciforge**

- `get` exits with 0 after writing the file. Any other exit code means "not found", and the step runs as usual.
- `put` exits with 0 once the file is stored. Otherwise ciforge shows the last line of its output as a warning. The build
  still passes.
- `put` may be called again for a key that exists. Replacing it is right.

| Key | Content | Replaced? |
|---|---|---|
| `v1/steps/KEY` | A step's result: a few hundred bytes of JSON, including what it wrote to `$CIFORGE_ENV` | never |
| `v1/blobs/SHA256` | A `.tar.gz` with files a step kept, `node_modules`, or a tool's cache | never |
| `v1/deps/KEY` | Which archive holds `node_modules` for a lockfile | never |
| `v1/kept/KEY` | Which archive holds the latest tool cache or Maven downloads | yes |
| `v1/bases/KEY` | Description of the base image | never |
| `v1/have/SHA256` | A mark that an archive is stored. Only with `get` and `put` | yes |

- **You may delete anything at any time**, for example with an expiry rule on the bucket. It costs time, never correctness.
- **Archives are checked** against their name. A damaged one counts as not found.
- **It can't slow you down forever.** A lookup gets 30 seconds, an archive 5 minutes, storing 10 minutes. If a lookup is too
  slow, or `get` can't run at all, ciforge says so and continues without the shared cache.
- **It's only asked when needed.** If this machine has everything, ciforge doesn't contact it. Archives are fetched only if a
  step that runs needs them.

### What two machines need in common

Results are shared when the tools match: the same versions of Node.js and npm or pnpm, or Java and Maven, the same
operating system version and processor type, and the same project and `ciforge.toml`. Where the tools are installed doesn't
matter. A Mac laptop therefore doesn't share step results with a Linux server. With the same `[worker] image` on both, it can,
if the processor type matches too.

### Who can write to it

**Anyone who can write to the shared cache can change what you ship.** Archives are checked, but the small files that name
them are trusted. Give write access only to CI jobs you trust, and use `put_if` to keep other branches from storing.

It holds build output, `node_modules` and values written to `$CIFORGE_ENV`, so protect it like your source code. It never
holds variables from `env` or `pass_env`, or logs.

## Keep a tool's own cache

When a step has to run, its tool can often reuse work from last time. Name its cache folder:

```toml
[step.build]
cache = [".next/cache"]

[step.lint]
run = "npx eslint . --cache --cache-location .cache/eslint"
cache = [".cache/eslint"]
```

- The step starts with the files from its last passing run, and ciforge keeps the new ones.
- They never go into the image, even if they are inside a folder that does.
- With `[cache]`, they are shared between machines as well.
- `ciforge --no-cache` starts without them. Use it if a tool's cache seems broken.

| Tool | `cache` | Also needed |
|---|---|---|
| Next.js | `.next/cache` | |
| Vite, Vitest, Babel | `node_modules/.cache`, `node_modules/.vite` | |
| ESLint | `.cache/eslint` | `--cache --cache-location .cache/eslint` |
| `tsc --noEmit` | `.cache/tsc` | `--incremental --tsBuildInfoFile .cache/tsc/info` |
| Playwright browsers | `.cache/browsers` | `env = { PLAYWRIGHT_BROWSERS_PATH = ".cache/browsers" }` |

Only name what a tool can lose without harm. In particular, don't keep TypeScript's build info for a `tsc` that writes files:
it would skip files that it thinks are still there.

Paths are inside the project. If a tool keeps its cache elsewhere, most have a setting or variable to move it, as Playwright
does above.

**You don't need this for packages.** `node_modules`, and Maven's downloads on Linux and in containers, are handled for you.
On a Mac, Maven uses your own `~/.m2`, which ciforge never shares.
