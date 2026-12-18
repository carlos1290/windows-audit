# windows-audit - v0.1.0 (Fase 3: pulido publico)
# Reporte de solo lectura: inicio, servicios y programas.
# Solo usa comandos de lectura (Get-*). Unica escritura: el informe en Informe\.
# No pide administrador. Compatible con Windows PowerShell 5.1.

param(
    [switch]$NoAbrir,     # genera el informe pero no abre el navegador (para pruebas)
    [switch]$SoloConsola  # modo Fase 1: imprime por consola y no genera informe
)

$VersionPrograma = '0.1.0'

function Get-Resumen {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $cpu = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1
    $discos = @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" -ErrorAction Stop)

    # Ojo: Get-CimInstance suele entregar LastBootUpTime ya como DateTime;
    # en otros equipos puede venir como texto DMTF. Se aceptan ambos.
    $bootRaw = $os.LastBootUpTime
    if ($bootRaw -is [datetime]) { $boot = $bootRaw }
    else { $boot = [Management.ManagementDateTimeConverter]::ToDateTime("$bootRaw") }
    $encendido = (Get-Date) - $boot

    [PSCustomObject]@{
        Windows        = "$($os.Caption) (build $($os.BuildNumber), $($os.OSArchitecture))"
        Equipo         = $env:COMPUTERNAME
        Usuario        = $env:USERNAME
        CPU            = ($cpu.Name).Trim()
        RAMTotalGB     = [math]::Round($os.TotalVisibleMemorySize / 1048576, 2)
        RAMLibreGB     = [math]::Round($os.FreePhysicalMemory / 1048576, 2)
        UltimoArranque = $boot.ToString('yyyy-MM-dd HH:mm')
        TiempoEncendido = '{0}d {1}h {2}m' -f $encendido.Days, $encendido.Hours, $encendido.Minutes
        Discos         = $discos
    }
}

function Get-InicioRun {
    param([string]$Ruta, [string]$Origen)

    $resultados = @()
    if (-not (Test-Path $Ruta)) { return $resultados }

    $item = Get-ItemProperty -Path $Ruta -ErrorAction Stop
    foreach ($prop in $item.PSObject.Properties) {
        if ($prop.Name -like 'PS*') { continue }
        $resultados += [PSCustomObject]@{
            Nombre  = $prop.Name
            Comando = "$($prop.Value)"
            Origen  = $Origen
        }
    }
    return $resultados
}

