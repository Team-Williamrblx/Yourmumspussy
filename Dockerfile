FROM node:24-alpine

ARG NODE_OPTIONS="--max-old-space-size=1536"
ENV NODE_OPTIONS="${NODE_OPTIONS}"
ARG DATABASE_CONFIGURED=false
ENV NEXT_PUBLIC_DATABASE_CHECK=${DATABASE_CONFIGURED}
ENV NEXT_TELEMETRY_DISABLED=1

WORKDIR /usr/src/app

RUN corepack enable
RUN corepack prepare pnpm@11.22.0 --activate

COPY --chown=node:node package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY --chown=node:node prisma ./prisma/

RUN pnpm install --frozen-lockfile

RUN pnpm exec prisma generate

COPY --chown=node:node . .

RUN --mount=type=cache,target=/usr/src/app/.next/cache \
    SESSION_SECRET=build-only-placeholder pnpm run build

RUN chown -R node:node /usr/src/app

COPY --chmod=755 docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh

USER node

EXPOSE 3000

ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["sh", "-c", "exec ./node_modules/.bin/next start -H 0.0.0.0 -p \"${PORT:-3000}\""]
