-- Restricción de cambios de estado durante la ocupación.
IF DB_NAME() COLLATE Latin1_General_100_BIN2 <> N'HotelTramontoDB_Pruebas'
    THROW 52100, 'Destino de ocupacion no autorizado.', 1;
IF COALESCE(CONVERT(nvarchar(128), SERVERPROPERTY('MachineName')), N'') <> N'LAPTOP-5TSJJUP8'
    OR COALESCE(CONVERT(nvarchar(128), SERVERPROPERTY('InstanceName')), N'') <> N'SQLEXPRESS'
    THROW 52101, 'Instancia no autorizada.', 1;
IF @@TRANCOUNT <> 0 THROW 52102, 'Ejecutar sin transaccion externa.', 1;
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;

-- Originales de Procedimientos_Almacenados.sql. El listado también tiene el
-- formato validado en tools/Probar-LecturasSql.ps1, con el mismo filtro de activas.
DECLARE @modulos TABLE (
    orden int PRIMARY KEY, nombre sysname, tipo varchar(2), cuerpo nvarchar(max), original binary(32), alternativa binary(32)
);
INSERT @modulos VALUES (1, N'vw_Habitacion_Ocupacion', 'V', N'
AS
SELECT h.id_habitacion, h.tipo_habitacion, h.piso, h.numero, h.estado, h.activo,
       CAST(CASE WHEN h.estado IN (''OCUPADA'', ''OCUPADO'') OR EXISTS (
           SELECT 1
           FROM dbo.DetalleReservas d
           JOIN dbo.Reservas r ON r.id_reserva = d.id_reserva
           WHERE d.id_habitacion = h.id_habitacion AND r.estado = ''CHECKIN'' AND r.fecha_checkout IS NULL
       ) THEN 1 ELSE 0 END AS bit) AS estado_bloqueado
FROM dbo.Habitaciones h;', NULL, NULL);

INSERT @modulos VALUES (2, N'sp_Habitacion_Listar', 'P', N'
AS
BEGIN
    SET NOCOUNT ON;
    SELECT h.id_habitacion, h.tipo_habitacion, t.nombre AS tipo, h.piso, h.numero, h.estado, h.activo, h.estado_bloqueado
    FROM dbo.vw_Habitacion_Ocupacion h
    JOIN dbo.TiposHabitacion t ON t.id_tipoHabitacion = h.tipo_habitacion
    WHERE h.activo = 1
    ORDER BY h.numero;
END;', 0x34436e6dbea95e6906e6b1a34441a278d9d290546a397fa54f6199248ac64094, 0xf99c34dc95aa511b2a9058f83f41973111d1d68a4fb0b9bdaa03a58956d1cb75);

INSERT @modulos VALUES (3, N'sp_Habitacion_Modificar', 'P', N'
    @id_habitacion int,
    @tipo_habitacion int,
    @piso int = NULL,
    @numero varchar(10),
    @estado varchar(20)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @propia bit = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END, @anterior varchar(20);
    BEGIN TRY
        IF @propia = 1 BEGIN TRANSACTION;
        SELECT @anterior = h.estado FROM dbo.Habitaciones h WITH (UPDLOCK, HOLDLOCK)
        WHERE h.id_habitacion = @id_habitacion;
        IF @@ROWCOUNT = 0
            THROW 52105, ''sp_Habitacion_Modificar: la habitación no existe.'', 1;
        IF @estado IS NULL
            THROW 52106, ''sp_Habitacion_Modificar: indique el estado de la habitación.'', 1;
        IF @estado <> @anterior AND EXISTS (
            SELECT 1 FROM dbo.vw_Habitacion_Ocupacion WITH (HOLDLOCK)
            WHERE id_habitacion = @id_habitacion AND estado_bloqueado = 1
        )
            THROW 52107, ''sp_Habitacion_Modificar: la habitación está ocupada. No se puede cambiar su estado.'', 1;
        UPDATE dbo.Habitaciones
        SET tipo_habitacion = @tipo_habitacion, piso = @piso, numero = @numero,
            estado = CASE WHEN @estado = @anterior THEN @anterior ELSE @estado END
        WHERE id_habitacion = @id_habitacion;
        IF @propia = 1 COMMIT;
    END TRY
    BEGIN CATCH
        IF @propia = 1 AND XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;', 0xf7ecb1e8c1e8479eb018196575f87884eb2e2b5d54b4a552369d310b519de05e, NULL);

BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @lock int;
    EXEC @lock = sys.sp_getapplock @Resource=N'HotelTramonto:instalar:ocupacion', @LockMode='Exclusive',
                                   @LockOwner='Transaction', @LockTimeout=10000;
    IF @lock < 0 THROW 52103, 'No se pudo bloquear la instalacion de ocupacion.', 1;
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
                THROW 52104, @mensaje, 1;
            SET @actual = TRIM(@blancos FROM REPLACE(OBJECT_DEFINITION(@id), NCHAR(13) + NCHAR(10), NCHAR(10)));
            WHILE LEFT(@actual, 2) = N'--' AND CHARINDEX(NCHAR(10), @actual) > 0
                SET @actual = TRIM(@blancos FROM SUBSTRING(@actual, CHARINDEX(NCHAR(10), @actual) + 1, DATALENGTH(@actual)));
            SET @pos = NULLIF(CHARINDEX(@palabra, @actual COLLATE Latin1_General_100_BIN2), 0);
            SET @verbo = TRANSLATE(SUBSTRING(@actual, 1, @pos - 1), NCHAR(9) + NCHAR(10) + NCHAR(13), N'   ');
            IF @pos IS NULL OR UNICODE(RIGHT(@verbo, 1)) <> 32 OR
               RTRIM(@verbo) COLLATE Latin1_General_100_BIN2 NOT IN (N'CREATE', N'ALTER', N'CREATE OR ALTER')
                THROW 52104, @mensaje, 1;
            SET @actual = TRIM(@blancos FROM SUBSTRING(@actual, @pos + LEN(@palabra), DATALENGTH(@actual)));
            IF LEFT(@actual, 6) COLLATE Latin1_General_100_BIN2 = N'[dbo].' SET @actual = STUFF(@actual, 1, 6, N'');
            ELSE IF LEFT(@actual, 4) COLLATE Latin1_General_100_BIN2 = N'dbo.' SET @actual = STUFF(@actual, 1, 4, N'');
            IF LEFT(@actual, LEN(@nombre) + 2) COLLATE Latin1_General_100_BIN2 = QUOTENAME(@nombre)
                SET @actual = STUFF(@actual, 1, LEN(@nombre) + 2, @nombre);
            SET @firma = HASHBYTES('SHA2_256', @actual);
            IF @firma <> @instalada AND (@original IS NULL OR @firma <> @original) AND (@alternativa IS NULL OR @firma <> @alternativa)
            BEGIN
                SET @mensaje += N' SHA-256 observado: ' + CONVERT(varchar(64), @firma, 2);
                THROW 52104, @mensaje, 1;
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
