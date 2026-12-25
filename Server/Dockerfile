FROM node:22-alpine
WORKDIR /srv/dilo
COPY --chown=node:node Server/server.mjs ./Server/server.mjs
COPY --chown=node:node Dilo/Resources/Catalog.json ./Dilo/Resources/Catalog.json
ENV HOST=0.0.0.0 PORT=8787
USER node
EXPOSE 8787
CMD ["node","Server/server.mjs"]
