<!-- Frontmatter
name: Existing-model MAAS stack
description: Deploys Charmed MAAS into a pre-existing Juju model on a pre-existing controller, without managing the lifecycle of either.
-->
# Existing-model stack example

An example stack that deploys charmed MAAS into a **pre-existing** Juju model on a
**pre-existing** controller, without managing the lifecycle of either.

Unlike the single-node and multi-node stacks, this stack has **no `juju_bootstrap` unit**.
The controller and model are assumed to already exist and be managed outside of this
stack (for example by a platform team, or bootstrapped by hand). Terraform/Terragrunt
only deploys the MAAS workload into the existing model; it never creates or destroys
the model or the controller.

## What this stack deploys

Into an existing Juju model:

- 1 MAAS region unit
- 1 PostgreSQL unit

## Prerequisites

- An existing Juju controller you have credentials for.
- An existing Juju model on that controller.

## Configuration

Settings are split in two:

- **Non-secret settings** go in `terragrunt.values.hcl`, next to `terragrunt.stack.hcl`. `terragrunt.values.hcl.sample` lists every key with an example.
- **Secrets** are read from environment variables, so they never need to be written to a file.

`terragrunt.values.hcl`:

| Key | Required | Default | Description |
| --- | --- | --- | --- |
| `juju_controller_addresses` | yes | | Controller API endpoints, as a list, e.g. `["10.10.0.2:17070"]` |
| `juju_username` | yes | | Controller username |
| `juju_ca_certificate` | yes | | Controller CA certificate |
| `model_uuid` | yes | | UUID of the model to deploy into |
| `catalog_ref` | no | `"main"` | Git ref of this repository for the unit and module. Pin it to a release tag. |

Environment variables:

| Variable | Description |
| --- | --- |
| `JUJU_PASSWORD` | Controller password |
| `MAAS_ADMIN_PASSWORD` | MAAS admin password |

Everything else (charm channel, MAAS admin username and email) is set directly in `terragrunt.stack.hcl`; edit it in place.

### Reading the controller details from Juju

With `juju` logged in to the controller, this writes the required keys to `terragrunt.values.hcl` (replacing the file) and exports `JUJU_PASSWORD`. Set `CONTROLLER` and `MODEL` first:

```bash
CONTROLLER=<controller>
MODEL=<model>
CONTROLLER_JSON=$(juju show-controller "$CONTROLLER" --show-password --format json)
cat > terragrunt.values.hcl <<EOF
juju_controller_addresses = $(echo "$CONTROLLER_JSON" | jq -c --arg c "$CONTROLLER" '.[$c].details["api-endpoints"]')
juju_username             = $(echo "$CONTROLLER_JSON" | jq --arg c "$CONTROLLER" '.[$c].account.user')
juju_ca_certificate       = $(echo "$CONTROLLER_JSON" | jq --arg c "$CONTROLLER" '.[$c].details["ca-cert"]')
model_uuid                = $(juju show-model "$MODEL" --format json | jq '.[]."model-uuid"')
EOF
export JUJU_PASSWORD=$(echo "$CONTROLLER_JSON" | jq -r --arg c "$CONTROLLER" '.[$c].account.password')
```

To pin `catalog_ref`, add it to `terragrunt.values.hcl` afterwards.

## Deploy from the catalog

1. Create a directory for your deployment with a `root.hcl` above it. The unit includes a file named exactly `root.hcl`, which sets where state is stored:

   ```text
   my-infrastructure/
   ├── root.hcl
   └── maas/
   ```

   A minimal `root.hcl` with local state, which also points `terragrunt catalog` at this repository:

   ```hcl
   remote_state {
     backend = "local"
     generate = {
       path      = "backend.tf"
       if_exists = "overwrite_terragrunt"
     }
     config = {
       path = "${get_parent_terragrunt_dir()}/.terragrunt-local-state/${path_relative_to_include()}/terraform.tfstate"
     }
   }

   catalog {
     urls = ["git::https://github.com/canonical/charmed-maas-terraform-deployment.git?ref=main"]
   }
   ```

2. From the empty `maas/` directory, run `terragrunt catalog`, open the **Stacks** tab, select this stack and press `s`. Fill in the form, or press `ctrl+d` to skip it. Required fields take HCL values, so quote strings and write lists as `["10.10.0.2:17070"]`. The stack is copied into the **current directory** together with a generated `terragrunt.values.hcl`.
3. Fill in `terragrunt.values.hcl`, either by replacing every `"TODO"` or with the commands in [Reading the controller details from Juju](#reading-the-controller-details-from-juju).
4. Export the secrets (`JUJU_PASSWORD` is already exported if you used those commands):

   ```bash
   export JUJU_PASSWORD="..."
   export MAAS_ADMIN_PASSWORD="..."
   ```

5. Plan, then deploy:

   ```bash
   terragrunt stack run plan
   terragrunt stack run apply
   ```

## Deploy from a clone of this repository

The stack uses [`examples/root.hcl`](https://github.com/canonical/charmed-maas-terraform-deployment/blob/main/examples/root.hcl) automatically. From this directory:

```bash
cp terragrunt.values.hcl.sample terragrunt.values.hcl   # then edit it, or use the commands above
export JUJU_PASSWORD="..."
export MAAS_ADMIN_PASSWORD="..."
terragrunt stack run plan
terragrunt stack run apply
```

For more detail, see [How to deploy to a bootstrapped controller](https://github.com/canonical/charmed-maas-terraform-deployment/blob/main/docs/How-to%20guides/how_to_deploy_to_a_bootstrapped_controller.md).
