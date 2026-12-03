-- =============================================================================
-- 051_reordenar_circuito_secretaria_juridica.sql
-- Reordena el circuito externo para que la Secretaría Jurídica (AGP, unidad 12,
-- cargo 23) revise el expediente ANTES de remitirlo a la comisión:
--
--   Ventanilla -> Presidencia -> Secretaría Jurídica (AGP) -> Comisión
--   -> Pleno -> Presidencia -> Secretaría General -> Concluido
--
-- Cambios de etapa:
--   Paso 3 = Secretaría Jurídica / Asesoría General del Pleno (unidad 12)
--   Paso 4 = Comisión (unidades 6..11)
--
-- El plazo reglamentario lo elige la Secretaría Jurídica al derivar a la
-- comisión y el reloj sigue iniciando al confirmar la recepción en comisión.
-- =============================================================================

USE DB_TRAMITES_EXTERNOS;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 0. Remapeo idempotente de trámites en curso (otras bases / entornos)
--    Antes: paso 3 = comisión, paso 4 = AGP.
--    Ahora: paso 3 = AGP, paso 4 = comisión.
-- ─────────────────────────────────────────────────────────────────────────────
UPDATE t
SET paso_actual = CASE
        WHEN t.paso_actual = 3 AND t.ubicacion_actual_id BETWEEN 6 AND 11 THEN 4
        WHEN t.paso_actual = 4 AND t.ubicacion_actual_id = 12 THEN 3
    END,
    updated_at = SYSDATETIME()
