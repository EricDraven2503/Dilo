FROM node:22-alpine
WORKDIR /srv/dilo
COPY Server/package*.json ./Server/
RUN npm --prefix Server ci --omit=dev --ignore-scripts --no-audit --no-fund \
    && mkdir /home/node/.dilo && chown node:node /home/node/.dilo
COPY --chown=node:node Server/*.mjs ./Server/
COPY --chown=node:node Dilo/Resources/Catalog.json ./Dilo/Resources/Catalog.json
ENV DILO_CONTAINER=1
USER node
EXPOSE 8787
CMD ["node","Server/server.mjs"]
