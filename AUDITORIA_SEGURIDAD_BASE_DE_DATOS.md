# INFORME DE AUDITORÍA DE SEGURIDAD Y HARDENING DE BASE DE DATOS

**Sistema Auditado:** Sistema de Gestión Documental y Trámites — Concejo Municipal de Sucre (CMS)  
**Motor de Base de Datos:** Microsoft SQL Server 2025 (RTM-GDR) (KB5128492) - 17.0.1145.4 (X64)  
**Base de Datos Activa:** `DB_TRAMITES_EXTERNOS`  
**Entorno de Auditoría:** Local / Desarrollo Institucional  
**Fecha:** 25 de Noviembre de 2026 (revisión integral Sprint 6 y estabilización final)<br>
**Rol Auditor:** DBA Senior & Especialista en Ciberseguridad Defensiva  
**Alcance de esta revisión:** Instancia de BD, esquema y procedimientos almacenados, capa de acceso a datos, autorización de la API REST, matriz de rutas del frontend, pruebas E2E de seguridad y corrección de fallbacks de identidad y mensajes de excepción.

---

## 1. Resumen Ejecutivo de Hallazgos

Se realizó una auditoría de seguridad integral y a profundidad cubriendo la configuración de la instancia de base de datos, el esquema relacional, los procedimientos almacenados y la capa de acceso a datos en la API REST (`ASP.NET Core / .NET 8`). La revisión de Sprint 6 amplía el análisis a la autorización por rol y a las pruebas E2E de seguridad, con un total de **18 hallazgos** (SEC-01…SEC-18). De ellos, cuatro fueron mitigados en código durante este sprint (SEC-08, SEC-10, SEC-13 y SEC-15); SEC-12 y SEC-16 quedaron con mitigación parcial y el resto permanece pendiente.

```mermaid
pie title Distribución de Hallazgos por Nivel de Riesgo
    "Crítico (Requiere acción inmediata)" : 3
    "Alto (Riesgo severo de compromiso)" : 5
    "Medio (Mejora de postura defensiva)" : 8
    "Bajo (Higiene de código / buenas prácticas)" : 2
```

### Matriz de Hallazgos

| ID | Vector | Hallazgo | Severidad | Estado |
| :--- | :--- | :--- | :---: | :---: |
| **SEC-01** | Exposición y Privacidad | Almacenamiento y validación de contraseñas en **Texto Plano** | 🔴 **CRÍTICO** | Vulnerable |
| **SEC-02** | Gestión de Accesos | Uso de la cuenta de superadministrador `sa` en cadenas de conexión | 🔴 **CRÍTICO** | Vulnerable |
| **SEC-03** | Auditoría y Monitoreo | **Cero auditorías activas** a nivel de servidor o base de datos | 🔴 **CRÍTICO** | Vulnerable |
| **SEC-04** | Exposición de Credenciales | Claves JWT y contraseñas SQL hardcodeadas en repositorio git | 🟠 **ALTO** | ⚠️ Mitigado parcial (secretos en entorno; rotación e historial pendientes) |
| **SEC-05** | Configuración de Red | Puerto 1433 escuchando en `0.0.0.0` (todas las interfaces de red) | 🟠 **ALTO** | Vulnerable |
| **SEC-06** | Acceso y Tránsito | Conexiones sin cifrado TLS forzado (`Encrypt=False;TrustServerCertificate=True`) | 🟠 **ALTO** | Vulnerable |
| **SEC-07** | Privacidad de Datos | Cifrado en reposo ausente (TDE inactivo) en tablas con PII | 🟠 **ALTO** | Vulnerable |
| **SEC-08** | Control de Acceso | Fallback inseguro de identidad (`userId = 1`) en carga de archivos y trámites | 🟡 **MEDIO** | ✅ Mitigado |
| **SEC-09** | Políticas de Acceso | Expiración de contraseña deshabilitada para la cuenta `sa` | 🟡 **MEDIO** | Vulnerable |
| **SEC-10** | Configuración de Servidor | Exposición incondicional de Swagger, información de infraestructura y detalles de excepciones | 🟡 **MEDIO** | ✅ Mitigado en código |
| **SEC-11** | Privacidad | Almacenamiento de rutas físicas absolutas del servidor en la BD | 🟡 **MEDIO** | Vulnerable |
| **SEC-12** | Consultas SQL | Búsquedas `LIKE` con comodines sin escape de caracteres especiales | 🟢 **BAJO** | Mitigado parcial |
| **SEC-13** | Control de Acceso | Detalle interno de trámite (`GET /api/tramites/{id}`) accesible sin token | 🟡 **MEDIO** | ✅ Mitigado |
| **SEC-14** | Control de Acceso | Descarga/visualización anónima de adjuntos PDF (IDOR) | 🟡 **MEDIO** | ⚠️ Pendiente (riesgo aceptado temporalmente) |
| **SEC-15** | Privilegios | Controladores administrativos sin restricción por rol | 🟡 **MEDIO** | ✅ Mitigado |
| **SEC-16** | Configuración de Red | `AllowedHosts: "*"` y orígenes CORS aún no parametrizados por entorno | 🟢 **BAJO** | Mitigado parcial |
| **SEC-17** | Autenticación | Contraseñas seed débiles y ausencia de rate limiting / bloqueo | 🟠 **ALTO** | ⚠️ Pendiente |
| **SEC-18** | Tránsito y cabeceras | Perfil HTTP sin HTTPS forzado ni cabeceras de seguridad | 🟡 **MEDIO** | ⚠️ Pendiente |

