# Upgrading the Graphwise Platform Helm Chart

## From 0.6.x to 0.7.0

Version 0.7.0 updates Graph Modeling to 10.4.0 and Keycloak to 2.7.0. On its first start, Keycloak 2.7.0 migrates the
`poolparty` realm: it creates dedicated clients for ADF, Semantic Workbench and GraphViews (`adf`,
`semantic-workbench`, `graphviews`), their audience scopes and user roles. The new versions of these addons log in only
with the new clients, so they can't run before the migration is done. The old versions keep working on the migrated
realm.

A single `helm upgrade` gives no ordering guarantee between Keycloak and the applications, so upgrade in three stages:

| Stage | Chart | Values                                             | Result                                                     |
|-------|-------|----------------------------------------------------|------------------------------------------------------------|
| 1     | 0.6.x | your values + `examples/upgrade-0.7.0/stage-1.yaml` | Graph Modeling and its addons are stopped                   |
| 2     | 0.7.0 | your values + `examples/upgrade-0.7.0/stage-2.yaml` | Keycloak 2.7.0 migrates the realm, applications stay stopped |
| 3     | 0.7.0 | your values                                        | All services run the new versions                          |

Graph Modeling and its addons are unavailable from stage 1 until the end of stage 3. Keycloak is unavailable for a few
minutes in stage 2, also with more than one replica: the Keycloak Operator stops all pods before it starts pods with a
new image. Graph Automation and GraphRAG keep running, but can't log in while Keycloak is down.

The stage values are in [examples/upgrade-0.7.0](examples/upgrade-0.7.0) of this repository. They aren't part of the
packaged chart, so download them or check out the `graphwise-platform-0.7.0` tag.

On a kind cluster with all addons enabled and the images already pulled, stage 2 and stage 3 took about 2 minutes
each.

### Before you start

1. Back up the Keycloak database (`keycloak-postgres`), GraphDB and Elasticsearch. Elasticsearch 9.6.0 can't be
   downgraded once it has started on the existing data, and the realm migration can't be undone.
2. Use the same values and the same release name and namespace as for the installed release. The commands below use
   `graphwise-platform` for both and `my-values.yaml` for your values.
3. Remove the following settings from your values, both from `extraEnv` and from `configuration.properties` of the
   addon, because the new addon charts fail on them:

   | Addon                | Remove                                                                                                          | Replaced by                                                                          |
   |----------------------|-----------------------------------------------------------------------------------------------------------------|--------------------------------------------------------------------------------------|
   | `adf`                | `SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_PPT_CLIENTSECRET`, `spring.security.oauth2.client.registration.ppt.client-secret` | `ADF_OAUTH2_CLIENT_SECRET` in the `adf-keycloak-client` Secret                         |
   | `semantic-workbench` | `SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_PPT_CLIENTSECRET`, `spring.security.oauth2.client.registration.ppt.client-secret` | `WORKBENCH_OAUTH2_CLIENT_SECRET` in the `semantic-workbench-keycloak-client` Secret     |
   | `graphviews`         | `PP_USERNAME`, `PP_PASSWORD`, `pp.username`, `pp.password`                                                      | `GRAPHVIEWS_OAUTH2_CLIENT_SECRET` in the `graphviews-keycloak-client` Secret           |

   If you override `extraEnv` of these addons for other reasons, keep only your own entries.
4. Decide who gets access to the addons. After the migration, ADF and Semantic Workbench, and GraphViews in secured
   mode, require the `user` role of their client. The migration grants it to `superadmin` and to the members of one
   group per addon. By default it creates the empty groups `/ADF_Users`, `/SemanticWorkbench_Users` and
   `/GraphViews_Users`. The migration runs only once, so set these options before stage 2 if you want it to include your
   existing users:

   ```yaml
   keycloak:
     configuration:
       properties:
         # An existing group gets the role instead of the default group, e.g. the group in poolparty.user-group of ADF.
         ADF_MIGRATION_USER_GROUP_PATH: /PoolParty_Users
         SEMANTIC_WORKBENCH_MIGRATION_USER_GROUP_PATH: /PoolParty_Users
         GRAPHVIEWS_MIGRATION_USER_GROUP_PATH: /PoolParty_Users
         # Comma-separated usernames that are added to the group.
         ADF_MIGRATION_USERS: alice,bob
   ```

   After the migration, manage access in the Keycloak admin console: add users to the groups, or assign the `user`
   role of the `adf`, `semantic-workbench` or `graphviews` client to other groups.

### Stage 1: stop the applications

```shell
helm upgrade graphwise-platform graphwise-platform/graphwise-platform --version 0.6.0 \
  --namespace graphwise-platform \
  --values my-values.yaml \
  --values examples/upgrade-0.7.0/stage-1.yaml
```

