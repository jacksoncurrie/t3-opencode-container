<img src="https://raw.githubusercontent.com/pingdotgg/t3code/main/assets/prod/t3-black-web-icon-192x192.png" width="56" alt="T3 Code">

# t3-opencode-container

The [T3 Code](https://t3.codes) server with the
[opencode](https://opencode.ai) coding agent, in one disposable container.
Point it at your GitLab (HTTPS + token) and your LiteLLM relay, mount `~/code`
at the same path inside, and drive it from the browser at
`http://127.0.0.1:3773`. Nothing is installed on the host, and the container
can be thrown away without losing your repos.

Sibling of [paseo-pi-container](https://github.com/jacksoncurrie/paseo-pi-container) —
same design, different harness.

![T3 Code UI](https://raw.githubusercontent.com/pingdotgg/t3code/main/.github/readme/hero.webp)

<p>
<img src="https://img.shields.io/badge/Docker-compose-2496ED?logo=docker&logoColor=white" alt="Docker">
<img src="https://img.shields.io/badge/GitLab-HTTPS%20%2B%20token-FC6D26?logo=gitlab&logoColor=white" alt="GitLab">
<img src="https://img.shields.io/badge/LiteLLM-relay-1E88E5" alt="LiteLLM">
</p>

## Setup

1. Clone and create the config dir:

   ```bash
   git clone https://github.com/jacksoncurrie/t3-opencode-container.git
   cd t3-opencode-container
   mkdir -p ~/.config/t3-opencode && chmod 700 ~/.config/t3-opencode
   ```

2. Copy the example configs:

   ```bash
   cp t3.env.example ~/.config/t3-opencode/t3.env && chmod 600 ~/.config/t3-opencode/t3.env
   cp gitconfig.example ~/.config/t3-opencode/gitconfig
   cp opencode.jsonc.example ~/.config/t3-opencode/opencode.jsonc
   cp t3code-settings.json.example ~/.config/t3-opencode/t3code-settings.json
   ```

3. Edit them:

   - `t3.env`: `T3CODE_AUTH_TOKEN` (generate: `openssl rand -hex 32`),
     `RELAY_BASE_URL` (ends in `/v1`),
     `LITELLM_API_KEY`, `PRIMARY_MODEL_ID`, `SMALL_MODEL_ID`, `GITLAB_HOST`,
     `T3_CODE` if your repos are not in `~/code` (absolute path, no `~`), and
     `CF_ACCESS_CLIENT_ID` / `CF_ACCESS_CLIENT_SECRET` if your relay is behind
     Cloudflare Access.
   - `opencode.jsonc`: the relay's model ids you want listed in the picker.
   - `gitconfig`: your name, email and GitLab host (the credential helper must
     match `GITLAB_HOST`).
   - `t3code-settings.json` is a template — the entrypoint fills it in.

4. Start it (compose builds the image on first run):

   ```bash
   docker compose --env-file ~/.config/t3-opencode/t3.env up -d
   ```

5. Open <http://127.0.0.1:3773>, enter `T3CODE_AUTH_TOKEN` when it asks, then
   add a project for a repo under `T3_CODE` (same path as on the host) and pick
   `OpenCode`. It is already pointed at your relay.

Authenticate GitLab once, interactively — no token in any env file:

```bash
docker compose --env-file ~/.config/t3-opencode/t3.env exec t3-opencode glab auth login --hostname gitlab.example.com
```

## Day to day

```bash
C="docker compose --env-file ~/.config/t3-opencode/t3.env"
$C logs -f t3-opencode      # logs
$C up -d --build            # after editing the Dockerfile, configs or pins
$C down                     # stop (state in ~/.local/state/t3-opencode/home survives)
```

If anything misbehaves, the logs say so. One check worth knowing:

```bash
$C exec t3-opencode env GIT_TERMINAL_PROMPT=0 git ls-remote https://gitlab.example.com/group/repo.git
```

t3 and opencode call git with no TTY; if this hangs or asks for a password,
the agents will fail the same way.

## Notes

- **Permissions are `allow` inside the container** for bash/edit/webfetch.
  The container is the sandbox, not the UI: everything it can reach — `~/code`,
  the state volume, the relay key — is readable by the agent.
- **SELinux** hosts: add `:Z` to the two repo/home `volumes:` entries in
  `docker-compose.yml` (`getenforce` prints `Enforcing`).
- **Linux uid ≠ 1001:** the container runs as `t3` (uid 1001), so files it
  writes are owned by uid 1001 on the host. Add `user: "$(id -u):$(id -g)"`
  to the service if that isn't you.
- **No SSH.** Auth is HTTPS + token via `glab auth git-credential`, wired up in
  `gitconfig`. t3's clone UI produces SSH-form URLs; the entrypoint rewrites
  them to HTTPS for `GITLAB_HOST`.
- **Apple Silicon:** build natively for `arm64`. opencode's postinstall runs the
  downloaded binary to verify it, and that fails under amd64 emulation (the
  build logs `image platform (linux/amd64) does not match the expected platform
  (linux/arm64)`). If an amd64 `node:24-trixie-slim` is cached, `podman rmi
  node:24-trixie-slim` and rebuild; coach podman with
  `DOCKER_DEFAULT_PLATFORM=linux/arm64`.
- **Internal CA:** drop the PEM in `ca/`, add `CA_CERT_FILE=your-ca.crt` to
  `t3.env`, and `up -d --build`. Add
  `NODE_EXTRA_CA_CERTS=/usr/local/share/ca-certificates/internal-ca.crt` if Node
  needs it.
- **Config edits need a restart:** `~/.config/t3-opencode/*` is mounted `:ro`
  and copied into the container on boot, so `up -d` (or `restart`) picks up
  changes.
- **Per-repo config wins:** a copied-in repo's `opencode.json` can override
  providers, MCP servers and permissions — repos are trusted, not sandboxed.
- **Don't `exec -u root`** — root-owned files in `/home/t3` the server cannot
  replace. Plain `$C exec t3-opencode …` already runs as you.
- **State grows:** `~/.local/share/opencode/{log,snapshot,repos,tool-output}` on
  the state volume; wipe the state dir if you want a clean slate.

## Files

| Path | What |
|---|---|
| `Dockerfile` | Node 24 + `t3` + `@opencode/cli` + `bun` + `glab`, optionally an internal CA |
| `entrypoint.sh` | opencode config, t3 text-gen patch, git rewrites, exec t3 |
| `docker-compose.yml` | one service: mounts, port, env |
| `t3.env.example` | env keys (secrets live in `~/.config/t3-opencode/`, never here) |
| `opencode.jsonc.example` | opencode relay provider, policies, permissions, MCP |
| `t3code-settings.json.example` | t3 text-generation model selection template |
| `gitconfig.example` | git identity + glab credential helper |
| `ca/` | drop an internal CA PEM here |

## Podman

Rootless Podman maps user ids differently from Docker, so run compose with
`keep-id`. The container user is 1001 (not 1000), so pin the uid/gid:

```bash
PODMAN_USERNS=keep-id:uid=1001,gid=1001 podman-compose --env-file ~/.config/t3-opencode/t3.env up -d
```

Podman machine on macOS needs the same; everything else (the compose file,
`t3.env`, the mounts) is the same.

## License

MIT