### Matriz de autorización vigente en la API (Sprint 6)

El control de acceso se resolvió con atributos `[Authorize]` en los controladores y con una única matriz de rutas en el frontend (`frontend/src/config/permissions.js`). El rol que autoriza es siempre el **rol activo del JWT**, nunca los roles secundarios.

| Endpoint / controlador | Anónimo | Roles o condición autorizada | Observación |
| :--- | :---: | :--- | :--- |
| `POST /api/auth/login` | ✅ | — | Emite JWT con `rolId`, `rolCodigo` y `ubicacionOrgId` del rol activo. |
| `GET /api/auth/profile`, `POST /api/auth/change-password`, `POST /api/auth/switch-role` | ❌ | Cualquier usuario autenticado | `switch-role` valida que el rol y la oficina estén asignados al usuario. |
| `GET /api/health` | ✅ | — | Detalle de motor/servidor solo en Development (SEC-10). |
| `GET /api/tramites/public/consulta` | ✅ | — | RF-09; consulta parametrizada con `SqlParameter`. |
| `GET /api/tramites/**` (resto) | ❌ | Cualquier usuario autenticado | Incluye el detalle `{id}` antes anónimo (SEC-13). El filtro por oficina depende de los procedimientos almacenados. |
| `POST/GET/DELETE /api/tramites/{id}/adjuntos` | ❌ | Cualquier usuario autenticado | Solo PDF. |
| `GET|HEAD /api/adjuntos/{id}/descargar`, `GET /api/adjuntos/{id}/ver` | ✅ | — | **SEC-14:** sigue anónimo; pendiente de enlace firmado/token. |
| `GET /api/reportes/pendientes-funcionario` | ❌ | Autenticado; `ADMIN_SISTEMA`/`ADMIN_TRAMITES` ven cualquier funcionario, los demás solo su oficina | Control por claim `ubicacionOrgId`. |
| `GET /api/roles`, `/api/usuario-roles`, `/api/personas` | ❌ | `ADMIN_SISTEMA` | Antes cualquier autenticado (SEC-15). |
| `GET /api/usuarios`, `/api/ubicaciones` | ❌ | `ADMIN_SISTEMA`, `ADMIN_TRAMITES` | Lectura. |
| Escrituras en `/api/usuarios`, `/api/ubicaciones` | ❌ | `ADMIN_SISTEMA` | Crear, editar, baja, reactivar y reset de clave. |
| `GET /api/tipos-proceso` | ❌ | `ADMIN_SISTEMA`, `ADMIN_TRAMITES`, `VENTANILLA_UNICA` | Necesario para el formulario de Ventanilla. |
| Escrituras en `/api/tipos-proceso` | ❌ | `ADMIN_SISTEMA`, `ADMIN_TRAMITES` | `VENTANILLA_UNICA` solo lectura. |
| `GET /api/institucional/**` | ❌ | Cualquier usuario autenticado | Catálogos de unidades, cargos y empleados. |
| Escrituras en `/api/institucional/**` | ❌ | `ADMIN_SISTEMA` | Unidades y cargos. |
| `/swagger/**` y `/` | Solo Development | — | La API explorer no se registra fuera de Development (SEC-10). |

