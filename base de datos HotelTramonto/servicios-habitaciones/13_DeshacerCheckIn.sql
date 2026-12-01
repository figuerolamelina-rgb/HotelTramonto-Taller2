-- Contrato de feature/iara (3f9e00e), coordinado con consumo, pagos y cierre.
IF DB_NAME() COLLATE Latin1_General_100_BIN2 <> N'HotelTramontoDB_Pruebas'
    THROW 52200, 'sp_Reserva_DeshacerCheckIn: destino no autorizado.', 1;
IF COALESCE(CONVERT(sysname, SERVERPROPERTY('MachineName')), N'') <> N'LAPTOP-5TSJJUP8'
    OR COALESCE(CONVERT(sysname, SERVERPROPERTY('InstanceName')), N'') <> N'SQLEXPRESS'
    THROW 52201, 'sp_Reserva_DeshacerCheckIn: instancia no autorizada.', 1;
IF @@TRANCOUNT <> 0 THROW 52202, 'sp_Reserva_DeshacerCheckIn: ejecutar el instalador sin transacción externa.', 1;
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;

DECLARE @contrato nvarchar(max) = N'dbo.sp_Reserva_DeshacerCheckIn
    @id_reserva INT
AS
BEGIN
    SET NOCOUNT ON;
    IF @@TRANCOUNT <> 0 THROW 51312, ''sp_Reserva_DeshacerCheckIn: no se admite transacción externa.'', 1;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @bloqueo int, @recurso nvarchar(255) = CONCAT(N''HotelTramonto:reserva:'', @id_reserva);
        EXEC @bloqueo = sys.sp_getapplock @Resource=@recurso, @LockMode=''Exclusive'',
            @LockOwner=''Transaction'', @LockTimeout=10000;
        IF @bloqueo < 0 THROW 51310, ''sp_Reserva_DeshacerCheckIn: no se pudo bloquear la reserva.'', 1;

        DECLARE @estado varchar(20), @cierre datetime;
        SELECT @estado = estado, @cierre = fecha_checkout
        FROM dbo.Reservas WITH (UPDLOCK, HOLDLOCK) WHERE id_reserva = @id_reserva;
        IF @@ROWCOUNT = 0 THROW 50040, ''sp_Reserva_DeshacerCheckIn: la reserva no existe.'', 1;
        IF @estado <> ''CHECKIN'' THROW 50041, ''sp_Reserva_DeshacerCheckIn: la reserva debe estar en CHECKIN.'', 1;
        IF @cierre IS NOT NULL THROW 50042, ''sp_Reserva_DeshacerCheckIn: existe fecha de check-out.'', 1;
        IF EXISTS (SELECT 1 FROM dbo.DetalleServicios WITH (HOLDLOCK) WHERE id_reserva = @id_reserva)
            THROW 50043, ''sp_Reserva_DeshacerCheckIn: existen consumos registrados.'', 1;

        DECLARE @resultado TABLE (id_reserva int, estado varchar(20), fecha_checkin datetime, fecha_checkout datetime);
        UPDATE dbo.Reservas SET estado = ''CONFIRMADA'', fecha_checkin = NULL
        OUTPUT inserted.id_reserva, inserted.estado, inserted.fecha_checkin, inserted.fecha_checkout INTO @resultado
        WHERE id_reserva = @id_reserva AND estado = ''CHECKIN'' AND fecha_checkout IS NULL;
        IF @@ROWCOUNT <> 1 THROW 50041, ''sp_Reserva_DeshacerCheckIn: la reserva cambió de estado.'', 1;
        COMMIT;
        SELECT id_reserva, estado, fecha_checkin, fecha_checkout FROM @resultado;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;';

BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @lock int;
    EXEC @lock = sys.sp_getapplock @Resource=N'HotelTramonto:instalar:deshacer-checkin',
        @LockMode='Exclusive', @LockOwner='Transaction', @LockTimeout=10000;
    IF @lock < 0 THROW 52203, 'sp_Reserva_DeshacerCheckIn: no se pudo bloquear la instalación.', 1;

    DECLARE @id int = OBJECT_ID(N'dbo.sp_Reserva_DeshacerCheckIn'), @firma binary(32);
    DECLARE @blancos nvarchar(4) = N' ' + NCHAR(9) + NCHAR(10) + NCHAR(13);
    IF @id IS NOT NULL
    BEGIN
        DECLARE @actual nvarchar(max) = TRIM(@blancos FROM OBJECT_DEFINITION(@id));
        IF OBJECT_ID(N'dbo.sp_Reserva_DeshacerCheckIn', N'P') IS NULL OR @actual IS NULL
            OR EXISTS (SELECT 1 FROM sys.crypt_properties WHERE class = 1 AND major_id = @id)
            THROW 52204, 'sp_Reserva_DeshacerCheckIn: objeto incompatible, firmado o ilegible.', 1;
        DECLARE @pos int = NULLIF(CHARINDEX(N'PROCEDURE', @actual COLLATE Latin1_General_100_BIN2),0);
        DECLARE @verbo nvarchar(max) = RTRIM(TRANSLATE(LEFT(@actual,@pos-1),NCHAR(9)+NCHAR(10)+NCHAR(13),N'   '));
        IF @pos IS NULL OR @verbo COLLATE Latin1_General_100_BIN2 NOT IN (N'CREATE', N'ALTER', N'CREATE OR ALTER')
            OR UNICODE(SUBSTRING(@actual,@pos-1,1)) NOT IN (9,10,13,32)
            OR UNICODE(SUBSTRING(@actual,@pos+9,1)) NOT IN (9,10,13,32)
            THROW 52204, 'sp_Reserva_DeshacerCheckIn: cabecera desconocida.', 1;
        SET @firma = HASHBYTES('SHA2_256', TRIM(@blancos FROM SUBSTRING(@actual,@pos+9,DATALENGTH(@actual))));
    END;
    DECLARE @lf nchar(1) = NCHAR(10), @crlf nvarchar(2) = NCHAR(13)+NCHAR(10);
    DECLARE @contratoLF nvarchar(max) = REPLACE(@contrato, @crlf, @lf);
    IF @id IS NULL OR @firma NOT IN (HASHBYTES('SHA2_256', @contratoLF), HASHBYTES('SHA2_256', REPLACE(@contratoLF, @lf, @crlf)))
    BEGIN
        -- SHA-256 de la definición original de Iara, desde dbo. hasta END;, con LF o CRLF.
        IF @id IS NOT NULL AND @firma NOT IN (0xad9403d26c3fd14e0d2cdc1a754f09b3a46d901943111a199c7c540d321822d5,
                                              0x237b582cdf6f451ae47285deca10ce298c9a0c8c7ec2c6f905c7e2e89c3cb03c)
            THROW 52204, 'sp_Reserva_DeshacerCheckIn: definición previa desconocida. Revisar sin sobrescribir.', 1;
        DECLARE @ddl nvarchar(max) = N'CREATE OR ALTER PROCEDURE ' + @contrato;
        EXEC sys.sp_executesql @ddl;
    END;
    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;
