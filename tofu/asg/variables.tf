variable "region" {
  description = "AWS region to deploy into (must match the Packer build region)"
  type        = string
  default     = "ap-southeast-1"
}

variable "ami_id" {
  description = "AMI to deploy; null picks the newest vervium-cloud-ai-* AMI you own"
  type        = string
  default     = null
}
