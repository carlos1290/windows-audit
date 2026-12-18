# windows-audit

**Reporte de solo lectura del sistema: inicio, servicios y programas.**

Doble clic. Sin administrador. Sin modificar nada. Un informe HTML en tu carpeta.

> Estado: v0.1.0 publicada en [Releases](https://github.com/carlos1290/windows-audit/releases/tag/v0.1.0). Fases 1 a 4 terminadas (ver [PLAN.md](PLAN.md)).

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

Opciones: `powershell -File .\windows-audit.ps1 -NoAbrir` genera el
informe sin abrir el navegador; `-SoloConsola` solo imprime por consola.

Requisitos: Windows 10 u 11 (PowerShell 5.1 ya viene incluido). Nada más.

## Privacidad

El informe contiene nombres de tu equipo, tu usuario y tus programas
instalados. **Léelo antes de compartirlo** — por ejemplo, al pedir ayuda
en un foro o al abrir un issue. El código es un único archivo
`windows-audit.ps1` que podés leer entero antes de ejecutarlo: solo usa
comandos de lectura.

## Descarga y verificación

La descarga oficial es `windows-audit-v0.1.0.zip` de la
[release v0.1.0](https://github.com/carlos1290/windows-audit/releases/tag/v0.1.0).
En la descripción de la release está su SHA-256: comparalo con el de tu
archivo para comprobar que es el publicado:

```powershell
Get-FileHash .\windows-audit-v0.1.0.zip -Algorithm SHA256
```

## Desarrollo

Ver [PLAN.md](PLAN.md): alcance, decisiones, roadmap por fases y lista
de chequeo previa a publicar.

## Licencia

MIT — ver [LICENSE](LICENSE).
