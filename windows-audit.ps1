# windows-audit - v0.2.0
# Reporte de solo lectura: inicio, servicios y programas.
# Solo usa comandos de lectura (Get-*). Unica escritura: el informe en Informe\.
# No pide administrador. Compatible con Windows PowerShell 5.1.

param(
    [switch]$NoAbrir,     # genera el informe pero no abre el navegador (para pruebas)
    [switch]$SoloConsola, # imprime por consola y no genera informe
    [switch]$Json,        # ademas del HTML, guarda el informe en JSON (para comparar despues)
    [switch]$Anonimizar,  # reemplaza usuario y equipo por USUARIO/EQUIPO en todo (consola, HTML y JSON)
    [string[]]$Comparar   # 1 ruta: compara el sistema actual contra ese JSON. 2 rutas separadas por coma (sin espacio): -Comparar antes.json,despues.json
)

$VersionPrograma = '0.2.0'
$script:NombreUsuarioReal = $env:USERNAME
$script:NombreEquipoReal = $env:COMPUTERNAME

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
    # Se proyecta a objetos propios: las instancias CIM son de solo lectura
    # y el modo -Anonimizar necesita poder modificar los textos.
    $copias = @($servicios | ForEach-Object {
        [PSCustomObject]@{
            DisplayName = "$($_.DisplayName)"; Name = "$($_.Name)"
            State = "$($_.State)"; StartMode = "$($_.StartMode)"; StartName = "$($_.StartName)"
        }
    })
    return @($copias | Sort-Object DisplayName)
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
        [string]$Version, [datetime]$Generado,
        $Cambios, [string]$TituloAntes, [string]$TituloDespues
    )

    $chipResumen = 'Resumen'
    $chipInicio = if ($ErrorInicio) { 'Inicio: sin datos' } else { "Inicio ($($Inicio.Count))" }
    $chipServicios = if ($ErrorServicios) { 'Servicios: sin datos' } else { "Servicios ($($Servicios.Count))" }
    $chipProgramas = if ($ErrorProgramas) { 'Programas: sin datos' } else { "Programas ($($Programas.Count))" }
    $chipCambios = if ($Cambios) { 'Cambios' } else { $null }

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
h3 { font-size: 16px; margin: 18px 0 8px 0; }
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
    $htmlChips = "<a class=""chip"" href=""#resumen"">$chipResumen</a> "
    if ($chipCambios) { $htmlChips += "<a class=""chip"" href=""#cambios"">Cambios</a> " }
    $htmlChips += "<a class=""chip"" href=""#inicio"">$(Convertir-Html $chipInicio)</a> "
    $htmlChips += "<a class=""chip"" href=""#servicios"">$(Convertir-Html $chipServicios)</a> "
    $htmlChips += "<a class=""chip"" href=""#programas"">$(Convertir-Html $chipProgramas)</a>"
    [void]$sb.AppendLine("<p>$htmlChips</p>")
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

    # Cambios (solo cuando se compara contra otro informe)
    if ($Cambios) {
        [void]$sb.AppendLine((New-SeccionCambiosHtml -Cambios $Cambios -TituloAntes $TituloAntes -TituloDespues $TituloDespues))
    }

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

# ---------------- JSON, comparacion y anonimizado (v0.2) ----------------

function Get-ListaSegura {
    param($Valor)
    if ($null -eq $Valor) { return @() }
    return @($Valor)
}

