provider "aws" {
    region = "us-east-2"
    }

resource "aws_launch_template" "example" {
    image_id           = "ami-0fb653ca2d3203ac1"
    instance_type      = "c7i-flex.large"
    network_interfaces {
        associate_public_ip_address = true
        security_groups             = [aws_security_group.instance.id]
    }

    user_data = base64encode(<<-EOF
                #!/bin/bash
                sleep 10
                echo "Hello, World!" > index.html
                nohup busybox httpd -f -p ${var.server_port} &
                EOF
    )            

    # Required when using a launch configuration with an Auto Scaling group
    lifecycle {
        create_before_destroy = true
    }
} 

resource "aws_autoscaling_group" "example" {
    launch_template {
        id      = aws_launch_template.example.id
        version = "$Latest"
    }
    vpc_zone_identifier       = data.aws_subnets.default.ids

    target_group_arns         = [aws_lb_target_group.asg.arn]
    health_check_type        = "ELB"

    min_size                  = 2
    max_size                  = 10

    tag {
        key                 = "Name"
        value               = "terraform-example-instance"
        propagate_at_launch = true
    }
}

resource "aws_security_group" "instance" {
    name        = "terraform-example-instance"
    description = "Allow HTTP traffic"

    ingress {
        from_port   = var.server_port
        to_port     = var.server_port
        protocol    = "tcp"
        cidr_blocks = ["0.0.0.0/0"]
    }
}

data "aws_vpc" "default" {
    default = true
}

data "aws_subnets" "default" {
    filter {
        name   = "vpc-id"
        values = [data.aws_vpc.default.id]
    }
}

resource "aws_lb" "example" {
    name               = "terraform-asg-example"
    load_balancer_type = "application"
    security_groups    = [aws_security_group.alb.id]
    subnets            = data.aws_subnets.default.ids
}

resource "aws_lb_listener" "http" {
    load_balancer_arn = aws_lb.example.arn
    port              = 80
    protocol          = "HTTP"

    default_action {
        type     = "fixed-response"

        fixed_response {
                    content_type = "text/plain"
                    message_body = "404: page not found"
                    status_code  = "404"
        }
    }      
}

resource "aws_security_group" "alb" {
    name        = "terraform-example-lb"

    # allow inbound HTTP requests
    ingress {
        from_port   = 80
        to_port     = 80
        protocol    = "tcp"
        cidr_blocks = ["0.0.0.0/0"]
    }

    # allow all outbound responses
    egress {
        from_port   = 0
        to_port     = 0
        protocol    = "-1"
        cidr_blocks = ["0.0.0.0/0"]
    }
}

resource "aws_lb_target_group" "asg" {
    name     = "terraform-asg-example"
    port     = var.server_port
    protocol = "HTTP"
    vpc_id   = data.aws_vpc.default.id

    health_check {
        path                = "/"
        protocol            = "HTTP"
        matcher             = "200"
        interval            = 15
        timeout             = 3
        healthy_threshold   = 2
        unhealthy_threshold = 2
    }   
}

resource "aws_lb_listener_rule" "asg" {
    listener_arn = aws_lb_listener.http.arn
    priority     = 100

    action {
        type             = "forward"
        target_group_arn = aws_lb_target_group.asg.arn
    }

    condition {
        path_pattern {
            values = ["*"]
        }
    }
}