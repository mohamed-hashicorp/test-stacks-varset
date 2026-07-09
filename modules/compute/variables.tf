# modules/compute/variables.tf
#
# NOTE: Inside a module called from a Stack component, variables that receive
# a sensitive+ephemeral value from the stack layer must themselves be declared
# as sensitive=true.  The `ephemeral` attribute is a stack-layer concern and
# does NOT propagate into child modules via component inputs.

variable "tfe_license" {
  type        = string
  sensitive   = true
  description = "TFE/TFC license. Passed in from the stack as a sensitive+ephemeral value."
}

variable "aws_region" {
  type        = string
  default     = "us-east-1"
  description = "AWS region."
}
