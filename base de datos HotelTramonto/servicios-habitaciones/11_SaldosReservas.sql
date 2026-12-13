-- Contratos de lectura para la grilla y el detalle de una reserva.
IF DB_NAME() COLLATE Latin1_General_100_BIN2 <> N'HotelTramontoDB_Pruebas'
    THROW 52000, 'Destino de saldos no autorizado.', 1;
IF COALESCE(CONVERT(nvarchar(128), SERVERPROPERTY('MachineName')), N'') <> N'LAPTOP-5TSJJUP8'
    OR COALESCE(CONVERT(nvarchar(128), SERVERPROPERTY('InstanceName')), N'') <> N'SQLEXPRESS'
    THROW 52001, 'Instancia no autorizada.', 1;
IF @@TRANCOUNT <> 0 THROW 52002, 'Ejecutar sin transaccion externa.', 1;
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;

-- SHA-256 UTF-16LE desde el nombre, con finales LF, de los originales
-- versionados, los tres listados de Iara (1f9d482) y el detalle previo (d771754).
DECLARE @modulos TABLE (
    orden int PRIMARY KEY, nombre sysname, tipo varchar(2), cuerpo nvarchar(max),
    original binary(32), alternativa binary(32)
);
INSERT @modulos VALUES (1, N'vw_Reserva_GestionConSaldos', 'V', N'
AS
WITH pagos_aprobados AS (
    SELECT id_reserva,
           SUM(CASE WHEN tipo_pago IN (''PAGO_INICIAL'', ''SALDO_ALOJAMIENTO'') THEN monto ELSE 0 END) AS alojamiento,
           SUM(CASE WHEN tipo_pago = ''SERVICIOS_ADICIONALES'' THEN monto ELSE 0 END) AS servicios
    FROM dbo.Pagos
    WHERE estado = ''APROBADO'' AND id_reserva IS NOT NULL
    GROUP BY id_reserva
), consumos AS (
    SELECT id_reserva, SUM(cantidad * precio_unitario) AS importe
    FROM dbo.DetalleServicios
    GROUP BY id_reserva
), cuartos AS (
    SELECT d.id_reserva, STRING_AGG(CONVERT(nvarchar(max), h.numero), N'', '')
           WITHIN GROUP (ORDER BY h.numero, h.id_habitacion) AS habitaciones
    FROM dbo.DetalleReservas d
    JOIN dbo.Habitaciones h ON h.id_habitacion = d.id_habitacion
    GROUP BY d.id_reserva
), importes AS (
    SELECT r.id_reserva, r.id_huesped, h.nombre AS nombre_huesped, h.apellido AS apellido_huesped,
           r.id_usuario, u.nombre AS nombre_usuario, u.apellido AS apellido_usuario,
           r.fecha_entrada, r.fecha_salida, r.estado, r.total, r.observaciones,
           r.fecha_creacion, r.fecha_checkin, r.fecha_checkout,
           COALESCE(q.habitaciones, N''Sin asignar'') AS habitaciones,
           CAST(COALESCE(p.alojamiento, 0) AS decimal(19,2)) AS pagado_alojamiento,
           CAST(COALESCE(c.importe, 0) AS decimal(19,2)) AS total_servicios,
           CAST(COALESCE(p.servicios, 0) AS decimal(19,2)) AS pagado_servicios
    FROM dbo.Reservas r
    LEFT JOIN dbo.Huespedes h ON h.id_huesped = r.id_huesped
    LEFT JOIN dbo.Usuarios u ON u.id_usuario = r.id_usuario
    LEFT JOIN cuartos q ON q.id_reserva = r.id_reserva
    LEFT JOIN pagos_aprobados p ON p.id_reserva = r.id_reserva
    LEFT JOIN consumos c ON c.id_reserva = r.id_reserva
)
SELECT *, total - pagado_alojamiento AS saldo_alojamiento,
          total_servicios - pagado_servicios AS saldo_servicios
FROM importes;', NULL, NULL);

DECLARE @columnas nvarchar(1000) = N'id_reserva, id_huesped, nombre_huesped, apellido_huesped,
        id_usuario, nombre_usuario, apellido_usuario, fecha_entrada, fecha_salida, estado, total,
        observaciones, fecha_creacion, fecha_checkin, fecha_checkout, habitaciones, saldo_alojamiento, saldo_servicios';
DECLARE @listar nvarchar(max) = N'
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ' + @columnas + N'
    FROM dbo.vw_Reserva_GestionConSaldos';
INSERT @modulos VALUES
(2, N'sp_Reserva_Listar', 'P', @listar + N'
    ORDER BY fecha_creacion DESC;
END;', 0xdb20d7c7a47eaa753dcc8ea1c842e1c60ef6738b27491f29769ccd21a24b31b1, 0x0ea6204025c680be1004781e4d96cc7b9a959140608f8783a78e5afa16eb721e),
(3, N'sp_Reserva_ListarPorEstado', 'P', N' @estado varchar(20)' + @listar + N'
    WHERE estado = @estado ORDER BY fecha_entrada;
END;', 0x85c30261bbcf4c55613898a047b238e5a2fc40b261459a212a2b36a0e3ab5782, 0x6c0b14409d2aa3274c7f9bfc83e66aea8aa0917fd6db8b26c8641a90e77307a0),
(4, N'sp_Reserva_ListarPorFechas', 'P', N' @fecha_desde date, @fecha_hasta date' + @listar + N'
    WHERE fecha_entrada <= @fecha_hasta AND fecha_salida >= @fecha_desde ORDER BY fecha_entrada;
END;', 0xd0acbaa76014d2e269d3a98e5b031cf0182ffa445036434da04e8f9750e2d649, 0xd564e2ea1831ad1e2e099bab2c2d1fd5b3db5ee3fa8d97c1c624ed8624e8d2f4),
(5, N'sp_Reserva_ListarPorHuesped', 'P', N' @id_huesped int
AS
BEGIN
    SET NOCOUNT ON;
    SELECT id_reserva, fecha_entrada, fecha_salida, estado, total, observaciones, fecha_creacion,
           fecha_checkin, fecha_checkout, saldo_alojamiento, saldo_servicios
    FROM dbo.vw_Reserva_GestionConSaldos WHERE id_huesped = @id_huesped ORDER BY fecha_creacion DESC;
END;', 0xf2c56973983454b7188dcb66dece45dc747649018454f0b5a20921081913c341, NULL),
(6, N'sp_Reserva_ConsultarSaldo', 'P', N' @id_reserva int
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @total_alojamiento decimal(10,2), @pagado_alojamiento decimal(19,2), @saldo_alojamiento decimal(20,2),
            @total_servicios decimal(19,2), @pagado_servicios decimal(19,2), @saldo_servicios decimal(20,2);
    SELECT @total_alojamiento = total, @pagado_alojamiento = pagado_alojamiento, @saldo_alojamiento = saldo_alojamiento,
           @total_servicios = total_servicios, @pagado_servicios = pagado_servicios, @saldo_servicios = saldo_servicios
    FROM dbo.vw_Reserva_GestionConSaldos WHERE id_reserva = @id_reserva;
    IF @@ROWCOUNT = 0 THROW 50020, ''La reserva no existe.'', 1;
    SELECT @id_reserva AS id_reserva, @total_alojamiento AS total_alojamiento,
           @pagado_alojamiento AS pagado_alojamiento, @saldo_alojamiento AS saldo_alojamiento,
           @total_servicios AS total_servicios, @pagado_servicios AS pagado_servicios, @saldo_servicios AS saldo_servicios,
           @saldo_alojamiento + @saldo_servicios AS total_pendiente;
END;', 0x7eed0a90b65e1ac2088e272a5948128c6328e19970cb2d634bb024ff1528bdce, 0x43501b55450563835f8af57bffbf3da6ae5caa827f3f20b4b25592431a17bf71);

BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @lock int;
    EXEC @lock = sys.sp_getapplock @Resource=N'HotelTramonto:instalar:saldos', @LockMode='Exclusive',
                                   @LockOwner='Transaction', @LockTimeout=10000;
    IF @lock < 0 THROW 52003, 'No se pudo bloquear la instalacion de saldos.', 1;
    DECLARE @orden int = 1, @nombre sysname, @tipo varchar(2), @palabra nvarchar(12), @id int,
            @cuerpo nvarchar(max), @actual nvarchar(max), @ddl nvarchar(max), @verbo nvarchar(max),
            @original binary(32), @alternativa binary(32), @firma binary(32), @instalada binary(32),
            @mensaje nvarchar(2048), @pos int, @blancos nvarchar(4) = N' ' + NCHAR(9) + NCHAR(10) + NCHAR(13);
    WHILE @orden <= (SELECT MAX(orden) FROM @modulos)
    BEGIN
        SELECT @nombre = nombre, @tipo = tipo, @cuerpo = cuerpo, @original = original, @alternativa = alternativa
        FROM @modulos WHERE orden = @orden;
        SET @palabra = CASE WHEN @tipo = 'V' THEN N'VIEW' ELSE N'PROCEDURE' END;
        SET @id = OBJECT_ID(N'dbo.' + @nombre);
        SET @firma = NULL;
        SET @instalada = HASHBYTES('SHA2_256', REPLACE(@nombre + @cuerpo, NCHAR(13) + NCHAR(10), NCHAR(10)));
        IF @id IS NOT NULL
        BEGIN
            SET @mensaje = N'dbo.' + @nombre + N': objeto incompatible, firmado o con definicion no reconocida.';
            IF OBJECT_ID(N'dbo.' + @nombre, @tipo) IS NULL OR OBJECT_DEFINITION(@id) IS NULL
               OR EXISTS (SELECT 1 FROM sys.crypt_properties WHERE class = 1 AND major_id = @id)
                THROW 52004, @mensaje, 1;
            SET @actual = TRIM(@blancos FROM REPLACE(OBJECT_DEFINITION(@id), NCHAR(13) + NCHAR(10), NCHAR(10)));
            WHILE LEFT(@actual, 2) = N'--' AND CHARINDEX(NCHAR(10), @actual) > 0
                SET @actual = TRIM(@blancos FROM SUBSTRING(@actual, CHARINDEX(NCHAR(10), @actual) + 1, DATALENGTH(@actual)));
            SET @pos = NULLIF(CHARINDEX(@palabra, @actual COLLATE Latin1_General_100_BIN2), 0);
            SET @verbo = TRANSLATE(SUBSTRING(@actual, 1, @pos - 1), NCHAR(9) + NCHAR(10) + NCHAR(13), N'   ');
            IF @pos IS NULL OR UNICODE(RIGHT(@verbo, 1)) <> 32 OR
               RTRIM(@verbo) COLLATE Latin1_General_100_BIN2 NOT IN (N'CREATE', N'ALTER', N'CREATE OR ALTER')
                THROW 52004, @mensaje, 1;
            SET @actual = TRIM(@blancos FROM SUBSTRING(@actual, @pos + LEN(@palabra), DATALENGTH(@actual)));
            IF LEFT(@actual, 6) COLLATE Latin1_General_100_BIN2 = N'[dbo].' SET @actual = STUFF(@actual, 1, 6, N'');
            ELSE IF LEFT(@actual, 4) COLLATE Latin1_General_100_BIN2 = N'dbo.' SET @actual = STUFF(@actual, 1, 4, N'');
            IF LEFT(@actual, LEN(@nombre) + 2) COLLATE Latin1_General_100_BIN2 = QUOTENAME(@nombre)
                SET @actual = STUFF(@actual, 1, LEN(@nombre) + 2, @nombre);
            SET @firma = HASHBYTES('SHA2_256', @actual);
            IF @firma <> @instalada AND (@original IS NULL OR @firma <> @original) AND (@alternativa IS NULL OR @firma <> @alternativa)
            BEGIN
                SET @mensaje += N' SHA-256 observado: ' + CONVERT(varchar(64), @firma, 2);
                THROW 52004, @mensaje, 1;
            END;
        END;
        IF @firma IS NULL OR @firma <> @instalada
        BEGIN
            SET @ddl = N'CREATE OR ALTER ' + @palabra + N' dbo.' + @nombre + @cuerpo;
            EXEC sys.sp_executesql @ddl;
        END;
        SET @orden += 1;
    END;
    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;
