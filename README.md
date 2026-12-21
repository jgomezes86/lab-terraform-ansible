# Laboratorio Terraform + Ansible

[![CI](https://github.com/jgomezes86/lab-terraform-ansible/actions/workflows/ci.yml/badge.svg)](https://github.com/jgomezes86/lab-terraform-ansible/actions/workflows/ci.yml)

Despliegue automatizado de una web con **servidores nginx y un balanceador de carga**.
**Terraform** crea la infraestructura y genera el inventario; **Ansible** configura los servidores.

El laboratorio tiene tres partes:

| Parte | Carpeta | Infraestructura | Coste |
|---|---|---|---|
| Local | `terraform/` + `ansible/` | Contenedores Docker (OrbStack) | Gratis |
| AWS | `aws/` + `aws-bootstrap/` | EC2, Application Load Balancer y estado en S3, en `eu-west-1` | Céntimos por hora |
| Módulo y entornos | `modules/` + `envs/` | Módulo reutilizable con ALB y Auto Scaling Group, entornos dev y prod | Céntimos por hora |

La versión AWS incluye además:

- **Estado remoto en S3** con versionado, cifrado y bloqueo nativo.
- **CI con GitHub Actions**: `fmt`, `validate`, `plan` y `ansible-lint` en cada cambio, con acceso a AWS por **OIDC**, sin claves guardadas.
- **Blue/green** de dos formas: con el nginx balanceador y con un **ALB** nativo con target groups por pesos.
- **Módulo reutilizable** con entornos dev y prod, y **despliegues sin corte** con Auto Scaling Group e *instance refresh*, comprobados midiendo cada petición.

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
    U[Usuario<br>Internet] -->|HTTP 80| ALB[lab-alb<br>Application Load Balancer]
    U -->|HTTP 80| LB[lab-lb<br>nginx balanceador]
    subgraph Blue[Entorno blue - v2]
        W1[web1]
        W2[web2]
        W3[web3]
    end
    subgraph Green[Entorno green - v3]
        G1[green1]
        G2[green2]
    end
    ALB -->|peso blue_weight| Blue
    ALB -.->|peso green_weight| Green
    LB -->|IP privada| Blue
    LB -.->|active_color=green| Green
```

- Instancias **t4g.micro** (ARM) con **Amazon Linux 2023**, en la VPC por defecto de Irlanda.
- Dos balanceadores, para comparar: el **nginx** configurado con Ansible y un **ALB** nativo de AWS.
- **Grupo `lab-lb`** (nginx y ALB): HTTP abierto al público y SSH solo desde mi IP.
- **Grupo `lab-web`**: HTTP **solo desde el grupo `lab-lb`** y SSH solo desde mi IP. Los servidores web no son accesibles directamente desde Internet.
- Terraform se ejecuta con un **usuario IAM dedicado** (`terraform-lab`), con permisos limitados a EC2 y a los buckets de estado, nunca con la cuenta root. El perfil del AWS CLI se elige con `AWS_PROFILE`, no en el código, para que el mismo código funcione en local y en CI.

### Ficheros

| Fichero | Contenido |
|---|---|
| `../aws-bootstrap/main.tf` | Crea el bucket S3 del estado (se aplica una sola vez, con estado local) |
| `backend.tf` | Estado remoto en S3 con bloqueo (`use_lockfile`) |
| `versions.tf` | Providers `aws` y `local`, región y etiquetas comunes |
| `variables.tf` | Región, tipo de instancia, mi IP, servidores blue (`web_servers`) y green (`green_servers`), pesos del ALB |
| `ami.tf` | Búsqueda de la AMI más reciente de Amazon Linux 2023 ARM |
| `main.tf` | Clave SSH, grupos de seguridad e instancias |
| `alb.tf` | ALB, target groups blue y green con health checks, y listener con pesos |
| `inventory.tf` + `inventory.tftpl` | Genera `inventory.ini` para Ansible a partir de las instancias creadas |
| `site.yml` + `lb.conf.j2` | Playbook de Ansible y plantilla del balanceador |
| `terraform.tfvars.example` | Ejemplo de variables locales (el `terraform.tfvars` real no se versiona) |

### Uso

```bash
export AWS_PROFILE=terraform

# Una sola vez: crear el bucket del estado
cd aws-bootstrap
terraform init && terraform apply

# Laboratorio
cd ../aws
cp terraform.tfvars.example terraform.tfvars   # poner aquí la IP pública propia
ssh-keygen -t ed25519 -f ~/.ssh/lab-aws -N "" -C "lab-aws"

terraform init
terraform apply
ansible-playbook site.yml

curl -s http://$(terraform output -raw lb_public_ip)   # nginx
curl -s http://$(terraform output -raw alb_dns)        # ALB
```

El nombre del bucket incluye el ID de la cuenta de AWS; para usar el laboratorio en otra cuenta hay que cambiarlo en `aws-bootstrap/main.tf` y en `backend.tf`.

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

### Blue/green y canary con ALB

El listener del ALB reparte el tráfico entre los target groups blue y green según dos pesos. Cambiar de versión es cambiar dos números:

```bash
terraform apply -var blue_weight=90 -var green_weight=10    # canary: 10 % a green
terraform apply -var blue_weight=0  -var green_weight=100   # cambio completo a green
terraform apply -var blue_weight=100 -var green_weight=0    # rollback
```

Diferencias frente al nginx balanceador:

| | nginx (Ansible) | ALB (Terraform) |
|---|---|---|
| Detección de fallos | Pasiva: al fallar una petición real | **Activa**: health check cada 10 s, aunque no haya tráfico |
| Retirada de un servidor | Reintenta con otro y lo aparta unos segundos | Lo marca `unhealthy` y deja de enviarle tráfico |
| Cambio de versión | Plantilla + recarga de nginx | Pesos del listener; permite canary |
| Conexiones en curso | Recarga *graceful* de nginx | *Deregistration delay* (30 s) |

Verificado: canary con un reparto aproximado de 90/10, cambio y rollback sin errores, y una instancia con nginx parado marcada `unhealthy` (`Target.FailedHealthChecks`) y retirada del tráfico.

### Limpieza

```bash
cd aws && terraform destroy
```

El bucket del estado no se destruye: tiene `prevent_destroy` para evitar perderlo por error.

---

## Estado remoto en S3

El estado de Terraform se guarda en el bucket `tfstate-<cuenta>-lab`, no en el portátil:

- **Versionado**: cada cambio del estado queda guardado y se puede recuperar una versión anterior.
- **Cifrado** (SSE-S3) y **acceso público bloqueado**, porque el estado puede contener datos sensibles.
- **Bloqueo nativo** con `use_lockfile = true` (Terraform 1.10+), sin tabla de DynamoDB. Terraform crea `terraform.tfstate.tflock` con una escritura condicional de S3; si ya existe, la escritura falla (`412 PreconditionFailed`) y la segunda ejecución se detiene con `Error acquiring the state lock`.
- **`prevent_destroy`** en el bucket.

El bucket se crea con una configuración aparte (`aws-bootstrap/`) que usa estado local: resuelve el problema de que el bucket del estado no puede guardar su propio estado.

Verificado: con un `terraform destroy` esperando confirmación en una terminal, un `terraform plan` en otra falla con `Error acquiring the state lock`, mostrando quién tiene el bloqueo y desde cuándo.

---

## CI con GitHub Actions

El workflow `.github/workflows/ci.yml` se ejecuta en cada `push` a `main` y en cada *pull request*:

| Job | Pasos |
|---|---|
| Terraform | `terraform fmt -check`, credenciales AWS por OIDC, `init`, `validate`, `plan` |
| Ansible lint | `ansible-lint aws/site.yml` |

**Acceso a AWS sin claves (OIDC):**

- GitHub pide en cada ejecución credenciales temporales (1 hora) para el rol `github-actions-lab-plan`.
- La política de confianza del rol solo acepta tokens de este repositorio, identificado por sus **IDs inmutables** de propietario y repositorio.
- El rol es de **solo lectura**: puede leer EC2 y el estado, y solo puede escribir el fichero de bloqueo. Puede hacer `plan`, nunca `apply`.

Datos que no están en el código: la clave SSH pública (variable `SSH_PUBLIC_KEY`), el ARN del rol (variable `AWS_ROLE_ARN`) y la IP propia (secreto `MY_IP`, que GitHub oculta en los logs).

---

## Módulo reutilizable y entornos dev/prod

La infraestructura se escribe una sola vez en el módulo `modules/web-stack` y se reutiliza en dos entornos con parámetros distintos:

```
modules/web-stack/   módulo: ALB, grupos de seguridad, launch template y Auto Scaling Group
envs/dev/            1 servidor, estado en envs/dev/terraform.tfstate
envs/prod/           2 servidores, estado en envs/prod/terraform.tfstate
```

```mermaid
flowchart LR
    M[modules/web-stack] --> D[envs/dev<br>instance_count = 1]
    M --> P[envs/prod<br>instance_count = 2]
    D --> SD[(S3<br>envs/dev/terraform.tfstate)]
    P --> SP[(S3<br>envs/prod/terraform.tfstate)]
```

### El módulo

| Entrada | Descripción |
|---|---|
| `name` | Nombre del entorno; prefijo de todos los recursos |
| `instance_count` | Número de servidores web |
| `instance_type` | Tipo de instancia (por defecto `t4g.micro`) |
| `app_version` | Versión que muestra la página (por defecto `v1`) |

Salidas: `alb_dns` y `asg_name`.

Diseño:

- **Launch template** con `user_data`: cada instancia instala nginx al arrancar. No hace falta Ansible ni SSH.
- **Sin SSH**: los servidores solo aceptan HTTP desde el ALB.
- **IMDSv2 obligatorio** (`http_tokens = "required"`), como recomiendan los benchmarks CIS.
- **Auto Scaling Group** repartido entre zonas de disponibilidad, que registra sus instancias en el target group y sustituye las que fallan los health checks del ALB (`health_check_type = "ELB"`).
- **Instance refresh** al cambiar el launch template: `min_healthy_percentage = 100` y `max_healthy_percentage = 200`. AWS lanza la instancia nueva, espera a que esté sana y solo entonces retira la vieja.

### Uso

```bash
export AWS_PROFILE=terraform

cd envs/dev
terraform init
terraform apply
curl -s http://$(terraform output -raw alb_dns)

# Seguimiento de un despliegue
aws autoscaling describe-instance-refreshes --auto-scaling-group-name dev-asg \
  --query 'InstanceRefreshes[0].[Status,PercentageComplete,StatusReason]' --output table
```

Cada entorno tiene su propio estado: un `terraform destroy` en `envs/dev` no puede afectar a prod.

### Despliegues sin corte: medición

Se desplegó una versión nueva en dev con un bucle que hacía una petición cada 2 segundos al ALB, registrando el código HTTP:

| Método | Corte de servicio | Por qué |
|---|---|---|
| Sustitución por defecto de Terraform | ≥ 36 s (`503` y `502`) | Destruye la instancia vieja antes de crear la nueva |
| `create_before_destroy` | ~32 s (`502`) | Crea antes de destruir, pero retira la vieja sin esperar a que la nueva esté sana |
| **ASG con instance refresh** | **0 s** | Las dos versiones conviven hasta que la nueva pasa los health checks |

Con el ASG, durante el cambio de v3 a v4 todas las respuestas fueron `200`: primero solo v3, después una mezcla de v3 y v4, y al final solo v4.

### Limpieza

```bash
cd envs/dev && terraform destroy
cd ../prod && terraform destroy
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

### CI y OIDC

- **`Not authorized to perform sts:AssumeRoleWithWebIdentity`**: el proveedor OIDC y el rol estaban bien configurados, pero la condición esperaba `repo:jgomezes86/lab-terraform-ansible:*`. Un paso de diagnóstico que mostraba los *claims* del token (sin el token) reveló que GitHub enviaba el `sub` con IDs inmutables: `repo:jgomezes86@<id>/lab-terraform-ansible@<id>:ref:refs/heads/main`. Solucionado ajustando la condición a ese formato, que además es más seguro: un repositorio nuevo con el mismo nombre no puede asumir el rol.
- **El perfil del AWS CLI fijado en el código** rompía la ejecución en CI, donde no existe. Solucionado quitando `profile` de `backend.tf` y del provider, y usando `AWS_PROFILE` en local.

### Módulo y entornos

- **Un cambio en el módulo afecta a todos los entornos**: al añadir `app_version` al texto de la página, el `user_data` cambió también para prod aunque su configuración no se tocara, de modo que el siguiente `apply` en prod sustituiría sus servidores. Lección: probar en dev no basta si prod usa el mismo módulo sin versionar. La solución es fijar la versión del módulo en cada entorno con etiquetas de Git.
- **`create_before_destroy` no evita el corte**: Terraform da un recurso por creado en cuanto AWS lo confirma, no cuando pasa los health checks. La instancia nueva quedaba registrada como `initial` mientras se retiraba la vieja; sin destinos sanos, el ALB enviaba el tráfico a la nueva, que aún instalaba nginx, y respondía `502`. Solucionado con un Auto Scaling Group e instance refresh, que sí espera a los health checks.
- **Las `default_tags` del provider no llegan a las instancias que lanza un ASG.** Se añaden en el launch template con `tag_specifications`.
