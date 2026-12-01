using HotelTramonto.VerificacionSql;

try
{
    string raiz = OfflineChecks.Raiz();
    int verificadas = OfflineChecks.Validar(raiz);
    Console.WriteLine($"Comprobaciones sin SQL: {verificadas} aprobadas.");
    if (args.SequenceEqual(new[] { "--self-test" })) return 0;
    bool completo = args.Length >= 1 && args[0] is "--correcciones" or "--correcciones-ui";
    if (args is ["--consumos"] || (completo && args.Length is 1 or 2))
    {
        bool visual = args[0] is "--consumos" or "--correcciones-ui";
        if (visual)
        {
            string privada = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "HotelTramonto", "Pruebas", "conexion.local.json");
            string origen = File.Exists(privada) ? privada : Path.Combine(raiz, "configuracion", "conexion.pruebas.ejemplo.json");
            // Solo afecta a este proceso. El ejecutor valida el origen antes de restaurar la copia.
            Environment.SetEnvironmentVariable("HOTELTRAMONTO_CONFIG", origen, EnvironmentVariableTarget.Process);
        }
        string respaldo = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
            @"Microsoft SQL Server\MSSQL17.SQLEXPRESS\MSSQL\Backup", "HotelTramontoDB_Pruebas_PostCategoria_Pre56_2026-11-16.bak");
        args = [visual ? "--backup-ocupacion-ui" : "--backup-ocupacion", args.Length == 2 ? args[1] : respaldo];
    }
    if (args.Length != 2 || args[0] is not ("--backup" or "--backup-ciclo" or "--backup-ciclo-ui" or "--backup-saldos" or "--backup-saldos-ui" or "--backup-ocupacion" or "--backup-ocupacion-ui"))
    {
        Console.Error.WriteLine("Uso: dotnet run --project tests/HotelTramonto.VerificacionSql -- --backup \"C:\\Respaldos\\HotelTramontoDB_Pruebas.bak\"");
        Console.Error.WriteLine("--backup-ciclo ejecuta 36 casos y limpia; --backup-ciclo-ui pausa para Windows Forms antes de limpiar.");
        Console.Error.WriteLine("--backup-saldos agrega el paso 11 y el caso 37 de grilla y detalle. --backup-saldos-ui permite abrir Windows Forms.");
        Console.Error.WriteLine("--backup-ocupacion agrega el paso 12 y ejecuta 39 casos. --backup-ocupacion-ui permite revisar el formulario.");
        Console.Error.WriteLine("--consumos inicia las 39 pruebas y la revisión visual con el respaldo Pre56 local.");
        Console.Error.WriteLine("--correcciones [respaldo] ejecuta los 42 casos en la copia. --correcciones-ui agrega la revisión visual.");
        Console.Error.WriteLine("No se ejecutó SQL. --self-test solo realiza comprobaciones locales.");
        return 2;
    }
    return new Ejecutor(raiz, Path.GetFullPath(args[1]), cicloReserva: args[0] != "--backup",
        pausaUi: args[0] is "--backup-ciclo-ui" or "--backup-saldos-ui" or "--backup-ocupacion-ui",
        saldos: args[0] is "--backup-saldos" or "--backup-saldos-ui" or "--backup-ocupacion" or "--backup-ocupacion-ui",
        ocupacion: args[0] is "--backup-ocupacion" or "--backup-ocupacion-ui", deshacer: completo).Ejecutar();
}
catch (Exception ex)
{
    Console.Error.WriteLine(ex.GetType().Name + ": " + ex.Message);
    return 1;
}
