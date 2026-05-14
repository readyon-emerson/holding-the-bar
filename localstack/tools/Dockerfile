FROM alpine:3.20

ARG TARGETARCH=amd64
ARG KIND_VERSION=v0.23.0
ARG KUBECTL_VERSION=v1.30.0
ARG HELM_VERSION=v3.14.4
ARG TERRAFORM_VERSION=1.7.5

RUN apk add --no-cache bash curl jq git unzip ca-certificates docker-cli openssl xxd aws-cli

RUN set -eux; \
    ARCH="${TARGETARCH}"; \
    curl -fsSL -o /usr/local/bin/kind "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-${ARCH}"; \
    curl -fsSL -o /usr/local/bin/kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${ARCH}/kubectl"; \
    curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-linux-${ARCH}.tar.gz" | tar -xz -C /tmp; \
    mv "/tmp/linux-${ARCH}/helm" /usr/local/bin/helm; \
    curl -fsSL -o /tmp/tf.zip "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_${ARCH}.zip"; \
    unzip /tmp/tf.zip -d /usr/local/bin; \
    chmod +x /usr/local/bin/kind /usr/local/bin/kubectl /usr/local/bin/helm /usr/local/bin/terraform; \
    rm -rf /tmp/*

ENV KUBECONFIG=/workspace/.kubeconfig
ENV KIND_EXPERIMENTAL_DOCKER_NETWORK=irsa-net
WORKDIR /workspace
