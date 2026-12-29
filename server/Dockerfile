# The Kevin Calendar service. The build context is server/:
#
#   docker build server/
#
# Same base as kevin-email's service. Pinned by digest.
FROM python:3.15-alpine@sha256:13776e2caf0d34b5e76aedb7cec8682d4912b694e2cfda15ec7391124c1d211b

# tzdata: Alpine ships no time zones without it.
RUN apk upgrade --no-cache && apk add --no-cache tzdata

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt \
 && pip uninstall -y pip
COPY kevincal ./kevincal

# Pod Security "restricted": a fixed non-root user, which can write only /data.
RUN adduser -D -H -u 10001 kevincal && mkdir /data && chown 10001:10001 /data
USER 10001:10001

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1
EXPOSE 8080 9100
CMD ["python", "-m", "kevincal.main"]
