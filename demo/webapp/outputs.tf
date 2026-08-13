output "alb_dns_name" {
  description = "Public DNS name of the Application Load Balancer"
  value       = aws_lb.webapp.dns_name
}

output "webapp_url" {
  description = "HTTP URL of the demo web application"
  value       = "http://${aws_lb.webapp.dns_name}"
}