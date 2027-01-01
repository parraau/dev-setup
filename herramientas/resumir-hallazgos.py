"""resumir-hallazgos.py: muestra qué encontró cada herramienta sin copiar el código del proyecto.

Lo usa revisar-proyecto.sh. La salida de la revisión queda guardada en los registros de GitHub Actions y la línea
encontrada puede tener una clave. Por eso se imprimen solo campos elegidos (regla, archivo, línea, paquete, versión):
nunca la línea, el fragmento ni el mensaje de la herramienta, que a veces la cita.

Uso: python3 resumir-hallazgos.py <semgrep|gitleaks|pip-audit|npm|plataforma|diseno> <informe.json>
No decide si bloquea: eso sale del código de salida de cada herramienta. Devuelve 0 sin hallazgos, 1 con hallazgos
y 2 si no pudo leer el informe (solo lo usa la sección de plataforma, que no bloquea).
"""
import json
import sys


def limpio(valor, largo=200):
    """Un dato en una sola línea, sin caracteres de control (un nombre de archivo puede traerlos)."""
    return "".join(c if c.isprintable() else "?" for c in str(valor))[:largo]


def semgrep(d):
    for r in d["results"]:
        regla, extra = r["check_id"], r.get("extra", {})
        propia = regla.rsplit(".", 1)[-1]
        if propia.startswith("augu-"):
            regla, ayuda = propia, extra.get("message", "")  # texto fijo de reglas-augu.yml, sin datos del código
        else:
            ayuda = extra.get("metadata", {}).get("shortlink") or ""
        yield f"{r['path']}:{r['start']['line']}  {regla}", ayuda
    for e in d.get("errors", []):
        tipo = e.get("type")
        tipo = tipo if isinstance(tipo, str) else (tipo or ["error"])[0]
        print(f"    (Semgrep avisó: {limpio(tipo)}, {limpio(e.get('path') or 'sin archivo')})")


def gitleaks(d):
    for r in d or []:
        commit = f"commit {r['Commit']} del {r['Date']}" if r.get("Commit") else ""
        yield f"{r['File']}:{r['StartLine']}  {r['RuleID']}", commit


def pip_audit(d):
    for p in d["dependencies"]:
        for v in p.get("vulns", []):
            yield f"{p['name']} {p['version']}  {v['id']}", "se corrige en " + (", ".join(v["fix_versions"]) or "(sin versión)")


def npm(d):
    if "error" in d:
        yield f"no se pudo auditar ({d['error'].get('code', 'error')})", ""
    for nombre, v in d.get("vulnerabilities", {}).items():  # npm
        if v["severity"] in ("high", "critical"):
            yield f"{nombre} {v.get('range', '')}  {v['severity']}", ""
    for v in d.get("advisories", {}).values():  # pnpm
        if v["severity"] in ("high", "critical"):
            yield f"{v['module_name']} {v.get('vulnerable_versions', '')}  {v['severity']}", ""


def plataforma(d):
    for g in d["guides"]:
        for r in g["rules"]:
            yield f"{r['ruleId']}", r["summary"]  # texto fijo de la guía
            for f in r.get("findings", []):
                yield f"  {f.get('file') or '?'}:{f.get('line', '?')}", ""


def diseno(d):
    for r in d:
        yield f"línea {r.get('line') or '-'}  {r['antipattern']}", r.get("name", "")


def main():
    for salida in (sys.stdout, sys.stderr):
        salida.reconfigure(encoding="utf-8", errors="replace")
    lectores = {"semgrep": semgrep, "gitleaks": gitleaks, "pip-audit": pip_audit, "npm": npm,
                "plataforma": plataforma, "diseno": diseno}
    total = 0
    try:
        with open(sys.argv[2], encoding="utf-8", errors="replace") as f:
            datos = json.load(f)
        for donde, ayuda in lectores[sys.argv[1]](datos):
            total += 1
            print(f"    {limpio(donde)}" + (f"  ({limpio(ayuda)})" if ayuda else ""))
    except Exception as e:  # el detalle del error puede citar el informe: solo el tipo
        print(f"    No se pudo leer el informe de {limpio(sys.argv[1])} ({type(e).__name__}). "
              "Para ver el detalle, corré la herramienta en tu máquina.")
        return 2
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())
