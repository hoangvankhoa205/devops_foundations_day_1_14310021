packer {
  required_plugins {
    amazon = {
      version = ">= 1.8.1"
      source  = "github.com/hashicorp/amazon"
    }
  }
}

locals {
  # Evaluated once per run, so every reference gets the same (UTC) value.
  build_time = formatdate("YYYYMMDD-hhmmss", timestamp())
}

# Latest official Ubuntu 26.04 AMI, so each build picks up current security patches.
data "amazon-ami" "ubuntu" {
  filters = {
    name                = "ubuntu/images/hvm-ssd-gp3/ubuntu-resolute-26.04-amd64-server-*"
    root-device-type    = "ebs"
    virtualization-type = "hvm"
  }
  most_recent = true
  owners      = ["099720109477"] # Canonical
  region      = var.region
}

source "amazon-ebs" "ubuntu" {
  ami_name        = "vervium-cloud-ai-${local.build_time}"
  ami_description = "Vervium Cloud AI on Ubuntu 26.04"
  instance_type   = var.instance_type
  region          = var.region
  source_ami      = data.amazon-ami.ubuntu.id
  ssh_username    = "ubuntu"
  encrypt_boot    = true
  imds_support    = "v2.0" # instances launched from this AMI default to IMDSv2

  metadata_options {
    http_tokens = "required"
  }

  tags = {
    Name        = "vervium-cloud-ai"
    Application = "vervium-cloud-ai"
    GitCommit   = var.git_commit
    BuildTime   = local.build_time
    BaseAMI     = data.amazon-ami.ubuntu.id
  }
}

build {
  sources = ["source.amazon-ebs.ubuntu"]

  # Copies the app folder to /tmp/app
  provisioner "file" {
    source      = "${path.root}/../app"
    destination = "/tmp/"
  }

  provisioner "shell" {
    inline = [
      "set -eux",
      # Let first-boot apt finish so it doesn't hold the dpkg lock
      "cloud-init status --wait > /dev/null",
      # Node 25 prebuilt binaries link libatomic; not guaranteed in the Ubuntu cloud image (no-op if present)
      "sudo apt-get update -qq",
      "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq libatomic1",

      # Limited OS user that runs the app (gets a home dir)
      "sudo useradd -m -s /bin/bash app-user",
      "sudo mv /tmp/app /home/app-user/app",
      "sudo rm -rf /home/app-user/app/node_modules", # local (macOS) copy; npm ci rebuilds it
      "sudo chown -R app-user:app-user /home/app-user/app",
      "sudo -u app-user -H bash -lc /home/app-user/app/install-dependencies.sh",

      # systemd supervises the app: starts on boot, restarts on crash
      "sudo mv /home/app-user/app/vervium-cloud-ai.service /etc/systemd/system/",
      "sudo chown root:root /etc/systemd/system/vervium-cloud-ai.service",
      "sudo systemctl enable vervium-cloud-ai",
    ]
  }
}
