using HotelTramonto.VerificacionSql;

try
{
    string raiz = OfflineChecks.Raiz();
    int verificadas = OfflineChecks.Validar(raiz);
    Console.WriteLine($"Comprobaciones sin SQL: {verificadas} aprobadas.");
    if (args.SequenceEqual(new[] { "--self-test" })) return 0;
    if (args.Length != 2 || args[0] is not ("--backup" or "--backup-ciclo" or "--backup-ciclo-ui" or "--backup-saldos" or "--backup-saldos-ui"))
    {
        Console.Error.WriteLine("Uso: dotnet run --project tests/HotelTramonto.VerificacionSql -- --backup \"C:\\Respaldos\\HotelTramontoDB_Pruebas.bak\"");
        Console.Error.WriteLine("--backup-ciclo ejecuta 36 casos y limpia; --backup-ciclo-ui pausa para Windows Forms antes de limpiar.");
        Console.Error.WriteLine("--backup-saldos agrega el paso 11 y el caso 37 de grilla y detalle. --backup-saldos-ui permite abrir Windows Forms.");
        Console.Error.WriteLine("No se ejecutó SQL. --self-test solo realiza comprobaciones locales.");
        return 2;
    }
    return new Ejecutor(raiz, Path.GetFullPath(args[1]), cicloReserva: args[0] != "--backup",
        pausaUi: args[0] is "--backup-ciclo-ui" or "--backup-saldos-ui",
        saldos: args[0] is "--backup-saldos" or "--backup-saldos-ui").Ejecutar();
}
catch (Exception ex)
{
    Console.Error.WriteLine(ex.GetType().Name + ": " + ex.Message);
    return 1;
}
