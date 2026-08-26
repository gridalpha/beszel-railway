# Beszel hub, packaged for Railway.
#
# The published hub image is FROM scratch: no shell, no CA bundle beyond its own,
# and nowhere to run a boot-time step. This layer keeps the upstream binary byte
# for byte and adds only what the entrypoint needs, so `latest` still floats and
# there is no fork of the Go build to maintain.
FROM henrygd/beszel:latest AS upstream

FROM alpine:3

RUN apk add --no-cache ca-certificates curl jq tini \
    && update-ca-certificates

COPY --from=upstream /beszel /usr/local/bin/beszel

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY configure-hub.sh /usr/local/bin/configure-hub.sh

RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/configure-hub.sh \
    && sh -n /usr/local/bin/entrypoint.sh \
    && sh -n /usr/local/bin/configure-hub.sh \
    && beszel --version

EXPOSE 8090

# tini -s because Railway's runtime holds PID 1; the hub spawns the configurator.
ENTRYPOINT ["/sbin/tini", "-s", "--"]
CMD ["/usr/local/bin/entrypoint.sh"]
