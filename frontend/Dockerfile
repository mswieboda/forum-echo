# Development image: the source is bind-mounted by docker-compose.yml, so code edits hot-reload.
FROM node:26-slim

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci

COPY . .

EXPOSE 5173
CMD ["npm", "run", "dev"]