---

## 2. Análisis Detallado por Vector de Seguridad

### Vector 1: Gestión de Accesos y Autenticación
1. **Uso de la cuenta `sa` por la aplicación (SEC-02):**
   - **Evidencia original:** `appsettings.json`, `appsettings.Development.json` y los fallbacks de `Program.cs` contenían la contraseña `sa` en texto plano. Tras la estabilización, la cadena se lee solo desde `ConnectionStrings__DefaultConnection` (ver §3.3).
   - **Riesgo:** Violación directa del principio de mínimo privilegio (*Least Privilege*). Si la API web es vulnerada o presenta una falla de ejecución de código, el atacante obtiene control total como `sysadmin` sobre el sistema operativo y todas las bases de datos del servidor.
2. **Cifrado en tránsito deshabilitado (SEC-06):**
   - **Evidencia:** Las cadenas de conexión configuran `Encrypt=False` y `TrustServerCertificate=True`.
   - **Riesgo:** Permite ataques de intercepción de tráfico (*Man-in-the-Middle*) en la red local o corporativa, exponiendo credenciales y datos confidenciales de trámites.
3. **Fallback inseguro de autorización (SEC-08) — MITIGADO:**
   - **Evidencia original:** `AdjuntosController.cs` asignaba `userId = 1` cuando el claim no era numérico; `TramitesController.cs` repetía el patrón en 16 puntos (bandeja, derivación, recepción, anulación, bloqueo, etc.) y `GetById` dejaba `userId = 0` sin validar.
   - **Corrección aplicada en Sprint 6:** `AdjuntosController` valida el claim y devuelve `401`; `TramitesController` centralizó la misma validación en el helper privado `ResolverUsuario(out int userId)`, invocado en los 17 puntos de identidad:
     ```csharp
     private IActionResult? ResolverUsuario(out int userId)
     {
         var userIdClaim = User.FindFirst("userId")?.Value ?? User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
         if (!int.TryParse(userIdClaim, out userId) || userId <= 0)
         {
             return Unauthorized(ApiResponse.ErrorResult("No se pudo identificar al usuario autenticado."));
         }

         return null;
     }
     ```
   - **Verificación:** token con firma alterada → `401` en `/auth/profile` y `/personas` (caso 2); JWT **firmado correctamente** pero sin `userId`/`sub` → `401` en `/tramites/bandeja` y `/auth/profile` (caso 9). Ya no queda ningún `userId = 1` en los controladores.

---

### Vector 2: Vulnerabilidades de Inyección y Consultas (SQLi)
1. **Evaluación de Inyección SQL: Positiva / Seguro:**
   - La arquitectura de acceso a datos en `DB_TRAMITES_EXTERNOS` delega las operaciones a procedimientos almacenados (`usp_Tramites_Listar`, `usp_Usuarios_Autenticar`, `usp_Tramites_ConsultaPublica`, etc.).
   - En la capa C# (`StoredProcedureService.cs`), todas las llamadas emplean colecciones de `SqlParameter` fuertemente tipados.
   - En la base de datos no se identificaron procedimientos que armen cadenas de ejecución dinámica (`EXEC(@sql)` o `sp_executesql`) con entradas de usuario.
2. **Uso de Wildcards en cláusulas LIKE (SEC-12):**
   - **Evidencia:** `t.numero_correlativo LIKE '%' + @Search + '%'`.
   - **Riesgo:** Aunque no permite ejecutar comandos SQL arbitrarios, el no sanitizar caracteres comodín (`%`, `_`, `[`) permite a un atacante alterar los patrones de búsqueda o generar consultas de alto consumo computacional (*Query Exhaustion*).
   - **Verificación Sprint 6:** los payloads `' OR 1=1--`, `CM-1/2026'; DROP TABLE dbo.tramites;--` y `%' OR '%'='` enviados a `/api/tramites/public/consulta` devolvieron `404` sin excepciones de SQL ni `500`; la consulta legítima posterior sigue `200`. La parametrización con `SqlParameter` se mantiene.

---

