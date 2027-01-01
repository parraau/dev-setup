#!/usr/bin/env bash
# revisar-proyecto.sh — corre el estándar de Augu sobre una carpeta de proyecto.
# Lo usan: GitHub Actions (en cada push), Codespaces y cualquier máquina local (en Windows, desde Git Bash).
#
# Uso: bash revisar-proyecto.sh [carpeta]          (por defecto, la carpeta actual)
# Salida: código 1 si hay un problema de SEGURIDAD; diseño y plataforma se informan pero no bloquean.

set -u
DIR="${1:-.}"
AQUI="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR" || { echo "No existe la carpeta $DIR"; exit 2; }
BLOQUEA=0
AVISOS=0
tiene(){ command -v "$1" >/dev/null 2>&1; }
seccion(){ printf '\n\033[36m== %s ==\033[0m\n' "$1"; }
mal(){ printf '\033[31m  [BLOQUEA]\033[0m %s\n' "$1"; BLOQUEA=1; }
aviso(){ printf '\033[33m  [AVISO]\033[0m   %s\n' "$1"; AVISOS=$((AVISOS+1)); }
bien(){ printf '\033[32m  [OK]\033[0m      %s\n' "$1"; }

# Los informes van a una carpeta temporal y en pantalla salen solo regla, archivo y línea: lo que se imprime
# queda guardado en GitHub Actions y la línea encontrada puede tener una clave. Por lo mismo no se muestra
# el texto de error de las herramientas, que a veces cita el archivo.
INF=$(mktemp -d) || exit 2
trap 'rm -rf "$INF"' EXIT
PY=""
for c in python3 python; do "$c" -c pass >/dev/null 2>&1 && { PY=$c; break; }; done
resumir(){
  if [ -n "$PY" ]; then "$PY" -I "$AQUI/resumir-hallazgos.py" "$1" "$2"
  else echo "    (sin Python no se puede mostrar el detalle)"; return 2; fi
}

# Archivos de terceros o generados que no se revisan
EXCLUIR=(--exclude node_modules --exclude dist --exclude build --exclude .next --exclude vendor --exclude .venv --exclude venv)

seccion "1. Seguridad del código (Semgrep: OWASP Top 10 y secretos)"
if tiene semgrep; then
  CONF=(--config p/javascript --config p/typescript --config p/owasp-top-ten --config p/secrets --config "$AQUI/reglas-augu.yml")
  if ls ./*.py >/dev/null 2>&1 || [ -f requirements.txt ] || [ -f pyproject.toml ] || [ -f manage.py ]; then
    CONF+=(--config p/python)
    [ -f manage.py ] && CONF+=(--config p/django)
  fi
  if semgrep scan "${CONF[@]}" "${EXCLUIR[@]}" --metrics=off --error --quiet --json . >"$INF/semgrep.json" 2>/dev/null; then
    bien "Semgrep sin hallazgos"
  else
    resumir semgrep "$INF/semgrep.json"
    mal "Semgrep encontró problemas (detalle arriba)"
  fi
else
  mal "Semgrep no está instalado (correr instalar/setup-dev-augu)"
fi

seccion "2. Claves filtradas en el repo y su historial (gitleaks)"
if tiene gitleaks; then
  if [ -d .git ]; then
    gitleaks detect --source . --no-banner --redact --report-format json --report-path "$INF/gitleaks.json" >/dev/null 2>&1 && bien "Sin claves en el historial" || { resumir gitleaks "$INF/gitleaks.json"; mal "gitleaks encontró posibles claves (detalle arriba)"; }
  else
    gitleaks detect --source . --no-git --no-banner --redact --report-format json --report-path "$INF/gitleaks.json" >/dev/null 2>&1 && bien "Sin claves en los archivos" || { resumir gitleaks "$INF/gitleaks.json"; mal "gitleaks encontró posibles claves (detalle arriba)"; }
  fi
else
  aviso "gitleaks no instalado: solo se revisaron secretos con Semgrep"
fi

seccion "3. Dependencias con vulnerabilidades (todas las subcarpetas)"
REVISO=0
PODA=(-path "*/node_modules" -o -path "*/.git" -o -path "*/.venv" -o -path "*/venv" -o -path "*/dist" -o -path "*/build" -o -path "*/vendor")
while IFS= read -r pj; do
  d=$(dirname "$pj"); REVISO=1
  if [ -f "$d/package-lock.json" ]; then
    (cd "$d" && npm audit --audit-level=high --omit=dev --json >"$INF/npm.json" 2>/dev/null) && bien "npm $d: sin vulnerabilidades altas o críticas" || { resumir npm "$INF/npm.json"; mal "npm $d: vulnerabilidades altas o críticas"; }
  elif [ -f "$d/pnpm-lock.yaml" ] && tiene pnpm; then
    (cd "$d" && pnpm audit --audit-level high --prod --json >"$INF/npm.json" 2>/dev/null) && bien "pnpm $d: OK" || { resumir npm "$INF/npm.json"; mal "pnpm $d: vulnerabilidades altas o críticas"; }
  else
    aviso "$d/package.json sin lockfile: commitear package-lock.json para poder auditar y fijar versiones"
  fi
