output "alb_dns" {
  description = "DNS publico del ALB del entorno"
  value       = aws_lb.this.dns_name
}

output "asg_name" {
  description = "Nombre del Auto Scaling Group del entorno"
  value       = aws_autoscaling_group.web.name
}