### Vector 3: Exposición y Privacidad de Datos
1. **Contraseñas almacenadas en Texto Plano (SEC-01):**
   - **Evidencia en `AuthService.cs`:**
     ```csharp
     // Comparación directa en texto plano (requerimiento institucional CMS)
     if (!string.IsNullOrEmpty(storedPassword) && (storedPassword == inputPassword || storedPassword == request.Password))
     {
         passwordValid = true;
     }
     ```
     ```csharp
     // Guardar directamente en texto plano sin hash según requerimiento
     string newPassword = request.NewPassword.Trim();
     await _sp.ExecuteNonQueryAsync("dbo.usp_Usuarios_CambiarPassword", ..., new SqlParameter("@PasswordHash", SqlDbType.NVarChar, 255) { Value = newPassword });
     ```
   - **Evidencia en `UsuariosController.cs`:**
     ```csharp
     string? passwordHash = !string.IsNullOrWhiteSpace(dto.Password) ? dto.Password.Trim() : null;
     ```
   - **Riesgo:** Cualquier volcado no autorizado de la tabla `dbo.TEmpleados` expone de forma inmediata las contraseñas de todos los funcionarios y concejales.
2. **Cifrado en reposo ausente (TDE) (SEC-07):**
   - **Evidencia:** La consulta a `sys.dm_database_encryption_keys` arrojó 0 bases cifradas.
   - **Riesgo:** Las tablas `dbo.personas`, `dbo.TEmpleados` y `dbo.tramites` almacenan datos personales sensibles (Cédulas de Identidad, números telefónicos, correos, domicilios y documentos institucionales). Los archivos `.mdf`, `.ldf` y respaldos `.bak` se encuentran en texto binario plano sin cifrado criptográfico.
3. **Exposición de rutas internas del servidor (SEC-11):**
   - **Evidencia:** En `AdjuntosController.cs`, la columna `RutaArchivo` guarda rutas absolutas del servidor (ej. `C:\Users\TEC_DB\...`).

---

### Vector 4: Configuración del Servidor de Base de Datos
1. **Exposición del puerto de red (SEC-05):**
   - **Evidencia:** `netstat -ano` confirmó que SQL Server escucha en `0.0.0.0:1433` y `[::]:1433`.
   - **Riesgo:** El puerto está abierto hacia cualquier interfaz de red local o Wi-Fi sin estar acotado a `127.0.0.1` o restringido por firewall perimetral.
2. **Parámetros CIS evaluados favorablemente:**
   - `xp_cmdshell` = 0 (Deshabilitado).
   - `Ole Automation Procedures` = 0 (Deshabilitado).
   - `cross db ownership chaining` = 0 (Deshabilitado).
   - `clr enabled` = 0 (Deshabilitado).
   - Usuario `guest` sin permiso `CONNECT` en `DB_TRAMITES_EXTERNOS`.

---

### Vector 5: Auditoría, Logging y Monitoreo
1. **Auditoría inactiva a nivel de motor (SEC-03):**
   - **Evidencia:** Consulta a `sys.server_audits` arrojó **0 auditorías**.
   - **Riesgo:** No existe registro forense ante:
     - Intentos fallidos de autenticación (ataques de fuerza bruta).
     - Modificaciones de permisos (`GRANT`, `REVOKE`, `DENY`).
     - Creación, modificación o borrado de objetos (`DROP TABLE`, `ALTER PROCEDURE`).
     - Cambios en membresías de roles de servidor y base de datos.
2. **Fuga de información técnica (SEC-10) — MITIGADO EN CÓDIGO:**
   - **Evidencia original:** `HealthController.cs` exponía el nombre del servidor, versión del motor y mensajes de excepción en HTTP 500; `Program.cs` registraba Swagger en todos los entornos; unos 38 `catch` de los controladores devolvían `ex.Message` (con nombres de procedimientos, columnas y stacks de SQL Server) directamente en la respuesta JSON.
   - **Corrección Sprint 6:** `Program.cs` solo llama a `UseSwagger`/`UseSwaggerUI` y mapea `/` cuando `app.Environment.IsDevelopment()`. `HealthController` inyecta `IWebHostEnvironment` y, fuera de Development, sustituye `server`, `databaseName`, `engine` y `error` por valores genéricos (`"No divulgado"`, `"Motor de base de datos institucional"`, `"Error interno de conexión."`).
   - **Estabilización final:** se añadió `DTOs/Common/ApiErrorHelper.cs` con `MensajeSeguro(Exception)`. Conserva el mensaje de los `THROW` de negocio (`SqlException.Number` 50000–50059, necesarios para que la interfaz muestre reglas como «concluir la elaboración del informe») y sustituye cualquier otra excepción por un mensaje neutro, enviando el detalle a `Console.Error` solo en el servidor. Se aplicó en `TramitesController` y en `Reportes`, `Roles`, `Usuarios`, `Personas`, `UsuarioRoles`, `TiposProceso`, `Ubicaciones` e `Institucional`. El único `ex.Message` restante es el de `/api/health` en modo Development.
   - **Estado:** mitigado en código. En el entorno local de desarrollo Swagger y el detalle de `/api/health` siguen visibles por diseño; la verificación en Producción debe hacerse con `ASPNETCORE_ENVIRONMENT=Production`.

