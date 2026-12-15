data "aws_vpc" "default" {
  default = true
}


resource "aws_key_pair" "lab" {
  key_name   = "lab-aws"
  public_key = file("~/.ssh/lab-aws.pub")
}

resource "aws_security_group" "lb" {
  name        = "lab-lb"
  description = "Balanceador: HTTP publico, SSH solo desde mi IP"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "SSH desde mi IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "web" {
  name        = "lab-web"
  description = "Web: HTTP solo desde el balanceador, SSH solo desde mi IP"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description     = "HTTP desde el balanceador"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.lb.id]
  }

  ingress {
    description = "SSH desde mi IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "web" {
  for_each               = var.web_servers
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.lab.key_name
  vpc_security_group_ids = [aws_security_group.web.id]

  tags = { Name = "lab-${each.key}", Rol = "web" }
}

resource "aws_instance" "lb" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.lab.key_name
  vpc_security_group_ids = [aws_security_group.lb.id]

  tags = { Name = "lab-lb", Rol = "lb" }
}

resource "aws_instance" "green" {
  for_each               = var.green_servers
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.lab.key_name
  vpc_security_group_ids = [aws_security_group.web.id]

  tags = { Name = "lab-${each.key}", Rol = "web", Color = "green" }
}
