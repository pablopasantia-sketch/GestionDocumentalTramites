# Plan de corrección de observaciones — Sistema Wayka / Ventanilla Única

**Proyecto:** Gestión Documental y Trámites — Concejo Municipal de Sucre (CMS)  
**Fuente de observaciones:** `PasantiaVentanillaUnica.docx` (auditoría técnica integral)  
**Contexto funcional:** `REQUERIMIENTOS_WAYKA_ANALISIS.md`  
**Auditoría interna complementaria:** `AUDITORIA_SEGURIDAD_BASE_DE_DATOS.md` (25/11/2026)  
**Fecha del análisis de brechas:** 01/12/2026  
**Estado del repositorio analizado:** HEAD `2b3db08`

---

## 1. Resumen ejecutivo

El documento de observaciones identifica **168 hallazgos consolidados** (180 en el conteo por dominio) y concluye que el sistema **no es apto para producción** en su estado auditado. Sin embargo, el repositorio actual ya incorpora varias correcciones posteriores a esa auditoría (commits `91c89f9`, `ed1031d`, `5cb2e8c`, `ff74cee`).

Situación real a la fecha:

| Estado | Cantidad de hallazgos críticos nombrados | Observación |
| :--- | :---: | :--- |
| ✅ Resueltos | 4 | Versiones npm, contraseña SA en el DOM, ruta pública de Hoja de Ruta, `userId = 1` |
| 🟡 Parciales | 4 | Fallbacks de ubicación, IDOR de detalle, secretos en git, autorizaciones |
| ❌ Pendientes | 19 | Texto plano, adjuntos anónimos, SQLi, Reactivar, SetPrincipal, PersonaId, DB, DevOps |
| ⏳ Obsoletos / no reproducibles | 2 | Versiones inexistentes de npm; `RenderHojaDeRutaHtml` ya no existe |

**Conclusión:** la deuda crítica sigue concentrada en **contraseñas en texto plano**, **descarga anónima de PDF**, **fallbacks de ubicación**, **errores de datos en usuarios** y **endurecimiento de base de datos/DevOps**. El resto son hallazgos altos y medios de mantenibilidad, rendimiento, validación y observabilidad.

> ⚠️ El documento de auditoría menciona parches (`TramitesController.cs.fixed`, `api.js.fixed`, `package.json.fixed`, etc.) que **no existen en el repositorio**. Este plan asume que deben implementarse desde cero.

---

## 2. Estado de los hallazgos: qué está resuelto y qué falta

### 2.1 Hallazgos críticos

