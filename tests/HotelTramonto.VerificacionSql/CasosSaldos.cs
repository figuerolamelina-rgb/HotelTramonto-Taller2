using System.Data;

namespace HotelTramonto.VerificacionSql;

public sealed partial class CasosSql
{
    internal void SaldosGrillaYDetalle()
    {
        // Reserva y habitaciones creadas exclusivamente para este caso en la copia.
        Sql.Ejecutar(db, "UPDATE dbo.Reservas SET total=100.50 WHERE id_reserva=@p0", reserva);
        CompararSaldos(100.50m, 0m);
        Consumir(cantidad: 2);
        Consumir(h: habitaciones[1]);
        Sql.Ejecutar(db, "UPDATE dbo.Servicios SET precio=30 WHERE id_servicio=@p0", servicio);
        // Representar estados financieros históricos sin depender de que el flujo de
        // cobro permita emitir devoluciones o cobrar hoy por importes parciales.
        Sql.Ejecutar(db, """
            INSERT dbo.Pagos(id_reserva,id_usuario,monto,metodo_pago,estado,tipo_pago) VALUES
                (@p0,@p1,25.00,'EFECTIVO','APROBADO','PAGO_INICIAL'),
                (@p0,@p1,10.50,'EFECTIVO','APROBADO','SALDO_ALOJAMIENTO'),
                (@p0,@p1,12.75,'EFECTIVO','APROBADO','SERVICIOS_ADICIONALES'),
                (@p0,@p1,17.00,'EFECTIVO','PENDIENTE','SALDO_ALOJAMIENTO'),
                (@p0,@p1,18.00,'EFECTIVO','RECHAZADO','SERVICIOS_ADICIONALES');
            """, reserva, usuario);
        CompararSaldos(65.00m, 63.75m);
        Sql.Ejecutar(db, """
            UPDATE dbo.Pagos SET estado='REEMBOLSADO' WHERE id_reserva=@p0
                AND estado='APROBADO' AND tipo_pago IN ('SALDO_ALOJAMIENTO','SERVICIOS_ADICIONALES');
            """, reserva);
        CompararSaldos(75.50m, 76.50m);
        Error(50020, () => Sql.Tabla(db, "EXEC dbo.sp_Reserva_ConsultarSaldo @p0", -1));
    }

    private void CompararSaldos(decimal alojamiento, decimal servicios)
    {
        var detalle = Sql.Tabla(db, "EXEC dbo.sp_Reserva_ConsultarSaldo @p0", reserva).Rows.Cast<DataRow>().Single();
        Exigir((int)detalle["id_reserva"] == reserva && (decimal)detalle["saldo_alojamiento"] == alojamiento &&
            (decimal)detalle["saldo_servicios"] == servicios && (decimal)detalle["total_pendiente"] == alojamiento + servicios,
            "El detalle difiere del saldo esperado de la reserva de prueba.");

        void VerificarListado(DataTable tabla, string listado)
        {
            var fila = tabla.Rows.Cast<DataRow>().Single(r => (int)r["id_reserva"] == reserva);
            Exigir((decimal)fila["saldo_alojamiento"] == alojamiento && (decimal)fila["saldo_servicios"] == servicios,
                listado + " difiere de Consultar saldo.");
        }
        VerificarListado(Sql.Tabla(db, "EXEC dbo.sp_Reserva_Listar"), "Listado general");
        VerificarListado(Sql.Tabla(db, "EXEC dbo.sp_Reserva_ListarPorEstado @p0", "CHECKIN"), "Listado por estado");
        VerificarListado(Sql.Tabla(db, "EXEC dbo.sp_Reserva_ListarPorFechas '20990102','20990102'"), "Listado por fechas");
        VerificarListado(Sql.Tabla(db, "EXEC dbo.sp_Reserva_ListarPorHuesped @p0", huesped), "Listado por huésped");
    }
}
