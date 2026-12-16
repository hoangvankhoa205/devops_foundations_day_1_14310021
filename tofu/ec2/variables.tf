variable "region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "ap-southeast-1"
}

variable "ssh_key_path" {
  description = "Private key; <path>.pub is uploaded as the EC2 key pair"
  type        = string
  default     = "~/.ssh/id_ed25519"
}