| ID auditoría | Hallazgo | Estado | Evidencia en el código actual |
| :--- | :--- | :---: | :--- |
| U-1 / CR-01 / DB-CR-01 / SEC-01 | Contraseñas en texto plano | ❌ | `AuthService.LoginAsync` compara `storedPassword == inputPassword`; `ChangePasswordAsync` guarda `NewPassword.Trim()`; `UsuariosController.Create/Update` guarda `Password.Trim()`; `025_desactivar_hash_contrasenas.sql`; el seed y `DatabaseManager` ya usan contraseña única por login (`Cms2026!<login>#`), pero siguen almacenándola en texto plano. |
| U-2 / CR-02 / SEC-08 | Auth bypass con fallback `userId = 1` | 🟡 | El fallback de **usuario** fue eliminado (`ResolverUsuario`). Persisten fallbacks de **ubicación**: `ubicacionId = 3` en `Create`, `Anular`, `Habilitar`, `Bloquear`, `Desbloquear` y `ubicacionId = 1` en `Derivar`. Además hay SP con `@UserId INT = 1`, `@UbicacionId INT = 3`. |
| U-3 / CR-03 / SEC-13 | IDOR en `GetById` y Hoja de Ruta | 🟡 | `GET /api/tramites/{id}` ya es `[Authorize]` y la ruta pública `/tramite/:id/hoja-de-ruta` ya no existe. **Pero** `usp_Tramites_ObtenerPorId` solo filtra por `id`; cualquier usuario autenticado puede leer cualquier trámite. `puede_operar` se calcula pero no bloquea la lectura. |
| U-4 / CR-04 / SEC-14 | Descarga/visualización anónima de adjuntos | ❌ | `AdjuntosController.DescargarAdjunto` y `VerAdjunto` siguen `[AllowAnonymous]`, aceptan `id` secuencial y leen `RutaArchivo` absoluta desde BD. `NombreOriginal` se usa sin sanear en `Content-Disposition`. |
| U-5 / CR-05 | SQL injection en `DatabaseManager` | ❌ | `EnsureDatabaseExistsAsync` interpola `{_databaseName}` en `IF NOT EXISTS ... CREATE DATABASE [{_databaseName}]`. |
| CR-06 | `SetPrincipal` con lookup roto | ❌ | `UsuarioRolesController.SetPrincipal` sigue pasando `@UsuarioId = DBNull.Value` y cae en `asig?.UsuarioId ?? 1`. |
| CR-07 | `Reactivar` borra datos del usuario | ❌ | `UsuariosController.Reactivar` envía `DBNull.Value` en nombres, apellidos, dirección, celular, email, `CodU` y `CodCargo`. |
| CR-08 | Mapeo incorrecto de `persona_id` | ❌ | `UsuariosController.MapUsuario` usa `PersonaId = reader.GetSafeInt32("id")`. Además `usp_Usuarios_Autenticar` y `usp_Usuarios_ObtenerPorId` devuelven `e.id AS persona_id`. |
| FE-CR-01 | Contraseña SA renderizada al DOM | ✅ | `SystemStatus.jsx` ahora muestra `-P "$MSSQL_SA_PASSWORD"`; no hay credencial literal. |
| FE-CR-02 | Ruta de Hoja de Ruta fuera de `ProtectedRoute` | ✅ | La ruta `/tramite/:id/hoja-de-ruta` ya no existe en `App.jsx`; la impresión se resuelve con componentes internos. |
| FE-CR-03 | JWT en `localStorage` | ❌ | `AuthContext.jsx` y `api.js` siguen leyendo/escribiendo `gestion_doc_token` y `gestion_doc_user` en `localStorage`. |
| FE-CR-04 | Hidratación sin verificación server-side | ❌ | `AuthContext.initAuth` restaura `user` desde `localStorage` sin llamar a `/auth/profile`. |
| FE-CR-05 | Violación de Rules of Hooks en `AdminHub` | ❌ | `if (activeRole?.rol_codigo === 'ADMIN_TRAMITES') return <AdminTramitesHub />;` ocurre antes de los `useState`. |
| FE-CR-06 | Interceptor 401 solo limpia storage | ❌ | `api.js` hace `localStorage.removeItem` y no notifica a `AuthContext`, no redirige ni muestra feedback. |
| FE-CR-07 | Sin code splitting | ❌ | `App.jsx` importa `AdminHub`, `VentanillaUnica` y `EscritorioVirtual` de forma eager; `vite.config.js` no define `manualChunks`. |
| DB-CR-06 | Aliases `SP_*` con defaults `1`/`3` | ❌ | Migraciones `032`, `033`, `034` y `047` mantienen `@UserId INT = 1`, `@UbicacionId INT = 3`. |
| DB-CR-07 | `usp_Usuarios_Autenticar` retorna `password_hash` | ❌ | Migración `041`, líneas ~1780 y ~1815, siguen incluyendo `e.password_hash` en el `SELECT`. |
| DB-CR-08 | `DROP TABLE dbo.usuarios` sin backup | ❌ | Migración `015`, línea 97. Es histórica e irreversible; no hay `SELECT * INTO usuarios_backup` ni `TRY/CATCH`. |
| DB-CR-09 | `MERGE` con `OR` no determinístico | ❌ | `scripts/seedInstitucionalCMS.sql:402`: `ON target.CI = source.CI OR target.login = source.login`. |
| DB-CR-10 | `TRY_CAST(ci AS INT)` pierde CIs no numéricos | ❌ | Migración `015`, línea 67: `INNER JOIN dbo.personas p ON TRY_CAST(p.ci AS INT) = e.CI`. |
| DEV-CR-01 | Versiones npm inexistentes | ✅ / ⏳ | A diciembre/2026 las versiones declaradas ya existen en el registro (`react 19.2.8`, `vite 8.2.2`, `lucide-react 1.38.0`, etc.) y están instaladas en `frontend/node_modules`. Verificar `npm ci` en entorno limpio. |
| DEV-CR-02 | Secretos hardcodeados | 🟡 | Ya no hay secretos en `Program.cs`, `appsettings.json` ni `docker-compose.yml`; `SecretosRequeridos` obliga `ConnectionStrings__DefaultConnection` y `Jwt__Key`. **Pendiente:** rotación real de credenciales, purga del historial git, cuenta `sa`, contraseñas seed. |
| DEV-CR-03 | README backend dice MySQL | ❌ | `backend-dotnet/README.md` sigue describiendo “Pomelo MySQL 8”, puerto 3306 y `appsettings.json` con cadena de conexión. |
| DEV-CR-04 | Backup sin protección | ❌ | `backup_base_de_datos/hacer_backup.ps1` solo ejecuta `BACKUP DATABASE`; sin compresión, verificación, rotación, cifrado ni copia offsite. |

### 2.2 Hallazgos altos y medios destacados

