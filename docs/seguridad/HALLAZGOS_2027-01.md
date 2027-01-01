# Revisión de seguridad 2027-01

Línea de base, contra `70f9aba`. Se revisaron el historial completo en busca de claves, el workflow,
los scripts de instalación, las plantillas y los permisos. No hay claves ni datos internos en los
archivos ni en el historial.

## Corregido

| # | Cambio | Gravedad | Estado |
|---|---|---|---|
| 01 | **Herramientas en el mismo commit que el workflow.** `estandar.yml` baja los scripts del commit en el que está definido el workflow (`job.workflow_sha`). Un proyecto que lo llame con un SHA también fija los scripts, y un PR de este repo prueba los suyos. | Media | Corregido |
| 02 | **gitleaks con versión fija y suma SHA-256.** `instalar-linux.sh` verifica el archivo antes de descomprimirlo. | Media | Corregido |
| 03 | **Checkout sin credenciales guardadas.** Los dos checkouts usan `persist-credentials: false`. | Baja | Corregido |
| 11 | **La salida no copia el código revisado.** `revisar-proyecto.sh` muestra solo regla, archivo y línea de cada hallazgo (`resumir-hallazgos.py`), sin el fragmento ni los mensajes que lo citan. No cambian los controles ni el código de salida. | Media | Corregido |

Se agregó Dependabot para las acciones de GitHub, que ya estaban fijadas por SHA.

## Dependencias

El repo no declara dependencias de Python ni de Node.
