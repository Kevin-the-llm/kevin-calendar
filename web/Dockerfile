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
# The page loads nothing from other hosts (the CSP in nginx.conf.template blocks
# it), so CanvasKit and the fallback fonts are served from here too.
RUN git config --global --add safe.directory '*' \
 && flutter pub get --enforce-lockfile \
 && sh tool/fetch_fallback_fonts.sh \
 && flutter build web --release --no-web-resources-cdn --no-source-maps

# Stage 2: nginx as a non-root user (uid 101) on port 8080.
FROM nginxinc/nginx-unprivileged:1.30.6-alpine-slim@sha256:5d8bb9437d74a600ec5dbf90c035451c724dc33eac8d3a71078f6f8612c345f6
# The image writes default.conf from the template when it starts. The stock one
# goes, so a folder it can't write to never leaves a server without the CSP.
USER root
RUN rm /etc/nginx/conf.d/default.conf
USER 101
COPY web/nginx.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /src/app/build/web/ /usr/share/nginx/html/
# Kevin's chat server, which checks logins.
ENV KEVIN_CHAT_URL=http://librechat:3080
# Where the ingress's requests come from. Most clusters use 10.x for pods.
ENV KEVIN_INGRESS_NETWORK=10.0.0.0/8
EXPOSE 8080