---

### Vector 6: Control de acceso y exposición de la API (revisión Sprint 6)

1. **Detalle interno sin autenticación (SEC-13) — MITIGADO:**
   - **Evidencia previa:** `GET /api/tramites/{id}` tenía `[AllowAnonymous]`. Medición antes del cambio: `200` anónimo.
   - **Corrección:** el endpoint pasó a `[Authorize]`; `GET /api/tramites/public/consulta` se mantuvo público y parametrizado (RF-09).
   - **Verificación:** anónimo `/api/tramites/1` → `401`; anónimo `/api/tramites/public/consulta?correlativo=CM-1/2026` → `200`.

2. **Descarga anónima de adjuntos (SEC-14) — PENDIENTE:**
   - **Evidencia:** `GET|HEAD /api/adjuntos/{id}/descargar` y `GET /api/adjuntos/{id}/ver` siguen `[AllowAnonymous]` y responden `200` sin token; listar, subir y eliminar adjuntos responden `401`. Como el identificador es secuencial, existe riesgo de acceso directo a objetos (IDOR) sobre documentos de otros trámites.
   - **Decisión:** no se implementó descarga con token en este sprint; se documenta como riesgo aceptado temporalmente y debe resolverse antes del despliegue en producción (enlace firmado de corta duración o validación de permisos por trámite).

3. **Controladores administrativos sin restricción de rol (SEC-15) — MITIGADO:**
   - **Evidencia previa:** `jcervantes` (`FUNCIONARIO` + `ADMIN_TRAMITES` secundario) obtenía `200` en `/api/personas`, `/api/usuarios`, `/api/roles`, `/api/ubicaciones` y `/api/tipos-proceso`.
   - **Corrección:** `RolesController`, `UsuarioRolesController` y `PersonasController` → `ADMIN_SISTEMA`; `UsuariosController` y `UbicacionesController` → lectura `ADMIN_SISTEMA,ADMIN_TRAMITES`, escrituras `ADMIN_SISTEMA`; `TiposProcesoController` → lectura `ADMIN_SISTEMA,ADMIN_TRAMITES,VENTANILLA_UNICA`, escrituras `ADMIN_SISTEMA,ADMIN_TRAMITES`; `InstitucionalController` → lectura para cualquier autenticado, escrituras `ADMIN_SISTEMA`.
   - **Verificación:** `jcervantes` → `/personas` `403`; tras switch a `ADMIN_TRAMITES` → `/usuarios` `200` y `/personas` `403`; `cargo054` → `/tipos-proceso` `403` y tras switch a `VENTANILLA_UNICA` → `200` (escritura `403`); `admin` → `/personas` y `/roles` `200`. El switch a una oficina no asignada (`22` para `jcervantes`) devuelve `400`.
   - **Frontend:** la matriz única vive en `frontend/src/config/permissions.js`; los roles secundarios no habilitan rutas ni enlaces de menú.

4. **CORS y AllowedHosts (SEC-16) — MITIGADO PARCIAL:**
   - **Evidencia:** `Cors:AllowedOrigins` define una lista explícita (`localhost:5173`, `127.0.0.1:5173`, `localhost:3000`). Con `Origin: http://evil.example` la API no devuelve `Access-Control-Allow-Origin`; con `http://localhost:5173` sí lo refleja. Persiste `"AllowedHosts": "*"` en `appsettings.json` y los orígenes aún no se parametrizan por entorno.
   - **Recomendación:** fijar `AllowedHosts` y `Cors:AllowedOrigins` mediante variables de entorno en producción; nunca usar comodín.

