-- Migración 050: corrige el mapeo de persona_id, reactivación de usuarios
-- y consulta puntual de asignaciones de rol.
-- DB_TRAMITES_EXTERNOS (T-SQL)

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. TEmpleados: relación explícita con dbo.personas (persona_id real)
-- ─────────────────────────────────────────────────────────────────────────────
IF NOT EXISTS (
    SELECT 1 FROM sys.columns
    WHERE object_id = OBJECT_ID(N'dbo.TEmpleados') AND name = 'persona_id'
)
BEGIN
    ALTER TABLE dbo.TEmpleados ADD [persona_id] INT NULL;
END;
GO

-- Backfill determinístico por CI numérico (mismo criterio que la migración 015).
-- Se usa TRY_CAST para tolerar CIs con formato no numérico sin abortar la migración.
IF EXISTS (
    SELECT 1 FROM sys.columns
    WHERE object_id = OBJECT_ID(N'dbo.TEmpleados') AND name = 'persona_id'
)
BEGIN
    UPDATE e
    SET e.persona_id = (
        SELECT MIN(p.id)
        FROM dbo.personas p
        WHERE TRY_CAST(p.ci AS INT) = e.CI
    )
    FROM dbo.TEmpleados e
    WHERE e.persona_id IS NULL
      AND EXISTS (
          SELECT 1 FROM dbo.personas p
          WHERE TRY_CAST(p.ci AS INT) = e.CI
      );
END;
GO

IF NOT EXISTS (
    SELECT 1 FROM sys.foreign_keys
    WHERE name = 'FK_TEmpleados_Personas' AND parent_object_id = OBJECT_ID(N'dbo.TEmpleados')
)
BEGIN
    ALTER TABLE dbo.TEmpleados WITH CHECK
        ADD CONSTRAINT FK_TEmpleados_Personas
        FOREIGN KEY (persona_id) REFERENCES dbo.personas (id);
END;
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. usp_Usuarios_Autenticar: devuelve el persona_id real de TEmpleados
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.usp_Usuarios_Autenticar
    @Login NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT
        e.id,
        e.persona_id,
        e.login,
        e.password_hash,
        ISNULL(e.cargo_nombre, c.NombreC) AS cargo,
        e.Activo AS activo,
        e.updated_at AS ultimo_acceso,
        e.Nombres AS nombres,
        e.Apellidos AS apellido_paterno,
        CAST('' AS VARCHAR(50)) AS apellido_materno,
        CAST(e.CI AS VARCHAR(20)) AS ci,
        e.Email AS email,
        e.cod_cargo,
        e.cod_u,
        c.NombreC AS cargo_oficial,
        u.NombU AS unidad_nombre
    FROM dbo.TEmpleados e
    LEFT JOIN dbo.TCargo c ON c.CodCargo = e.cod_cargo
    LEFT JOIN dbo.TUnidad u ON u.CodU = e.cod_u
    WHERE e.login = @Login AND e.Activo = 1;
END;
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. usp_Usuarios_ObtenerPorId: devuelve el persona_id real de TEmpleados
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.usp_Usuarios_ObtenerPorId
    @Id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT
        e.id,
        e.persona_id,
        e.login,
        e.password_hash,
        ISNULL(e.cargo_nombre, c.NombreC) AS cargo,
        e.Activo AS activo,
        e.updated_at AS ultimo_acceso,
        e.created_at,
        e.Nombres AS nombres,
        e.Apellidos AS apellido_paterno,
        CAST('' AS VARCHAR(50)) AS apellido_materno,
        CAST(e.CI AS VARCHAR(20)) AS ci,
        CAST('CH' AS VARCHAR(5)) AS ci_expedido,
        e.Email AS email,
        CAST(e.Cel AS VARCHAR(20)) AS telefono,
        e.Direccion AS direccion,
        e.cod_u,
        u.NombU AS unidad_nombre,
        e.cod_cargo,
        c.NombreC AS cargo_oficial
    FROM dbo.TEmpleados e
    LEFT JOIN dbo.TUnidad u ON u.CodU = e.cod_u
    LEFT JOIN dbo.TCargo c ON c.CodCargo = e.cod_cargo
    WHERE e.id = @Id;
END;
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. usp_Usuarios_Listar: incluye persona_id en el listado
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.usp_Usuarios_Listar
    @Activo VARCHAR(20) = 'activos',
    @Search NVARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT
        e.id,
        e.persona_id,
        CAST(e.CI AS VARCHAR(20)) AS ci,
        e.Nombres AS nombres,
        e.Apellidos AS apellido_paterno,
        CAST('' AS VARCHAR(50)) AS apellido_materno,
        e.Nombres + ' ' + e.Apellidos AS nombre_completo,
        e.login,
        e.Email AS email,
        CAST(e.Cel AS VARCHAR(20)) AS telefono,
        e.Direccion AS direccion,
        ISNULL(e.cargo_nombre, c.NombreC) AS cargo,
        e.cod_u,
        u.NombU AS unidad_nombre,
        e.cod_cargo,
        c.NombreC AS cargo_oficial,
        e.Activo AS activo,
        e.updated_at AS ultimo_acceso,
        e.created_at,
        STRING_AGG(r.nombre, ', ') AS roles_nombres
    FROM dbo.TEmpleados e
    LEFT JOIN dbo.TUnidad u ON u.CodU = e.cod_u
    LEFT JOIN dbo.TCargo c ON c.CodCargo = e.cod_cargo
    LEFT JOIN dbo.usuario_roles ur ON ur.usuario_id = e.id AND ur.activo = 1
    LEFT JOIN dbo.roles r ON r.id = ur.rol_id AND r.activo = 1
    WHERE (@Activo = 'todos' OR (@Activo = 'activos' AND e.Activo = 1) OR (@Activo = 'inactivos' AND e.Activo = 0))
      AND (@Search IS NULL OR @Search = ''
           OR e.Nombres LIKE '%' + @Search + '%'
           OR e.Apellidos LIKE '%' + @Search + '%'
           OR e.login LIKE '%' + @Search + '%'
           OR CAST(e.CI AS VARCHAR(20)) LIKE '%' + @Search + '%')
    GROUP BY e.id, e.persona_id, e.CI, e.Nombres, e.Apellidos, e.login, e.Email, e.Cel, e.Direccion,
             e.cargo_nombre, c.NombreC, e.cod_u, u.NombU, e.cod_cargo, e.Activo, e.updated_at, e.created_at
    ORDER BY e.Apellidos, e.Nombres;
END;
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. usp_Usuarios_Reactivar: solo cambia activo = 1; no toca datos personales
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.usp_Usuarios_Reactivar
    @Id INT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.TEmpleados
    SET Activo = 1,
        updated_at = GETDATE()
    WHERE id = @Id;
END;
GO

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. usp_UsuarioRoles_ObtenerPorId: consulta puntual de la asignación
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.usp_UsuarioRoles_ObtenerPorId
    @Id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT
        ur.id,
        ur.usuario_id
    FROM dbo.usuario_roles ur
    WHERE ur.id = @Id AND ur.activo = 1;
END;
GO
