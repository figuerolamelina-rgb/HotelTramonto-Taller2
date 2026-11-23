
CREATE OR ALTER PROCEDURE dbo.sp_DetalleServicio_Insertar
    @id_servicios INT,
    @id_reserva INT,
    @cantidad INT,
    @precio_unitario DECIMAL(10,2)
AS
BEGIN
    SET NOCOUNT ON;

    -- Validar que la reserva tenga un check-in activo
    IF NOT EXISTS (
        SELECT 1
        FROM dbo.Reservas
        WHERE id_reserva = @id_reserva
          AND estado = 'CHECKIN'
          AND fecha_checkout IS NULL
    )
    BEGIN
        THROW 50001,
              'No se pueden registrar consumos. La reserva no tiene un check-in activo.',
              1;
    END;

    -- Validar cantidad y precio
    IF @cantidad <= 0
    BEGIN
        THROW 50002,
              'La cantidad debe ser mayor que cero.',
              1;
    END;

    IF @precio_unitario <= 0
    BEGIN
        THROW 50003,
              'El precio unitario debe ser mayor que cero.',
              1;
    END;

    -- Registrar consumo
    INSERT INTO dbo.DetalleServicios
    (
        id_servicios,
        id_reserva,
        cantidad,
        precio_unitario
    )
    VALUES
    (
        @id_servicios,
        @id_reserva,
        @cantidad,
        @precio_unitario
    );
END;