function Get-Inicio {
    $todos = @()
    $vistos = @{}

    $clavesRun = @(
        @{ Ruta = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run';        Origen = 'HKCU Run' }
        @{ Ruta = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce';     Origen = 'HKCU RunOnce' }
        @{ Ruta = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run';         Origen = 'HKLM Run' }
        @{ Ruta = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce';     Origen = 'HKLM RunOnce' }
        @{ Ruta = 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Run';     Origen = 'HKLM Run (32 bits)' }
        @{ Ruta = 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\RunOnce'; Origen = 'HKLM RunOnce (32 bits)' }
    )

    foreach ($clave in $clavesRun) {
        foreach ($item in (Get-InicioRun -Ruta $clave.Ruta -Origen $clave.Origen)) {
            $k = ($item.Nombre + '|' + $item.Comando).ToLowerInvariant()
            if (-not $vistos.ContainsKey($k)) {
                $vistos[$k] = $true
                $todos += $item
            }
        }
    }

    # Carpetas de Inicio (usuario y todos los usuarios): nombre y destino del acceso
    $carpetas = @(
        @{ Ruta = [Environment]::GetFolderPath('Startup');       Origen = 'Carpeta Inicio (usuario)' }
        @{ Ruta = [Environment]::GetFolderPath('CommonStartup'); Origen = 'Carpeta Inicio (todos)' }
    )
    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch { $shell = $null }

    foreach ($carpeta in $carpetas) {
        if (-not (Test-Path $carpeta.Ruta)) { continue }
        foreach ($archivo in (Get-ChildItem -Path $carpeta.Ruta -File -ErrorAction Stop)) {
            $destino = $archivo.Name
            if ($shell -and $archivo.Extension -ieq '.lnk') {
                try {
                    $destino = $shell.CreateShortcut($archivo.FullName).TargetPath
                    if (-not $destino) { $destino = $archivo.Name }
                } catch { $destino = $archivo.Name }
            }
            $todos += [PSCustomObject]@{
                Nombre  = $archivo.BaseName
                Comando = "$destino"
                Origen  = $carpeta.Origen
            }
        }
    }
    if ($shell) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) }

    return @($todos | Sort-Object Nombre, Origen)
}

function Get-Servicios {
    $servicios = Get-CimInstance Win32_Service `
        -Property DisplayName, Name, State, StartMode, StartName -ErrorAction Stop
    return @($servicios | Sort-Object DisplayName)
}

function Get-Programas {
    $rutas = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
    )

    $todos = @()
    $vistos = @{}
    foreach ($ruta in $rutas) {
        if (-not (Test-Path $ruta)) { continue }
        foreach ($subclave in (Get-ChildItem -Path $ruta -ErrorAction Stop)) {
            $prog = Get-ItemProperty -Path $subclave.PSPath -ErrorAction SilentlyContinue
            if (-not $prog -or -not $prog.DisplayName) { continue }
            if ($prog.SystemComponent -eq 1) { continue }

            $k = ($prog.DisplayName + '|' + $prog.Publisher + '|' + $prog.DisplayVersion).ToLowerInvariant()
            if ($vistos.ContainsKey($k)) { continue }
            $vistos[$k] = $true

            $tamMB = $null
            if ($prog.EstimatedSize) { $tamMB = [math]::Round($prog.EstimatedSize / 1024, 1) }

            $todos += [PSCustomObject]@{
                Nombre    = $prog.DisplayName
                Publisher = "$($prog.Publisher)"
                Version   = "$($prog.DisplayVersion)"
                Fecha     = "$($prog.InstallDate)"
                TamMB     = $tamMB
            }
        }
    }
    return @($todos | Sort-Object Nombre)
}

# ---------------- Informe HTML (sin dependencias externas) ----------------

function Convertir-Html {
    param([AllowNull()][string]$Texto)
    if ($null -eq $Texto) { return '' }
    # Todo texto que viene del sistema se escapa: un nombre con < o & no rompe el informe.
    # Se escapan solo & < > " ' para que las tildes queden literales en el archivo
    # (el informe se guarda en UTF-8 y el navegador lo lee con <meta charset>).
    return $Texto.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;').Replace("'", '&#39;')
}

function Formatear-FechaInstalacion {
    param([string]$Fecha)
    if ($Fecha -match '^\d{8}$') {
        return '{0}-{1}-{2}' -f $Fecha.Substring(0, 4), $Fecha.Substring(4, 2), $Fecha.Substring(6, 2)
    }
    return $Fecha
}

function New-InformeHtml {
    param(
        $Resumen, [string]$ErrorResumen,
        $Inicio, [string]$ErrorInicio,
        $Servicios, [string]$ErrorServicios,
        $Programas, [string]$ErrorProgramas,
        [string]$Version, [datetime]$Generado
    )

    $chipResumen = 'Resumen'
    $chipInicio = if ($ErrorInicio) { 'Inicio: sin datos' } else { "Inicio ($($Inicio.Count))" }
    $chipServicios = if ($ErrorServicios) { 'Servicios: sin datos' } else { "Servicios ($($Servicios.Count))" }
    $chipProgramas = if ($ErrorProgramas) { 'Programas: sin datos' } else { "Programas ($($Programas.Count))" }

    $css = @'
body { font-family: "Segoe UI", system-ui, Arial, sans-serif; background: #f4f5f7; color: #1c1e21; margin: 0; }
main { max-width: 1100px; margin: 0 auto; padding: 16px; }
header { max-width: 1100px; margin: 0 auto; padding: 24px 16px 0 16px; }
h1 { margin: 0 0 4px 0; font-size: 28px; }
.sub { margin: 0 0 10px 0; color: #4a4f55; }
.meta { margin: 0 0 10px 0; color: #4a4f55; font-size: 14px; }
.chip { display: inline-block; background: #ffffff; border: 1px solid #d5d9de; border-radius: 16px; padding: 4px 12px; margin: 0 4px 4px 0; color: #1c1e21; text-decoration: none; font-size: 14px; }
.aviso { background: #fff8e1; border-left: 4px solid #d9a400; padding: 10px 14px; border-radius: 4px; font-size: 14px; }
section { background: #ffffff; border: 1px solid #dfe3e8; border-radius: 8px; padding: 16px 20px; margin: 16px 0; }
h2 { margin: 0 0 12px 0; font-size: 20px; border-bottom: 2px solid #e5e8ec; padding-bottom: 8px; }
table { border-collapse: collapse; width: 100%; font-size: 14px; }
th, td { border-bottom: 1px solid #eceff2; padding: 7px 10px; text-align: left; vertical-align: top; }
th { background: #eef1f4; position: sticky; top: 0; }
tbody tr:nth-child(even) td { background: #fafbfc; }
.etiqueta { width: 200px; font-weight: 600; color: #33373c; }
.wrap { overflow-wrap: anywhere; }
.num { text-align: right; white-space: nowrap; }
.revisar { background: #fdf3c7; border: 1px solid #d9a400; color: #6b5200; border-radius: 10px; padding: 1px 8px; font-size: 12px; margin-left: 6px; white-space: nowrap; }
.error { background: #fdecea; border-left: 4px solid #c0392b; padding: 10px 14px; border-radius: 4px; }
.conteo { color: #4a4f55; font-size: 14px; margin: 0 0 10px 0; }
footer { max-width: 1100px; margin: 0 auto; padding: 0 16px 24px 16px; color: #6a7076; font-size: 13px; }
@media print { body { background: #ffffff; } section { box-shadow: none; } .chip { display: none; } }
'@

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<!DOCTYPE html>')
    [void]$sb.AppendLine('<html lang="es">')
    [void]$sb.AppendLine('<head>')
    [void]$sb.AppendLine('<meta charset="utf-8">')
    [void]$sb.AppendLine('<meta name="viewport" content="width=device-width, initial-scale=1">')
    [void]$sb.AppendLine('<title>windows-audit - Informe del sistema</title>')
    [void]$sb.AppendLine('<style>')
    [void]$sb.AppendLine($css)
    [void]$sb.AppendLine('</style>')
    [void]$sb.AppendLine('</head>')
    [void]$sb.AppendLine('<body>')
    [void]$sb.AppendLine('<header>')
    [void]$sb.AppendLine('<h1>windows-audit</h1>')
    [void]$sb.AppendLine('<p class="sub">Reporte de solo lectura del sistema: inicio, servicios y programas.</p>')
    [void]$sb.AppendLine("<p class=""meta"">Version $(Convertir-Html $Version) &middot; Generado el $(Convertir-Html ($Generado.ToString('yyyy-MM-dd HH:mm:ss')))</p>")
    [void]$sb.AppendLine("<p><a class=""chip"" href=""#resumen"">$chipResumen</a> <a class=""chip"" href=""#inicio"">$(Convertir-Html $chipInicio)</a> <a class=""chip"" href=""#servicios"">$(Convertir-Html $chipServicios)</a> <a class=""chip"" href=""#programas"">$(Convertir-Html $chipProgramas)</a></p>")
    [void]$sb.AppendLine('<p class="aviso">Este informe contiene nombres de usuario, equipo y programas instalados. Leelo antes de compartirlo: por ejemplo, borra tu nombre de usuario antes de pegarlo en un foro.</p>')
    [void]$sb.AppendLine('</header>')
    [void]$sb.AppendLine('<main>')

    # Resumen
    [void]$sb.AppendLine('<section id="resumen">')
    [void]$sb.AppendLine('<h2>Resumen</h2>')
    if ($ErrorResumen) {
        [void]$sb.AppendLine("<p class=""error"">No se pudo leer esta seccion: $(Convertir-Html $ErrorResumen)</p>")
    } else {
        [void]$sb.AppendLine('<table><tbody>')
        $filas = @(
            @('Windows', $Resumen.Windows),
            @('Equipo', $Resumen.Equipo),
            @('Usuario', $Resumen.Usuario),
            @('CPU', $Resumen.CPU),
            @('RAM', "$($Resumen.RAMTotalGB) GB total, $($Resumen.RAMLibreGB) GB libre"),
            @('Ultimo arranque', "$($Resumen.UltimoArranque) (encendido hace $($Resumen.TiempoEncendido))")
        )
        foreach ($fila in $filas) {
            [void]$sb.AppendLine("<tr><td class=""etiqueta"">$(Convertir-Html $fila[0])</td><td>$(Convertir-Html $fila[1])</td></tr>")
        }
        foreach ($disco in $Resumen.Discos) {
            $tam = [math]::Round($disco.Size / 1073741824, 1)
            $libre = [math]::Round($disco.FreeSpace / 1073741824, 1)
            [void]$sb.AppendLine("<tr><td class=""etiqueta"">Disco $(Convertir-Html $disco.DeviceID)</td><td>$tam GB total, $libre GB libre</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }
    [void]$sb.AppendLine('</section>')

    # Inicio
    [void]$sb.AppendLine('<section id="inicio">')
    if ($ErrorInicio) {
        [void]$sb.AppendLine('<h2>Inicio</h2>')
        [void]$sb.AppendLine("<p class=""error"">No se pudo leer esta seccion: $(Convertir-Html $ErrorInicio)</p>")
    } else {
        [void]$sb.AppendLine("<h2>Inicio ($($Inicio.Count))</h2>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre</th><th>Comando o destino</th><th>Origen</th></tr></thead><tbody>')
        foreach ($item in $Inicio) {
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $item.Nombre)</td><td class=""wrap"">$(Convertir-Html $item.Comando)</td><td>$(Convertir-Html $item.Origen)</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }
    [void]$sb.AppendLine('</section>')

    # Servicios
    [void]$sb.AppendLine('<section id="servicios">')
    if ($ErrorServicios) {
        [void]$sb.AppendLine('<h2>Servicios</h2>')
        [void]$sb.AppendLine("<p class=""error"">No se pudo leer esta seccion: $(Convertir-Html $ErrorServicios)</p>")
    } else {
        $corriendo = @($Servicios | Where-Object { $_.State -eq 'Running' }).Count
        $autoDetenidos = @($Servicios | Where-Object { $_.StartMode -eq 'Auto' -and $_.State -ne 'Running' }).Count
        [void]$sb.AppendLine("<h2>Servicios ($($Servicios.Count))</h2>")
        [void]$sb.AppendLine("<p class=""conteo"">$corriendo corriendo &middot; $autoDetenidos automaticos pero detenidos (marcados como <span class=""revisar"">revisar</span>)</p>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre para mostrar</th><th>Nombre interno</th><th>Estado</th><th>Tipo de inicio</th><th>Cuenta</th></tr></thead><tbody>')
        foreach ($item in $Servicios) {
            $marca = ''
            if ($item.StartMode -eq 'Auto' -and $item.State -ne 'Running') { $marca = ' <span class="revisar">revisar</span>' }
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $item.DisplayName)</td><td>$(Convertir-Html $item.Name)</td><td>$(Convertir-Html $item.State)$marca</td><td>$(Convertir-Html $item.StartMode)</td><td>$(Convertir-Html $item.StartName)</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }
    [void]$sb.AppendLine('</section>')

    # Programas
    [void]$sb.AppendLine('<section id="programas">')
    if ($ErrorProgramas) {
        [void]$sb.AppendLine('<h2>Programas</h2>')
        [void]$sb.AppendLine("<p class=""error"">No se pudo leer esta seccion: $(Convertir-Html $ErrorProgramas)</p>")
    } else {
        [void]$sb.AppendLine("<h2>Programas ($($Programas.Count))</h2>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre</th><th>Editor</th><th>Version</th><th>Instalado</th><th class="num">Tamano (MB)</th></tr></thead><tbody>')
        foreach ($item in $Programas) {
            $tamTxt = ''
            if ($null -ne $item.TamMB) { $tamTxt = "$($item.TamMB)" }
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $item.Nombre)</td><td>$(Convertir-Html $item.Publisher)</td><td>$(Convertir-Html $item.Version)</td><td>$(Convertir-Html (Formatear-FechaInstalacion $item.Fecha))</td><td class=""num"">$tamTxt</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }
    [void]$sb.AppendLine('</section>')

    [void]$sb.AppendLine('</main>')
    [void]$sb.AppendLine("<footer>windows-audit $(Convertir-Html $Version) &middot; Solo lectura: este informe no modifico nada del sistema. Generado localmente, sin conexion.</footer>")
    [void]$sb.AppendLine('</body>')
    [void]$sb.AppendLine('</html>')

    return $sb.ToString()
}

# ---------------- Programa principal ----------------

$baseDir = $PSScriptRoot
if (-not $baseDir) { $baseDir = (Get-Location).Path }

$reloj = Get-Date
Write-Host "windows-audit $VersionPrograma"
Write-Host "Reporte de solo lectura (no modifica nada, sin administrador)"

# Recoleccion: cada seccion aislada; si una falla, el resto sigue.
$resumen = $null;    $errorResumen = ''
$inicio = @();       $errorInicio = ''
$servicios = @();    $errorServicios = ''
$programas = @();    $errorProgramas = ''

try { $resumen = Get-Resumen } catch { $errorResumen = $_.Exception.Message }
try { $inicio = @(Get-Inicio) } catch { $errorInicio = $_.Exception.Message }
try { $servicios = @(Get-Servicios) } catch { $errorServicios = $_.Exception.Message }
try { $programas = @(Get-Programas) } catch { $errorProgramas = $_.Exception.Message }

# Resumen por consola (conteos + 3 ejemplos, como en la Fase 1)
if ($errorResumen) {
    Write-Host "`n=== RESUMEN: no se pudo leer ($errorResumen) ===" -ForegroundColor Yellow
} else {
    Write-Host "`n=== RESUMEN ==="
    Write-Host "  Windows:          $($resumen.Windows)"
    Write-Host "  Equipo:           $($resumen.Equipo)"
    Write-Host "  Usuario:          $($resumen.Usuario)"
    Write-Host "  CPU:              $($resumen.CPU)"
    Write-Host "  RAM:              $($resumen.RAMTotalGB) GB total, $($resumen.RAMLibreGB) GB libre"
    Write-Host "  Ultimo arranque:  $($resumen.UltimoArranque) (encendido hace $($resumen.TiempoEncendido))"
    foreach ($disco in $resumen.Discos) {
        $tam = [math]::Round($disco.Size / 1073741824, 1)
        $libre = [math]::Round($disco.FreeSpace / 1073741824, 1)
        Write-Host "  Disco $($disco.DeviceID)        $tam GB total, $libre GB libre"
    }
}

if ($errorInicio) {
    Write-Host "`n=== INICIO: no se pudo leer ($errorInicio) ===" -ForegroundColor Yellow
} else {
    Write-Host "`n=== INICIO ($($inicio.Count) elementos) ==="
    foreach ($item in ($inicio | Select-Object -First 3)) {
        Write-Host "  - $($item.Nombre) -> $($item.Comando) [$($item.Origen)]"
    }
}

if ($errorServicios) {
    Write-Host "`n=== SERVICIOS: no se pudo leer ($errorServicios) ===" -ForegroundColor Yellow
} else {
    $corriendo = @($servicios | Where-Object { $_.State -eq 'Running' }).Count
    $autoDetenidos = @($servicios | Where-Object { $_.StartMode -eq 'Auto' -and $_.State -ne 'Running' }).Count
    Write-Host "`n=== SERVICIOS ($($servicios.Count) en total, $corriendo corriendo, $autoDetenidos automaticos detenidos) ==="
    foreach ($item in ($servicios | Select-Object -First 3)) {
        Write-Host "  - $($item.DisplayName) [$($item.State), inicio $($item.StartMode)]"
    }
}

if ($errorProgramas) {
    Write-Host "`n=== PROGRAMAS: no se pudo leer ($errorProgramas) ===" -ForegroundColor Yellow
} else {
    Write-Host "`n=== PROGRAMAS ($($programas.Count) instalados) ==="
    foreach ($item in ($programas | Select-Object -First 3)) {
        Write-Host "  - $($item.Nombre) ($($item.Publisher), v$($item.Version))"
    }
}

# Informe HTML (salvo modo SoloConsola)
if (-not $SoloConsola) {
    try {
        $html = New-InformeHtml -Resumen $resumen -ErrorResumen $errorResumen `
            -Inicio $inicio -ErrorInicio $errorInicio `
            -Servicios $servicios -ErrorServicios $errorServicios `
            -Programas $programas -ErrorProgramas $errorProgramas `
            -Version $VersionPrograma -Generado $reloj

        $carpetaInforme = Join-Path $baseDir 'Informe'
        New-Item -ItemType Directory -Path $carpetaInforme -Force | Out-Null
        $nombreArchivo = 'windows-audit-' + (Get-Date -Format 'yyyy-MM-dd-HHmmss') + '.html'
        $rutaInforme = Join-Path $carpetaInforme $nombreArchivo
        $html | Set-Content -Path $rutaInforme -Encoding utf8

        Write-Host "`nInforme generado: $rutaInforme"

        if (-not $NoAbrir) {
            try { Start-Process -FilePath $rutaInforme }
            catch { Write-Host "No se pudo abrir el navegador automaticamente: $($_.Exception.Message)" -ForegroundColor Yellow }
        }
    } catch {
        Write-Host "`nNo se pudo generar el informe: $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

$segundos = [math]::Round(((Get-Date) - $reloj).TotalSeconds, 1)
if ($SoloConsola) {
    Write-Host "`nListo en $segundos segundos. Modo SoloConsola: sin informe HTML."
} else {
    Write-Host "Listo en $segundos segundos."
}
