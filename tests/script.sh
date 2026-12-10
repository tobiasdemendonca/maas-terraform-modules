#!/bin/bash

# MAAS Single Node Deployment Script
# Simple automated deployment using Terraform modules

set -ex

# Install prerequisites
sudo snap install lxd --channel=5.21/stable
sudo snap install juju --channel=3.6/stable
sudo snap install terraform --classic
sudo snap install terragrunt --classic

lxd init --auto --network-address 0.0.0.0

# Extract and enter terraform directory
tar -xzf tests.tar.gz

# Configuration
cd terraform
ROOT_DIR=$(pwd)

# Check if SMOKE_TEST is true
SMOKE_TEST=$(cat ../run_smoke_test.txt)

# Install prerequisites for tests if not smoke test
if [ "$SMOKE_TEST" != "true" ]; then
  echo "Installing test prerequisites..."
  sudo apt install -y make golang-1.23
  sudo ln -sf ../lib/go-1.23/bin/go /usr/bin/go

  git clone https://github.com/canonical/terraform-provider-maas.git || true
fi

# Export common secrets for both stacks
export MAAS_ADMIN_PASSWORD="$(openssl rand -base64 32)"

# Loop through both example stacks
STACK_DIRS=(
  "examples/stacks/single-node"
  "examples/stacks/multi-node"
)

for STACK_DIR in "${STACK_DIRS[@]}"; do
  # Initialize LXD and get trust token
  cd modules/lxd-init
  terraform init && terraform apply -auto-approve
  LXD_TRUST_TOKEN=$(terraform output -raw maas_charms_token)
  LXD_TRUST_TOKEN_VM_HOST=$(terraform output -raw maas_vm_host_token)
  cd $ROOT_DIR

  # Export secrets for the stack deployment
  export LXD_TRUST_TOKEN

  # Write the non-secret stack settings
  cat > "$STACK_DIR/terragrunt.values.hcl" <<EOF
lxd_address = "https://10.0.2.1:8443"
lxd_project = "maas-system"
EOF

  # If multi-node, reserve an ip address for the VIP.
  if [ "$(basename "$STACK_DIR")" = "multi-node" ]; then
    echo 'virtual_ip = "10.0.2.210"' >> "$STACK_DIR/terragrunt.values.hcl"
  fi

  echo "=========================================="
  echo "Deploying MAAS stack: ${STACK_DIR}"
  echo "=========================================="

  # Plan then deploy the stack. Use --source-map to point to local modules, instead of the remote
  # git repository defined in the units
  cd "$STACK_DIR"
  terragrunt stack run plan  \
  --source-map "git::https://github.com/canonical/charmed-maas-terraform-deployment.git=$ROOT_DIR"
  
  terragrunt stack run apply \
  --source-map "git::https://github.com/canonical/charmed-maas-terraform-deployment.git=$ROOT_DIR" \
  --non-interactive

  # Retrieve outputs from the deployed stack
  MAAS_DEPLOY_OUTPUT=$(terragrunt stack output -json maas_deploy)
  MAAS_API_URL=$(echo "$MAAS_DEPLOY_OUTPUT" | jq -r '.maas_deploy.maas.api_url')
  MAAS_API_KEY=$(echo "$MAAS_DEPLOY_OUTPUT" | jq -r '.maas_deploy.maas.api_key')
  RACK_CONTROLLER=$(echo "$MAAS_DEPLOY_OUTPUT" | jq -r '.maas_deploy.maas_machines[0]')

  # Return to terraform directory
  cd $ROOT_DIR

  echo "MAAS deployment completed successfully for ${STACK_DIR}"


  # If SMOKE_TEST is true, skip acceptance tests
  if [ "$SMOKE_TEST" != "true" ]; then

    # Log in to Juju controller using credentials from Terragrunt stack output
    JUJU_CREDS=$(terragrunt stack output -working-dir $STACK_DIR -json juju_bootstrap.juju_controller | jq -r '.juju_bootstrap.juju_controller')
    JUJU_CONTROLLER_ADDRESS=$(echo "$JUJU_CREDS" | jq -r '.controller_addresses[0]')
    JUJU_USERNAME=$(echo "$JUJU_CREDS" | jq -r '.username')
    JUJU_PASSWORD=$(echo "$JUJU_CREDS" | jq -r '.password')
    echo "$JUJU_PASSWORD" | juju login -c maas-controller "$JUJU_CONTROLLER_ADDRESS" -u "$JUJU_USERNAME" --trust --no-prompt

    # Apply extra MAAS configuration
    cd modules/maas-extra-config
    terraform init && MAAS_API_URL="$MAAS_API_URL" MAAS_API_KEY="$MAAS_API_KEY" TF_VAR_lxd_trust_token="$LXD_TRUST_TOKEN_VM_HOST" TF_VAR_rack_controller="$RACK_CONTROLLER" terraform apply -var-file="$ROOT_DIR/config/maas-extra-config.tfvars" -auto-approve
    TF_ACC_VM_HOST_ID=$(terraform output -raw maas_vm_host_id)
    cd $ROOT_DIR

    ## Terraform acceptance tests setup
    echo "Running Terraform acceptance tests for ${STACK_DIR}..."

    # Set test environment variables
    export MAAS_API_URL
    export MAAS_API_KEY
    export TF_ACC_VM_HOST_ID
    export TF_ACC_NETWORK_INTERFACE_MACHINE="acceptance-vm"
    export TF_ACC_BLOCK_DEVICE_MACHINE="acceptance-vm"
    export TF_ACC_TAG_MACHINES="acceptance-vm"
    export TF_ACC_MACHINE_HOSTNAME="acceptance-vm"
    export TF_ACC_RACK_CONTROLLER_HOSTNAME="$RACK_CONTROLLER"
    export TF_ACC_BOOT_RESOURCES_OS="noble"
    export TF_ACC_CONFIGURATION_DISTRO_SERIES="noble"
    export MAAS_VERSION="3.7"

    # Run a subset of Terraform provider acceptance tests to validate the
    # deployment without increasing the likelihood of flaky tests.
    cd terraform-provider-maas
    make testacc TESTARGS='-skip="MAASBootSource_|MAASConfiguration|MAASVMHost_|MAASInstance_"'
    sleep 15
    make testacc TESTARGS='-run="MAASInstance_basic"'
    make testacc TESTARGS='-run MAASConfiguration'
    cd $ROOT_DIR

    echo "Terraform acceptance tests completed successfully for ${STACK_DIR}."

    # Destroy the extra MAAS configuration
    cd modules/maas-extra-config
    MAAS_API_URL="$MAAS_API_URL" MAAS_API_KEY="$MAAS_API_KEY" TF_VAR_lxd_trust_token="$LXD_TRUST_TOKEN_VM_HOST" TF_VAR_rack_controller="$RACK_CONTROLLER" terraform destroy -var-file="$ROOT_DIR/config/maas-extra-config.tfvars" -auto-approve
    cd $ROOT_DIR

    # Unregistering Juju controller
    juju unregister maas-controller --no-prompt
  else
    echo "SMOKE_TEST=true; skipping acceptance tests and maas-extra-config for ${STACK_DIR}"
  fi

  # Destroy the stack
  echo "Destroying MAAS stack: ${STACK_DIR}"
  cd $STACK_DIR
  terragrunt stack run destroy \
  --source-map "git::https://github.com/canonical/charmed-maas-terraform-deployment.git=$ROOT_DIR" \
  --non-interactive
  cd $ROOT_DIR
