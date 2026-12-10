<!-- Frontmatter
name: Multi-node HA MAAS stack
description: Bootstraps a Juju controller on LXD and deploys a highly available Charmed MAAS cluster (3 regions, 3 PostgreSQL, HAProxy with Keepalived) with optional S3 backups.
-->
# Multi-node stack example

A production-oriented example stack that deploys a full HA Charmed MAAS cluster.

## What this stack deploys

This stack deploys a highly available MAAS cluster with:
- 1 Juju controller
- 3 MAAS region units (region+rack mode)
- 3 PostgreSQL units
- 3 HAProxy units with subordinate Keepalived for load balancing
- (Optional) S3 integrator charms for backup functionality
- Initial MAAS configuration with example resources. Node scripts are not configured; see the single-node stack for an example.

## Prerequisites

- Approximately 27GB of RAM to run successfully with the pre-populated constraints in `terragrunt.stack.hcl` (determined by summing the machine count and the machine constraints)
- See the full [prerequisites](https://github.com/canonical/charmed-maas-terraform-deployment/blob/main/README.md#prerequisites) in the root README.
- (Optional) S3-compatible storage for backup integration.

## Configuration

Settings are split in two:

- **Non-secret settings** go in `terragrunt.values.hcl`, next to `terragrunt.stack.hcl`. `terragrunt.values.hcl.sample` lists every key with an example.
- **Secrets** are read from environment variables, so they never need to be written to a file. `.env.sample` lists them.

`terragrunt.values.hcl`:

| Key | Required | Default | Description |
| --- | --- | --- | --- |
| `lxd_address` | yes | | LXD API endpoint Juju uses, e.g. `"https://10.10.0.1:8443"` |
| `catalog_ref` | no | `"main"` | Git ref of this repository for the units and modules. Pin it to a release tag. |
| `controller_name` | no | `"maas-controller"` | Name of the Juju controller to bootstrap |
| `lxd_project` | no | `"default"` | LXD project for the MAAS, PostgreSQL and HAProxy VMs |
| `virtual_ip` | no | `""` (unset) | Virtual IP for HA MAAS; configures Keepalived when set |
| `maas_url` | no | `""` (unset) | MAAS API URL; derived from `virtual_ip` or the unit IPs when unset |
| `admin_ssh_import` | no | `""` | MAAS admin SSH key source, e.g. `"gh:<username>"` or `"lp:<username>"` |
| `ssl_cert_path` | no | `""` (unset) | TLS certificate path for MAAS TLS mode |
| `ssl_key_path` | no | `""` (unset) | TLS key path for MAAS TLS mode |
| `ssl_cacert_path` | no | `""` (unset) | CA certificate path, if the TLS certificate is self-signed |
| `s3_ca_chain_file_path` | no | `""` | CA chain for the S3 endpoint used for backups |

Environment variables:

| Variable | Description |
| --- | --- |
| `LXD_TRUST_TOKEN` | LXD trust token, from `lxc config trust add --name charmed-maas` |
| `MAAS_ADMIN_PASSWORD` | MAAS admin password |
| `S3_ACCESS_KEY` | (Optional) S3 access key, when backups are enabled |
| `S3_SECRET_KEY` | (Optional) S3 secret key, when backups are enabled |

Everything else (charm channels, constraints, HA toggles, backup settings, example MAAS configuration) is set directly in `terragrunt.stack.hcl`; edit it in place.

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
4. Set the secrets:

   ```bash
   cp .env.sample .env   # then edit it
   source .env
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
cp .env.sample .env                                     # then edit it
source .env
terragrunt stack run plan
terragrunt stack run apply
```

For a step-by-step guide, see [How to deploy a multi-node stack](https://github.com/canonical/charmed-maas-terraform-deployment/blob/main/docs/How-to%20guides/how_to_deploy_multi_node_stack.md).

> [!NOTE]
> When uploading images through HAProxy:
> * Connections are sticky by default; A client will continue to connect to the same backend server unless that server becomes unavailable.
> * Due to MAAS limitations, image uploads will fail (as part of the image content has been sent to two seperate MAAS regions) and will need to be re-uploaded.
