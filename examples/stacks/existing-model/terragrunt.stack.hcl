// Existing-model example stack.
//
// Unlike the single-node and multi-node stacks, this stack does NOT include a
// juju_bootstrap unit. It represents the case where the Juju controller and the
// target model already exist and are managed outside of this stack (for example
// by a platform team, or bootstrapped by hand). This stack only deploys the
// charmed MAAS workload into that pre-existing model, and never creates or
// destroys the model or the controller.
//
// Non-secret settings come from terragrunt.values.hcl next to this file so the
// same file works for any external controller/model; copy
// terragrunt.values.hcl.sample to get started. Secrets are read from
// environment variables:
//   - JUJU_PASSWORD       : controller password
//   - MAAS_ADMIN_PASSWORD : MAAS admin password
//
// See docs/How-to guides/how_to_deploy_to_a_bootstrapped_controller.md for how
// to obtain the controller credentials and the model UUID.

locals {
  // Git ref of this repository used for both the unit and the module it wraps.
  // Pin this to a release tag for real deployments.
  catalog_ref = try(values.catalog_ref, "main")
}

unit "maas_deploy" {
  // A Git URL rather than a relative path, so this stack keeps working when it is
  // copied out of this repository (e.g. scaffolded with `terragrunt catalog`).
  // To test local changes to the units, run with
  // --source-map "git::https://github.com/canonical/charmed-maas-terraform-deployment.git=<path to your clone>"
  source = "git::https://github.com/canonical/charmed-maas-terraform-deployment.git//units/maas-deploy?ref=${local.catalog_ref}"

  path = "maas-deploy"

  values = {
    // This version here is used as the version passed down to the unit
    // to use when fetching the OpenTofu/Terraform module.
    version = local.catalog_ref

    // Existing controller: provide credentials directly instead of a
    // juju_bootstrap_path dependency, since the controller is not managed here.
    juju_controller = {
      controller_addresses = values.juju_controller_addresses
      username             = values.juju_username
      password             = get_env("JUJU_PASSWORD")
      ca_certificate       = values.juju_ca_certificate
    }

    // Existing model: deploy into this model instead of creating one. Because
    // model_uuid is set, the model-creation inputs (juju_cloud_name,
    // juju_cloud_region, lxd_project) are not needed and are omitted.
    model_uuid = values.model_uuid

    // -- Workload: MAAS
    charm_maas_region_channel = "3.8/candidate"

    // -- MAAS Admin configuration
    admin_username = "admin"
    admin_password = get_env("MAAS_ADMIN_PASSWORD")
    admin_email    = "admin@maas.io"
  }
}
