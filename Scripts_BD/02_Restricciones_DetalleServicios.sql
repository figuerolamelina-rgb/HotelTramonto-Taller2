USE HotelTramontoDB;
GO

BEGIN TRY
    BEGIN TRANSACTION;

    -- 1. Garantizar la combinación de detalle y reserva.
    ALTER TABLE dbo.DetalleReservas
    ADD CONSTRAINT UQ_DetalleReservas_IdDetalleReserva_Reserva
    UNIQUE (id_detalle_reserva, id_reserva);

    -- 2. Hacer obligatoria la habitación asociada.
    ALTER TABLE dbo.DetalleServicios
    ALTER COLUMN id_detalle_reserva INT NOT NULL;

    -- 3. Validar que el detalle pertenezca a la misma reserva.
    ALTER TABLE dbo.DetalleServicios
    ADD CONSTRAINT FK_DetalleServicios_DetalleReservas
    FOREIGN KEY (id_detalle_reserva, id_reserva)
    REFERENCES dbo.DetalleReservas
        (id_detalle_reserva, id_reserva);

    -- 4. Crear índice para consultas por detalle de reserva.
    CREATE NONCLUSTERED INDEX IX_DetalleServicios_IdDetalleReserva
    ON dbo.DetalleServicios (id_detalle_reserva);

    COMMIT TRANSACTION;

    PRINT 'Restricciones creadas correctamente.';

END TRY
BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;
GO