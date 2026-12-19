#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

########################################################################################################################
# Configuration
########################################################################################################################

export KEYCLOAK_NAMESPACE="keycloak"
export PLATFORM_NAMESPACE="graphwise-platform"

export KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME="keycloak-admin-credentials"
export KEYCLOAK_GRAPH_MODELING_SECRETS_SECRET_NAME="keycloak-graph-modeling-secret-properties"

export GRAPHDB_INITIAL_USERS_SECRET_NAME="graphdb-initial-users"
export GRAPHDB_ADMIN_CREDENTIALS_SECRET_NAME="graphdb-admin-credentials"
export GRAPHDB_PROVISIONER_CREDENTIALS_SECRET_NAME="graphdb-provisioner-credentials"
export GRAPHDB_PROVISIONER_TOKEN_SECRET_NAME="graphdb-provisioner-token"
export GRAPHDB_CLUSTER_TOKEN_SECRET_NAME="graphdb-cluster-token"

export GRAPH_MODELING_SECRET_PROPERTIES_SECRET_NAME="graph-modeling-secret-properties"
export GRAPH_MODELING_ADMIN_CREDENTIALS_SECRET_NAME="graph-modeling-admin-credentials"

export ADF_KEYCLOAK_CLIENT_SECRET_NAME="adf-keycloak-client"
export SEMANTIC_WORKBENCH_KEYCLOAK_CLIENT_SECRET_NAME="semantic-workbench-keycloak-client"
export GRAPHVIEWS_KEYCLOAK_CLIENT_SECRET_NAME="graphviews-keycloak-client"

export GRAPH_AUTOMATION_WORKFLOWS_ENCRYPTION_SECRET_NAME="graph-automation-workflows-encryption"
export GRAPH_AUTOMATION_WORKFLOWS_TASK_RUNNERS_TOKEN_SECRET_NAME="graph-automation-workflows-task-runners-token"
export GRAPH_AUTOMATION_WORKFLOWS_POSTGRES_PASSWORD_SECRET_NAME="graph-automation-workflows-postgres-password"
export GRAPH_AUTOMATION_INGESTION_POSTGRES_PASSWORD_SECRET_NAME="graph-automation-ingestion-postgres-password"
export GRAPH_AUTOMATION_CHUNKER_POSTGRES_PASSWORD_SECRET_NAME="graph-automation-chunker-postgres-password"
export GRAPH_AUTOMATION_CHUNKER_API_TOKEN_SECRET_NAME="graph-automation-chunker-api-token"

export GRAPHRAG_CONVERSATION_DATABASE_CREDENTIALS_SECRET_NAME="graphrag-conversation-database-credentials"
export GRAPHRAG_WORKFLOWS_ENCRYPTION_SECRET_NAME="graphrag-workflows-encryption"

########################################################################################################################
# Functions
########################################################################################################################