| Categoría | Estado | Detalle actual |
| :--- | :---: | :--- |
| Falta de `[Authorize(Roles=...)]` | ✅ | Controladores administrativos ya tienen roles explícitos (`SEC-15`). |
| Fuga de errores SQL al cliente | ✅ | `ApiErrorHelper.MensajeSeguro` aplicado; `HealthController` sanea en Production (`SEC-10`). |
| Swagger/API explorer siempre visible | ✅ | `Program.cs` solo registra Swagger en Development. |
| HTML de Hoja de Ruta en controller | ✅ | Ya no existe `RenderHojaDeRutaHtml`; la impresión es un componente React. |
| IDOR en acciones autenticadas | 🟡 | La custodia se valida en los SP de `041` (`THROW 50022/50035/...`), pero `GetById` no valida pertenencia y no hay verificación uniforme en controller. |
| N+1 en `UsuariosController.GetAll` | ❌ | Un `usp_Usuarios_ObtenerRoles` por cada usuario dentro de un `foreach`. |
| Excepciones tragadas | 🟡 | Queda `catch { /* ignorar duplicados de rol */ }` en `UsuariosController.Create`. |
| Path traversal / header injection en adjuntos | ❌ | Ruta absoluta desde BD y `NombreOriginal` sin sanear. |
| `migrate reset` destructivo sin guard de entorno | ❌ | `DatabaseManager.MigrateResetAsync` borra todas las tablas sin preguntar entorno ni confirmar. |
| Falta `CancellationToken` | ❌ | Ningún controller lo acepta. |
| Falta `ILogger<T>` | ❌ | Ningún controller inyecta logger. |
| Paginación sin tope | ❌ | `limit = 50/100` sin `Math.Clamp`. |
| Fire-and-forget async | ❌ | `AuthService` línea ~126: `_ = _sp.ExecuteNonQueryAsync(...)`. |
| Validación de DTOs | 🟡 | `CreateUsuarioDto` no tiene `[Required]` en nombres/apellidos/CI; solo `[MinLength(6)]` en password. |
| Datos hardcodeados en frontend | ❌ | `CANALES_CMS` en `VentanillaUnica.jsx`. |
| Race conditions frontend | ❌ | Cargas sin `AbortController`/cancelación. |
| Tests unitarios/integración backend | ❌ | `.csproj` sin xUnit/NUnit/MSTest. |
| Tests E2E | ✅ | Suite Playwright existente; la auditoría interna reporta 40/40 y seguridad 9/9. |
| God components | 🟡 | `EscritorioVirtual` bajó de ~5605 a 3034 líneas; `AdminHub` 2745; `VentanillaUnica` 2015. Siguen siendo gigantes. |
| ErrorBoundary / i18n | ❌ | No existe `ErrorBoundary`; strings embebidos en JSX. |
| Accesibilidad de modales | ❌ | Sin `role="dialog"`, focus trap ni ARIA en dropdowns. |
| Migraciones idempotentes | 🟡 | La mayoría usa `IF NOT EXISTS`; `037` crea tabla sin guard. `schema.sql` sigue en MySQL. |
| Índice `movimientos(tramite_id, orden)` | ✅ | Existe `idx_mov_tramite_orden` en `009_create_movimientos.sql`. |
| Constraints `CHECK` | ❌ | Solo existe uno para `instrumento_generado` (`021`); faltan `estado`, `prioridad`, `tipo_movimiento`, `tipo_mime`. |
| Hardening de infraestructura | ❌ | Según `AUDITORIA_SEGURIDAD_BASE_DE_DATOS.md`: `sa`, TDE, auditoría SQL, TLS, 1433 expuesto, rate limiting. |

### 2.3 Requerimientos funcionales aún abiertos (fuera de la auditoría)

Del propio `REQUERIMIENTOS_WAYKA_ANALISIS.md`, Sprint 6:

- ❌ Trámites concluidos y reportes confidenciales (RF-12.5, RF-12.10).
- ❌ Despliegue a producción con secretos obligatorios.
- ⚠️ Reportes retirados por decisión funcional (migración 040): validar si el CMS los requiere formalmente.

---

## 3. Plan de corrección paso a paso

### Fase 0 — Bloqueantes de seguridad (P0) · 10–15 días-persona

Objetivo: que el sistema pueda entrar a un **piloto interno controlado** sin riesgo de compromiso total.

#### Paso 0.1 — Migrar contraseñas a BCrypt y eliminar el texto plano

**Archivos:** `Services/AuthService.cs`, `Controllers/AuthController.cs`, `Controllers/UsuariosController.cs`, `Data/DatabaseManager.cs`, `Data/Migrations/025_*`, nueva `Data/Migrations/050_*`, `scripts/seedInstitucionalCMS.sql`, `README.md`, `backend-dotnet/README.md`, specs E2E.

