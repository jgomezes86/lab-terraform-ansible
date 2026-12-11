terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
    local = {
      source = "hashicorp/local"
    }
  }
}

provider "docker" {}

variable "webs" {
  type    = set(string)
  default = ["p6-web1", "p6-web2"]
}

resource "docker_network" "lab" {
  name = "p6-red"
}

resource "docker_image" "ubuntu" {
  name         = "ubuntu:24.04"
  keep_locally = true
}

resource "docker_container" "web" {
  for_each = var.webs
  name     = each.key
  image    = docker_image.ubuntu.image_id
  command  = ["sleep", "infinity"]

  networks_advanced {
    name = docker_network.lab.name
  }

  lifecycle {
    ignore_changes = [log_opts]
  }
}

resource "docker_container" "lb" {
  name    = "p6-lb"
  image   = docker_image.ubuntu.image_id
  command = ["sleep", "infinity"]

  ports {
    internal = 80
    external = 8000
  }

  networks_advanced {
    name = docker_network.lab.name
  }

  lifecycle {
    ignore_changes = [log_opts]
  }
}

resource "local_file" "inventario" {
  filename = "${path.module}/../ansible/inventory.ini"
  content  = <<-INV
    [web]
    %{for w in var.webs~}
    ${w}
    %{endfor~}

    [lb]
    ${docker_container.lb.name}

    [all:vars]
    ansible_connection=community.docker.docker
  INV
}

output "url" {
  value = "http://localhost:8000"
}
