using System.Data;
using Microsoft.Data.SqlClient;

namespace HotelTramonto.VerificacionSql;

public sealed partial class CasosSql
{
    private DataRow HabitacionListada(int id)
    {
        var listado = Sql.Tabla(db, "EXEC dbo.sp_Habitacion_Listar");
        return listado.Rows.Cast<DataRow>().Single(h => h.Field<int>("id_habitacion") == id);
    }

    private static void ModificarHabitacion(SqlConnection conexion, DataRow habitacion, int piso, string estado)
    {
        Sql.Ejecutar(conexion, "EXEC dbo.sp_Habitacion_Modificar @p0,@p1,@p2,@p3,@p4",
            habitacion["id_habitacion"], habitacion["tipo_habitacion"], piso, habitacion["numero"], estado);
    }

    internal void EstadoHabitacionOcupada()
    {
        // La reserva del fixture tiene dos habitaciones DISPONIBLE con CHECKIN abierto.
        foreach (int id in habitaciones.Take(2))
        {
            var h = HabitacionListada(id);
            Exigir(h.Field<bool>("estado_bloqueado") && h.Field<string>("estado") == "DISPONIBLE");
            ModificarHabitacion(db, h, 2, "DISPONIBLE");
            Error(52107, () => ModificarHabitacion(db, h, 3, "MANTENIMIENTO"));
            var despues = HabitacionListada(id);
            Exigir(despues.Field<string>("estado") == "DISPONIBLE" && despues.Field<int>("piso") == 2);
        }

        // Un estado de catálogo OCUPADA también protege una habitación sin reserva.
        var libre = HabitacionListada(habitaciones[2]);
        Exigir(!libre.Field<bool>("estado_bloqueado"));
        ModificarHabitacion(db, libre, 1, "MANTENIMIENTO");
        ModificarHabitacion(db, libre, 1, "OCUPADA");
        Exigir(HabitacionListada(habitaciones[2]).Field<bool>("estado_bloqueado"));
        Error(52107, () => ModificarHabitacion(db, libre, 2, "DISPONIBLE"));
        ModificarHabitacion(db, libre, 3, "OCUPADA");
        Exigir(HabitacionListada(habitaciones[2]).Field<int>("piso") == 3);

        int otra = Reserva("CHECKIN", 1);
        Sql.Ejecutar(db, "EXEC dbo.sp_Reserva_CheckOut @p0", reserva);
        Exigir(HabitacionListada(habitaciones[0]).Field<bool>("estado_bloqueado"));
        var cerrada = HabitacionListada(habitaciones[1]);
        Exigir(!cerrada.Field<bool>("estado_bloqueado"));
        ModificarHabitacion(db, cerrada, 2, "MANTENIMIENTO");
        Exigir(HabitacionListada(habitaciones[1]).Field<string>("estado") == "MANTENIMIENTO");
        Sql.Ejecutar(db, "EXEC dbo.sp_Reserva_CheckOut @p0", otra);
        Exigir(!HabitacionListada(habitaciones[0]).Field<bool>("estado_bloqueado"));
    }

    internal void CambioEstadoContraCheckIn()
    {
        int id = habitaciones[2];
        int futura = Reserva("CONFIRMADA", 0);
        Sql.Ejecutar(db, "INSERT dbo.DetalleReservas(id_reserva,id_habitacion,precio_noche,cantidad_personas) VALUES(@p0,@p1,1,1)", futura, id);
        var previa = HabitacionListada(id);
        Exigir(!previa.Field<bool>("estado_bloqueado"));

        using var editor = copia.Abrir();
        Sql.Ejecutar(editor, "SET LOCK_TIMEOUT 1000");
        using (var entrada = db.BeginTransaction())
        {
            using var confirmar = Sql.Comando(db, "UPDATE dbo.Reservas SET estado='CHECKIN',fecha_checkin=GETDATE() WHERE id_reserva=@p0", futura);
            confirmar.Transaction = entrada;
            confirmar.ExecuteNonQuery();
            // SQL 1222 demuestra que la edición esperó por la reserva sin confirmar.
            Error(1222, () => ModificarHabitacion(editor, previa, 4, "MANTENIMIENTO"));
            entrada.Commit();
        }
        Error(52107, () => ModificarHabitacion(editor, previa, 4, "MANTENIMIENTO"));
        Exigir(Convert.ToInt32(Sql.Escalar(editor, "SELECT @@TRANCOUNT")) == 0);
        var actual = HabitacionListada(id);
        Exigir(actual.Field<bool>("estado_bloqueado") && actual.Field<string>("estado") == "DISPONIBLE" && actual.IsNull("piso"));
    }
}