function New-InformeJson {
    param(
        $Resumen, [string]$ErrorResumen,
        $Inicio, [string]$ErrorInicio,
        $Servicios, [string]$ErrorServicios,
        $Programas, [string]$ErrorProgramas,
        [string]$Version, [datetime]$Generado
    )

    $resumenJson = $null
    if (-not $ErrorResumen -and $Resumen) {
        $discosJson = @()
        foreach ($disco in @($Resumen.Discos)) {
            $discosJson += [PSCustomObject][ordered]@{
                unidad  = "$($disco.DeviceID)"
                totalGB = [math]::Round($disco.Size / 1073741824, 1)
                libreGB = [math]::Round($disco.FreeSpace / 1073741824, 1)
            }
        }
        $resumenJson = [PSCustomObject][ordered]@{
            windows         = "$($Resumen.Windows)"
            equipo          = "$($Resumen.Equipo)"
            usuario         = "$($Resumen.Usuario)"
            cpu             = "$($Resumen.CPU)"
            ramTotalGB      = $Resumen.RAMTotalGB
            ramLibreGB      = $Resumen.RAMLibreGB
            ultimoArranque  = "$($Resumen.UltimoArranque)"
            tiempoEncendido = "$($Resumen.TiempoEncendido)"
            discos          = @($discosJson)
        }
    }

    $inicioJson = @()
    foreach ($item in @($Inicio)) {
        $inicioJson += [PSCustomObject][ordered]@{ nombre = "$($item.Nombre)"; comando = "$($item.Comando)"; origen = "$($item.Origen)" }
    }
    $serviciosJson = @()
    foreach ($item in @($Servicios)) {
        $serviciosJson += [PSCustomObject][ordered]@{
            nombreParaMostrar = "$($item.DisplayName)"; nombreInterno = "$($item.Name)"
            estado = "$($item.State)"; tipoInicio = "$($item.StartMode)"; cuenta = "$($item.StartName)"
        }
    }
    $programasJson = @()
    foreach ($item in @($Programas)) {
        $programasJson += [PSCustomObject][ordered]@{
            nombre = "$($item.Nombre)"; editor = "$($item.Publisher)"; version = "$($item.Version)"
            instalado = (Formatear-FechaInstalacion "$($item.Fecha)"); tamanoMB = $item.TamMB
        }
    }

    return [PSCustomObject][ordered]@{
        herramienta = 'windows-audit'
        version     = $Version
        generado    = $Generado.ToString('yyyy-MM-ddTHH:mm:ss')
        resumen     = $resumenJson
        errores     = [PSCustomObject][ordered]@{
            resumen = $ErrorResumen; inicio = $ErrorInicio
            servicios = $ErrorServicios; programas = $ErrorProgramas
        }
        inicio    = @($inicioJson)
        servicios = @($serviciosJson)
        programas = @($programasJson)
    }
}

function Leer-InformeJson {
    param([string]$Ruta)
    if (-not (Test-Path -LiteralPath $Ruta)) { throw "No existe el archivo: $Ruta" }
    $raw = Get-Content -Raw -Encoding utf8 -LiteralPath $Ruta -ErrorAction Stop
    $obj = $raw | ConvertFrom-Json
    if ($null -eq $obj -or $obj.herramienta -ne 'windows-audit') {
        throw "El archivo no es un informe JSON de windows-audit: $Ruta"
    }
    return $obj
}

