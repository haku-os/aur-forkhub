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

printf 'Resumen test-forkhub: %d OK, %d FAIL\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
