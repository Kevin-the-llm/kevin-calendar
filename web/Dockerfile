# The web build of the app, served as static files. The build context is the
# repo root:
#
#   docker build -f web/Dockerfile .

# Stage 1: the Flutter web build, with the same image and Flutter as CI.
FROM ghcr.io/cirruslabs/flutter@sha256:46691e311715845de03a3ba4753a475476936805b29431b1f00f1816981033f8 AS build
COPY scripts/install-flutter.sh /tmp/install-flutter.sh
RUN sh /tmp/install-flutter.sh /opt/flutter-pinned
ENV PATH=/opt/flutter-pinned/bin:$PATH
WORKDIR /src/app
COPY app/ .
# The page loads nothing from other hosts (the CSP in nginx.conf blocks it),
# so CanvasKit and the fallback fonts are served from here too.
RUN git config --global --add safe.directory '*' \
 && flutter pub get --enforce-lockfile \
 && sh tool/fetch_fallback_fonts.sh \
 && flutter build web --release --no-web-resources-cdn --no-source-maps

# Stage 2: nginx as a non-root user (uid 101) on port 8080.
FROM nginxinc/nginx-unprivileged:1.30.6-alpine-slim@sha256:5d8bb9437d74a600ec5dbf90c035451c724dc33eac8d3a71078f6f8612c345f6
COPY web/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /src/app/build/web/ /usr/share/nginx/html/
EXPOSE 8080
