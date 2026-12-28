# Security

**Only build code you trust.** Don't use ciforge for pull requests from strangers.

**On a Mac, and on Linux without Docker, steps run as you, without a sandbox**, unless `[worker] image` names an image. They can do whatever you can.

On Linux with Docker, and in containers, each step runs as an unprivileged user without capabilities, in its own mount and process
namespaces, and can't see the cache. That keeps ordinary steps apart. It is not a boundary against hostile code:

- The worker container has `SYS_ADMIN`, and runs without seccomp and AppArmor profiles, because it mounts file systems.
- **On Linux, steps can by default read whatever the user running ciforge can read**, including SSH keys and cloud
  credentials. They can't change it. Set `[worker] image` to an image to hide it.
- Steps can reach the network, including the network of other steps in the same worker.
- Maven steps, and Node.js installs, can write to download caches that later runs of the same project use.
- With `[cache]`, whoever can write to the shared cache can change what you build. See
  [Who can write to it](docs/caching.md#who-can-write-to-it).
- `[image] run`, `[cache] get`, `[cache] put` and `builder = "buildkit"` run on your machine with your permissions.
- ciforge is written in a pre-alpha language and hasn't been reviewed independently.

Variables in `pass_env` reach the step without appearing in process lists. A step can still print them, and
ciforge shows its output, including in your CI's log. `-q` hides the output of steps that pass. Values written to `$CIFORGE_ENV` are stored in `~/.cache/ciforge`. Logs are kept in `~/.cache/ciforge/logs`,
readable only by your user.

## Reporting a problem

Please report vulnerabilities privately with **Report a vulnerability** on this repository's Security tab, not in a
public issue. Only the latest version gets fixes.