Wait until the Graph Modeling, ADF, Semantic Workbench, GraphViews and Mirror App pods are gone:

```shell
kubectl --namespace graphwise-platform get pods
```

The stage values also scale Keycloak to one replica. Keep it at one until the end of stage 2: every Keycloak pod starts
the migration, and its lock works only within the pod. In a test with two replicas, both pods migrated at the same time
and one of them failed with a conflict. More replicas give no availability in stage 2 anyway, because the operator
stops all pods.

### Add the new client secrets

Keycloak 2.7.0 needs three new keys in the `keycloak-graph-modeling-secret-properties` Secret, and each addon reads the
same value from its own Secret. **Without the keys in the Keycloak Secret, the Keycloak pods don't start in stage 2**
(`CreateContainerConfigError`).

| Key in `keycloak/keycloak-graph-modeling-secret-properties` | Secret in the platform namespace and its key                       |
|-------------------------------------------------------------|--------------------------------------------------------------------|
| `ADF_KEYCLOAK_LOGIN_CLIENTSECRET`                             | `adf-keycloak-client`: `ADF_OAUTH2_CLIENT_SECRET`                    |
| `SEMANTIC_WORKBENCH_KEYCLOAK_LOGIN_CLIENTSECRET`              | `semantic-workbench-keycloak-client`: `WORKBENCH_OAUTH2_CLIENT_SECRET` |
| `GRAPHVIEWS_KEYCLOAK_LOGIN_CLIENTSECRET`                      | `graphviews-keycloak-client`: `GRAPHVIEWS_OAUTH2_CLIENT_SECRET`        |

The keys are needed even if the addons are disabled. Create them in one of these ways:

- Run `create_secrets` of the 0.7.0 [secrets.sh](../../scripts/secrets.sh). It keeps all existing Secrets and values,
  and adds only the missing keys:

  ```shell
  ../../scripts/secrets.sh create_secrets
  ```

- With `secrets.autogenerate: true`, stage 2 adds them. This needs a `helm upgrade` against the cluster, because the
  chart reads the existing values with `lookup`. It doesn't work with `helm template` or Argo CD.
- If you manage Secrets elsewhere (External Secrets, Sealed Secrets, Vault), add a random value of at least 32
  characters to both places.

### Stage 2: migrate Keycloak

```shell
helm upgrade graphwise-platform graphwise-platform/graphwise-platform --version 0.7.0 \
  --namespace graphwise-platform \
  --values my-values.yaml \
  --values examples/upgrade-0.7.0/stage-2.yaml
```

The stage values keep the applications stopped and keep Elasticsearch on 9.5.7. Wait until the migration log reports
the end of the migration:

```shell
kubectl --namespace keycloak exec keycloak-0 -- tail -3 /opt/keycloak/data/migration.log
```

```
[MIGRATION] ... [INFO ]: Migration flow complete for 'poolparty'. Marker published at /opt/keycloak/data/migration_done.
[MIGRATION] ... [INFO ]: Migration Orchestrator finished successfully.
[MIGRATION] ... [INFO ]: Released the migration lock for realm 'poolparty'.
```

In the Keycloak admin console, the `poolparty` realm now has the clients `adf`, `semantic-workbench` and `graphviews`.

> [!NOTE]
> The `keycloak-provision` Job that runs after the upgrade isn't the migration, and its completion doesn't mean that
> the migration is done.

### Stage 3: start the new versions

```shell
helm upgrade graphwise-platform graphwise-platform/graphwise-platform --version 0.7.0 \
  --namespace graphwise-platform \
  --values my-values.yaml
```

This starts Graph Modeling 10.4.0 and its addons, upgrades Elasticsearch to 9.6.0 and scales Keycloak back to your
number of replicas.

> [!NOTE]
> If you use Helm v4, add `--server-side=false` to all `helm upgrade` commands, see the [README](README.md).

### Rollback

Until stage 3, you can return to 0.6.x with `helm rollback` to the revision before stage 1:

```shell
helm history graphwise-platform --namespace graphwise-platform
helm rollback graphwise-platform <revision> --namespace graphwise-platform --wait --timeout 20m
```

Keycloak 2.6.3 runs on the migrated realm and the previous versions of Graph Modeling and its addons work with it. Its
migration log reports `Migration Orchestrator failed or stopped (e.g. downgrade)`, which is expected. When you upgrade
again later, the migration doesn't run a second time.

After stage 3, a rollback isn't possible: Elasticsearch 9.6.0 has changed the data, and 9.5.7 can't start on it.
Restore your backups instead.

### GitOps

With Argo CD or Flux, apply the three stages as three separate syncs, each with its values, and wait for the result of a
stage before the next one. Create the client secrets with your secret management before stage 2, because `lookup`
returns nothing in these tools.
