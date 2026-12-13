using System.Data;

namespace HotelTramonto.VerificacionSql;

public sealed partial class CasosSql
{
    private const string Deshacer = "EXEC dbo.sp_Reserva_DeshacerCheckIn @p0";

    internal void DeshacerConservaPagosYHabitacion()
    {
        var t = Temporal("SENA_50");
        General(monto: t.Monto, tipo: "PAGO_INICIAL", temporal: t.Id);
        int r = Confirmar(t.Id);
        Sql.Ejecutar(db, "EXEC dbo.sp_Pago_RegistrarSaldoAlojamiento @p0,@p1,'EFECTIVO',@p2", r, usuario, Guid.NewGuid());
        // Situación previa que debe conservarse aunque se revierta el check-in.
        ModificarHabitacion(db, HabitacionListada(habitaciones[2]), 1, "OCUPADA");
        Sql.Ejecutar(db, "EXEC dbo.sp_Reserva_CheckIn @p0", r);
        string Pagos() => (string)Sql.Escalar(db, """
            SELECT (SELECT * FROM dbo.Pagos WHERE id_reserva=@p0 ORDER BY id_pago FOR JSON PATH, INCLUDE_NULL_VALUES)
            """, r)!;
        string pagos = Pagos();
        var resultado = Sql.Tabla(db, Deshacer, r).Rows.Cast<DataRow>().Single();
        Exigir(resultado.Field<int>("id_reserva") == r && resultado.Field<string>("estado") == "CONFIRMADA"
            && resultado.IsNull("fecha_checkin") && resultado.IsNull("fecha_checkout"));
        Exigir(Convert.ToInt32(Sql.Escalar(db, """
            SELECT COUNT(*) FROM dbo.Reservas r JOIN dbo.DetalleReservas d ON d.id_reserva=r.id_reserva
            JOIN dbo.Habitaciones h ON h.id_habitacion=d.id_habitacion
            WHERE r.id_reserva=@p0 AND r.estado='CONFIRMADA' AND r.fecha_checkin IS NULL
              AND r.fecha_checkout IS NULL AND h.id_habitacion=@p1 AND h.estado='OCUPADA'
            """, r, habitaciones[2])) == 1);
        Exigir(pagos != "[]" && pagos == Pagos(), "Se modificaron los pagos de la reserva.");
        Error(50041, () => Sql.Ejecutar(db, Deshacer, r));
        Sql.Ejecutar(db, "EXEC dbo.sp_Reserva_CheckIn @p0", r);
    }

    internal void DeshacerRechazaCierreYConsumos()
    {
        Error(50040, () => Sql.Ejecutar(db, Deshacer, -1));
        foreach (string estado in new[] { "CONFIRMADA", "CANCELADA", "FINALIZADA" })
            Error(50041, () => Sql.Ejecutar(db, Deshacer, Reserva(estado, 1)));

        int cerrada = Reserva("CHECKIN", 1);
        Sql.Ejecutar(db, "UPDATE dbo.Reservas SET fecha_checkout=GETDATE() WHERE id_reserva=@p0", cerrada);
        Error(50042, () => Sql.Ejecutar(db, Deshacer, cerrada));

        Consumir();
        Pagar(); // Pagar el servicio no borra el consumo.
        Error(50043, () => Sql.Ejecutar(db, Deshacer, reserva));
        Exigir(Totales() == (25.50m, 25.50m));
        Exigir(Convert.ToInt32(Sql.Escalar(db, """
            SELECT COUNT(*) FROM dbo.Reservas WHERE estado='CHECKIN' AND
                ((id_reserva=@p0 AND fecha_checkout IS NOT NULL) OR (id_reserva=@p1 AND fecha_checkout IS NULL))
            """, cerrada, reserva)) == 2);
        Exigir(Convert.ToInt32(Sql.Escalar(db, "SELECT @@TRANCOUNT")) == 0);
    }

    internal void DeshacerContraConsumo()
    {
        var codigos = Paralelo(c => Sql.Ejecutar(c, Deshacer, reserva), c => Consumir(c));
        var fila = Sql.Tabla(db, """
            SELECT estado, (SELECT COUNT(*) FROM dbo.DetalleServicios WHERE id_reserva=@p0) AS consumos
            FROM dbo.Reservas WHERE id_reserva=@p0
            """, reserva).Rows[0];
        bool deshecha = fila.Field<string>("estado") == "CONFIRMADA";
        Exigir(deshecha
            ? codigos.SequenceEqual(new[] { 0, 51315 }) && fila.Field<int>("consumos") == 0
            : fila.Field<string>("estado") == "CHECKIN" && codigos.SequenceEqual(new[] { 50043, 0 }) && fila.Field<int>("consumos") == 1,
            "La reversión y el consumo no respetaron el orden del bloqueo de la reserva.");
    }
}