FROM dbo.tramites t
WHERE t.activo = 1
  AND (
        (t.paso_actual = 3 AND t.ubicacion_actual_id BETWEEN 6 AND 11)
     OR (t.paso_actual = 4 AND t.ubicacion_actual_id = 12)
  );
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. usp_Tramites_Recepcionar
--    El plazo de la comisión (paso 4) inicia al confirmar la recepción.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.usp_Tramites_Recepcionar
    @TramiteId      INT,
    @UsuarioId      INT,
    @UbicacionOrgId INT,
    @Proveido       NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @EstadoActual VARCHAR(30),
                @UsuarioActualId INT,
                @UbicacionActualId INT,
                @PasoActual INT,
                @Correlativo VARCHAR(50),
                @FechaInicioInforme DATETIME2,
                @DiasPlazoInforme INT;

        SELECT
            @EstadoActual        = estado,
            @UsuarioActualId     = usuario_actual_id,
            @UbicacionActualId   = ubicacion_actual_id,
            @PasoActual          = paso_actual,
            @Correlativo         = numero_correlativo,
            @FechaInicioInforme  = fecha_inicio_informe,
            @DiasPlazoInforme    = dias_plazo_informe
        FROM dbo.tramites
        WHERE id = @TramiteId AND activo = 1;

        IF @EstadoActual IS NULL
            THROW 50020, 'El trámite indicado no existe o se encuentra inactivo.', 1;

        IF @EstadoActual NOT IN ('POR_RECIBIR', 'EN_TRANSITO', 'CREADO')
            THROW 50021, 'El trámite no se encuentra pendiente de recepción (POR_RECIBIR / EN_TRANSITO / CREADO).', 1;

        -- Custodia: solo el usuario asignado o, si no hay usuario, cualquier funcionario de la unidad
        IF NOT (
            (@UsuarioActualId IS NOT NULL AND @UsuarioActualId = @UsuarioId)
            OR (@UsuarioActualId IS NULL AND @UbicacionActualId = @UbicacionOrgId)
        )
            THROW 50022, 'No tiene custodia del trámite. Solo el funcionario asignado o la unidad titular puede recepcionarlo.', 1;

        DECLARE @Ahora DATETIME2 = GETDATE();
        DECLARE @UbicacionCustodia INT = ISNULL(@UbicacionActualId, @UbicacionOrgId);

        -- El plazo de la comisión comienza al confirmar la recepción, no al derivar.
        DECLARE @IniciarPlazo BIT = 0;
        IF @PasoActual = 4
           AND @UbicacionCustodia BETWEEN 6 AND 11
           AND @FechaInicioInforme IS NULL
            SET @IniciarPlazo = 1;

        DECLARE @FechaLimiteInforme DATE = NULL;
        IF @IniciarPlazo = 1
            SET @FechaLimiteInforme = CAST(
                dbo.fn_SumarDiasHabiles(@Ahora, ISNULL(@DiasPlazoInforme, 10)) AS DATE
            );

        UPDATE dbo.tramites
        SET estado                 = 'EN_ATENCION',
            usuario_actual_id      = @UsuarioId,
            ubicacion_actual_id    = @UbicacionCustodia,
            fecha_inicio_informe   = CASE WHEN @IniciarPlazo = 1 THEN @Ahora ELSE fecha_inicio_informe END,
            dias_plazo_informe     = CASE
                                        WHEN @IniciarPlazo = 1 AND dias_plazo_informe IS NULL THEN 10
                                        ELSE dias_plazo_informe
                                     END,
            fecha_limite_respuesta = CASE
                                        WHEN @IniciarPlazo = 1 THEN @FechaLimiteInforme
                                        ELSE fecha_limite_respuesta
                                     END,
            updated_at             = @Ahora
        WHERE id = @TramiteId;

        DECLARE @UltimoMovId INT;
        SELECT TOP 1 @UltimoMovId = id
        FROM dbo.movimientos
        WHERE tramite_id = @TramiteId
        ORDER BY orden DESC, id DESC;

        IF @UltimoMovId IS NOT NULL
        BEGIN
            UPDATE dbo.movimientos
            SET fecha_recepcion       = @Ahora,
                usuario_destino_id    = @UsuarioId,
                ubicacion_destino_id  = @UbicacionCustodia,
                estado_movimiento     = 'EN_ATENCION',
                fecha_limite_respuesta = CASE
                                            WHEN @IniciarPlazo = 1 THEN @FechaLimiteInforme
                                            ELSE fecha_limite_respuesta
                                         END,
                proveido              = CASE
                                            WHEN @Proveido IS NOT NULL AND LTRIM(RTRIM(@Proveido)) <> ''
                                            THEN ISNULL(proveido + CHAR(13) + CHAR(10), '') + 'Recepción confirmada: ' + @Proveido
                                            ELSE proveido
                                        END
            WHERE id = @UltimoMovId;
        END

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. usp_Tramites_Derivar
--    Paso 2: unidad 1 -> unidad 12 (Secretaría Jurídica / AGP) rígido
--    Paso 3: unidad 12 -> comisiones 6..11 (elige y guarda el plazo)
--    Paso 4: comisión -> unidad 2 (Pleno), con informe/instrumentos/PDF
--    Paso 5: unidad 2 -> unidad 1 (requiere sesión registrada)
--    Paso 6: unidad 1 -> unidad 4 (requiere firma de Presidencia)
--    Paso 7: unidad 4 -> solo DespachoFinal
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.usp_Tramites_Derivar
    @TramiteId              INT,
    @UsuarioOrigenId        INT,
    @UbicacionOrigenId      INT,
    @CodUDestino            SMALLINT        = NULL,
    @CodCargoDestino        SMALLINT        = NULL,
    @CiEmpleadoDestino      INT             = NULL,
    @DestinatarioNombre     NVARCHAR(150)   = NULL,
    @DestinatarioCargo      NVARCHAR(150)   = NULL,
    @DestinatarioUnidad     NVARCHAR(150)   = NULL,
    @ActividadNombre        VARCHAR(150)    = NULL,
    @Proveido               NVARCHAR(MAX),
    @Instruccion            VARCHAR(255)    = NULL,
    @Prioridad              VARCHAR(20)     = NULL,
    @DiasPlazo              INT             = NULL,
    @EsConclusion           BIT             = 0,
    @OtrosDestinatariosJson NVARCHAR(MAX)   = NULL,
    @InstrumentoGenerado    VARCHAR(50)     = NULL,
    @InstrumentosGenerados  VARCHAR(250)    = NULL,
    @NuevoMovimientoId      INT             OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @EstadoActual VARCHAR(30),
                @PasoActual INT,
                @UsuarioActualId INT,
                @UbicacionActualId INT,
                @Correlativo VARCHAR(50),
                @FechaFinInforme DATETIME2,
                @SesionPlenoNro VARCHAR(100),
                @FirmaPresidencia BIT,
                @FirmaSecretaria BIT;

        SELECT
            @EstadoActual      = estado,
            @PasoActual        = paso_actual,
            @UsuarioActualId   = usuario_actual_id,
            @UbicacionActualId = ubicacion_actual_id,
            @Correlativo       = numero_correlativo,
            @FechaFinInforme   = fecha_fin_informe,
            @SesionPlenoNro    = sesion_pleno_nro,
            @FirmaPresidencia  = ISNULL(firma_presidencia, 0),
            @FirmaSecretaria   = ISNULL(firma_secretaria, 0)
        FROM dbo.tramites
        WHERE id = @TramiteId AND activo = 1;

        IF @EstadoActual IS NULL
            THROW 50030, 'El trámite indicado no existe o se encuentra inactivo.', 1;

        IF @EstadoActual IN ('ANULADO', 'BLOQUEADO', 'CONCLUIDO', 'RECHAZADO_PLENO')
            THROW 50031, 'El trámite no puede derivarse porque se encuentra Anulado, Bloqueado, Concluido o Rechazado.', 1;

        IF @EsConclusion = 1
            THROW 50032, 'La conclusión libre está deshabilitada. El circuito externo solo concluye mediante Despacho Final de Secretaría General.', 1;

        IF @PasoActual = 7 OR @UbicacionActualId = 4
            THROW 50033, 'El expediente se encuentra en Secretaría General. Debe registrarse la firma de Secretaría y efectuar el Despacho Final.', 1;

        IF @EstadoActual = 'POR_RECIBIR'
            THROW 50034, 'El trámite está pendiente de recepción. Debe confirmar su recepción antes de derivarlo.', 1;

        -- Custodia estricta
        IF NOT (
            (@UsuarioActualId IS NOT NULL AND @UsuarioActualId = @UsuarioOrigenId)
            OR (@UsuarioActualId IS NULL AND @UbicacionActualId = @UbicacionOrigenId)
        )
            THROW 50035, 'No tiene custodia del trámite. Solo el funcionario asignado o la unidad titular puede derivarlo.', 1;

        IF @UbicacionActualId IS NULL
            THROW 50036, 'El trámite no tiene una unidad de custodia válida.', 1;

        DECLARE @CodCargoOrigen INT;
        SELECT @CodCargoOrigen = cod_cargo FROM dbo.TEmpleados WHERE id = @UsuarioOrigenId;

        IF @PasoActual = 2 AND @CodCargoOrigen <> 1
            THROW 50036, 'Solo el Presidente del Concejo Municipal puede derivar el expediente a la Secretaría Jurídica.', 1;

        IF @PasoActual = 3 AND @CodCargoOrigen <> 23
            THROW 50036, 'Solo el Secretario Jurídico puede remitir el expediente a las comisiones.', 1;

        IF @PasoActual = 6 AND @CodCargoOrigen <> 1
            THROW 50036, 'Solo el Presidente del Concejo Municipal puede remitir el expediente a Secretaría General.', 1;

        IF @Proveido IS NULL OR LTRIM(RTRIM(@Proveido)) = ''
            THROW 50037, 'Debe ingresar el proveído o instrucción de derivación.', 1;

        -- Resolver unidad destino (sin fallbacks)
        DECLARE @UbicacionDestinoId INT = NULL;
        DECLARE @CodUDestinoNorm SMALLINT = NULL;

        IF @CodUDestino IS NOT NULL
        BEGIN
            SELECT TOP 1
                @UbicacionDestinoId = id,
                @CodUDestinoNorm    = codU
            FROM dbo.ubicaciones_org
            WHERE codU = @CodUDestino AND activo = 1;
        END

        IF @UbicacionDestinoId IS NULL
            THROW 50038, 'Debe especificar una unidad institucional de destino válida.', 1;

        -- Resolver funcionario destino por CI
        DECLARE @UsuarioDestinoId INT = NULL;
        IF @CiEmpleadoDestino IS NOT NULL
        BEGIN
            SELECT TOP 1 @UsuarioDestinoId = id
            FROM dbo.TEmpleados
            WHERE CI = @CiEmpleadoDestino AND Activo = 1;
        END

        IF @UsuarioDestinoId IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM dbo.TEmpleados
            WHERE id = @UsuarioDestinoId AND cod_u = @CodUDestinoNorm AND Activo = 1
        )
            THROW 50039, 'El funcionario seleccionado no pertenece a la unidad de destino.', 1;

        -- ─────────────────────────────────────────────────────────────────────
        -- Validación de la matriz de transiciones
        -- ─────────────────────────────────────────────────────────────────────
        DECLARE @NuevoPaso INT = NULL;
        DECLARE @FechaLimiteRespuesta DATETIME2 = NULL;

        -- Paso 2: Presidencia -> Secretaría Jurídica / AGP (unidad 12), rígido
        -- Sin plazo: la Secretaría Jurídica elige la comisión y el plazo.
        IF @PasoActual = 2 AND @UbicacionActualId = 1
        BEGIN
            IF @UbicacionDestinoId <> 12
                THROW 50044, 'Desde Presidencia el expediente solo puede remitirse a la Secretaría Jurídica / Asesoría General del Pleno (unidad 12).', 1;

            SET @DiasPlazo = NULL;
            SET @NuevoPaso = 3;
            SET @FechaLimiteRespuesta = NULL;
        END

        -- Paso 3: Secretaría Jurídica -> Comisiones (6..11)
        -- Guarda el plazo elegido, pero el reloj inicia al recepcionar en comisión.
        ELSE IF @PasoActual = 3 AND @UbicacionActualId = 12
        BEGIN
            IF @UbicacionDestinoId NOT BETWEEN 6 AND 11
                THROW 50044, 'Desde la Secretaría Jurídica el expediente solo puede remitirse a una comisión (unidades 6 a 11).', 1;

            IF @DiasPlazo IS NOT NULL AND @DiasPlazo NOT IN (5, 10, 15)
                THROW 50041, 'El plazo reglamentario de la comisión debe ser de 5, 10 o 15 días hábiles.', 1;

            SET @DiasPlazo = ISNULL(@DiasPlazo, 10);
            SET @NuevoPaso = 4;
            -- Sin fecha límite: se calcula al confirmar la recepción en comisión.
            SET @FechaLimiteRespuesta = NULL;
        END

        -- Paso 4: Comisión -> Pleno (unidad 2)
        ELSE IF @PasoActual = 4 AND @UbicacionActualId BETWEEN 6 AND 11
        BEGIN
            IF @UbicacionDestinoId <> 2
                THROW 50044, 'Desde una comisión el expediente solo puede remitirse al Pleno del Concejo (unidad 2).', 1;

            IF @FechaFinInforme IS NULL
                THROW 50048, 'Debe concluir la elaboración del informe de comisión antes de remitir al Pleno del Concejo.', 1;

            -- Reutilizar los instrumentos ya registrados por la comisión si no llegan en el payload.
            IF @InstrumentosGenerados IS NULL OR LTRIM(RTRIM(@InstrumentosGenerados)) = ''
            BEGIN
                SELECT TOP 1
                    @InstrumentosGenerados = COALESCE(
                        NULLIF(LTRIM(RTRIM(instrumentos_generados)), ''),
                        NULLIF(LTRIM(RTRIM(instrumento_generado)), '')
                    )
                FROM dbo.movimientos
                WHERE tramite_id = @TramiteId
                  AND (instrumentos_generados IS NOT NULL OR instrumento_generado IS NOT NULL)
                ORDER BY orden DESC, id DESC;
            END

            IF @InstrumentosGenerados IS NULL OR LTRIM(RTRIM(@InstrumentosGenerados)) = ''
                THROW 50042, 'Para remitir al Pleno del Concejo debe registrar los instrumentos generados por la comisión.', 1;

            IF NOT EXISTS (SELECT 1 FROM dbo.adjuntos WHERE tramite_id = @TramiteId AND activo = 1)
                THROW 50043, 'Para remitir al Pleno del Concejo debe cargar el informe de comisión en formato PDF.', 1;

            SET @NuevoPaso = 5;
        END

        -- Paso 5: Pleno -> Presidencia (con sesión ya registrada)
        ELSE IF @PasoActual = 5 AND @UbicacionActualId = 2 AND @UbicacionDestinoId = 1
        BEGIN
            IF @SesionPlenoNro IS NULL OR LTRIM(RTRIM(@SesionPlenoNro)) = ''
                THROW 50045, 'Debe registrar la Sesión del Pleno antes de remitir el expediente a Presidencia.', 1;

            SET @NuevoPaso = 6;
        END

        -- Paso 6: Presidencia -> Secretaría General (con firma de Presidencia)
        ELSE IF @PasoActual = 6 AND @UbicacionActualId = 1 AND @UbicacionDestinoId = 4
        BEGIN
            IF @FirmaPresidencia = 0
                THROW 50046, 'Debe registrar la firma de Presidencia antes de remitir a Secretaría General.', 1;

            SET @NuevoPaso = 7;
        END
        ELSE
        BEGIN
            THROW 50047, 'Transición no permitida por la matriz del circuito externo CMS.', 1;
        END

        -- Instrumentos: sincronizar columnas legadas
        IF @InstrumentosGenerados IS NULL AND @InstrumentoGenerado IS NOT NULL
            SET @InstrumentosGenerados = @InstrumentoGenerado;
        ELSE IF @InstrumentoGenerado IS NULL AND @InstrumentosGenerados IS NOT NULL
        BEGIN
            -- La columna legada admite un solo instrumento: tomar el primero de la lista.
            SET @InstrumentoGenerado = LEFT(LTRIM(RTRIM(@InstrumentosGenerados)), 50);
            IF CHARINDEX(',', @InstrumentoGenerado) > 0
                SET @InstrumentoGenerado = LEFT(@InstrumentoGenerado, CHARINDEX(',', @InstrumentoGenerado) - 1);
            SET @InstrumentoGenerado = LTRIM(RTRIM(@InstrumentoGenerado));
            IF @InstrumentoGenerado NOT IN ('PIE', 'PIO', 'MINUTA', 'RESOLUCION', 'NOTA_EXTERNA', 'INFORME')
                SET @InstrumentoGenerado = NULL;
        END

        -- Resolver nombres de destino
        DECLARE @NomUnidad NVARCHAR(150) = @DestinatarioUnidad;
        IF @NomUnidad IS NULL OR LTRIM(RTRIM(@NomUnidad)) = ''
            SELECT @NomUnidad = nombre FROM dbo.ubicaciones_org WHERE id = @UbicacionDestinoId;

        DECLARE @NomCargo NVARCHAR(150) = @DestinatarioCargo;
        IF (@NomCargo IS NULL OR LTRIM(RTRIM(@NomCargo)) = '') AND @CodCargoDestino IS NOT NULL
            SELECT @NomCargo = NombreC FROM dbo.TCargo WHERE CodCargo = @CodCargoDestino;

        DECLARE @NomDest NVARCHAR(150) = @DestinatarioNombre;
        IF @UsuarioDestinoId IS NOT NULL AND (@NomDest IS NULL OR LTRIM(RTRIM(@NomDest)) = '')
            SELECT @NomDest = LTRIM(RTRIM(Nombres + ' ' + ISNULL(Apellidos, '')))
            FROM dbo.TEmpleados WHERE id = @UsuarioDestinoId;

        DECLARE @ActividadDeriv VARCHAR(150) =
            ISNULL(@ActividadNombre, 'Derivación a ' + ISNULL(@NomUnidad, 'Unidad de Destino'));

        DECLARE @Ahora DATETIME2 = SYSDATETIME();
        DECLARE @NextOrden INT;
        SELECT @NextOrden = ISNULL(MAX(orden), 0) + 1
        FROM dbo.movimientos
        WHERE tramite_id = @TramiteId;

        -- Movimiento de derivación
        INSERT INTO dbo.movimientos (
            tramite_id, orden, tipo_movimiento, actividad_nombre,
            usuario_origen_id, ubicacion_origen_id,
            usuario_destino_id, ubicacion_destino_id,
            estado_movimiento, proveido, instruccion,
            instrumento_generado, instrumentos_generados,
            fecha_limite_respuesta, fecha_envio, fecha_recepcion,
            tiempo_estimado_minutos, created_at
        ) VALUES (
            @TramiteId, @NextOrden, 'DERIVACION', @ActividadDeriv,
            @UsuarioOrigenId, @UbicacionActualId,
            @UsuarioDestinoId, @UbicacionDestinoId,
            'POR_RECIBIR', @Proveido, @Instruccion,
            @InstrumentoGenerado, @InstrumentosGenerados,
            @FechaLimiteRespuesta, @Ahora, NULL,
            CASE WHEN @DiasPlazo IS NOT NULL AND @DiasPlazo > 0 THEN @DiasPlazo * 24 * 60 ELSE 0 END,
            @Ahora
        );

        SET @NuevoMovimientoId = SCOPE_IDENTITY();

        -- Actualizar custodia y etapa (correlativo y gestión permanecen invariables)
        UPDATE dbo.tramites
        SET estado                  = 'POR_RECIBIR',
            paso_actual             = @NuevoPaso,
            usuario_actual_id       = @UsuarioDestinoId,
            ubicacion_actual_id     = @UbicacionDestinoId,
            prioridad               = ISNULL(@Prioridad, prioridad),
            instruccion             = ISNULL(@Instruccion, instruccion),
            fecha_limite_respuesta  = @FechaLimiteRespuesta,
            cod_u_destino           = @CodUDestinoNorm,
            cod_cargo_destino       = @CodCargoDestino,
            ci_empleado_destino     = @CiEmpleadoDestino,
            destinatario_nombre     = @NomDest,
            destinatario_cargo      = @NomCargo,
            destinatario_unidad     = @NomUnidad,
            fecha_inicio_informe    = CASE
                                        WHEN @NuevoPaso = 3 THEN NULL
                                        WHEN @PasoActual = 3 AND @NuevoPaso = 4 THEN NULL
                                        ELSE fecha_inicio_informe
                                      END,
            dias_plazo_informe      = CASE
                                        WHEN @NuevoPaso = 3 THEN NULL
                                        WHEN @PasoActual = 3 AND @NuevoPaso = 4 THEN ISNULL(@DiasPlazo, 10)
                                        ELSE dias_plazo_informe
                                      END,
            fecha_fin_informe       = CASE
                                        WHEN @NuevoPaso = 3 THEN NULL
                                        WHEN @PasoActual = 3 AND @NuevoPaso = 4 THEN NULL
                                        ELSE fecha_fin_informe
                                      END,
            updated_at              = @Ahora
        WHERE id = @TramiteId;

        -- Copias informativas (no alteran custodia)
        IF @OtrosDestinatariosJson IS NOT NULL AND ISJSON(@OtrosDestinatariosJson) = 1
        BEGIN
            INSERT INTO dbo.movimientos (
                tramite_id, orden, tipo_movimiento, actividad_nombre,
                usuario_origen_id, ubicacion_origen_id,
                usuario_destino_id, ubicacion_destino_id,
                estado_movimiento, proveido, instruccion,
                instrumento_generado, instrumentos_generados,
                fecha_limite_respuesta, fecha_envio, fecha_recepcion,
                tiempo_estimado_minutos, created_at
            )
            SELECT
                @TramiteId,
                @NextOrden + ROW_NUMBER() OVER (ORDER BY (SELECT NULL)),
                'COPIA_INFORMATIVA',
                'Copia a: ' + ISNULL(j.unidad, 'Unidad'),
                @UsuarioOrigenId,
                @UbicacionActualId,
                NULL,
                u.id,
                'COPIA',
                @Proveido,
                'Para su conocimiento y fines correspondientes (COPIA)',
                @InstrumentoGenerado,
                @InstrumentosGenerados,
                @FechaLimiteRespuesta,
                @Ahora,
                NULL,
                0,
                @Ahora
            FROM OPENJSON(@OtrosDestinatariosJson) WITH (
                nombre  NVARCHAR(150) '$.nombre',
                cargo   NVARCHAR(150) '$.cargo',
                unidad  NVARCHAR(150) '$.unidad',
                cod_u   SMALLINT      '$.cod_u',
                ci      INT           '$.ci'
            ) j
            INNER JOIN dbo.ubicaciones_org u ON u.codU = j.cod_u AND u.activo = 1;
        END

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. usp_Tramites_MarcarAtendido
--    La atención técnica de comisión solo procede en el paso 4.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.usp_Tramites_MarcarAtendido
    @TramiteId              INT,
    @UsuarioId              INT,
    @UbicacionOrgId         INT,
    @Proveido               NVARCHAR(MAX),
    @ActividadNombre        VARCHAR(150)    = NULL,
    @InstrumentoGenerado    VARCHAR(50)     = NULL,
    @InstrumentosGenerados  VARCHAR(250)    = NULL,
    @DiasPlazo              INT             = NULL,
    @NuevoMovimientoId      INT             OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @EstadoActual VARCHAR(30),
                @PasoActual INT,
                @UsuarioActualId INT,
                @UbicacionActualId INT,
                @Correlativo VARCHAR(50);

        SELECT
            @EstadoActual      = estado,
            @PasoActual        = paso_actual,
            @UsuarioActualId   = usuario_actual_id,
            @UbicacionActualId = ubicacion_actual_id,
            @Correlativo       = numero_correlativo
        FROM dbo.tramites
        WHERE id = @TramiteId AND activo = 1;

        IF @EstadoActual IS NULL
            THROW 50050, 'El trámite indicado no existe o se encuentra inactivo.', 1;

        IF @EstadoActual IN ('CONCLUIDO', 'ANULADO', 'BLOQUEADO', 'RECHAZADO_PLENO')
            THROW 50051, 'El trámite se encuentra en estado concluyente y no puede ser modificado.', 1;

        IF @EstadoActual = 'POR_RECIBIR'
            THROW 50052, 'El trámite se encuentra pendiente de recepción. Debe recepcionarlo primero.', 1;

        IF @PasoActual <> 4 OR @UbicacionActualId NOT BETWEEN 6 AND 11
            THROW 50053, 'La atención técnica de comisión solo procede en la etapa de comisión (paso 4).', 1;

        IF NOT (
            (@UsuarioActualId IS NOT NULL AND @UsuarioActualId = @UsuarioId)
            OR (@UsuarioActualId IS NULL AND @UbicacionActualId = @UbicacionOrgId)
        )
            THROW 50054, 'No tiene custodia del trámite para registrar su atención.', 1;

        IF @Proveido IS NULL OR LTRIM(RTRIM(@Proveido)) = ''
            THROW 50055, 'Debe ingresar una nota de informe, dictamen técnico o proveído de atención.', 1;

        IF @DiasPlazo IS NOT NULL AND (@DiasPlazo < 5 OR @DiasPlazo > 15)
            THROW 50056, 'El plazo reglamentario de la comisión debe ser de 5, 10 o 15 días hábiles.', 1;

        IF @InstrumentosGenerados IS NULL AND @InstrumentoGenerado IS NOT NULL
            SET @InstrumentosGenerados = @InstrumentoGenerado;
        ELSE IF @InstrumentoGenerado IS NULL AND @InstrumentosGenerados IS NOT NULL
        BEGIN
            -- La columna legada admite un solo instrumento: tomar el primero de la lista.
            SET @InstrumentoGenerado = LEFT(LTRIM(RTRIM(@InstrumentosGenerados)), 50);
            IF CHARINDEX(',', @InstrumentoGenerado) > 0
                SET @InstrumentoGenerado = LEFT(@InstrumentoGenerado, CHARINDEX(',', @InstrumentoGenerado) - 1);
            SET @InstrumentoGenerado = LTRIM(RTRIM(@InstrumentoGenerado));
            IF @InstrumentoGenerado NOT IN ('PIE', 'PIO', 'MINUTA', 'RESOLUCION', 'NOTA_EXTERNA', 'INFORME')
                SET @InstrumentoGenerado = NULL;
        END

        DECLARE @Ahora DATETIME2 = SYSDATETIME();

        UPDATE dbo.tramites
        SET estado                 = 'ATENDIDO',
            usuario_actual_id      = @UsuarioId,
            ubicacion_actual_id    = @UbicacionActualId,
            updated_at             = @Ahora
        WHERE id = @TramiteId;

        DECLARE @UltimoMovId INT, @UltimoOrden INT, @UltimoEstadoMov VARCHAR(30);
        SELECT TOP 1
            @UltimoMovId = id,
            @UltimoOrden = orden,
            @UltimoEstadoMov = estado_movimiento
        FROM dbo.movimientos
        WHERE tramite_id = @TramiteId
        ORDER BY orden DESC, id DESC;

        IF @UltimoMovId IS NOT NULL AND @UltimoEstadoMov IN ('EN_ATENCION', 'RECIBIDO')
        BEGIN
            UPDATE dbo.movimientos
            SET estado_movimiento       = 'ATENDIDO',
                proveido                = CASE
                                            WHEN proveido IS NOT NULL AND LTRIM(RTRIM(proveido)) <> ''
                                            THEN proveido + CHAR(13) + CHAR(10) + 'Atención concluida: ' + @Proveido
                                            ELSE @Proveido
                                          END,
                actividad_nombre        = ISNULL(@ActividadNombre, actividad_nombre),
                instrumento_generado    = ISNULL(@InstrumentoGenerado, instrumento_generado),
                instrumentos_generados  = ISNULL(@InstrumentosGenerados, instrumentos_generados)
            WHERE id = @UltimoMovId;

            SET @NuevoMovimientoId = @UltimoMovId;
        END
        ELSE
        BEGIN
            DECLARE @NomActividad VARCHAR(150) = ISNULL(@ActividadNombre, 'Informe y atención técnica concluida');

            INSERT INTO dbo.movimientos (
                tramite_id, orden, tipo_movimiento, actividad_nombre,
                usuario_origen_id, ubicacion_origen_id,
                usuario_destino_id, ubicacion_destino_id,
                estado_movimiento, proveido, instruccion,
                instrumento_generado, instrumentos_generados,
                fecha_limite_respuesta, fecha_envio, fecha_recepcion,
                tiempo_estimado_minutos, created_at
            ) VALUES (
                @TramiteId, ISNULL(@UltimoOrden, 0) + 1, 'EVALUACION', @NomActividad,
                @UsuarioId, @UbicacionActualId,
                @UsuarioId, @UbicacionActualId,
                'ATENDIDO', @Proveido, 'Atención de comisión concluida',
                @InstrumentoGenerado, @InstrumentosGenerados,
                NULL, NULL, @Ahora,
                CASE WHEN @DiasPlazo IS NOT NULL THEN @DiasPlazo * 24 * 60 ELSE 0 END,
                @Ahora
            );

            SET @NuevoMovimientoId = SCOPE_IDENTITY();
        END

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. usp_Tramites_ConcluirInformeComision
--    Custodia, paso 4 (comisión) y PDF obligatorio.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.usp_Tramites_ConcluirInformeComision
    @TramiteId          INT,
    @UsuarioId          INT,
    @Proveido           NVARCHAR(MAX) = NULL,
    @NuevoMovimientoId  INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @EstadoActual VARCHAR(30),
                @PasoActual INT,
                @UsuarioActualId INT,
                @UbicacionActualId INT,
                @FechaInicio DATETIME2,
                @FechaLimite DATE;

        SELECT
            @EstadoActual      = estado,
            @PasoActual        = paso_actual,
            @UsuarioActualId   = usuario_actual_id,
            @UbicacionActualId = ubicacion_actual_id,
            @FechaInicio       = fecha_inicio_informe,
            @FechaLimite       = fecha_limite_respuesta
        FROM dbo.tramites
        WHERE id = @TramiteId AND activo = 1;

        IF @EstadoActual IS NULL
            THROW 50060, 'El trámite especificado no existe o se encuentra inactivo.', 1;

        IF @EstadoActual IN ('ANULADO', 'BLOQUEADO', 'CONCLUIDO', 'RECHAZADO_PLENO')
            THROW 50061, 'No se puede concluir el informe en un trámite concluyente.', 1;

        IF @PasoActual <> 4 OR @UbicacionActualId NOT BETWEEN 6 AND 11
            THROW 50062, 'La conclusión de informe solo procede en la etapa de comisión (paso 4).', 1;

        IF @UsuarioActualId IS NOT NULL AND @UsuarioActualId <> @UsuarioId
            THROW 50063, 'No tiene custodia del trámite para concluir el informe.', 1;

        DECLARE @Ahora DATETIME2 = SYSDATETIME();

        IF @FechaLimite IS NOT NULL AND CAST(@Ahora AS DATE) > @FechaLimite
            THROW 50064, 'SISTEMA CERRADO: El plazo reglamentario de elaboración de informe ha expirado.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.adjuntos WHERE tramite_id = @TramiteId AND activo = 1)
            THROW 50065, 'No se puede concluir la elaboración del informe sin cargar previamente el archivo digital (PDF).', 1;

        IF @FechaInicio IS NULL
        BEGIN
            UPDATE dbo.tramites
            SET fecha_inicio_informe = @Ahora,
                dias_plazo_informe   = ISNULL(dias_plazo_informe, 10)
            WHERE id = @TramiteId;
        END

        UPDATE dbo.tramites
        SET fecha_fin_informe = @Ahora,
            estado            = CASE WHEN estado = 'ATENDIDO' THEN 'ATENDIDO' ELSE 'EN_ATENCION' END,
            updated_at        = @Ahora
        WHERE id = @TramiteId;

        DECLARE @NextOrden INT;
        SELECT @NextOrden = ISNULL(MAX(orden), 0) + 1
        FROM dbo.movimientos
        WHERE tramite_id = @TramiteId;

        DECLARE @DetalleMov NVARCHAR(MAX) = ISNULL(@Proveido, 'Informe técnico de comisión concluido satisfactoriamente.');
        DECLARE @NomActividad VARCHAR(150) = 'Conclusión de Informe de Comisión CMS';

        INSERT INTO dbo.movimientos (
            tramite_id, orden, tipo_movimiento, actividad_nombre,
            usuario_origen_id, ubicacion_origen_id,
            usuario_destino_id, ubicacion_destino_id,
            estado_movimiento, proveido, instruccion,
            tiempo_estimado_minutos, fecha_envio, fecha_recepcion, created_at
        ) VALUES (
            @TramiteId, @NextOrden, 'INFORME_CONCLUIDO', @NomActividad,
            @UsuarioId, @UbicacionActualId,
            @UsuarioId, @UbicacionActualId,
            @EstadoActual, @DetalleMov,
            'Habilitado para remisión al Pleno del Concejo.',
            0, @Ahora, @Ahora, @Ahora
        );

        SET @NuevoMovimientoId = SCOPE_IDENTITY();

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. usp_Tramites_IniciarInformeComision (días hábiles), paso 4
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.usp_Tramites_IniciarInformeComision
    @TramiteId          INT,
    @UsuarioId          INT,
    @DiasPlazo          INT,
    @Proveido           NVARCHAR(MAX) = NULL,
    @NuevoMovimientoId  INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @TramiteId IS NULL OR @TramiteId <= 0
        THROW 50001, 'El identificador del trámite es obligatorio y debe ser válido.', 1;

    IF @DiasPlazo IS NULL OR @DiasPlazo < 5 OR @DiasPlazo > 15
        THROW 50060, 'El plazo reglamentario para la elaboración del informe de comisión debe ser entre 5 y 15 días hábiles.', 1;

    BEGIN TRANSACTION;
    BEGIN TRY
        DECLARE @EstadoActual VARCHAR(30),
                @PasoActual INT,
                @UsuarioActualId INT,
                @UbicacionActualId INT,
                @Correlativo VARCHAR(50);

        SELECT
            @EstadoActual      = estado,
            @PasoActual        = paso_actual,
            @UsuarioActualId   = usuario_actual_id,
            @UbicacionActualId = ubicacion_actual_id,
            @Correlativo       = numero_correlativo
        FROM dbo.tramites
        WHERE id = @TramiteId AND activo = 1;

        IF @EstadoActual IS NULL
            THROW 50004, 'El trámite especificado no existe o se encuentra inactivo.', 1;

        IF @EstadoActual IN ('ANULADO', 'BLOQUEADO', 'CONCLUIDO', 'RECHAZADO_PLENO')
            THROW 50005, 'No se puede iniciar elaboración de informe en un trámite concluyente.', 1;

        IF @PasoActual <> 4 OR @UbicacionActualId NOT BETWEEN 6 AND 11
            THROW 50006, 'El inicio de informe solo procede en la etapa de comisión (paso 4).', 1;

        IF @UsuarioActualId IS NOT NULL AND @UsuarioActualId <> @UsuarioId
            THROW 50007, 'No tiene custodia del trámite para iniciar el informe.', 1;

        DECLARE @Ahora DATETIME2 = SYSDATETIME();
        DECLARE @FechaLimite DATETIME2 = dbo.fn_SumarDiasHabiles(@Ahora, @DiasPlazo);

        UPDATE dbo.tramites
        SET fecha_inicio_informe   = @Ahora,
            dias_plazo_informe     = @DiasPlazo,
            fecha_limite_respuesta = CAST(@FechaLimite AS DATE),
            updated_at             = @Ahora
        WHERE id = @TramiteId;

        DECLARE @NextOrden INT;
        SELECT @NextOrden = ISNULL(MAX(orden), 0) + 1
        FROM dbo.movimientos
        WHERE tramite_id = @TramiteId;

        DECLARE @DetalleMov NVARCHAR(MAX) = ISNULL(
            @Proveido,
            'Inicio formal de elaboración de informe de comisión. Plazo reglamentario: ' + CAST(@DiasPlazo AS VARCHAR(10)) + ' días hábiles.'
        );
        DECLARE @NomActividad VARCHAR(150) = 'Inicio Elaboración de Informe (' + CAST(@DiasPlazo AS VARCHAR(10)) + ' días CMS)';

        INSERT INTO dbo.movimientos (
            tramite_id, orden, tipo_movimiento, actividad_nombre,
            usuario_origen_id, ubicacion_origen_id,
            usuario_destino_id, ubicacion_destino_id,
            estado_movimiento, proveido, instruccion,
            instrumento_generado, instrumentos_generados,
            fecha_limite_respuesta, fecha_envio, fecha_recepcion,
            tiempo_estimado_minutos, created_at
        ) VALUES (
            @TramiteId, @NextOrden, 'INICIO_INFORME', @NomActividad,
            @UsuarioId, @UbicacionActualId,
            @UsuarioId, @UbicacionActualId,
            @EstadoActual, @DetalleMov,
            'Elaboración y emisión de informe de comisión dentro del plazo perentorio.',
            'INFORME', 'INFORME',
            @FechaLimite, @Ahora, @Ahora,
            @DiasPlazo * 24 * 60, @Ahora
        );

        SET @NuevoMovimientoId = SCOPE_IDENTITY();

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
