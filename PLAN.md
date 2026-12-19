# windows-audit — Plan del proyecto

> **Reporte de solo lectura del sistema: inicio, servicios y programas.**
> Doble clic. Sin administrador. Sin modificar nada. Un informe HTML en tu carpeta.

- **Estado:** v0.2.0 **publicada** — repo público en https://github.com/carlos1290/windows-audit y release en https://github.com/carlos1290/windows-audit/releases/tag/v0.2.0 (zip + SHA-256 `1DFBC02E…DADBF6`), verificado descargando el zip en carpeta limpia (hash idéntico, JSON generado y comparación sin diferencias falsas). Pendientes menores: corrida en Windows 10 y contraste visual con las GUIs (ver checklist en `pruebas/`); el backlog abierto es ahora la v0.3 (§10).
- **Tipo:** proyecto personal y público (repo + release descargable).
- **Modelo:** MiRed — una sola promesa clara: *"no te pide nada raro,
  tus datos no salen de tu equipo y tú mandas"*.
- **Regla de oro:** si una tarea no sirve para responder
  *¿qué arranca con Windows, qué servicios corren y qué tengo instalado?*,
  **no entra en la v0.1**.

---

## 1. La idea en una frase

Una herramienta mínima para Windows que, sin permisos de administrador y
sin tocar nada del sistema, genera en segundos un informe legible (HTML,
se abre en el navegador) con tres listas:

1. **Inicio** — qué se ejecuta al entrar a Windows.
2. **Servicios** — qué servicios hay, cuáles corren y cómo arrancan.
3. **Programas** — qué está instalado, quién lo publicó y qué versión.

Sirve para responder "¿por qué tarda en arrancar?", "¿qué es este
servicio?", "¿qué tengo instalado que ya no reconozco?" — y para guardar
una foto del sistema antes/después de instalar algo.

## 2. Modelo MiRed: qué copiar y qué no

| Principio de MiRed | Traducción a windows-audit |
|---|---|
| Sin administrador, sin drivers, sin servicios propios | Corre como usuario normal; **no instala nada**, ni siquiera a sí misma |
| Sin servidor propio ni nube de nadie | 100 % local y offline; el informe nunca sale del equipo solo |
| Tú mandas: lo peligroso viene apagado | Acá no hay nada peligroso: **solo lee**. No hay botón "limpiar" |
| Instalación simple por usuario | En MVP ni siquiera hay instalador: un `.bat` + un `.ps1` en una carpeta (o un zip) |
| Descarga verificable (SHA-256 publicado) | Cada release publica su hash y cómo comprobarlo |
| Página/repo público con capturas y changelog | README en español, captura del informe, ejemplo con datos falsos |

**Lo que NO se copia:** red entre equipos, móvil, cuentas, sincronización,
bandeja del sistema, auto-actualización, varios idiomas. Todo eso es
complejidad que acá no aporta nada. windows-audit tiene **una función**.

## 3. Principios no negociables (v0.1)

1. **Solo lectura.** Prohibido en el código: escribir registro, crear/
   modificar/borrar servicios o tareas, matar procesos, desinstalar.
   Solo comandos de lectura (`Get-*`, claves de registro en modo lectura).
2. **Sin administrador.** Si algo exige elevación, se omite o se marca
   "no legible sin permisos" — nunca se pide elevar.
3. **Offline y privado.** Cero URLs externas en el informe (CSS inline,
   sin CDN, sin fuentes web). Cero telemetría. El HTML funciona sin internet.
4. **Un archivo principal.** `windows-audit.ps1` se puede leer entero
   antes de ejecutarlo. Esa transparencia *es* la confianza de la herramienta.
5. **Sin dependencias.** Windows 10/11 ya trae PowerShell 5.1. Nada que
   `pip install`, nada que descargar para funcionar.
6. **Degrada con gracia.** Si una sección falla, el informe muestra el
   error en esa sección y sigue. Nunca un crash sin informe.

## 4. Alcance

