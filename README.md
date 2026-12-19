# windows-audit

**Reporte de solo lectura del sistema: inicio, servicios y programas.**

Doble clic. Sin administrador. Sin modificar nada. Un informe HTML en tu carpeta.

> Estado: v0.2.0 publicada en [Releases](https://github.com/carlos1290/windows-audit/releases/tag/v0.2.0). Ver el plan y el historial en [PLAN.md](PLAN.md).

## Qué hace

Genera en segundos un informe legible con:

1. **Inicio** — qué se ejecuta al entrar a Windows.
2. **Servicios** — qué servicios hay, cuáles corren y cómo arrancan.
3. **Programas** — qué está instalado, quién lo publicó y qué versión.

Sirve para investigar "¿por qué tarda en arrancar?", "¿qué es este
servicio?" o "¿qué tengo instalado que ya no reconozco?".

## Vista previa

![Informe generado por windows-audit, con datos ficticios](docs/captura-informe.png)

El [informe de ejemplo completo](docs/ejemplo-informe.html) usa datos
ficticios, generados con la misma plantilla que un informe real.

## Qué NO hace

- No modifica nada: no deshabilita, no borra, no desinstala.
- No es un antivirus ni detecta malware.
- No pide administrador, no instala drivers ni servicios propios.
- No envía nada a ningún servidor: todo queda en tu equipo, sin internet.

## Cómo se usa

1. Descargar el zip y descomprimirlo en una carpeta
   (o clonar este repo).
2. Doble clic en `windows-audit.bat`.
3. Se abre el informe en el navegador
   (`Informe\windows-audit-AAAA-MM-DD-HHMMSS.html`).

Opciones (por consola, con `powershell -File .\windows-audit.ps1`):

- `-NoAbrir`: genera el informe sin abrir el navegador.
- `-SoloConsola`: solo imprime por consola, sin generar archivos.
- `-Json`: además del HTML, guarda el informe en JSON con el mismo nombre
  (`Informe\windows-audit-AAAA-MM-DD-HHMMSS.json`), para comparar después.
- `-Anonimizar`: reemplaza tu usuario y el nombre del equipo por `USUARIO`
  y `EQUIPO` (también dentro de las rutas) en consola, HTML y JSON. Úsalo
  antes de compartir un informe en un foro o un issue.
- `-Comparar <informe.json>`: compara el sistema **actual** contra un JSON
  guardado antes. El informe muestra una sección **Cambios** (programas
  nuevos, quitados y actualizados; ítems de inicio nuevos y quitados;
  servicios nuevos, quitados y con cambios de estado o de tipo de inicio)
  y guarda automáticamente el JSON nuevo para la próxima comparación.
- `-Comparar <antes.json>,<despues.json>` (sin espacio tras la coma):
  compara dos JSON ya guardados, sin leer el sistema actual.

Para comparar, generá ambos informes con el mismo criterio: ambos
anonimizados o ambos sin anonimizar.

Requisitos: Windows 10 u 11 (PowerShell 5.1 ya viene incluido). Nada más.

## Privacidad

El informe contiene nombres de tu equipo, tu usuario y tus programas
instalados. **Léelo antes de compartirlo** — por ejemplo, al pedir ayuda
en un foro o al abrir un issue. El código es un único archivo
`windows-audit.ps1` que podés leer entero antes de ejecutarlo: solo usa
comandos de lectura.

## Descarga y verificación

La descarga oficial es `windows-audit-v0.2.0.zip` de la
[release v0.2.0](https://github.com/carlos1290/windows-audit/releases/tag/v0.2.0).
En la descripción de la release está su SHA-256: comparalo con el de tu
archivo para comprobar que es el publicado:

```powershell
Get-FileHash .\windows-audit-v0.2.0.zip -Algorithm SHA256
```

## Desarrollo

Ver [PLAN.md](PLAN.md): alcance, decisiones, roadmap por fases y lista
de chequeo previa a publicar.

## Objetivos a futuro

Estas son las mejoras previstas, sin fecha. Cada tarea vive como issue:

- [#3 Agregar tareas programadas completas y drivers firmados](https://github.com/carlos1290/windows-audit/issues/3)
- [#5 Correr la lista de chequeo en Windows 10 y contrastar con las pantallas de Windows](https://github.com/carlos1290/windows-audit/issues/5)

La v0.2.0 ya incluye la exportación JSON, la comparación entre informes y el modo anonimizado.

## Licencia

MIT — ver [LICENSE](LICENSE).