main() {
  if [[ $# -eq 0 ]]; then
    usage
    exit 1
  fi

  local func="$1"
  shift

  if declare -F "$func" >/dev/null; then
    "$func" "$@"
  else
    echo "Error: unknown function '$func'" >&2
    echo >&2
    usage >&2
    exit 1
  fi
}

usage() {
  echo "Usage: $0 <function>"
  echo
  echo "Available functions:"
  echo " cleanup_secrets"
  echo " create_secrets          Creates missing Secrets and adds missing addon client secrets to existing ones."
  echo "                         Safe to run again, for example when upgrading the platform."
}

check_binary() {
  local binary="$1"

  if ! command -v "$binary" >/dev/null 2>&1; then
    echo "Error: $binary is required by this script"
    exit 1
  fi
}

namespace_exists() {
  local namespace="$1"
  kubectl get namespace "$namespace" >/dev/null 2>&1
}

secret_exists() {
  local namespace="$1"
  local secret_name="$2"
  kubectl -n "$namespace" get secret "$secret_name" >/dev/null 2>&1
}

# Prints the base64-encoded value of a key in a Secret as stored in Kubernetes, or nothing if the Secret or the key does
# not exist. Fails if the Secret can't be read, so that an API error isn't mistaken for a missing value.
secret_data() {
  local namespace="$1"
  local secret_name="$2"
  local key="$3"
  local encoded

  if ! encoded="$(kubectl -n "$namespace" get secret "$secret_name" --ignore-not-found \
                    -o go-template="{{ with .data }}{{ with index . \"$key\" }}{{ . }}{{ end }}{{ end }}")"; then
    echo "Error: Can't read Secret ${namespace}/${secret_name}" >&2
    return 1
  fi
  printf '%s' "$encoded"
}

# Succeeds if the Secret exists, fails with an error if it can't be read, and prints "absent" if it doesn't exist.
secret_presence() {
  local namespace="$1"
  local secret_name="$2"
  local name

  if ! name="$(kubectl -n "$namespace" get secret "$secret_name" --ignore-not-found -o name)"; then
    echo "Error: Can't read Secret ${namespace}/${secret_name}" >&2
    return 1
  fi
  if [[ -n "$name" ]]; then echo "present"; else echo "absent"; fi
}

# Ensures that a Keycloak client secret exists with the same value in the Keycloak Secret and in the addon's Secret.
# Keeps existing values, copies a value that exists on one side only, and generates a value if it exists on neither.
# Values are handled base64-encoded, as Kubernetes stores them, and passed to kubectl through stdin.
ensure_addon_client_secret() {
  local keycloak_key="$1"
  local addon_secret_name="$2"
  local addon_key="$3"
  local keycloak_secret="${KEYCLOAK_NAMESPACE}/${KEYCLOAK_GRAPH_MODELING_SECRETS_SECRET_NAME}"
  local keycloak_presence addon_presence keycloak_data addon_data data

  keycloak_presence="$(secret_presence "${KEYCLOAK_NAMESPACE}" "${KEYCLOAK_GRAPH_MODELING_SECRETS_SECRET_NAME}")" || return 1
  if [[ "$keycloak_presence" != "present" ]]; then
    echo "Error: Secret ${keycloak_secret} does not exist" >&2
    return 1
  fi
  addon_presence="$(secret_presence "${PLATFORM_NAMESPACE}" "$addon_secret_name")" || return 1

  keycloak_data="$(secret_data "${KEYCLOAK_NAMESPACE}" "${KEYCLOAK_GRAPH_MODELING_SECRETS_SECRET_NAME}" "$keycloak_key")" || return 1
  addon_data=""
  if [[ "$addon_presence" == "present" ]]; then
    addon_data="$(secret_data "${PLATFORM_NAMESPACE}" "$addon_secret_name" "$addon_key")" || return 1
  fi

  if [[ -n "$keycloak_data" && -n "$addon_data" && "$keycloak_data" != "$addon_data" ]]; then
    echo "Error: ${keycloak_key} in ${keycloak_secret} and ${addon_key} in ${PLATFORM_NAMESPACE}/${addon_secret_name}" \
         "differ. Set both to the same value." >&2
    return 1
  fi

  data="${keycloak_data:-$addon_data}"
  if [[ -z "$data" ]]; then
    data="$(openssl rand -hex 16 | tr -d '\n' | base64 | tr -d '\n')" || return 1
    [[ -n "$data" ]] || { echo "Error: Can't generate a value for ${keycloak_key}" >&2; return 1; }
  fi

  if [[ -n "$keycloak_data" ]]; then
    echo "Key ${keycloak_key} in ${keycloak_secret} already exists, skipping..."
  else
    kubectl --namespace "${KEYCLOAK_NAMESPACE}" patch secret "${KEYCLOAK_GRAPH_MODELING_SECRETS_SECRET_NAME}" \
            --type merge --patch-file /dev/stdin <<< "{\"data\":{\"${keycloak_key}\":\"${data}\"}}"
  fi

  if [[ -n "$addon_data" ]]; then
    echo "Key ${addon_key} in ${PLATFORM_NAMESPACE}/${addon_secret_name} already exists, skipping..."
  elif [[ "$addon_presence" == "present" ]]; then
    kubectl --namespace "${PLATFORM_NAMESPACE}" patch secret "$addon_secret_name" \
            --type merge --patch-file /dev/stdin <<< "{\"data\":{\"${addon_key}\":\"${data}\"}}"
  else
    kubectl --namespace "${PLATFORM_NAMESPACE}" create -f - <<< "{\"apiVersion\":\"v1\",\"kind\":\"Secret\",\"type\":\"Opaque\",
      \"metadata\":{\"name\":\"${addon_secret_name}\"},\"data\":{\"${addon_key}\":\"${data}\"}}"
  fi
}

cleanup_secrets() {
  # Keycloak
  if secret_exists ${KEYCLOAK_NAMESPACE} ${KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME}; then
    kubectl -n ${KEYCLOAK_NAMESPACE} delete secret ${KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME}
  fi
  if secret_exists ${KEYCLOAK_NAMESPACE} ${KEYCLOAK_GRAPH_MODELING_SECRETS_SECRET_NAME}; then
    kubectl -n ${KEYCLOAK_NAMESPACE} delete secret ${KEYCLOAK_GRAPH_MODELING_SECRETS_SECRET_NAME}
  fi
  # Addon Keycloak clients
  for secret_name in ${ADF_KEYCLOAK_CLIENT_SECRET_NAME} ${SEMANTIC_WORKBENCH_KEYCLOAK_CLIENT_SECRET_NAME} \
                     ${GRAPHVIEWS_KEYCLOAK_CLIENT_SECRET_NAME}; do
    if secret_exists ${PLATFORM_NAMESPACE} "$secret_name"; then
      kubectl -n ${PLATFORM_NAMESPACE} delete secret "$secret_name"
    fi
  done
  # GraphDB
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHDB_INITIAL_USERS_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPHDB_INITIAL_USERS_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHDB_ADMIN_CREDENTIALS_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPHDB_ADMIN_CREDENTIALS_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHDB_PROVISIONER_CREDENTIALS_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPHDB_PROVISIONER_CREDENTIALS_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHDB_PROVISIONER_TOKEN_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPHDB_PROVISIONER_TOKEN_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHDB_CLUSTER_TOKEN_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPHDB_CLUSTER_TOKEN_SECRET_NAME}
  fi
  # Graph Modeling
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_MODELING_SECRET_PROPERTIES_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPH_MODELING_SECRET_PROPERTIES_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_MODELING_ADMIN_CREDENTIALS_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPH_MODELING_ADMIN_CREDENTIALS_SECRET_NAME}
  fi
  # Graph Automation
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_WORKFLOWS_ENCRYPTION_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPH_AUTOMATION_WORKFLOWS_ENCRYPTION_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_WORKFLOWS_TASK_RUNNERS_TOKEN_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPH_AUTOMATION_WORKFLOWS_TASK_RUNNERS_TOKEN_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_WORKFLOWS_POSTGRES_PASSWORD_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPH_AUTOMATION_WORKFLOWS_POSTGRES_PASSWORD_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_INGESTION_POSTGRES_PASSWORD_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPH_AUTOMATION_INGESTION_POSTGRES_PASSWORD_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_CHUNKER_POSTGRES_PASSWORD_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPH_AUTOMATION_CHUNKER_POSTGRES_PASSWORD_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_CHUNKER_API_TOKEN_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPH_AUTOMATION_CHUNKER_API_TOKEN_SECRET_NAME}
  fi
  # GraphRAG
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHRAG_CONVERSATION_DATABASE_CREDENTIALS_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPHRAG_CONVERSATION_DATABASE_CREDENTIALS_SECRET_NAME}
  fi
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHRAG_WORKFLOWS_ENCRYPTION_SECRET_NAME}; then
    kubectl -n ${PLATFORM_NAMESPACE} delete secret ${GRAPHRAG_WORKFLOWS_ENCRYPTION_SECRET_NAME}
  fi
}

