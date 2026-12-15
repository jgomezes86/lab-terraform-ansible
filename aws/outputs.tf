output "lb_public_ip" {
  value = aws_instance.lb.public_ip
}

output "web_public_ips" {
  value = { for k, v in aws_instance.web : k => v.public_ip }
}

output "web_private_ips" {
  value = { for k, v in aws_instance.web : k => v.private_ip }
}

output "alb_dns" {
  value = aws_lb.app.dns_name
}
