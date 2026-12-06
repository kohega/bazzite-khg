# Bazzite tag to build on: "stable" for the latest image, or a dated tag such as
# "stable-45.20261105" to stay on an older base (see the "pinned" image in the README)
ARG BASE_TAG=stable

# Allow build scripts to be referenced without being copied into the final image
FROM scratch AS ctx
COPY build_files /

# Bazzite base
FROM ghcr.io/ublue-os/bazzite:${BASE_TAG} AS base
RUN rm /usr/share/ublue-os/bazzite/flatpak/install
COPY system_files /
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh
    
### LINTING
## Verify final image and contents are correct.
RUN bootc container lint