create_secrets() {
  #
  # PLATFORM NAMESPACE
  #
  if namespace_exists ${PLATFORM_NAMESPACE}; then
    echo "Namespace ${PLATFORM_NAMESPACE} already exists, skipping..."
  else
    kubectl create namespace ${PLATFORM_NAMESPACE} || true
  fi

  KEYCLOAK_ADMIN_PASSWORD=$(openssl rand -hex 32)
  GRAPH_MODELING_ADMIN_PASSWORD=$(openssl rand -hex 32)
  GRAPH_MODELING_TAXONOMY_KEYCLOAK_LOGIN_CLIENTSECRET=$(openssl rand -hex 32)
  GRAPH_MODELING_EXTRACTOR_KEYCLOAK_LOGIN_CLIENTSECRET=$(openssl rand -hex 32)
  GRAPH_MODELING_GRAPH_SEARCH_KEYCLOAK_LOGIN_CLIENTSECRET=$(openssl rand -hex 32)
  GRAPH_MODELING_RECOMMENDER_KEYCLOAK_LOGIN_CLIENTSECRET=$(openssl rand -hex 32)

  #
  # Keycloak admin credentials
  #
  if secret_exists ${KEYCLOAK_NAMESPACE} ${KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME}; then
    echo "Secret ${KEYCLOAK_NAMESPACE}/${KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${KEYCLOAK_NAMESPACE} create secret generic ${KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME} \
            --from-literal=KEYCLOAK_ADMIN="admin" \
            --from-literal=KEYCLOAK_ADMIN_PASSWORD="${KEYCLOAK_ADMIN_PASSWORD}"
  fi
  # Copy to platform as well as it is needed by provisioning scripts
  if secret_exists ${PLATFORM_NAMESPACE} ${KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME}; then
      echo "Secret ${PLATFORM_NAMESPACE}/${KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME} already exists, skipping..."
    else
      kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${KEYCLOAK_ADMIN_CREDENTIALS_SECRET_NAME} \
              --from-literal=KEYCLOAK_ADMIN="admin" \
              --from-literal=KEYCLOAK_ADMIN_PASSWORD="${KEYCLOAK_ADMIN_PASSWORD}"
    fi

  #
  # Keycloak Graph Modeler credentials
  #
  if secret_exists ${KEYCLOAK_NAMESPACE} ${KEYCLOAK_GRAPH_MODELING_SECRETS_SECRET_NAME}; then
      echo "Secret ${KEYCLOAK_NAMESPACE}/${KEYCLOAK_GRAPH_MODELING_SECRETS_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${KEYCLOAK_NAMESPACE} create secret generic ${KEYCLOAK_GRAPH_MODELING_SECRETS_SECRET_NAME} \
            --from-literal=POOLPARTY_SUPER_ADMIN_PASSWORD="${GRAPH_MODELING_ADMIN_PASSWORD}" \
            --from-literal=PPT_KEYCLOAK_LOGIN_CLIENTSECRET="${GRAPH_MODELING_TAXONOMY_KEYCLOAK_LOGIN_CLIENTSECRET}" \
            --from-literal=EXTRACTOR_KEYCLOAK_LOGIN_CLIENTSECRET="${GRAPH_MODELING_EXTRACTOR_KEYCLOAK_LOGIN_CLIENTSECRET}" \
            --from-literal=PPGS_KEYCLOAK_LOGIN_CLIENTSECRET="${GRAPH_MODELING_GRAPH_SEARCH_KEYCLOAK_LOGIN_CLIENTSECRET}" \
            --from-literal=RECOMMENDER_KEYCLOAK_LOGIN_CLIENTSECRET="${GRAPH_MODELING_RECOMMENDER_KEYCLOAK_LOGIN_CLIENTSECRET}"
  fi

  #
  # Dedicated Keycloak clients of the addons, created by the Keycloak 2.7.0 realm migration.
  # Required by the migration even if the addons are disabled.
  #
  ensure_addon_client_secret ADF_KEYCLOAK_LOGIN_CLIENTSECRET \
                             ${ADF_KEYCLOAK_CLIENT_SECRET_NAME} ADF_OAUTH2_CLIENT_SECRET
  ensure_addon_client_secret SEMANTIC_WORKBENCH_KEYCLOAK_LOGIN_CLIENTSECRET \
                             ${SEMANTIC_WORKBENCH_KEYCLOAK_CLIENT_SECRET_NAME} WORKBENCH_OAUTH2_CLIENT_SECRET
  ensure_addon_client_secret GRAPHVIEWS_KEYCLOAK_LOGIN_CLIENTSECRET \
                             ${GRAPHVIEWS_KEYCLOAK_CLIENT_SECRET_NAME} GRAPHVIEWS_OAUTH2_CLIENT_SECRET

  #
  # GraphDB
  #

  GRAPHDB_ADMIN_PASSWORD=$(openssl rand -hex 32)
  GRAPHDB_ADMIN_PASSWORD_BCRYPT_HASH=$(htpasswd -bnBC 10 "" "${GRAPHDB_ADMIN_PASSWORD}" | tr -d ':\n')

  GRAPHDB_PROVISIONER_PASSWORD=$(openssl rand -hex 32)
  GRAPHDB_PROVISIONER_PASSWORD_BCRYPT_HASH=$(htpasswd -bnBC 10 "" "${GRAPHDB_PROVISIONER_PASSWORD}" | tr -d ':\n')
  GRAPHDB_PROVISIONER_TOKEN=$(echo -n "provisioner:${GRAPHDB_PROVISIONER_PASSWORD}" | base64 -w 0)

  GRAPHDB_CLUSTER_TOKEN=$(openssl rand -hex 32)

  GRAPHDB_USERS_JS=$(cat <<EOF
{
  "users": {
    "admin": {
      "username": "admin",
      "password": "{bcrypt}${GRAPHDB_ADMIN_PASSWORD_BCRYPT_HASH}",
      "grantedAuthorities": [ "ROLE_ADMIN" ],
      "appSettings": {
        "DEFAULT_INFERENCE": true,
        "DEFAULT_VIS_GRAPH_SCHEMA": true,
        "DEFAULT_SAMEAS": true,
        "IGNORE_SHARED_QUERIES": false,
        "EXECUTE_COUNT": true
      },
      "dateCreated": 1618403171751
    },
    "provisioner": {
      "username": "provisioner",
      "password": "{bcrypt}${GRAPHDB_PROVISIONER_PASSWORD_BCRYPT_HASH}",
      "grantedAuthorities": [ "ROLE_ADMIN" ],
      "appSettings": {
        "DEFAULT_INFERENCE": true,
        "DEFAULT_VIS_GRAPH_SCHEMA": true,
        "DEFAULT_SAMEAS": true,
        "IGNORE_SHARED_QUERIES": false,
        "EXECUTE_COUNT": true
      },
      "dateCreated": 1618403171751
    }
  }
}
EOF
  )

  #
  # GraphDB initial users
  #
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHDB_INITIAL_USERS_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPHDB_INITIAL_USERS_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPHDB_INITIAL_USERS_SECRET_NAME} \
            --from-literal=users.js="$GRAPHDB_USERS_JS"
  fi

  #
  # GraphDB admin credentials
  #
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHDB_ADMIN_CREDENTIALS_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPHDB_ADMIN_CREDENTIALS_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPHDB_ADMIN_CREDENTIALS_SECRET_NAME} \
            --from-literal=username="admin" \
            --from-literal=password="${GRAPHDB_ADMIN_PASSWORD}"
  fi

  #
  # GraphDB provisioner credentials
  #
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHDB_PROVISIONER_CREDENTIALS_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPHDB_PROVISIONER_CREDENTIALS_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPHDB_PROVISIONER_CREDENTIALS_SECRET_NAME} \
            --from-literal=username="provisioner" \
            --from-literal=password="${GRAPHDB_PROVISIONER_PASSWORD}"
  fi

  #
  # GraphDB provisioner token
  #
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHDB_PROVISIONER_TOKEN_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPHDB_PROVISIONER_TOKEN_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPHDB_PROVISIONER_TOKEN_SECRET_NAME} \
            --from-literal=GRAPHDB_AUTH_TOKEN="${GRAPHDB_PROVISIONER_TOKEN}"
  fi

  #
  # GraphDB cluster token
  #
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHDB_CLUSTER_TOKEN_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPHDB_CLUSTER_TOKEN_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPHDB_CLUSTER_TOKEN_SECRET_NAME} \
            --from-literal=GRAPHDB_CLUSTER_TOKEN="${GRAPHDB_CLUSTER_TOKEN}"
  fi

  #
  # Graph Modeling secret properties
  #
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_MODELING_SECRET_PROPERTIES_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPH_MODELING_SECRET_PROPERTIES_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPH_MODELING_SECRET_PROPERTIES_SECRET_NAME} \
            --from-literal=_POOLPARTY_ENCRYPTION_PASSWORD="$(openssl rand -hex 32)" \
            --from-literal=POOLPARTY_KEYCLOAK_ADMIN_USERNAME="admin" \
            --from-literal=POOLPARTY_KEYCLOAK_ADMIN_PASSWORD="${KEYCLOAK_ADMIN_PASSWORD}" \
            --from-literal=POOLPARTY_PPT_KEYCLOAK_LOGIN_CLIENTSECRET="${GRAPH_MODELING_TAXONOMY_KEYCLOAK_LOGIN_CLIENTSECRET}" \
            --from-literal=POOLPARTY_PPX_KEYCLOAK_LOGIN_CLIENTSECRET="${GRAPH_MODELING_EXTRACTOR_KEYCLOAK_LOGIN_CLIENTSECRET}" \
            --from-literal=POOLPARTY_PPGS_KEYCLOAK_LOGIN_CLIENTSECRET="${GRAPH_MODELING_GRAPH_SEARCH_KEYCLOAK_LOGIN_CLIENTSECRET}"
  fi

  #
  # Graph Modeling admin credentials
  #
  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_MODELING_ADMIN_CREDENTIALS_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPH_MODELING_ADMIN_CREDENTIALS_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPH_MODELING_ADMIN_CREDENTIALS_SECRET_NAME} \
            --from-literal=username="superadmin" \
            --from-literal=password="${GRAPH_MODELING_ADMIN_PASSWORD}"
  fi

  #
  # Graph Automation Workflows encryption secret
  #
  GRAPH_AUTOMATION_WORKFLOWS_ENCRYPTION_SECRET=$(openssl rand -hex 32)

  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_WORKFLOWS_ENCRYPTION_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPH_AUTOMATION_WORKFLOWS_ENCRYPTION_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPH_AUTOMATION_WORKFLOWS_ENCRYPTION_SECRET_NAME} \
            --from-literal=N8N_ENCRYPTION_KEY="${GRAPH_AUTOMATION_WORKFLOWS_ENCRYPTION_SECRET}"
  fi

  #
  # Graph Automation Workflows task runners auth token secret
  #
  GRAPH_AUTOMATION_WORKFLOWS_TASK_RUNNERS_TOKEN=$(openssl rand -hex 32)

  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_WORKFLOWS_TASK_RUNNERS_TOKEN_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPH_AUTOMATION_WORKFLOWS_TASK_RUNNERS_TOKEN_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPH_AUTOMATION_WORKFLOWS_TASK_RUNNERS_TOKEN_SECRET_NAME} \
            --from-literal=N8N_RUNNERS_AUTH_TOKEN="${GRAPH_AUTOMATION_WORKFLOWS_TASK_RUNNERS_TOKEN}"
  fi

  #
  # Graph Automation Workflows PostgreSQL credentials
  #
  GRAPH_AUTOMATION_WORKFLOWS_POSTGRES_PASSWORD=$(openssl rand -hex 32)

  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_WORKFLOWS_POSTGRES_PASSWORD_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPH_AUTOMATION_WORKFLOWS_POSTGRES_PASSWORD_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPH_AUTOMATION_WORKFLOWS_POSTGRES_PASSWORD_SECRET_NAME} \
            --type=kubernetes.io/basic-auth \
            --from-literal=username="graph-automation-workflows" \
            --from-literal=password="${GRAPH_AUTOMATION_WORKFLOWS_POSTGRES_PASSWORD}"
    kubectl --namespace ${PLATFORM_NAMESPACE} label secret ${GRAPH_AUTOMATION_WORKFLOWS_POSTGRES_PASSWORD_SECRET_NAME} \
            cnpg.io/reload=true
  fi

  #
  # Graph Automation Ingestion PostgreSQL credentials
  #
  GRAPH_AUTOMATION_INGESTION_POSTGRES_PASSWORD=$(openssl rand -hex 32)

  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_INGESTION_POSTGRES_PASSWORD_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPH_AUTOMATION_INGESTION_POSTGRES_PASSWORD_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPH_AUTOMATION_INGESTION_POSTGRES_PASSWORD_SECRET_NAME} \
            --type=kubernetes.io/basic-auth \
            --from-literal=username="graph-automation-ingestion" \
            --from-literal=password="${GRAPH_AUTOMATION_INGESTION_POSTGRES_PASSWORD}"
    kubectl --namespace ${PLATFORM_NAMESPACE} label secret ${GRAPH_AUTOMATION_INGESTION_POSTGRES_PASSWORD_SECRET_NAME} \
            cnpg.io/reload=true
  fi

  #
  # Graph Automation Chunker PostgreSQL credentials
  #
  GRAPH_AUTOMATION_CHUNKER_POSTGRES_PASSWORD=$(openssl rand -hex 32)

  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_CHUNKER_POSTGRES_PASSWORD_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPH_AUTOMATION_CHUNKER_POSTGRES_PASSWORD_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPH_AUTOMATION_CHUNKER_POSTGRES_PASSWORD_SECRET_NAME} \
            --type=kubernetes.io/basic-auth \
            --from-literal=username="graph-automation-chunker" \
            --from-literal=password="${GRAPH_AUTOMATION_CHUNKER_POSTGRES_PASSWORD}"
    kubectl --namespace ${PLATFORM_NAMESPACE} label secret ${GRAPH_AUTOMATION_CHUNKER_POSTGRES_PASSWORD_SECRET_NAME} \
            cnpg.io/reload=true
  fi

  #
  # Graph Automation Chunker API secret token
  #
  GRAPH_AUTOMATION_CHUNKER_API_TOKEN_SECRET=$(openssl rand -hex 32)

  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPH_AUTOMATION_CHUNKER_API_TOKEN_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPH_AUTOMATION_CHUNKER_API_TOKEN_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPH_AUTOMATION_CHUNKER_API_TOKEN_SECRET_NAME} \
            --from-literal=SECRET_TOKEN="${GRAPH_AUTOMATION_CHUNKER_API_TOKEN_SECRET}"
  fi

  #
  # GraphRAG Conversation database credentials
  #
  GRAPHRAG_CONVERSATION_DATABASE_PASSWORD=$(openssl rand -hex 32)

  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHRAG_CONVERSATION_DATABASE_CREDENTIALS_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPHRAG_CONVERSATION_DATABASE_CREDENTIALS_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPHRAG_CONVERSATION_DATABASE_CREDENTIALS_SECRET_NAME} \
            --from-literal=username="graphrag" \
            --from-literal=password="${GRAPHRAG_CONVERSATION_DATABASE_PASSWORD}"
  fi

  #
  # GraphRAG Workflows encryption secret
  #
  GRAPHRAG_WORKFLOWS_ENCRYPTION_SECRET=$(openssl rand -hex 32)

  if secret_exists ${PLATFORM_NAMESPACE} ${GRAPHRAG_WORKFLOWS_ENCRYPTION_SECRET_NAME}; then
    echo "Secret ${PLATFORM_NAMESPACE}/${GRAPHRAG_WORKFLOWS_ENCRYPTION_SECRET_NAME} already exists, skipping..."
  else
    kubectl --namespace ${PLATFORM_NAMESPACE} create secret generic ${GRAPHRAG_WORKFLOWS_ENCRYPTION_SECRET_NAME} \
            --from-literal=N8N_ENCRYPTION_KEY="${GRAPHRAG_WORKFLOWS_ENCRYPTION_SECRET}"
  fi
}

check_binary "kubectl"
check_binary "htpasswd"
check_binary "openssl"

main "$@"
