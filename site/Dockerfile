# Ruby and Node, because Node draws the pages and emails.
FROM ruby:3.4-slim AS base
WORKDIR /app
ENV OBA_ENV=production BUNDLE_DEPLOYMENT=1 BUNDLE_WITHOUT=development:test
COPY --from=node:22-slim /usr/local/bin/node /usr/local/bin/node
RUN apt-get update && apt-get install -y --no-install-recommends sqlite3 && rm -rf /var/lib/apt/lists/*

FROM base AS build
RUN apt-get update && apt-get install -y --no-install-recommends build-essential git libyaml-dev
COPY --from=node:22-slim /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm
# oba is used from a folder on your computer. compose.yaml passes it in as "oba".
COPY --from=oba . /oba
ENV OBA_PATH=/oba
COPY Gemfile Gemfile.lock ./
# The lock file has the path on your computer, so this image makes its own.
RUN rm Gemfile.lock && BUNDLE_DEPLOYMENT= BUNDLE_PATH=vendor/bundle bundle install && cp Gemfile.lock /
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN mv /Gemfile.lock Gemfile.lock
RUN BUNDLE_PATH=vendor/bundle bundle exec oba build
RUN rm -rf node_modules

FROM base
COPY --from=build /oba /oba
ENV OBA_PATH=/oba BUNDLE_DEPLOYMENT=
ENV BUNDLE_PATH=vendor/bundle
RUN useradd --create-home app && mkdir data tmp && chown app:app data tmp
COPY --from=build /app /app
RUN chown app:app data
USER app
VOLUME /app/data
EXPOSE 3000
HEALTHCHECK CMD ruby -rnet/http -e "exit Net::HTTP.get_response(URI('http://127.0.0.1:3000/up')).is_a?(Net::HTTPSuccess)"
CMD ["bundle", "exec", "oba", "start", "--migrate"]
