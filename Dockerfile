# Server i s webovou verzí appky v jednom kontejneru.
# Data jsou v /data a musí tam být připojený trvalý disk, jinak zmizí s kontejnerem.

FROM debian:trixie-slim AS web
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch 3.50.4 https://github.com/flutter/flutter.git /opt/flutter
ENV PATH=/opt/flutter/bin:$PATH
RUN flutter config --no-analytics && flutter precache --web
WORKDIR /app
COPY app/pubspec.yaml app/pubspec.lock ./
RUN flutter pub get
COPY app/ ./
RUN flutter build web --release --no-web-resources-cdn

FROM rust:1-slim-trixie AS server
RUN apt-get update && apt-get install -y --no-install-recommends gcc g++ make cmake && rm -rf /var/lib/apt/lists/*
WORKDIR /server
COPY server/ ./
RUN cargo build --release --locked

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=server /server/target/release/poznamkovac-server /usr/local/bin/
COPY --from=web /app/build/web /srv/web
ENV POZNAMKOVAC_DATA=/data POZNAMKOVAC_WEB=/srv/web POZNAMKOVAC_ADRESA=0.0.0.0:8080
VOLUME /data
EXPOSE 8080
CMD ["poznamkovac-server"]
