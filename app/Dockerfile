# syntax=docker/dockerfile:1
# Use the official Node.js image as the base

FROM node:25.9.0-bookworm-slim AS base
WORKDIR /usr/src/app
COPY package.json package-lock.json ./

# Production dependencies only. Dev tools never land in this stage.
FROM base AS deps
RUN --mount=type=cache,target=/root/.npm \
    npm ci --omit=dev

# All dependencies, including dev tools such as nodemon.
FROM base AS deps-dev
RUN --mount=type=cache,target=/root/.npm \
    npm ci

# Dev image: full install. Build with: docker build --target dev -t vervium:dev .
FROM base AS dev
COPY --from=deps-dev /usr/src/app/node_modules ./node_modules
COPY *.js ./
COPY views ./views
USER node
EXPOSE 8080
CMD ["npm", "run", "dev"]

# Prod image is the default target. It omits devDependencies.
FROM base AS prod
COPY --from=deps /usr/src/app/node_modules ./node_modules
COPY *.js ./
COPY views ./views
USER node
EXPOSE 8080
CMD ["npm", "start"]
