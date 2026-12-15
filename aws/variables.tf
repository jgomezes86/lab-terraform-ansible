variable "region" {
  type    = string
  default = "eu-west-1"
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

variable "blue_weight" {
  description = "Peso del trafico hacia el target group blue (0-100)"
  type        = number
  default     = 100
}

variable "green_weight" {
  description = "Peso del trafico hacia el target group green (0-100)"
  type        = number
  default     = 0
}