1. Crear migración `050_rehash_passwords.sql`:
   - Detectar `password_hash` sin prefijo `$2a$/$2b$/$2y$`.
   - Hashear con BCrypt (work factor 11) **no se puede hacer en T-SQL puro**; generar los hashes desde un script C#/Node y actualizar por login, o:
     - Añadir columna `password_reset_required BIT NOT NULL DEFAULT 0`.
     - Marcar todas las cuentas con `password_reset_required = 1`.
     - Al primer login, permitir solo el cambio de clave y guardar BCrypt.
   - Alternativa recomendada: script `scripts/rehash_passwords.csx` o endpoint CLI `db:rehash-passwords` que lea `login` + `admin123`, genere BCrypt y actualice.
2. `AuthService.LoginAsync`: eliminar la rama de comparación directa; dejar **solo** `BCrypt.Verify`.
3. `AuthService.ChangePasswordAsync`: guardar `BCrypt.HashPassword(newPassword, 11)`.
4. `UsuariosController.Create/Update/ResetPassword`: hashear siempre antes de llamar al SP.
5. `DatabaseManager.SeedDbAsync`: reemplazar `var hash = "admin123"` por un hash BCrypt generado; actualizar el `UPDATE` que reaplica texto plano.
6. `seedInstitucionalCMS.sql`: reemplazar `'admin123'` por hashes BCrypt o por `password_reset_required = 1`.
7. Añadir política de contraseña: mínimo 8, máximo 72 (BCrypt), complejidad, prohibir `admin123`.
8. Actualizar E2E: no usar `admin123` hardcodeado; leer `E2E_ADMIN_PASSWORD` del entorno.

**Criterio de aceptación:**
- `SELECT COUNT(*) FROM dbo.TEmpleados WHERE password_hash NOT LIKE '$2%'` = 0.
- Login con `admin123` falla tras la migración.
- `AuthService` no contiene `storedPassword == inputPassword`.
- `npm run test:e2e` sigue en verde con las nuevas credenciales.

> ⚠️ Si el CMS exige por escrito texto plano, se debe firmar una **aceptación formal de riesgo**; técnicamente no se puede recomendar su uso en producción.

#### Paso 0.2 — Cerrar la descarga anónima de adjuntos

**Archivos:** `Controllers/AdjuntosController.cs`, `Data/Migrations/050_*`, `frontend/src/services/api.js`, `components/tramites/*`.

1. Quitar `[AllowAnonymous]` de `DescargarAdjunto` y `VerAdjunto`; añadir `[Authorize]`.
2. Validar que el adjunto pertenezca a un trámite visible para el usuario:
   - Nuevo SP `usp_Adjuntos_ObtenerParaUsuario(@AdjuntoId, @UsuarioId, @UbicacionOrgId)` que haga `JOIN` con `tramites` y aplique la misma regla de custodia/participación.
   - O alternativa: **enlace firmado de corta duración** (`/api/adjuntos/{id}/descargar?token=...`) emitido por un endpoint autenticado.
3. Sanear `NombreOriginal`: quitar `\r`, `\n`, `"`, `\`, `/`; usar `ContentDispositionHeaderValue`.
4. Guardar solo ruta relativa y resolverla contra un directorio base permitido (`Uploads/adjuntos`), verificando que el `FullName` siga dentro de ese directorio.
5. En frontend, descargar con `axios.get(..., { responseType: 'blob' })` para enviar el `Authorization`; no usar `window.open` a endpoints protegidos.

**Criterio de aceptación:**
- Anónimo → `401` en `/descargar` y `/ver`.
- Usuario sin participación → `403`.
- `../` o nombre con comillas no altera el path ni las cabeceras.

#### Paso 0.3 — Eliminar todos los fallbacks de identidad/ubicación

**Archivos:** `Controllers/TramitesController.cs`, `Services/AuthService.cs`, SP `013/015/041`, migraciones `032/033/034/047`.

1. Crear helper `ResolverUbicacion(out int ubicacionId)` que devuelva `400/401` si el claim falta; reemplazar:
   - `if (ubicacionId <= 0) ubicacionId = 3;`
   - `if (ubicacionId <= 0) ubicacionId = 1;`
   - `if (ubiClaim == null || ubicacionId <= 0) ubicacionId = 3;`
2. Eliminar los defaults `@UserId INT = 1`, `@UbicacionId INT = 3` de todos los SP; hacer los parámetros obligatorios.
3. Eliminar los aliases `SP_*` o renombrarlos a `usp_*_legacy` sin defaults.
4. Añadir test E2E: JWT válido sin claim `ubicacionOrgId` → `400/401`, nunca `200`.

**Criterio de aceptación:**
- `grep -rn "ubicacionId = 3\|ubicacionId = 1\|UsuarioId ?? 1" backend-dotnet` sin resultados.
- `grep -rn "@UbicacionId INT = 3\|@UserId INT = 1" backend-dotnet/GestionDocumental.Api/Data/Migrations` sin resultados.

#### Paso 0.4 — Corregir SQL injection en `DatabaseManager`

1. Validar `_databaseName` con `^[A-Za-z0-9_]+$` antes de usarlo.
2. Sustituir la interpolación por `QUOTENAME`:
   ```sql
   DECLARE @db sysname = @DatabaseName;
   IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE name = @db)
   BEGIN
       DECLARE @sql nvarchar(max) = N'CREATE DATABASE ' + QUOTENAME(@db);
       EXEC sp_executesql @sql;
   END
   ```
3. Pasar el nombre como `SqlParameter`.

**Criterio:** un nombre con `'`, `]` o `;` es rechazado sin ejecutar SQL.

