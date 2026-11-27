# Deploy underflow-realtime on an Amlogic meson64 STB

Target host (verified):
```
uname -a
Linux trust-me 6.18.2-current-meson64 #1 SMP PREEMPT ... aarch64 aarch64 aarch64 GNU/Linux
```
Architecture is `linux/arm64` (aarch64). The `node:22-alpine3.20` base
image ships an arm64 build, so this runs natively — no amd64 emulation.

## Files in this repo
- `Dockerfile` — builds a small arm64 image, runs as non-root (UID 1000).
- `docker-compose.yml` — service `realtime`, port 8080, healthcheck,
  log rotation, memory/CPU caps, read-only `.env` mount.
- `.env.example` — template for the secret file (fill in yourself).
- `backend-php/.env` — tracked EMPTY placeholder (dev convenience only).
  `.gitignore` and `.dockerignore` ensure no real secret is ever committed
  or baked into the image.

## How the JWT_SECRET is handled (the part that can fail startup)
`server.js` does NOT read `JWT_SECRET` from an environment variable. It
reads the file `path.join(__dirname, "..", "backend-php", ".env")`.

**Gotcha that cost a debugging session:** Node's `path.join` clamps at the
filesystem root. If `server.js` is at `/app`, then `../backend-php/.env`
resolves to `/backend-php/.env` (root), **not** `/app/backend-php/.env` —
and the container exits FATAL every start. The Dockerfile therefore places
`server.js` one level deeper, at `/app/app/`, so `__dirname` is `/app/app`
and the path becomes `/app/backend-php/.env`. The `backend-php/` dir is
created at `/app/backend-php` and the compose bind-mount writes the host
secret file there (read-only). `server.js` itself is **unchanged**.

Trade-off (the "safe" option you asked for):
- Pro: `server.js` is unchanged; auth logic, ports, and project layout are
  exactly as they are today.
- Pro: the secret never enters the image, the Dockerfile, or git.
- Con: the container is **stateful to a host file** — if the host file is
  missing or empty at `docker compose up`, the container exits FATAL.
- Con: you must keep the mounted `JWT_SECRET` byte-identical to the one
  the PHP backend uses, or every browser auth is rejected.

If you later want env-var injection instead (option b from your brief),
that is a `server.js` change and needs your approval — do NOT do it
quietly.

## Build & run on the STB
```
# 1. Get the source onto the STB (or build on a workstation and transfer)
cd /path/to/websocket-underflow

# 2. Create the host secret file (the mount source)
mkdir -p ~/.config/underflow
cp .env.example ~/.config/underflow/realtime.env
chmod 600 ~/.config/underflow/realtime.env
# edit ~/.config/underflow/realtime.env -> set JWT_SECRET=<same as PHP>

# 3. Build the arm64 image. `docker compose build` builds the image the
#    service actually runs (:local, per `image:` in the compose file), so
#    use that, not a separately-tagged `docker build`.
docker compose build

# 4. Run
docker compose up -d

# 5. Verify
curl http://127.0.0.1:8080/health
# expected: {"ok":true,"connections":0}

# 6. Watch startup logs for FATAL
docker logs underflow-realtime
```

### Building on a non-arm64 workstation (e.g. your x86 laptop)
If you build on a machine that is **not** arm64, Docker needs QEMU user
emulation to run the arm64 build steps (`npm ci`, etc.):
```
docker run --rm --privileged multiarch/qemu-user-static --reset -p yes
```
(On the STB itself this is unnecessary — it's arm64 natively.)
Verified end-to-end on an x86 host with QEMU: `docker compose build` +
`up -d` → `/health` returned `{"ok":true,"connections":0}`, container
`Up (healthy)`, running as `node (uid=1000)`.

## STB resource notes
- `mem_limit: 256m` / `memswap_limit: 256m` keep the container from OOMing
  the box. `cpus: 0.50` caps CPU.
- `logging: json-file` with `max-size: 5m`, `max-file: 3` so eMMC does not
  fill up.
- `restart: unless-stopped` + `init: true` for clean shutdown / SIGTERM
  handling (the server registers a `shutdown` handler on SIGTERM).
- A set-top box is not a 24/7 server: power loss or a firmware update
  kills this container. There is no auto-recovery beyond `unless-stopped`.
  For anything that must be up around the clock, prefer a VPS.

## If you later switch to Cloudflare Tunnel (the recommended STB-1 path)
Point a `cloudflared` tunnel at `http://localhost:8080` on the STB and let
browsers connect to `wss://ws.your-domain/` instead of a raw public IP.
That removes the need for a public IP / port-forward and gives you free
TLS (wss). The compose file does not change; only how the outside world
reaches the container does.

## Do not
- Do not edit `server.js`, `package.json`, the port, or the auth logic
  without the owner's approval.
- Do not set `JWT_SECRET` in the Dockerfile, the image, or this compose
  file, and never commit a filled-in `.env`.
