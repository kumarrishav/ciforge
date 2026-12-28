# How it works

```
project files + ciforge.toml
        │
      plan        steps, their order, and one cache key each
        │
   check cache    nothing to do? stop here, without starting a container
        │
     worker       one long-lived Linux container per project
   ┌────┼────┐
 lint test build  each in its own sandbox, in parallel
   └────┼────┘
      image       new layers only, then `docker load`
```

## Cache keys

A step's key is a SHA-256 hash of its command, the paths, modes and contents of its input files, the dependency install it
uses, its environment, the versions of the tools or the worker image's id, and the keys of the steps it needs. If a passing result with that key is
stored, the step is skipped. Failures are never stored.

Files come from `git ls-files`: tracked and new files, minus ignored ones. Outside Git, every file counts.

Steps see only their declared inputs. That is what makes skipping safe: a step can't quietly depend on a file that isn't
part of its key. The network is the exception, because it isn't blocked. A step that downloads something changeable can
be stale, and so can a Maven SNAPSHOT dependency.

## Scheduling

Each step starts when everything it needs has passed and a job slot is free. The limit is one job per CPU, and at most one
per GiB of Docker's memory. After a failure, running steps finish and nothing new starts.

## Sandbox

The worker is a container even when steps use the machine's own tools. In that case it builds each step a root folder from
the machine's own folders, mounted read-only.

It stays up between runs, so a step costs a process, not a container start. For each step, ciforge:

1. mounts an overlay at `/app`: source files, files kept by needed steps, then `node_modules`
2. gives it a private `/tmp` and its own process and mount namespaces
3. hides the cache and other steps' files
4. drops to an ordinary user with no capabilities (yours with the machine's tools, otherwise 1000), and runs the command

Everything a step writes lands in the overlay's upper layer. That is how parallel steps stay apart, and how ciforge knows
what a step produced. See [SECURITY.md](../SECURITY.md) for what this does not protect against.

## On a Mac, or without Docker

macOS has no overlays or namespaces, and on Linux Docker provides them. Without them, steps run as ordinary processes of yours. Each gets a private copy of the project
and `node_modules`. A Mac's file system shares the data between copies, so making one is quick; most Linux disks can't. What a step wrote is found by
looking for files that changed since it started. When it ends, everything it started is stopped.

This keeps parallel steps apart, but it isn't a sandbox.

## Images

Kept files are packed with fixed order, times and owner, so the same files give the same layer. ciforge reads the base
image's manifest once, adds its own layers and settings, and loads an archive holding only the new layers. Docker already
has the rest.

Dependencies get their own layer below your code, because they change least. For Spring Boot, the jar is unpacked into
`lib/` and `classes/`, and started directly with the class path from the jar.

Node.js images from the same input are identical. Maven usually writes the build time into plain jars, so those images can
differ; set `project.build.outputTimestamp` in `pom.xml` to avoid that.

## Not solved yet

Compilers start cold on every run, which is most of the time after an edit. Keeping them warm is the next step.