#### Paso 0.5 — Arreglar `SetPrincipal`, `Reactivar` y `PersonaId`

1. **`UsuarioRolesController.SetPrincipal`:**
   - Crear `usp_UsuarioRoles_ObtenerPorId(@Id)` que devuelva `usuario_id`.
   - Pasar ese `UsuarioId` real a `usp_UsuarioRoles_SetPrincipal`.
   - Eliminar `?? 1` y `DBNull.Value`.
2. **`UsuariosController.Reactivar`:**
   - Opción A: nuevo SP `usp_Usuarios_Reactivar(@Id)` que solo haga `UPDATE ... SET activo = 1`.
   - Opción B: cargar el registro completo y pasar los valores actuales (nunca `NULL`).
   - Ajustar `usp_Usuarios_Actualizar` para que `NULL` signifique “no modificar”, no “borrar”.
3. **`PersonaId`:**
   - `MapUsuario`: `PersonaId = reader.GetSafeInt32("persona_id")`.
   - Corregir `usp_Usuarios_Autenticar` y `usp_Usuarios_ObtenerPorId` para devolver el `persona_id` real o `NULL` si no existe.
   - Revisar el claim `personaId` en `GenerateJwtToken`.

**Criterio:**
- Reactivar un usuario conserva nombres, CI, email, unidad y cargo.
- `SetPrincipal` marca solo el usuario dueño de la asignación.
- `PATCH /reactivar` + `GET /usuarios/{id}` devuelve los mismos datos personales.

#### Paso 0.6 — Sacar `password_hash` de los SP de autenticación

1. Eliminar `password_hash` del `SELECT` de `usp_Usuarios_Autenticar` y `usp_Usuarios_ObtenerPorId`.
2. Implementar `usp_Usuarios_VerificarPassword(@Login, @PasswordHash)` o mantener `BCrypt.Verify` en C# con un SP que solo devuelva el hash a un usuario de BD con permiso restringido.
3. Restringir `EXECUTE` al rol `db_executor` y `SELECT` directo a tablas solo al DBA.

#### Paso 0.7 — Endurecer migraciones y seed de base de datos

1. **Migración 015 (histórica):** no se puede deshacer. Para instalaciones nuevas:
   - Añadir `SELECT * INTO dbo.usuarios_backup_YYYYMMDD FROM dbo.usuarios;` antes del `DROP`.
   - Envolver en `BEGIN TRY ... BEGIN CATCH ... ROLLBACK`.
   - Documentar que las instalaciones existentes deben validar que el backup exista.
2. **Migración 015 join CI:** reemplazar `TRY_CAST(p.ci AS INT) = e.CI` por una clave normalizada `VARCHAR` (`LTRIM/RTRIM`, sin guiones) y registrar las filas huérfanas en una tabla `_migracion_huerfanos` en lugar de perderlas.
3. **Seed MERGE:** reemplazar `ON target.CI = source.CI OR target.login = source.login` por una clave única determinística (por ejemplo `login`), y validar duplicados antes del `MERGE`.
4. **`schema.sql`:** eliminarlo o reemplazarlo por un script T-SQL generado desde las migraciones; no dejar documentación MySQL.
5. **`MigrateResetAsync`:** exigir `ASPNETCORE_ENVIRONMENT=Development` y una variable `ALLOW_DB_RESET=YES`; en producción lanzar excepción.
6. **`037`:** añadir `IF OBJECT_ID(...) IS NULL` para que sea idempotente.
7. Añadir `CHECK` constraints a `estado`, `prioridad`, `tipo_movimiento`, `tipo_mime` tras limpiar datos inválidos.

#### Paso 0.8 — Endurecer frontend de sesión

1. **FE-CR-03/04:** mover el JWT a cookie `HttpOnly; Secure; SameSite=Strict` emitida por `AuthController.Login`; el frontend usa `withCredentials: true`. Mientras no se migre, como mínimo:
   - No persistir el objeto `user`; hidratar con `GET /auth/profile`.
   - Guardar el token en `sessionStorage` y validar expiración.
