variable "region" {
  description = "AWS region to build the AMI in"
  type        = string
  default     = "ap-southeast-1"
}

variable "instance_type" {
  description = "Temporary build instance type"
  type        = string
  default     = "t3.micro"
}

variable "git_commit" {
  description = "Commit the AMI was built from (packer build -var git_commit=$(git rev-parse --short HEAD) .)"
  type        = string
  default     = "unknown"
}
