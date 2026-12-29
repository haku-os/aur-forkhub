#!/usr/bin/env bash
#
# test-sync-contract.sh: pruebas del contrato de exit codes, una sola pasada
# (--check), salida estructurada y no-escritura del log en --check/--dry-run.
# Usa stubs de `gh` y `git` y un entorno temporal aislado (sin red ni /var/log).

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FORKHUB="$REPO/bin/forkhub"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT

export FORKHUB_CONF_DIR="$W/conf"
export FORKHUB_TMPDIR="$W/tmp"
export FORKHUB_LOG_FILE="$W/forkhub.log"
export GIT_CONFIG_SYSTEM="$W/gitconfig.system"
export GIT_CONFIG_GLOBAL="$W/gitconfig.global"
: > "$GIT_CONFIG_SYSTEM"
: > "$GIT_CONFIG_GLOBAL"
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS || true

mkdir -p "$FORKHUB_CONF_DIR" "$FORKHUB_TMPDIR" "$W/bin" "$W/state"
export PATH="$W/bin:$PATH"

PASS=0
FAIL=0
ok()   { printf '  [OK]   %s\n' "$*"; PASS=$((PASS + 1)); }
fail() { printf '  [FAIL] %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }

assert_eq() {
    local actual="$1" expected="$2" msg="$3"
    if [[ "$actual" == "$expected" ]]; then
        ok "$msg"
    else
        fail "$msg (obtenido: '$actual', esperado: '$expected')"
    fi
}

assert_contains() {
    local haystack="$1" needle="$2" msg="$3"
    if grep -qF -- "$needle" <<< "$haystack"; then
        ok "$msg"
    else
        fail "$msg (no se encontró '$needle' en: $haystack)"
    fi
}

# Stub de gh: lee modo desde $W/state/gh_mode ("ok", "fail", "behind", "behind_once")
# y registra cada llamada a `gh api` en $W/state/gh_calls.log.
cat > "$W/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="${STUB_STATE_DIR:?}"
if [[ "${1:-}" == "api" ]]; then
    printf '%s\n' "$*" >> "$STATE_DIR/gh_calls.log"
    mode="$(cat "$STATE_DIR/gh_mode" 2>/dev/null || echo ok)"
    case "$mode" in
        fail)
            echo "gh: API error" >&2
            exit 1
            ;;
        behind)
            echo '{"behind_by": 2, "ahead_by": 1}'
            exit 0
            ;;
        behind_once)
            if [[ ! -f "$STATE_DIR/synced_once" ]]; then
                echo '{"behind_by": 2, "ahead_by": 1}'
            else
                echo '{"behind_by": 0, "ahead_by": 1}'
            fi
            exit 0
            ;;
        *)
            echo '{"behind_by": 0, "ahead_by": 0}'
            exit 0
            ;;
    esac
fi
exit 0
EOF
chmod +x "$W/bin/gh"

# Stub de git: registra clone/push y simula rebase ok o conflicto según STUB_STATE_DIR/git_rebase_mode
cat > "$W/bin/git" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="${STUB_STATE_DIR:?}"
printf '%s\n' "$*" >> "$STATE_DIR/git_calls.log"

case "$*" in
    *" clone "*)
        printf '%s\n' "$*" >> "$STATE_DIR/git_clone.log"
        # Crear directorio destino del clone (argumento antes de --quiet o tras URL)
        prev=""
        for arg in "$@"; do
            if [[ "$prev" == https://github.com/* ]]; then
                mkdir -p "$arg"
                break
            fi
            prev="$arg"
        done
        exit 0
        ;;
    *" push "*)
        printf '%s\n' "$*" >> "$STATE_DIR/git_push.log"
        exit 0
        ;;
    *" show-ref "*)
        exit 0
        ;;
    *" rebase --abort"*)
        exit 0
        ;;
    *" rebase "*)
        rebase_mode="$(cat "$STATE_DIR/git_rebase_mode" 2>/dev/null || echo ok)"
        if [[ "$rebase_mode" == "conflict" ]]; then
            exit 1
        fi
        touch "$STATE_DIR/synced_once"
        exit 0
        ;;
    *)
        exit 0
        ;;
esac
EOF
chmod +x "$W/bin/git"

export STUB_STATE_DIR="$W/state"

write_conf() {
    local name="$1" strategy="${2:-adr0024}"
    cat > "$FORKHUB_CONF_DIR/${name}.conf" <<EOF
name="${name}"
description="fork de prueba ${name}"
repo_dir=""
remote="origin"
branch="personal"
group="test"
auto_update=true
fork_repo="robert-flo/${name}"
upstream_repo="upstream/${name}"
upstream_branch="main"
sync_strategy="${strategy}"
EOF
}

reset_logs() {
    rm -f "$FORKHUB_LOG_FILE" \
          "$W/state/gh_calls.log" \
          "$W/state/git_calls.log" \
          "$W/state/git_clone.log" \
          "$W/state/git_push.log" \
          "$W/state/synced_once"
}

write_conf "alpha" "adr0024"
write_conf "beta" "adr0024"

echo "[1] gh api falla -> upstream, status --upstream y sync-upstream --all salen != 0"
reset_logs
echo "fail" > "$W/state/gh_mode"
rc=0
"$FORKHUB" upstream >/dev/null 2>&1 || rc=$?
if (( rc != 0 )); then ok "upstream sale con exit $rc cuando falla gh api"; else fail "upstream devolvió 0 cuando falló gh api"; fi