2. **FE-CR-06:** en el interceptor 401, emitir `window.dispatchEvent(new Event('auth:session-expired'))`; `AuthContext` escucha, limpia estado y redirige a `/login?reason=expired`.
3. **FE-CR-05:** en `AdminHub`, mover el early return **después** de todos los hooks o dividir en dos componentes (`AdminSistemaHub` y `AdminTramitesHub`) y elegir en el router.
4. **FE-CR-07:** usar `React.lazy` + `Suspense` por página y `manualChunks` en `vite.config.js`.
5. Añadir `ErrorBoundary` global.

#### Paso 0.9 — Rotar secretos y limpiar DevOps

1. Rotar `MSSQL_SA_PASSWORD`, `Jwt__Key` y la contraseña de la cuenta de aplicación.
2. Crear usuario SQL `usr_tramites_app` con mínimo privilegio y dejar de usar `sa`.
3. Purgar credenciales del historial git (`git-filter-repo` o BFG) y forzar `git push --force` coordinado.
4. Reescribir `backend-dotnet/README.md` para SQL Server 2019+/2022, puerto 1433, autenticación SQL, secretos por entorno.
5. Endurecer `hacer_backup.ps1`: `WITH COMPRESSION`, `RESTORE VERIFYONLY`, rotación (7 diarios/4 semanales/12 mensuales), cifrado y copia offsite.
6. `AllowedHosts` y `Cors:AllowedOrigins` por variable de entorno, sin `*`.

**Criterio de aceptación Fase 0:**
- `dotnet build` sin errores.
- `npm run build` sin errores.
- `npm run test:e2e` (40/40) y `sprint6_seguridad_api.spec.js` (9/9) en verde.
- Pruebas manuales: anónimo no accede a adjuntos ni detalle; token sin claims devuelve 401; `admin123` ya no autentica.

---

### Fase 1 — Hallazgos altos y preparación de producción (P1) · 15–20 días-persona

#### Paso 1.1 — Autorización por objeto (ownership) y auditoría

1. En `GetById`, validar que el usuario sea creador, destinatario, origen/destino de un movimiento o pertenezca a la ubicación actual; si no, `403`.
2. Añadir un servicio `AutorizacionTramiteService` con una única regla reutilizable.
3. Revisar `Derivar`, `Retroceder`, `Atender`, `Recepcionar`, `Anular`, `Habilitar`, `Bloquear`, `Desbloquear`: el controller debe verificar `puede_operar` antes de llamar al SP, no solo confiar en el SP.
4. Registro de auditoría: `ILogger<T>` + tabla `auditoria_eventos` (usuario, acción, trámite, IP, timestamp, resultado).

#### Paso 1.2 — Validación y robustez de entrada

1. Añadir `[Required]`, `[MaxLength]`, `[RegularExpression]` a `CreateUsuarioDto`, `UpdateUsuarioDto`, `PersonaDtos`, `TramiteDtos`.
2. Validar CI con formato boliviano (`^\d{7,8}(-[A-Z0-9]{1,3})?$`).
3. `Math.Clamp(limit, 1, 200)` y `Math.Clamp(offset, 0, ...)` en todos los listados.
4. Añadir `CancellationToken` a todas las acciones y propagarlo a `SqlCommand`.
5. Sustituir `_ = _sp.ExecuteNonQueryAsync(...)` por `await` (o cola en background con `IHostedService`).
6. Reemplazar `catch { }` por `catch (Exception ex) { _logger.LogWarning(...); }`.

#### Paso 1.3 — Adjuntos y almacenamiento

1. Guardar archivos fuera del webroot, con nombre aleatorio (`Guid`), y en BD solo ruta relativa.
2. Validar MIME real (magic bytes `%PDF-`) además de la extensión.
3. Límite de tamaño y cuota por trámite.
4. Antivirus/escaneo (ClamAV o servicio institucional) antes de exponer el archivo.

#### Paso 1.4 — Rendimiento

1. Eliminar el N+1 de `UsuariosController.GetAll`: un solo SP `usp_Usuarios_ListarConRoles` con `STRING_AGG` o segundo resultset.
2. Mover filtros en memoria a SQL (`usp_Tramites_Listar`, `usp_Tramites_BusquedaAvanzada`).
3. Índices: revisar `tramites(estado, gestion)`, `movimientos(tramite_id, orden DESC)`, `adjuntos(tramite_id, activo)`.
4. Paginación keyset en bandejas grandes.
5. Cachear catálogos (`TUnidad`, `TCargo`, `roles`) con `IMemoryCache` y expiración corta.

#### Paso 1.5 — Infraestructura y hardening (según `AUDITORIA_SEGURIDAD_BASE_DE_DATOS.md`)

