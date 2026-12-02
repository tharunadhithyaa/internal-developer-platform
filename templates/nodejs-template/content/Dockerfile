FROM node:24-alpine

WORKDIR /app

ENV NODE_ENV=production \
    PORT=8080

COPY package*.json ./
RUN if [ -f package-lock.json ]; then \
      npm ci --omit=dev; \
    else \
      npm install --omit=dev --no-audit --no-fund; \
    fi

COPY src ./src

RUN chown -R node:node /app
USER node

EXPOSE 8080

CMD ["node", "src/server.js"]
