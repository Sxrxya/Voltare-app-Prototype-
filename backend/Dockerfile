# Minimal Node.js LTS production image for Google Cloud Run
FROM node:22-slim AS production

ENV NODE_ENV=production
ENV PORT=8080

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force

COPY src ./src

# Run as non-root user
RUN chown -R node:node /app
USER node

EXPOSE 8080

CMD ["node", "src/server.js"]
