# deployments.tfdeploy.hcl
#
# Wires up the stack for HCP Terraform deployment and references the
# Variable Set that contains the sensitive+ephemeral tfe_license variable.

deployment "production" {
  inputs = {
    aws_region  = "us-east-1"
    # tfe_license is intentionally NOT hardcoded here.
    # It must come from a Variable Set configured in HCP Terraform that has
    # the variable marked as both Sensitive and Ephemeral.
    # This is what triggers:
    #   cty.NewValueMarks(marks.Sensitive, marks.Ephemeral)
  }
}

# ─── Variable Set mapping ──────────────────────────────────────────────────────
# In HCP Terraform UI / API, create a Variable Set with:
#   Name:      "stack-licenses"
#   Variable:  tfe_license  (type=string, sensitive=true, ephemeral=true)
#
# Then assign that Variable Set to this stack's workspace/project.
# The variable will be injected automatically at plan/apply time.
#
# If you want to supply it inline for local testing only, add:
#
#   identity_token "hcp" {
#     audience = ["api.hashicorp.cloud"]
#   }
#
# and pass tfe_license via a .tfvars file (see testing.tfvars).
