# aur-forkhub

CLI declarativo y timer systemd para auditar, sincronizar y actualizar la flota de repositorios y forks.

## Contenido

- `bin/forkhub` → `/usr/bin/forkhub`
- `systemd/forkhub.{service,timer}` → `/usr/lib/systemd/system/`
- `repos.d/*.conf` → `/etc/forkhub/repos.d/` (preservados en upgrades vía `backup` en Arch)

## Uso

```bash
forkhub --help
forkhub upstream
forkhub sync-upstream --all --check
forkhub sync-upstream --all
```

## Contrato de una sola pasada (`sync-upstream`)

Para evitar barrer la API de GitHub dos veces (`upstream` + `sync-upstream`), usá una sola pasada con `sync-upstream`:

### Flags
- `--check`: solo lectura. Hace una pasada por `gh api` (una llamada por `.conf` con fork y upstream), reporta qué forks están detrás y no clona, no hace push ni escribe `/var/log/forkhub.log`.
- `-n`, `--dry-run`: simulación. Consulta remotos sin alterar ramas ni árboles y no escribe `/var/log/forkhub.log`.

### Salida estructurada
Al final de `sync-upstream` (con y sin `--check` / `--dry-run`) se imprime una línea parseable en stdout, sin códigos ANSI ni timestamp:

```text
synced=N failed=M behind=K
```

- `synced`: forks sincronizados con éxito en esta corrida.
- `failed`: forks con error de API, clon, conflicto o fallo de integración.
- `behind`: forks no congelados que estaban detrás de upstream al momento de consultar.

### Exit codes
- `0`: sin fallos (`failed=0`). En `--check`, que existan forks detrás (`behind>0`) no es un fallo.
- Distinto de `0`: en `upstream` si falla cualquier llamada a `gh api`; en `sync-upstream` si `failed>0` (o falta `gh`/directorio temporal).

### Variables de entorno para pruebas / sandbox
- `FORKHUB_CONF_DIR`: sobrescribe el directorio de configuración (`repos.d`).
- `FORKHUB_LOG_FILE`: sobrescribe la ruta del log (por defecto `/var/log/forkhub.log`).
- `FORKHUB_TMPDIR`: sobrescribe el directorio temporal para clones de sincronización.

## Pruebas

```bash
make check
make test
```
