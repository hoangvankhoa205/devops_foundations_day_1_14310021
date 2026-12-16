output "url" {
  description = "App URL via the load balancer"
  value       = "http://${aws_lb.app.dns_name}:8080"
}

output "ami_id" {
  description = "AMI the ASG is running"
  value       = local.ami_id
}
