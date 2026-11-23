
USE HotelTramontoDB;
GO

CREATE OR ALTER PROCEDURE dbo.sp_DetalleServicio_Insertar
    @id_servicios INT,
    @id_reserva INT,
    @id_detalle_reserva INT,
    @cantidad INT,
    @precio_unitario DECIMAL(10,2)
AS
BEGIN
    SET NOCOUNT ON;

    -- Validar que la reserva tenga check-in activo
    -- y que la habitación pertenezca a esa reserva.
    IF NOT EXISTS (
        SELECT 1
        FROM dbo.Reservas R
        INNER JOIN dbo.DetalleReservas DR
            ON R.id_reserva = DR.id_reserva
        WHERE R.id_reserva = @id_reserva
          AND DR.id_detalle_reserva = @id_detalle_reserva
          AND R.estado = 'CHECKIN'
          AND R.fecha_checkout IS NULL
    )
    BEGIN
        THROW 50001,
              'No se pueden registrar consumos. La reserva no tiene un check-in activo o la habitación no pertenece a esa reserva.',
              1;
    END;

    -- Validar cantidad
    IF @cantidad <= 0
    BEGIN
        THROW 50002,
              'La cantidad debe ser mayor que cero.',
              1;
    END;

    -- Validar precio
    IF @precio_unitario <= 0
    BEGIN
        THROW 50003,
              'El precio unitario debe ser mayor que cero.',
              1;
    END;

    -- Registrar consumo asociado a la habitación
    INSERT INTO dbo.DetalleServicios
    (
        id_servicios,
        id_reserva,
        id_detalle_reserva,
        cantidad,
        precio_unitario
    )
    VALUES
    (
        @id_servicios,
        @id_reserva,
        @id_detalle_reserva,
        @cantidad,
        @precio_unitario
    );
END;
GO