5. **Contraseñas seed y rate limiting (SEC-17) — PENDIENTE:**
   - **Evidencia:** las cuentas del seed usan una contraseña única por login (`Cms2026!<login>#`) pero siguen almacenadas en texto plano; `AuthController.Login` no registra intentos fallidos, no aplica retardo progresivo ni bloqueo, y `Jwt:ExpiresInHours = 24`. La política de contraseñas en texto plano ya está documentada en SEC-01.
   - **Verificación:** contraseña incorrecta → `401` sin token; correcta → `200` con JWT. No existe evidencia de limitación de intentos en el pipeline.
   - **Recomendación:** combinar con la migración a hash (Paso 3), forzar cambio de clave inicial y añadir rate limiting/lockout antes de exponer la API.

6. **HTTPS y cabeceras de seguridad (SEC-18) — PENDIENTE:**
   - **Evidencia:** el perfil `http` de `launchSettings.json` publica solo `http://localhost:5000`; `RequireHttpsMetadata = false`; no hay `UseHttpsRedirection`, HSTS, `X-Content-Type-Options`, `X-Frame-Options` ni `Content-Security-Policy`.
   - **Recomendación:** publicar bajo TLS con certificado institucional, activar redirección HTTPS/HSTS y añadir cabeceras de seguridad en el reverse proxy o en el middleware de la API.

---

## 3. Plan de Mitigación y Hardening Inmediato

### Paso 1: Creación de Usuario con Mínimo Privilegio (T-SQL)
Ejecutar en SQL Server Management Studio o mediante `sqlcmd`:

```sql
USE [master];
GO

-- 1. Crear Login exclusivo para la API (reemplazar password por uno institucional seguro)
IF NOT EXISTS (SELECT name FROM sys.sql_logins WHERE name = 'usr_tramites_app')
BEGIN
    CREATE LOGIN [usr_tramites_app] 
    WITH PASSWORD = N'<contraseña-segura-institucional>',
         CHECK_POLICY = ON, 
         CHECK_EXPIRATION = OFF;
END
GO

USE [DB_TRAMITES_EXTERNOS];
GO

-- 2. Crear usuario de base de datos
IF NOT EXISTS (SELECT name FROM sys.database_principals WHERE name = 'usr_tramites_app')
BEGIN
    CREATE USER [usr_tramites_app] FOR LOGIN [usr_tramites_app];
END
GO

-- 3. Crear rol para ejecución de Stored Procedures
IF NOT EXISTS (SELECT name FROM sys.database_principals WHERE name = 'db_executor' AND type = 'R')
BEGIN
    CREATE ROLE [db_executor];
END
GO

-- 4. Asignar ÚNICAMENTE permiso de ejecución (Principio de Mínimo Privilegio)
GRANT EXECUTE TO [db_executor];
ALTER ROLE [db_executor] ADD MEMBER [usr_tramites_app];

-- 5. Denegar explícitamente alteración de esquema
DENY ALTER TO [usr_tramites_app];
DENY VIEW DEFINITION TO [usr_tramites_app];
GO
```

---

### Paso 2: Actualización de Conexión y Forzado de Cifrado TLS
Definir la cadena mediante la variable de entorno `ConnectionStrings__DefaultConnection` (el proyecto ya no lee secretos desde `appsettings.json`):

```bash
export ConnectionStrings__DefaultConnection='Server=127.0.0.1,1433;Database=DB_TRAMITES_EXTERNOS;User Id=usr_tramites_app;Password=<contraseña-segura-institucional>;Encrypt=True;TrustServerCertificate=True;MultipleActiveResultSets=True;'
```

---

### Paso 3: Corrección Criptográfica en C# (`AuthService.cs`)
Eliminar la comparación y guardado en texto plano, aplicando **BCrypt** de forma obligatoria:

```csharp
// Modificación en AuthService.ChangePasswordAsync:
string hashedPassword = BCrypt.Net.BCrypt.HashPassword(request.NewPassword.Trim(), workFactor: 11);

await _sp.ExecuteNonQueryAsync(
    "dbo.usp_Usuarios_CambiarPassword",
    new SqlParameter("@Id", SqlDbType.Int) { Value = userId },
    new SqlParameter("@PasswordHash", SqlDbType.NVarChar, 255) { Value = hashedPassword }
);
```