done < <(find . \( "${PODA[@]}" \) -prune -o -name package.json -print 2>/dev/null)
# Fuente OSV (base abierta de vulnerabilidades, la misma que usa GitHub)
if tiene pip-audit; then PA=pip-audit; else PA="python3 -m pip_audit"; fi
echo "  (usando: $PA, $($PA --version 2>&1))"
while IFS= read -r rq; do
  REVISO=1
  # Si todo está fijado con ==, modo rápido (sin resolver dependencias); si no, modo completo
  if grep -vE '^\s*(#|$|-)' "$rq" | grep -qv '=='; then MODO=(); else MODO=(--no-deps --disable-pip); fi
  $PA -r "$rq" "${MODO[@]}" -s osv --progress-spinner off -f json >"$INF/pip.json" 2>/dev/null && bien "Python $rq: sin vulnerabilidades conocidas" || { resumir pip-audit "$INF/pip.json"; mal "pip-audit $rq: hay dependencias vulnerables o no se pudo revisar"; }
done < <(find . \( "${PODA[@]}" \) -prune -o -name "requirements*.txt" -print 2>/dev/null)
[ $REVISO = 0 ] && bien "Sin dependencias declaradas"

seccion "4. Plataforma web (Modern Web Guidance: patrones heredados)"
if tiene npx; then
  npx -y modern-web-guidance@latest legacy-scan . --json >"$INF/plataforma.json" 2>/dev/null
  if resumir plataforma "$INF/plataforma.json"; then bien "Sin patrones heredados detectados"; else aviso "Hay patrones para modernizar (no bloquea)"; fi
else
  aviso "npx no disponible"
fi

seccion "5. Diseño (impeccable detect sobre los HTML)"
HTMLS=$(find . -name "*.html" -not -path "*/node_modules/*" -not -path "*/dist/*" -not -path "*/build/*" -not -path "*/.git/*" 2>/dev/null | head -50)
if [ -z "$HTMLS" ]; then
  bien "No hay archivos HTML"
elif tiene npx; then
  for f in $HTMLS; do
    echo "  -> $f"
    npx -y impeccable detect --json "$f" >"$INF/diseno.json" 2>/dev/null
    resumir diseno "$INF/diseno.json"
  done
fi

seccion "Resultado"
if [ $BLOQUEA = 1 ]; then
  printf '\033[31mNO APTO para producción: hay problemas de seguridad sin resolver.\033[0m\n'
  exit 1
fi
printf '\033[32mApto en seguridad.\033[0m Avisos de diseño o plataforma: %s\n' "$AVISOS"
exit 0
