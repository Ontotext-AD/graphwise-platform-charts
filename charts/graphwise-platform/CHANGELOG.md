# Graphwise Platform Helm Chart Changelog

Changelog for the Graphwise Platform Helm chart.

## 0.7.0

### Breaking

- Updated Graph Modeling to 10.4.0 and Keycloak to 2.7.0. The Keycloak 2.7.0 realm migration creates dedicated clients
  for ADF, Semantic Workbench and GraphViews, which no longer use the shared `ppt` client or the Graph Modeling admin
  credentials. The upgrade from 0.6.x must be done in stages, see [UPGRADE.md](UPGRADE.md).
- Keycloak requires three new client secrets, even if the addons are disabled: `ADF_KEYCLOAK_LOGIN_CLIENTSECRET`,
  `SEMANTIC_WORKBENCH_KEYCLOAK_LOGIN_CLIENTSECRET` and `GRAPHVIEWS_KEYCLOAK_LOGIN_CLIENTSECRET` in the
  `keycloak-graph-modeling-secret-properties` Secret. Without them the Keycloak pods don't start.
- ADF, Semantic Workbench and GraphViews read their client secret from a dedicated Secret: `adf-keycloak-client`
  (`ADF_OAUTH2_CLIENT_SECRET`), `semantic-workbench-keycloak-client` (`WORKBENCH_OAUTH2_CLIENT_SECRET`) and
  `graphviews-keycloak-client` (`GRAPHVIEWS_OAUTH2_CLIENT_SECRET`). The defaults of `adf.extraEnv`,
  `semantic-workbench.extraEnv` and `graphviews.extraEnv` are now empty. The addon charts fail when the removed settings
  (`SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_PPT_CLIENTSECRET`, `PP_USERNAME`, `PP_PASSWORD`) are still set.
- After the migration, access to ADF and Semantic Workbench, and to GraphViews in secured mode, requires the `user` role
  of the respective client. By default only `superadmin` has it. See `keycloak.configuration.properties` for the
  migration options that grant it to existing users or groups.

### Updated

- Updated `poolparty` chart to version 2.0.0 with Graph Modeling 10.4.0
- Updated `adf` chart to version 2.0.0 with ADF 1.10.0
- Updated `semantic-workbench` chart to version 2.0.0 with Semantic Workbench 2.6.1, which requires the `TAGGING_PLUS`
  licence feature
- Updated `graphviews` chart to version 0.3.0 with GraphViews 1.1.0
- Updated `mirror-app` chart to version 1.2.1 with Mirror App 2.7.1
- Updated Keycloak to version 2.7.0 (`ontotext/poolparty-keycloak:2.7.0`)
- Updated Elasticsearch to version 9.6.0 (`ontotext/poolparty-elasticsearch:9.6.0`)
- `secrets.autogenerate` and `scripts/secrets.sh create_secrets` generate the addon client secrets. Running
  `secrets.sh create_secrets` on an existing installation adds the missing keys and keeps all existing values.
  `secrets.autogenerate` creates each addon Secret in the addon's namespace, and uses an existing Secret of the same
  name that the release doesn't manage instead of creating it.

- Added `elasticsearch.podSecurityContext`, which by default runs Elasticsearch with user 1000 and group 0. The
  `ontotext/poolparty-elasticsearch:9.6.0` image sets its user by name, which Kubernetes doesn't accept for the
  `runAsNonRoot` init containers of ECK.

### New

- Added `UPGRADE.md` and the stage values in `examples/upgrade-0.7.0/` for the upgrade from 0.6.x.

### Fixed

- The deployment notes show the configured number of replicas for Graph Modeling and its addons.

## 0.6.0

### Updated

- Updated `poolparty` chart to version 1.1.3
- Updated Elasticsearch to version 9.5.7 (`ontotext/poolparty-elasticsearch:9.5.7`)
- Updated Keycloak to version 2.6.3 (`ontotext/poolparty-keycloak:2.6.3`)
- Updated `adf` chart to version 1.1.2
- Updated `graphviews` chart to version 0.2.2
- Updated `semantic-workbench` chart to version 1.1.2

## 0.5.0

### Breaking

- Graph Automation's Document Chunker API now requires a mandatory SECRET_TOKEN for basic HTTP API protection. Make sure
  to create a Secret containing this token and update `automation.chunkerAPI.security.token` if needed.

### Updated

- Updated `graphdb` chart to version 12.7.3 with GraphDB 11.5.3
- Updated `poolparty` chart to version 1.1.2
- Updated `adf` chart to version 1.1.1
- Updated `graphviews` chart to version 0.2.1
- Updated `semantic-workbench` chart to version 1.1.1
- Updated `graphwise-graph-automation` chart to version 0.5.0 with Graph Automation 1.1.0
- Updated `graphrag` chart to version 3.0.1 with GraphRAG 2.0.0
- Updated the secrets' generation to prepare a secret token for the Document Chunker API
- Removed configurations related to the confidential Keycloak client for GraphRAG's Conversation service as they are not
  being used

### Fixed

- Fixed the secret generation in secrets.yaml for Graph Automation to render correct booleans labels

## 0.4.0

### Breaking

- Refactored the Graph Automation PostgreSQL instance to serve multiple databases for different Graph Automation
  services worker services, each with its own database credentials. The CNPG cluster has been renamed to
  `graph-automation-postgres` (from `graph-automation-workflows-postgres`) to better serve the new services. The new
  databases are:
  - `graph-automation-workflows` - operational database for the Graphwise Workflows (previosly `workflows`)
  - `graph-automation-ingestion`- a new database for the Document Ingestion workflows
  - `graph-automation-chunker` - a new database for the Document Chunker services: Chunker API, Chunker Store, Chunker
    Parse and Chunker Sectioning

