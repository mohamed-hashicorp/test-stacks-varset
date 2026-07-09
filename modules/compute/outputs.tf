# modules/compute/outputs.tf

output "ssm_parameter_name" {
  description = "Name of the SSM parameter that holds the license reference."
  value       = aws_ssm_parameter.license_ref.name
}

output "ssm_parameter_arn" {
  description = "ARN of the SSM parameter."
  value       = aws_ssm_parameter.license_ref.arn
}
