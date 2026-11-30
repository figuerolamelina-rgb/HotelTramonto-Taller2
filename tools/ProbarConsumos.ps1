#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$proyecto = Join-Path $repo 'tests\HotelTramonto.VerificacionSql\HotelTramonto.VerificacionSql.csproj'
$respaldo = Join-Path $env:ProgramFiles 'Microsoft SQL Server\MSSQL17.SQLEXPRESS\MSSQL\Backup\HotelTramontoDB_Pruebas_PostCategoria_Pre56_2026-11-16.bak'
if (-not (Test-Path -LiteralPath $proyecto -PathType Leaf)) {
    throw "No se encontró el proyecto de verificación en $repo."
}
if (-not (Test-Path -LiteralPath $respaldo -PathType Leaf)) {
    throw "No se encontró el respaldo en $respaldo."
}
$origen = Join-Path $env:LOCALAPPDATA 'HotelTramonto\Pruebas\conexion.local.json'
if (-not (Test-Path -LiteralPath $origen -PathType Leaf)) {
    $origen = Join-Path $repo 'configuracion\conexion.pruebas.ejemplo.json'
}
$config = Get-Content -LiteralPath $origen -Raw -Encoding UTF8 | ConvertFrom-Json
if ($config.Servidor -eq '.\SQLEXPRESS') {
    $config.Servidor = "$env:COMPUTERNAME\SQLEXPRESS"
}
$anterior = $env:HOTELTRAMONTO_CONFIG
$temporal = New-TemporaryFile
try {
    $config | ConvertTo-Json | Set-Content -LiteralPath $temporal.FullName -Encoding UTF8
    $env:HOTELTRAMONTO_CONFIG = $temporal.FullName
    & dotnet run --project $proyecto -- --backup-ocupacion-ui $respaldo
    $codigo = $LASTEXITCODE
}
finally {
    $env:HOTELTRAMONTO_CONFIG = $anterior
    Remove-Item -LiteralPath $temporal.FullName
}
exit $codigo
