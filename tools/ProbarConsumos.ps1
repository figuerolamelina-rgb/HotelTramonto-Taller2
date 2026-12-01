#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$proyecto = Join-Path $repo 'tests/HotelTramonto.VerificacionSql/HotelTramonto.VerificacionSql.csproj'
& dotnet run --project $proyecto -- --consumos
exit $LASTEXITCODE
