# Laboratorio Terraform + Ansible

Despliegue automatizado de una web con **dos servidores y un balanceador de carga nginx**.
**Terraform** crea la infraestructura y genera el inventario; **Ansible** configura los servidores.

## Arquitectura

```mermaid
flowchart LR
    U[Usuario<br>localhost:8000] --> LB[p6-lb<br>nginx balanceador]
    LB --> W1[p6-web1<br>nginx]
    LB --> W2[p6-web2<br>nginx]
```

## Cómo funciona

1. **Terraform** (`terraform/`)
   - Crea una red privada y los contenedores con el provider de Docker.
   - Los servidores web se definen en una variable y se crean con `for_each`.
   - Genera automáticamente `ansible/inventory.ini` con `local_file`: si se añade un servidor, el inventario se actualiza solo.
2. **Ansible** (`ansible/`)
   - Instala y arranca nginx en todos los servidores.
   - Genera la configuración del balanceador con una plantilla **Jinja2** que recorre el grupo `web` del inventario.
   - Recarga nginx mediante un **handler**, solo cuando la configuración cambia.

## Requisitos

- Docker (OrbStack o Docker Desktop)
- Terraform >= 1.5
- Ansible con la colección `community.docker`

## Uso

```bash
cd terraform
terraform init
terraform apply

cd ../ansible
ansible-playbook site.yml

for i in 1 2 3 4; do curl -s localhost:8000; done
```

Las respuestas se alternan entre `p6-web1` y `p6-web2`.

## Escalar

Añadir un servidor en `terraform/main.tf`:

```hcl
default = ["p6-web1", "p6-web2", "p6-web3"]
```

y volver a ejecutar `terraform apply` y `ansible-playbook site.yml`. El balanceador se reconfigura solo.

## Problemas resueltos

- **Drift en `log_opts`**: el daemon de Docker añadía opciones de logs que no estaban en el código, y Terraform intentaba recrear los contenedores en cada `plan`. Solucionado con `lifecycle { ignore_changes = [log_opts] }`.
- **Reparto desigual en el balanceador**: cada proceso trabajador de nginx mantenía su propio contador round-robin, y casi todas las peticiones iban al primer servidor. Solucionado compartiendo el estado con `zone` en el bloque `upstream`.

## Limpieza

```bash
cd terraform && terraform destroy
```
