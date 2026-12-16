output "url" {
  description = "App URL"
  value       = "http://${aws_instance.app.public_ip}:8080"
}

output "ssh" {
  description = "SSH command for the instance"
  value       = "ssh -i ${var.ssh_key_path} ubuntu@${aws_instance.app.public_ip}"
}