```csharp
// Modificación en AuthService.LoginAsync:
bool passwordValid = false;
var storedPassword = user.PasswordHash?.Trim();

if (!string.IsNullOrEmpty(storedPassword))
{
    // Solo verificar mediante hash criptográfico
    try
    {
        passwordValid = BCrypt.Net.BCrypt.Verify(request.Password, storedPassword);
    }
    catch
    {
        passwordValid = false;
    }
}
```

---

### Paso 4: Habilitar SQL Server Audit a Nivel de Servidor (T-SQL)
Ejecutar para activar el registro inmutable de eventos críticos:

```sql
USE [master];
GO

-- 1. Crear especificación de auditoría hacia archivo local protegido
CREATE SERVER AUDIT [Auditoria_Seguridad_Instancia]
TO FILE 
(
    FILEPATH = N'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\Log\',
    MAXSIZE = 100 MB,
    MAX_ROLLOVER_FILES = 10,
    RESERVE_DISK_SPACE = OFF
)
WITH (QUEUE_DELAY = 1000, ON_FAILURE = CONTINUE);
GO

-- 2. Registrar eventos de accesos y modificaciones de privilegios
CREATE SERVER AUDIT SPECIFICATION [Auditoria_Eventos_Criticos]
FOR SERVER AUDIT [Auditoria_Seguridad_Instancia]
    ADD (FAILED_LOGIN_GROUP),
    ADD (SUCCESSFUL_LOGIN_GROUP),
    ADD (APPLICATION_ROLE_CHANGE_PASSWORD_GROUP),
    ADD (SERVER_ROLE_MEMBER_CHANGE_GROUP),
    ADD (DATABASE_ROLE_MEMBER_CHANGE_GROUP),
    ADD (SCHEMA_OBJECT_CHANGE_GROUP);
GO

-- 3. Activar la auditoría
ALTER SERVER AUDIT [Auditoria_Seguridad_Instancia] WITH (STATE = ON);
ALTER SERVER AUDIT SPECIFICATION [Auditoria_Eventos_Criticos] WITH (STATE = ON);
GO
```

---

## 3.1 Verificación E2E de seguridad (Sprint 6)

Se añadió `frontend/e2e/sprint6_seguridad_api.spec.js` con 9 casos de solo lectura ejecutados contra la API real (`http://localhost:5000/api`) y usuarios del seed. Resultado: **9/9 en verde**.

| Caso E2E | Resultado | Hallazgo cubierto |
| :--- | :---: | :--- |
| 1. Anónimo: consulta pública disponible; 12 endpoints protegidos devuelven `401` | ✅ | SEC-13, SEC-15 |
| 2. JWT con firma manipulada rechazado (`401`) | ✅ | SEC-08, SEC-13 |
| 3. Multi-rol: rol activo autoriza; secundarios no escalan (`403`) | ✅ | SEC-15 |
| 4. Switch de rol a oficina no asignada rechazado (`400`) | ✅ | SEC-15 |
| 5. Consulta pública parametrizada e inyección SQL (`404`, sin `500` ni stack trace) | ✅ | SEC-12 |
| 6. Contraseña inválida sin token (`401`) | ✅ | SEC-01, SEC-17 |
| 7. Adjuntos: listar/subir `401`; descargar/ver `200` (documenta SEC-14) | ✅ | SEC-14 |
| 8. CORS: origen autorizado reflejado; origen externo sin cabecera | ✅ | SEC-16 |
| 9. JWT con firma válida pero sin `userId`/`sub`: `401` en bandeja y perfil | ✅ | SEC-08 |

Comandos ejecutados:

```bash
dotnet run --project backend-dotnet/GestionDocumental.Api/GestionDocumental.Api.csproj -- migrate:up   # migración 049 aplicada
dotnet build backend-dotnet/GestionDocumental.Api/GestionDocumental.Api.csproj --nologo             # 0 errores, 0 advertencias
npm run build                                                                                        # build OK (warning de chunk >500 kB, fuera de alcance)
npx playwright test e2e/sprint6_seguridad_api.spec.js --reporter=list                                # 9/9
npx playwright test --reporter=list                                                                   # 40/40
```

### 3.2 Estabilización final (fallo funcional y saneamiento)

