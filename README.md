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
forkhub sync-upstream --all
```

## Pruebas

```bash
make check
make test
```