function Comparar-Informes {
    param($Antes, $Despues)

    $res = [PSCustomObject]@{
        InicioAgregados = @(); InicioQuitados = @()
        ServiciosAgregados = @(); ServiciosQuitados = @(); ServiciosCambiados = @()
        ProgramasAgregados = @(); ProgramasQuitados = @(); ProgramasActualizados = @()
    }

    # Inicio: clave nombre+comando+origen
    $aMap = @{}; $bMap = @{}
    foreach ($i in (Get-ListaSegura $Antes.inicio)) { $aMap[(("$($i.nombre)|$($i.comando)|$($i.origen)").ToLowerInvariant())] = $i }
    foreach ($i in (Get-ListaSegura $Despues.inicio)) { $bMap[(("$($i.nombre)|$($i.comando)|$($i.origen)").ToLowerInvariant())] = $i }
    $res.InicioAgregados = @($bMap.Keys | Where-Object { -not $aMap.ContainsKey($_) } | ForEach-Object { $bMap[$_] } | Sort-Object nombre)
    $res.InicioQuitados = @($aMap.Keys | Where-Object { -not $bMap.ContainsKey($_) } | ForEach-Object { $aMap[$_] } | Sort-Object nombre)

    # Servicios: clave nombre interno; cambios de estado y de tipo de inicio
    $aMap = @{}; $bMap = @{}
    foreach ($s in (Get-ListaSegura $Antes.servicios)) { $aMap[(("$($s.nombreInterno)").ToLowerInvariant())] = $s }
    foreach ($s in (Get-ListaSegura $Despues.servicios)) { $bMap[(("$($s.nombreInterno)").ToLowerInvariant())] = $s }
    $res.ServiciosAgregados = @($bMap.Keys | Where-Object { -not $aMap.ContainsKey($_) } | ForEach-Object { $bMap[$_] } | Sort-Object nombreInterno)
    $res.ServiciosQuitados = @($aMap.Keys | Where-Object { -not $bMap.ContainsKey($_) } | ForEach-Object { $aMap[$_] } | Sort-Object nombreInterno)
    $cambiados = @()
    foreach ($k in $bMap.Keys) {
        if (-not $aMap.ContainsKey($k)) { continue }
        $detalles = @()
        if ($aMap[$k].estado -ne $bMap[$k].estado) { $detalles += "Estado: $($aMap[$k].estado) -> $($bMap[$k].estado)" }
        if ($aMap[$k].tipoInicio -ne $bMap[$k].tipoInicio) { $detalles += "Tipo de inicio: $($aMap[$k].tipoInicio) -> $($bMap[$k].tipoInicio)" }
        if ($detalles.Count -gt 0) {
            $cambiados += [PSCustomObject]@{
                nombreParaMostrar = "$($bMap[$k].nombreParaMostrar)"
                nombreInterno = "$($bMap[$k].nombreInterno)"
                detalle = ($detalles -join '; ')
            }
        }
    }
    $res.ServiciosCambiados = @($cambiados | Sort-Object nombreInterno)

    # Programas: agregados/quitados por nombre+editor+version; actualizados por nombre+editor
    $aPorNP = @{}; $bPorNP = @{}; $aSet = @{}; $bSet = @{}
    foreach ($p in (Get-ListaSegura $Antes.programas)) {
        $aPorNP[(("$($p.nombre)|$($p.editor)").ToLowerInvariant())] = $p
        $aSet[(("$($p.nombre)|$($p.editor)|$($p.version)").ToLowerInvariant())] = $p
    }
    foreach ($p in (Get-ListaSegura $Despues.programas)) {
        $bPorNP[(("$($p.nombre)|$($p.editor)").ToLowerInvariant())] = $p
        $bSet[(("$($p.nombre)|$($p.editor)|$($p.version)").ToLowerInvariant())] = $p
    }
    $actualizados = @(); $clavesActualizadas = @{}
    foreach ($k in $bPorNP.Keys) {
        if (-not $aPorNP.ContainsKey($k)) { continue }
        if ($aPorNP[$k].version -ne $bPorNP[$k].version) {
            $actualizados += [PSCustomObject]@{
                nombre = "$($bPorNP[$k].nombre)"; editor = "$($bPorNP[$k].editor)"
                antes = "$($aPorNP[$k].version)"; despues = "$($bPorNP[$k].version)"
            }
            $clavesActualizadas[$k] = $true
        }
    }
    $res.ProgramasActualizados = @($actualizados | Sort-Object nombre)
    $agregados = @()
    foreach ($k in $bSet.Keys) {
        $np = (("$($bSet[$k].nombre)|$($bSet[$k].editor)").ToLowerInvariant())
        if (-not $aSet.ContainsKey($k) -and -not $clavesActualizadas.ContainsKey($np)) { $agregados += $bSet[$k] }
    }
    $res.ProgramasAgregados = @($agregados | Sort-Object nombre)
    $quitados = @()
    foreach ($k in $aSet.Keys) {
        $np = (("$($aSet[$k].nombre)|$($aSet[$k].editor)").ToLowerInvariant())
        if (-not $bSet.ContainsKey($k) -and -not $clavesActualizadas.ContainsKey($np)) { $quitados += $aSet[$k] }
    }
    $res.ProgramasQuitados = @($quitados | Sort-Object nombre)

    return $res
}