done

# ============================================================================
# Existing-model stack
# ----------------------------------------------------------------------------
# Deploy charmed MAAS into a PRE-EXISTING Juju model on a PRE-EXISTING
# controller. This stack has no juju_bootstrap unit, so a prep step bootstraps a
# controller and creates the model beforehand (representing infrastructure owned
# outside the stack). The stack must reuse that model without creating a new one.
#
# This block is self-contained (it bootstraps its own controller onto the local
# LXD), so the loop above can be commented out for faster iteration.
# ============================================================================
echo "=========================================="
echo "Deploying MAAS stack: existing-model"
echo "=========================================="

# --- Prep: bootstrap an external controller and create the target model ---
# The controller and model are created here, NOT by the stack, so from the
# stack's point of view they already exist.
juju bootstrap localhost existing-controller
juju add-model existing-maas

# Extract the controller credentials and model UUID to feed the stack. The
# password is a secret and goes through the environment; the rest is written to
# the stack's terragrunt.values.hcl (jq emits JSON, which is valid HCL here).
CONTROLLER_JSON=$(juju show-controller existing-controller --show-password --format json)
export JUJU_PASSWORD=$(echo "$CONTROLLER_JSON" | jq -r '.["existing-controller"].account.password')
MODEL_UUID=$(juju show-model existing-maas --format json | jq -r '.[]."model-uuid"')
cat > examples/stacks/existing-model/terragrunt.values.hcl <<EOF
juju_controller_addresses = $(echo "$CONTROLLER_JSON" | jq -c '.["existing-controller"].details["api-endpoints"]')
juju_username             = $(echo "$CONTROLLER_JSON" | jq '.["existing-controller"].account.user')
juju_ca_certificate       = $(echo "$CONTROLLER_JSON" | jq '.["existing-controller"].details["ca-cert"]')
model_uuid                = "${MODEL_UUID}"
EOF

echo "Deploying into existing model: $MODEL_UUID"

# --- Deploy the stack into the existing model ---
cd examples/stacks/existing-model
terragrunt stack run apply \
--source-map "git::https://github.com/canonical/charmed-maas-terraform-deployment.git=$ROOT_DIR" \
--non-interactive
cd $ROOT_DIR

# Assert the module did NOT create its own "maas" model (existing-model mode).
# Scope to existing-controller so unrelated controllers/models can't false-fail.
if juju models -c existing-controller --format json | jq -e '.models[] | select(.["short-name"] == "maas")' >/dev/null; then
  echo "ERROR: a 'maas' model was created; existing-model mode should reuse the provided model only" >&2
  exit 1
fi

echo "existing-model MAAS deployment completed successfully (model reused, not created)"

# --- Destroy the stack (leaves the pre-existing controller and model intact) ---
echo "Destroying MAAS stack: existing-model"
cd examples/stacks/existing-model
terragrunt stack run destroy \
--source-map "git::https://github.com/canonical/charmed-maas-terraform-deployment.git=$ROOT_DIR" \
--non-interactive
cd $ROOT_DIR

# --- Prep teardown: the model and controller are ours to remove here ---
juju destroy-controller existing-controller --no-prompt --destroy-all-models --force

echo "All stack deployments and tests completed successfully!"