1. HTTPS obligatorio, HSTS, `X-Content-Type-Options`, `X-Frame-Options`, CSP.
2. Rate limiting y lockout en `/auth/login` (ASP.NET Core RateLimiter).
3. Habilitar SQL Server Audit (script §3.4 de la auditoría interna).
4. TDE en base de datos y backups cifrados.
5. Firewall: 1433 solo desde el backend.
6. Rotación de logs y alertas de errores 500.

#### Paso 1.6 — Pruebas

1. Crear proyecto `GestionDocumental.Api.Tests` con xUnit + Moq + `WebApplicationFactory`.
2. Cubrir: login, cambio de clave, SetPrincipal, Reactivar, PersonaId, autorización por rol, ownership, paginación, validación.
3. Playwright: `retries: 1` en CI, añadir Firefox/WebKit, datos de prueba por entorno.
4. Pipeline CI: build backend + build frontend + unit tests + E2E smoke + `dotnet format` + `oxlint`.

---

### Fase 2 — Deuda media, mantenibilidad y experiencia (P2) · 20–30 días-persona

1. **Dividir god components:**
   - `EscritorioVirtual` → `BandejaRecibidos`, `BandejaDespachados`, `DetalleTramite`, `AccionesTramite`.
   - `AdminHub` → `PersonasTab`, `UsuariosTab`, `RolesTab`, `EstructuraTab`, `TiposProcesoTab`.
   - `AdminTramitesHub` → `Anular`, `Habilitar`, `Bloquear`, `Reportes`.
2. **Estado global:** Zustand/Jotai para `auth`, catálogos y bandejas; eliminar prop drilling.
3. **Code splitting por ruta** y prefetch de módulos según rol.
4. **DTOs y capa de servicio backend:** sacar la lógica de `TramitesController` (1380 líneas) a `Services/TramiteService`; usar DTOs en lugar de entidades EF en `RolesController` e `InstitucionalController`.
5. **FluentValidation** para reglas cruzadas.
6. **Accesibilidad:** `role="dialog"`, `aria-modal`, focus trap, navegación por teclado, `aria-label` en navbar.
7. **i18n:** extraer strings a `es.json` (aunque solo haya español, facilita mantenimiento).
8. **Formato y lint:** `dotnet format`, reglas oxlint, Prettier, husky/pre-commit.
9. **Documentación:** actualizar `README.md` (árbol real, SQL Server, secretos, credenciales de prueba), `backend-dotnet/README.md`, `.env.example` (puerto 5000, no 4000).
10. **Eliminar hardcodeos:** `CANALES_CMS` a configuración/BD; magic strings de roles a constantes compartidas.

---

### Fase 3 — Baja prioridad y cierre (P3) · 5–10 días-persona

1. Revisar nombres inconsistentes (`Ult` vs `Ultimo`, `TipoCategoria`).
2. Eliminar imports y archivos sin uso (`PlaceholderView` si ya no se usa, `hero.png` si no se referencia).
3. Añadir `ErrorBoundary` por módulo y pantalla de error 500 amigable.
4. Añadir `Suspense` con skeletons.
5. Documentar decisiones de arquitectura (ADR) para el flujo CMS.
6. Checklist de despliegue firmado: variables, certificados, backups, monitoreo, plan de rollback.
7. Completar RF-12.5 y RF-12.10 (reportes confidenciales / concluidos) si el CMS los confirma.

---

## 4. Orden recomendado de PRs

| PR | Contenido | Riesgo | Dependencias |
| :---: | :--- | :---: | :--- |
| 1 | Migración y hashing de contraseñas + seed + tests | Alto | Ninguna |
| 2 | Adjuntos autenticados + saneo de nombres/rutas | Alto | Ninguna |
| 3 | Eliminación de fallbacks de ubicación y defaults de SP | Alto | PR 1 |
| 4 | `SetPrincipal`, `Reactivar`, `PersonaId` | Medio | PR 3 |
| 5 | SQLi `DatabaseManager` + guard de `migrate reset` | Bajo | Ninguna |
| 6 | Endurecimiento de migraciones/seed/schema | Medio | PR 1, 4 |
| 7 | Sesión frontend: cookie/HttpOnly, profile, 401, hooks, lazy | Alto | PR 1 |
| 8 | Secretos: rotación, git history, README, backups | Medio | PR 1 |
| 9 | Ownership + auditoría + validación + CancellationToken | Medio | PR 3 |
| 10 | N+1, índices, paginación, cache | Bajo | PR 9 |
| 11 | Tests unitarios/CI + Playwright multi-browser | Bajo | PR 1–10 |
| 12 | Refactor de componentes y deuda media | Bajo | PR 9 |

---

## 5. Verificación y comandos