function Convertir-JsonAInterno {
    param($Json)

    $errResumen = ''; $errInicio = ''; $errServicios = ''; $errProgramas = ''
    if ($Json.errores) {
        if ($Json.errores.resumen) { $errResumen = "$($Json.errores.resumen)" }
        if ($Json.errores.inicio) { $errInicio = "$($Json.errores.inicio)" }
        if ($Json.errores.servicios) { $errServicios = "$($Json.errores.servicios)" }
        if ($Json.errores.programas) { $errProgramas = "$($Json.errores.programas)" }
    }

    $resumenInterno = $null
    if ($Json.resumen) {
        $discos = @()
        foreach ($d in (Get-ListaSegura $Json.resumen.discos)) {
            $tamGB = 0.0; $libreGB = 0.0
            if ($null -ne $d.totalGB) { $tamGB = [double]$d.totalGB }
            if ($null -ne $d.libreGB) { $libreGB = [double]$d.libreGB }
            $discos += [PSCustomObject]@{
                DeviceID = "$($d.unidad)"
                Size = [long]($tamGB * 1073741824); FreeSpace = [long]($libreGB * 1073741824)
            }
        }
        $resumenInterno = [PSCustomObject]@{
            Windows = "$($Json.resumen.windows)"; Equipo = "$($Json.resumen.equipo)"; Usuario = "$($Json.resumen.usuario)"
            CPU = "$($Json.resumen.cpu)"; RAMTotalGB = $Json.resumen.ramTotalGB; RAMLibreGB = $Json.resumen.ramLibreGB
            UltimoArranque = "$($Json.resumen.ultimoArranque)"; TiempoEncendido = "$($Json.resumen.tiempoEncendido)"
            Discos = @($discos)
        }
    }

    $inicioInterno = @()
    foreach ($i in (Get-ListaSegura $Json.inicio)) {
        $inicioInterno += [PSCustomObject]@{ Nombre = "$($i.nombre)"; Comando = "$($i.comando)"; Origen = "$($i.origen)" }
    }
    $serviciosInterno = @()
    foreach ($s in (Get-ListaSegura $Json.servicios)) {
        $serviciosInterno += [PSCustomObject]@{
            DisplayName = "$($s.nombreParaMostrar)"; Name = "$($s.nombreInterno)"
            State = "$($s.estado)"; StartMode = "$($s.tipoInicio)"; StartName = "$($s.cuenta)"
        }
    }
    $programasInterno = @()
    foreach ($p in (Get-ListaSegura $Json.programas)) {
        $programasInterno += [PSCustomObject]@{
            Nombre = "$($p.nombre)"; Publisher = "$($p.editor)"; Version = "$($p.version)"
            Fecha = "$($p.instalado)"; TamMB = $p.tamanoMB
        }
    }

    return [PSCustomObject]@{
        Resumen = $resumenInterno; ErrorResumen = $errResumen
        Inicio = @($inicioInterno); ErrorInicio = $errInicio
        Servicios = @($serviciosInterno); ErrorServicios = $errServicios
        Programas = @($programasInterno); ErrorProgramas = $errProgramas
    }
}

function Redactar-Texto {
    param([AllowNull()][string]$Texto)
    if ([string]::IsNullOrEmpty($Texto)) { return $Texto }
    $salida = $Texto
    if ($script:NombreUsuarioReal) { $salida = $salida -replace [regex]::Escape($script:NombreUsuarioReal), 'USUARIO' }
    if ($script:NombreEquipoReal) { $salida = $salida -replace [regex]::Escape($script:NombreEquipoReal), 'EQUIPO' }
    return $salida
}

function Aplicar-Anonimizado {
    param($Resumen, $Inicio, $Servicios, $Programas)
    if ($Resumen) {
        $Resumen.Usuario = 'USUARIO'; $Resumen.Equipo = 'EQUIPO'
        $Resumen.Windows = Redactar-Texto "$($Resumen.Windows)"
        $Resumen.CPU = Redactar-Texto "$($Resumen.CPU)"
    }
    foreach ($i in (Get-ListaSegura $Inicio)) {
        $i.Nombre = Redactar-Texto "$($i.Nombre)"; $i.Comando = Redactar-Texto "$($i.Comando)"
    }
    foreach ($s in (Get-ListaSegura $Servicios)) {
        $s.DisplayName = Redactar-Texto "$($s.DisplayName)"; $s.Name = Redactar-Texto "$($s.Name)"; $s.StartName = Redactar-Texto "$($s.StartName)"
    }
    foreach ($p in (Get-ListaSegura $Programas)) {
        $p.Nombre = Redactar-Texto "$($p.Nombre)"; $p.Publisher = Redactar-Texto "$($p.Publisher)"
    }
}

