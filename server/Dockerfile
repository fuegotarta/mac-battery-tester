FROM node:24-bookworm-slim
ENV NODE_ENV=production HOST=0.0.0.0 DB_PATH=/data/reports.sqlite
WORKDIR /app
COPY --chown=node:node server.mjs validation.mjs package.json ./
USER node
EXPOSE 8080
CMD ["node", "server.mjs"]
