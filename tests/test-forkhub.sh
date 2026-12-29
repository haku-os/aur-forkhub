#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FORKHUB="${REPO_ROOT}/bin/forkhub"
PASS=0
FAIL=0

ok()   { printf '[OK]   %s\n' "$1"; PASS=$((PASS + 1)); }
fail() { printf '[FAIL] %s\n' "$1" >&2; FAIL=$((FAIL + 1)); }

# 1. Sintaxis
if bash -n "$FORKHUB"; then
  ok "bin/forkhub pasa bash -n"
else
  fail "bin/forkhub falla bash -n"
fi

# 2. --help responde sin error
if "$FORKHUB" --help >/dev/null 2>&1; then
  ok "forkhub --help responde 0"
else
  fail "forkhub --help falló"
fi

# 3. systemd unit apunta a /usr/bin/forkhub
if grep -qx 'ExecStart=/usr/bin/forkhub update --all' "${REPO_ROOT}/systemd/forkhub.service"; then
  ok "forkhub.service apunta a /usr/bin/forkhub"
else
  fail "forkhub.service no apunta a /usr/bin/forkhub"
fi

# 4. make DESTDIR install coloca binario, units y confs
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
make -C "$REPO_ROOT" DESTDIR="$STAGE" PREFIX=/usr install >/dev/null

if [[ -x "${STAGE}/usr/bin/forkhub" \
   && -f "${STAGE}/usr/lib/systemd/system/forkhub.service" \
   && -f "${STAGE}/usr/lib/systemd/system/forkhub.timer" \
   && -d "${STAGE}/etc/forkhub/repos.d" ]]; then
  conf_count="$(find "${STAGE}/etc/forkhub/repos.d" -name '*.conf' | wc -l)"
  if (( conf_count >= 1 )); then
    ok "make install instala binario, systemd units y ${conf_count} archivos repos.d/*.conf"
  else
    fail "make install no instaló repos.d/*.conf"
  fi
else
  fail "make install omitió artefactos esperados"
fi

# 5. Permisos de /etc/forkhub/repos.d (0775) y *.conf (0664), más grupo wheel bajo root/fakeroot
dir_mode="$(stat -c '%a' "${STAGE}/etc/forkhub/repos.d")"
if [[ "$dir_mode" == "775" ]]; then
  ok "make install crea /etc/forkhub/repos.d con modo 0775"
else
  fail "make install creó /etc/forkhub/repos.d con modo ${dir_mode} (esperado 775)"
fi

bad_conf_modes=0
for conf in "${STAGE}/etc/forkhub/repos.d/"*.conf; do
  conf_mode="$(stat -c '%a' "$conf")"
  if [[ "$conf_mode" != "664" ]]; then
    fail "${conf##*/} quedó con modo ${conf_mode} (esperado 664)"
    bad_conf_modes=$((bad_conf_modes + 1))
  fi
done
if (( bad_conf_modes == 0 )); then
  ok "make install deja repos.d/*.conf con modo 0664"
fi

if getent group wheel >/dev/null 2>&1 && { [[ "$(id -u)" -eq 0 ]] || command -v fakeroot >/dev/null 2>&1; }; then
  WHEEL_STAGE="$(mktemp -d)"
  trap 'rm -rf "$STAGE" "$WHEEL_STAGE"' EXIT
  if [[ "$(id -u)" -eq 0 ]]; then
    make -C "$REPO_ROOT" DESTDIR="$WHEEL_STAGE" PREFIX=/usr install >/dev/null
    dir_group="$(stat -c '%G' "${WHEEL_STAGE}/etc/forkhub/repos.d")"
    sample_conf="$(find "${WHEEL_STAGE}/etc/forkhub/repos.d" -name '*.conf' | head -n1)"
    conf_group="$(stat -c '%G' "$sample_conf")"
  else
    read -r dir_group conf_group < <(fakeroot -- bash -s -- "$REPO_ROOT" "$WHEEL_STAGE" <<'EOF'
      set -euo pipefail
      make -C "$1" DESTDIR="$2" PREFIX=/usr install >/dev/null
      d="$(stat -c "%G" "$2/etc/forkhub/repos.d")"
      f="$(find "$2/etc/forkhub/repos.d" -name "*.conf" | head -n1)"
      printf "%s %s\n" "$d" "$(stat -c "%G" "$f")"
EOF
    )
  fi
  if [[ "$dir_group" == "wheel" && "$conf_group" == "wheel" ]]; then
    ok "make install asigna grupo wheel a /etc/forkhub/repos.d y repos.d/*.conf"
  else
    fail "make install asignó grupos dir=${dir_group}, conf=${conf_group} (esperado wheel)"
  fi
fi

printf 'Resumen test-forkhub: %d OK, %d FAIL\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
