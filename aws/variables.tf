variable "region" {
  type    = string
  default = "eu-west-1"
}

variable "profile" {
  type    = string
  default = "terraform"
}

variable "my_ip" {
  description = "Tu IP publica en formato CIDR (x.x.x.x/32) para permitir SSH"
  type        = string
}

variable "instance_type" {
  type    = string
  default = "t4g.micro"
}

variable "web_servers" {
  type    = set(string)
  default = ["web1", "web2"]
}

variable "green_servers" {
  description = "Servidores del entorno green (vacio = sin entorno green)"
  type        = set(string)
  default     = []
}
