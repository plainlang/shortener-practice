# Builds the regenerated shortee code (the folder code/ of a render) into the image that Cloud Run runs.
# The build context is that folder; this file is not part of it. The build does not use a lockfile: pnpm
# resolves the versions in the ranges of package.json at build time.

FROM node:22-slim AS build
WORKDIR /app
RUN corepack enable
COPY . .
# The agent sometimes writes a pnpm-lock.yaml into the regenerated code. It is removed: it comes from a
# different pnpm version, and it can have a package that this pnpm refuses (a package published less than
# one day ago), which stops the build.
# The build scripts of esbuild and @parcel/watcher (dev tooling) are not needed; skip them without failing.
RUN rm -f pnpm-lock.yaml && pnpm install --config.strict-dep-builds=false
RUN pnpm build && pnpm prune --prod

FROM node:22-slim
WORKDIR /app
ENV NODE_ENV=production
COPY --from=build /app/package.json ./
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
USER node
# Cloud Run sets PORT (8080); the app reads it.
CMD ["node", "dist/server.js"]
