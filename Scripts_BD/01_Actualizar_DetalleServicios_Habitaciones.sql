USE HotelTramontoDB;
GO

-- 1. Agregar la columna para identificar
-- la habitación correspondiente al consumo.
ALTER TABLE dbo.DetalleServicios
ADD id_detalle_reserva INT NULL;
GO

-- 2. Asociar los consumos existentes
-- con su detalle de reserva.
UPDATE DS
SET DS.id_detalle_reserva = DR.id_detalle_reserva
FROM dbo.DetalleServicios DS
INNER JOIN dbo.DetalleReservas DR
    ON DS.id_reserva = DR.id_reserva;
GO

-- 3. Verificar los registros asociados.
SELECT
    COUNT(*) AS total_consumos,
    COUNT(id_detalle_reserva) AS consumos_asociados,
    COUNT(*) - COUNT(id_detalle_reserva) AS consumos_sin_asociar
FROM dbo.DetalleServicios;
GO