```bash
# Backend
dotnet build backend-dotnet/GestionDocumental.Api/GestionDocumental.Api.csproj --nologo
dotnet test backend-dotnet/GestionDocumental.sln

# Frontend
cd frontend
npm ci
npm run build
npm run lint
npx playwright test --reporter=list

# Migraciones (con secretos exportados)
export ConnectionStrings__DefaultConnection='...'
export Jwt__Key='...'
dotnet run --project backend-dotnet/GestionDocumental.Api -- migrate status
dotnet run --project backend-dotnet/GestionDocumental.Api -- migrate up
```

**Consultas de verificación SQL:**

```sql
-- No debe quedar texto plano
SELECT COUNT(*) FROM dbo.TEmpleados WHERE password_hash NOT LIKE '$2%';

-- No debe quedar hash expuesto en SP
SELECT OBJECT_NAME(object_id) FROM sys.sql_modules
WHERE definition LIKE '%password_hash%'
  AND OBJECT_NAME(object_id) IN ('usp_Usuarios_Autenticar','usp_Usuarios_ObtenerPorId');

-- Defaults inseguros
SELECT OBJECT_NAME(object_id) FROM sys.parameters
WHERE name IN ('@UserId','@UbicacionId') AND has_default_value = 1;

-- Constraints de estado
SELECT name FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID('dbo.tramites');
```

---

## 6. Riesgos y decisiones pendientes

1. **Texto plano “por requerimiento institucional”:** es la decisión más riesgosa del proyecto. Si el CMS la mantiene, debe existir aceptación de riesgo firmada y compensaciones (red restringida, TDE, auditoría, rotación). Técnicamente no es apta para producción.
2. **Migración 015 ya aplicada:** no se puede “deshacer”; el plan solo puede compensar con backups y documentación. Verificar si existe un `.bak` previo.
3. **Migración 050 de contraseñas:** si se rehashea sin forzar reset, los usuarios no podrán entrar; coordinar ventana de mantenimiento y comunicación.
4. **Cookie HttpOnly:** requiere cambios en `AuthController` (setear cookie) y en CORS (`AllowCredentials` ya está). Si el frontend y backend están en dominios distintos, definir `SameSite=None; Secure`.
5. **Cuenta `sa`:** cambiarla puede romper scripts locales y `docker-compose`; hacerlo en una ventana controlada y actualizar `.env`.
6. **Historial git:** la purga reescribe commits; coordinar con el equipo y respaldar el repo antes.
7. **Alcance de los 168 hallazgos:** el documento solo detalla ~30. Solicitar el **anexo completo** a los auditores para cerrar los 138 restantes con trazabilidad.
8. **Reportes retirados (migración 040):** confirmar con el CMS si “reporte global” y “supervisión SLA” deben volver; hoy están fuera del alcance.

---

## 7. Checklist final de aceptación

### Seguridad
- [ ] Contraseñas BCrypt, sin texto plano en BD, seed ni código.
- [ ] Sin `userId = 1`, `ubicacionId = 3/1` ni defaults inseguros en SP.
- [ ] Adjuntos y Hoja de Ruta requieren autenticación y autorización por objeto.
- [ ] Sin secretos en git, `appsettings`, frontend ni README.
- [ ] `sa` reemplazado por usuario de mínimo privilegio.
- [ ] Rate limiting, lockout, HTTPS/HSTS, cabeceras y auditoría SQL activos.
- [ ] `DatabaseManager` sin interpolación de nombres.
- [ ] `SetPrincipal`, `Reactivar` y `PersonaId` corregidos.

### Calidad
- [ ] `dotnet build` y `npm run build` sin errores.
- [ ] Tests unitarios backend y E2E Playwright en verde.
- [ ] Sin god components >1000 líneas.
- [ ] Code splitting y `ErrorBoundary`.
- [ ] Lint/formato en CI.

### Base de datos
- [ ] Sin `DROP TABLE` sin backup.
- [ ] `MERGE` determinístico.
- [ ] Migraciones idempotentes y `schema.sql` coherente con SQL Server.
- [ ] `CHECK` constraints en estados y tipos.
- [ ] Backups con compresión, verificación, rotación y copia offsite.

### Operación
- [ ] README y runbook actualizados.
- [ ] Variables de entorno documentadas.
- [ ] Plan de rollback probado.
- [ ] Aceptación formal de riesgos residuales.

---

## 8. Estimación global

| Fase | Duración | Resultado |
| :--- | :---: | :--- |
| Fase 0 — P0 | 10–15 días | Piloto interno controlado |
| Fase 1 — P1 | 15–20 días | Producción limitada con funcionarios |
| Fase 2 — P2 | 20–30 días | Producción estable y mantenible |
| Fase 3 — P3 | 5–10 días | Cierre y documentación |
| **Total** | **50–75 días-persona** | Producción institucional |

La estimación es coherente con las 30/60/90 días y ~100 días-persona sugeridas por la auditoría, pero prioriza primero los bloqueantes que permiten un piloto seguro.
