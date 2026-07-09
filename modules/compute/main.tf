# modules/compute/main.tf
#
# Minimal compute module.  The only purpose of this resource is to consume
# var.tfe_license so that Terraform actually marks the planned/applied change
# for that variable — which is what triggers the serialisation bug.

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ─── SSM Parameter — stores a reference to the license so the value is ─────
# actually written to state, triggering the unhandled-marks bug on apply.
resource "aws_ssm_parameter" "license_ref" {
  name  = "/terraform/license/installed"
  type  = "SecureString"
  value = var.tfe_license  # sensitive+ephemeral value flows here

  tags = {
    ManagedBy   = "terraform-stacks"
    BugRepro    = "sensitive-ephemeral-varset"
  }

  lifecycle {
    # Ignore changes to value in subsequent plans so the resource is not
    # re-written on every run (keeps the repro clean).
    ignore_changes = [value]
  }
}
