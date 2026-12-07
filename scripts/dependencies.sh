#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

#
# Configurations
#

KEYCLOAK_NAMESPACE="keycloak"
PLATFORM_NAMESPACE="graphwise-platform"

kubectl create namespace ${KEYCLOAK_NAMESPACE} || true
kubectl create namespace ${PLATFORM_NAMESPACE} || true

secret_exists() {
  local namespace="$1"
  local secret_name="$2"
  kubectl -n "$namespace" get secret "$secret_name" >/dev/null 2>&1
}

#
# KEYCLOAK
#

KEYCLOAK_POSTGRES_CREDENTIALS_SECRET_NAME="keycloak-postgres-credentials"
KEYCLOAK_POSTGRES_PASSWORD=$(openssl rand -hex 32)

if secret_exists ${KEYCLOAK_NAMESPACE} ${KEYCLOAK_POSTGRES_CREDENTIALS_SECRET_NAME}; then
  echo "Secret ${PLATFORM_NAMESPACE}/${KEYCLOAK_POSTGRES_CREDENTIALS_SECRET_NAME} already exists, skipping..."
else
  kubectl --namespace ${KEYCLOAK_NAMESPACE} create secret generic ${KEYCLOAK_POSTGRES_CREDENTIALS_SECRET_NAME} \
          --from-literal=POSTGRES_PASSWORD="${KEYCLOAK_POSTGRES_PASSWORD}" || true
fi

#
# ELASTICSEARCH
#

ELASTICSEARCH_CREDENTIALS_SECRET_NAME="elasticsearch-es-elastic-user"
ELASTICSEARCH_CREDENTIALS_PASSWORD=$(openssl rand -hex 32)


if secret_exists ${PLATFORM_NAMESPACE} ${ELASTICSEARCH_CREDENTIALS_SECRET_NAME}; then
  echo "Secret ${PLATFORM_NAMESPACE}/${ELASTICSEARCH_CREDENTIALS_SECRET_NAME} already exists, skipping..."
else
  kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${ELASTICSEARCH_CREDENTIALS_SECRET_NAME} \
          --from-literal=elastic="${ELASTICSEARCH_CREDENTIALS_PASSWORD}" || true
fi

#
# GRAPHRAG WORKFLOWS
#

GRAPHRAG_WORKFLOWS_POSTGRES_CREDENTIALS_SECRET_NAME="graphrag-workflows-postgres-app"
GRAPHRAG_WORKFLOWS_POSTGRES_PASSWORD=$(openssl rand -hex 32)

if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHRAG_WORKFLOWS_POSTGRES_CREDENTIALS_SECRET_NAME}; then
  echo "Secret ${PLATFORM_NAMESPACE}/${GRAPHRAG_WORKFLOWS_POSTGRES_CREDENTIALS_SECRET_NAME} already exists, skipping..."
else
  kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPHRAG_WORKFLOWS_POSTGRES_CREDENTIALS_SECRET_NAME} \
          --from-literal=username=graphrag \
          --from-literal=password="${GRAPHRAG_WORKFLOWS_POSTGRES_PASSWORD}"
fi