### Entra en v0.1
- Resumen mínimo del sistema (contexto de 6 líneas).
- Inicio: claves `Run`/`RunOnce` (usuario + máquina) y carpetas de Inicio.
- Servicios: nombre, estado y tipo de inicio.
- Programas instalados (registro, vistas 64 y 32 bits).
- Informe HTML único + resumen por consola al terminar.
- Repo público + release `v0.1.0` en zip con hash SHA-256.

### No entra (ni como "ya que estamos")
- ❌ Deshabilitar ítems de inicio, servicios o tareas.
- ❌ Desinstalar / "limpiar" / optimizar el sistema.
- ❌ Detección de malware (no es un antivirus; no decir que lo es).
- ❌ Monitor en vivo, procesos en tiempo real, historial de CPU/RAM.
- ❌ Red, dispositivos externos, cuentas de usuario, contraseñas.
- ❌ Comparar dos informes (eso es v0.2, es el "truco" para después).
- ❌ Interfaz con ventana propia (GUI). El navegador *es* la interfaz.

## 5. Uso principal (el único flujo que importa)

```
1. Descargar el zip → descomprimir en una carpeta.
2. Doble clic en  windows-audit.bat
3. Se abre el navegador con el informe.
   En consola: "Informe generado: Informe\windows-audit-2026-12-17-143022.html"
```

Tiempo objetivo de principio a fin: **menos de 15 segundos**.

## 6. Qué muestra cada sección y de dónde sale (solo lectura)

### 6.1 Resumen (contexto, no relleno)
| Dato | Fuente |
|---|---|
| Windows (edición y build), arquitectura | `Win32_OperatingSystem` |
| Equipo, usuario actual | variables de entorno / `whoami` |
| CPU | `Win32_Processor` (modelo) |
| RAM total y libre | `Win32_OperatingSystem` |
| Discos C: etc. (total / libre) | `Win32_LogicalDisk` |
| Último arranque y tiempo encendido | `Win32_OperatingSystem.LastBootUpTime` |

### 6.2 Inicio
| Dato | Fuente |
|---|---|
| Programas en claves Run / RunOnce (HKCU y HKLM, 64 y 32 bits) | registro, solo lectura |
| Accesos en carpeta Inicio del usuario y de todos los usuarios | `shell:startup`, `shell:common startup` → nombre y destino del `.lnk` |
| Tareas programadas que arrancan al iniciar sesión (solo nombre y estado) | `Get-ScheduledTask` filtrado por trigger de logon *(decisión abierta, ver §13)* |

### 6.3 Servicios
| Dato | Fuente |
|---|---|
| Nombre para mostrar, nombre interno | `Win32_Service` |
| Estado: ¿está corriendo? | `Win32_Service.State` |
| Tipo de inicio: Automático / Manual / Deshabilitado | `Win32_Service.StartMode` |
| Cuenta con la que corre (resumen) | `Win32_Service.StartName` |

Sección neutra: no marcar nada como "peligroso". Solo resaltar, como
dato, los servicios **automáticos pero detenidos** con etiquetas tipo
"revisar". Nada de juicio automático.

### 6.4 Programas instalados
| Dato | Fuente |
|---|---|
| Nombre, editor (publisher), versión | claves `Uninstall` (HKLM 64, HKLM 32/Wow6432Node, HKCU) |
| Fecha de instalación, tamaño si está declarado | valores de la misma clave |

**Trampa conocida a evitar:** no usar `Win32_Product` de WMI — consultar
eso *repara/reconfigura* paquetes MSI (efecto secundario real). Solo registro.

## 7. El informe

- Un solo `informe.html`, CSS inline, legible en claro (sin modo oscuro
  en MVP: recortar alcance), con buscador simple en el navegador
  (Ctrl+F alcanza) y tablas con encabezado fijo.
