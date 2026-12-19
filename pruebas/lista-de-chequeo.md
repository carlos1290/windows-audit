# Lista de chequeo previa a publicar (v0.1.0)

Marcada el 2026-12-18 durante la Fase 3. Estados honestos: ✅ hecho y
verificado / ⏳ pendiente (con dónde se resuelve).

| # | Chequeo | Estado | Evidencia |
|---|---|---|---|
| 1 | Corre sin administrador en Windows 10 y/o 11 | ✅ / ⏳ | Corre sin elevar en Windows 11 (sesión no elevada). Pendiente: una corrida en Windows 10 u otra máquina (cuando haya acceso). |
| 2 | Sin internet se ve completo (grep: ningún `http` externo) | ✅ | Grep sobre el informe: sin `http`, sin `url(`, sin `src=`. CSS inline, sin JS. |
| 3 | Cero escrituras fuera de `Informe\` | ✅ | Revisión del código: los únicos comandos de escritura son `New-Item`/`Set-Content` sobre `Informe\` y abrir el informe. Todo lo demás es `Get-*`. |
| 4 | Cero nombres vacíos en Programas; sin duplicados 64/32 bits | ✅ | Fase 1: 33 programas (= registro con nombre y sin `SystemComponent`), deduplicados por nombre+editor+versión. |
| 5 | Un nombre con `<script>` no rompe el HTML | ✅ | Prueba sintética 2026-12-18 sobre la función real: `<script>alert("x")</script> & listo` → `&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt; &amp; listo`. Y comillas reales escapadas en informes reales. |
| 6 | Si una fuente falla, esa sección lo dice y el informe igual se genera | ✅ | Fase 2: falla simulada en `Get-Programas` (copia temporal). Informe generado con error solo en esa sección. |
| 7 | Tarda menos de ~15 s | ✅ | Medido: 2,8 s en carpeta limpia; 5–14 s según carga de la máquina (la mayor parte es la consulta CIM de servicios). |
| 8 | El ejemplo del repo es 100 % ficticio | ✅ | `docs/ejemplo-informe.html` generado con la plantilla real pero datos inventados (PC-EJEMPLO, usuario, Procesador ejemplo 3000…). Grep sin datos reales (`carlo`, `ASUSCDG014`, `i3-N305`, `Discord` ausentes). Etiquetado "ejemplo con datos ficticios" en cabecera y pie. |
| 9 | `Informe\` real en `.gitignore`, ningún informe verdadero en el repo | ✅ | `git check-ignore`: los informes reales matchean `Informe/`; `docs/ejemplo-informe.html` tiene excepción explícita y `docs/` aparece como commiteable en `git status`. |
| 10 | Una persona nueva puede usarlo solo con el README | ✅ | Prueba en carpeta limpia con solo `.ps1` + `.bat` + `README.md` + `LICENSE`: doble clic (equivalente `-NoAbrir`) generó el informe ahí mismo en 2,8 s. |
| 11 | Captura para el README | ✅ | `docs/captura-informe.png`, captura de página completa del informe de ejemplo. |

## Pendiente para la Fase 4 (publicación)

- [ ] Contraste visual rápido contra Administrador de tareas → Inicio, `services.msc` y Programas y características (viene de la Fase 1; los conteos ya fueron cruzados por registro/CIM).
- [x] Primer commit (`14c536f`) y repo público: https://github.com/carlos1290/windows-audit
- [x] Release `v0.1.0` publicada (2026-12-18): https://github.com/carlos1290/windows-audit/releases/tag/v0.1.0 — zip con `.ps1` + `.bat` + `README.md` + `LICENSE`, SHA-256 `82F840F9…BB7DE23` en la descripción y comando de verificación en el README. Verificado descargándolo en carpeta limpia: hash idéntico e informe generado en 2,7 s.
- [x] Nota en la release sobre la falta de firma de código (sin firma; por eso el `.ps1` es legible y el hash está publicado).
- [ ] Si hay acceso a otra máquina/VM: la corrida de Windows 10 del ítem 1.

## Chequeos de la v0.2.0 (2026-12-19)

- [x] `-Json` genera un JSON válido (herramienta, versión, resumen con discos, inicio, servicios, programas y errores por sección) con el mismo nombre base que el HTML.
- [x] Comparación entre dos archivos sintéticos: diff exacto en las 8 categorías (programa nuevo/quitado/actualizado, inicio nuevo/quitado, servicio nuevo y servicio con cambio de estado y de tipo de inicio), en consola y en el HTML generado.
- [x] Comparación del sistema actual contra un JSON recién generado: 0 cambios en programas e inicio (sin falsos positivos).
- [x] `-Anonimizar`: ni el usuario ni el equipo reales aparecen en el HTML ni en el JSON generados (reemplazados por `USUARIO`/`EQUIPO`, también dentro de rutas), sin errores de propiedades de solo lectura.
- [x] Regresión: corrida normal y `-SoloConsola` siguen funcionando como en la v0.1.0.
- [x] Release v0.2.0: zip descargado desde GitHub en carpeta limpia, SHA-256 idéntico al publicado (`1DFBC02E…DADBF6`), JSON generado y comparación posterior sin diferencias.
