# Laboratorio Terraform + Ansible

Despliegue automatizado de una web con **servidores nginx y un balanceador de carga**.
**Terraform** crea la infraestructura y genera el inventario; **Ansible** configura los servidores.

El laboratorio tiene dos versiones:

| Versión | Carpeta | Infraestructura | Coste |
|---|---|---|---|
| Local | `terraform/` + `ansible/` | Contenedores Docker (OrbStack) | Gratis |
| AWS | `aws/` | Instancias EC2 reales en `eu-west-1` | Céntimos por hora |

---

## Versión local (Docker)

### Arquitectura

```mermaid
flowchart LR
    U[Usuario<br>localhost:8000] --> LB[p6-lb<br>nginx balanceador]
    LB --> W1[p6-web1<br>nginx]
    LB --> W2[p6-web2<br>nginx]
```

### Cómo funciona

1. **Terraform** (`terraform/`)
   - Crea una red privada y los contenedores con el provider de Docker.
   - Los servidores web se definen en una variable y se crean con `for_each`.
   - Genera automáticamente `ansible/inventory.ini` con `local_file`: si se añade un servidor, el inventario se actualiza solo.
2. **Ansible** (`ansible/`)
   - Instala y arranca nginx en todos los servidores.
   - Genera la configuración del balanceador con una plantilla **Jinja2** que recorre el grupo `web` del inventario.
   - Recarga nginx mediante un **handler**, solo cuando la configuración cambia.

### Requisitos

- Docker (OrbStack o Docker Desktop)
- Terraform >= 1.5
- Ansible con la colección `community.docker`

### Uso

```bash
cd terraform
terraform init
terraform apply

cd ../ansible
ansible-playbook site.yml

for i in 1 2 3 4; do curl -s localhost:8000; done
```

Las respuestas se alternan entre `p6-web1` y `p6-web2`.

### Escalar

Añadir un servidor en `terraform/main.tf`:

```hcl
default = ["p6-web1", "p6-web2", "p6-web3"]
```

y volver a ejecutar `terraform apply` y `ansible-playbook site.yml`. El balanceador se reconfigura solo.

### Limpieza

```bash
cd terraform && terraform destroy
```

---

## Versión AWS (EC2)

### Arquitectura

```mermaid
flowchart LR
    U[Usuario<br>Internet] -->|HTTP 80| LB[lab-lb<br>nginx balanceador]
    subgraph Blue[Entorno blue - v2]
        W1[web1]
        W2[web2]
        W3[web3]
    end
    subgraph Green[Entorno green - v3]
        G1[green1]
        G2[green2]
    end
    LB -->|IP privada| Blue
    LB -.->|active_color=green| Green
```

- Instancias **t4g.micro** (ARM) con **Amazon Linux 2023**, en la VPC por defecto de Irlanda.
- **Grupo `lab-lb`**: HTTP abierto al público y SSH solo desde mi IP.
- **Grupo `lab-web`**: HTTP **solo desde el grupo del balanceador** y SSH solo desde mi IP. Los servidores web no son accesibles directamente desde Internet.
- Terraform se ejecuta con un **usuario IAM dedicado** (`terraform-lab`, perfil `terraform` del AWS CLI) con permisos limitados a EC2, nunca con la cuenta root.

### Ficheros

| Fichero | Contenido |
|---|---|
| `versions.tf` | Providers `aws` y `local`, región, perfil y etiquetas comunes |
| `variables.tf` | Región, tipo de instancia, mi IP, servidores blue (`web_servers`) y green (`green_servers`) |
| `ami.tf` | Búsqueda de la AMI más reciente de Amazon Linux 2023 ARM |
| `main.tf` | Clave SSH, grupos de seguridad e instancias |
| `inventory.tf` + `inventory.tftpl` | Genera `inventory.ini` para Ansible a partir de las instancias creadas |
| `site.yml` + `lb.conf.j2` | Playbook de Ansible y plantilla del balanceador |
| `terraform.tfvars.example` | Ejemplo de variables locales (el `terraform.tfvars` real no se versiona) |

### Uso

```bash
cd aws
cp terraform.tfvars.example terraform.tfvars   # poner aquí la IP pública propia
ssh-keygen -t ed25519 -f ~/.ssh/lab-aws -N "" -C "lab-aws"

terraform init
terraform apply
ansible-playbook site.yml

curl -s http://$(terraform output -raw lb_public_ip)
```

### Ejercicios realizados

| Ejercicio | Cómo | Resultado |
|---|---|---|
| **Escalado** | Añadir `web3` a `web_servers` en `terraform.tfvars` | Terraform crea solo la instancia nueva (gracias a `for_each`), regenera el inventario y Ansible reconfigura el balanceador |
| **Caída de un servidor** | Parar nginx en `web1` | El balanceador lo aparta (`max_fails`, `fail_timeout`) sin errores para el usuario; volver a ejecutar el playbook lo restaura |
| **Drift** | Abrir el puerto 8080 en `lab-lb` fuera de Terraform | `terraform plan` detecta el cambio y `terraform apply` lo revierte |
| **Rolling update** | `serial: 1` y `max_fail_percentage: 0` en el playbook | La versión nueva se publica servidor a servidor, sin cortes |
| **Blue/green** | Entorno green paralelo y `-e active_color=green` | Cambio de todo el tráfico de golpe y rollback instantáneo con `-e active_color=blue` |

Cambio blue/green y rollback:

```bash
ansible lb1 -a "curl -s http://{{ hostvars['green1'].private_ip }}"   # prueba de humo
ansible-playbook site.yml --limit lb -e active_color=green           # cambio
ansible-playbook site.yml --limit lb -e active_color=blue            # rollback
```

El cambio se verificó midiendo cada petición (código HTTP y tiempo de respuesta): todas respondieron `200` en unos 80 ms durante los dos cambios.

### Limpieza

```bash
cd aws && terraform destroy
```

---

## Problemas resueltos

### Versión local

- **Drift en `log_opts`**: el daemon de Docker añadía opciones de logs que no estaban en el código, y Terraform intentaba recrear los contenedores en cada `plan`. Solucionado con `lifecycle { ignore_changes = [log_opts] }`.
- **Reparto desigual en el balanceador**: cada proceso trabajador de nginx mantenía su propio contador round-robin, y casi todas las peticiones iban al primer servidor. Solucionado compartiendo el estado con `zone` en el bloque `upstream`.

### Versión AWS

- **La AMI de Ubuntu no aparecía**: la cuenta no devolvía imágenes de Canonical ni de Debian, pero sí las de Amazon. Se diagnosticó con `aws ec2 describe-images` (comprobando también que *Allowed AMIs* estaba desactivado) y se cambió a **Amazon Linux 2023**, adaptando Ansible a `ec2-user` y `dnf`.
- **Aviso de atributo obsoleto** (`network_interface`): aparecía al pasar el objeto completo de cada instancia a `templatefile`. Solucionado pasando solo los atributos necesarios (`public_ip` y `private_ip`).
- **Prioridad de variables en Ansible**: una variable definida en el play tenía prioridad sobre la del inventario e impedía que blue y green mostraran versiones distintas. Solucionado definiendo `app_version` por grupo en el inventario.
- **Datos locales fuera del repositorio**: `terraform.tfvars` (contiene la IP propia), `inventory.ini` y el estado se excluyen con `.gitignore`, mientras que `.terraform.lock.hcl` **sí** se versiona para fijar las versiones de los providers.
