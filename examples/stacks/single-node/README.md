<!-- Frontmatter
name: Single-node MAAS stack
description: Bootstraps a Juju controller on LXD and deploys a single-node Charmed MAAS (1 region, 1 PostgreSQL) with initial configuration. The simplest starting point.
-->
# Single-node stack example

The simplest example stack. This is a good starting point for users new to Terragrunt stacks and Charmed MAAS.

## What this stack deploys

This stack deploys:
- 1 Juju controller
- 1 MAAS region unit (region+rack mode)
- 1 PostgreSQL unit
- Initial MAAS configuration with example resources, including an example node script from `resources/`

## Prerequisites

See the full [prerequisites](https://github.com/canonical/charmed-maas-terraform-deployment/blob/main/README.md#prerequisites) in the root README.

## Configuration

Settings are split in two:

- **Non-secret settings** go in `terragrunt.values.hcl`, next to `terragrunt.stack.hcl`. `terragrunt.values.hcl.sample` lists every key with an example.
- **Secrets** are read from environment variables, so they never need to be written to a file.

`terragrunt.values.hcl`:

| Key | Required | Default | Description |
| --- | --- | --- | --- |
| `lxd_address` | yes | | LXD API endpoint Juju uses, e.g. `"https://10.10.0.1:8443"` |
| `catalog_ref` | no | `"main"` | Git ref of this repository for the units and modules. Pin it to a release tag. |
| `controller_name` | no | `"maas-controller"` | Name of the Juju controller to bootstrap |
| `lxd_project` | no | `"default"` | LXD project for the MAAS and PostgreSQL VMs |

Environment variables:

| Variable | Description |
| --- | --- |
| `LXD_TRUST_TOKEN` | LXD trust token, from `lxc config trust add --name charmed-maas` |
| `MAAS_ADMIN_PASSWORD` | MAAS admin password |

Everything else (charm channels, constraints, example MAAS configuration) is set directly in `terragrunt.stack.hcl`; edit it in place.

## Deploy from the catalog

1. Create a directory for your deployment with a `root.hcl` above it. The units include a file named exactly `root.hcl`, which sets where state is stored:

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

2. From the empty `maas/` directory, run `terragrunt catalog`, open the **Stacks** tab, select this stack and press `s`. Fill in the form, or press `ctrl+d` to skip it. Required fields take HCL values, so quote strings: `"https://10.10.0.1:8443"`. The stack is copied into the **current directory** together with a generated `terragrunt.values.hcl`.
3. Edit `terragrunt.values.hcl` and replace every `"TODO"`.
4. Export the secrets:

   ```bash
   export LXD_TRUST_TOKEN="..."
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
cp terragrunt.values.hcl.sample terragrunt.values.hcl   # then edit it
export LXD_TRUST_TOKEN="..."
export MAAS_ADMIN_PASSWORD="..."
terragrunt stack run plan
terragrunt stack run apply
```

For a step-by-step guide, see [How to deploy a single-node stack](https://github.com/canonical/charmed-maas-terraform-deployment/blob/main/docs/How-to%20guides/how_to_deploy_single_node_stack.md). For a tutorial covering the concepts, see [Getting started with stacks](https://github.com/canonical/charmed-maas-terraform-deployment/blob/main/docs/Tutorials/getting_started_with_stacks.md).
