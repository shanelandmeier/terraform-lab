output "alb_dns_name" {
    description = "the domain name of the load balancer"
    value = aws_lb.example.dns_name
}