- **Alcance por oficina corregido:** `usp_Tramites_BusquedaAvanzada` mezclaba `ubicacion_actual_id` con `ubicacion_org_id`, por lo que un funcionario de la oficina 1 veía trámites ya derivados a la oficina 6 (`Expected: 1`, `Received: 6`). Según §5.3 de los requerimientos se mantuvo **solo la ubicación actual**. Se corrigió la migración `039` para instalaciones nuevas y se añadió `049_fix_busqueda_avanzada_ubicacion_actual.sql` para la base existente (el runner no reejecuta migraciones ya aplicadas). El caso 5 de `sprint5_busqueda_proceso_estado.spec.js` pasa y la suite completa quedó en **40/40**.
- **Sanitización de excepciones:** las respuestas de error ya no exponen mensajes SQL internos salvo los `THROW` de reglas de negocio (50000–50059), que se conservan para el circuito CMS. El detalle técnico queda únicamente en los logs del servidor.

### 3.3 Externalización de secretos (SEC-04)

- `appsettings.json` y `appsettings.Development.json` ya no contienen la cadena de conexión ni la clave JWT. Se eliminaron los fallbacks hardcodeados de `Program.cs`, `AuthService.cs`, `DatabaseManager.cs` y `StoredProcedureService.cs`; la contraseña `sa` también se quitó de `docker-compose.yml`, el script de seed, el README y la pantalla de estado del frontend.
- La API exige `ConnectionStrings__DefaultConnection` y `Jwt__Key`. `SecretosRequeridos` centraliza la validación y se usa también para firmar el JWT, de modo que emisión y validación comparten la misma clave. Si falta alguna variable, el arranque falla con un mensaje que nombra la variable (incluso para `migrate:*` y `db:*`).
- El caso E2E 9 lee `Jwt__Key` desde el entorno en lugar de una constante en el spec.
- **Pendiente:** rotar las credenciales y limpiar el historial de git; los valores actuales se movieron sin rotar para no romper la base ni las sesiones. La cuenta `sa` sigue en uso (SEC-02).

---

## 4. Checklist para el Despliegue en Servidores de Producción

Para completar el endurecimiento en los servidores finales de la institución, se deben validar los siguientes aspectos de infraestructura:

1. [ ] **Directorio Activo Institucional:** Si el servidor de BD pertenece al dominio del Concejo Municipal de Sucre, migrar la autenticación de la API a **Windows Authentication (Kerberos)** para prescindir de contraseñas en archivos JSON.
2. [ ] **Certificado SSL/TLS Oficial:** Instalar un certificado firmado por la CA institucional en SQL Server Configuration Manager y activar la directiva `Force Encryption = Yes`.
3. [ ] **Segmentación de Red y Firewall:** Configurar Windows Defender Firewall para que el puerto TCP 1433 admita paquetes entrantes **únicamente** desde la IP estática del servidor de aplicaciones backend.
4. [X] **Variables de Entorno para Secretos:** la clave JWT y la cadena de conexión se leen solo desde `Jwt__Key` y `ConnectionStrings__DefaultConnection` (ver §3.3). Sigue pendiente la rotación de credenciales / uso de Azure Key Vault o HashiCorp Vault.
5. [ ] **Protección de Backups:** Programar el respaldo de base de datos con compresión y clave de cifrado mediante `BACKUP DATABASE ... WITH ENCRYPTION`.
6. [ ] **Hash de contraseñas y política de accesos (SEC-01 / SEC-17):** Aplicar BCrypt, forzar cambio de contraseñas seed y activar rate limiting/bloqueo de cuentas.
7. [ ] **Descarga controlada de PDF (SEC-14):** Sustituir las rutas anónimas por enlaces firmados de corta duración o validar permisos por trámite antes de entrega.
8. [ ] **Configuración de hosts y CORS (SEC-16):** Reemplazar `AllowedHosts: "*"` y fijar `Cors:AllowedOrigins` con los dominios institucionales reales mediante variables de entorno.
9. [ ] **HTTPS y cabeceras (SEC-18):** Publicar la API bajo TLS, activar HSTS y `X-Content-Type-Options`, `X-Frame-Options` y CSP.
10. [ ] **Sanitización en Producción (SEC-10):** Verificar con `ASPNETCORE_ENVIRONMENT=Production` que `/swagger` no responde, que `/api/health` no divulga servidor ni base de datos y que `ApiErrorHelper` devuelve solo el mensaje neutro ante errores estructurales.
