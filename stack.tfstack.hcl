# stack.tfstack.hcl
#
# Reproduction case for:
# Error: Failed to serialize a *stacks.AppliedChange value for recording in the
# updated state: encoding new state for var.tfe_license in component.compute in
# preparation for saving it: : unhandled value marks
# cty.NewValueMarks(marks.Sensitive, marks.Ephemeral)
#
# Root cause suspected: a variable that is BOTH sensitive AND ephemeral
# (e.g. a license or token supplied via a Variable Set marked ephemeral in HCP Terraform)
# hits an unhandled codepath when Terraform tries to persist the applied-change record.

# ─── Required providers ────────────────────────────────────────────────────────
required_providers {
  aws = {
    source  = "hashicorp/aws"
    version = "~> 5.0"
  }
}

# ─── Input variables ───────────────────────────────────────────────────────────

# This variable intentionally carries BOTH marks so we can reproduce the bug.
# It is expected to be supplied by a HCP Terraform Variable Set that is marked
# as both sensitive AND ephemeral.
variable "tfe_license" {
  type      = string
  sensitive = true
  # ephemeral = true  # <-- the combination of sensitive + ephemeral triggers the bug
  description = "TFE/TFC license string. Supplied by a Variable Set (sensitive + ephemeral)."
}

variable "aws_region" {
  type        = string
  default     = "us-east-1"
  description = "AWS region for the compute component."
}

# ─── Components ────────────────────────────────────────────────────────────────

component "compute" {
  source = "./modules/compute"

  inputs = {
    # Passing the sensitive+ephemeral variable into the component is the exact
    # path that triggers the unhandled-marks serialisation bug.
    tfe_license = var.tfe_license
    aws_region  = var.aws_region
  }

  providers = {
    aws = provider.aws.this
  }
}

# ─── Provider configuration ────────────────────────────────────────────────────

provider "aws" "this" {
  config {
    region = var.aws_region
  }
}