### New

- Included [Mirror App Helm chart](https://github.com/poolparty-semantic-suite/charts) as part of
  the Graphwise Platform deployment. It is disabled by default, so you have to enable it. You can configure it with the
  `mirror-app` configuration section.
- Added deployment of a Kafka cluster for the Graph Automation services, managed by the Strimzi operator, see
  `automation.kafka` for configurations and details.
- Added deployment of NFS-backed PVCs for the Graph Automation services, see `automation.nfs` for more details.

### Updated

- Updated the Graph Automation Helm chart to version 0.4.0 bringing Graph Automation 1.0.0 and the new Kafka worker
  services:
  - Morph-KGC
  - Document Chunker API
  - Document Chunker Store
  - Document Chunker Parse
  - Document Chunker Sectioning
- Updated Elasticsearch to version 9.4.8 (`ontotext/poolparty-elasticsearch:9.4.8`)
- Updated Keycloak to version 2.6.2 (`ontotext/poolparty-keycloak:2.6.2`)
- Updated GraphDB to version 11.5.2 with chart 12.6.3
- Updated Graph Modeling to version 10.3.3 with chart 1.1.1
- Updated ADF chart version to 1.1.0
- Updated Semantic Workbench chart version 1.1.0
- Updated the secrets' generation to handle the new PostgreSQL database roles

## 0.3.0

### Breaking

This version contains breaking changes, mostly coming from the upstream Helm charts so make sure to follow their
migration and upgrade guidelines.

- Updated to GraphRAG chart 2.0.1 which replaces the GraphRAG Workflows Helm chart with a new generic Graphwise
  Workflows Helm chart. See
  the [Upgrade guide](https://github.com/poolparty-semantic-suite/graphrag-charts/blob/graphrag-2.0.1/charts/graphrag/UPGRADE.md#200)
  for more details.
- Configured `graphrag.workflows.name` so you need to re-create the Deployment resource if GraphRAG has been enabled.
- Upgraded Graph Modeling to version 10.3.2 (chart 1.0.1), check the following upgrade guides:
  - Graph Modeling Helm chart
    1.0.1 [UPGRADE.md](https://github.com/poolparty-semantic-suite/charts/blob/poolparty-1.0.1/poolparty/UPGRADE.md)
  - ADF Helm chart
    1.0.1 [UPGRADE.md](https://github.com/poolparty-semantic-suite/charts/blob/adf-1.0.1/adf/CHANGELOG.md)
  - Semantic Workbench Helm chart
    1.0.1 [UPGRADE.md](https://github.com/poolparty-semantic-suite/charts/blob/semantic-workbench-1.0.1/workbench/UPGRADE.md)
- Updated `keycloak.configuration.graphModelingSecret` to include new key references, you have to recreate the secret
- Updated `graph-modeling.configuration.properties` to set default values, check your overrides for any conflicting
  values
- Updated `adf.configuration.properties` to set new default values, check your overrides for any conflicts
- Updated `adf.extraEnv` to refer to a different secret key, check your overrides for any conflicts
- Updated `semantic-workbench.configuration.properties` to set new default values, check your overrides for any
  conflicts
- Updated `semantic-workbench.extraEnv` to refer to a different secret key, check your overrides for any conflicts

### New

- Included [Graph Automation Helm chart](https://github.com/poolparty-semantic-suite/graph-automation-charts) as part of
  the Graphwise Platform deployment. It is disabled by default, so you have to enable it. You can configure it with the
  `automation` configuration section.
- Added PostgreSQL cluster deployment for Graph Automation Workflows under `automation.workflows_postgres`.
- Added secrets generation in `secrets.yaml` for the Graph Automation services
- Added `keycloak.configuration.properties` that can inject key values as environment variables in the Keycloak
  container.

### Updated

- Updated GraphRAG to version 1.3.0 with GraphRAG Helm chart 2.0.1
- Updated Elasticsearch to version 9.4.5 (`ontotext/poolparty-elasticsearch:9.4.5`)
- Updated Keycloak to version 2.6.1 (`ontotext/poolparty-keycloak:2.6.1`)
- Updated GraphDB to version 11.5.0 with chart 12.5.0
- Updated Graph Modeling to version 10.3.2 with chart 1.0.1
- Updated ADF to version 1.9.0 with chart 1.0.1
- Updated Graph Views to version 1.0.1 with chart 0.2.0
- Updated Semantic Workbench to version 2.5.0 with chart 1.0.1
- Updated the secret generation to support Graph Modeling 10.3
- Simplified the secret generation to refer to `existingSecret` properties instead of duplicating them under `secrets`.
- Simplified the NOTES.txt output when GraphRAG is disabled

### Fixed

- Fixed the installation example in the README.md to use the correct `helm` CLI syntax.
- Fixed the secret generation for GraphRAG to refer to the correct namespace and template variables.

## 0.2.0

### New

- Included [Graphwise GraphRAG Helm chart](https://github.com/poolparty-semantic-suite/graphrag-charts) as part of the
  Graphwise Platform umbrella chart deployment. It is disabled by default, so you have to enable it. Check the README
  for more details.
- Added OpenID clients provisioning for Keycloak when GraphRAG is enabled, see `keycloak_provisioning` for details.
- Added `topologySpreadConstraints` for `elasticsearch`, `keycloak` and `keycloak_postgres` that overrides the default
  topology spread constraints.

### Updated

- Keycloak PostgreSQL cluster will be deployed when Keycloak is enabled as well

### Fixed

- Referred to the actual Keycloak PostgreSQL cluster name in the default topology spread constraints.

## 0.1.1

- Bumped the version of Elasticsearch to **9.3.8**.

## 0.1.0

Initial release of the Graphwise Platform Helm chart.