- Nombre con timestamp: `windows-audit-AAAA-MM-DD-HHMMSS.html`
  dentro de `Informe\` junto al programa. Cada corrida = archivo nuevo.
- Cada sección muestra su **conteo** arriba: "Inicio (14) · Servicios (213) · Programas (96)".
- Cabecera con la advertencia corta: *"Este informe contiene nombres de
  usuario, equipo y programas. Léelo antes de compartirlo."*
- Todos los textos que vienen del sistema se escapan a HTML (un nombre
  con `<` o `&` no puede romper ni inyectar en el informe).

## 8. Tecnología: decisión y descartes

**Elegido v0.1: PowerShell 5.1, un solo archivo `windows-audit.ps1`**
más un lanzador `windows-audit.bat` (doble clic sin tocar la política de
ejecución del sistema: usa `-ExecutionPolicy Bypass` solo para ese proceso).

Por qué: viene en todo Windows 10/11 (cero instalación), habla nativo con
registro/servicios/WMI, y el usuario puede **leer el código antes de
correrlo** — para una herramienta que lee tu sistema, eso vale más que
un ejecutable bonito.

Descartado por ahora (revisar recién en v0.3 si duele):
- *Python + PyInstaller (.exe):* doble clic perfecto, pero exe opaco,
  falsos positivos de antivirus y hay que mantener el empaquetado.
- *C#/.NET (como MiRed):* lo correcto si algún día hay GUI. Hoy sería
  sobreingeniería para tres listas.
- *Solo `.ps1` sin `.bat`:* doble clic en `.ps1` no ejecuta nada en
  Windows, fricción inútil para el usuario.

Compatibilidad: sintaxis PowerShell 5.1 (sin operador ternario ni `??`,
que son de PS7). Probar en la PS que trae Windows por defecto.

## 9. Estructura del repo público

```
windows-audit/
├─ README.md                  ← portada pública (borrador ya creado)
├─ PLAN.md                    ← este documento
├─ LICENSE                    ← MIT
├─ windows-audit.ps1          ← EL programa (uno solo)
├─ windows-audit.bat          ← doble clic
├─ docs/
│  └─ ejemplo-informe.html    ← datos FICTICIOS, para la captura del README
├─ pruebas/
│  └─ lista-de-chequeo.md     ← chequeos manuales (§11)
└─ Informe/                   ← .gitignore: acá van los informes reales, nunca al repo
```

## 10. Roadmap por fases

### Fase 0 — Definición ✅ (esta planificación)
- [x] Idea en una frase, alcance y no-alcance escritos.
- [x] Modelo MiRed traducido a principios aplicables.
- [ ] Confirmar las 3 decisiones abiertas (§13).

### Fase 1 — Prototipo por consola (estimación: 1 sesión) ✅ HECHA
Recolectores de las 3 secciones + resumen, imprimir conteos y 3 ejemplos
de cada lista en consola.
- [x] `windows-audit.ps1` con `Get-Resumen`, `Get-Inicio`, `Get-Servicios`, `Get-Programas` (cada sección con try/catch: si una falla, se avisa y sigue).
- [x] `windows-audit.bat` de doble clic (ExecutionPolicy Bypass solo para ese proceso).
- [x] Costura real encontrada y corregida: `Get-CimInstance` ya entrega `LastBootUpTime` como `DateTime`; se aceptan ambos formatos.
- Criterio de salida: los conteos coinciden a ojo con Administrador de
  tareas → Inicio, `services.msc` y "Programas y características".
  - Verificado el 2026-12-17 en esta máquina: Inicio 7 (= 5 HKCU Run + 2 HKLM Run + 0 en carpetas), Servicios 290 (= `Get-Service`), Programas 33 (= claves Uninstall con nombre y sin `SystemComponent`, de 153 subclaves totales). Corrió en ~2 s, sin administrador.
  - Pendiente solo el contraste visual rápido contra las pantallas gráficas (Administrador de tareas, `services.msc`, Programas y características). Ojo: el Administrador de tareas puede mostrar más ítems de inicio (incluye tareas programadas), que van a v0.2 por decisión §13.

### Fase 2 — Informe HTML (1 sesión) ✅ HECHA
Plantilla única, escape de textos, CSS inline, archivo con timestamp,
abrir el navegador al terminar.
- [x] Informe HTML autocontenido (CSS inline, sin JS, sin links externos) en `Informe\`, con índice de secciones con conteos, Resumen, Inicio, Servicios (con marca neutra "revisar" en automáticos detenidos) y Programas.
- [x] Escape HTML propio (`& < > " '`) conservando las tildes literales; el archivo se guarda en UTF-8 con `<meta charset="utf-8">`.
- [x] Flags: `-NoAbrir` (no abre el navegador, para pruebas) y `-SoloConsola` (modo Fase 1). La única escritura del programa es el informe en `Informe\`.
- Criterio de salida: informe válido offline, sin links externos, con
  tildes correctas, y una sección que falle a propósito no rompe el resto.
  - Verificado el 2026-12-17: grep sin `http`/`url(`/`src=`; tildes literales en el archivo (`Protección`, `automática`); comillas reales escapadas como `&quot;`.
  - Falla simulada en copia temporal (`Get-Programas` con `throw`): el informe se generó igual, con el error visible solo en la sección Programas e Inicio/Servicios intactos.
  - Tiempos medidos entre ~5 y ~14 s según carga de la máquina (meta §5: <15 s; la mayor parte es la recolección CIM, el HTML suma poco).

### Fase 3 — Pulido público (1 sesión corta) ✅ HECHA
`Informe\` ignorado por git, ejemplo ficticio, captura para el README,
versión `0.1.0` visible en el informe, `LICENSE` definitivo.
- [x] Versión `0.1.0` en el programa (cabecera, pie del informe y consola).
- [x] `docs/ejemplo-informe.html`: generado con la plantilla real del programa alimentada con datos inventados en una copia temporal; etiquetado "ejemplo con datos ficticios" y verificado sin datos reales (grep de usuario/equipo/CPU reales: ausentes).
- [x] `docs/captura-informe.png`: captura de página completa del ejemplo, ya enlazada en el README.
- [x] `pruebas/lista-de-chequeo.md` con estados y evidencia por ítem (incl. escape sintético de `<script>`, prueba en carpeta limpia y pendientes honestos para la Fase 4).
- [x] Repo git local inicializado; `Informe\` confirmado ignorado con `git check-ignore` y ausente de `git status` (sin commit todavía: eso es la Fase 4).
- Criterio de salida: otra persona puede seguir el README sin preguntar nada.
  - Verificado el 2026-12-18 con la mejor aproximación posible: carpeta limpia con solo los archivos de la release (`.ps1`, `.bat`, `README.md`, `LICENSE`) generando su informe en 2,8 s. La prueba con una persona/máquina distinta queda para la Fase 4.

### Fase 4 — Publicación v0.1.0 (media sesión) ✅ HECHA
Repo público en GitHub → Release con zip (`windows-audit-v0.1.0.zip`:
`.ps1` + `.bat` + `README.txt`/`LICENSE`) → publicar SHA-256 y el comando
para verificarlo.
- [x] Repo público: https://github.com/carlos1290/windows-audit (commit inicial `14c536f`).
- [x] Release [v0.1.0](https://github.com/carlos1290/windows-audit/releases/tag/v0.1.0) con `windows-audit-v0.1.0.zip` (`.ps1`, `.bat`, `README.md`, `LICENSE` — el README va como `.md`) y su SHA-256 en la descripción: `82F840F95CFE5BC148E27469EB94CE00A4B5C1729EFDB0BAF215C59EBBB7DE23`. La nota de la release incluye cómo verificarlo, la advertencia de privacidad y la nota sobre la falta de firma de código.
- Criterio de salida: descargar el zip en una carpeta limpia, doble clic,
  informe generado. Nada más que eso.
  - Verificado el 2026-12-18: zip descargado desde la release pública a una carpeta limpia, hash descargado idéntico al publicado, programa ejecutado ahí y informe generado en 2,7 s con "Version 0.1.0" en la cabecera. (El doble clic como gesto no se automatizó; se ejecutó el mismo `.ps1` que lanza el `.bat`, ya probado en la Fase 1.)

### v0.2 — Comparación entre informes ✅ HECHA (publicada como v0.2.0)
- [x] Exportar también a JSON (flag `-Json`): mismo nombre base que el HTML, con resumen, las tres secciones y los errores por sección.
- [x] **Comparar dos informes**: qué se instaló/activó entre ayer y hoy.
  `-Comparar <ayer.json>` compara el sistema actual contra ese archivo (y guarda el JSON nuevo); `-Comparar <antes.json>,<despues.json>` (sin espacio tras la coma) compara dos guardados sin leer el sistema. Detecta programas nuevos/quitados/actualizados (por versión), ítems de inicio nuevos/quitados y servicios nuevos/quitados o con cambios de estado/tipo de inicio. Sección «Cambios» en el HTML y resumen por consola.
- [x] Modo `-Anonimizar`: reemplaza usuario/equipo por `USUARIO`/`EQUIPO` —también dentro de las rutas— en consola, HTML y JSON, para compartir informes en issues públicos.
- Verificado el 2026-12-19: JSON válido contra la estructura esperada; comparación sintética con el diff exacto en las 8 categorías; comparación contra el sistema actual sin falsos positivos en programas/inicio (1 servicio detectado arrancando entre corridas); anonimizado sin el usuario ni el equipo reales en HTML/JSON y sin errores (los servicios se proyectan a objetos propios porque las instancias CIM son de solo lectura); zip de la release descargado en carpeta limpia con hash idéntico, JSON generado y comparación posterior sin diferencias. Detalle de uso: para comparar, ambos informes deben generarse con el mismo criterio (ambos anonimizados o ambos sin anonimizar).

### v0.3 (backlog, no prometer fecha)
- Tareas programadas completas y conductores (drivers) firmados. Quedaron fuera de la v0.2 para mantener un alcance coherente: comparar lo que la v0.1 ya recolectaba.
- Deuda de pruebas de la checklist: corrida en Windows 10 u otra máquina y contraste visual contra Administrador de tareas, `services.msc` y Programas y características.

## 11. Lista de chequeo antes de publicar

- [ ] Corre sin administrador en Windows 10 y/o 11.
- [ ] Sin internet: el informe se ve completo y prolijo (grep: ningún `http` externo).
- [ ] Cero escrituras fuera de `Informe\` (revisar el código: solo `Get-*` y lectura de registro).
- [ ] Muestra cero entradas con nombre vacío en Programas; sin duplicados 64/32 bits.
- [ ] Un nombre de programa ficticio con `<script>` no rompe el HTML (escape).
- [ ] Si una fuente falla (ej. permisos), esa sección dice por qué y el informe igual se genera.
- [ ] Tarda menos de ~15 s en una máquina normal.
- [ ] El ejemplo del repo es 100 % ficticio (sin datos reales de nadie).
- [ ] `Informe\` real está en `.gitignore` y ningún informe verdadero subió al repo.

## 12. Publicación estilo MiRed (mínimo viable, sin copiar su tamaño)

1. Página del proyecto = el README del repo: qué es, 3 pasos, captura,
   qué **no** hace, cómo verificar el hash.
2. Release en GitHub con zip + SHA-256 en la descripción.
3. Nota honesta sobre SmartScreen/antivirus: el binario no está firmado;
   por eso el código es un `.ps1` legible y el hash está publicado.
4. Opcional y después: contarlo en EspacioDante (video corto: "hice una
   herramienta que lee mi Windows sin tocar nada"). No es requisito de la v0.1.

## 13. Decisiones abiertas (confirmar antes de codear)

1. **Tareas programadas de logon** en Inicio: ¿sí en v0.1 o van a v0.2?
   *(Recomendación: van a v0.2; Inicio = Run + carpetas, lo que la gente reconoce.)*
2. **¿JSON ya en v0.1** como flag oculto para pruebas, o solo HTML?
   *(Recomendación: HTML solamente; JSON junto con la comparación en v0.2.)*
3. **Nombre del zip y del programa** visibles para el usuario:
   `windows-audit` (inglés, buscable) con subtítulo en español en el
   informe. *(Recomendación: sí, es el nombre público; la interfaz va en español.)*

## 14. Fuera de alcance para siempre

- Limpiar, deshabilitar, desinstalar, "optimizar": sería otra herramienta
  y otro nivel de riesgo. acá la regla es *ver sin tocar*.
- Nube, cuentas, sincronización entre equipos, móvil.
- Firma de código paga y auto-actualización (sin instalador no hacen falta).