function New-SeccionCambiosHtml {
    param($Cambios, [string]$TituloAntes, [string]$TituloDespues)

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<section id="cambios">')
    [void]$sb.AppendLine('<h2>Cambios</h2>')
    [void]$sb.AppendLine("<p class=""conteo"">Comparando <strong>$(Convertir-Html $TituloAntes)</strong> contra <strong>$(Convertir-Html $TituloDespues)</strong>: Programas: $($Cambios.ProgramasAgregados.Count) nuevos, $($Cambios.ProgramasQuitados.Count) quitados, $($Cambios.ProgramasActualizados.Count) actualizados &middot; Inicio: $($Cambios.InicioAgregados.Count) nuevos, $($Cambios.InicioQuitados.Count) quitados &middot; Servicios: $($Cambios.ServiciosAgregados.Count) nuevos, $($Cambios.ServiciosQuitados.Count) quitados, $($Cambios.ServiciosCambiados.Count) con cambios</p>")

    $total = $Cambios.ProgramasAgregados.Count + $Cambios.ProgramasQuitados.Count + $Cambios.ProgramasActualizados.Count +
             $Cambios.InicioAgregados.Count + $Cambios.InicioQuitados.Count +
             $Cambios.ServiciosAgregados.Count + $Cambios.ServiciosQuitados.Count + $Cambios.ServiciosCambiados.Count

    if ($total -eq 0) {
        [void]$sb.AppendLine('<p>Sin diferencias en inicio, servicios ni programas.</p>')
        [void]$sb.AppendLine('</section>')
        return $sb.ToString()
    }

    if ($Cambios.ProgramasAgregados.Count -gt 0) {
        [void]$sb.AppendLine("<h3>Programas nuevos ($($Cambios.ProgramasAgregados.Count))</h3>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre</th><th>Editor</th><th>Version</th></tr></thead><tbody>')
        foreach ($p in $Cambios.ProgramasAgregados) {
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $p.nombre)</td><td>$(Convertir-Html $p.editor)</td><td>$(Convertir-Html $p.version)</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }
    if ($Cambios.ProgramasQuitados.Count -gt 0) {
        [void]$sb.AppendLine("<h3>Programas quitados ($($Cambios.ProgramasQuitados.Count))</h3>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre</th><th>Editor</th><th>Version</th></tr></thead><tbody>')
        foreach ($p in $Cambios.ProgramasQuitados) {
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $p.nombre)</td><td>$(Convertir-Html $p.editor)</td><td>$(Convertir-Html $p.version)</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }
    if ($Cambios.ProgramasActualizados.Count -gt 0) {
        [void]$sb.AppendLine("<h3>Programas actualizados ($($Cambios.ProgramasActualizados.Count))</h3>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre</th><th>Editor</th><th>Cambio de version</th></tr></thead><tbody>')
        foreach ($p in $Cambios.ProgramasActualizados) {
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $p.nombre)</td><td>$(Convertir-Html $p.editor)</td><td>$(Convertir-Html "$($p.antes) -> $($p.despues)")</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }

    if ($Cambios.InicioAgregados.Count -gt 0) {
        [void]$sb.AppendLine("<h3>Inicio nuevo ($($Cambios.InicioAgregados.Count))</h3>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre</th><th>Comando o destino</th><th>Origen</th></tr></thead><tbody>')
        foreach ($i in $Cambios.InicioAgregados) {
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $i.nombre)</td><td class=""wrap"">$(Convertir-Html $i.comando)</td><td>$(Convertir-Html $i.origen)</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }
    if ($Cambios.InicioQuitados.Count -gt 0) {
        [void]$sb.AppendLine("<h3>Inicio quitado ($($Cambios.InicioQuitados.Count))</h3>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre</th><th>Comando o destino</th><th>Origen</th></tr></thead><tbody>')
        foreach ($i in $Cambios.InicioQuitados) {
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $i.nombre)</td><td class=""wrap"">$(Convertir-Html $i.comando)</td><td>$(Convertir-Html $i.origen)</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }

    if ($Cambios.ServiciosAgregados.Count -gt 0) {
        [void]$sb.AppendLine("<h3>Servicios nuevos ($($Cambios.ServiciosAgregados.Count))</h3>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre para mostrar</th><th>Nombre interno</th><th>Estado</th><th>Tipo de inicio</th></tr></thead><tbody>')
        foreach ($s in $Cambios.ServiciosAgregados) {
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $s.nombreParaMostrar)</td><td>$(Convertir-Html $s.nombreInterno)</td><td>$(Convertir-Html $s.estado)</td><td>$(Convertir-Html $s.tipoInicio)</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }
    if ($Cambios.ServiciosQuitados.Count -gt 0) {
        [void]$sb.AppendLine("<h3>Servicios quitados ($($Cambios.ServiciosQuitados.Count))</h3>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre para mostrar</th><th>Nombre interno</th><th>Estado</th><th>Tipo de inicio</th></tr></thead><tbody>')
        foreach ($s in $Cambios.ServiciosQuitados) {
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $s.nombreParaMostrar)</td><td>$(Convertir-Html $s.nombreInterno)</td><td>$(Convertir-Html $s.estado)</td><td>$(Convertir-Html $s.tipoInicio)</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }
    if ($Cambios.ServiciosCambiados.Count -gt 0) {
        [void]$sb.AppendLine("<h3>Servicios con cambios ($($Cambios.ServiciosCambiados.Count))</h3>")
        [void]$sb.AppendLine('<table><thead><tr><th>Nombre para mostrar</th><th>Detalle</th></tr></thead><tbody>')
        foreach ($s in $Cambios.ServiciosCambiados) {
            [void]$sb.AppendLine("<tr><td>$(Convertir-Html $s.nombreParaMostrar)</td><td>$(Convertir-Html $s.detalle)</td></tr>")
        }
        [void]$sb.AppendLine('</tbody></table>')
    }

    [void]$sb.AppendLine('</section>')
    return $sb.ToString()
}

function Show-CambiosConsola {
    param($Cambios, [string]$TituloAntes, [string]$TituloDespues)

    Write-Host "`n=== CAMBIOS ($TituloAntes -> $TituloDespues) ==="
    Write-Host "  Programas: $($Cambios.ProgramasAgregados.Count) nuevos, $($Cambios.ProgramasQuitados.Count) quitados, $($Cambios.ProgramasActualizados.Count) actualizados | Inicio: $($Cambios.InicioAgregados.Count) nuevos, $($Cambios.InicioQuitados.Count) quitados | Servicios: $($Cambios.ServiciosAgregados.Count) nuevos, $($Cambios.ServiciosQuitados.Count) quitados, $($Cambios.ServiciosCambiados.Count) con cambios"

    $total = $Cambios.ProgramasAgregados.Count + $Cambios.ProgramasQuitados.Count + $Cambios.ProgramasActualizados.Count +
             $Cambios.InicioAgregados.Count + $Cambios.InicioQuitados.Count +
             $Cambios.ServiciosAgregados.Count + $Cambios.ServiciosQuitados.Count + $Cambios.ServiciosCambiados.Count
    if ($total -eq 0) {
        Write-Host "  Sin diferencias en inicio, servicios ni programas."
        return
    }

    $listar = {
        param($Items, $Formato)
        $n = 0
        $totalItems = @($Items).Count
        foreach ($it in @($Items)) {
            if ($n -ge 10) { break }
            Write-Host (& $Formato $it)
            $n++
        }
        if ($totalItems -gt $n) { Write-Host "   ... y $($totalItems - $n) mas (detalle completo en el informe HTML)" }
    }

    if ($Cambios.ProgramasAgregados.Count -gt 0) { Write-Host "  Programas nuevos:"; & $listar $Cambios.ProgramasAgregados { param($p) "   + $($p.nombre) ($($p.editor), v$($p.version))" } }
    if ($Cambios.ProgramasQuitados.Count -gt 0) { Write-Host "  Programas quitados:"; & $listar $Cambios.ProgramasQuitados { param($p) "   - $($p.nombre) ($($p.editor), v$($p.version))" } }
    if ($Cambios.ProgramasActualizados.Count -gt 0) { Write-Host "  Programas actualizados:"; & $listar $Cambios.ProgramasActualizados { param($p) "   ~ $($p.nombre): $($p.antes) -> $($p.despues)" } }
    if ($Cambios.InicioAgregados.Count -gt 0) { Write-Host "  Inicio nuevo:"; & $listar $Cambios.InicioAgregados { param($i) "   + $($i.nombre) [$($i.origen)]" } }
    if ($Cambios.InicioQuitados.Count -gt 0) { Write-Host "  Inicio quitado:"; & $listar $Cambios.InicioQuitados { param($i) "   - $($i.nombre) [$($i.origen)]" } }
    if ($Cambios.ServiciosAgregados.Count -gt 0) { Write-Host "  Servicios nuevos:"; & $listar $Cambios.ServiciosAgregados { param($s) "   + $($s.nombreParaMostrar) [$($s.estado), inicio $($s.tipoInicio)]" } }
    if ($Cambios.ServiciosQuitados.Count -gt 0) { Write-Host "  Servicios quitados:"; & $listar $Cambios.ServiciosQuitados { param($s) "   - $($s.nombreParaMostrar) [$($s.estado), inicio $($s.tipoInicio)]" } }
    if ($Cambios.ServiciosCambiados.Count -gt 0) { Write-Host "  Servicios con cambios:"; & $listar $Cambios.ServiciosCambiados { param($s) "   ~ $($s.nombreParaMostrar): $($s.detalle)" } }
}

# ---------------- Programa principal ----------------

$baseDir = $PSScriptRoot
if (-not $baseDir) { $baseDir = (Get-Location).Path }

$reloj = Get-Date
Write-Host "windows-audit $VersionPrograma"
Write-Host "Reporte de solo lectura (no modifica nada, sin administrador)"

# Modo comparacion entre dos archivos guardados (no lee el sistema actual)
# PowerShell liga el array segun como se invoque (consola interactiva vs -File):
# se normaliza aceptando la forma documentada "-Comparar antes.json,despues.json" (sin espacio).
if ($Comparar.Count -ge 1) {
    $Comparar = @($Comparar | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}
$cambios = $null
$previoJson = $null
$tituloAntes = ''
$tituloDespues = ''
if ($Comparar.Count -gt 2) {
    Write-Host "Uso: -Comparar <informe.json>  |  -Comparar <antes.json>,<despues.json> (sin espacio tras la coma)" -ForegroundColor Yellow
    return
}
if ($Comparar.Count -eq 2) {
    try {
        $antesJson = Leer-InformeJson $Comparar[0]
        $despuesJson = Leer-InformeJson $Comparar[1]
    } catch {
        Write-Host "No se pudieron leer los informes a comparar: $($_.Exception.Message)" -ForegroundColor Yellow
        return
    }
    $tituloAntes = Split-Path $Comparar[0] -Leaf
    $tituloDespues = Split-Path $Comparar[1] -Leaf
    $cambios = Comparar-Informes $antesJson $despuesJson
    Show-CambiosConsola -Cambios $cambios -TituloAntes $tituloAntes -TituloDespues $tituloDespues

    if (-not $SoloConsola) {
        try {
            $interno = Convertir-JsonAInterno $despuesJson
            $html = New-InformeHtml -Resumen $interno.Resumen -ErrorResumen $interno.ErrorResumen `
                -Inicio $interno.Inicio -ErrorInicio $interno.ErrorInicio `
                -Servicios $interno.Servicios -ErrorServicios $interno.ErrorServicios `
                -Programas $interno.Programas -ErrorProgramas $interno.ErrorProgramas `
                -Version $VersionPrograma -Generado $reloj `
                -Cambios $cambios -TituloAntes $tituloAntes -TituloDespues $tituloDespues
            $carpetaInforme = Join-Path $baseDir 'Informe'
            New-Item -ItemType Directory -Path $carpetaInforme -Force | Out-Null
            $rutaInforme = Join-Path $carpetaInforme ('windows-audit-comparar-' + (Get-Date -Format 'yyyy-MM-dd-HHmmss') + '.html')
            $html | Set-Content -Path $rutaInforme -Encoding utf8
            Write-Host "`nInforme de comparacion generado: $rutaInforme"
            if (-not $NoAbrir) {
                try { Start-Process -FilePath $rutaInforme }
                catch { Write-Host "No se pudo abrir el navegador automaticamente: $($_.Exception.Message)" -ForegroundColor Yellow }
            }
        } catch {
            Write-Host "`nNo se pudo generar el informe de comparacion: $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
    $segundos = [math]::Round(((Get-Date) - $reloj).TotalSeconds, 1)
    Write-Host "`nListo en $segundos segundos."
    return
}
if ($Comparar.Count -eq 1) {
    try {
        $previoJson = Leer-InformeJson $Comparar[0]
        $tituloAntes = Split-Path $Comparar[0] -Leaf
        $tituloDespues = 'Informe actual'
    } catch {
        Write-Host "No se pudo leer el informe previo: $($_.Exception.Message)" -ForegroundColor Yellow
        return
    }
}

# Recoleccion: cada seccion aislada; si una falla, el resto sigue.
$resumen = $null;    $errorResumen = ''
$inicio = @();       $errorInicio = ''
$servicios = @();    $errorServicios = ''
$programas = @();    $errorProgramas = ''

try { $resumen = Get-Resumen } catch { $errorResumen = $_.Exception.Message }
try { $inicio = @(Get-Inicio) } catch { $errorInicio = $_.Exception.Message }
try { $servicios = @(Get-Servicios) } catch { $errorServicios = $_.Exception.Message }
try { $programas = @(Get-Programas) } catch { $errorProgramas = $_.Exception.Message }

if ($Anonimizar) {
    Aplicar-Anonimizado -Resumen $resumen -Inicio $inicio -Servicios $servicios -Programas $programas
    Write-Host "`nModo anonimizado: usuario y equipo reemplazados por USUARIO y EQUIPO."
}

$objetoJson = New-InformeJson -Resumen $resumen -ErrorResumen $errorResumen `
    -Inicio $inicio -ErrorInicio $errorInicio `
    -Servicios $servicios -ErrorServicios $errorServicios `
    -Programas $programas -ErrorProgramas $errorProgramas `
    -Version $VersionPrograma -Generado $reloj

if ($previoJson) { $cambios = Comparar-Informes $previoJson $objetoJson }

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

if ($cambios) {
    Show-CambiosConsola -Cambios $cambios -TituloAntes $tituloAntes -TituloDespues $tituloDespues
}

# Informe HTML (salvo modo SoloConsola)
if (-not $SoloConsola) {
    try {
        $html = New-InformeHtml -Resumen $resumen -ErrorResumen $errorResumen `
            -Inicio $inicio -ErrorInicio $errorInicio `
            -Servicios $servicios -ErrorServicios $errorServicios `
            -Programas $programas -ErrorProgramas $errorProgramas `
            -Version $VersionPrograma -Generado $reloj `
            -Cambios $cambios -TituloAntes $tituloAntes -TituloDespues $tituloDespues

        $carpetaInforme = Join-Path $baseDir 'Informe'
        New-Item -ItemType Directory -Path $carpetaInforme -Force | Out-Null
        $nombreBase = 'windows-audit-' + (Get-Date -Format 'yyyy-MM-dd-HHmmss')
        $rutaInforme = Join-Path $carpetaInforme ($nombreBase + '.html')
        $html | Set-Content -Path $rutaInforme -Encoding utf8

        Write-Host "`nInforme generado: $rutaInforme"

        if ($Json -or $Comparar.Count -eq 1) {
            $rutaJson = Join-Path $carpetaInforme ($nombreBase + '.json')
            ($objetoJson | ConvertTo-Json -Depth 6) | Set-Content -Path $rutaJson -Encoding utf8
            Write-Host "JSON generado: $rutaJson"
        }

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
