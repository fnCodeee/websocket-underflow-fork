# underflow-realtime — WebSocket push server for Underflow
# Target: Amlogic meson64 STB (Armbian, linux/arm64 / aarch64)
#
# Pinned to node:22-alpine3.20. The official node image ships linux/arm64
# builds, so this works natively on the meson64 STB — no amd64 emulation.
# Pin the tag (do NOT use :latest) so a future base-image bump does not
# silently change the runtime.
FROM node:22-alpine3.20

# Non-root. The "node" user (UID 1000, GID 1000) already exists in the
# alpine base image, so no useradd is needed. The compose file runs the
# container as 1000:1000 to match.
USER node

# server.js computes its .env path as path.join(__dirname, "..", "backend-php",
# ".env"). Node's path.join CLAMPS at the filesystem root: "../" from "/app"
# resolves to "/backend-php/.env", not "/app/backend-php/.env". So we place
# server.js one level deeper (/app/app/) — there __dirname="/app/app", and the
# computed path becomes /app/backend-php/.env, which is exactly where the
# compose bind-mount provides the .env file. server.js itself is UNCHANGED.
WORKDIR /app/app

# Copy deps first (cached layer) and install only the runtime dep (ws).
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --no-audit --no-fund

COPY server.js ./

# The sibling directory that holds the runtime-provided .env. The compose
# mount writes the host secret file here (read-only). Do NOT bake a secret
# into this layer — the file itself comes from the host at run time.
RUN mkdir -p /app/backend-php

ENV REALTIME_PORT=8080
EXPOSE 8080

# alpine slim image has no wget/curl, so the healthcheck uses node itself.
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD node -e "require('node:http').get('http://127.0.0.1:'+(process.env.REALTIME_PORT||8080)+'/health', r => { process.exit(r.statusCode === 200 ? 0 : 1) }).on('error', () => process.exit(1))"

# server.js now lives at /app/app/server.js, so the entrypoint must name it
# there (WORKDIR is /app/app, so a bare "server.js" would also work, but an
# absolute path is unambiguous and independent of the working dir).
CMD ["node", "/app/app/server.js"]
