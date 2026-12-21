variable "name" {
  description = "Nombre del entorno (dev, prod...). Se usa como prefijo de todos los recursos"
  type        = string
}

variable "instance_count" {
  description = "Numero de servidores web del entorno"
  type        = number
}

variable "instance_type" {
  description = "Tipo de instancia EC2 (ARM)"
  type        = string
  default     = "t4g.micro"
}

variable "app_version" {
  description = "Version de la aplicacion que se muestra en la pagina"
  type        = string
  default     = "v1"
}
