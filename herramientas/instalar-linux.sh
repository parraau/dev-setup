#!/usr/bin/env bash
# Instala Semgrep, pip-audit y gitleaks en Linux (GitHub Actions, Codespaces, WSL o servidor).
set -e
export PATH="$HOME/.local/bin:$PATH"

python3 -m pip install --user --upgrade --quiet semgrep pip-audit 2>/dev/null \
  || python3 -m pip install --user --upgrade --quiet --break-system-packages semgrep pip-audit

# gitleaks: versión fija y suma SHA-256 verificada antes de descomprimir.
# Para actualizar: cambiar GITLEAKS_VER y las dos sumas (están en gitleaks_<versión>_checksums.txt de la release).
GITLEAKS_VER=8.30.1
instalar_gitleaks(){
  local arq suma tmp ok=1
  case "$(uname -m)" in
    x86_64)        arq=x64;   suma=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb ;;
    aarch64|arm64) arq=arm64; suma=e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080 ;;
    *) echo "gitleaks: arquitectura $(uname -m) sin suma registrada"; return 1 ;;
  esac
  tmp=$(mktemp -d) || return 1
  # Encadenado con && a propósito: dentro de un "|| echo", bash ignora set -e.
  curl -fsSL -o "$tmp/gitleaks.tar.gz" "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VER}/gitleaks_${GITLEAKS_VER}_linux_${arq}.tar.gz" \
    && echo "$suma  $tmp/gitleaks.tar.gz" | sha256sum -c - >/dev/null \
    && tar -xzf "$tmp/gitleaks.tar.gz" -C "$tmp" gitleaks \
    && mkdir -p "$HOME/.local/bin" \
    && mv "$tmp/gitleaks" "$HOME/.local/bin/gitleaks" \
    && ok=0
  rm -rf "$tmp"
  return $ok
}

if ! command -v gitleaks >/dev/null 2>&1; then
  instalar_gitleaks || echo "AVISO: no se pudo instalar gitleaks; la revisión de secretos queda solo con Semgrep"
fi

[ -n "${GITHUB_PATH:-}" ] && echo "$HOME/.local/bin" >> "$GITHUB_PATH"
semgrep --version >/dev/null && echo "semgrep OK"
command -v gitleaks >/dev/null && echo "gitleaks OK" || true
