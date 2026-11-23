
USE HotelTramontoDB;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Habitacion_ListarConReservaCheckIn
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        DR.id_detalle_reserva,
        H.id_habitacion,
        H.numero,
        H.piso,
        R.id_reserva,
        HU.nombre AS nombre_huesped,
        HU.apellido AS apellido_huesped
    FROM dbo.Habitaciones H
    INNER JOIN dbo.DetalleReservas DR
        ON H.id_habitacion = DR.id_habitacion
    INNER JOIN dbo.Reservas R
        ON DR.id_reserva = R.id_reserva
    INNER JOIN dbo.Huespedes HU
        ON R.id_huesped = HU.id_huesped
    WHERE R.estado = 'CHECKIN'
      AND H.activo = 1
      AND R.fecha_checkout IS NULL
    ORDER BY H.numero;
END;
GO
