# check=skip=InvalidDefaultArgInFrom
# Version comes from .env via deploy.sh (docker build --build-arg LITELLM_VERSION=...).
ARG LITELLM_VERSION
FROM ghcr.io/berriai/litellm:${LITELLM_VERSION}
