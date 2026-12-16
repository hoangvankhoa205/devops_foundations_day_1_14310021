# Exercise 1: SSH only from your current public IP.
data "http" "my_ip" {
  url = "https://checkip.amazonaws.com"
  lifecycle {
    postcondition {
      condition     = self.status_code == 200 && can(cidrhost("${chomp(self.response_body)}/32", 0))
      error_message = "Could not detect your public IP."
    }
  }
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-resolute-26.04-amd64-server-*"]
  }
}

resource "aws_key_pair" "this" {
  key_name   = "vervium-cloud-ai"
  public_key = file(pathexpand("${var.ssh_key_path}.pub"))
}

resource "aws_security_group" "http_ssh" {
  name        = "http-ssh"
  description = "HTTP on 8080 from anywhere, SSH on 22 from my IP"
}

resource "aws_vpc_security_group_ingress_rule" "ssh" {
  security_group_id = aws_security_group.http_ssh.id
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = "${chomp(data.http.my_ip.response_body)}/32"
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  security_group_id = aws_security_group.http_ssh.id
  ip_protocol       = "tcp"
  from_port         = 8080
  to_port           = 8080
  cidr_ipv4         = "0.0.0.0/0" # public web app, per the lab
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.http_ssh.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0" # needs mise.run, nodejs.org, npm registry
}

resource "aws_instance" "app" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3.micro"
  key_name               = aws_key_pair.this.key_name
  vpc_security_group_ids = [aws_security_group.http_ssh.id]
  tags                   = { Name = "vervium-cloud-ai" }

  metadata_options {
    http_tokens = "required" # IMDSv2
  }
  root_block_device {
    encrypted = true
  }

  # SG rules must exist before provisioners try to SSH in.
  depends_on = [
    aws_vpc_security_group_ingress_rule.ssh,
    aws_vpc_security_group_egress_rule.all, # install steps need outbound internet
  ]

  # ponytail: provisioners only run on create. Redeploy app changes with: tofu apply -replace=aws_instance.app
  lifecycle {
    ignore_changes = [ami] # new Ubuntu AMIs shouldn't replace the running VM
  }

  connection {
    host        = self.public_ip
    user        = "ubuntu"
    private_key = file(pathexpand(var.ssh_key_path))
  }

  # Same steps as the lab's scp + ssh. Files listed individually so local node_modules isn't uploaded.
  provisioner "remote-exec" {
    inline = ["mkdir -p ~/app"]
  }
  provisioner "file" {
    source      = "${path.module}/../../app/app.js"
    destination = "/home/ubuntu/app/app.js"
  }
  provisioner "file" {
    source      = "${path.module}/../../app/package.json"
    destination = "/home/ubuntu/app/package.json"
  }
  provisioner "file" {
    source      = "${path.module}/../../app/package-lock.json"
    destination = "/home/ubuntu/app/package-lock.json"
  }
  provisioner "file" {
    source      = "${path.module}/../../app/.mise.toml"
    destination = "/home/ubuntu/app/.mise.toml"
  }
  provisioner "file" {
    source      = "${path.module}/../../app/views"
    destination = "/home/ubuntu/app"
  }
  provisioner "remote-exec" {
    script = "${path.module}/deploy.sh"
  }
}

