resource "local_file" "inventory" {
  filename        = "${path.module}/inventory.ini"
  file_permission = "0644"
  content = templatefile("${path.module}/inventory.tftpl", {
    lb_ip = aws_instance.lb.public_ip
    web = {
      for name, inst in aws_instance.web : name => {
        public_ip  = inst.public_ip
        private_ip = inst.private_ip
      }
    }
    green = {
      for name, inst in aws_instance.green : name => {
        public_ip  = inst.public_ip
        private_ip = inst.private_ip
      }
    }
  })
}