rc=0
"$FORKHUB" status --upstream >/dev/null 2>&1 || rc=$?
if (( rc != 0 )); then ok "status --upstream propaga exit $rc"; else fail "status --upstream devolvió 0 cuando falló gh api"; fi

rc=0
OUT="$("$FORKHUB" sync-upstream --all 2>&1)" || rc=$?
if (( rc != 0 )); then ok "sync-upstream --all sale con exit $rc cuando falla gh api"; else fail "sync-upstream --all devolvió 0 cuando falló gh api"; fi
assert_contains "$OUT" "synced=0 failed=2 behind=0" "sync-upstream --all reporta failed=2"

echo "[2] --check hace una sola pasada, no clona, no hace push y no escribe log"
reset_logs
echo "behind" > "$W/state/gh_mode"
rc=0
OUT="$("$FORKHUB" sync-upstream --all --check 2>&1)" || rc=$?
assert_eq "$rc" "0" "--check sale 0 aunque haya forks detrás"
assert_contains "$OUT" "synced=0 failed=0 behind=2" "--check reporta behind=2"
gh_calls="$(wc -l < "$W/state/gh_calls.log")"
assert_eq "$gh_calls" "2" "--check hace exactamente 2 llamadas a gh api (1 por .conf)"
if [[ ! -e "$W/state/git_clone.log" ]]; then ok "--check no clona"; else fail "--check clonó"; fi
if [[ ! -e "$W/state/git_push.log" ]]; then ok "--check no hace push"; else fail "--check hizo push"; fi
if [[ ! -e "$FORKHUB_LOG_FILE" ]]; then ok "--check no escribe el log"; else fail "--check escribió el log"; fi

echo "[3] --dry-run no clona, no hace push y no escribe log"
reset_logs
echo "behind" > "$W/state/gh_mode"
rc=0
OUT="$("$FORKHUB" sync-upstream --all --dry-run 2>&1)" || rc=$?
assert_eq "$rc" "0" "--dry-run sale 0"
assert_contains "$OUT" "synced=0 failed=0 behind=2" "--dry-run reporta behind=2"
if [[ ! -e "$FORKHUB_LOG_FILE" ]]; then ok "--dry-run no escribe el log"; else fail "--dry-run escribió el log"; fi

echo "[4] Un fork con conflicto -> failed=1 y exit != 0"
rm -f "$FORKHUB_CONF_DIR/beta.conf"
reset_logs
echo "behind" > "$W/state/gh_mode"
echo "conflict" > "$W/state/git_rebase_mode"
rc=0
OUT="$("$FORKHUB" sync-upstream --all 2>&1)" || rc=$?
if (( rc != 0 )); then ok "sync-upstream sale con exit $rc ante conflicto"; else fail "sync-upstream devolvió 0 ante conflicto"; fi
assert_contains "$OUT" "synced=0 failed=1 behind=1" "sync-upstream reporta failed=1 behind=1"

echo "[5] Dos corridas seguidas: segunda corrida informa synced=0 failed=0 behind=0 sin mutaciones"
reset_logs
echo "behind_once" > "$W/state/gh_mode"
echo "ok" > "$W/state/git_rebase_mode"
rc=0
OUT1="$("$FORKHUB" sync-upstream --all 2>&1)" || rc=$?
assert_eq "$rc" "0" "primera corrida sale 0"
assert_contains "$OUT1" "synced=1 failed=0 behind=1" "primera corrida sincroniza 1 fork"

rm -f "$W/state/git_clone.log" "$W/state/git_push.log"
log_bytes_before="$(wc -c < "$FORKHUB_LOG_FILE")"
rc=0
OUT2="$("$FORKHUB" sync-upstream --all 2>&1)" || rc=$?
assert_eq "$rc" "0" "segunda corrida sale 0"
assert_contains "$OUT2" "synced=0 failed=0 behind=0" "segunda corrida reporta synced=0 failed=0 behind=0"
if [[ ! -e "$W/state/git_clone.log" ]]; then ok "segunda corrida no clona"; else fail "segunda corrida clonó"; fi
if [[ ! -e "$W/state/git_push.log" ]]; then ok "segunda corrida no hace push"; else fail "segunda corrida hizo push"; fi

# Segunda corrida con --check tampoco escribe el log
log_bytes_before_check="$(wc -c < "$FORKHUB_LOG_FILE")"
rc=0
OUT3="$("$FORKHUB" sync-upstream --all --check 2>&1)" || rc=$?
assert_eq "$rc" "0" "segunda corrida --check sale 0"
assert_contains "$OUT3" "synced=0 failed=0 behind=0" "segunda corrida --check reporta synced=0 failed=0 behind=0"
log_bytes_after_check="$(wc -c < "$FORKHUB_LOG_FILE")"
assert_eq "$log_bytes_after_check" "$log_bytes_before_check" "segunda corrida --check no escribe el log"
# Confirmamos que en la corrida normal sin cambios tampoco se perdió consistencia
if [[ "$log_bytes_before" -gt 0 ]]; then ok "corrida real con cambio escribió log"; else fail "corrida real no escribió log"; fi

printf 'Resumen test-sync-contract: %d OK, %d FAIL\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
